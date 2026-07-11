defmodule Mix.Tasks.Bmark do
  use Mix.Task

  @shortdoc "Local bookmark commands"
  @requirements ["app.start"]

  # Derived from Bmark.CLI.Spec so `mix help bmark` / ExDoc stay in sync with the
  # command surface. See Bmark.CLI.Help for the runtime `mix bmark help` output.
  @moduledoc Bmark.CLI.Spec.moduledoc()

  @impl Mix.Task
  def run(args) do
    # Load `.env`/`.env.local` (if present) so cloud-sync credentials don't have
    # to be exported by hand. Real environment variables take precedence, so
    # this never overrides an explicit export. See Bmark.Env / Bmark.Turso.Config.
    Bmark.Env.load()

    # `Bmark.CLI.run/1` returns `:ok` or `{:error, reason}`. Translate that into
    # the process exit status so the command is scriptable (`mix bmark get x &&
    # ...`). User-facing messages are already printed by the command itself, so
    # here we only set a non-zero exit code — no extra output.
    case Bmark.CLI.run(args) do
      :ok -> :ok
      {:error, _reason} -> exit({:shutdown, 1})
    end
  end
end
