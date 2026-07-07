defmodule Bmark.CLI.Completion do
  @moduledoc false

  # The fish completion script is generated from `Bmark.CLI.Spec` rather than
  # hand-written. The same command list drives two near-identical completion
  # surfaces — `mix bmark <cmd>` and a direct `bmark <cmd>` wrapper — so both are
  # emitted from one loop (`complete_block/2`) parameterized by the target
  # command word and predicate-name prefix.

  alias Bmark.CLI.Spec

  @doc "Returns the full fish completion script as a string."
  def fish_script do
    [
      predicate_fns("mix", "mix", mix_word: 2, cmd_index: 3),
      predicate_fns("bmark", "direct", mix_word: 1, cmd_index: 2),
      aliases_helper_fn(),
      complete_block("mix", "mix"),
      complete_block("bmark", "direct")
    ]
    |> Enum.intersperse("\n")
    |> IO.iodata_to_binary()
  end

  # ── predicate helper functions ────────────────────────────────────────────
  # `cmd_index` is the 1-based $words position of the subcommand; `mix_word` is
  # how many leading fixed words there are (2 for `mix bmark`, 1 for `bmark`).
  defp predicate_fns(command, prefix, mix_word: mix_word, cmd_index: cmd_index) do
    command_words = Enum.join(Spec.all_command_words(), " ")
    prefix_checks = leading_word_checks(command, mix_word)

    """
    function __fish_bmark_#{prefix}_is_subcommand
        set -l words (commandline -opc)

        if test (count $words) -lt #{cmd_index}
            return 1
        end
    #{prefix_checks}
        contains -- "$words[#{cmd_index}]" $argv
    end

    function __fish_bmark_#{prefix}_needs_subcommand
        set -l words (commandline -opc)

        if test (count $words) -lt #{mix_word}
            return 1
        end
    #{prefix_checks}
        if test (count $words) -eq #{mix_word}
            return 0
        end

        set -l commands #{command_words}

        if contains -- "$words[#{cmd_index}]" $commands
            return 1
        end

        return 0
    end
    """
  end

  # Emits the `if test "$words[n]" != "<word>"` guards for the fixed leading
  # words (`mix bmark` → two guards; `bmark` → one).
  defp leading_word_checks("mix", 2) do
    """

        if test "$words[1]" != "mix"
            return 1
        end

        if test "$words[2]" != "bmark"
            return 1
        end
    """
  end

  defp leading_word_checks("bmark", 1) do
    """

        if test "$words[1]" != "bmark"
            return 1
        end
    """
  end

  # The alias-listing helper is copied verbatim (not generated): it parses the
  # `bmark list` table and its regex/printf escaping is easy to get wrong.
  defp aliases_helper_fn do
    ~S"""
    function __fish_bmark_aliases
        set -l lines

        if functions -q bmark
            set lines (bmark list 2>/dev/null)
        else
            set lines (mix bmark list 2>/dev/null)
        end

        printf '%s\n' $lines \
        | string match -r '^\| [^|]+ \|' \
        | string replace -r '^\| ([^|]+) \|.*' '$1' \
        | string trim \
        | string match -v 'ALIAS'
    end
    """
  end

  # ── per-target completion block ───────────────────────────────────────────
  defp complete_block(command, prefix) do
    needs = "__fish_bmark_#{prefix}_needs_subcommand"

    [
      "complete -c #{command} -n '#{needs}' -f\n",
      command_completions(command, needs),
      "\n",
      alias_completions(command, needs),
      flag_completions(command, prefix),
      saved_alias_completions(command, prefix),
      subvalue_completions(command, prefix)
    ]
    |> IO.iodata_to_binary()
  end

  defp command_completions(command, needs) do
    Enum.map(Spec.commands(), fn c ->
      "complete -c #{command} -n '#{needs}' -a '#{c.name}' -d '#{c.desc}'\n"
    end)
  end

  defp alias_completions(command, needs) do
    Enum.map(Spec.commands(), fn c ->
      Enum.map(c.aliases, fn a ->
        "complete -c #{command} -n '#{needs}' -a '#{a}' -d 'Alias for #{c.name}'\n"
      end)
    end)
  end

  defp flag_completions(command, prefix) do
    Spec.commands()
    |> Enum.reject(&(&1.flags == []))
    |> Enum.map(fn c ->
      predicate = is_subcommand_predicate(prefix, c)

      [
        "\n",
        Enum.map(c.flags, fn flag ->
          "complete -c #{command} -n '#{predicate}'#{flag_options(flag)}\n"
        end)
      ]
    end)
  end

  defp flag_options(flag) do
    [
      " -l #{flag.long}",
      if(flag.short, do: " -s #{flag.short}", else: ""),
      if(flag.type != :boolean, do: " -r", else: ""),
      if(flag.values != [], do: " -a '#{Enum.join(flag.values, " ")}'", else: ""),
      " -d '#{flag.desc}'"
    ]
    |> IO.iodata_to_binary()
  end

  # All commands offering saved-alias completion share one grouped predicate,
  # e.g. `... is_subcommand get g open o edit e rm r del delete`.
  defp saved_alias_completions(command, prefix) do
    alias_commands = Enum.filter(Spec.commands(), &(&1.complete == :alias))

    case alias_commands do
      [] ->
        ""

      commands ->
        words =
          commands
          |> Enum.flat_map(fn c -> [c.name | c.aliases] end)
          |> Enum.join(" ")

        predicate = "__fish_bmark_#{prefix}_is_subcommand #{words}"

        """

        complete -c #{command} -n '#{predicate}' -f
        complete -c #{command} -n '#{predicate}' -a '(__fish_bmark_aliases)' -d 'Saved alias'
        """
    end
  end

  defp subvalue_completions(command, prefix) do
    Spec.commands()
    |> Enum.reject(&(&1.subvalues == []))
    |> Enum.map(fn c ->
      predicate = is_subcommand_predicate(prefix, c)

      [
        "\n",
        Enum.map(c.subvalues, fn {value, desc} ->
          "complete -c #{command} -n '#{predicate}' -a '#{value}' -d '#{desc}'\n"
        end)
      ]
    end)
  end

  # Predicate for a specific command's flags/subvalues: the command name plus its
  # aliases, e.g. `__fish_bmark_mix_is_subcommand import im`.
  defp is_subcommand_predicate(prefix, command) do
    words = Enum.join([command.name | command.aliases], " ")
    "__fish_bmark_#{prefix}_is_subcommand #{words}"
  end
end
