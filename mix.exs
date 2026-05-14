defmodule Animus.MixProject do
  use Mix.Project

  def project do
    [
      app: :animus,
      version: "0.1.0",
      elixir: "~> 1.17",
      name: "Animus",
      description: description(),
      source_url: "https://github.com/ccarvalho-eng/animus",
      homepage_url: "https://github.com/ccarvalho-eng/animus",
      start_permanent: Mix.env() == :prod,
      package: package(),
      docs: docs(),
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
      {:ex_doc, "~> 0.38", only: :dev, runtime: false},
      {:jason, "~> 1.4"},
      {:postgrex, "~> 0.22.2"},
      {:telemetry, "~> 1.3"}
    ]
  end

  defp description do
    "Operational memory and causal incident reconstruction for Elixir/OTP systems."
  end

  defp package do
    [
      licenses: ["Apache-2.0"],
      links: %{"GitHub" => "https://github.com/ccarvalho-eng/animus"},
      maintainers: ["Cristiano Carvalho"],
      files: ~w(lib priv .formatter.exs mix.exs README.md LICENSE docs)
    ]
  end

  defp docs do
    [
      main: "readme",
      extras: [
        "README.md",
        "docs/product-space.md",
        "docs/v1-scope.md",
        "LICENSE"
      ]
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
