defmodule PostgresMemory.Repo do
  use Ecto.Repo,
    otp_app: :postgres_memory,
    adapter: Ecto.Adapters.Postgres
end
