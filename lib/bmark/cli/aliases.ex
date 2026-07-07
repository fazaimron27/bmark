defmodule Bmark.CLI.Aliases do
  @moduledoc "Rewrites short command aliases (e.g. `a` → `add`, `ls` → `list`, `del`/`delete` → `rm`) to their canonical command word. The alias map is derived from `Bmark.CLI.Spec`."

  @aliases Bmark.CLI.Spec.alias_map()

  def expand([command | rest]) do
    [Map.get(@aliases, command, command) | rest]
  end

  def expand(args), do: args
end
