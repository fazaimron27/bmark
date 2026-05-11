defmodule Bmark.CLI.OpeningTest do
  use Bmark.DataCase, async: false

  import ExUnit.CaptureIO

  alias Bmark.CLI.Opening
  alias Bmark.Links

  setup do
    on_exit(fn ->
      Application.delete_env(:bmark, :url_opener)
    end)

    :ok
  end

  test "fetch_open_link by alias returns not found" do
    assert {:error, {:not_found, "missing"}} = Opening.fetch_open_link({:alias, "missing"})
  end

  test "fetch_open_link by alias returns link" do
    {:ok, _} = Links.create_link(%{short_alias: "hex", original_url: "https://hex.pm"})

    assert {:ok, link} = Opening.fetch_open_link({:alias, "hex"})
    assert link.short_alias == "hex"
  end

  test "fetch_open_link by search returns single match" do
    {:ok, _} = Links.create_link(%{short_alias: "ecto", original_url: "https://hexdocs.pm/ecto"})

    assert {:ok, link} = Opening.fetch_open_link({:search, "ecto"})
    assert link.short_alias == "ecto"
  end

  test "fetch_open_link by search allows selection from multiple matches" do
    {:ok, _} = Links.create_link(%{short_alias: "hex", original_url: "https://hex.pm"})
    {:ok, _} = Links.create_link(%{short_alias: "hexdocs", original_url: "https://hexdocs.pm"})

    output =
      capture_io("2\n", fn ->
        assert {:ok, link} = Opening.fetch_open_link({:search, "hex"})
        assert link.short_alias == "hexdocs"
      end)

    assert output =~ "Multiple matches found for 'hex':"
    assert output =~ "1) hex"
    assert output =~ "2) hexdocs"
  end

  test "fetch_open_link by search supports cancelling selection" do
    {:ok, _} = Links.create_link(%{short_alias: "hex", original_url: "https://hex.pm"})
    {:ok, _} = Links.create_link(%{short_alias: "hexdocs", original_url: "https://hexdocs.pm"})

    output =
      capture_io("q\n", fn ->
        send(self(), {:selection_result, Opening.fetch_open_link({:search, "hex"})})
      end)

    assert output =~ "Multiple matches found for 'hex':"
    assert_receive {:selection_result, {:error, :selection_cancelled}}
  end

  test "open_url uses configured opener with arity 1" do
    Application.put_env(:bmark, :url_opener, fn url ->
      send(self(), {:opened, url})
      :ok
    end)

    assert :ok = Opening.open_url("https://hex.pm", [])
    assert_receive {:opened, "https://hex.pm"}
  end

  test "open_url uses configured opener with arity 2" do
    Application.put_env(:bmark, :url_opener, fn url, opts ->
      send(self(), {:opened, url, opts})
      :ok
    end)

    assert :ok = Opening.open_url("https://hex.pm", incognito: true)
    assert_receive {:opened, "https://hex.pm", opts}
    assert opts[:incognito] == true
  end

  test "open_url returns invalid_url_opener for unsupported opener value" do
    Application.put_env(:bmark, :url_opener, :invalid)

    assert {:error, :invalid_url_opener} = Opening.open_url("https://hex.pm", [])
  end
end
