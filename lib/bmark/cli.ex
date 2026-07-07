defmodule Bmark.CLI do
  @moduledoc """
  Entry point for the CLI pipeline, invoked from `Mix.Tasks.Bmark`.

  Expands short command aliases (`Bmark.CLI.Aliases`) and then dispatches to
  `Bmark.CLI.Commands`.
  """

  alias Bmark.CLI.Aliases
  alias Bmark.CLI.Commands

  @doc "Runs a raw `mix bmark` argument list through alias expansion and command dispatch."
  def run(args) do
    args
    |> Aliases.expand()
    |> Commands.run()
  end
end
