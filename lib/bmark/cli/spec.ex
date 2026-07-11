defmodule Bmark.CLI.Spec do
  @moduledoc """
  The single source of truth for the CLI's command surface.

  Every subcommand — its canonical name, short aliases, one-line description,
  usage string(s), positional-completion kind, and flags — is described once in
  `@commands`. The alias map (`Bmark.CLI.Aliases`), help text (`Bmark.CLI.Help`),
  the fish completion script (`Bmark.CLI.Completion`), the Mix task moduledoc,
  and the `OptionParser` switch/alias lists (`Bmark.CLI.Options`) are all derived
  from this data, so adding a command or flag is a one-place edit.

  Shape-level *validation* (empty-string checks, positive ints, enum membership)
  is deliberately NOT described here — it stays as bespoke logic in
  `Bmark.CLI.Options`.

  ## Command map fields

    * `:name` — canonical command word
    * `:aliases` — short aliases, order preserved
    * `:desc` — one-line description (completion `-d`, help alias notes)
    * `:usage` — list of verbatim usage strings shown after `mix bmark `; kept
      literal because help/moduledoc order flags differently than the parser
    * `:complete` — positional completion kind: `:alias`, `:file`, or `:none`
    * `:subvalues` — fixed positional completions as `{value, desc}` tuples
    * `:flags` — list of flag maps

  ## Flag map fields

    * `:key` — the `OptionParser` atom (stored explicitly; e.g. `:dry_run`, never
      derived from `"dry-run"`)
    * `:long` — the `--long` name as text
    * `:short` — single-char alias string, or `nil`
    * `:type` — `:string`, `:boolean`, or `:integer` (drives both the parser
      `strict:` type and whether completion emits `-r`)
    * `:desc` — completion `-d` text
    * `:values` — enum values (e.g. `["skip", "upsert"]`) or `[]`
  """

  @commands [
    %{
      name: "add",
      aliases: ["a"],
      desc: "Add a bookmark",
      usage: ["add <short_alias> <original_url> [--tags <comma_separated_tags>]"],
      complete: :none,
      subvalues: [],
      flags: [
        %{
          key: :tags,
          long: "tags",
          short: "T",
          type: :string,
          desc: "Comma-separated tags",
          values: []
        }
      ]
    },
    %{
      name: "edit",
      aliases: ["e"],
      desc: "Edit a bookmark",
      usage: [
        "edit <short_alias> [--url <original_url>] [--tags <comma_separated_tags>] [--rename <new_alias>]"
      ],
      complete: :alias,
      subvalues: [],
      flags: [
        %{key: :url, long: "url", short: "u", type: :string, desc: "New URL", values: []},
        %{
          key: :tags,
          long: "tags",
          short: "T",
          type: :string,
          desc: "Comma-separated tags",
          values: []
        },
        %{key: :rename, long: "rename", short: "r", type: :string, desc: "New alias", values: []}
      ]
    },
    %{
      name: "get",
      aliases: ["g"],
      desc: "Print bookmark URL",
      usage: ["get <short_alias> [--json] [--copy]"],
      complete: :alias,
      subvalues: [],
      flags: [
        %{
          key: :json,
          long: "json",
          short: "j",
          type: :boolean,
          desc: "Output as JSON",
          values: []
        },
        %{
          key: :copy,
          long: "copy",
          short: "c",
          type: :boolean,
          desc: "Copy URL to clipboard",
          values: []
        }
      ]
    },
    %{
      name: "open",
      aliases: ["o"],
      desc: "Open bookmark in browser",
      usage: [
        "open [--incognito] <short_alias>",
        "open [--incognito] --search <text>"
      ],
      complete: :alias,
      subvalues: [],
      flags: [
        %{
          key: :incognito,
          long: "incognito",
          short: "i",
          type: :boolean,
          desc: "Open in incognito mode",
          values: []
        },
        %{
          key: :search,
          long: "search",
          short: "s",
          type: :string,
          desc: "Search text",
          values: []
        }
      ]
    },
    %{
      name: "rm",
      aliases: ["r", "del", "delete"],
      desc: "Remove a bookmark",
      usage: ["rm [--force] <short_alias>"],
      complete: :alias,
      subvalues: [],
      flags: [
        %{
          key: :force,
          long: "force",
          short: "f",
          type: :boolean,
          desc: "Hard-delete now (no tombstone)",
          values: []
        }
      ]
    },
    %{
      name: "list",
      aliases: ["ls"],
      desc: "List bookmarks",
      usage: [
        "list [--prefix <alias_prefix>] [--tag <tag>] [--search <text>] [--top <count>] [--sort <field>] [--json]"
      ],
      complete: :none,
      subvalues: [],
      flags: [
        %{
          key: :prefix,
          long: "prefix",
          short: "p",
          type: :string,
          desc: "Alias prefix filter",
          values: []
        },
        %{
          key: :top,
          long: "top",
          short: "t",
          type: :integer,
          desc: "Show top N by visits",
          values: []
        },
        %{key: :tag, long: "tag", short: "T", type: :string, desc: "Filter by tag", values: []},
        %{
          key: :search,
          long: "search",
          short: "s",
          type: :string,
          desc: "Search alias, URL, tags",
          values: []
        },
        %{
          key: :sort,
          long: "sort",
          short: "S",
          type: :string,
          desc: "Sort by field",
          values: ["alias", "visits", "recent", "created"]
        },
        %{
          key: :json,
          long: "json",
          short: "j",
          type: :boolean,
          desc: "Output as JSON",
          values: []
        }
      ]
    },
    %{
      name: "tags",
      aliases: ["tg"],
      desc: "List all tags with counts",
      usage: ["tags [--json]"],
      complete: :none,
      subvalues: [],
      flags: [
        %{
          key: :json,
          long: "json",
          short: "j",
          type: :boolean,
          desc: "Output as JSON",
          values: []
        }
      ]
    },
    %{
      name: "export",
      aliases: ["ex"],
      desc: "Export bookmarks to JSON",
      usage: ["export <file_path>"],
      complete: :file,
      subvalues: [],
      flags: []
    },
    %{
      name: "import",
      aliases: ["im"],
      desc: "Import bookmarks from JSON",
      usage: ["import <file_path> [--mode <skip|upsert>] [--dry-run]"],
      complete: :file,
      subvalues: [],
      flags: [
        %{
          key: :mode,
          long: "mode",
          short: "m",
          type: :string,
          desc: "Import mode",
          values: ["skip", "upsert"]
        },
        %{
          key: :dry_run,
          long: "dry-run",
          short: "n",
          type: :boolean,
          desc: "Preview only, do not write",
          values: []
        }
      ]
    },
    %{
      name: "backup",
      aliases: ["bk"],
      desc: "Create timestamped backup",
      usage: ["backup [--dir <directory>]"],
      complete: :none,
      subvalues: [],
      flags: [
        %{key: :dir, long: "dir", short: "d", type: :string, desc: "Backup directory", values: []}
      ]
    },
    %{
      name: "sync",
      aliases: ["sy"],
      desc: "Sync bookmarks with Turso cloud",
      usage: ["sync [--dry-run]"],
      complete: :none,
      subvalues: [],
      flags: [
        %{
          key: :dry_run,
          long: "dry-run",
          short: "n",
          type: :boolean,
          desc: "Preview only, do not write",
          values: []
        }
      ]
    },
    %{
      name: "purge",
      aliases: ["pu"],
      desc: "Delete tombstones forever (local + remote)",
      usage: ["purge [--dry-run]"],
      complete: :none,
      subvalues: [],
      flags: [
        %{
          key: :dry_run,
          long: "dry-run",
          short: "n",
          type: :boolean,
          desc: "Preview only, do not write",
          values: []
        }
      ]
    },
    %{
      name: "help",
      aliases: [],
      desc: "Show help",
      usage: ["help"],
      complete: :none,
      subvalues: [],
      flags: []
    },
    %{
      name: "completion",
      aliases: ["c"],
      desc: "Generate shell completion script",
      usage: ["completion fish"],
      complete: :none,
      subvalues: [{"fish", "Generate fish completions"}],
      flags: []
    }
  ]

  @doc "Returns the full ordered list of command maps."
  def commands, do: @commands

  @doc "Returns the canonical command names, in order."
  def command_names, do: Enum.map(@commands, & &1.name)

  @doc "Returns every command word (canonical names followed by all aliases), for the fish command list."
  def all_command_words do
    command_names() ++ Enum.flat_map(@commands, & &1.aliases)
  end

  @doc "Builds the `%{alias => canonical_name}` map used by `Bmark.CLI.Aliases`."
  def alias_map do
    for c <- @commands, a <- c.aliases, into: %{}, do: {a, c.name}
  end

  @doc "Returns the flat list of `mix bmark <usage>` suffixes, in help order."
  def usage_lines do
    Enum.flat_map(@commands, & &1.usage)
  end

  @doc ~S"""
  Returns the `Aliases:` summary line, e.g. `a => add, ..., c => completion`.

  Commands with no aliases are omitted; multi-alias commands join with `|`.
  """
  def aliases_line do
    @commands
    |> Enum.reject(&(&1.aliases == []))
    |> Enum.map_join(", ", fn c -> "#{Enum.join(c.aliases, "|")} => #{c.name}" end)
  end

  @doc "Returns the `OptionParser` `strict:` keyword list for `name`."
  def switches(name) do
    for f <- flags_for(name), do: {f.key, f.type}
  end

  @doc "Returns the `OptionParser` `aliases:` keyword list (short → key) for `name`."
  def parser_aliases(name) do
    for f <- flags_for(name), f.short != nil, do: {String.to_atom(f.short), f.key}
  end

  @doc "Returns the allowed enum values for the flag `key` under command `name`, or `[]`."
  def flag_values(name, key) do
    Enum.find_value(flags_for(name), [], fn f -> if f.key == key, do: f.values end)
  end

  @doc "Returns the allowed values for `list --sort`."
  def sort_values, do: flag_values("list", :sort)

  @doc "Returns the allowed values for `import --mode`."
  def mode_values, do: flag_values("import", :mode)

  @doc "Returns the compile-time-safe moduledoc string for the Mix task, derived from the command list."
  def moduledoc do
    usage_block = Enum.map_join(usage_lines(), "\n", &"    mix bmark #{&1}")

    """
    Local bookmark commands.

    #{usage_block}

    Aliases:

        #{aliases_line()}
    """
  end

  defp flags_for(name) do
    Enum.find_value(@commands, [], fn c -> if c.name == name, do: c.flags end)
  end
end
