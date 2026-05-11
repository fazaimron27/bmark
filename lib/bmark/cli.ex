defmodule Bmark.CLI do
  alias Bmark.CLI.Aliases
  alias Bmark.CLI.Commands
  alias Bmark.CLI.Opening

  def run(args) do
    args
    |> Aliases.expand()
    |> Commands.run()
  end

  def default_open_url(url) do
    Opening.default_open_url(url)
  end

  def default_open_url(url, opts) do
    Opening.default_open_url(url, opts)
  end
end
