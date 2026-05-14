import Config

config :postgres_memory,
  ecto_repos: [PostgresMemory.Repo]

config :animus,
  repo: PostgresMemory.Repo,
  retention_days: 30
