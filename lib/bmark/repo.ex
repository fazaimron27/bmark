defmodule Bmark.Repo do
  use Ecto.Repo,
    otp_app: :bmark,
    adapter: Ecto.Adapters.SQLite3
end
