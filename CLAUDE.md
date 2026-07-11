# CLAUDE.md

This file provides guidance to Claude Code (claude.ai/code) when working with code in this repository.

## What this is

`bmark` is a local shortlink/bookmark manager, exposed entirely through the `mix bmark` Mix task. There is no server or web layer — it's a CLI backed by a SQLite database (via Ecto). See README.md for the full user-facing command reference.

## Commands

```bash
mix deps.get                         # install dependencies
mix ecto.create                      # create the SQLite DB (see paths below)
mix ecto.migrate                     # run migrations
mix compile

mix test                             # run all tests
mix test test/bmark/links_test.exs   # run one test file
mix test test/bmark/links_test.exs:42  # run the test at a specific line

mix format                           # format (config in .formatter.exs)

mix bmark <command> [...]            # run the CLI (see README.md)
```

The database lives at `~/.config/bmark/database.sqlite3` for dev/prod, and `$TMPDIR/bmark_test.sqlite3` for tests. Tests use the Ecto SQL Sandbox (`config/test.exs`), so they run against a real SQLite file but roll back per test.

## Architecture

The request flow for every command is a fixed pipeline, entered from `Mix.Tasks.Bmark`:

```
mix bmark ARGS
  → Bmark.CLI.run/1
    → Bmark.CLI.Aliases.expand/1   # rewrites short command aliases (a→add, ls→list, …)
    → Bmark.CLI.Commands.run/1     # pattern-matches on the command word, dispatches
```

`Bmark.CLI.Commands` is the dispatch hub. Each `run(["<cmd>" | args])` clause: (1) delegates argument parsing to `Bmark.CLI.Options`, (2) calls into a context module, (3) prints output and returns `:ok` or `{:error, reason}`. A catch-all clause routes unknown commands to `Help.invalid_command/0`.

**Layer boundaries** — keep these separate when adding a command:
- `Bmark.CLI.Options` — pure argument/flag parsing. Every parser takes an `invalid_command_handler` callback and returns `{:ok, parsed}` or `{:error, :invalid_command}`. Validation of flag *shape* (empty strings, positive ints, allowed enum values) happens here.
- `Bmark.Links` — the Ecto context; the only place that builds queries and touches `Repo`. Filtering/search/ranking logic (e.g. `list_links/1`, `find_ranked_links/1`, `match_score/2`) lives here.
- `Bmark.Link` — the schema + changeset. Data-level validation (URL must be http/https, alias has no spaces, tag charset, uniqueness) lives in the changeset, not in Options.
- `Bmark.Backup` — JSON import/export/backup logic (versioned payload with `format_version`).
- `Bmark.Sync` — two-way reconciliation with a remote Turso database (`mix bmark sync`). Local SQLite stays authoritative; the cloud is contacted only during a sync. Merges per `short_alias` with last-writer-wins by `updated_at` and `visit_count = max`. Deletions propagate as tombstones (see below). Pulls apply via `Links.upsert_synced_link/1` (which preserves the remote timestamps through `Link.sync_changeset/2`); the merge itself is a pure function (`Sync.plan/2`).
- `Bmark.Purge` — permanently deletes tombstones (`mix bmark purge`): drops every soft-deleted row locally and, when a remote is configured, on the Turso DB too (`Client.purge_tombstones/1`, a `DELETE ... WHERE deleted_at IS NOT NULL`). Degrades to a local-only purge when unconfigured. Uses the same injectable `:turso_client` as `Bmark.Sync`.
- `Bmark.Turso.Config` — resolves the remote target (URL + auth token + optional encryption key) at runtime from `TURSO_DATABASE_URL` / `TURSO_AUTH_TOKEN` / `BMARK_SYNC_KEY` (or a `config :bmark, :turso` override). Normalizes `libsql://` → `https://`. Derives `:encryption_key` from the passphrase via `Crypto.derive_key/1` (nil when unset). No secrets are compiled in.
- `Bmark.Env` — loads `.env`/`.env.local` (via `Dotenvy`) into the process environment. Called once from `Mix.Tasks.Bmark.run/1`, *not* from library code, so the test suite stays hermetic. Gap-fill precedence: a `.env` value is applied only when the variable is unset, so a real export always wins.
- `Bmark.Turso.Client` — the only module that touches the network: HTTP transport over Turso's Hrana `POST /v2/pipeline` endpoint (via `Req`). Implements `Bmark.Turso.Client.Behaviour`. Wire-shaping (`build_requests/1`) and decoding (`decode_results/1`) are pure and unit-tested. Encrypts `original_url`/`tags` on push and decrypts on pull via `Crypto.encrypt_link/2` / `decrypt_all/2`, so `Sync` only ever sees cleartext.
- `Bmark.Turso.Crypto` — pure client-side encryption for `original_url` and `tags`. AES-256-GCM with `"bm1:"` envelope format (`iv::12 <> tag::16 <> ciphertext`, base64-encoded). AAD is `"<short_alias>:<field>"` to prevent cross-row/cross-column ciphertext swaps. Key derived from a passphrase via Argon2id (`derive_key/1`). Mixed-state guards in `decrypt_link/2` handle all combos of key-present/absent × ciphertext/cleartext without corruption. No network dependency — unit-tested in isolation.
- `Bmark.CLI.Opening` — resolves an open target (`{:alias, x}` or `{:search, x}`), prompts to pick among multiple search matches, and shells out to the OS browser opener.
- `Bmark.CLI.Clipboard` — copies text to the OS clipboard. Injectable via `Application.get_env(:bmark, :clipboard, ...)`, same pattern as `:url_opener`. Picks `pbcopy`/`clip`/`wl-copy`/`xclip` by OS.
- `Bmark.CLI.Spec` — single source of truth for the command surface. Every subcommand's canonical name, aliases, usage, completions, and flags are declared here; `Aliases`, `Help`, `Completion`, `Options`, and the Mix task moduledoc are all derived from it.
- `Bmark.Tags` — tag parsing, canonicalization, and validation rules. Knows the delimiter and allowed charset so `Link` changeset validation and CLI-side normalization stay in sync.
- `Bmark.CLI.Output` / `Help` / `Completion` — rendering, help text, fish completion script.

