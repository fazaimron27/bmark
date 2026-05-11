defmodule Bmark.CLI.Opening do
  alias Bmark.Links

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
    case :os.type() do
      {:unix, :linux} ->
        linux_incognito_command(url)

      _ ->
        {:error, :incognito_not_supported_on_this_os}
    end
  end

  defp linux_incognito_command(url) do
    candidates = [
      {"google-chrome", ["--incognito", url]},
      {"chromium", ["--incognito", url]},
      {"chromium-browser", ["--incognito", url]},
      {"brave-browser", ["--incognito", url]},
      {"firefox", ["--private-window", url]}
    ]

    case Enum.find(candidates, fn {command, _args} -> System.find_executable(command) != nil end) do
      nil -> {:error, :no_supported_browser_for_incognito}
      command_tuple -> {:ok, command_tuple}
    end
  end
end
