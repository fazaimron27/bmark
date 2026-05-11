import Config

config :bmark,
  ecto_repos: [Bmark.Repo]

config :bmark, Bmark.Repo,
  adapter: Ecto.Adapters.SQLite3,
  database: Path.join(System.user_home!(), ".config/bmark/database.sqlite3"),
  pool_size: 5

import_config "#{config_env()}.exs"
