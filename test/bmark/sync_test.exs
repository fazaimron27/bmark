defmodule Bmark.SyncTest do
  use Bmark.DataCase, async: false

  alias Bmark.Links
  alias Bmark.Sync
  alias Bmark.Turso.StubClient

  setup do
    {:ok, agent} = Agent.start_link(fn -> %{} end)
    Application.put_env(:bmark, :turso_stub_agent, agent)
    Application.put_env(:bmark, :turso_client, StubClient)
    Application.put_env(:bmark, :turso, url: "https://test.turso.io", auth_token: "test-token")

    on_exit(fn ->
      Application.delete_env(:bmark, :turso_stub_agent)
      Application.delete_env(:bmark, :turso_client)
      Application.delete_env(:bmark, :turso)
    end)

    :ok
  end

  defp remote_link(short_alias, url, updated_at, opts \\ []) do
    %{
      "short_alias" => short_alias,
      "original_url" => url,
      "tags" => Keyword.get(opts, :tags, ""),
      "visit_count" => Keyword.get(opts, :visit_count, 0),
      "inserted_at" => updated_at,
      "updated_at" => updated_at,
      "deleted_at" => Keyword.get(opts, :deleted_at)
    }
  end

  defp seed_local(short_alias, url, updated_at, opts \\ []) do
    ndt = NaiveDateTime.from_iso8601!(updated_at)

    {:ok, link} =
      Links.upsert_synced_link(%{
        short_alias: short_alias,
        original_url: url,
        tags: Keyword.get(opts, :tags, ""),
        visit_count: Keyword.get(opts, :visit_count, 0),
        inserted_at: ndt,
        updated_at: ndt
      })

    link
  end

  test "push-only: local links absent remotely are pushed" do
    seed_local("gh", "https://github.com", "2026-01-01T00:00:00", visit_count: 3)

    assert {:ok, result} = Sync.run()
    assert result.pushed == 1
    assert result.pulled == 0

    assert [%{"short_alias" => "gh", "original_url" => "https://github.com", "visit_count" => 3}] =
             StubClient.remote_links()
  end

  test "pull-only: remote links absent locally are pulled" do
    StubClient.seed([remote_link("hex", "https://hex.pm", "2026-02-01T00:00:00", visit_count: 4)])

    assert {:ok, result} = Sync.run()
    assert result.pulled == 1
    assert result.pushed == 0

    link = Links.get_link_by_alias("hex")
    assert link.original_url == "https://hex.pm"
    assert link.visit_count == 4
    # The remote timestamp is preserved, not stamped fresh.
    assert NaiveDateTime.to_iso8601(link.updated_at) == "2026-02-01T00:00:00"
  end

  test "conflict: the newer updated_at wins and is pulled locally" do
    seed_local("gh", "https://old.example.com", "2026-01-01T00:00:00", visit_count: 2)

    StubClient.seed([
      remote_link("gh", "https://new.example.com", "2026-06-01T00:00:00", visit_count: 5)
    ])

    assert {:ok, result} = Sync.run()
    assert result.pulled == 1
    assert result.pushed == 0

    link = Links.get_link_by_alias("gh")
    assert link.original_url == "https://new.example.com"
    assert link.visit_count == 5
  end

  test "visit_count converges to the max on both sides even when the lower-visit side wins by time" do
    # Local is newer (wins url/updated_at) but has fewer visits than remote.
    seed_local("gh", "https://new.example.com", "2026-06-01T00:00:00", visit_count: 2)

    StubClient.seed([
      remote_link("gh", "https://old.example.com", "2026-01-01T00:00:00", visit_count: 9)
    ])

    assert {:ok, result} = Sync.run()
    # Local needs a visit bump; remote needs the newer url — both sides change.
    assert result.pulled == 1
    assert result.pushed == 1

    link = Links.get_link_by_alias("gh")
    assert link.original_url == "https://new.example.com"
    assert link.visit_count == 9

    [remote] = StubClient.remote_links()
    assert remote["original_url"] == "https://new.example.com"
    assert remote["visit_count"] == 9
  end

  test "identical rows are counted as unchanged and nothing is written" do
    seed_local("gh", "https://github.com", "2026-01-01T00:00:00", visit_count: 3)

    StubClient.seed([
      remote_link("gh", "https://github.com", "2026-01-01T00:00:00", visit_count: 3)
    ])

    assert {:ok, result} = Sync.run()
    assert result.unchanged == 1
    assert result.pulled == 0
    assert result.pushed == 0
  end

  test "dry_run computes the plan but writes nothing" do
    seed_local("gh", "https://github.com", "2026-01-01T00:00:00")
    StubClient.seed([remote_link("hex", "https://hex.pm", "2026-02-01T00:00:00")])

    assert {:ok, result} = Sync.run(dry_run: true)
    assert result.dry_run
    assert result.pushed == 1
    assert result.pulled == 1

    # Nothing actually moved.
    assert StubClient.remote_links() |> Enum.map(& &1["short_alias"]) == ["hex"]
    assert Links.get_link_by_alias("hex") == nil
  end

  test "run/1 returns :not_configured when no Turso target is set" do
    Application.delete_env(:bmark, :turso)
    System.delete_env("TURSO_DATABASE_URL")
    System.delete_env("TURSO_AUTH_TOKEN")

    assert {:error, :not_configured} = Sync.run()
  end

  describe "tombstone propagation" do
    test "a local deletion is pushed to the remote as a tombstone" do
      # Both sides start in sync, then the alias is deleted locally.
      seed_local("gh", "https://github.com", "2026-01-01T00:00:00")
      StubClient.seed([remote_link("gh", "https://github.com", "2026-01-01T00:00:00")])
      {:ok, _} = Links.delete_link_by_alias("gh")

      assert {:ok, result} = Sync.run()
      assert result.pushed == 1

      [remote] = StubClient.remote_links()
      assert remote["deleted_at"] != nil
      # Still gone locally.
      assert nil == Links.get_link_by_alias("gh")
    end

    test "a remote deletion is pulled and hides the local link" do
      seed_local("gh", "https://github.com", "2026-01-01T00:00:00")

      StubClient.seed([
        remote_link("gh", "https://github.com", "2026-06-01T00:00:00",
          deleted_at: "2026-06-01T00:00:00"
        )
      ])

      assert {:ok, result} = Sync.run()
      assert result.pulled == 1

      # The newer remote tombstone wins: the link disappears locally.
      assert nil == Links.get_link_by_alias("gh")
    end

    test "an older remote deletion does not resurrect a newer local edit" do
      # Local was edited after the remote tombstone was created → local wins.
      seed_local("gh", "https://new.example.com", "2026-06-01T00:00:00")

      StubClient.seed([
        remote_link("gh", "https://github.com", "2026-01-01T00:00:00",
          deleted_at: "2026-01-01T00:00:00"
        )
      ])

      assert {:ok, result} = Sync.run()
      assert result.pushed == 1

      # Local link survives and the remote tombstone is overwritten (resurrected).
      link = Links.get_link_by_alias("gh")
      assert link.original_url == "https://new.example.com"

      [remote] = StubClient.remote_links()
      assert remote["deleted_at"] == nil
      assert remote["original_url"] == "https://new.example.com"
    end

    test "a converged deletion on both sides is unchanged" do
      seed_local("gh", "https://github.com", "2026-01-01T00:00:00")
      {:ok, tombstone} = Links.delete_link_by_alias("gh")
      deleted_iso = NaiveDateTime.to_iso8601(tombstone.deleted_at)
      updated_iso = NaiveDateTime.to_iso8601(tombstone.updated_at)

      StubClient.seed([
        %{
          "short_alias" => "gh",
          "original_url" => "https://github.com",
          "tags" => "",
          "visit_count" => 0,
          "inserted_at" => "2026-01-01T00:00:00",
          "updated_at" => updated_iso,
          "deleted_at" => deleted_iso
        }
      ])

      assert {:ok, result} = Sync.run()
      assert result.unchanged == 1
      assert result.pulled == 0
      assert result.pushed == 0
    end
  end

  describe "plan/2 (pure)" do
    test "a second sync of already-converged state is a no-op" do
      local = [
        %{
          "short_alias" => "gh",
          "original_url" => "https://github.com",
          "tags" => "",
          "visit_count" => 5,
          "inserted_at" => "2026-01-01T00:00:00",
          "updated_at" => "2026-01-01T00:00:00"
        }
      ]

      remote = local

      assert {[], [], 1} = Sync.plan(local, remote)
    end
  end
end
