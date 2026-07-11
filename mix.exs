defmodule Bmark.MixProject do
  use Mix.Project

  def project do
    [
      app: :bmark,
      version: "0.1.0",
      elixir: "~> 1.18",
      start_permanent: Mix.env() == :prod,
      ecto_repos: [Bmark.Repo],
      deps: deps()
    ]
  end

  # Run "mix help compile.app" to learn about applications.
  def application do
    [
      extra_applications: [:logger],
      mod: {Bmark.Application, []}
    ]
  end

  # Run "mix help deps" to learn about dependencies.
  defp deps do
    [
      {:ecto_sql, "~> 3.13"},
      {:ecto_sqlite3, "~> 0.21"},
      {:jason, "~> 1.4"},
      {:req, "~> 0.5"},
      {:dotenvy, "~> 1.0"},
      {:argon2_elixir, "~> 4.0"}
    ]
  end
end
