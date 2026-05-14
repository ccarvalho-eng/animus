defmodule Animus.WatcherTest do
  use ExUnit.Case

  setup do
    Animus.Memories.clear()
    :ok
  end

  test "records process lifecycle memories for a watched pid" do
    parent = self()

    pid =
      spawn(fn ->
        send(parent, :ready)

        receive do
          :stop -> :ok
        end
      end)

    assert_receive :ready

    assert {:ok, watch_ref} = Animus.watch(pid, trace_id: "watch-trace")
    send(pid, :stop)

    assert_memory(:process_exited, fn memory ->
      memory.trace_id == "watch-trace" and memory.data.monitor_ref == inspect(watch_ref)
    end)

    assert [
             %{memory_type: :process_watch_started},
             %{memory_type: :process_exited, severity: :info}
           ] = Animus.memories("watch-trace")
  end

  test "records abnormal process exits as errors" do
    pid =
      spawn(fn ->
        receive do
          :boom -> exit(:boom)
        end
      end)

    assert {:ok, _watch_ref} = Animus.watch(pid, trace_id: "crash-trace")
    send(pid, :boom)

    assert_memory(:process_exited, fn memory ->
      memory.trace_id == "crash-trace" and memory.severity == :error
    end)
  end

  test "returns a structured error for a missing registered process" do
    assert {:error, :process_not_found} = Animus.watch(:missing_registered_process)
  end

  test "unwatch stops lifecycle recording" do
    pid =
      spawn(fn ->
        receive do
          :stop -> :ok
        end
      end)

    assert {:ok, watch_ref} = Animus.watch(pid, trace_id: "unwatched-trace")
    assert :ok = Animus.unwatch(watch_ref)

    send(pid, :stop)
    refute_memory(:process_exited, "unwatched-trace")
  end

  defp assert_memory(memory_type, predicate) do
    deadline = System.monotonic_time(:millisecond) + 1_000
    assert_memory_until(memory_type, predicate, deadline)
  end

  defp assert_memory_until(memory_type, predicate, deadline) do
    memory = Enum.find(Animus.memories_by_type(memory_type), predicate)

    cond do
      memory ->
        memory

      System.monotonic_time(:millisecond) >= deadline ->
        flunk("expected #{memory_type} memory")

      true ->
        Process.sleep(10)
        assert_memory_until(memory_type, predicate, deadline)
    end
  end

  defp refute_memory(memory_type, trace_id) do
    Process.sleep(50)

    refute Enum.any?(Animus.memories_by_type(memory_type), &(&1.trace_id == trace_id))
  end
end
