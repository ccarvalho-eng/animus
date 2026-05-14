defmodule PaymentIncident.MixProject do
  use Mix.Project

  def project do
    [
      app: :payment_incident,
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

  # Run "mix help compile.app" to learn about applications.
  def application do
    [
      extra_applications: [:logger, :animus],
      mod: {PaymentIncident.Application, []}
    ]
  end

  defp deps do
    [
      {:animus, path: "../.."}
    ]
  end

  defp aliases do
    [
      smoke: ["test"]
    ]
  end
end
