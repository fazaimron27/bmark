defmodule Bmark.Turso.Crypto do
  @moduledoc """
  Client-side encryption for the sensitive link fields (`original_url`, `tags`)
  before they are pushed to the remote Turso database, so the cloud is a
  near-zero-knowledge store.

  ## What is and isn't hidden

  Only `original_url` and `tags` are encrypted. `short_alias`, `visit_count`, and
  the timestamps stay cleartext because `Bmark.Sync` merges on them server-side
  (last-writer-wins by `updated_at`, `visit_count = max`, tombstones by
  `deleted_at`). So the remote still learns *how many* links you have, each alias,
  visit counts, and modification times — it just can't read the URLs or tags.

  ## Envelope

  An encrypted field is `"bm1:" <> Base.encode64(iv::12 <> tag::16 <> ciphertext)`.
  The `bm1:` prefix versions the scheme and lets us tell ciphertext from cleartext
  (see `decrypt_link/2`'s mixed-state handling). Encryption is AES-256-GCM
  (`:crypto`, no extra native dependency) with a fresh random 12-byte IV per call
  and a 16-byte authentication tag.

  The GCM **AAD is `"<short_alias>:<field>"`**, binding each ciphertext to its row
  and column: a hostile remote can't move one link's URL onto another alias or
  into the tags column without the tag check failing.

  ## Key

  The 32-byte key is derived from a passphrase with Argon2id
  (`derive_key/1`). Because the derivation is deterministic, every device that
  shares the passphrase derives the same key — that's what lets encrypted
  bookmarks roam. **Losing the passphrase makes the remote copy permanently
  unreadable** (that's the point of zero-knowledge — the server can't help).

  These functions are pure and unit-tested without a network; the network layer
  (`Bmark.Turso.Client`) calls `encrypt_link/2` on push and `decrypt_link/2` on
  pull.
  """

  @prefix "bm1:"
  @iv_size 12
  @tag_size 16

  # A fixed application salt: key derivation must be deterministic across devices
  # so the same passphrase yields the same key. A random per-derivation salt would
  # have to be shared out-of-band, defeating the purpose. Security therefore rests
  # on passphrase strength plus Argon2id's memory-hardness, not on salt secrecy.
  @salt "bmark.turso.sync/v1"

  @encrypted_fields ~w(original_url tags)

  @doc """
  Derives a 32-byte key from `passphrase` using Argon2id, or returns `nil` for a
  `nil` passphrase (encryption disabled).

  Parameters are pinned explicitly (m=64 MiB, t=3, p=1) to meet OWASP's 2024
  Argon2id recommendations and to stay deterministic across library upgrades and
  machines with different core counts.

  `Argon2.Base.hash_password/3` with `format: :raw_hash` returns a hex-encoded
  digest (64 chars for `hashlen: 32`), so the result is run through SHA-256 to
  normalize to exactly 32 raw bytes for AES-256. Argon2id remains the
  memory-hard step; SHA-256 is just a length/format fold.
  """
  def derive_key(nil), do: nil

  def derive_key(passphrase) when is_binary(passphrase) do
    digest =
      Argon2.Base.hash_password(passphrase, @salt,
        format: :raw_hash,
        hashlen: 32,
        argon2_type: 2,
        t_cost: 3,
        m_cost: 16,
        parallelism: 1
      )

    :crypto.hash(:sha256, digest)
  end

  @doc "Returns true when `value` is a `bm1:` encryption envelope."
  def encrypted?(@prefix <> _rest), do: true
  def encrypted?(_), do: false

  @doc """
  Encrypts a cleartext `value` under `key`, binding it to `aad`
  (a `"<short_alias>:<field>"` context string). Returns the `bm1:` envelope.
  `nil` and `""` are passed through unchanged (nothing to hide, and it keeps the
  wire shape stable).
  """
  def encrypt_field(nil, _key, _aad), do: nil
  def encrypt_field("", _key, _aad), do: ""

  def encrypt_field(value, key, aad) when is_binary(value) and is_binary(key) do
    iv = :crypto.strong_rand_bytes(@iv_size)
    {ciphertext, tag} = :crypto.crypto_one_time_aead(:aes_256_gcm, key, iv, value, aad, true)
    @prefix <> Base.encode64(iv <> tag <> ciphertext)
  end

  @doc """
  Decrypts a `bm1:` envelope under `key` and `aad`. Returns `{:ok, cleartext}`, or
  `{:error, :decryption_failed}` on a wrong key, wrong AAD, tampering, or a
  malformed envelope. `nil`/`""` pass through as `{:ok, value}`.
  """
  def decrypt_field(nil, _key, _aad), do: {:ok, nil}
  def decrypt_field("", _key, _aad), do: {:ok, ""}

  def decrypt_field(@prefix <> encoded, key, aad) when is_binary(key) do
    with {:ok, <<iv::binary-size(@iv_size), tag::binary-size(@tag_size), ciphertext::binary>>} <-
           Base.decode64(encoded),
         plaintext when is_binary(plaintext) <-
           :crypto.crypto_one_time_aead(:aes_256_gcm, key, iv, ciphertext, aad, tag, false) do
      {:ok, plaintext}
    else
      _ -> {:error, :decryption_failed}
    end
  end

  def decrypt_field(value, _key, _aad) when is_binary(value), do: {:ok, value}

  @doc """
  Encrypts the sensitive fields of a string-keyed link map for pushing to the
  remote. With `key: nil`, returns the link unchanged (encryption disabled). The
  AAD for each field is `"<short_alias>:<field>"`.
  """
  def encrypt_link(link, nil), do: link

  def encrypt_link(link, key) when is_binary(key) do
    short_alias = Map.get(link, "short_alias")

    Enum.reduce(@encrypted_fields, link, fn field, acc ->
      case Map.get(acc, field) do
        nil -> acc
        value -> Map.put(acc, field, encrypt_field(value, key, aad(short_alias, field)))
      end
    end)
  end

  @doc """
  Decrypts the sensitive fields of a remote link map after pulling. Returns
  `{:ok, link}` or `{:error, reason}`, handling every mix of key-present/absent
  and ciphertext/cleartext:

    * key present + `bm1:` field → decrypt (`{:error, :decryption_failed}` on a
      wrong key, so a bad key never silently corrupts local data);
    * key present + cleartext field → pass through (a legacy/unencrypted remote
      row; it gets re-encrypted on the next push — opportunistic migration);
    * key absent + `bm1:` field → `{:error, :remote_encrypted}` (refuse to store
      ciphertext as a URL — the user needs to set their key);
    * key absent + cleartext field → pass through (unchanged legacy behavior).
  """
  def decrypt_link(link, key) do
    short_alias = Map.get(link, "short_alias")

    Enum.reduce_while(@encrypted_fields, {:ok, link}, fn field, {:ok, acc} ->
      if Map.has_key?(acc, field) do
        case decrypt_one(Map.get(acc, field), key, aad(short_alias, field)) do
          {:ok, value} -> {:cont, {:ok, Map.put(acc, field, value)}}
          {:error, _} = error -> {:halt, error}
        end
      else
        {:cont, {:ok, acc}}
      end
    end)
  end

  # key present → decrypt (works for both ciphertext and passthrough cleartext).
  defp decrypt_one(value, key, aad) when is_binary(key), do: decrypt_field(value, key, aad)
  # no key but the field is encrypted → the user must supply their key.
  defp decrypt_one(@prefix <> _rest, nil, _aad), do: {:error, :remote_encrypted}
  # no key and cleartext → unchanged legacy behavior.
  defp decrypt_one(value, nil, _aad), do: {:ok, value}

  defp aad(short_alias, field), do: "#{short_alias}:#{field}"
end
