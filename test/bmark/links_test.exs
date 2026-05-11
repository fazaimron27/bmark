defmodule Bmark.LinksTest do
  use Bmark.DataCase, async: false

  alias Bmark.Link
  alias Bmark.Links

  describe "create_link/1" do
    test "rejects aliases containing spaces" do
      assert {:error, changeset} =
               Links.create_link(%{short_alias: "my alias", original_url: "https://example.com"})

      assert "must not contain spaces" in errors_on(changeset).short_alias
    end

    test "enforces unique short_alias" do
      assert {:ok, _link} =
               Links.create_link(%{short_alias: "gh", original_url: "https://github.com"})

      assert {:error, changeset} =
               Links.create_link(%{short_alias: "gh", original_url: "https://git-scm.com"})

      assert "has already been taken" in errors_on(changeset).short_alias
    end

    test "defaults visit_count to 0" do
      assert {:ok, link} =
               Links.create_link(%{short_alias: "docs", original_url: "https://elixir-lang.org"})

      assert link.visit_count == 0
      assert link.tags == ""
    end

    test "accepts normalized tag strings" do
      assert {:ok, link} =
               Links.create_link(%{
                 short_alias: "ecto",
                 original_url: "https://hexdocs.pm/ecto",
                 tags: "db,elixir,orm"
               })

      assert link.tags == "db,elixir,orm"
    end

    test "rejects invalid tag values" do
      assert {:error, changeset} =
               Links.create_link(%{
                 short_alias: "bad-tags",
                 original_url: "https://example.com",
                 tags: "valid,not ok"
               })

      assert "contains invalid tag 'not ok'" in errors_on(changeset).tags
    end

    test "rejects non-http(s) urls" do
      assert {:error, changeset} =
               Links.create_link(%{short_alias: "bad", original_url: "ftp://example.com/file"})

      assert "must be a valid http or https URL" in errors_on(changeset).original_url
    end

    test "rejects urls with missing host" do
      assert {:error, changeset} =
               Links.create_link(%{short_alias: "bad2", original_url: "https:///path-only"})

      assert "must be a valid http or https URL" in errors_on(changeset).original_url
    end

    test "rejects urls containing spaces" do
      assert {:error, changeset} =
               Links.create_link(%{short_alias: "bad3", original_url: "https://exa mple.com"})

      assert "must be a valid http or https URL" in errors_on(changeset).original_url
    end
  end

  describe "increment_visit_count/1" do
    test "increments visit_count atomically" do
      assert {:ok, link} =
               Links.create_link(%{short_alias: "hex", original_url: "https://hex.pm"})

      assert %Link{visit_count: 1} = Links.increment_visit_count(link)
      assert %Link{visit_count: 2} = Links.increment_visit_count(link)
    end
  end

  describe "update_link_by_alias/2" do
    test "updates existing link fields" do
      {:ok, _link} =
        Links.create_link(%{
          short_alias: "ecto",
          original_url: "https://hexdocs.pm/ecto",
          tags: "db"
        })

      assert {:ok, link} =
               Links.update_link_by_alias("ecto",
                 short_alias: "ecto2",
                 original_url: "https://hexdocs.pm/ecto_sql",
                 tags: "elixir,sql"
               )

      assert link.short_alias == "ecto2"
      assert link.original_url == "https://hexdocs.pm/ecto_sql"
      assert link.tags == "elixir,sql"
      assert nil == Links.get_link_by_alias("ecto")
      assert %{short_alias: "ecto2"} = Links.get_link_by_alias("ecto2")
    end

    test "returns not_found for missing alias" do
      assert {:error, :not_found} =
               Links.update_link_by_alias("missing", original_url: "https://example.com")
    end
  end

  describe "list_links/1" do
    test "filters by exact tag" do
      {:ok, _} =
        Links.create_link(%{
          short_alias: "ecto",
          original_url: "https://hexdocs.pm/ecto",
          tags: "db,elixir"
        })

      {:ok, _} =
        Links.create_link(%{short_alias: "news", original_url: "https://news.ycombinator.com"})

      [result] = Links.list_links(tag: "elixir")
      assert result.short_alias == "ecto"
    end

    test "searches across alias, url, and tags" do
      {:ok, _} =
        Links.create_link(%{
          short_alias: "ecto",
          original_url: "https://hexdocs.pm/ecto",
          tags: "db,elixir"
        })

      {:ok, _} =
        Links.create_link(%{short_alias: "hn", original_url: "https://news.ycombinator.com"})

      assert [match] = Links.list_links(search: "hexdocs")
      assert match.short_alias == "ecto"

      assert [match] = Links.list_links(search: "ELIXIR")
      assert match.short_alias == "ecto"

      assert [match] = Links.list_links(search: "hn")
      assert match.short_alias == "hn"
    end
  end

  describe "find_best_link/1" do
    test "prefers exact alias over broader matches" do
      {:ok, _} =
        Links.create_link(%{
          short_alias: "ecto",
          original_url: "https://hexdocs.pm/ecto",
          tags: "elixir"
        })

      {:ok, _} =
        Links.create_link(%{
          short_alias: "ecto-sql",
          original_url: "https://hexdocs.pm/ecto_sql",
          tags: "database"
        })

      assert %{short_alias: "ecto"} = Links.find_best_link("ecto")
    end

    test "prefers higher visit_count when match score ties" do
      {:ok, alpha} =
        Links.create_link(%{short_alias: "hex-alpha", original_url: "https://a.example"})

      {:ok, beta} =
        Links.create_link(%{short_alias: "hex-beta", original_url: "https://b.example"})

      Links.increment_visit_count(beta)
      Links.increment_visit_count(beta)
      Links.increment_visit_count(alpha)

      assert %{short_alias: "hex-beta"} = Links.find_best_link("hex")
    end

    test "returns nil for empty search text" do
      assert nil == Links.find_best_link("   ")
    end
  end

  describe "find_ranked_links/1" do
    test "returns ranked matches for search text" do
      {:ok, alpha} =
        Links.create_link(%{short_alias: "hex-alpha", original_url: "https://a.example"})

      {:ok, beta} =
        Links.create_link(%{short_alias: "hex-beta", original_url: "https://b.example"})

      Links.increment_visit_count(beta)
      Links.increment_visit_count(beta)
      Links.increment_visit_count(alpha)

      assert [%{short_alias: "hex-beta"}, %{short_alias: "hex-alpha"}] =
               Links.find_ranked_links("hex")
    end

    test "returns empty list for blank search text" do
      assert [] == Links.find_ranked_links("  ")
    end
  end

  defp errors_on(changeset) do
    Ecto.Changeset.traverse_errors(changeset, fn {message, opts} ->
      Regex.replace(~r"%{(\w+)}", message, fn _, key ->
        opts |> Keyword.get(String.to_existing_atom(key), key) |> to_string()
      end)
    end)
  end
end
