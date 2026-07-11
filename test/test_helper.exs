ExUnit.start()

Code.require_file("support/data_case.ex", __DIR__)
Code.require_file("support/turso_stub_client.ex", __DIR__)

Ecto.Adapters.SQL.Sandbox.mode(Bmark.Repo, :manual)
