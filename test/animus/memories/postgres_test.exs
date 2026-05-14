defmodule Animus.Memories.PostgresTest do
  use ExUnit.Case

  alias Animus.{Memory, Memories.Schema}

  test "maps memories to persisted rows and back" do
    timestamp = DateTime.utc_now()

    assert {:ok, memory} =
             Memory.new(%{
               id: "memory-1",
               timestamp: timestamp,
               trace_id: "trace-1",
               parent_id: "parent-1",
               causation_id: "cause-1",
               pid: self(),
               node: node(),
               source: :domain,
               memory_type: :payment_started,
               severity: :info,
               data: %{amount: 42}
             })

    row = Schema.from_memory(memory)

    assert row.id == "memory-1"
    assert row.trace_id == "trace-1"
    assert row.parent_id == "parent-1"
    assert row.causation_id == "cause-1"
    assert row.source == "domain"
    assert row.memory_type == "payment_started"
    assert row.severity == "info"
    assert row.payload == %{amount: 42}

    assert %Memory{} = restored = Schema.to_memory(row)
    assert restored.id == memory.id
    assert restored.trace_id == memory.trace_id
    assert restored.parent_id == memory.parent_id
    assert restored.causation_id == memory.causation_id
    assert restored.memory_type == "payment_started"
    assert restored.source == "domain"
    assert restored.data == memory.data
  end
end
