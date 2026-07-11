defmodule Bmark.Links do
  @moduledoc """
  The Ecto context for links: the only module that builds queries and touches
  `Bmark.Repo`.

  All filtering, search, and ranking logic lives here so the CLI layer never
  constructs queries directly. See `list_links/1` for the filter options and
  `find_ranked_links/1` / `match_score/2` for how search results are ordered.
  """

  import Ecto.Query, only: [from: 2]

  alias Bmark.Link
  alias Bmark.Repo

  @doc """
  Inserts a new link from `attrs`, returning `{:ok, link}` or `{:error, changeset}`.

  If a *tombstoned* row already exists for the alias (soft-deleted, see
  `delete_link_by_alias/1`), it is resurrected in place — its `deleted_at` is
  cleared and `visit_count` reset — rather than inserting a duplicate. This keeps
  `mix bmark add` working after an `rm`, and lets the reused row carry a bumped
  `updated_at` so the resurrection wins the next sync over a remote tombstone.
  """
  def create_link(attrs) do
    short_alias = Map.get(attrs, :short_alias) || Map.get(attrs, "short_alias")

    case short_alias && fetch_any_by_alias(short_alias) do
      %Link{deleted_at: %NaiveDateTime{}} = tombstone ->
        tombstone
        |> Link.changeset(attrs)
        |> Ecto.Changeset.put_change(:deleted_at, nil)
        |> Ecto.Changeset.put_change(:visit_count, 0)
        |> Repo.update()

      _ ->
        %Link{}
        |> Link.changeset(attrs)
        |> Repo.insert()
    end
  end

  @doc """
  Runs `fun` inside a database transaction, returning `{:ok, result}` or
  `{:error, reason}`. Keeps `Repo` access confined to this context so callers
  (e.g. `Bmark.Backup`) can wrap multi-row writes atomically.
  """
  def transaction(fun) when is_function(fun, 0) do
    Repo.transaction(fun)
  end

  @doc "Fetches the live (non-tombstoned) link with the given alias, or `nil` if none exists."
  def get_link_by_alias(short_alias) when is_binary(short_alias) do
    Repo.one(from(l in Link, where: l.short_alias == ^short_alias and is_nil(l.deleted_at)))
  end

  # Fetches a row by alias including a tombstoned one — used by resurrection
  # (`create_link/1`) and sync (`upsert_synced_link/1`), which must see the dead
  # row to update it in place rather than colliding on the alias.
  defp fetch_any_by_alias(short_alias) when is_binary(short_alias) do
    Repo.get_by(Link, short_alias: short_alias)
  end

  @doc "Returns the single best-ranked link for `search_text`, or `nil` if there are no matches."
  def find_best_link(search_text) when is_binary(search_text) do
    search_text
    |> find_ranked_links()
    |> List.first()
  end

  @doc """
  Returns links matching `search_text`, ordered by `match_score/2` (best first),
  then by descending visit count, then alias. Returns `[]` for blank input.
  """
  def find_ranked_links(search_text) when is_binary(search_text) do
    search_text = String.trim(search_text)

    if search_text == "" do
      []
    else
      needle = String.downcase(search_text)

      list_links(search: search_text)
      |> Enum.sort_by(fn link ->
        {
          match_score(link, needle),
          -link.visit_count,
          String.downcase(link.short_alias)
        }
      end)
    end
  end

  @doc """
  Lists links, optionally filtered and ordered by `opts`:

    * `:prefix` — keep only aliases starting with this string
    * `:tag` — keep only links carrying this exact tag (case-insensitive)
    * `:search` — keep links whose alias, URL, or tags contain this substring
    * `:top` — a positive integer; return at most this many, ordered by
      descending visit count instead of alphabetically
    * `:sort` — `"alias"` (default), `"visits"`, `"recent"` (by updated_at), or
      `"created"` (by inserted_at). Ignored when `:top` is given.

  With no options, returns every link ordered by alias.
  """
  def list_links(opts \\ []) do
    prefix = Keyword.get(opts, :prefix)
    top = Keyword.get(opts, :top)
    tag = Keyword.get(opts, :tag)
    search = Keyword.get(opts, :search)

    base_query =
      if is_binary(prefix) and prefix != "" do
        from(l in Link, where: is_nil(l.deleted_at) and like(l.short_alias, ^"#{prefix}%"))
      else
        from(l in Link, where: is_nil(l.deleted_at))
      end

    base_query =
      if is_binary(tag) and tag != "" do
        from(l in base_query,
          where:
            fragment(
              "(',' || lower(?) || ',') LIKE ?",
              l.tags,
              ^"%,#{String.downcase(tag)},%"
            )
        )
      else
        base_query
      end

    base_query =
      if is_binary(search) and search != "" do
        needle = "%#{String.downcase(search)}%"

        from(l in base_query,
          where:
            fragment("lower(?) LIKE ?", l.short_alias, ^needle) or
              fragment("lower(?) LIKE ?", l.original_url, ^needle) or
              fragment("lower(?) LIKE ?", l.tags, ^needle)
        )
      else
        base_query
      end

    query =
      case top do
        n when is_integer(n) and n > 0 ->
          from(l in base_query, order_by: [desc: l.visit_count, asc: l.short_alias], limit: ^n)

        _ ->
          from(l in base_query, order_by: ^order_by_for(Keyword.get(opts, :sort)))
      end

    Repo.all(query)
  end

  # Maps a `:sort` option to an Ecto order_by clause. `:top` overrides this (it
  # always sorts by visit count); with no sort given, links order by alias.
  defp order_by_for("visits"), do: [desc: :visit_count, asc: :short_alias]
  defp order_by_for("recent"), do: [desc: :updated_at, asc: :short_alias]
  defp order_by_for("created"), do: [desc: :inserted_at, asc: :short_alias]
  defp order_by_for(_alias_or_nil), do: [asc: :short_alias]

  @doc """
  Returns `{tag, count}` tuples for every distinct tag across all links, ordered
  by descending count then tag name. Tags are stored comma-delimited, so this
  splits and tallies them in Elixir (see `Bmark.Tags`).
  """
  def list_tags do
    from(l in Link, where: is_nil(l.deleted_at), select: l.tags)
    |> Repo.all()
    |> Enum.flat_map(&Bmark.Tags.split/1)
    |> Enum.map(&String.downcase/1)
    |> Enum.frequencies()
    |> Enum.sort_by(fn {tag, count} -> {-count, tag} end)
  end

  @doc """
  Soft-deletes the live link with the given alias by stamping `deleted_at`
  (and bumping `updated_at`), turning it into a tombstone. Returns the tombstoned
  `{:ok, link}` or `{:error, :not_found}` if there's no live row.

  The row is retained so the deletion can propagate through `mix bmark sync`
  (see `Bmark.Sync`); every read path filters tombstones out, so it disappears
  from the user's view immediately. Re-adding the alias resurrects the row
  (see `create_link/1`).
  """
  def delete_link_by_alias(short_alias) when is_binary(short_alias) do
    case get_link_by_alias(short_alias) do
      nil ->
        {:error, :not_found}

      link ->
        link
        |> Ecto.Changeset.change(
          deleted_at: NaiveDateTime.utc_now() |> NaiveDateTime.truncate(:second)
        )
        |> Repo.update()
    end
  end

  @doc """
  Physically deletes the row for `short_alias` — live or already tombstoned —
  bypassing the soft-delete tombstone. Returns `{:ok, link}` or
  `{:error, :not_found}`.

  This is what `mix bmark rm --force` calls. Unlike `delete_link_by_alias/1`, it
  leaves no tombstone, so under sync the alias can reappear from the remote until
  it's removed there too (see `Bmark.Purge`). Without sync it's a permanent local
  delete.
  """
  def hard_delete_by_alias(short_alias) when is_binary(short_alias) do
    case fetch_any_by_alias(short_alias) do
      nil -> {:error, :not_found}
      link -> Repo.delete(link)
    end
  end

  @doc "Counts tombstoned (soft-deleted) rows."
  def count_tombstones do
    Repo.one(from(l in Link, where: not is_nil(l.deleted_at), select: count(l.id)))
  end

  @doc """
  Permanently deletes every tombstoned row locally, returning `{:ok, count}` of
  rows removed. Used by `mix bmark purge`; live links are untouched.
  """
  def purge_tombstones do
    {count, _} = Repo.delete_all(from(l in Link, where: not is_nil(l.deleted_at)))
    {:ok, count}
  end

  @doc """
  Updates the link with the given alias using `attrs` (a keyword list or map).

  Returns `{:ok, link}`, `{:error, :not_found}`, or `{:error, changeset}` on
  validation failure.
  """
  def update_link_by_alias(short_alias, attrs)
      when is_binary(short_alias) and (is_list(attrs) or is_map(attrs)) do
    attrs_map = if is_map(attrs), do: attrs, else: Enum.into(attrs, %{})

    case get_link_by_alias(short_alias) do
      nil ->
        {:error, :not_found}

      link ->
        link
        |> Link.changeset(attrs_map)
        |> Repo.update()
    end
  end

  @doc "Increments the link's visit count by one and returns the reloaded link."
  def increment_visit_count(%Link{id: id}) do
    from(l in Link, where: l.id == ^id)
    |> Repo.update_all(inc: [visit_count: 1])

    Repo.get(Link, id)
  end

  @doc """
  Inserts or updates a link pulled from a sync source, keyed by `short_alias`.

  Unlike `create_link/1`/`update_link_by_alias/2`, this preserves the incoming
  `:inserted_at`/`:updated_at` timestamps (via `Link.sync_changeset/2`) so the
  merge result mirrors the winning record exactly rather than stamping a new
  `updated_at`. `attrs` may use atom or string keys. Returns `{:ok, link}` or
  `{:error, changeset}`.
  """
  def upsert_synced_link(attrs) when is_map(attrs) do
    short_alias = Map.get(attrs, :short_alias) || Map.get(attrs, "short_alias")

    link =
      case short_alias && fetch_any_by_alias(short_alias) do
        %Link{} = existing -> existing
        _ -> %Link{}
      end

    link
    |> Link.sync_changeset(attrs)
    |> Repo.insert_or_update()
  end

  @doc """
  Returns *every* row, including tombstones (soft-deleted links), ordered by
  alias. Used only by `Bmark.Sync` — deletions can only propagate if the sync
  layer can see the dead rows. Regular listing (`list_links/1`) hides them.
  """
  def list_all_for_sync do
    Repo.all(from(l in Link, order_by: [asc: l.short_alias]))
  end

  # Lower is better: exact alias (0) < alias prefix (1) < alias substring (2) <
  # tag substring (3) < url substring (4) < no textual match (5).
  defp match_score(link, needle) do
    alias_text = String.downcase(link.short_alias || "")
    url_text = String.downcase(link.original_url || "")
    tags_text = String.downcase(link.tags || "")

    cond do
      alias_text == needle -> 0
      String.starts_with?(alias_text, needle) -> 1
      String.contains?(alias_text, needle) -> 2
      String.contains?(tags_text, needle) -> 3
      String.contains?(url_text, needle) -> 4
      true -> 5
    end
  end
end
