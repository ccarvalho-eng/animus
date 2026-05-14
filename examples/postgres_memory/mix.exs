defmodule PostgresMemory.MixProject do
  use Mix.Project

  def project do
    [
      app: :postgres_memory,
      version: "0.1.0",
      elixir: "~> 1.17",
      start_permanent: Mix.env() == :prod,
      aliases: aliases(),
      deps: deps()
    ]
  end

  def cli do
    [
      preferred_envs: [smoke: :test]
    ]
  end

  def application do
    [
      extra_applications: [:logger],
      mod: {PostgresMemory.Application, []}
    ]
  end

  defp deps do
    [
      {:animus, path: "../.."},
      {:ecto_sql, "~> 3.13"},
      {:postgrex, "~> 0.22.2"}
    ]
  end

  defp aliases do
    [
      smoke: [
        "ecto.drop --quiet",
        "ecto.create --quiet",
        "ecto.migrate --quiet",
        "test"
      ]
    ]
  end
end
