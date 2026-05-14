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
      extra_applications: [:logger],
      mod: {Animus.Application, []}
    ]
  end

  # Run "mix help deps" to learn about dependencies.
  defp deps do
    [
      {:telemetry, "~> 1.3"}
    ]
  end

  defp aliases do
    [
      "examples.smoke": [
        "cmd --cd examples/payment_incident mix format --check-formatted",
        "cmd --cd examples/payment_incident mix smoke"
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
