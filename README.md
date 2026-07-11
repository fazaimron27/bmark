# Bmark

Fast local shortlink and bookmark manager. It's a CLI backed by a SQLite database (via Ecto), exposed entirely through the `mix bmark` task, there is no server or web layer.

The database lives at `~/.config/bmark/database.sqlite3`.

## Setup

```bash
mix deps.get       # install dependencies
mix ecto.create    # create the SQLite database
mix ecto.migrate   # run migrations
```

## Commands

Add a link:

```bash
mix bmark add <short_alias> <original_url>
```

Add a link with tags:

```bash
mix bmark add <short_alias> <original_url> --tags <comma_separated_tags>
```

Edit an existing link:

```bash
mix bmark edit <short_alias> --url <original_url>
```

Rename alias and update tags:

```bash
mix bmark edit <short_alias> --rename <new_alias> --tags <comma_separated_tags>
```

The URL must be a valid `http://` or `https://` URL.

Get a link by alias:

```bash
mix bmark get <short_alias>
```

Output a link as JSON (composable with `jq`):

```bash
mix bmark get <short_alias> --json
```

Copy a link's URL to the clipboard:

```bash
mix bmark get <short_alias> --copy
```

Open a link in the default browser:

```bash
mix bmark open <short_alias>
```

Open the best matching link by search text:

```bash
mix bmark open --search <text>
```

If multiple links match the search text, bmark shows a numbered selection menu so you can choose which one to open.

Open a link in incognito/private mode:

```bash
mix bmark open --incognito <short_alias>
```

Incognito is supported on Linux (Chrome/Chromium/Brave/Firefox), macOS (via `open -na`), and Windows (via `start`), picking the first available browser.

Open by search in incognito/private mode:

```bash
mix bmark open --incognito --search <text>
```

Remove a link by alias:

```bash
mix bmark rm <short_alias>
```

`rm` is a soft delete: the bookmark disappears from every listing immediately and
the deletion propagates on the next `sync` (see Cloud sync below). To hard-delete
a row right now without leaving a tombstone, use `--force`:

```bash
mix bmark rm <short_alias> --force
```

With sync configured, force-removed aliases can still reappear from the remote
until they're removed there too, use `purge` for that (below).

List saved links:

```bash
mix bmark list
```

Filter list by alias prefix:

```bash
mix bmark list --prefix <alias_prefix>
```

Filter list by tag:

```bash
mix bmark list --tag <tag>
```

Search links by alias, URL, or tags:

```bash
mix bmark list --search <text>
```

Show top visited links:

```bash
mix bmark list --top <count>
```

Sort the list by a field (`alias`, `visits`, `recent`, or `created`):

```bash
mix bmark list --sort recent
```

Output the list as JSON:

```bash
mix bmark list --json
```

List all tags with their usage counts:

```bash
mix bmark tags
```

Output tag counts as JSON:

```bash
mix bmark tags --json
```

Export all links to a JSON file:

```bash
mix bmark export <file_path>
```

Import links from JSON (default mode skips existing aliases):

```bash
mix bmark import <file_path>
```

Import and update existing aliases when they already exist:

```bash
mix bmark import <file_path> --mode upsert
```

Preview an import without writing changes:

```bash
mix bmark import <file_path> --dry-run
```

Dry run output prints a preview of each row before the summary, so you can see what would be created, updated, skipped, or rejected.

Create a timestamped backup in the default backups directory:

```bash
mix bmark backup
```

Create a timestamped backup in a custom directory:

```bash
mix bmark backup --dir <directory>
```

## Cloud sync (Turso)

bmark is local-first: the SQLite database at `~/.config/bmark/database.sqlite3`
is always the source of truth, and every command reads and writes it directly.
Cloud sync is entirely optional and the remote database is contacted *only* when
you run `mix bmark sync`.

