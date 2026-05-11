defmodule Bmark.CLI.Aliases do
  @aliases %{
    "a" => "add",
    "g" => "get",
    "o" => "open",
    "r" => "rm",
    "e" => "edit",
    "del" => "rm",
    "delete" => "rm",
    "ls" => "list",
    "ex" => "export",
    "im" => "import",
    "bk" => "backup",
    "c" => "completion"
  }

  def expand([command | rest]) do
    [Map.get(@aliases, command, command) | rest]
  end

  def expand(args), do: args
end
