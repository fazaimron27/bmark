# Bmark

Fast local shortlink and bookmark manager. It's a CLI backed by a SQLite database (via Ecto), exposed entirely through the `mix bmark` task — there is no server or web layer.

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

Generate fish shell completions:

```bash
mix bmark completion fish
```

Install fish completions for the current user:

```bash
mkdir -p ~/.config/fish/completions
mix bmark completion fish > ~/.config/fish/completions/bmark.fish
```

Show help:

```bash
mix bmark help
```

Short aliases:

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
mix bmark c fish
```
