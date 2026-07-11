defmodule Bmark.Sync do
  @moduledoc """
  Two-way reconciliation between the local SQLite database and a remote Turso
  database.

  The local database is always authoritative for day-to-day use; this module is
  only exercised by `mix bmark sync`. It:

    1. resolves the remote target (`Bmark.Turso.Config`) and ensures the remote
       schema exists,
    2. pulls all remote links and loads all local links,
    3. merges them **per `short_alias`** with last-writer-wins by `updated_at`
       and `visit_count = max(local, remote)`,
    4. applies remote-newer rows locally (`Bmark.Links.upsert_synced_link/1`)
       and pushes local-newer rows back to the remote.

  The network client is injectable via `config :bmark, :turso_client` so tests
  run against an in-memory stub. A `:dry_run` computes the plan and writes
  nothing, mirroring `Bmark.Backup`'s dry-run.

  `run/1` returns `{:ok, result}` where `result` is a `%Bmark.Sync.Result{}`, or
  `{:error, reason}` (`:not_configured`, a transport error, ...).
  """

  alias Bmark.Link
  alias Bmark.Links
  alias Bmark.Turso.Config

  defmodule Result do
    @moduledoc "Summary of a sync run: how many rows moved in each direction."
    defstruct pulled: 0, pushed: 0, unchanged: 0, dry_run: false

    @type t :: %__MODULE__{
            pulled: non_neg_integer(),
            pushed: non_neg_integer(),
            unchanged: non_neg_integer(),
            dry_run: boolean()
          }
  end

  @doc """
  Runs a sync. Options:

    * `:dry_run` — when `true`, compute the plan but write nothing (default `false`).

  Returns `{:ok, %Bmark.Sync.Result{}}` or `{:error, reason}`.
  """
  def run(opts \\ []) when is_list(opts) do
    dry_run = Keyword.get(opts, :dry_run, false)
    progress = Keyword.get(opts, :on_progress, fn _ -> :ok end)

    with {:ok, config} <- Config.resolve() do
      progress.("Connecting to remote...")

      with :ok <- client().ensure_schema(config) do
        progress.("Fetching remote links...")

        with {:ok, remote_links} <- client().fetch_links(config) do
          local_links = Enum.map(Links.list_all_for_sync(), &to_map/1)
          {to_pull, to_push, unchanged} = plan(local_links, remote_links)

          total = length(to_pull) + length(to_push) + unchanged
          progress.("Merging #{total} links...")

          if dry_run do
            {:ok,
             %Result{
               pulled: length(to_pull),
               pushed: length(to_push),
               unchanged: unchanged,
               dry_run: true
             }}
          else
            apply_plan(config, to_pull, to_push, unchanged, progress)
          end
        end
      end
    end
  end

  @doc """
  Computes the sync plan from local and remote link maps (string-keyed, as
  produced by `to_map/1` and `Bmark.Turso.Client`).

  Returns `{to_pull, to_push, unchanged}` where `to_pull` are merged rows to
  write locally, `to_push` are merged rows to write remotely, and `unchanged` is
  the count of aliases already in sync. An alias can appear in both `to_pull` and
  `to_push` when both sides must converge on the merged record. Pure — exposed
  for testing.

  Merge rule, per `short_alias`:

    * present on one side only → the merged record is that row; it's written to
      the missing side,
    * present on both → `original_url`/`tags`/`updated_at`/`deleted_at` come from
      the row with the greater `updated_at` (ties keep the local values), and
      `visit_count` is `max(local, remote)`. Each side is (re)written only if it
      differs from the merged record, so counts converge and never ping-pong.

  Because a deletion stamps `deleted_at` and bumps `updated_at` (see
  `Bmark.Links.delete_link_by_alias/1`), a tombstone naturally wins over an older
  live row and the delete propagates; a newer re-add wins over an older tombstone
  and resurrects.
  """
  def plan(local_links, remote_links) do
    local_by_alias = index_by_alias(local_links)
    remote_by_alias = index_by_alias(remote_links)

    aliases =
      MapSet.union(MapSet.new(Map.keys(local_by_alias)), MapSet.new(Map.keys(remote_by_alias)))

    Enum.reduce(aliases, {[], [], 0}, fn short_alias, {pull, push, unchanged} ->
      local = Map.get(local_by_alias, short_alias)
      remote = Map.get(remote_by_alias, short_alias)
      merged = merge(local, remote)

      pull? = differs?(local, merged)
      push? = differs?(remote, merged)

      {
        if(pull?, do: [merged | pull], else: pull),
        if(push?, do: [merged | push], else: push),
        if(pull? or push?, do: unchanged, else: unchanged + 1)
      }
    end)
  end

  # Builds the winning record for an alias. `inserted_at` is anchored to whichever
  # side already has the row (preferring local) and is excluded from `differs?/2`,
  # so it never triggers a write on its own.
  defp merge(local, nil), do: local
  defp merge(nil, remote), do: remote

  defp merge(local, remote) do
    visits = max(to_int(local["visit_count"]), to_int(remote["visit_count"]))
    inserted_at = local["inserted_at"] || remote["inserted_at"]

    winner =
      case compare_updated_at(local["updated_at"], remote["updated_at"]) do
        :lt -> remote
        _ -> local
      end

    %{
      "short_alias" => local["short_alias"],
      "original_url" => winner["original_url"],
      "tags" => winner["tags"] || "",
      "visit_count" => visits,
      "inserted_at" => inserted_at,
      "updated_at" => winner["updated_at"],
      "deleted_at" => winner["deleted_at"]
    }
  end

  # True when `row` is absent or its synced fields differ from the merged target.
  # `inserted_at` is intentionally not compared (see `merge/2`).
  defp differs?(nil, _merged), do: true

  defp differs?(row, merged) do
    to_int(row["visit_count"]) != to_int(merged["visit_count"]) or
      (row["original_url"] || "") != (merged["original_url"] || "") or
      (row["tags"] || "") != (merged["tags"] || "") or
      blank(row["deleted_at"]) != blank(merged["deleted_at"]) or
      compare_updated_at(row["updated_at"], merged["updated_at"]) != :eq
  end

  # Normalizes an optional timestamp string for equality (treats "" as nil).
  defp blank(nil), do: nil
  defp blank(""), do: nil
  defp blank(value), do: value

  defp apply_plan(config, to_pull, to_push, unchanged, progress) do
    with :ok <- push_with_progress(config, to_push, progress),
         :ok <- pull_with_progress(to_pull, progress) do
      {:ok,
       %Result{
         pulled: length(to_pull),
         pushed: length(to_push),
         unchanged: max(unchanged, 0),
         dry_run: false
       }}
    end
  end

  defp push_with_progress(_config, [], _progress), do: :ok

  defp push_with_progress(config, rows, progress) do
    progress.("Pushing #{length(rows)} links to remote...")

    with {:ok, _} <- client().upsert_links(config, rows) do
      :ok
    end
  end

  defp pull_with_progress([], _progress), do: :ok

  defp pull_with_progress(rows, progress) do
    progress.("Pulling #{length(rows)} links from remote...")
    pull_local(rows)
  end

  defp pull_local([]), do: :ok

  defp pull_local(rows) do
    Links.transaction(fn ->
      Enum.each(rows, fn row ->
        {:ok, _} = Links.upsert_synced_link(to_local_attrs(row))
      end)
    end)

    :ok
  end

  # ── helpers ────────────────────────────────────────────────────────────────

  defp client do
    Application.get_env(:bmark, :turso_client, Bmark.Turso.Client)
  end

  defp index_by_alias(links) do
    Map.new(links, fn link -> {link["short_alias"], link} end)
  end

  defp to_int(nil), do: 0
  defp to_int(n) when is_integer(n), do: n
  defp to_int(n) when is_binary(n), do: String.to_integer(n)

  # Compares two ISO8601 timestamp strings, tolerating nils (a missing timestamp
  # sorts oldest so the other side wins).
  defp compare_updated_at(nil, nil), do: :eq
  defp compare_updated_at(nil, _), do: :lt
  defp compare_updated_at(_, nil), do: :gt

  defp compare_updated_at(a, b) do
    case {parse_ndt(a), parse_ndt(b)} do
      {%NaiveDateTime{} = da, %NaiveDateTime{} = db} -> NaiveDateTime.compare(da, db)
      _ -> if a == b, do: :eq, else: :gt
    end
  end

  defp parse_ndt(%NaiveDateTime{} = ndt), do: ndt

  defp parse_ndt(value) when is_binary(value) do
    case NaiveDateTime.from_iso8601(value) do
      {:ok, ndt} -> ndt
      _ -> nil
    end
  end

  defp parse_ndt(_), do: nil

  defp to_map(link) do
    Map.new(Link.column_names(), fn field ->
      value = Map.get(link, field)
      {to_string(field), if(match?(%NaiveDateTime{}, value), do: iso8601(value), else: value)}
    end)
    |> Map.update("tags", "", &(&1 || ""))
  end

  defp to_local_attrs(row) do
    Map.new(Link.column_names(), fn field ->
      raw = row[to_string(field)]
      {field, convert_from_remote(field, raw)}
    end)
  end

  defp convert_from_remote(field, value) when field in [:inserted_at, :updated_at, :deleted_at],
    do: parse_ndt(value)

  defp convert_from_remote(:visit_count, value), do: to_int(value)
  defp convert_from_remote(:tags, value), do: value || ""
  defp convert_from_remote(_field, value), do: value

  defp iso8601(%NaiveDateTime{} = ndt), do: NaiveDateTime.to_iso8601(ndt)
  defp iso8601(nil), do: nil
end
