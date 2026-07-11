defmodule Bmark.Env do
  @moduledoc """
  Loads environment variables from a local `.env` file for the `mix bmark` CLI.

  Called once from `Mix.Tasks.Bmark.run/1` so credentials for cloud sync (see
  `Bmark.Turso.Config`) can live in a `.env` file instead of being exported by
  hand. Uses `Dotenvy` to parse the files.

  Precedence, lowest to highest: `.env` < `.env.local` < the real process
  environment. Concretely, a `.env` value is only applied when the variable is
  **not already set** in the environment, so anything you `export` (or that CI
  provides) always wins and tests stay hermetic. Missing files are ignored.

  `.env` is meant to be committed as a template (or left out); `.env.local`
  holds personal secrets and is gitignored.
  """

  @files [".env", ".env.local"]

  @doc """
  Loads `.env`/`.env.local` (if present) into the process environment without
  overwriting already-set variables. Returns `:ok`.
  """
  def load(files \\ @files) do
    files
    |> Dotenvy.source!(side_effect: false, require_files: false)
    |> Enum.each(fn {key, value} ->
      if System.get_env(key) == nil, do: System.put_env(key, value)
    end)

    :ok
  end
end
