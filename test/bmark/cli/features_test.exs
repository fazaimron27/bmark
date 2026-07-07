defmodule Bmark.CLI.FeaturesTest do
  @moduledoc """
  Covers the feature commands/flags: `tags`, `--json` output, `list --sort`,
  `get --copy`, and the undo-friendly `rm` restore hint. The clipboard is stubbed
  via the injectable `:clipboard` env, mirroring how `open` stubs `:url_opener`.
  """
  use Bmark.DataCase, async: false

  import ExUnit.CaptureIO

  alias Bmark.CLI
  alias Bmark.Links

  setup do
    on_exit(fn ->
      Application.delete_env(:bmark, :clipboard)
    end)

    :ok
  end

  defp seed! do
    {:ok, _} =
      Links.create_link(%{
        short_alias: "gh",
        original_url: "https://github.com",
        tags: "dev,code"
      })

    {:ok, _} =
      Links.create_link(%{
        short_alias: "hn",
        original_url: "https://news.ycombinator.com",
        tags: "news"
      })

    {:ok, _} =
      Links.create_link(%{
        short_alias: "elx",
        original_url: "https://elixir-lang.org",
        tags: "dev"
      })

    :ok
  end

  # ── tags ──────────────────────────────────────────────────────────────────
  test "tags command lists distinct tags with counts, most frequent first" do
    seed!()

    output = capture_io(fn -> assert :ok = CLI.run(["tags"]) end)

    assert output =~ "TAG"
    assert output =~ "COUNT"
    # dev appears twice, so it ranks first
    assert output =~ ~r/dev\s+\|\s+2/
    assert output =~ ~r/news\s+\|\s+1/
  end

  test "tags alias tg works" do
    seed!()
    output = capture_io(fn -> assert :ok = CLI.run(["tg"]) end)
    assert output =~ "dev"
  end

  test "tags command shows a notice when there are no tags" do
    output = capture_io(fn -> assert :ok = CLI.run(["tags"]) end)
    assert output =~ "No tags yet"
  end

  test "tags --json emits an array of {tag, count} objects" do
    seed!()
    output = capture_io(fn -> assert :ok = CLI.run(["tags", "--json"]) end)

    decoded = Jason.decode!(output)
    assert %{"tag" => "dev", "count" => 2} in decoded
    assert length(decoded) == 3
  end

  # ── --json output ─────────────────────────────────────────────────────────
  test "get --json emits the full link object including tags array and timestamps" do
    seed!()
    output = capture_io(fn -> assert :ok = CLI.run(["get", "gh", "--json"]) end)

    decoded = Jason.decode!(output)
    assert decoded["short_alias"] == "gh"
    assert decoded["original_url"] == "https://github.com"
    assert decoded["tags"] == ["dev", "code"]
    assert decoded["visit_count"] == 0
    assert is_binary(decoded["inserted_at"])
    assert is_binary(decoded["updated_at"])
  end

  test "get without flags still prints just the URL" do
    seed!()
    output = capture_io(fn -> assert :ok = CLI.run(["get", "gh"]) end)
    assert String.trim(output) == "https://github.com"
  end

  test "get --json for a missing alias returns not_found" do
    output =
      capture_io(fn -> assert {:error, :not_found} = CLI.run(["get", "nope", "--json"]) end)

    assert output =~ "No link found for alias: nope"
  end

  test "list --json emits an array of link objects" do
    seed!()
    output = capture_io(fn -> assert :ok = CLI.run(["list", "--json"]) end)

    decoded = Jason.decode!(output)
    assert length(decoded) == 3
    aliases = Enum.map(decoded, & &1["short_alias"])
    assert "gh" in aliases and "hn" in aliases and "elx" in aliases
  end

  test "list --json honors filters" do
    seed!()
    output = capture_io(fn -> assert :ok = CLI.run(["list", "--tag", "news", "--json"]) end)

    decoded = Jason.decode!(output)
    assert [%{"short_alias" => "hn"}] = decoded
  end

  # ── list --sort ───────────────────────────────────────────────────────────
  test "list --sort visits orders by descending visit count" do
    {:ok, a} = Links.create_link(%{short_alias: "aaa", original_url: "https://a.example"})
    {:ok, _} = Links.create_link(%{short_alias: "bbb", original_url: "https://b.example"})
    Links.increment_visit_count(a)

    output = capture_io(fn -> assert :ok = CLI.run(["list", "--sort", "visits"]) end)
    # aaa (1 visit) should appear before bbb (0 visits)
    assert output =~ ~r/aaa.*\n.*bbb/s
  end

  test "list --sort recent orders by most-recently-updated first" do
    {:ok, _older} =
      Links.create_link(%{short_alias: "older", original_url: "https://old.example"})

    {:ok, newer} = Links.create_link(%{short_alias: "newer", original_url: "https://new.example"})
    # bump updated_at on `newer`
    {:ok, _} = Links.update_link_by_alias(newer.short_alias, tags: "fresh")

    output = capture_io(fn -> assert :ok = CLI.run(["list", "--sort", "recent"]) end)
    assert output =~ ~r/newer.*\n.*older/s
  end

  test "list rejects an invalid --sort value" do
    output =
      capture_io(fn ->
        assert {:error, :invalid_command} = CLI.run(["list", "--sort", "bogus"])
      end)

    assert output =~ "--sort must be one of: alias, visits, recent, created"
  end

  # ── get --copy ────────────────────────────────────────────────────────────
  test "get --copy copies the URL via the injected clipboard" do
    seed!()

    parent = self()

    Application.put_env(:bmark, :clipboard, fn text ->
      send(parent, {:copied, text})
      :ok
    end)

    output = capture_io(fn -> assert :ok = CLI.run(["get", "gh", "--copy"]) end)

    assert_received {:copied, "https://github.com"}
    assert output =~ "Copied to clipboard"
  end

  test "get --json --copy composes: JSON to stdout and URL to clipboard" do
    seed!()

    parent = self()

    Application.put_env(:bmark, :clipboard, fn text ->
      send(parent, {:copied, text})
      :ok
    end)

    output = capture_io(fn -> assert :ok = CLI.run(["get", "gh", "--json", "--copy"]) end)

    assert_received {:copied, "https://github.com"}
    assert Jason.decode!(hd(String.split(output, "Copied")))["short_alias"] == "gh"
  end

  test "get --copy reports copy_failed when the clipboard errors" do
    seed!()
    Application.put_env(:bmark, :clipboard, fn _ -> {:error, :no_supported_clipboard_tool} end)

    output =
      capture_io(fn -> assert {:error, :copy_failed} = CLI.run(["get", "gh", "--copy"]) end)

    assert output =~ "Failed to copy to clipboard"
  end

  # ── undo-friendly rm ──────────────────────────────────────────────────────
  test "rm prints a restore command that recreates the link with tags" do
    {:ok, _} =
      Links.create_link(%{short_alias: "tmp", original_url: "https://example.com", tags: "a,b"})

    output = capture_io(fn -> assert :ok = CLI.run(["rm", "tmp"]) end)

    assert output =~ "Removed alias: tmp"
    assert output =~ "Restore with: mix bmark add tmp https://example.com --tags a,b"
  end

  test "rm restore hint omits --tags when the link had none" do
    {:ok, _} = Links.create_link(%{short_alias: "tmp", original_url: "https://example.com"})

    output = capture_io(fn -> assert :ok = CLI.run(["rm", "tmp"]) end)

    assert output =~ "Restore with: mix bmark add tmp https://example.com"
    refute output =~ "--tags"
  end
end
