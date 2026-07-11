defmodule Bmark.Purge do
  @moduledoc """
  Permanently removes tombstones (soft-deleted rows) — the "delete forever"
  counterpart to the soft-delete `rm`/`Bmark.Sync` flow.

  `mix bmark purge` drops every tombstoned row locally and, when a remote Turso
  target is configured (`Bmark.Turso.Config`), on the cloud database too — so a
  deletion is gone everywhere and won't resurrect on the next sync. When no
  remote is configured it degrades to a local-only purge.

  A `:dry_run` reports the counts that would be removed without deleting
  anything. The network client is injectable via `config :bmark, :turso_client`,
  like `Bmark.Sync`.

  `run/1` returns `{:ok, %Bmark.Purge.Result{}}` or `{:error, reason}`.
  """

  alias Bmark.Links
  alias Bmark.Turso.Config

  defmodule Result do
    @moduledoc "Summary of a purge: rows removed locally and remotely, and whether the remote was reached."
    defstruct local: 0, remote: 0, remote_synced: false, dry_run: false

    @type t :: %__MODULE__{
            local: non_neg_integer(),
            remote: non_neg_integer(),
            remote_synced: boolean(),
            dry_run: boolean()
          }
  end

  @doc """
  Purges tombstones. Options:

    * `:dry_run` — when `true`, count what would be removed but delete nothing.

  Returns `{:ok, %Bmark.Purge.Result{}}` or `{:error, reason}`. A missing remote
  configuration is *not* an error: the purge proceeds locally with
  `remote_synced: false`.
  """
  def run(opts \\ []) when is_list(opts) do
    dry_run = Keyword.get(opts, :dry_run, false)
    progress = Keyword.get(opts, :on_progress, fn _ -> :ok end)

    case Config.resolve() do
      {:ok, config} -> run_with_remote(config, dry_run, progress)
      {:error, :not_configured} -> run_local_only(dry_run, progress)
    end
  end

  defp run_with_remote(config, dry_run, progress) do
    progress.("Connecting to remote...")

    with {:ok, remote_count} <- remote_purge(config, dry_run, progress),
         {:ok, local_count} <- local_purge(dry_run, progress) do
      {:ok,
       %Result{local: local_count, remote: remote_count, remote_synced: true, dry_run: dry_run}}
    end
  end

  defp run_local_only(dry_run, progress) do
    with {:ok, local_count} <- local_purge(dry_run, progress) do
      {:ok, %Result{local: local_count, remote: 0, remote_synced: false, dry_run: dry_run}}
    end
  end

  defp local_purge(dry_run, progress) do
    progress.("Purging local tombstones...")

    if dry_run do
      {:ok, Links.count_tombstones()}
    else
      Links.purge_tombstones()
    end
  end

  defp remote_purge(config, true, progress) do
    with :ok <- client().ensure_schema(config) do
      progress.("Counting remote tombstones...")
      {:ok, links} = client().fetch_links(config)
      {:ok, Enum.count(links, fn l -> (l["deleted_at"] || "") != "" end)}
    end
  end

  defp remote_purge(config, false, progress) do
    with :ok <- client().ensure_schema(config) do
      progress.("Purging remote tombstones...")
      client().purge_tombstones(config)
    end
  end

  defp client do
    Application.get_env(:bmark, :turso_client, Bmark.Turso.Client)
  end
end
