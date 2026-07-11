defmodule Bmark.CLI.SpecTest do
  @moduledoc """
  Guards against drift in the single command spec and confirms the modules that
  derive from it (`Aliases`, `Options`) actually reflect it — so a future edit
  can't silently reintroduce the duplication this spec removed.
  """
  use ExUnit.Case, async: true

  alias Bmark.CLI.Aliases
  alias Bmark.CLI.Spec

  test "alias_map matches the expected alias contract" do
    assert Spec.alias_map() == %{
             "a" => "add",
             "e" => "edit",
             "g" => "get",
             "o" => "open",
             "r" => "rm",
             "del" => "rm",
             "delete" => "rm",
             "ls" => "list",
             "tg" => "tags",
             "ex" => "export",
             "im" => "import",
             "bk" => "backup",
             "sy" => "sync",
             "pu" => "purge",
             "c" => "completion"
           }
  end

  test "every alias expands through Bmark.CLI.Aliases to a real command name" do
    names = Spec.command_names()

    for {short, canonical} <- Spec.alias_map() do
      assert Aliases.expand([short, "x"]) == [canonical, "x"]
      assert canonical in names
    end
  end

  test "no alias collides with a canonical command name" do
    names = MapSet.new(Spec.command_names())
    aliases = Map.keys(Spec.alias_map())

    for a <- aliases do
      refute MapSet.member?(names, a), "alias #{inspect(a)} collides with a command name"
    end
  end

  test "command words are all unique (names + aliases)" do
    words = Spec.all_command_words()
    assert length(words) == length(Enum.uniq(words))
  end

  test "each command's flags are well-formed and short flags are unique within the command" do
    for c <- Spec.commands() do
      shorts = for f <- c.flags, f.short != nil, do: f.short
      assert length(shorts) == length(Enum.uniq(shorts)), "duplicate short flag in #{c.name}"

      for f <- c.flags do
        assert is_atom(f.key)
        assert f.type in [:string, :boolean, :integer]
        assert is_list(f.values)
      end
    end
  end

  test "derived OptionParser switches/aliases stay consistent with the flags" do
    # Options.ex derives its @*_switches / @*_aliases from these; this pins the
    # derivation so a hand-edit back to literals would show up as a diff here.
    assert Spec.switches("list") == [
             prefix: :string,
             top: :integer,
             tag: :string,
             search: :string,
             sort: :string,
             json: :boolean
           ]

    assert Spec.parser_aliases("list") == [
             p: :prefix,
             t: :top,
             T: :tag,
             s: :search,
             S: :sort,
             j: :json
           ]

    assert Spec.switches("import") == [mode: :string, dry_run: :boolean]
    assert Spec.parser_aliases("import") == [m: :mode, n: :dry_run]
    assert Spec.switches("get") == [json: :boolean, copy: :boolean]
    assert Spec.sort_values() == ["alias", "visits", "recent", "created"]
  end

  test "moduledoc and usage lines cover every command" do
    doc = Spec.moduledoc()
    usage = Enum.join(Spec.usage_lines(), "\n")

    for name <- Spec.command_names() do
      assert usage =~ ~r/\b#{Regex.escape(name)}\b/, "usage missing #{name}"
      assert doc =~ name, "moduledoc missing #{name}"
    end
  end
end
