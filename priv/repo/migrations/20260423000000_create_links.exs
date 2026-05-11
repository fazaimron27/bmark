defmodule Bmark.Repo.Migrations.CreateLinks do
  use Ecto.Migration

  def change do
    create table(:links) do
      add :short_alias, :string, null: false
      add :original_url, :string, null: false
      add :tags, :string, null: false, default: ""
      add :visit_count, :integer, null: false, default: 0

      timestamps()
    end

    create unique_index(:links, [:short_alias])
  end
end
