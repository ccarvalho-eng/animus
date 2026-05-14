defmodule Animus.MixProject do
  use Mix.Project

  def project do
    [
      app: :animus,
      version: "0.1.0",
      elixir: "~> 1.17",
      start_permanent: Mix.env() == :prod,
      aliases: aliases(),
      deps: deps()
    ]
  end

  def cli do
    [
      preferred_envs: [precommit: :test]
    ]
  end

  # Run "mix help compile.app" to learn about applications.
  def application do
    [
      extra_applications: [:logger, :ecto_sql],
      mod: {Animus.Application, []}
    ]
  end

  # Run "mix help deps" to learn about dependencies.
  defp deps do
    [
      {:ecto_sql, "~> 3.13"},
      {:jason, "~> 1.4"},
      {:postgrex, "~> 0.22.2"},
      {:telemetry, "~> 1.3"}
    ]
  end

  defp aliases do
    [
      "examples.smoke": [
        "cmd --cd examples/payment_incident mix deps.get",
        "cmd --cd examples/payment_incident mix format --check-formatted",
        "cmd --cd examples/payment_incident mix smoke"
      ],
      "examples.postgres": [
        "cmd --cd examples/postgres_memory mix deps.get",
        "cmd --cd examples/postgres_memory mix format --check-formatted",
        "cmd --cd examples/postgres_memory mix smoke"
      ],
      precommit: [
        "format --check-formatted",
        "compile --warnings-as-errors",
        "test",
        "examples.smoke"
      ]
    ]
  end
end
