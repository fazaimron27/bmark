import Config

# Inherits adapter and pool_size from config/config.exs; overrides the
# database path and uses the SQL Sandbox so tests roll back per test.
config :bmark, Bmark.Repo,
  database: Path.join(System.tmp_dir!(), "bmark_test.sqlite3"),
  pool: Ecto.Adapters.SQL.Sandbox,
  log: false
