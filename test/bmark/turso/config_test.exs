defmodule Bmark.Turso.ConfigTest do
  use ExUnit.Case, async: false

  alias Bmark.Turso.Config

  setup do
    on_exit(fn ->
      Application.delete_env(:bmark, :turso)
      System.delete_env("TURSO_DATABASE_URL")
      System.delete_env("TURSO_AUTH_TOKEN")
      System.delete_env("BMARK_SYNC_KEY")
    end)

    :ok
  end

  test "resolve/0 returns not_configured when nothing is set" do
    System.delete_env("TURSO_DATABASE_URL")
    System.delete_env("TURSO_AUTH_TOKEN")
    assert {:error, :not_configured} = Config.resolve()
  end

  test "resolve/0 reads env vars and normalizes libsql:// to https://" do
    System.put_env("TURSO_DATABASE_URL", "libsql://db-org.turso.io")
    System.put_env("TURSO_AUTH_TOKEN", "tok")

    assert {:ok, %Config{url: "https://db-org.turso.io", auth_token: "tok"}} = Config.resolve()
  end

  test "resolve/0 leaves https URLs untouched" do
    System.put_env("TURSO_DATABASE_URL", "https://db-org.turso.io")
    System.put_env("TURSO_AUTH_TOKEN", "tok")

    assert {:ok, %Config{url: "https://db-org.turso.io"}} = Config.resolve()
  end

  test "resolve/0 requires both url and token" do
    System.put_env("TURSO_DATABASE_URL", "https://db-org.turso.io")
    System.delete_env("TURSO_AUTH_TOKEN")
    assert {:error, :not_configured} = Config.resolve()
  end

  test "application env overrides the environment" do
    System.put_env("TURSO_DATABASE_URL", "https://from-env.turso.io")
    System.put_env("TURSO_AUTH_TOKEN", "env-token")
    Application.put_env(:bmark, :turso, url: "https://from-app.turso.io", auth_token: "app-token")

    assert {:ok, %Config{url: "https://from-app.turso.io", auth_token: "app-token"}} =
             Config.resolve()
  end

  test "resolve/0 derives a 32-byte encryption_key from BMARK_SYNC_KEY" do
    System.put_env("TURSO_DATABASE_URL", "https://db.turso.io")
    System.put_env("TURSO_AUTH_TOKEN", "tok")
    System.put_env("BMARK_SYNC_KEY", "my-secret")

    assert {:ok, %Config{encryption_key: key}} = Config.resolve()
    assert is_binary(key)
    assert byte_size(key) == 32
  end

  test "resolve/0 sets encryption_key to nil when BMARK_SYNC_KEY is absent" do
    System.put_env("TURSO_DATABASE_URL", "https://db.turso.io")
    System.put_env("TURSO_AUTH_TOKEN", "tok")

    assert {:ok, %Config{encryption_key: nil}} = Config.resolve()
  end

  test "app-env encryption_passphrase overrides BMARK_SYNC_KEY" do
    System.put_env("TURSO_DATABASE_URL", "https://db.turso.io")
    System.put_env("TURSO_AUTH_TOKEN", "tok")
    System.put_env("BMARK_SYNC_KEY", "from-env")

    Application.put_env(:bmark, :turso,
      url: "https://db.turso.io",
      auth_token: "tok",
      encryption_passphrase: "from-app"
    )

    assert {:ok, %Config{encryption_key: key}} = Config.resolve()
    assert key == Bmark.Turso.Crypto.derive_key("from-app")
  end

  test "auth_error_message/0 mentions regenerating the token" do
    message = Config.auth_error_message()
    assert message =~ "invalid or expired token"
    assert message =~ "turso db tokens create"
    assert message =~ "TURSO_AUTH_TOKEN"
  end

  test "http_error_detail/1 pulls the error string from a Turso body map" do
    assert Config.http_error_detail(%{"error" => "boom"}) == "boom"
  end

  test "http_error_detail/1 passes through a string body" do
    assert Config.http_error_detail("raw body") == "raw body"
  end

  test "http_error_detail/1 falls back for an unrecognized body" do
    assert Config.http_error_detail(%{"other" => 1}) =~ "See the remote's response"
  end
end
