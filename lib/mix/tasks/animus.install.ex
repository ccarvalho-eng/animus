defmodule Mix.Tasks.Animus.Install do
  @moduledoc """
  Installs Animus by creating its migration in the host application.

  ## Usage

      $ mix animus.install

  This task creates one current-schema Animus migration in
  `priv/repo/migrations` so the host application can run it through its normal
  Ecto migration flow.
  """

  @shortdoc "Installs Animus migrations into the host application"
  @schema_migration_name "create_animus_memories.exs"

  use Mix.Task

  @impl Mix.Task
  def run(_args) do
    source_file = Application.app_dir(:animus, ["priv", "repo", "migrations", source_filename()])
    dest_dir = Path.join(["priv", "repo", "migrations"])

    unless File.regular?(source_file) do
      Mix.raise("Could not find Animus migration at #{source_file}")
    end

    unless File.dir?(dest_dir) do
      Mix.raise("""
      Could not find migrations directory at #{dest_dir}.
      Please ensure your application has an Ecto repository set up.
      """)
    end

    if migration_installed?(dest_dir) do
      Mix.shell().info("* skipping #{@schema_migration_name} (already installed)")
    else
      new_filename = "#{timestamp()}_#{@schema_migration_name}"
      File.cp!(source_file, Path.join(dest_dir, new_filename))
      Mix.shell().info("* creating #{new_filename}")
    end

    Mix.shell().info("""

    Animus migrations have been installed!

    Next steps:
      1. Run `mix ecto.migrate` to apply the migration
      2. Configure Animus retention for your operational window:

          config :animus,
            retention_days: 30,
            retention_interval_ms: :timer.hours(1)
    """)
  end

  defp migration_installed?(dest_dir) do
    dest_dir
    |> File.ls!()
    |> Enum.any?(&String.ends_with?(&1, @schema_migration_name))
  end

  defp source_filename do
    "20260514000000_#{@schema_migration_name}"
  end

  defp timestamp do
    {{year, month, day}, {hour, minute, second}} = :calendar.universal_time()
    "#{year}#{pad(month)}#{pad(day)}#{pad(hour)}#{pad(minute)}#{pad(second)}"
  end

  defp pad(value) when value < 10, do: "0#{value}"
  defp pad(value), do: Integer.to_string(value)
end
