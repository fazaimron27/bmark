defmodule Bmark.Turso.Client do
  @moduledoc """
  HTTP transport to a remote Turso/libSQL database over the Hrana
  `POST /v2/pipeline` endpoint.

  This is the only module that talks to the network, and it is contacted solely
  by `Bmark.Sync`. It implements the `Bmark.Turso.Client.Behaviour` so tests can
  swap in an in-memory stub via `config :bmark, :turso_client, MyStub` — the same
  injection pattern `Bmark.CLI.Opening` uses for `:url_opener`.

  The row maps exchanged with `Bmark.Sync` use string keys and native Elixir
  types: `"visit_count"` is an integer, timestamps are ISO8601 strings.

  The JSON-shaping (`build_requests/1`) and result-decoding (`decode_results/1`)
  are pure functions, split out so they can be unit-tested without a network.
  """

  @behaviour Bmark.Turso.Client.Behaviour

  alias Bmark.Link
  alias Bmark.Turso.Config
  alias Bmark.Turso.Crypto

  @impl true
  def ensure_schema(%Config{} = config) do
    with {:ok, _} <- execute(config, [{create_table_sql(), []}]) do
      backfill_columns(config)
    end
  end

  @impl true
  def fetch_links(%Config{} = config) do
    columns = column_names()
    sql = "SELECT #{Enum.join(columns, ", ")} FROM links"

    with {:ok, [result]} <- execute(config, [{sql, []}]) do
      # Decrypt the sensitive fields (no-op when no key / cleartext rows). Any
      # row that fails to decrypt aborts the whole fetch with the error, so a
      # wrong key or an encrypted-remote/no-key mismatch never corrupts local data.
      result
      |> rows_to_maps()
      |> decrypt_all(config.encryption_key)
    end
  end

  @impl true
  def upsert_links(%Config{} = _config, []), do: {:ok, 0}

  def upsert_links(%Config{} = config, links) when is_list(links) do
    statements =
      Enum.map(links, fn link ->
        {upsert_sql(), link |> Crypto.encrypt_link(config.encryption_key) |> upsert_args()}
      end)

    with {:ok, _results} <- execute(config, statements) do
      {:ok, length(links)}
    end
  end

  @impl true
  def purge_tombstones(%Config{} = config) do
    with {:ok, [result]} <-
           execute(config, [{"DELETE FROM links WHERE deleted_at IS NOT NULL", []}]) do
      {:ok, result.affected}
    end
  end

  @doc """
  Runs `statements` (a list of `{sql, args}` tuples) as a single pipeline and
  returns `{:ok, results}` (one decoded result per statement) or
  `{:error, reason}`. A trailing `close` op is appended so the server-side
  connection is released promptly.
  """
  def execute(%Config{} = config, statements) when is_list(statements) do
    body = build_requests(statements)
    url = String.trim_trailing(config.url, "/") <> "/v2/pipeline"

    request =
      Req.new(
        url: url,
        json: body,
        auth: {:bearer, config.auth_token},
        receive_timeout: 30_000
      )
      |> Req.merge(Application.get_env(:bmark, :turso_req_options, []))

    case Req.post(request) do
      {:ok, %{status: 200, body: response_body}} ->
        decode_results(response_body)

      {:ok, %{status: status, body: response_body}} ->
        {:error, {:turso_http_error, status, response_body}}

      {:error, reason} ->
        {:error, {:turso_transport_error, reason}}
    end
  end

  @doc """
  Builds the `/v2/pipeline` request body from `{sql, args}` statements, appending
  a `close` op. Pure — exposed for testing the wire shape.
  """
  def build_requests(statements) do
    execute_requests =
      Enum.map(statements, fn {sql, args} ->
        %{
          "type" => "execute",
          "stmt" => %{"sql" => sql, "args" => Enum.map(args, &encode_value/1)}
        }
      end)

    %{"requests" => execute_requests ++ [%{"type" => "close"}]}
  end

  @doc """
  Decodes a pipeline response body into `{:ok, results}` — one entry per
  `execute` request, each a `%{cols: [...], rows: [[value, ...]]}` map — or
  `{:error, {:turso, message}}` on the first errored statement. Pure.
  """
  def decode_results(%{"results" => results}) do
    results
    |> Enum.reject(&close_result?/1)
    |> Enum.reduce_while({:ok, []}, fn result, {:ok, acc} ->
      case decode_result(result) do
        {:ok, decoded} -> {:cont, {:ok, [decoded | acc]}}
        {:error, _} = error -> {:halt, error}
      end
    end)
    |> case do
      {:ok, decoded} -> {:ok, Enum.reverse(decoded)}
      error -> error
    end
  end

  def decode_results(_other), do: {:error, {:turso, "malformed pipeline response"}}

  # A `close` op yields `{"type":"ok","response":{"type":"close"}}` — no result.
  defp close_result?(%{"response" => %{"type" => "close"}}), do: true
  defp close_result?(_), do: false

  defp decode_result(%{"type" => "ok", "response" => %{"result" => result}}) do
    cols = for %{"name" => name} <- Map.get(result, "cols", []), do: name
    rows = Map.get(result, "rows", [])
    {:ok, %{cols: cols, rows: rows, affected: Map.get(result, "affected_row_count", 0)}}
  end

  defp decode_result(%{"type" => "error", "error" => %{"message" => message}}) do
    {:error, {:turso, message}}
  end

  defp decode_result(_other), do: {:error, {:turso, "unexpected result shape"}}

  # Turns a decoded SELECT result into a list of string-keyed maps, decoding each
  # typed cell to a native value.
  defp rows_to_maps(%{cols: cols, rows: rows}) do
    Enum.map(rows, fn row ->
      cols
      |> Enum.zip(Enum.map(row, &decode_value/1))
      |> Map.new()
    end)
  end

  # ── Hrana typed-value codec ────────────────────────────────────────────────
  # Integers cross the wire as strings to preserve 64-bit precision.
  defp encode_value(nil), do: %{"type" => "null"}

  defp encode_value(value) when is_integer(value),
    do: %{"type" => "integer", "value" => Integer.to_string(value)}

  defp encode_value(value) when is_float(value), do: %{"type" => "float", "value" => value}
  defp encode_value(value) when is_binary(value), do: %{"type" => "text", "value" => value}

  defp decode_value(%{"type" => "null"}), do: nil
  defp decode_value(%{"type" => "integer", "value" => value}), do: String.to_integer(value)
  defp decode_value(%{"type" => "float", "value" => value}), do: value
  defp decode_value(%{"type" => "text", "value" => value}), do: value
  defp decode_value(_other), do: nil

  defp decrypt_all(rows, key) do
    Enum.reduce_while(rows, {:ok, []}, fn row, {:ok, acc} ->
      case Crypto.decrypt_link(row, key) do
        {:ok, decrypted} -> {:cont, {:ok, [decrypted | acc]}}
        {:error, _} = error -> {:halt, error}
      end
    end)
    |> case do
      {:ok, rows} -> {:ok, Enum.reverse(rows)}
      error -> error
    end
  end

  defp upsert_args(link) do
    Enum.map(column_names(), fn col -> Map.get(link, col) end)
  end

  defp column_names do
    Enum.map(Link.column_names(), &Atom.to_string/1)
  end

  defp create_table_sql do
    cols = Enum.map_join(Link.columns(), ", ", fn {name, type} -> "#{name} #{type}" end)
    "CREATE TABLE IF NOT EXISTS links (#{cols})"
  end

  defp upsert_sql do
    names = column_names()
    placeholders = Enum.map_join(names, ", ", fn _ -> "?" end)
    [pk | rest] = names
    updates = Enum.map_join(rest, ", ", fn col -> "#{col} = excluded.#{col}" end)

    "INSERT INTO links (#{Enum.join(names, ", ")}) VALUES (#{placeholders}) " <>
      "ON CONFLICT(#{pk}) DO UPDATE SET #{updates}"
  end

  defp backfill_columns(config) do
    case execute(config, [{"PRAGMA table_info(links)", []}]) do
      {:ok, [result]} ->
        existing = existing_column_names(result)
        missing = missing_columns(existing)
        Enum.each(missing, fn {name, type} -> add_column(config, name, type) end)
        :ok

      _ ->
        :ok
    end
  end

  defp existing_column_names(%{cols: cols, rows: rows}) do
    name_idx = Enum.find_index(cols, &(&1 == "name"))

    Enum.map(rows, fn row ->
      row |> Enum.at(name_idx) |> decode_value()
    end)
    |> MapSet.new()
  end

  defp missing_columns(existing) do
    Enum.reject(Link.columns(), fn {name, _type} ->
      MapSet.member?(existing, Atom.to_string(name))
    end)
  end

  defp add_column(config, name, type) do
    bare_type = type |> String.replace("PRIMARY KEY", "") |> String.trim()
    _ = execute(config, [{"ALTER TABLE links ADD COLUMN #{name} #{bare_type}", []}])
  end
end
