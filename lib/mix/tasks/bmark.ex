defmodule Mix.Tasks.Bmark do
  use Mix.Task

  @shortdoc "Local bookmark commands"
  @requirements ["app.start"]

  @moduledoc """
  Local bookmark commands.

      mix bmark add <short_alias> <original_url> [--tags <comma_separated_tags>]
      mix bmark edit <short_alias> [--url <original_url>] [--tags <comma_separated_tags>] [--rename <new_alias>]
      mix bmark get <short_alias>
      mix bmark open [--incognito] <short_alias>
      mix bmark open [--incognito] --search <text>
      mix bmark rm <short_alias>
      mix bmark list [--prefix <alias_prefix>] [--tag <tag>] [--search <text>] [--top <count>]
      mix bmark export <file_path>
      mix bmark import <file_path> [--mode <skip|upsert>] [--dry-run]
      mix bmark backup [--dir <directory>]
      mix bmark completion fish
      mix bmark help

    Aliases:

      mix bmark a <short_alias> <original_url>
      mix bmark e <short_alias> [--url <original_url>] [--tags <comma_separated_tags>] [--rename <new_alias>]
      mix bmark g <short_alias>
      mix bmark o <short_alias>
      mix bmark r <short_alias>
      mix bmark ls
        mix bmark ex <file_path>
          mix bmark im <file_path>
        mix bmark bk
      mix bmark c fish
  """

  @impl Mix.Task
  def run(args) do
    Bmark.CLI.run(args)
    :ok
  end
end
