defmodule Bmark.Tags do
  @moduledoc """
  The rules for parsing, canonicalizing, and validating tags.

  Tags are stored as a single comma-delimited string. This module is the one
  place that knows the delimiter and the allowed charset, so both the schema
  (`Bmark.Link`) validation and the CLI-side canonicalization stay in sync.
  """

  @tag_format ~r/^[a-z0-9][a-z0-9_-]*$/i

  @doc """
  Splits a comma-delimited tag string into a list of trimmed, non-empty tags.
  """
  def split(value) when is_binary(value) do
    value
    |> String.split(",", trim: true)
    |> Enum.map(&String.trim/1)
    |> Enum.reject(&(&1 == ""))
  end

  def split(nil), do: []

  @doc """
  Canonicalizes a tag string: split, downcase, dedupe, and re-join.

  Returns `nil` when given `nil` (used to signal "no change" on edit).
  """
  def normalize(value) when is_binary(value) do
    value
    |> split()
    |> Enum.map(&String.downcase/1)
    |> Enum.uniq()
    |> Enum.join(",")
  end

  def normalize(nil), do: nil

  @doc "Returns true when `tag` matches the allowed tag charset."
  def valid?(tag) when is_binary(tag), do: Regex.match?(@tag_format, tag)
end
