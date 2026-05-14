import Config

config :postgres_memory,
  ecto_repos: [PostgresMemory.Repo]

config :animus,
  repo: PostgresMemory.Repo,
  retention_days: 30

if File.exists?(Path.expand("#{config_env()}.exs", __DIR__)) do
  import_config "#{config_env()}.exs"
end
