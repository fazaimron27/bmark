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
- `Bmark.CLI.Opening` — resolves an open target (`{:alias, x}` or `{:search, x}`), prompts to pick among multiple search matches, and shells out to the OS browser opener.
- `Bmark.CLI.Output` / `Help` / `Completion` — rendering, help text, fish completion script.

**Tags** are stored as a single comma-delimited string column (not a join table). Tag filtering in `list_links/1` uses SQLite `fragment` LIKE matching against the delimited string. `Helpers.normalize_tags/1` canonicalizes input before writing.

**Search ranking**: `find_ranked_links/1` sorts by a tiered `match_score` (exact alias < prefix < alias-contains < tag < url), then by descending `visit_count`. `open` increments `visit_count` on success via `Links.increment_visit_count/1`.

**The browser opener is injectable.** `Opening.open_url/2` reads `Application.get_env(:bmark, :url_opener, ...)`, defaulting to `default_open_url/2` (which picks `xdg-open`/`open`/`cmd` by OS and handles incognito on Linux). Tests override `:url_opener` with a stub function to avoid launching real browsers — do the same for any test that exercises `open`.

## Conventions

- New subcommands need matching entries in three places: the dispatch clause in `Commands`, a parser in `Options`, and (for a short form) `Bmark.CLI.Aliases`. Keep the help text in `Bmark.CLI.Help` and the moduledoc in `Mix.Tasks.Bmark` in sync.
- Commands communicate success/failure to the shell via return value (`:ok` / `{:error, atom}`), while user-facing messages go through `IO.puts`. Preserve this split.
- Tests that touch the DB `use Bmark.DataCase` (checks out the SQL sandbox).
