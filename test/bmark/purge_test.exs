defmodule Bmark.PurgeTest do
  use Bmark.DataCase, async: false

  alias Bmark.Links
  alias Bmark.Purge
  alias Bmark.Turso.StubClient

  defp configure_remote do
    {:ok, agent} = Agent.start_link(fn -> %{} end)
    Application.put_env(:bmark, :turso_stub_agent, agent)
    Application.put_env(:bmark, :turso_client, StubClient)
    Application.put_env(:bmark, :turso, url: "https://test.turso.io", auth_token: "tok")

    on_exit(fn ->
      Application.delete_env(:bmark, :turso_stub_agent)
      Application.delete_env(:bmark, :turso_client)
      Application.delete_env(:bmark, :turso)
    end)
  end

  defp remote_link(short_alias, opts \\ []) do
    %{
      "short_alias" => short_alias,
      "original_url" => "https://#{short_alias}.example",
      "tags" => "",
      "visit_count" => 0,
      "inserted_at" => "2026-01-01T00:00:00",
      "updated_at" => "2026-01-01T00:00:00",
      "deleted_at" => Keyword.get(opts, :deleted_at)
    }
  end

  defp seed_local_tombstone(short_alias) do
    {:ok, _} =
      Links.create_link(%{
        short_alias: short_alias,
        original_url: "https://#{short_alias}.example"
      })

    {:ok, _} = Links.delete_link_by_alias(short_alias)
  end

  describe "with a remote configured" do
    setup do
      configure_remote()
      :ok
    end

    test "permanently removes tombstones locally and remotely" do
      {:ok, _} = Links.create_link(%{short_alias: "live", original_url: "https://live.example"})
      seed_local_tombstone("dead")

      StubClient.seed([
        remote_link("live"),
        remote_link("dead", deleted_at: "2026-02-01T00:00:00"),
        remote_link("gone", deleted_at: "2026-02-01T00:00:00")
      ])

      assert {:ok, result} = Purge.run()
      assert result.remote_synced
      assert result.local == 1
      assert result.remote == 2

      assert 0 == Links.count_tombstones()
      # Live rows survive on both sides.
      assert %{short_alias: "live"} = Links.get_link_by_alias("live")
      remaining = StubClient.remote_links() |> Enum.map(& &1["short_alias"]) |> Enum.sort()
      assert remaining == ["live"]
    end

    test "dry_run reports counts but deletes nothing" do
      seed_local_tombstone("dead")
      StubClient.seed([remote_link("dead", deleted_at: "2026-02-01T00:00:00")])

      assert {:ok, result} = Purge.run(dry_run: true)
      assert result.dry_run
      assert result.local == 1
      assert result.remote == 1

      # Nothing removed.
      assert 1 == Links.count_tombstones()
      assert length(StubClient.remote_links()) == 1
    end
  end

  describe "without a remote configured" do
    setup do
      Application.delete_env(:bmark, :turso)
      System.delete_env("TURSO_DATABASE_URL")
      System.delete_env("TURSO_AUTH_TOKEN")
      :ok
    end

    test "purges local tombstones and marks the remote as skipped" do
      seed_local_tombstone("dead")

      assert {:ok, result} = Purge.run()
      refute result.remote_synced
      assert result.local == 1
      assert result.remote == 0
      assert 0 == Links.count_tombstones()
    end
  end
end
