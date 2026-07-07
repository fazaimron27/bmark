import Config

# Inherits adapter and database from config/config.exs.
config :bmark, Bmark.Repo, pool_size: 10
