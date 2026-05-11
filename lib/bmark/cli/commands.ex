defmodule Bmark.CLI.Commands do
  alias Bmark.Backup
  alias Bmark.CLI.Completion
  alias Bmark.CLI.Help
  alias Bmark.CLI.Helpers
  alias Bmark.CLI.Opening
  alias Bmark.CLI.Options
  alias Bmark.CLI.Output
  alias Bmark.Links

  def run(["help"]), do: Help.print(:ok)
  def run(["--help"]), do: Help.print(:ok)
  def run(["-h"]), do: Help.print(:ok)

  def run(["add" | args]) do
    with {:ok, {short_alias, original_url, add_opts}} <- parse_add_options(args) do
      case Links.create_link(%{
             short_alias: short_alias,
             original_url: original_url,
             tags: Helpers.normalize_tags(Keyword.get(add_opts, :tags, ""))
           }) do
        {:ok, link} ->
          IO.puts("Saved #{link.short_alias} -> #{link.original_url}")
          :ok

        {:error, changeset} ->
          IO.puts("Failed to save link: #{Helpers.format_errors(changeset)}")
          {:error, :invalid_input}
      end
    end
  end

  def run(["get", short_alias]) do
    case Links.get_link_by_alias(short_alias) do
      nil ->
        IO.puts("No link found for alias: #{short_alias}")
        {:error, :not_found}

      link ->
        IO.puts(link.original_url)
        :ok
    end
  end

  def run(["edit" | args]) do
    with {:ok, {short_alias, attrs}} <- parse_edit_options(args),
         {:ok, link} <- Links.update_link_by_alias(short_alias, attrs) do
      IO.puts("Updated #{short_alias} -> #{link.short_alias} (#{link.original_url})")
      :ok
    else
      {:error, :invalid_command} ->
        {:error, :invalid_command}

      {:error, :not_found} ->
        IO.puts("No link found for alias: #{hd(args)}")
        {:error, :not_found}

      {:error, changeset} ->
        IO.puts("Failed to update link: #{Helpers.format_errors(changeset)}")
        {:error, :invalid_input}
    end
  end

  def run(["rm", short_alias]) do
    case Links.delete_link_by_alias(short_alias) do
      {:ok, _link} ->
        IO.puts("Removed alias: #{short_alias}")
        :ok

      {:error, :not_found} ->
        IO.puts("No link found for alias: #{short_alias}")
        {:error, :not_found}
    end
  end

  def run(["list" | args]) do
    with {:ok, list_opts} <- parse_list_options(args) do
      Output.render_links(Links.list_links(list_opts))
    end
  end

  def run(["export" | args]) do
    with {:ok, file_path} <- parse_export_options(args),
         {:ok, exported_count} <- Backup.export_to_file(file_path) do
      IO.puts("Exported #{exported_count} links to #{file_path}")
      :ok
    else
      {:error, :invalid_command} ->
        {:error, :invalid_command}

      {:error, reason} ->
        IO.puts("Failed to export links: #{inspect(reason)}")
        {:error, :export_failed}
    end
  end

  def run(["import" | args]) do
    with {:ok, {file_path, import_opts}} <- parse_import_options(args),
         {:ok, result} <- Backup.import_from_file(file_path, import_opts) do
      prefix =
        if Keyword.get(import_opts, :dry_run, false),
          do: "Dry run import completed",
          else: "Import completed"

      if Keyword.get(import_opts, :dry_run, false) do
        IO.puts("Preview:")
        Output.render_links(result.preview)
      end

      IO.puts(
        "#{prefix}: created=#{result.created}, updated=#{result.updated}, skipped=#{result.skipped}, failed=#{result.failed}"
      )

      :ok
    else
      {:error, :invalid_command} ->
        {:error, :invalid_command}

      {:error, :file_not_found} ->
        IO.puts("Import file not found")
        {:error, :import_failed}

      {:error, :invalid_json} ->
        IO.puts("Import file is not valid JSON")
        {:error, :import_failed}

      {:error, :invalid_format} ->
        IO.puts("Import JSON must be an array of links or an object with a 'links' array")
        {:error, :import_failed}

      {:error, reason} ->
        IO.puts("Failed to import links: #{inspect(reason)}")
        {:error, :import_failed}
    end
  end

  def run(["backup" | args]) do
    with {:ok, backup_opts} <- parse_backup_options(args),
         file_path <- Backup.build_backup_file_path(Keyword.get(backup_opts, :dir, "backups")),
         {:ok, exported_count} <- Backup.export_to_file(file_path) do
      IO.puts("Backup saved (#{exported_count} links): #{file_path}")
      :ok
    else
      {:error, :invalid_command} ->
        {:error, :invalid_command}

      {:error, reason} ->
        IO.puts("Failed to create backup: #{inspect(reason)}")
        {:error, :export_failed}
    end
  end

  def run(["completion", "fish"]) do
    IO.write(Completion.fish_script())
    :ok
  end

  def run(["completion" | _args]) do
    IO.puts("Usage: mix bmark completion fish")
    {:error, :invalid_command}
  end

  def run(["open" | args]) do
    with {:ok, {target, open_opts}} <- parse_open_options(args),
         {:ok, link} <- Opening.fetch_open_link(target),
         :ok <- Opening.open_url(link.original_url, open_opts) do
      Links.increment_visit_count(link)
      IO.puts("Opened #{link.short_alias} -> #{link.original_url}")
      :ok
    else
      {:error, {:not_found, query}} ->
        IO.puts("No link found for alias or search: #{query}")
        {:error, :not_found}

      {:error, :selection_cancelled} ->
        IO.puts("Selection cancelled")
        {:error, :invalid_command}

      {:error, :invalid_command} ->
        {:error, :invalid_command}

      {:error, reason} ->
        IO.puts("Failed to open link: #{inspect(reason)}")
        {:error, :open_failed}
    end
  end

  def run(_args), do: Help.invalid_command()

  defp parse_add_options(args) do
    Options.parse_add_options(args, &invalid_command/0)
  end

  defp parse_list_options(args) do
    Options.parse_list_options(args, &invalid_command/0)
  end

  defp parse_edit_options(args) do
    Options.parse_edit_options(args, &invalid_command/0)
  end

  defp parse_open_options(args) do
    Options.parse_open_options(args, &invalid_command/0)
  end

  defp parse_export_options(args) do
    Options.parse_export_options(args, &invalid_command/0)
  end

  defp parse_import_options(args) do
    Options.parse_import_options(args, &invalid_command/0)
  end

  defp parse_backup_options(args) do
    Options.parse_backup_options(args, &invalid_command/0)
  end

  defp invalid_command do
    Help.invalid_command()
  end
end
