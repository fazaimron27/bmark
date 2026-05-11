defmodule Bmark.CLI.HelpersTest do
  use ExUnit.Case, async: true

  alias Bmark.CLI.Helpers
  alias Bmark.Link

  test "normalize_tags downcases, trims, deduplicates, and joins" do
    assert Helpers.normalize_tags(" Elixir,db, elixir , ,DB ") == "elixir,db"
  end

  test "normalize_tags handles nil" do
    assert Helpers.normalize_tags(nil) == nil
  end

  test "maybe_put_attr skips nil values" do
    assert Helpers.maybe_put_attr([a: 1], :b, nil) == [a: 1]
  end

  test "maybe_put_attr adds values" do
    assert Helpers.maybe_put_attr([a: 1], :b, 2) == [b: 2, a: 1]
  end

  test "format_errors flattens changeset messages" do
    changeset = Link.changeset(%Link{}, %{})
    message = Helpers.format_errors(changeset)

    assert message =~ "short_alias can't be blank"
    assert message =~ "original_url can't be blank"
  end
end
