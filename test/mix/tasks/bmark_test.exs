defmodule Mix.Tasks.BmarkTest do
  @moduledoc """
  Covers the Mix task boundary: `Mix.Tasks.Bmark.run/1` must translate
  `Bmark.CLI.run/1`'s return value into a process exit status so commands are
  scriptable. Success returns normally; any `{:error, _}` triggers a non-zero
  `exit({:shutdown, 1})`. The user-facing message is printed by the command
  itself, so the task adds no extra output.
  """
  use Bmark.DataCase, async: false

  import ExUnit.CaptureIO

  alias Bmark.Links

  test "returns normally (no exit) on a successful command" do
    {:ok, _} = Links.create_link(%{short_alias: "gh", original_url: "https://github.com"})

    output =
      capture_io(fn ->
        assert Mix.Tasks.Bmark.run(["get", "gh"]) == :ok
      end)

    assert output =~ "https://github.com"
  end

  test "exits with shutdown status 1 when the command returns an error" do
    output =
      capture_io(fn ->
        assert catch_exit(Mix.Tasks.Bmark.run(["get", "__missing__"])) == {:shutdown, 1}
      end)

    # The command's own message is still printed before the exit.
    assert output =~ "No link found for alias: __missing__"
  end

  test "exits with shutdown status 1 on an unknown command" do
    capture_io(fn ->
      assert catch_exit(Mix.Tasks.Bmark.run(["totally-bogus"])) == {:shutdown, 1}
    end)
  end

  test "exits with shutdown status 1 on invalid option shape" do
    capture_io(fn ->
      assert catch_exit(Mix.Tasks.Bmark.run(["add", "only-one-arg"])) == {:shutdown, 1}
    end)
  end
end
