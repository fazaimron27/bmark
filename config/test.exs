import Config

config :bmark, Bmark.Repo,
  adapter: Ecto.Adapters.SQLite3,
  database: Path.join(System.tmp_dir!(), "bmark_test.sqlite3"),
  pool: Ecto.Adapters.SQL.Sandbox,
  pool_size: 5
