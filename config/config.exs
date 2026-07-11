import Config

config :bmark,
  ecto_repos: [Bmark.Repo]

config :bmark, Bmark.Repo,
  adapter: Ecto.Adapters.SQLite3,
  database: Path.join(System.user_home!(), ".config/bmark/database.sqlite3"),
  pool_size: 5

# Optional cloud sync (`mix bmark sync`). The local database above stays the
# source of truth; the remote Turso database is only contacted when you run a
# sync. Configure it at runtime via the TURSO_DATABASE_URL and TURSO_AUTH_TOKEN
# environment variables (see Bmark.Turso.Config) — no secrets are compiled in.

import_config "#{config_env()}.exs"
