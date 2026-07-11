defmodule Bmark.Turso.Config do
  @moduledoc """
  Resolves the remote Turso target used by `mix bmark sync`.

  The local SQLite database is always the source of truth; this config is only
  consulted when the user runs a sync. It is read at *runtime* (never compiled
  in) from two environment variables:

    * `TURSO_DATABASE_URL` — the database URL, e.g.
      `libsql://my-db-org.turso.io` or the equivalent `https://` URL. A
      `libsql://` scheme is normalized to `https://` so it can be used with the
      HTTP `/v2/pipeline` endpoint.
    * `TURSO_AUTH_TOKEN` — the JWT sent as `Authorization: Bearer <token>`.

  For tests (and advanced setups) an override may be supplied under
  `config :bmark, :turso, url: ..., auth_token: ...`; it takes precedence over
  the environment.

  ## End-to-end encryption

  If `BMARK_SYNC_KEY` (a passphrase) is set, `resolve/0` derives a 32-byte
  `:encryption_key` from it via `Bmark.Turso.Crypto.derive_key/1`. When set, the
  client encrypts `original_url`/`tags` before they leave the machine (see
  `Bmark.Turso.Crypto`). When unset, `:encryption_key` is `nil` and sync stores
  those fields in the clear, exactly as before.

  Returns `{:ok, %{url: url, auth_token: token, encryption_key: key_or_nil}}` or
  `{:error, :not_configured}` with the missing pieces reported by
  `setup_message/0`.
  """

  alias Bmark.Turso.Crypto

  @enforce_keys [:url, :auth_token]
  defstruct [:url, :auth_token, :encryption_key]

  @type t :: %__MODULE__{
          url: String.t(),
          auth_token: String.t(),
          encryption_key: binary() | nil
        }

  @doc """
  Resolves the Turso config from application env then environment variables.

  Returns `{:ok, config}` when both a URL and an auth token are present, or
  `{:error, :not_configured}` otherwise. `:encryption_key` is derived from the
  `BMARK_SYNC_KEY` passphrase when present, else `nil`.
  """
  @spec resolve() :: {:ok, t()} | {:error, :not_configured}
  def resolve do
    url = fetch(:url, "TURSO_DATABASE_URL")
    auth_token = fetch(:auth_token, "TURSO_AUTH_TOKEN")

    case {normalize_url(url), blank_to_nil(auth_token)} do
      {nil, _} ->
        {:error, :not_configured}

      {_, nil} ->
        {:error, :not_configured}

      {url, token} ->
        key =
          fetch(:encryption_passphrase, "BMARK_SYNC_KEY") |> blank_to_nil() |> Crypto.derive_key()

        {:ok, %__MODULE__{url: url, auth_token: token, encryption_key: key}}
    end
  end

  @doc "Human-readable setup instructions, printed when sync is run without configuration."
  def setup_message do
    """
    Turso sync is not configured. Set these environment variables:

      export TURSO_DATABASE_URL="libsql://<your-db>-<org>.turso.io"
      export TURSO_AUTH_TOKEN="<token from: turso db tokens create <your-db>>"

    The local database stays the source of truth; these are only used by `sync`.
    """
  end

  @doc "Human-readable message for a 401/403 from the remote (invalid or expired token)."
  def auth_error_message do
    """
    Remote rejected the credentials (invalid or expired token).

    Generate a fresh token and update TURSO_AUTH_TOKEN:

      turso db tokens create <your-db>

    Also confirm TURSO_DATABASE_URL points at the database that token is scoped to.
    """
  end

  @doc "Extracts a readable detail string from a Turso HTTP error body, if present."
  def http_error_detail(%{"error" => error}) when is_binary(error), do: error
  def http_error_detail(body) when is_binary(body), do: body
  def http_error_detail(_), do: "See the remote's response for details."

  # Application env (test/advanced override) wins over the environment variable.
  defp fetch(key, env_var) do
    case Application.get_env(:bmark, :turso) do
      opts when is_list(opts) -> Keyword.get(opts, key) || System.get_env(env_var)
      _ -> System.get_env(env_var)
    end
  end

  # Turso native SDKs speak `libsql://`; the HTTP pipeline endpoint is the same
  # host over `https://`, so rewrite the scheme. Any other scheme is passed
  # through unchanged (already-`https://` URLs, or a `file:`/`http:` used in
  # tests against a local stub).
  defp normalize_url(nil), do: nil

  defp normalize_url(url) when is_binary(url) do
    case String.trim(url) do
      "" -> nil
      "libsql://" <> rest -> "https://" <> rest
      trimmed -> trimmed
    end
  end

  defp blank_to_nil(nil), do: nil

  defp blank_to_nil(value) when is_binary(value) do
    case String.trim(value) do
      "" -> nil
      trimmed -> trimmed
    end
  end
end
