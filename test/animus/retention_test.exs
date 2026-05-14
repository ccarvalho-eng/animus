defmodule Animus.RetentionTest do
  use ExUnit.Case

  alias Animus.Memory

  setup do
    Animus.Memories.clear()
    original_days = Application.get_env(:animus, :retention_days)

    on_exit(fn ->
      restore_env(:retention_days, original_days)
    end)

    :ok
  end

  test "prunes memories older than the default thirty day retention window" do
    old_memory = memory("old-trace", DateTime.add(DateTime.utc_now(), -31, :day))
    recent_memory = memory("recent-trace", DateTime.add(DateTime.utc_now(), -29, :day))

    :ok = Animus.Memories.insert(old_memory)
    :ok = Animus.Memories.insert(recent_memory)

    assert {:ok, 1} = Animus.prune_memories()

    assert [] = Animus.memories("old-trace")
    assert [^recent_memory] = Animus.memories("recent-trace")
  end

  test "uses the configured retention window" do
    Application.put_env(:animus, :retention_days, 7)

    old_memory = memory("old-trace", DateTime.add(DateTime.utc_now(), -8, :day))
    recent_memory = memory("recent-trace", DateTime.add(DateTime.utc_now(), -6, :day))

    :ok = Animus.Memories.insert(old_memory)
    :ok = Animus.Memories.insert(recent_memory)

    assert {:ok, 1} = Animus.prune_memories()

    assert [] = Animus.memories("old-trace")
    assert [^recent_memory] = Animus.memories("recent-trace")
  end

  test "can disable retention pruning" do
    Application.put_env(:animus, :retention_days, :infinity)

    old_memory = memory("old-trace", DateTime.add(DateTime.utc_now(), -365, :day))
    :ok = Animus.Memories.insert(old_memory)

    assert {:ok, 0} = Animus.prune_memories()
    assert [^old_memory] = Animus.memories("old-trace")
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

  defp restore_env(key, nil), do: Application.delete_env(:animus, key)
  defp restore_env(key, value), do: Application.put_env(:animus, key, value)
end
