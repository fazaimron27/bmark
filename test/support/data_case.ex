defmodule Bmark.DataCase do
  use ExUnit.CaseTemplate

  using do
    quote do
      alias Bmark.Repo

      import Ecto
      import Ecto.Changeset
      import Ecto.Query
      import Bmark.DataCase
    end
  end

  setup tags do
    :ok = Ecto.Adapters.SQL.Sandbox.checkout(Bmark.Repo)

    unless tags[:async] do
      Ecto.Adapters.SQL.Sandbox.mode(Bmark.Repo, {:shared, self()})
    end

    :ok
  end
end
