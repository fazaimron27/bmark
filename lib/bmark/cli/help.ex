defmodule Bmark.CLI.Help do
  def print(result) do
    IO.puts("bmark - local bookmark manager")
    IO.puts("")
    IO.puts("Usage:")
    IO.puts("  mix bmark add <short_alias> <original_url> [--tags <comma_separated_tags>]")

    IO.puts(
      "  mix bmark edit <short_alias> [--url <original_url>] [--tags <comma_separated_tags>] [--rename <new_alias>]"
    )

    IO.puts("  mix bmark get <short_alias>")
    IO.puts("  mix bmark open [--incognito] <short_alias>")
    IO.puts("  mix bmark open [--incognito] --search <text>")
    IO.puts("  mix bmark rm <short_alias>")

    IO.puts(
      "  mix bmark list [--prefix <alias_prefix>] [--tag <tag>] [--search <text>] [--top <count>]"
    )

    IO.puts("  mix bmark export <file_path>")
    IO.puts("  mix bmark import <file_path> [--mode <skip|upsert>] [--dry-run]")
    IO.puts("  mix bmark backup [--dir <directory>]")
    IO.puts("  mix bmark completion fish")

    IO.puts("  mix bmark help")
    IO.puts("")
    IO.puts("Aliases:")

    IO.puts(
      "  a => add, e => edit, g => get, o => open, r|del|delete => rm, ls => list, ex => export, im => import, bk => backup, c => completion"
    )

    result
  end

  def invalid_command do
    print({:error, :invalid_command})
  end
end
