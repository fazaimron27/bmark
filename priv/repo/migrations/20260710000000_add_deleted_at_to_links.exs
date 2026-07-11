defmodule Bmark.Repo.Migrations.AddDeletedAtToLinks do
  use Ecto.Migration

  # Soft-delete support for cloud sync: `rm` now stamps `deleted_at` instead of
  # hard-deleting the row, so a deletion on one machine can propagate to others
  # as a tombstone (see Bmark.Sync). All read paths filter out tombstoned rows,
  # so day-to-day behavior is unchanged. A partial index keeps alias uniqueness
  # scoped to live rows, allowing an alias to be re-added after deletion.
  def change do
    alter table(:links) do
      add :deleted_at, :naive_datetime, null: true
    end

    drop unique_index(:links, [:short_alias])
    create unique_index(:links, [:short_alias], where: "deleted_at IS NULL", name: :links_short_alias_index)
  end
end
