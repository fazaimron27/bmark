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

  schema "links" do
    field(:short_alias, :string)
    field(:original_url, :string)
    field(:visit_count, :integer, default: 0)
    field(:tags, :string, default: "")

    timestamps()
  end

  @doc "Builds an insert/update changeset for a link, applying all validations described above."
  def changeset(link, attrs) do
    link
    |> cast(attrs, [:short_alias, :original_url, :visit_count, :tags])
    |> validate_required([:short_alias, :original_url])
    |> validate_format(:short_alias, ~r/^\S+$/, message: "must not contain spaces")
    |> validate_original_url()
    |> validate_tags()
    |> unique_constraint(:short_alias)
  end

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
