defmodule Bmark.Links do
  import Ecto.Query, only: [from: 2]

  alias Bmark.Link
  alias Bmark.Repo

  def create_link(attrs) do
    %Link{}
    |> Link.changeset(attrs)
    |> Repo.insert()
  end

  def get_link_by_alias(short_alias) when is_binary(short_alias) do
    Repo.get_by(Link, short_alias: short_alias)
  end

  def find_best_link(search_text) when is_binary(search_text) do
    search_text
    |> find_ranked_links()
    |> List.first()
  end

  def find_ranked_links(search_text) when is_binary(search_text) do
    search_text = String.trim(search_text)

    if search_text == "" do
      []
    else
      needle = String.downcase(search_text)

      list_links(search: search_text)
      |> Enum.sort_by(fn link ->
        {
          match_score(link, needle),
          -link.visit_count,
          String.downcase(link.short_alias)
        }
      end)
    end
  end

  def list_links(opts \\ []) do
    prefix = Keyword.get(opts, :prefix)
    top = Keyword.get(opts, :top)
    tag = Keyword.get(opts, :tag)
    search = Keyword.get(opts, :search)

    base_query =
      if is_binary(prefix) and prefix != "" do
        from(l in Link, where: like(l.short_alias, ^"#{prefix}%"))
      else
        Link
      end

    base_query =
      if is_binary(tag) and tag != "" do
        from(l in base_query,
          where:
            fragment(
              "(',' || lower(?) || ',') LIKE ?",
              l.tags,
              ^"%,#{String.downcase(tag)},%"
            )
        )
      else
        base_query
      end

    base_query =
      if is_binary(search) and search != "" do
        needle = "%#{String.downcase(search)}%"

        from(l in base_query,
          where:
            fragment("lower(?) LIKE ?", l.short_alias, ^needle) or
              fragment("lower(?) LIKE ?", l.original_url, ^needle) or
              fragment("lower(?) LIKE ?", l.tags, ^needle)
        )
      else
        base_query
      end

    query =
      case top do
        n when is_integer(n) and n > 0 ->
          from(l in base_query, order_by: [desc: l.visit_count, asc: l.short_alias], limit: ^n)

        _ ->
          from(l in base_query, order_by: [asc: l.short_alias])
      end

    Repo.all(query)
  end

  def delete_link_by_alias(short_alias) when is_binary(short_alias) do
    case get_link_by_alias(short_alias) do
      nil ->
        {:error, :not_found}

      link ->
        Repo.delete(link)
    end
  end

  def update_link_by_alias(short_alias, attrs)
      when is_binary(short_alias) and (is_list(attrs) or is_map(attrs)) do
    attrs_map = if is_map(attrs), do: attrs, else: Enum.into(attrs, %{})

    case get_link_by_alias(short_alias) do
      nil ->
        {:error, :not_found}

      link ->
        link
        |> Link.changeset(attrs_map)
        |> Repo.update()
    end
  end

  def increment_visit_count(%Link{id: id}) do
    from(l in Link, where: l.id == ^id)
    |> Repo.update_all(inc: [visit_count: 1])

    Repo.get(Link, id)
  end

  defp match_score(link, needle) do
    alias_text = String.downcase(link.short_alias || "")
    url_text = String.downcase(link.original_url || "")
    tags_text = String.downcase(link.tags || "")

    cond do
      alias_text == needle -> 0
      String.starts_with?(alias_text, needle) -> 1
      String.contains?(alias_text, needle) -> 2
      String.contains?(tags_text, needle) -> 3
      String.contains?(url_text, needle) -> 4
      true -> 5
    end
  end
end
