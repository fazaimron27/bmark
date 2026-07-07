defmodule Bmark.CLI.Help do
  @moduledoc "Renders the `mix bmark help` usage text and the invalid-command fallback. Usage/alias lines are derived from `Bmark.CLI.Spec`."

  alias Bmark.CLI.Spec

  @doc "Prints the usage/aliases help and returns `result` unchanged (so callers pass through `:ok` or an error)."
  def print(result) do
    IO.puts("bmark - local bookmark manager")
    IO.puts("")
    IO.puts("Usage:")
    Enum.each(Spec.usage_lines(), fn usage -> IO.puts("  mix bmark #{usage}") end)
    IO.puts("")
    IO.puts("Aliases:")
    IO.puts("  #{Spec.aliases_line()}")

    result
  end

  @doc "Prints the help text and returns `{:error, :invalid_command}` for unrecognized commands."
  def invalid_command do
    print({:error, :invalid_command})
  end
end
