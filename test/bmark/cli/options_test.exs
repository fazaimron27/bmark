defmodule Bmark.CLI.OptionsTest do
  use ExUnit.Case, async: true

  import ExUnit.CaptureIO

  alias Bmark.CLI.Options

  test "parse_add_options returns parsed args and opts" do
    assert {:ok, {"gh", "https://github.com", opts}} =
             Options.parse_add_options(["gh", "https://github.com", "--tags", "elixir,db"], fn ->
               {:error, :invalid_command}
             end)

    assert opts[:tags] == "elixir,db"
  end

  test "parse_add_options calls invalid handler for invalid flags" do
    output =
      capture_io(fn ->
        assert {:error, :invalid_command} =
                 Options.parse_add_options(["--bad", "1"], fn -> {:error, :invalid_command} end)
      end)

    assert output =~ "Invalid add options"
  end

  test "parse_list_options validates top" do
    output =
      capture_io(fn ->
        assert {:error, :invalid_command} =
                 Options.parse_list_options(["--top", "0"], fn -> {:error, :invalid_command} end)
      end)

    assert output =~ "--top must be a positive integer"
  end

  test "parse_edit_options normalizes tags and rename" do
    assert {:ok, {"ecto", attrs}} =
             Options.parse_edit_options(
               ["ecto", "--tags", "Elixir, db,elixir", "--rename", "ecto2"],
               fn -> {:error, :invalid_command} end
             )

    assert attrs[:tags] == "elixir,db"
    assert attrs[:short_alias] == "ecto2"
  end

  test "parse_open_options supports search mode" do
    assert {:ok, {{:search, "ecto"}, opts}} =
             Options.parse_open_options(["--search", "ecto", "--incognito"], fn ->
               {:error, :invalid_command}
             end)

    assert opts[:incognito] == true
    refute Keyword.has_key?(opts, :search)
  end

  test "parse_open_options supports alias mode" do
    assert {:ok, {{:alias, "hex"}, opts}} =
             Options.parse_open_options(["-i", "hex"], fn -> {:error, :invalid_command} end)

    assert opts[:incognito] == true
  end

  test "parse_import_options supports mode" do
    assert {:ok, {"links.json", opts}} =
             Options.parse_import_options(["links.json", "--mode", "upsert"], fn ->
               {:error, :invalid_command}
             end)

    assert opts[:mode] == :upsert
  end

  test "parse_import_options supports dry-run" do
    assert {:ok, {"links.json", opts}} =
             Options.parse_import_options(["links.json", "--dry-run"], fn ->
               {:error, :invalid_command}
             end)

    assert opts[:dry_run] == true
    assert opts[:mode] == :skip
  end

  test "parse_import_options rejects invalid mode" do
    output =
      capture_io(fn ->
        assert {:error, :invalid_command} =
                 Options.parse_import_options(["links.json", "--mode", "replace"], fn ->
                   {:error, :invalid_command}
                 end)
      end)

    assert output =~ "--mode must be either 'skip' or 'upsert'"
  end

  test "parse_backup_options supports --dir" do
    assert {:ok, opts} =
             Options.parse_backup_options(["--dir", "tmp/backups"], fn ->
               {:error, :invalid_command}
             end)

    assert opts[:dir] == "tmp/backups"
  end

  test "parse_sync_options defaults to no flags" do
    assert {:ok, opts} = Options.parse_sync_options([], fn -> {:error, :invalid_command} end)
    refute Keyword.get(opts, :dry_run, false)
  end

  test "parse_sync_options supports --dry-run" do
    assert {:ok, opts} =
             Options.parse_sync_options(["--dry-run"], fn -> {:error, :invalid_command} end)

    assert opts[:dry_run] == true
  end

  test "parse_sync_options rejects positional arguments" do
    output =
      capture_io(fn ->
        assert {:error, :invalid_command} =
                 Options.parse_sync_options(["extra"], fn -> {:error, :invalid_command} end)
      end)

    assert output =~ "Usage: mix bmark sync [--dry-run]"
  end

  test "parse_rm_options returns the alias with force defaulting off" do
    assert {:ok, {"gh", opts}} =
             Options.parse_rm_options(["gh"], fn -> {:error, :invalid_command} end)

    refute Keyword.get(opts, :force, false)
  end

  test "parse_rm_options supports --force" do
    assert {:ok, {"gh", opts}} =
             Options.parse_rm_options(["--force", "gh"], fn -> {:error, :invalid_command} end)

    assert opts[:force] == true
  end

  test "parse_rm_options requires exactly one alias" do
    output =
      capture_io(fn ->
        assert {:error, :invalid_command} =
                 Options.parse_rm_options([], fn -> {:error, :invalid_command} end)
      end)

    assert output =~ "Usage: mix bmark rm [--force] <short_alias>"
  end

  test "parse_purge_options supports --dry-run and rejects positionals" do
    assert {:ok, opts} =
             Options.parse_purge_options(["--dry-run"], fn -> {:error, :invalid_command} end)

    assert opts[:dry_run] == true

    output =
      capture_io(fn ->
        assert {:error, :invalid_command} =
                 Options.parse_purge_options(["x"], fn -> {:error, :invalid_command} end)
      end)

    assert output =~ "Usage: mix bmark purge [--dry-run]"
  end
end
