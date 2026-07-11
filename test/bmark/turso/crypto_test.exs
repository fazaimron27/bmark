defmodule Bmark.Turso.CryptoTest do
  use ExUnit.Case, async: true

  alias Bmark.Turso.Crypto

  @passphrase "test-passphrase-for-bmark"
  @key Crypto.derive_key(@passphrase)
  @aad "gh:original_url"

  describe "derive_key/1" do
    test "returns nil for nil" do
      assert Crypto.derive_key(nil) == nil
    end

    test "returns a 32-byte binary" do
      key = Crypto.derive_key("my secret")
      assert is_binary(key)
      assert byte_size(key) == 32
    end

    test "is deterministic" do
      assert Crypto.derive_key("same") == Crypto.derive_key("same")
    end

    test "different passphrases produce different keys" do
      refute Crypto.derive_key("alpha") == Crypto.derive_key("beta")
    end
  end

  describe "encrypted?/1" do
    test "true for bm1: prefix" do
      assert Crypto.encrypted?("bm1:AAAA")
    end

    test "false for cleartext" do
      refute Crypto.encrypted?("https://example.com")
    end

    test "false for nil" do
      refute Crypto.encrypted?(nil)
    end
  end

  describe "encrypt_field/3 and decrypt_field/3" do
    test "round-trip" do
      encrypted = Crypto.encrypt_field("https://example.com", @key, @aad)
      assert String.starts_with?(encrypted, "bm1:")
      assert {:ok, "https://example.com"} = Crypto.decrypt_field(encrypted, @key, @aad)
    end

    test "nil passes through" do
      assert Crypto.encrypt_field(nil, @key, @aad) == nil
      assert {:ok, nil} = Crypto.decrypt_field(nil, @key, @aad)
    end

    test "empty string passes through" do
      assert Crypto.encrypt_field("", @key, @aad) == ""
      assert {:ok, ""} = Crypto.decrypt_field("", @key, @aad)
    end

    test "wrong key fails" do
      encrypted = Crypto.encrypt_field("secret", @key, @aad)
      wrong_key = Crypto.derive_key("wrong-passphrase")
      assert {:error, :decryption_failed} = Crypto.decrypt_field(encrypted, wrong_key, @aad)
    end

    test "wrong AAD fails" do
      encrypted = Crypto.encrypt_field("secret", @key, "gh:original_url")

      assert {:error, :decryption_failed} =
               Crypto.decrypt_field(encrypted, @key, "other:original_url")
    end

    test "tampered ciphertext fails" do
      "bm1:" <> encoded = Crypto.encrypt_field("secret", @key, @aad)
      raw = Base.decode64!(encoded)
      <<head::binary-size(byte_size(raw) - 1), last_byte>> = raw
      tampered = head <> <<Bitwise.bxor(last_byte, 0xFF)>>
      tampered_envelope = "bm1:" <> Base.encode64(tampered)
      assert {:error, :decryption_failed} = Crypto.decrypt_field(tampered_envelope, @key, @aad)
    end

    test "malformed base64 fails" do
      assert {:error, :decryption_failed} =
               Crypto.decrypt_field("bm1:not-valid-base64!!!", @key, @aad)
    end

    test "cleartext (no bm1: prefix) with key passes through" do
      assert {:ok, "https://example.com"} =
               Crypto.decrypt_field("https://example.com", @key, @aad)
    end
  end

  describe "encrypt_link/2" do
    test "with nil key returns link unchanged" do
      link = %{"short_alias" => "gh", "original_url" => "https://github.com", "tags" => "dev"}
      assert Crypto.encrypt_link(link, nil) == link
    end

    test "encrypts original_url and tags" do
      link = %{
        "short_alias" => "gh",
        "original_url" => "https://github.com",
        "tags" => "dev,code",
        "visit_count" => 5
      }

      encrypted = Crypto.encrypt_link(link, @key)

      assert String.starts_with?(encrypted["original_url"], "bm1:")
      assert String.starts_with?(encrypted["tags"], "bm1:")
      assert encrypted["short_alias"] == "gh"
      assert encrypted["visit_count"] == 5
    end

    test "preserves nil fields without encrypting" do
      link = %{"short_alias" => "x", "original_url" => nil, "tags" => ""}
      encrypted = Crypto.encrypt_link(link, @key)
      assert encrypted["original_url"] == nil
      assert encrypted["tags"] == ""
    end
  end

  describe "decrypt_link/2" do
    test "round-trip with encrypt_link" do
      link = %{
        "short_alias" => "gh",
        "original_url" => "https://github.com",
        "tags" => "dev,code"
      }

      encrypted = Crypto.encrypt_link(link, @key)
      assert {:ok, decrypted} = Crypto.decrypt_link(encrypted, @key)
      assert decrypted["original_url"] == "https://github.com"
      assert decrypted["tags"] == "dev,code"
    end

    test "cleartext link with key passes through" do
      link = %{"short_alias" => "gh", "original_url" => "https://github.com", "tags" => "dev"}
      assert {:ok, ^link} = Crypto.decrypt_link(link, @key)
    end

    test "cleartext link with nil key passes through" do
      link = %{"short_alias" => "gh", "original_url" => "https://github.com", "tags" => "dev"}
      assert {:ok, ^link} = Crypto.decrypt_link(link, nil)
    end

    test "encrypted link with nil key returns :remote_encrypted" do
      link = %{"short_alias" => "gh", "original_url" => "https://github.com", "tags" => "dev"}
      encrypted = Crypto.encrypt_link(link, @key)
      assert {:error, :remote_encrypted} = Crypto.decrypt_link(encrypted, nil)
    end

    test "encrypted link with wrong key returns :decryption_failed" do
      link = %{"short_alias" => "gh", "original_url" => "https://github.com", "tags" => "dev"}
      encrypted = Crypto.encrypt_link(link, @key)
      wrong_key = Crypto.derive_key("wrong")
      assert {:error, :decryption_failed} = Crypto.decrypt_link(encrypted, wrong_key)
    end

    test "AAD binds to short_alias — cross-row swap detected" do
      link_a = %{"short_alias" => "a", "original_url" => "https://a.com", "tags" => ""}
      link_b = %{"short_alias" => "b", "original_url" => "https://b.com", "tags" => ""}

      enc_a = Crypto.encrypt_link(link_a, @key)
      swapped = Map.put(enc_a, "short_alias", "b")

      assert {:error, :decryption_failed} = Crypto.decrypt_link(swapped, @key)

      enc_b = Crypto.encrypt_link(link_b, @key)
      assert {:ok, _} = Crypto.decrypt_link(enc_b, @key)
    end
  end
end
