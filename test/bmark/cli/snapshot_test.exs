defmodule Bmark.CLI.SnapshotTest do
  @moduledoc """
  Golden-master guardrail for the generated help and fish-completion output.

  The behavioral tests in `Bmark.CLITest` only assert on substrings, so a
  subtly-wrong generator could still pass them. These snapshots pin the *exact*
  bytes of `Completion.fish_script/0` and `Help.print/1` against fixtures
  captured from the pre-refactor implementation. If a change to `Bmark.CLI.Spec`
  or a generator legitimately alters the output, re-generate the fixtures (see
  the `@moduledoc` of each fixture path) and review the diff deliberately.
  """
  use ExUnit.Case, async: true

  import ExUnit.CaptureIO

  @fixtures Path.join([__DIR__, "..", "..", "support", "fixtures"])

  test "fish completion script matches the golden master byte-for-byte" do
    golden = File.read!(Path.join(@fixtures, "completion_fish.golden"))
    assert Bmark.CLI.Completion.fish_script() == golden
  end

  test "help output matches the golden master byte-for-byte" do
    golden = File.read!(Path.join(@fixtures, "help.golden"))
    actual = capture_io(fn -> Bmark.CLI.Help.print(:ok) end)
    assert actual == golden
  end
end
