defmodule Bmark.CLI.Clipboard do
  @moduledoc """
  Copies text to the OS clipboard.

  The copier is injectable, mirroring `Bmark.CLI.Opening`: `copy/1` reads
  `Application.get_env(:bmark, :clipboard, ...)`, defaulting to
  `default_copy/1`, which picks `pbcopy` (macOS), `clip` (Windows), or
  `wl-copy`/`xclip` (Linux, whichever is installed). Tests override `:clipboard`
  with a stub to avoid touching the real clipboard.
  """

  @doc "Copies `text` using the configured copier. Returns `:ok` or `{:error, reason}`."
  def copy(text) when is_binary(text) do
    copier = Application.get_env(:bmark, :clipboard, &__MODULE__.default_copy/1)

    if is_function(copier, 1) do
      copier.(text)
    else
      {:error, :invalid_clipboard}
    end
  end

  @doc "Default copier: picks the OS clipboard command and feeds `text` to its stdin. Returns `:ok` or `{:error, reason}`."
  def default_copy(text) do
    with {:ok, {command, args}} <- clipboard_command(),
         path when is_binary(path) <-
           System.find_executable(command) || {:error, {:clipboard_not_found, command}} do
      feed_stdin(path, args, text)
    end
  end

  # Feeds `text` to the command's stdin via a Port, then closes stdin (EOF) so
  # the clipboard tool copies and exits. `System.cmd/3` can't supply stdin, so a
  # Port is required. Waits briefly for the exit status.
  defp feed_stdin(path, args, text) do
    port = Port.open({:spawn_executable, path}, [:binary, :exit_status, args: args])
    Port.command(port, text)
    # Closing our end signals EOF on the child's stdin.
    send(port, {self(), :close})

    receive do
      {^port, {:exit_status, 0}} -> :ok
      {^port, {:exit_status, code}} -> {:error, {:clipboard_failed, code}}
      {^port, :closed} -> :ok
    after
      5_000 -> {:error, :clipboard_timeout}
    end
  end

  defp clipboard_command do
    case :os.type() do
      {:unix, :darwin} ->
        {:ok, {"pbcopy", []}}

      {:win32, _} ->
        {:ok, {"clip", []}}

      {:unix, _} ->
        cond do
          System.find_executable("wl-copy") -> {:ok, {"wl-copy", []}}
          System.find_executable("xclip") -> {:ok, {"xclip", ["-selection", "clipboard"]}}
          true -> {:error, :no_supported_clipboard_tool}
        end

      _ ->
        {:error, :clipboard_not_supported_on_this_os}
    end
  end
end
