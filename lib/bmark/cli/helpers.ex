defmodule Bmark.CLI.Helpers do
  @moduledoc "Small shared helpers for the CLI layer: changeset error formatting, tag normalization, and optional-attr assembly."

  @doc "Flattens a changeset's errors into a single human-readable string for `IO.puts`."
  def format_errors(changeset) do
    changeset
    |> Ecto.Changeset.traverse_errors(fn {message, opts} ->
      Regex.replace(~r"%{(\w+)}", message, fn _, key ->
        opts |> Keyword.get(String.to_existing_atom(key), key) |> to_string()
      end)
    end)
    |> Enum.map(fn {field, errors} -> "#{field} #{Enum.join(errors, ", ")}" end)
    |> Enum.join("; ")
  end

  defdelegate normalize_tags(value), to: Bmark.Tags, as: :normalize

  @doc "Puts `{key, value}` into `attrs` unless `value` is `nil` (used to build partial edit attrs)."
  def maybe_put_attr(attrs, _key, nil), do: attrs
  def maybe_put_attr(attrs, key, value), do: Keyword.put(attrs, key, value)
end
