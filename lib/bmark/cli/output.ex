defmodule Bmark.CLI.Output do
  @max_url_length 60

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
