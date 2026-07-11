defmodule Bmark.CLI.Output do
  @moduledoc "Renders links as an aligned text table (URLs truncated) or as JSON for terminal display."

  @max_url_length 60

  @doc "Prints `links` as a table, or a \"No bookmarks saved yet\" notice when empty. Returns `:ok`."
  def render_links(links) do
    case links do
      [] ->
        IO.puts("No bookmarks saved yet")
        :ok

      links ->
        alias_width = max(String.length("ALIAS"), max_width(links, & &1.short_alias))
        url_width = max(String.length("URL"), max_width(links, &display_url/1))
        tags_width = max(String.length("TAGS"), max_width(links, &tag_list/1))

        visits_width =
          max(String.length("VISITS"), max_width(links, &Integer.to_string(&1.visit_count)))

        IO.puts(
          "| #{String.pad_trailing("ALIAS", alias_width)} | #{String.pad_trailing("URL", url_width)} | #{String.pad_trailing("TAGS", tags_width)} | #{String.pad_leading("VISITS", visits_width)} |"
        )

        IO.puts(
          "|-#{String.duplicate("-", alias_width)}-|-#{String.duplicate("-", url_width)}-|-#{String.duplicate("-", tags_width)}-|-#{String.duplicate("-", visits_width)}-|"
        )

        Enum.each(links, fn link ->
          IO.puts(
            "| #{String.pad_trailing(link.short_alias, alias_width)} | #{String.pad_trailing(display_url(link), url_width)} | #{String.pad_trailing(tag_list(link), tags_width)} | #{String.pad_leading(Integer.to_string(link.visit_count), visits_width)} |"
          )
        end)

        :ok
    end
  end

  defp max_width(list, fun) do
    list
    |> Enum.map(fn item -> item |> fun.() |> String.length() end)
    |> Enum.max(fn -> 0 end)
  end

  @doc "Prints `links` as a pretty-printed JSON array (fields: alias, url, tags, visit_count, timestamps). Returns `:ok`."
  def render_links_json(links) do
    links
    |> Enum.map(&link_json/1)
    |> print_json()
  end

  @doc "Prints a single link as a pretty-printed JSON object. Returns `:ok`."
  def render_link_json(link) do
    link |> link_json() |> print_json()
  end

  @doc "Prints `{tag, count}` tuples as an aligned table, or a notice when empty. Returns `:ok`."
  def render_tags([]) do
    IO.puts("No tags yet")
    :ok
  end

  def render_tags(tag_counts) do
    tag_width =
      max(
        String.length("TAG"),
        tag_counts |> Enum.map(fn {t, _} -> String.length(t) end) |> Enum.max(fn -> 0 end)
      )

    count_width =
      max(
        String.length("COUNT"),
        tag_counts
        |> Enum.map(fn {_, c} -> String.length(Integer.to_string(c)) end)
        |> Enum.max(fn -> 0 end)
      )

    IO.puts(
      "| #{String.pad_trailing("TAG", tag_width)} | #{String.pad_leading("COUNT", count_width)} |"
    )

    IO.puts("|-#{String.duplicate("-", tag_width)}-|-#{String.duplicate("-", count_width)}-|")

    Enum.each(tag_counts, fn {tag, count} ->
      IO.puts(
        "| #{String.pad_trailing(tag, tag_width)} | #{String.pad_leading(Integer.to_string(count), count_width)} |"
      )
    end)

    :ok
  end

  @doc "Prints `{tag, count}` tuples as a pretty-printed JSON array. Returns `:ok`."
  def render_tags_json(tag_counts) do
    tag_counts
    |> Enum.map(fn {tag, count} -> %{"tag" => tag, "count" => count} end)
    |> print_json()
  end

  @doc "Prints a sync summary line (pulled/pushed/unchanged), noting a dry run. Returns `:ok`."
  def render_sync_result(%Bmark.Sync.Result{} = result) do
    prefix = if result.dry_run, do: "Dry run sync completed", else: "Sync completed"

    IO.puts(
      "#{prefix}: pulled=#{result.pulled}, pushed=#{result.pushed}, unchanged=#{result.unchanged}"
    )

    :ok
  end

  @doc "Prints a purge summary line (local/remote tombstones removed), noting a dry run. Returns `:ok`."
  def render_purge_result(%Bmark.Purge.Result{} = result) do
    prefix = if result.dry_run, do: "Dry run purge completed", else: "Purge completed"

    remote =
      if result.remote_synced,
        do: "remote=#{result.remote}",
        else: "remote=skipped (not configured)"

    IO.puts("#{prefix}: local=#{result.local}, #{remote}")
    :ok
  end

  defp print_json(data) do
    IO.puts(Jason.encode!(data, pretty: true))
    :ok
  end

  defp link_json(link) do
    %{
      "short_alias" => link.short_alias,
      "original_url" => link.original_url,
      "tags" => Bmark.Tags.split(link.tags),
      "visit_count" => link.visit_count,
      "inserted_at" => timestamp(Map.get(link, :inserted_at)),
      "updated_at" => timestamp(Map.get(link, :updated_at))
    }
  end

  defp timestamp(nil), do: nil
  defp timestamp(%NaiveDateTime{} = ndt), do: NaiveDateTime.to_iso8601(ndt)
  defp timestamp(other), do: other

  defp tag_list(link) do
    case String.trim(link.tags || "") do
      "" -> "-"
      tags -> tags
    end
  end

  defp display_url(link) do
    truncate_url(link.original_url)
  end

  defp truncate_url(url) when is_binary(url) do
    if String.length(url) <= @max_url_length do
      url
    else
      String.slice(url, 0, @max_url_length - 3) <> "..."
    end
  end
end
