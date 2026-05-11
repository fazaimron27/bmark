defmodule Bmark.Backup do
  alias Bmark.CLI.Helpers
  alias Bmark.Links

  @default_format_version 1

  def export_to_file(file_path) when is_binary(file_path) do
    links = Links.list_links()

    payload = %{
      "format_version" => @default_format_version,
      "exported_at" => DateTime.utc_now() |> DateTime.truncate(:second) |> DateTime.to_iso8601(),
      "links" => Enum.map(links, &serialize_link/1)
    }

    with :ok <- ensure_parent_dir(file_path),
         {:ok, json} <- Jason.encode(payload, pretty: true),
         :ok <- File.write(file_path, json <> "\n") do
      {:ok, length(links)}
    end
  end

  def import_from_file(file_path, opts \\ []) when is_binary(file_path) and is_list(opts) do
    mode = Keyword.get(opts, :mode, :skip)
    dry_run = Keyword.get(opts, :dry_run, false)

    with {:ok, content} <- File.read(file_path),
         {:ok, links} <- decode_and_extract_links(content) do
      import_links(links, mode, dry_run)
    else
      {:error, :enoent} ->
        {:error, :file_not_found}

      {:error, :eisdir} ->
        {:error, :invalid_file}

      {:error, reason} ->
        {:error, reason}
    end
  end

  def build_backup_file_path(dir) when is_binary(dir) do
    timestamp =
      DateTime.utc_now()
      |> DateTime.truncate(:second)
      |> Calendar.strftime("%Y%m%d-%H%M%S")

    Path.join(dir, "bmark-backup-#{timestamp}.json")
  end

  defp serialize_link(link) do
    %{
      "short_alias" => link.short_alias,
      "original_url" => link.original_url,
      "visit_count" => link.visit_count,
      "tags" => link.tags
    }
  end

  defp ensure_parent_dir(file_path) do
    file_path
    |> Path.dirname()
    |> File.mkdir_p()
  end

  defp extract_links(links) when is_list(links), do: {:ok, links}
  defp extract_links(%{"links" => links}) when is_list(links), do: {:ok, links}
  defp extract_links(_), do: {:error, :invalid_format}

  defp decode_and_extract_links(content) do
    case Jason.decode(content) do
      {:ok, decoded} -> extract_links(decoded)
      {:error, _reason} -> {:error, :invalid_json}
    end
  end

  defp import_links(links, mode, dry_run) when mode in [:skip, :upsert] and is_boolean(dry_run) do
    result = %{created: 0, updated: 0, skipped: 0, failed: 0, preview: []}

    Enum.reduce(links, {:ok, result}, fn entry, {:ok, acc} ->
      import_entry(entry, mode, dry_run, acc)
    end)
  end

  defp import_entry(entry, mode, dry_run, acc) when is_map(entry) do
    with {:ok, attrs} <- normalize_entry(entry) do
      case Links.get_link_by_alias(attrs.short_alias) do
        nil ->
          if dry_run do
            {:ok,
             %{
               acc
               | created: acc.created + 1,
                 preview: acc.preview ++ [preview_row(:create, attrs)]
             }}
          else
            case Links.create_link(attrs) do
              {:ok, _link} ->
                {:ok, %{acc | created: acc.created + 1}}

              {:error, _changeset} ->
                {:ok, %{acc | failed: acc.failed + 1}}
            end
          end

        _existing when mode == :skip ->
          if dry_run do
            {:ok,
             %{
               acc
               | skipped: acc.skipped + 1,
                 preview: acc.preview ++ [preview_row(:skip, attrs)]
             }}
          else
            {:ok, %{acc | skipped: acc.skipped + 1}}
          end

        _existing when mode == :upsert ->
          if dry_run do
            {:ok,
             %{
               acc
               | updated: acc.updated + 1,
                 preview: acc.preview ++ [preview_row(:update, attrs)]
             }}
          else
            case Links.update_link_by_alias(attrs.short_alias, attrs) do
              {:ok, _link} ->
                {:ok, %{acc | updated: acc.updated + 1}}

              {:error, _changeset} ->
                {:ok, %{acc | failed: acc.failed + 1}}
            end
          end
      end
    else
      {:error, :invalid_entry} ->
        {:ok,
         %{acc | failed: acc.failed + 1, preview: acc.preview ++ [preview_row(:failed, entry)]}}
    end
  end

  defp import_entry(entry, _mode, _dry_run, acc),
    do:
      {:ok,
       %{acc | failed: acc.failed + 1, preview: acc.preview ++ [preview_row(:failed, entry)]}}

  def preview_row(action, attrs) do
    %{
      action: action,
      short_alias: Map.get(attrs, :short_alias) || Map.get(attrs, "short_alias") || "unknown",
      original_url: Map.get(attrs, :original_url) || Map.get(attrs, "original_url") || "",
      tags: Map.get(attrs, :tags) || Map.get(attrs, "tags") || "",
      visit_count: Map.get(attrs, :visit_count) || Map.get(attrs, "visit_count") || 0
    }
  end

  defp normalize_entry(entry) do
    short_alias =
      entry
      |> Map.get("short_alias")
      |> normalize_string()

    original_url =
      entry
      |> Map.get("original_url")
      |> normalize_string()

    tags =
      entry
      |> Map.get("tags", "")
      |> normalize_string()

    visit_count = normalize_visit_count(Map.get(entry, "visit_count", 0))

    if is_nil(short_alias) or is_nil(original_url) do
      {:error, :invalid_entry}
    else
      {:ok,
       %{
         short_alias: short_alias,
         original_url: original_url,
         tags: Helpers.normalize_tags(tags || ""),
         visit_count: visit_count
       }}
    end
  end

  defp normalize_string(value) when is_binary(value) do
    value
    |> String.trim()
    |> case do
      "" -> nil
      normalized -> normalized
    end
  end

  defp normalize_string(_), do: nil

  defp normalize_visit_count(value) when is_integer(value) and value >= 0, do: value
  defp normalize_visit_count(_), do: 0
end