**Tags** are stored as a single comma-delimited string column (not a join table). Tag filtering in `list_links/1` uses SQLite `fragment` LIKE matching against the delimited string. `Helpers.normalize_tags/1` canonicalizes input before writing.

**Search ranking**: `find_ranked_links/1` sorts by a tiered `match_score` (exact alias < prefix < alias-contains < tag < url), then by descending `visit_count`. `open` increments `visit_count` on success via `Links.increment_visit_count/1`.

**Soft delete / tombstones**: `rm` doesn't hard-delete — `Links.delete_link_by_alias/1` stamps `deleted_at` (and bumps `updated_at`), turning the row into a tombstone. Every read path (`get_link_by_alias/1`, `list_links/1`, `list_tags/0`) filters `where: is_nil(l.deleted_at)`, so tombstones are invisible to users but still visible to sync (`Links.list_all_for_sync/0`), which is how deletions propagate. The `short_alias` unique index is partial (`WHERE deleted_at IS NULL`) so an alias can be re-added after deletion; `create_link/1` resurrects a tombstone in place (clears `deleted_at`, resets `visit_count`) rather than inserting a duplicate. `rm --force` (`Links.hard_delete_by_alias/1`) bypasses the tombstone and physically deletes now; `mix bmark purge` (`Bmark.Purge`) drops tombstones for good, locally and remotely.

**The browser opener is injectable.** `Opening.open_url/2` reads `Application.get_env(:bmark, :url_opener, ...)`, defaulting to `default_open_url/2` (which picks `xdg-open`/`open`/`cmd` by OS and handles incognito on Linux). Tests override `:url_opener` with a stub function to avoid launching real browsers — do the same for any test that exercises `open`.

**The Turso client is injectable too.** `Bmark.Sync` reads `Application.get_env(:bmark, :turso_client, Bmark.Turso.Client)`, following the same pattern. Sync tests set `:turso_client` to `Bmark.Turso.StubClient` (an in-memory Agent-backed stub in `test/support/`) plus a `:turso` config override, so they never hit the network.

## Conventions

- New subcommands need matching entries in three places: the dispatch clause in `Commands`, a parser in `Options`, and (for a short form) `Bmark.CLI.Aliases`. Keep the help text in `Bmark.CLI.Help` and the moduledoc in `Mix.Tasks.Bmark` in sync.
- The command surface is driven by `Bmark.CLI.Spec`; adding a command there changes the generated help and fish-completion output, so regenerate the golden fixtures in `test/support/fixtures/` (`help.golden`, `completion_fish.golden`) and review the diff — `Bmark.CLI.SnapshotTest` pins them byte-for-byte.
- Commands communicate success/failure to the shell via return value (`:ok` / `{:error, atom}`), while user-facing messages go through `IO.puts`. Preserve this split.
- Tests that touch the DB `use Bmark.DataCase` (checks out the SQL sandbox).
