defmodule Animus.TimeTravelTest do
  use ExUnit.Case

  alias Animus.Memory

  setup do
    Animus.Memories.clear()
    :ok
  end

  test "looks up memories between datetimes" do
    before_window = memory("before", ~U[2026-05-13 23:59:59Z])
    inside_window = memory("inside", ~U[2026-05-14 10:00:00Z])
    after_window = memory("after", ~U[2026-05-15 00:00:01Z])

    :ok = Animus.Memories.insert(before_window)
    :ok = Animus.Memories.insert(inside_window)
    :ok = Animus.Memories.insert(after_window)

    assert [^inside_window] =
             Animus.memories_between(~U[2026-05-14 00:00:00Z], ~U[2026-05-15 00:00:00Z])
  end

  test "looks up memories on a date" do
    may_13 = memory("may-13", ~U[2026-05-13 23:59:59Z])
    may_14_start = memory("may-14-start", ~U[2026-05-14 00:00:00Z])
    may_14_end = memory("may-14-end", ~U[2026-05-14 23:59:59Z])
    may_15 = memory("may-15", ~U[2026-05-15 00:00:00Z])

    :ok = Animus.Memories.insert(may_13)
    :ok = Animus.Memories.insert(may_14_start)
    :ok = Animus.Memories.insert(may_14_end)
    :ok = Animus.Memories.insert(may_15)

    assert [^may_14_start, ^may_14_end] = Animus.memories_on(~D[2026-05-14])
  end

  test "rejects invalid date ranges" do
    assert {:error, :invalid_date_range} =
             Animus.memories_between(~U[2026-05-15 00:00:00Z], ~U[2026-05-14 00:00:00Z])
  end

  defp memory(trace_id, timestamp) do
    {:ok, memory} =
      Memory.new(%{
        id: Animus.Context.generate_id(),
        timestamp: timestamp,
        trace_id: trace_id,
        memory_type: :test_memory,
        source: :test
      })

    memory
  end
end
