defmodule Bmark.CLITest do
  use Bmark.DataCase, async: false

  import ExUnit.CaptureIO

  alias Bmark.CLI
  alias Bmark.Links

  setup do
    on_exit(fn ->
      Application.delete_env(:bmark, :url_opener)
    end)

    :ok
  end

  test "add command creates a link" do
    output =
      capture_io(fn ->
        assert :ok = CLI.run(["add", "gh", "https://github.com"])
      end)

    assert output =~ "Saved gh -> https://github.com"
    assert %{short_alias: "gh"} = Links.get_link_by_alias("gh")
  end

  test "add command supports --tags and normalizes values" do
    output =
      capture_io(fn ->
        assert :ok =
                 CLI.run([
                   "add",
                   "ecto",
                   "https://hexdocs.pm/ecto",
                   "--tags",
                   "Elixir, db,elixir"
                 ])
      end)

    assert output =~ "Saved ecto -> https://hexdocs.pm/ecto"
    assert %{tags: "elixir,db"} = Links.get_link_by_alias("ecto")
  end

  test "add alias command creates a link" do
    output =
      capture_io(fn ->
        assert :ok = CLI.run(["a", "gh2", "https://github.com"])
      end)

    assert output =~ "Saved gh2 -> https://github.com"
    assert %{short_alias: "gh2"} = Links.get_link_by_alias("gh2")
  end

  test "edit command updates url and tags" do
    {:ok, _link} =
      Links.create_link(%{
        short_alias: "ecto",
        original_url: "https://hexdocs.pm/ecto",
        tags: "db"
      })

    output =
      capture_io(fn ->
        assert :ok =
                 CLI.run([
                   "edit",
                   "ecto",
                   "--url",
                   "https://hexdocs.pm/ecto_sql",
                   "--tags",
                   "Elixir, sql"
                 ])
      end)

    assert output =~ "Updated ecto -> ecto (https://hexdocs.pm/ecto_sql)"

    assert %{original_url: "https://hexdocs.pm/ecto_sql", tags: "elixir,sql"} =
             Links.get_link_by_alias("ecto")
  end

  test "edit command supports alias rename" do
    {:ok, _link} =
      Links.create_link(%{short_alias: "old", original_url: "https://example.com", tags: "ref"})

    output =
      capture_io(fn ->
        assert :ok = CLI.run(["edit", "old", "--rename", "new"])
      end)

    assert output =~ "Updated old -> new (https://example.com)"
    assert nil == Links.get_link_by_alias("old")
    assert %{short_alias: "new"} = Links.get_link_by_alias("new")
  end

  test "edit alias command works" do
    {:ok, _link} = Links.create_link(%{short_alias: "tmp", original_url: "https://example.com"})

    capture_io(fn ->
      assert :ok = CLI.run(["e", "tmp", "--url", "https://elixir-lang.org"])
    end)

    assert %{original_url: "https://elixir-lang.org"} = Links.get_link_by_alias("tmp")
  end

  test "edit command returns not found for unknown alias" do
    output =
      capture_io(fn ->
        assert {:error, :not_found} = CLI.run(["edit", "missing", "--url", "https://example.com"])
      end)

    assert output =~ "No link found for alias: missing"
  end

  test "edit not-found message reports the alias, not a leading flag" do
    output =
      capture_io(fn ->
        assert {:error, :not_found} = CLI.run(["edit", "--url", "https://example.com", "missing"])
      end)

    assert output =~ "No link found for alias: missing"
    refute output =~ "No link found for alias: --url"
  end

  test "edit command requires at least one option" do
    output =
      capture_io(fn ->
        assert {:error, :invalid_command} = CLI.run(["edit", "ecto"])
      end)

    assert output =~ "edit requires at least one option"
  end

  test "get command prints original url without incrementing visit count" do
    {:ok, link} = Links.create_link(%{short_alias: "hex", original_url: "https://hex.pm"})

    output =
      capture_io(fn ->
        assert :ok = CLI.run(["get", "hex"])
      end)

    assert output =~ "https://hex.pm"
    assert %{visit_count: 0} = Links.get_link_by_alias(link.short_alias)
  end

  test "get command returns not found for unknown alias" do
    output =
      capture_io(fn ->
        assert {:error, :not_found} = CLI.run(["get", "missing"])
      end)

    assert output =~ "No link found for alias: missing"
  end

  test "open command opens url and increments visit count" do
    {:ok, link} = Links.create_link(%{short_alias: "hex", original_url: "https://hex.pm"})

    Application.put_env(:bmark, :url_opener, fn url ->
      send(self(), {:opened, url})
      :ok
    end)

    output =
      capture_io(fn ->
        assert :ok = CLI.run(["open", "hex"])
      end)

    assert_receive {:opened, "https://hex.pm"}
    assert output =~ "Opened hex -> https://hex.pm"
    assert %{visit_count: 1} = Links.get_link_by_alias(link.short_alias)
  end

  test "open command supports --incognito option" do
    {:ok, link} = Links.create_link(%{short_alias: "hex", original_url: "https://hex.pm"})

    Application.put_env(:bmark, :url_opener, fn url, opts ->
      send(self(), {:opened, url, opts})
      :ok
    end)

    output =
      capture_io(fn ->
        assert :ok = CLI.run(["open", "--incognito", "hex"])
      end)

    assert_receive {:opened, "https://hex.pm", opts}
    assert Keyword.get(opts, :incognito) == true
    assert output =~ "Opened hex -> https://hex.pm"
    assert %{visit_count: 1} = Links.get_link_by_alias(link.short_alias)
  end

  test "open command supports -i alias for --incognito" do
    {:ok, _link} = Links.create_link(%{short_alias: "hex", original_url: "https://hex.pm"})

    Application.put_env(:bmark, :url_opener, fn _url, opts ->
      send(self(), {:incognito_alias_opts, opts})
      :ok
    end)

    capture_io(fn ->
      assert :ok = CLI.run(["open", "-i", "hex"])
    end)

    assert_receive {:incognito_alias_opts, opts}
    assert Keyword.get(opts, :incognito) == true
  end

  test "open command supports --search and opens best match" do
    {:ok, _} = Links.create_link(%{short_alias: "ecto", original_url: "https://hexdocs.pm/ecto"})

    {:ok, _} =
      Links.create_link(%{short_alias: "ecto-sql", original_url: "https://hexdocs.pm/ecto_sql"})

    Application.put_env(:bmark, :url_opener, fn url ->
      send(self(), {:opened_by_search, url})
      :ok
    end)

    output =
      capture_io(fn ->
        assert :ok = CLI.run(["open", "--search", "ecto-sql"])
      end)

    assert_receive {:opened_by_search, "https://hexdocs.pm/ecto_sql"}
    assert output =~ "Opened ecto-sql -> https://hexdocs.pm/ecto_sql"
    assert %{visit_count: 1} = Links.get_link_by_alias("ecto-sql")
  end

  test "open command shows selection menu when search has multiple matches" do
    {:ok, _} = Links.create_link(%{short_alias: "hex", original_url: "https://hex.pm"})
    {:ok, _} = Links.create_link(%{short_alias: "hexdocs", original_url: "https://hexdocs.pm"})

    Application.put_env(:bmark, :url_opener, fn url ->
      send(self(), {:opened_from_menu, url})
      :ok
    end)

    output =
      capture_io("2\n", fn ->
        assert :ok = CLI.run(["open", "--search", "hex"])
      end)

    assert output =~ "Multiple matches found for 'hex':"
    assert output =~ "1) hex"
    assert output =~ "2) hexdocs"
    assert_receive {:opened_from_menu, "https://hexdocs.pm"}
    assert %{visit_count: 1} = Links.get_link_by_alias("hexdocs")
  end

  test "open command allows cancelling search selection" do
    {:ok, _} = Links.create_link(%{short_alias: "hex", original_url: "https://hex.pm"})
    {:ok, _} = Links.create_link(%{short_alias: "hexdocs", original_url: "https://hexdocs.pm"})

    output =
      capture_io("q\n", fn ->
        assert {:error, :invalid_command} = CLI.run(["open", "--search", "hex"])
      end)

    assert output =~ "Selection cancelled"
  end

  test "open command supports --search with --incognito" do
    {:ok, _} = Links.create_link(%{short_alias: "hex", original_url: "https://hex.pm"})

    Application.put_env(:bmark, :url_opener, fn _url, opts ->
      send(self(), {:opened_search_incognito_opts, opts})
      :ok
    end)

    capture_io(fn ->
      assert :ok = CLI.run(["open", "--search", "hex", "--incognito"])
    end)

    assert_receive {:opened_search_incognito_opts, opts}
    assert Keyword.get(opts, :incognito) == true
  end

  test "open command rejects invalid selection input" do
    {:ok, _} = Links.create_link(%{short_alias: "hex", original_url: "https://hex.pm"})
    {:ok, _} = Links.create_link(%{short_alias: "hexdocs", original_url: "https://hexdocs.pm"})

    output =
      capture_io("99\n", fn ->
        assert {:error, :invalid_command} = CLI.run(["open", "--search", "hex"])
      end)

    assert output =~ "Invalid selection"
  end

  test "open command returns not found for missing search" do
    output =
      capture_io(fn ->
        assert {:error, :not_found} = CLI.run(["open", "--search", "missing"])
      end)

    assert output =~ "No link found for alias or search: missing"
  end

  test "open command returns not found for unknown alias" do
    output =
      capture_io(fn ->
        assert {:error, :not_found} = CLI.run(["open", "missing"])
      end)

    assert output =~ "No link found for alias or search: missing"
  end

  test "open command requires alias argument" do
    output =
      capture_io(fn ->
        assert {:error, :invalid_command} = CLI.run(["open", "--incognito"])
      end)

    assert output =~ "Usage: mix bmark open [--incognito] <short_alias> | --search <text>"
  end

  test "open command rejects alias with --search" do
    output =
      capture_io(fn ->
        assert {:error, :invalid_command} = CLI.run(["open", "hex", "--search", "ecto"])
      end)

    assert output =~ "Usage: mix bmark open [--incognito] <short_alias> | --search <text>"
  end

  test "open command rejects empty --search" do
    output =
      capture_io(fn ->
        assert {:error, :invalid_command} = CLI.run(["open", "--search", "   "])
      end)

    assert output =~ "--search cannot be empty"
  end

  test "open command returns open_failed when opener fails" do
    {:ok, link} =
      Links.create_link(%{short_alias: "docs", original_url: "https://elixir-lang.org"})

    Application.put_env(:bmark, :url_opener, fn _url ->
      {:error, :denied}
    end)

    output =
      capture_io(fn ->
        assert {:error, :open_failed} = CLI.run(["open", "docs"])
      end)

    assert output =~ "Failed to open link"
    assert %{visit_count: 0} = Links.get_link_by_alias(link.short_alias)
  end

  test "rm command deletes an existing alias" do
    {:ok, _link} = Links.create_link(%{short_alias: "tmp", original_url: "https://example.com"})

    output =
      capture_io(fn ->
        assert :ok = CLI.run(["rm", "tmp"])
      end)

    assert output =~ "Removed alias: tmp"
    assert nil == Links.get_link_by_alias("tmp")
  end

  test "rm command returns not found for unknown alias" do
    output =
      capture_io(fn ->
        assert {:error, :not_found} = CLI.run(["rm", "missing"])
      end)

    assert output =~ "No link found for alias: missing"
  end

  test "rm --force hard-deletes without leaving a tombstone" do
    {:ok, _link} = Links.create_link(%{short_alias: "tmp", original_url: "https://example.com"})

    output =
      capture_io(fn ->
        assert :ok = CLI.run(["rm", "--force", "tmp"])
      end)

    assert output =~ "Force-removed alias: tmp"
    assert nil == Links.get_link_by_alias("tmp")
    assert 0 == Links.count_tombstones()
  end

  test "purge command reports local-only when no Turso target is set" do
    Application.delete_env(:bmark, :turso)
    System.delete_env("TURSO_DATABASE_URL")
    System.delete_env("TURSO_AUTH_TOKEN")

    {:ok, _} = Links.create_link(%{short_alias: "tmp", original_url: "https://example.com"})
    {:ok, _} = Links.delete_link_by_alias("tmp")

    output =
      capture_io(fn ->
        assert :ok = CLI.run(["purge"])
      end)

    assert output =~ "Purge completed: local=1, remote=skipped (not configured)"
    assert 0 == Links.count_tombstones()
  end

  test "list command prints all links in alias order" do
    {:ok, _} = Links.create_link(%{short_alias: "zeta", original_url: "https://z.example"})
    {:ok, _} = Links.create_link(%{short_alias: "alpha", original_url: "https://a.example"})

    output =
      capture_io(fn ->
        assert :ok = CLI.run(["list"])
      end)

    assert output =~ "ALIAS"
    assert output =~ "URL"
    assert output =~ "VISITS"

    lines = String.split(output, "\n", trim: true)
    assert Enum.at(lines, 2) =~ "alpha"
    assert Enum.at(lines, 3) =~ "zeta"
  end

  test "list command truncates long URLs in output" do
    long_url =
      "https://example.com/this/is/a/very/long/path/that/should/be/truncated/for/consistent/output"

    {:ok, _} = Links.create_link(%{short_alias: "long", original_url: long_url})

    output =
      capture_io(fn ->
        assert :ok = CLI.run(["list"])
      end)

    expected_short = String.slice(long_url, 0, 57) <> "..."

    assert output =~ expected_short
    refute output =~ long_url
  end

  test "list command supports --prefix filter" do
    {:ok, _} = Links.create_link(%{short_alias: "alpha", original_url: "https://a.example"})
    {:ok, _} = Links.create_link(%{short_alias: "beta", original_url: "https://b.example"})

    output =
      capture_io(fn ->
        assert :ok = CLI.run(["list", "--prefix", "al"])
      end)

    assert output =~ "alpha"
    refute output =~ "beta"
  end

  test "list command supports --top filter ordered by visit count desc" do
    {:ok, alpha} = Links.create_link(%{short_alias: "alpha", original_url: "https://a.example"})
    {:ok, beta} = Links.create_link(%{short_alias: "beta", original_url: "https://b.example"})
    {:ok, gamma} = Links.create_link(%{short_alias: "gamma", original_url: "https://g.example"})

    Links.increment_visit_count(alpha)
    Links.increment_visit_count(alpha)
    Links.increment_visit_count(beta)
    Links.increment_visit_count(gamma)
    Links.increment_visit_count(gamma)
    Links.increment_visit_count(gamma)

    output =
      capture_io(fn ->
        assert :ok = CLI.run(["list", "--top", "2"])
      end)

    assert output =~ "gamma"
    assert output =~ "alpha"
    refute output =~ "beta"

    lines = String.split(output, "\n", trim: true)
    assert Enum.at(lines, 2) =~ "gamma"
    assert Enum.at(lines, 3) =~ "alpha"
  end

  test "list command supports --tag filter" do
    {:ok, _} =
      Links.create_link(%{
        short_alias: "ecto",
        original_url: "https://hexdocs.pm/ecto",
        tags: "elixir,db"
      })

    {:ok, _} =
      Links.create_link(%{
        short_alias: "hn",
        original_url: "https://news.ycombinator.com",
        tags: "news"
      })

    output =
      capture_io(fn ->
        assert :ok = CLI.run(["list", "--tag", "elixir"])
      end)

    assert output =~ "ecto"
    refute output =~ "hn"
  end

  test "list command supports --search filter" do
    {:ok, _} =
      Links.create_link(%{
        short_alias: "ecto",
        original_url: "https://hexdocs.pm/ecto",
        tags: "elixir,db"
      })

    {:ok, _} =
      Links.create_link(%{
        short_alias: "hn",
        original_url: "https://news.ycombinator.com",
        tags: "news"
      })

    output =
      capture_io(fn ->
        assert :ok = CLI.run(["list", "--search", "hexdocs"])
      end)

    assert output =~ "ecto"
    refute output =~ "hn"
  end

  test "list alias command works" do
    {:ok, _} = Links.create_link(%{short_alias: "alpha", original_url: "https://a.example"})

    output =
      capture_io(fn ->
        assert :ok = CLI.run(["ls"])
      end)

    assert output =~ "ALIAS"
    assert output =~ "alpha"
  end

  test "help command prints polished usage" do
    output =
      capture_io(fn ->
        assert :ok = CLI.run(["help"])
      end)

    assert output =~ "bmark - local bookmark manager"

    assert output =~
             "mix bmark list [--prefix <alias_prefix>] [--tag <tag>] [--search <text>] [--top <count>]"

    assert output =~ "Aliases:"
  end

  test "invalid list options show usage error" do
    output =
      capture_io(fn ->
        assert {:error, :invalid_command} = CLI.run(["list", "--top", "0"])
      end)

    assert output =~ "--top must be a positive integer"
  end

  test "list command rejects empty --tag" do
    output =
      capture_io(fn ->
        assert {:error, :invalid_command} = CLI.run(["list", "--tag", "   "])
      end)

    assert output =~ "--tag cannot be empty"
  end

  test "list command rejects empty --search" do
    output =
      capture_io(fn ->
        assert {:error, :invalid_command} = CLI.run(["list", "--search", " "])
      end)

    assert output =~ "--search cannot be empty"
  end

  test "list command shows empty message when no links exist" do
    output =
      capture_io(fn ->
        assert :ok = CLI.run(["list"])
      end)

    assert output =~ "No bookmarks saved yet"
  end

  test "export command writes links to JSON file" do
    {:ok, _} =
      Links.create_link(%{
        short_alias: "ecto",
        original_url: "https://hexdocs.pm/ecto",
        tags: "elixir,db"
      })

    export_path =
      Path.join(System.tmp_dir!(), "bmark-export-#{System.unique_integer([:positive])}.json")

    on_exit(fn ->
      File.rm(export_path)
    end)

    output =
      capture_io(fn ->
        assert :ok = CLI.run(["export", export_path])
      end)

    assert output =~ "Exported 1 links to"

    decoded =
      export_path
      |> File.read!()
      |> Jason.decode!()

    assert is_list(decoded["links"])
    assert Enum.any?(decoded["links"], &(&1["short_alias"] == "ecto"))
  end

  test "import command creates links from JSON file" do
    import_path =
      Path.join(System.tmp_dir!(), "bmark-import-#{System.unique_integer([:positive])}.json")

    payload =
      Jason.encode!(%{
        "links" => [
          %{
            "short_alias" => "hex",
            "original_url" => "https://hex.pm",
            "tags" => "Elixir, Package",
            "visit_count" => 3
          }
        ]
      })

    File.write!(import_path, payload)

    on_exit(fn ->
      File.rm(import_path)
    end)

    output =
      capture_io(fn ->
        assert :ok = CLI.run(["import", import_path])
      end)

    assert output =~ "Import completed: created=1, updated=0, skipped=0, failed=0"

    assert %{original_url: "https://hex.pm", tags: "elixir,package", visit_count: 3} =
             Links.get_link_by_alias("hex")
  end

  test "import command supports upsert mode" do
    {:ok, _} =
      Links.create_link(%{
        short_alias: "hex",
        original_url: "https://old.example",
        tags: "old",
        visit_count: 1
      })

    import_path =
      Path.join(
        System.tmp_dir!(),
        "bmark-import-upsert-#{System.unique_integer([:positive])}.json"
      )

    payload =
      Jason.encode!([
        %{
          "short_alias" => "hex",
          "original_url" => "https://hex.pm",
          "tags" => "elixir",
          "visit_count" => 9
        }
      ])

    File.write!(import_path, payload)

    on_exit(fn ->
      File.rm(import_path)
    end)

    output =
      capture_io(fn ->
        assert :ok = CLI.run(["import", import_path, "--mode", "upsert"])
      end)

    assert output =~ "Import completed: created=0, updated=1, skipped=0, failed=0"

    assert %{original_url: "https://hex.pm", tags: "elixir", visit_count: 9} =
             Links.get_link_by_alias("hex")
  end

  test "import command supports dry-run mode without persisting changes" do
    import_path =
      Path.join(
        System.tmp_dir!(),
        "bmark-import-dry-run-#{System.unique_integer([:positive])}.json"
      )

    payload =
      Jason.encode!([
        %{
          "short_alias" => "preview",
          "original_url" => "https://preview.example",
          "tags" => "draft",
          "visit_count" => 2
        }
      ])

    File.write!(import_path, payload)

    on_exit(fn ->
      File.rm(import_path)
    end)

    output =
      capture_io(fn ->
        assert :ok = CLI.run(["import", import_path, "--dry-run"])
      end)

    assert output =~ "Preview:"
    assert output =~ "ALIAS"
    assert output =~ "URL"
    assert output =~ "TAGS"
    assert output =~ "VISITS"
    assert output =~ "preview"
    assert output =~ "https://preview.example"
    assert output =~ "draft"
    assert output =~ "Dry run import completed: created=1, updated=0, skipped=0, failed=0"
    assert nil == Links.get_link_by_alias("preview")
  end

  test "import dry-run counts duplicate aliases within the file like a real import" do
    import_path =
      Path.join(
        System.tmp_dir!(),
        "bmark-import-dry-dup-#{System.unique_integer([:positive])}.json"
      )

    payload =
      Jason.encode!([
        %{"short_alias" => "dup", "original_url" => "https://one.example"},
        %{"short_alias" => "dup", "original_url" => "https://two.example"}
      ])

    File.write!(import_path, payload)
    on_exit(fn -> File.rm(import_path) end)

    output =
      capture_io(fn ->
        assert :ok = CLI.run(["import", import_path, "--dry-run"])
      end)

    # The second "dup" is no longer new, so it is skipped (default mode), not
    # counted as a second create.
    assert output =~ "Dry run import completed: created=1, updated=0, skipped=1, failed=0"
    assert nil == Links.get_link_by_alias("dup")
  end

  test "import dry-run counts duplicate aliases as updates under upsert mode" do
    import_path =
      Path.join(
        System.tmp_dir!(),
        "bmark-import-dry-dup-upsert-#{System.unique_integer([:positive])}.json"
      )

    payload =
      Jason.encode!([
        %{"short_alias" => "dup", "original_url" => "https://one.example"},
        %{"short_alias" => "dup", "original_url" => "https://two.example"}
      ])

    File.write!(import_path, payload)
    on_exit(fn -> File.rm(import_path) end)

    output =
      capture_io(fn ->
        assert :ok = CLI.run(["import", import_path, "--dry-run", "--mode", "upsert"])
      end)

    assert output =~ "Dry run import completed: created=1, updated=1, skipped=0, failed=0"
    assert nil == Links.get_link_by_alias("dup")
  end

  test "backup command creates timestamped file" do
    {:ok, _} = Links.create_link(%{short_alias: "hex", original_url: "https://hex.pm"})

    backup_dir =
      Path.join(System.tmp_dir!(), "bmark-backup-#{System.unique_integer([:positive])}")

    on_exit(fn ->
      File.rm_rf(backup_dir)
    end)

    output =
      capture_io(fn ->
        assert :ok = CLI.run(["backup", "--dir", backup_dir])
      end)

    assert output =~ "Backup saved (1 links):"

    assert {:ok, files} = File.ls(backup_dir)
    assert length(files) == 1
    assert hd(files) =~ "bmark-backup-"
    assert hd(files) =~ ".json"
  end

  test "sync command reports it is not configured when no Turso target is set" do
    Application.delete_env(:bmark, :turso)
    System.delete_env("TURSO_DATABASE_URL")
    System.delete_env("TURSO_AUTH_TOKEN")

    output =
      capture_io(fn ->
        assert {:error, :not_configured} = CLI.run(["sync"])
      end)

    assert output =~ "Turso sync is not configured"
  end

  test "sync command prints a summary using the stub client" do
    {:ok, agent} = Agent.start_link(fn -> %{} end)
    Application.put_env(:bmark, :turso_stub_agent, agent)
    Application.put_env(:bmark, :turso_client, Bmark.Turso.StubClient)
    Application.put_env(:bmark, :turso, url: "https://test.turso.io", auth_token: "tok")

    on_exit(fn ->
      Application.delete_env(:bmark, :turso_stub_agent)
      Application.delete_env(:bmark, :turso_client)
      Application.delete_env(:bmark, :turso)
    end)

    {:ok, _} = Links.create_link(%{short_alias: "gh", original_url: "https://github.com"})

    output =
      capture_io(fn ->
        assert :ok = CLI.run(["sync"])
      end)

    assert output =~ "Sync completed: pulled=0, pushed=1, unchanged=0"
  end

  test "completion command prints fish script" do
    output =
      capture_io(fn ->
        assert :ok = CLI.run(["completion", "fish"])
      end)

    assert output =~ "function __fish_bmark_mix_needs_subcommand"
    assert output =~ "function __fish_bmark_direct_needs_subcommand"
    assert output =~ "function __fish_bmark_aliases"
    assert output =~ "complete -c mix"
    assert output =~ "complete -c bmark"
    assert output =~ "-a 'add'"
    assert output =~ "Saved alias"
  end

  test "completion alias command prints fish script" do
    output =
      capture_io(fn ->
        assert :ok = CLI.run(["c", "fish"])
      end)

    assert output =~ "function __fish_bmark_mix_is_subcommand"
    assert output =~ "-a 'fish'"
  end

  test "completion command rejects unsupported shell" do
    output =
      capture_io(fn ->
        assert {:error, :invalid_command} = CLI.run(["completion", "bash"])
      end)

    assert output =~ "Usage: mix bmark completion fish"
  end
end
