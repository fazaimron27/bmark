defmodule Bmark.CLI.Options do
  alias Bmark.CLI.Helpers

  @add_switches [tags: :string]
  @add_aliases [T: :tags]
  @edit_switches [url: :string, tags: :string, rename: :string]
  @edit_aliases [u: :url, T: :tags, r: :rename]
  @list_switches [prefix: :string, top: :integer, tag: :string, search: :string]
  @list_aliases [p: :prefix, t: :top, T: :tag, s: :search]
  @open_switches [incognito: :boolean, search: :string]
  @open_aliases [i: :incognito, s: :search]
  @import_switches [mode: :string, dry_run: :boolean]
  @import_aliases [m: :mode, n: :dry_run]
  @backup_switches [dir: :string]
  @backup_aliases [d: :dir]

  def parse_add_options(args, invalid_command_handler) do
    {opts, rest, invalid} =
      OptionParser.parse(args, strict: @add_switches, aliases: @add_aliases)

    cond do
      invalid != [] ->
        IO.puts("Invalid add options")
        invalid_command_handler.()

      length(rest) != 2 ->
        IO.puts(
          "Usage: mix bmark add <short_alias> <original_url> [--tags <comma_separated_tags>]"
        )

        {:error, :invalid_command}

      true ->
        [short_alias, original_url] = rest
        {:ok, {short_alias, original_url, opts}}
    end
  end

  def parse_list_options(args, invalid_command_handler) do
    {opts, rest, invalid} =
      OptionParser.parse(args, strict: @list_switches, aliases: @list_aliases)

    cond do
      invalid != [] ->
        IO.puts("Invalid list options")
        invalid_command_handler.()

      rest != [] ->
        IO.puts("Unexpected list arguments: #{Enum.join(rest, " ")}")
        invalid_command_handler.()

      Keyword.has_key?(opts, :top) and opts[:top] <= 0 ->
        IO.puts("--top must be a positive integer")
        {:error, :invalid_command}

      Keyword.has_key?(opts, :tag) and String.trim(opts[:tag]) == "" ->
        IO.puts("--tag cannot be empty")
        {:error, :invalid_command}

      Keyword.has_key?(opts, :search) and String.trim(opts[:search]) == "" ->
        IO.puts("--search cannot be empty")
        {:error, :invalid_command}

      true ->
        {:ok, opts}
    end
  end

  def parse_edit_options(args, invalid_command_handler) do
    {opts, rest, invalid} =
      OptionParser.parse(args, strict: @edit_switches, aliases: @edit_aliases)

    cond do
      invalid != [] ->
        IO.puts("Invalid edit options")
        invalid_command_handler.()

      length(rest) != 1 ->
        IO.puts(
          "Usage: mix bmark edit <short_alias> [--url <original_url>] [--tags <comma_separated_tags>] [--rename <new_alias>]"
        )

        {:error, :invalid_command}

      opts == [] ->
        IO.puts("edit requires at least one option: --url, --tags, or --rename")
        {:error, :invalid_command}

      Keyword.has_key?(opts, :url) and String.trim(opts[:url]) == "" ->
        IO.puts("--url cannot be empty")
        {:error, :invalid_command}

      Keyword.has_key?(opts, :tags) and String.trim(opts[:tags]) == "" ->
        IO.puts("--tags cannot be empty")
        {:error, :invalid_command}

      Keyword.has_key?(opts, :rename) and String.trim(opts[:rename]) == "" ->
        IO.puts("--rename cannot be empty")
        {:error, :invalid_command}

      true ->
        [short_alias] = rest

        attrs =
          []
          |> Helpers.maybe_put_attr(:original_url, Keyword.get(opts, :url))
          |> Helpers.maybe_put_attr(:tags, Helpers.normalize_tags(Keyword.get(opts, :tags)))
          |> Helpers.maybe_put_attr(:short_alias, Keyword.get(opts, :rename))

        {:ok, {short_alias, attrs}}
    end
  end

  def parse_open_options(args, invalid_command_handler) do
    {opts, rest, invalid} =
      OptionParser.parse(args, strict: @open_switches, aliases: @open_aliases)

    search = Keyword.get(opts, :search)

    cond do
      invalid != [] ->
        IO.puts("Invalid open options")
        invalid_command_handler.()

      is_binary(search) and String.trim(search) == "" ->
        IO.puts("--search cannot be empty")
        {:error, :invalid_command}

      is_binary(search) and rest != [] ->
        IO.puts("Usage: mix bmark open [--incognito] <short_alias> | --search <text>")
        {:error, :invalid_command}

      is_binary(search) ->
        {:ok, {{:search, search}, Keyword.delete(opts, :search)}}

      length(rest) != 1 ->
        IO.puts("Usage: mix bmark open [--incognito] <short_alias> | --search <text>")
        {:error, :invalid_command}

      true ->
        {:ok, {{:alias, hd(rest)}, opts}}
    end
  end

  def parse_export_options(args, _invalid_command_handler) do
    case args do
      [file_path] ->
        {:ok, file_path}

      _ ->
        IO.puts("Usage: mix bmark export <file_path>")
        {:error, :invalid_command}
    end
  end

  def parse_import_options(args, invalid_command_handler) do
    {opts, rest, invalid} =
      OptionParser.parse(args, strict: @import_switches, aliases: @import_aliases)

    mode = Keyword.get(opts, :mode, "skip")

    cond do
      invalid != [] ->
        IO.puts("Invalid import options")
        invalid_command_handler.()

      length(rest) != 1 ->
        IO.puts("Usage: mix bmark import <file_path> [--mode <skip|upsert>]")
        {:error, :invalid_command}

      mode not in ["skip", "upsert"] ->
        IO.puts("--mode must be either 'skip' or 'upsert'")
        {:error, :invalid_command}

      true ->
        {:ok,
         {hd(rest), [mode: String.to_atom(mode), dry_run: Keyword.get(opts, :dry_run, false)]}}
    end
  end

  def parse_backup_options(args, invalid_command_handler) do
    {opts, rest, invalid} =
      OptionParser.parse(args, strict: @backup_switches, aliases: @backup_aliases)

    dir = Keyword.get(opts, :dir, "backups")

    cond do
      invalid != [] ->
        IO.puts("Invalid backup options")
        invalid_command_handler.()

      rest != [] ->
        IO.puts("Usage: mix bmark backup [--dir <directory>]")
        {:error, :invalid_command}

      String.trim(dir) == "" ->
        IO.puts("--dir cannot be empty")
        {:error, :invalid_command}

      true ->
        {:ok, [dir: dir]}
    end
  end
end
