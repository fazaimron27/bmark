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

  describe "delete_link_by_alias/1 (soft delete)" do
    test "tombstones the row and hides it from reads" do
      {:ok, _} = Links.create_link(%{short_alias: "tmp", original_url: "https://example.com"})

      assert {:ok, deleted} = Links.delete_link_by_alias("tmp")
      assert deleted.deleted_at != nil

      # Hidden from every read path.
      assert nil == Links.get_link_by_alias("tmp")
      assert [] == Links.list_links()
      assert [] == Links.list_links(search: "tmp")
    end

    test "excludes tombstoned links' tags from list_tags/0" do
      {:ok, _} =
        Links.create_link(%{short_alias: "a", original_url: "https://a.example", tags: "gone"})

      {:ok, _} =
        Links.create_link(%{short_alias: "b", original_url: "https://b.example", tags: "kept"})

      {:ok, _} = Links.delete_link_by_alias("a")

      tags = Links.list_tags() |> Enum.map(&elem(&1, 0))
      assert "kept" in tags
      refute "gone" in tags
    end

    test "returns not_found when the alias is absent or already tombstoned" do
      {:ok, _} = Links.create_link(%{short_alias: "tmp", original_url: "https://example.com"})
      {:ok, _} = Links.delete_link_by_alias("tmp")

      assert {:error, :not_found} = Links.delete_link_by_alias("tmp")
      assert {:error, :not_found} = Links.delete_link_by_alias("never")
    end

    test "re-adding a tombstoned alias resurrects it with a reset visit count" do
      {:ok, link} =
        Links.create_link(%{short_alias: "tmp", original_url: "https://old.example", tags: "x"})

      _ = Links.increment_visit_count(link)
      {:ok, _} = Links.delete_link_by_alias("tmp")

      assert {:ok, revived} =
               Links.create_link(%{short_alias: "tmp", original_url: "https://new.example"})

      assert revived.deleted_at == nil
      assert revived.visit_count == 0
      assert revived.original_url == "https://new.example"
      # Same physical row is reused, not a duplicate.
      assert revived.id == link.id
      assert %{short_alias: "tmp"} = Links.get_link_by_alias("tmp")
    end
  end

  describe "hard_delete_by_alias/1 and purge_tombstones/0" do
    test "hard delete removes a live row entirely, leaving no tombstone" do
      {:ok, _} = Links.create_link(%{short_alias: "tmp", original_url: "https://example.com"})

      assert {:ok, _} = Links.hard_delete_by_alias("tmp")
      assert nil == Links.get_link_by_alias("tmp")
      assert 0 == Links.count_tombstones()
      # A fresh add gets a brand-new row (no resurrected tombstone).
      assert {:ok, revived} =
               Links.create_link(%{short_alias: "tmp", original_url: "https://x.example"})

      assert revived.visit_count == 0
    end

    test "hard delete also removes an existing tombstone" do
      {:ok, _} = Links.create_link(%{short_alias: "tmp", original_url: "https://example.com"})
      {:ok, _} = Links.delete_link_by_alias("tmp")
      assert 1 == Links.count_tombstones()

      assert {:ok, _} = Links.hard_delete_by_alias("tmp")
      assert 0 == Links.count_tombstones()
    end

    test "hard delete returns not_found for an unknown alias" do
      assert {:error, :not_found} = Links.hard_delete_by_alias("nope")
    end

    test "purge_tombstones removes only tombstoned rows and returns the count" do
      {:ok, _} = Links.create_link(%{short_alias: "live", original_url: "https://live.example"})
      {:ok, _} = Links.create_link(%{short_alias: "dead1", original_url: "https://d1.example"})
      {:ok, _} = Links.create_link(%{short_alias: "dead2", original_url: "https://d2.example"})
      {:ok, _} = Links.delete_link_by_alias("dead1")
      {:ok, _} = Links.delete_link_by_alias("dead2")

      assert {:ok, 2} = Links.purge_tombstones()
      assert 0 == Links.count_tombstones()
      # Live link untouched.
      assert %{short_alias: "live"} = Links.get_link_by_alias("live")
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
