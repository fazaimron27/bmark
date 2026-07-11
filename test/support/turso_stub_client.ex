defmodule Bmark.Turso.StubClient do
  @moduledoc """
  In-memory `Bmark.Turso.Client.Behaviour` used by sync tests. Remote state lives
  in an Agent whose pid is stored under `config :bmark, :turso_stub_agent`, so a
  test can seed remote rows, run a sync, and inspect what was pushed.

  Enable in a test with:

      {:ok, agent} = Agent.start_link(fn -> %{} end)
      Application.put_env(:bmark, :turso_stub_agent, agent)
      Application.put_env(:bmark, :turso_client, Bmark.Turso.StubClient)
  """

  @behaviour Bmark.Turso.Client.Behaviour

  @impl true
  def ensure_schema(_config), do: :ok

  @impl true
  def fetch_links(_config) do
    {:ok, agent() |> Agent.get(& &1) |> Map.values()}
  end

  @impl true
  def upsert_links(_config, links) do
    Agent.update(agent(), fn state ->
      Enum.reduce(links, state, fn link, acc -> Map.put(acc, link["short_alias"], link) end)
    end)

    {:ok, length(links)}
  end

  @impl true
  def purge_tombstones(_config) do
    count =
      Agent.get_and_update(agent(), fn state ->
        {live, dead} = Enum.split_with(state, fn {_k, v} -> (v["deleted_at"] || "") == "" end)
        {map_size(Map.new(dead)), Map.new(live)}
      end)

    {:ok, count}
  end

  @doc "Test helper: seed the remote store from a list of string-keyed link maps."
  def seed(links) do
    Agent.update(agent(), fn _ ->
      Map.new(links, fn link -> {link["short_alias"], link} end)
    end)
  end

  @doc "Test helper: current remote rows as a list."
  def remote_links do
    agent() |> Agent.get(& &1) |> Map.values()
  end

  defp agent, do: Application.fetch_env!(:bmark, :turso_stub_agent)
end
