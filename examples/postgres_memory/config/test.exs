import Config

config :postgres_memory, PostgresMemory.Repo,
  username: "postgres",
  password: "postgres",
  hostname: "localhost",
  database: "animus_postgres_memory_test",
  pool: Ecto.Adapters.SQL.Sandbox,
  pool_size: 10
