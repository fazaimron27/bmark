defmodule Bmark.CLI.ClipboardTest do
  @moduledoc "Covers the injectable clipboard dispatch. The default OS copier shells out and is not exercised here (see the stubbed feature tests)."
  use ExUnit.Case, async: false

  alias Bmark.CLI.Clipboard

  setup do
    on_exit(fn -> Application.delete_env(:bmark, :clipboard) end)
    :ok
  end

  test "copy/1 delegates to the injected copier" do
    parent = self()

    Application.put_env(:bmark, :clipboard, fn text ->
      send(parent, {:copied, text})
      :ok
    end)

    assert :ok = Clipboard.copy("hello")
    assert_received {:copied, "hello"}
  end

  test "copy/1 propagates the copier's error" do
    Application.put_env(:bmark, :clipboard, fn _ -> {:error, :boom} end)
    assert {:error, :boom} = Clipboard.copy("x")
  end

  test "copy/1 rejects a non-function copier value" do
    Application.put_env(:bmark, :clipboard, :nonsense)
    assert {:error, :invalid_clipboard} = Clipboard.copy("x")
  end
end