Sync talks to a [Turso](https://turso.tech) (libSQL) database over its HTTP
`/v2/pipeline` endpoint, there is no native driver or embedded replica, so the
local workflow stays exactly as it was and works offline.

Set up a database once (using the Turso CLI):

```bash
turso db create bmark
turso db show bmark --http-url      # -> https://bmark-<org>.turso.io
turso db tokens create bmark        # -> the auth token
```

Then export the two environment variables bmark reads at runtime:

```bash
export TURSO_DATABASE_URL="libsql://bmark-<org>.turso.io"   # https:// also works
export TURSO_AUTH_TOKEN="<token>"
```

Or, instead of exporting them, put them in a `.env` file, bmark loads `.env`
and `.env.local` automatically on every `mix bmark` run (via
[dotenvy](https://hex.pm/packages/dotenvy)). Copy the template and fill it in:

```bash
cp .env.example .env.local
# edit .env.local with your TURSO_DATABASE_URL and TURSO_AUTH_TOKEN
```

Real exported environment variables always take precedence over the `.env`
files, and `.env`/`.env.local` are gitignored so secrets stay out of version
control.

Sync (two-way): local changes are pushed up, remote changes are pulled down, and
conflicts on the same alias are resolved last-writer-wins by `updated_at`, with
`visit_count` taking the max of the two:

```bash
mix bmark sync
```

Deletions sync too. `mix bmark rm` soft-deletes (the row is kept as a hidden
tombstone and disappears from every listing), so the deletion propagates on the
next sync instead of the alias reappearing from the other side. A tombstone and a
re-add are resolved by the same last-writer-wins rule: re-adding an alias after
it was deleted elsewhere resurrects it if your `add` is newer than the deletion.

Preview a sync without writing anything (locally or remotely):

```bash
mix bmark sync --dry-run
```

Deleted bookmarks are kept as hidden tombstones so the deletion can propagate.
To reclaim them permanently, deleting every tombstone locally and, when a remote
is configured, on the Turso database too so they never resurrect, run `purge`:

```bash
mix bmark purge
```

Preview what a purge would remove without deleting anything:

```bash
mix bmark purge --dry-run
```

Purge is a maintenance step: run it once your machines have synced, so a
tombstone isn't dropped before another device has seen the deletion. Without a
remote configured, `purge` cleans local tombstones only.

The remote schema is created automatically on first sync. If the environment
variables are not set, `sync` prints setup instructions and exits non-zero
without touching your local data.

### End-to-end encryption

By default, sync stores `original_url` and `tags` in the clear on the remote
database. To encrypt them client-side before they leave your machine, set a
passphrase:

```bash
export BMARK_SYNC_KEY="your secret passphrase"
```

Or add it to `.env.local`:

```
BMARK_SYNC_KEY=your secret passphrase
```

When set, bmark derives a 32-byte key (Argon2id) from the passphrase and
encrypts `original_url` and `tags` with AES-256-GCM before pushing. Every
device that shares the same passphrase can decrypt the remote data. The remote
still sees `short_alias`, `visit_count`, and timestamps (they're needed for the
merge), so this is *near*-zero-knowledge, not full.

**Key loss = data loss.** The remote copy becomes permanently unreadable without
the passphrase, that's the point. There is no recovery mechanism.

If you enable encryption on a remote that already has cleartext data, the
existing rows are decrypted fine (they're just cleartext) and re-encrypted on
the next push, no manual migration needed.

## Fish shell completions

Generate fish shell completions:

```bash
mix bmark completion fish
```

Install fish completions for the current user:

```bash
mkdir -p ~/.config/fish/completions
mix bmark completion fish > ~/.config/fish/completions/bmark.fish
```

## Run bmark from anywhere (fish)

Because bmark is a Mix task, it normally has to be run from the project
directory. This fish function wraps it so you can call `bmark` (or `bm`) from any
directory, it `cd`s into the project, runs the task, and returns. Add it to
`~/.config/fish/config.fish` (or a file in `~/.config/fish/functions/`), and edit
`bmark_dir` to point at your checkout:

```fish
function bmark --description "Run bmark from anywhere"
    set -l bmark_dir /path/to/bmark

    if not test -d $bmark_dir
        echo "Directory not found: $bmark_dir"
        return 1
    end

    pushd $bmark_dir > /dev/null; or return 1

    if test (count $argv) -eq 0
        mix bmark help
    else
        mix bmark $argv
    end

    popd > /dev/null
end

alias bm=bmark
```

With this in place you can run e.g. `bmark add gh https://github.com` or
`bm ls` from anywhere. The fish completions above already recognize the `bmark`
command, so tab-completion works for the wrapper too.

## Short aliases

```bash
mix bmark a <short_alias> <original_url>
mix bmark e <short_alias> --url <original_url>
mix bmark g <short_alias>
mix bmark o <short_alias>
mix bmark r <short_alias>          # also: del, delete
mix bmark ls
mix bmark tg
mix bmark ex <file_path>
mix bmark im <file_path>
mix bmark bk
mix bmark sy
mix bmark pu
mix bmark c fish
```
