defmodule PostgresMemory.Repo.Migrations.CreateAnimusMemories do
  use Ecto.Migration

  def change do
    create table(:animus_memories, primary_key: false) do
      add :id, :text, primary_key: true
      add :timestamp, :utc_datetime_usec, null: false
      add :trace_id, :text
      add :parent_id, :text
      add :causation_id, :text
      add :pid, :text
      add :node, :text
      add :source, :text, null: false
      add :memory_type, :text, null: false
      add :severity, :text
      add :payload, :map, null: false, default: %{}

      timestamps(type: :utc_datetime_usec)
    end

    create index(:animus_memories, [:trace_id])
    create index(:animus_memories, [:timestamp])
    create index(:animus_memories, [:memory_type])
    create index(:animus_memories, [:source])
  end
end
