defmodule Bmark.Turso.ClientTest do
  @moduledoc "Unit tests for the pure wire-shaping and decoding helpers (no network)."
  use ExUnit.Case, async: true

  alias Bmark.Turso.Client

  describe "build_requests/1" do
    test "wraps statements as execute ops with typed args and a trailing close" do
      body = Client.build_requests([{"SELECT 1", []}, {"INSERT ...", ["gh", 5, nil]}])

      assert %{"requests" => requests} = body
      assert List.last(requests) == %{"type" => "close"}

      [first, second, _close] = requests
      assert first == %{"type" => "execute", "stmt" => %{"sql" => "SELECT 1", "args" => []}}

      assert second["stmt"]["args"] == [
               %{"type" => "text", "value" => "gh"},
               %{"type" => "integer", "value" => "5"},
               %{"type" => "null"}
             ]
    end
  end

  describe "decode_results/1" do
    test "decodes execute results, skipping the close op" do
      body = %{
        "results" => [
          %{
            "type" => "ok",
            "response" => %{
              "type" => "execute",
              "result" => %{
                "cols" => [%{"name" => "short_alias"}, %{"name" => "visit_count"}],
                "rows" => [
                  [%{"type" => "text", "value" => "gh"}, %{"type" => "integer", "value" => "7"}]
                ]
              }
            }
          },
          %{"type" => "ok", "response" => %{"type" => "close"}}
        ]
      }

      assert {:ok, [result]} = Client.decode_results(body)
      assert result.cols == ["short_alias", "visit_count"]

      assert result.rows == [
               [%{"type" => "text", "value" => "gh"}, %{"type" => "integer", "value" => "7"}]
             ]
    end

    test "returns an error when a statement failed" do
      body = %{
        "results" => [
          %{"type" => "error", "error" => %{"message" => "no such table: links"}}
        ]
      }

      assert {:error, {:turso, "no such table: links"}} = Client.decode_results(body)
    end

    test "returns an error for a malformed body" do
      assert {:error, {:turso, _}} = Client.decode_results(%{"unexpected" => true})
    end

    test "decodes affected_row_count for a write statement" do
      body = %{
        "results" => [
          %{
            "type" => "ok",
            "response" => %{"type" => "execute", "result" => %{"affected_row_count" => 3}}
          },
          %{"type" => "ok", "response" => %{"type" => "close"}}
        ]
      }

      assert {:ok, [result]} = Client.decode_results(body)
      assert result.affected == 3
    end
  end
end
