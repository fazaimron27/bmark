defmodule Bmark.Link do
  use Ecto.Schema
  import Ecto.Changeset

  schema "links" do
    field(:short_alias, :string)
    field(:original_url, :string)
    field(:visit_count, :integer, default: 0)
    field(:tags, :string, default: "")

    timestamps()
  end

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
      |> String.split(",", trim: true)
      |> Enum.map(&String.trim/1)
      |> Enum.reject(&(&1 == ""))
      |> Enum.flat_map(fn tag ->
        if Regex.match?(~r/^[a-z0-9][a-z0-9_-]*$/i, tag) do
          []
        else
          [tags: "contains invalid tag '#{tag}'"]
        end
      end)
    end)
  end
end
