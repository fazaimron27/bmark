defmodule Bmark.Turso.Client.Behaviour do
  @moduledoc """
  The contract `Bmark.Sync` depends on for talking to a remote Turso database.

  `Bmark.Turso.Client` is the real HTTP implementation; tests supply an
  in-memory stub via `config :bmark, :turso_client, MyStub`. Links are plain
  string-keyed maps (see `Bmark.Turso.Client`).
  """

  alias Bmark.Turso.Config

  @type link :: %{optional(String.t()) => term()}

  @doc "Ensures the remote `links` table exists. Returns `:ok` or `{:error, reason}`."
  @callback ensure_schema(Config.t()) :: :ok | {:error, term()}

  @doc "Fetches every remote link as a string-keyed map. Returns `{:ok, links}` or `{:error, reason}`."
  @callback fetch_links(Config.t()) :: {:ok, [link()]} | {:error, term()}

  @doc "Upserts `links` remotely (by `short_alias`). Returns `{:ok, count}` or `{:error, reason}`."
  @callback upsert_links(Config.t(), [link()]) :: {:ok, non_neg_integer()} | {:error, term()}

  @doc "Permanently deletes all tombstoned rows remotely. Returns `{:ok, count}` or `{:error, reason}`."
  @callback purge_tombstones(Config.t()) :: {:ok, non_neg_integer()} | {:error, term()}
end
