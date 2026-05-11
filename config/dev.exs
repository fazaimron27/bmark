import Config

config :bmark, Bmark.Repo,
  adapter: Ecto.Adapters.SQLite3,
  database: Path.join(System.user_home!(), ".config/bmark/database.sqlite3"),
  log: false,
  pool_size: 5
