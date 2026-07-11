defmodule Bmark.CLI.Commands do
  @moduledoc """
  The dispatch hub: pattern-matches on the (alias-expanded) command word and
  runs each command.

  Every clause follows the same shape — delegate argument parsing to
  `Bmark.CLI.Options`, call into a context module (`Bmark.Links`,
  `Bmark.Backup`, `Bmark.CLI.Opening`), print user-facing output with `IO.puts`,
  and return `:ok` or `{:error, reason}` for the shell. A catch-all clause
  routes unknown commands to `Bmark.CLI.Help.invalid_command/0`.
  """

  alias Bmark.Backup
  alias Bmark.CLI.Clipboard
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

  def run(["get" | args]) do
    with {:ok, {short_alias, get_opts}} <- parse_get_options(args) do
      case Links.get_link_by_alias(short_alias) do
        nil ->
          IO.puts("No link found for alias: #{short_alias}")
          {:error, :not_found}

        link ->
          render_get(link, get_opts)
      end
    end
  end

  def run(["edit" | args]) do
    with {:ok, {short_alias, attrs}} <- parse_edit_options(args) do
      case Links.update_link_by_alias(short_alias, attrs) do
        {:ok, link} ->
          IO.puts("Updated #{short_alias} -> #{link.short_alias} (#{link.original_url})")
          :ok

        {:error, :not_found} ->
          IO.puts("No link found for alias: #{short_alias}")
          {:error, :not_found}

        {:error, changeset} ->
          IO.puts("Failed to update link: #{Helpers.format_errors(changeset)}")
          {:error, :invalid_input}
      end
    end
  end

  def run(["rm" | args]) do
    with {:ok, {short_alias, rm_opts}} <- parse_rm_options(args) do
      # Capture the record before deleting so we can print a restore hint — rm is
      # otherwise irreversible, and this keeps recovery scriptable (no prompt).
      link = Links.get_link_by_alias(short_alias)
      force? = Keyword.get(rm_opts, :force, false)

      delete_result =
        if force?,
          do: Links.hard_delete_by_alias(short_alias),
          else: Links.delete_link_by_alias(short_alias)

      case delete_result do
        {:ok, _link} ->
          IO.puts(removed_message(short_alias, force?))
          IO.puts("Restore with: #{restore_command(link)}")
          :ok

        {:error, :not_found} ->
          IO.puts("No link found for alias: #{short_alias}")
          {:error, :not_found}
      end
    end
  end

  def run(["list" | args]) do
    with {:ok, list_opts} <- parse_list_options(args) do
      links = Links.list_links(Keyword.delete(list_opts, :json))

      if Keyword.get(list_opts, :json, false) do
        Output.render_links_json(links)
      else
        Output.render_links(links)
      end
    end
  end

  def run(["tags" | args]) do
    with {:ok, tags_opts} <- parse_tags_options(args) do
      tag_counts = Links.list_tags()

      if Keyword.get(tags_opts, :json, false) do
        Output.render_tags_json(tag_counts)
      else
        Output.render_tags(tag_counts)
      end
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

  def run(["sync" | args]) do
    with {:ok, sync_opts} <- parse_sync_options(args),
         {:ok, result} <- Bmark.Sync.run([on_progress: &IO.puts/1] ++ sync_opts) do
      Output.render_sync_result(result)
      :ok
    else
      {:error, :invalid_command} ->
        {:error, :invalid_command}

      {:error, :not_configured} ->
        IO.puts(Bmark.Turso.Config.setup_message())
        {:error, :not_configured}

      {:error, :remote_encrypted} ->
        IO.puts("The remote database is encrypted. Set BMARK_SYNC_KEY to your passphrase.")
        {:error, :sync_failed}

      {:error, :decryption_failed} ->
        IO.puts("Decryption failed — wrong BMARK_SYNC_KEY for this remote database.")
        {:error, :sync_failed}

      {:error, {:turso_http_error, status, _body}} when status in [401, 403] ->
        IO.puts(Bmark.Turso.Config.auth_error_message())
        {:error, :sync_failed}

      {:error, {:turso_http_error, status, body}} ->
        IO.puts(
          "Failed to sync: remote returned HTTP #{status}. #{Bmark.Turso.Config.http_error_detail(body)}"
        )

        {:error, :sync_failed}

      {:error, {:turso_transport_error, _reason}} ->
        IO.puts(
          "Failed to sync: could not reach the remote. Check TURSO_DATABASE_URL and your connection."
        )

        {:error, :sync_failed}

      {:error, reason} ->
        IO.puts("Failed to sync: #{inspect(reason)}")
        {:error, :sync_failed}
    end
  end

  def run(["purge" | args]) do
    with {:ok, purge_opts} <- parse_purge_options(args),
         {:ok, result} <- Bmark.Purge.run([on_progress: &IO.puts/1] ++ purge_opts) do
      Output.render_purge_result(result)
      :ok
    else
      {:error, :invalid_command} ->
        {:error, :invalid_command}

      {:error, :remote_encrypted} ->
        IO.puts("The remote database is encrypted. Set BMARK_SYNC_KEY to your passphrase.")
        {:error, :purge_failed}

      {:error, :decryption_failed} ->
        IO.puts("Decryption failed — wrong BMARK_SYNC_KEY for this remote database.")
        {:error, :purge_failed}

      {:error, {:turso_http_error, status, _body}} when status in [401, 403] ->
        IO.puts(Bmark.Turso.Config.auth_error_message())
        {:error, :purge_failed}

      {:error, {:turso_http_error, status, body}} ->
        IO.puts(
          "Failed to purge: remote returned HTTP #{status}. #{Bmark.Turso.Config.http_error_detail(body)}"
        )

        {:error, :purge_failed}

      {:error, {:turso_transport_error, _reason}} ->
        IO.puts(
          "Failed to purge: could not reach the remote. Check TURSO_DATABASE_URL and your connection."
        )

        {:error, :purge_failed}

      {:error, reason} ->
        IO.puts("Failed to purge: #{inspect(reason)}")
        {:error, :purge_failed}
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

  # Renders a `get` result per flags: JSON, clipboard copy, and/or the plain URL.
  # `--json` and `--copy` compose; with neither, prints the URL as before.
  defp render_get(link, get_opts) do
    if Keyword.get(get_opts, :json, false) do
      Output.render_link_json(link)
    else
      IO.puts(link.original_url)
    end

    if Keyword.get(get_opts, :copy, false) do
      copy_url(link.original_url)
    else
      :ok
    end
  end

  defp copy_url(url) do
    case Clipboard.copy(url) do
      :ok ->
        IO.puts("Copied to clipboard")
        :ok

      {:error, reason} ->
        IO.puts("Failed to copy to clipboard: #{inspect(reason)}")
        {:error, :copy_failed}
    end
  end

  # "Removed" for a soft delete (tombstone that syncs), "Force-removed" for a
  # hard delete that leaves no tombstone.
  defp removed_message(short_alias, true), do: "Force-removed alias: #{short_alias}"
  defp removed_message(short_alias, false), do: "Removed alias: #{short_alias}"

  # Builds a ready-to-run command that recreates a just-deleted link, including
  # its tags (visit_count is not restorable via `add` and is intentionally lost).
  defp restore_command(nil), do: "mix bmark add <short_alias> <original_url>"

  defp restore_command(link) do
    base = "mix bmark add #{link.short_alias} #{link.original_url}"

    case String.trim(link.tags || "") do
      "" -> base
      tags -> "#{base} --tags #{tags}"
    end
  end

  defp parse_add_options(args) do
    Options.parse_add_options(args, &invalid_command/0)
  end

  defp parse_get_options(args) do
    Options.parse_get_options(args, &invalid_command/0)
  end

  defp parse_list_options(args) do
    Options.parse_list_options(args, &invalid_command/0)
  end

  defp parse_tags_options(args) do
    Options.parse_tags_options(args, &invalid_command/0)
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

  defp parse_sync_options(args) do
    Options.parse_sync_options(args, &invalid_command/0)
  end

  defp parse_rm_options(args) do
    Options.parse_rm_options(args, &invalid_command/0)
  end

  defp parse_purge_options(args) do
    Options.parse_purge_options(args, &invalid_command/0)
  end

  defp invalid_command do
    Help.invalid_command()
  end
end
