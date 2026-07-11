defmodule Bmark.CLI.Opening do
  @moduledoc """
  Resolves an open target and launches it in the OS browser.

  `fetch_open_link/1` turns a `{:alias, x}` or `{:search, x}` target into a link,
  prompting the user to pick when a search matches several links. `open_url/2`
  shells out to the browser.

  The opener is injectable: `open_url/2` reads
  `Application.get_env(:bmark, :url_opener, ...)`, defaulting to
  `default_open_url/2` (which picks `open`/`xdg-open`/`cmd` by OS and handles
  Linux incognito). Tests override `:url_opener` with a stub to avoid launching
  a real browser.
  """

  alias Bmark.Links

  @doc "Resolves an open target to `{:ok, link}` or `{:error, {:not_found, query}}` (may prompt on multiple search matches)."
  def fetch_open_link({:alias, short_alias}) do
    case Links.get_link_by_alias(short_alias) do
      nil -> {:error, {:not_found, short_alias}}
      link -> {:ok, link}
    end
  end

  def fetch_open_link({:search, search_text}) do
    case Links.find_ranked_links(search_text) do
      [] ->
        {:error, {:not_found, search_text}}

      [link] ->
        {:ok, link}

      links ->
        choose_link_from_matches(search_text, links)
    end
  end

  @doc """
  Opens `url` using the configured opener (`:url_opener`, defaulting to
  `default_open_url/2`). `opts` may include `incognito: true`.
  """
  def open_url(url, opts) do
    opener = Application.get_env(:bmark, :url_opener, &__MODULE__.default_open_url/2)

    cond do
      is_function(opener, 2) ->
        opener.(url, opts)

      is_function(opener, 1) ->
        opener.(url)

      true ->
        {:error, :invalid_url_opener}
    end
  end

  @doc "Default opener: picks the OS browser command and runs it. Returns `:ok` or `{:error, reason}`."
  def default_open_url(url) do
    default_open_url(url, [])
  end

  def default_open_url(url, opts) do
    with {:ok, {command, args}} <- opener_command(url, opts) do
      case System.find_executable(command) do
        nil ->
          {:error, {:opener_not_found, command}}

        _path ->
          case System.cmd(command, args, stderr_to_stdout: true) do
            {_output, 0} ->
              :ok

            {output, code} ->
              {:error, {:opener_failed, code, String.trim(output)}}
          end
      end
    end
  end

  defp choose_link_from_matches(search_text, links) do
    IO.puts("Multiple matches found for '#{search_text}':")

    Enum.with_index(links, 1)
    |> Enum.each(fn {link, idx} ->
      IO.puts("  #{idx}) #{link.short_alias} -> #{link.original_url}")
    end)

    answer =
      IO.gets("Select a number (1-#{length(links)}) or 'q' to cancel: ")
      |> normalize_input()

    case parse_selection(answer, length(links)) do
      {:ok, idx} ->
        {:ok, Enum.at(links, idx - 1)}

      :cancel ->
        {:error, :selection_cancelled}

      :invalid ->
        IO.puts("Invalid selection")
        {:error, :invalid_command}
    end
  end

  defp normalize_input(:eof), do: "q"
  defp normalize_input({:error, _reason}), do: "q"

  defp normalize_input(value) when is_binary(value),
    do: value |> String.trim() |> String.downcase()

  defp parse_selection("q", _max), do: :cancel

  defp parse_selection(value, max) do
    case Integer.parse(value) do
      {idx, ""} when idx >= 1 and idx <= max -> {:ok, idx}
      _ -> :invalid
    end
  end

  defp opener_command(url, opts) do
    incognito? = Keyword.get(opts, :incognito, false)

    if incognito? do
      incognito_opener_command(url)
    else
      {:ok, normal_opener_command(url)}
    end
  end

  defp normal_opener_command(url) do
    case :os.type() do
      {:unix, :darwin} ->
        {"open", [url]}

      {:win32, _} ->
        {"cmd", ["/c", "start", "", url]}

      _ ->
        {"xdg-open", [url]}
    end
  end

  defp incognito_opener_command(url) do
    incognito_opener_command(url, :os.type())
  end

  @doc """
  Resolves the incognito browser command for `url` on `os_type` (defaults to the
  host OS). Exposed with an explicit `os_type` so every platform branch is
  testable on any host. Returns `{:ok, {command, args}}` or an `{:error, _}`.

  On Linux the first *installed* browser is chosen; on macOS/Windows the launcher
  (`open`/`cmd`) is fixed and the first candidate browser is used (the OS resolves
  which browsers are actually present).
  """
  def incognito_opener_command(url, os_type) do
    case os_type do
      {:unix, :linux} ->
        find_incognito_browser(incognito_candidates(url, os_type))

      {:unix, :darwin} ->
        require_launcher("open", incognito_candidates(url, os_type))

      {:win32, _} ->
        require_launcher("cmd", incognito_candidates(url, os_type))

      _ ->
        {:error, :incognito_not_supported_on_this_os}
    end
  end

  @doc "Returns the ordered `{command, args}` incognito candidates for `url` on `os_type` (pure; no executable lookup)."
  def incognito_candidates(url, {:unix, :linux}) do
    [
      {"zen-browser", ["--private-window", url]},
      {"google-chrome", ["--incognito", url]},
      {"chromium", ["--incognito", url]},
      {"chromium-browser", ["--incognito", url]},
      {"brave-browser", ["--incognito", url]},
      {"firefox", ["--private-window", url]}
    ]
  end

  # macOS: `open -na <App> --args <private-flag> <url>` launches a fresh instance
  # of the browser app in private mode. `-n` forces a new instance so the flag
  # takes effect even when the browser is already running.
  def incognito_candidates(url, {:unix, :darwin}) do
    [
      {"open", ["-na", "Google Chrome", "--args", "--incognito", url]},
      {"open", ["-na", "Brave Browser", "--args", "--incognito", url]},
      {"open", ["-na", "Chromium", "--args", "--incognito", url]},
      {"open", ["-na", "Microsoft Edge", "--args", "--inprivate", url]},
      {"open", ["-na", "Firefox", "--args", "--private-window", url]}
    ]
  end

  # Windows: launch via `cmd /c start "" <browser> <private-flag> <url>`.
  def incognito_candidates(url, {:win32, _}) do
    [
      {"cmd", ["/c", "start", "", "chrome", "--incognito", url]},
      {"cmd", ["/c", "start", "", "msedge", "--inprivate", url]},
      {"cmd", ["/c", "start", "", "brave", "--incognito", url]},
      {"cmd", ["/c", "start", "", "firefox", "--private-window", url]}
    ]
  end

  def incognito_candidates(_url, _os_type), do: []

  # macOS/Windows always launch through a fixed tool (`open`/`cmd`); use the first
  # candidate browser when that launcher is present.
  defp require_launcher(launcher, candidates) do
    if System.find_executable(launcher) do
      {:ok, hd(candidates)}
    else
      {:error, :no_supported_browser_for_incognito}
    end
  end

  defp find_incognito_browser(candidates) do
    case Enum.find(candidates, fn {command, _args} -> System.find_executable(command) != nil end) do
      nil -> {:error, :no_supported_browser_for_incognito}
      command_tuple -> {:ok, command_tuple}
    end
  end
end
