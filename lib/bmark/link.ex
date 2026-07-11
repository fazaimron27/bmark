defmodule Bmark.Link do
  @moduledoc """
  The `links` schema and its changeset — the home of data-level validation.

  A link is an alias pointing at a URL, with a visit counter and a
  comma-delimited `tags` string. The changeset enforces the data contract:
  alias and URL are required, the alias has no whitespace, the URL is a
  well-formed `http`/`https` URL with a host, tags match the allowed charset
  (see `Bmark.Tags`), and the alias is unique.
  """

  use Ecto.Schema
  import Ecto.Changeset

  @columns [
    {:short_alias, "TEXT PRIMARY KEY"},
    {:original_url, "TEXT NOT NULL"},
    {:tags, "TEXT NOT NULL DEFAULT ''"},
    {:visit_count, "INTEGER NOT NULL DEFAULT 0"},
    {:inserted_at, "TEXT NOT NULL"},
    {:updated_at, "TEXT NOT NULL"},
    {:deleted_at, "TEXT"}
  ]

  def columns, do: @columns
  def column_names, do: Enum.map(@columns, &elem(&1, 0))

  schema "links" do
    field(:short_alias, :string)
    field(:original_url, :string)
    field(:visit_count, :integer, default: 0)
    field(:tags, :string, default: "")
    field(:deleted_at, :naive_datetime)

    timestamps()
  end

  @doc "Builds an insert/update changeset for a link, applying all validations described above."
  def changeset(link, attrs) do
    link
    |> cast(attrs, [:short_alias, :original_url, :visit_count, :tags, :deleted_at])
    |> validate_required([:short_alias, :original_url])
    |> validate_format(:short_alias, ~r/^\S+$/, message: "must not contain spaces")
    |> validate_original_url()
    |> validate_tags()
    |> unique_constraint(:short_alias)
  end

  @doc """
  Like `changeset/2`, but also honors explicit `:inserted_at`/`:updated_at`
  timestamps and the `:deleted_at` tombstone from `attrs` (as `NaiveDateTime`s).

  Used by `Bmark.Links.upsert_synced_link/1` when pulling rows from the cloud:
  the remote record's timestamps must be preserved so a merged link doesn't get
  a fresh `updated_at` on every sync (which would make it look newer than the
  remote and ping-pong forever). `force_change/3` guarantees the value lands in
  the changeset, overriding Ecto's automatic timestamp handling.

  `:deleted_at` is forced too — including a literal `nil`, so a pulled row that
  is live can *resurrect* a locally-tombstoned alias (its `deleted_at` is cleared
  back to `nil`).
  """
  def sync_changeset(link, attrs) do
    link
    |> changeset(attrs)
    |> force_timestamp(:inserted_at, attrs)
    |> force_timestamp(:updated_at, attrs)
    |> force_deleted_at(attrs)
  end

  defp force_timestamp(changeset, key, attrs) do
    case Map.get(attrs, key) || Map.get(attrs, to_string(key)) do
      %NaiveDateTime{} = ndt -> force_change(changeset, key, NaiveDateTime.truncate(ndt, :second))
      _ -> changeset
    end
  end

  # `deleted_at` differs from the other timestamps: a `nil` is meaningful (it
  # resurrects a tombstone), so only skip forcing when the key is entirely
  # absent from `attrs`.
  defp force_deleted_at(changeset, attrs) do
    cond do
      Map.has_key?(attrs, :deleted_at) ->
        force_deleted_value(changeset, Map.get(attrs, :deleted_at))

      Map.has_key?(attrs, "deleted_at") ->
        force_deleted_value(changeset, Map.get(attrs, "deleted_at"))

      true ->
        changeset
    end
  end

  defp force_deleted_value(changeset, %NaiveDateTime{} = ndt),
    do: force_change(changeset, :deleted_at, NaiveDateTime.truncate(ndt, :second))

  defp force_deleted_value(changeset, nil), do: force_change(changeset, :deleted_at, nil)
  defp force_deleted_value(changeset, _other), do: changeset

  defp validate_original_url(changeset) do
    validate_change(changeset, :original_url, fn :original_url, value ->
      uri = URI.parse(value)

      cond do
        String.match?(value, ~r/\s/) ->
          [original_url: "must be a valid http or https URL"]

        uri.scheme not in ["http", "https"] ->
          [original_url: "must be a valid http or https URL"]

        is_nil(uri.host) or uri.host == "" ->
          [original_url: "must be a valid http or https URL"]

        true ->
          []
      end
    end)
  end

  defp validate_tags(changeset) do
    validate_change(changeset, :tags, fn :tags, value ->
      value
      |> Bmark.Tags.split()
      |> Enum.flat_map(fn tag ->
        if Bmark.Tags.valid?(tag) do
          []
        else
          [tags: "contains invalid tag '#{tag}'"]
        end
      end)
    end)
  end
end
