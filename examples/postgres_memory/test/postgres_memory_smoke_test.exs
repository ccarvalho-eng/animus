defmodule PostgresMemorySmokeTest do
  use ExUnit.Case, async: false

  setup do
    :ok = Ecto.Adapters.SQL.Sandbox.checkout(PostgresMemory.Repo)
    Ecto.Adapters.SQL.Sandbox.mode(PostgresMemory.Repo, {:shared, self()})
    :ok
  end

  test "persists and queries memories through the host repo" do
    assert {:ok, report} = PostgresMemory.run()

    assert report.result == :failed

    assert Enum.map(report.timeline, & &1.memory_type) == [
             "trace_started",
             "payment_started",
             "payment_failed",
             "trace_finished"
           ]

    assert [%{memory_type: "payment_failed"}] = report.explanation.suspected_causes
  end

  test "prunes host repo memories through retention" do
    old_memory = memory("old-memory", DateTime.add(DateTime.utc_now(), -31, :day))
    recent_memory = memory("recent-memory", DateTime.add(DateTime.utc_now(), -1, :day))

    assert :ok = Animus.Memories.insert(old_memory)
    assert :ok = Animus.Memories.insert(recent_memory)

    assert {:ok, 1} = Animus.prune_memories()
    assert [] = Animus.memories("old-memory")

    assert [%{trace_id: "recent-memory", memory_type: "test_memory"}] =
             Animus.memories("recent-memory")
  end

  defp memory(trace_id, timestamp) do
    {:ok, memory} =
      Animus.Memory.new(%{
        id: Animus.Context.generate_id(),
        timestamp: timestamp,
        trace_id: trace_id,
        source: :domain,
        memory_type: :test_memory
      })

    memory
  end
end
