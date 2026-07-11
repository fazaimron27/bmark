defmodule Bmark.EnvTest do
  use ExUnit.Case, async: false

  alias Bmark.Env

  setup do
    dir = Path.join(System.tmp_dir!(), "bmark-env-#{System.unique_integer([:positive])}")
    File.mkdir_p!(dir)

    on_exit(fn ->
      File.rm_rf(dir)
      System.delete_env("BMARK_ENV_TEST_A")
      System.delete_env("BMARK_ENV_TEST_B")
    end)

    {:ok, dir: dir}
  end

  test "loads variables from a .env file into the process environment", %{dir: dir} do
    System.delete_env("BMARK_ENV_TEST_A")
    path = Path.join(dir, ".env")
    File.write!(path, "BMARK_ENV_TEST_A=from_file\n")

    assert :ok = Env.load([path])
    assert System.get_env("BMARK_ENV_TEST_A") == "from_file"
  end

  test "does not override a variable already set in the environment", %{dir: dir} do
    System.put_env("BMARK_ENV_TEST_A", "from_shell")
    path = Path.join(dir, ".env")
    File.write!(path, "BMARK_ENV_TEST_A=from_file\n")

    assert :ok = Env.load([path])
    assert System.get_env("BMARK_ENV_TEST_A") == "from_shell"
  end

  test "a later file overrides an earlier one for unset variables", %{dir: dir} do
    System.delete_env("BMARK_ENV_TEST_B")
    base = Path.join(dir, ".env")
    local = Path.join(dir, ".env.local")
    File.write!(base, "BMARK_ENV_TEST_B=base\n")
    File.write!(local, "BMARK_ENV_TEST_B=local\n")

    assert :ok = Env.load([base, local])
    assert System.get_env("BMARK_ENV_TEST_B") == "local"
  end

  test "is a no-op when no files exist" do
    assert :ok =
             Env.load([
               Path.join(
                 System.tmp_dir!(),
                 "definitely-missing-#{System.unique_integer([:positive])}"
               )
             ])
  end
end
