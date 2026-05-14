defmodule Mix.Tasks.Animus.InstallTest do
  use ExUnit.Case, async: false

  import ExUnit.CaptureIO

  @task "animus.install"

  setup do
    tmp_dir = Path.join(System.tmp_dir!(), "animus-install-#{System.unique_integer([:positive])}")
    File.mkdir_p!(Path.join(tmp_dir, "priv/repo/migrations"))

    on_exit(fn ->
      File.rm_rf!(tmp_dir)
      Mix.Task.reenable(@task)
    end)

    {:ok, tmp_dir: tmp_dir}
  end

  test "creates one current-schema migration", %{tmp_dir: tmp_dir} do
    output =
      File.cd!(tmp_dir, fn ->
        capture_io(fn ->
          Mix.Tasks.Animus.Install.run([])
        end)
      end)

    installed_migrations = File.ls!(Path.join(tmp_dir, "priv/repo/migrations"))

    assert [migration] = installed_migrations
    assert String.ends_with?(migration, "create_animus_events.exs")
    assert output =~ "creating"

    migration_body = File.read!(Path.join([tmp_dir, "priv/repo/migrations", migration]))

    assert migration_body =~ "create table(:animus_events"
    assert migration_body =~ "add :trace_id, :text"
    assert migration_body =~ "add :causation_id, :text"
    assert migration_body =~ "add :payload, :map"
    assert migration_body =~ "create index(:animus_events, [:trace_id])"
    assert migration_body =~ "create index(:animus_events, [:timestamp])"
  end

  test "skips the current-schema migration when it already exists", %{tmp_dir: tmp_dir} do
    File.write!(
      Path.join(tmp_dir, "priv/repo/migrations/20260101000000_create_animus_events.exs"),
      "# existing migration\n"
    )

    output =
      File.cd!(tmp_dir, fn ->
        capture_io(fn ->
          Mix.Tasks.Animus.Install.run([])
        end)
      end)

    assert File.ls!(Path.join(tmp_dir, "priv/repo/migrations")) == [
             "20260101000000_create_animus_events.exs"
           ]

    assert output =~ "skipping create_animus_events.exs"
  end
end
