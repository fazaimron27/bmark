defmodule Bmark.Repo do
  @moduledoc false

  use Ecto.Repo,
    otp_app: :bmark,
    adapter: Ecto.Adapters.SQLite3
end
