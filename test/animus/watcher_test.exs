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

  test "records mailbox pressure for a watched process" do
    pid = mailbox_process()

    assert {:ok, _watch_ref} =
             Animus.watch_mailbox(pid, trace_id: "mailbox-trace", threshold: 2, interval_ms: 10)

    send(pid, :one)
    send(pid, :two)
    send(pid, :three)

    assert_memory(:mailbox_warning, fn memory ->
      memory.trace_id == "mailbox-trace" and
        memory.severity == :warning and
        memory.data.pid == inspect(pid) and
        memory.data.message_queue_len >= 2
    end)

    send(pid, :release)
  end

  test "unwatch stops mailbox pressure recording" do
    pid = mailbox_process()

    assert {:ok, watch_ref} =
             Animus.watch_mailbox(pid,
               trace_id: "quiet-mailbox-trace",
               threshold: 1,
               interval_ms: 10
             )

    assert :ok = Animus.unwatch(watch_ref)
    send(pid, :one)
    send(pid, :two)

    refute_memory(:mailbox_warning, "quiet-mailbox-trace")
    send(pid, :release)
  end

  test "rejects invalid mailbox watcher options" do
    pid = mailbox_process()

    assert {:error, {:invalid_option, :threshold}} =
             Animus.watch_mailbox(pid, threshold: 0, interval_ms: 10)

    assert {:error, {:invalid_option, :interval_ms}} =
             Animus.watch_mailbox(pid, threshold: 1, interval_ms: 0)

    send(pid, :release)
  end

  test "keeps lifecycle watcher alive when the memory sink is unavailable" do
    previous_repo = Application.get_env(:animus, :repo)
    Application.put_env(:animus, :repo, Animus.WatcherTest.FailingRepo)

    on_exit(fn ->
      restore_env(:repo, previous_repo)
    end)

    watcher = Process.whereis(Animus.Watcher)

    pid =
      spawn(fn ->
        receive do
          :stop -> :ok
        end
      end)

    assert {:ok, _watch_ref} = Animus.watch(pid, trace_id: "sink-down-watch-trace")

    send(pid, :stop)
    Process.sleep(50)

    assert Process.alive?(watcher)
  end

  test "keeps mailbox watcher alive when the memory sink is unavailable" do
    previous_repo = Application.get_env(:animus, :repo)
    Application.put_env(:animus, :repo, Animus.WatcherTest.FailingRepo)

    on_exit(fn ->
      restore_env(:repo, previous_repo)
    end)

    watcher = Process.whereis(Animus.Watcher)
    pid = mailbox_process()

    assert {:ok, watch_ref} =
             Animus.watch_mailbox(pid,
               trace_id: "sink-down-mailbox-trace",
               threshold: 1,
               interval_ms: 10
             )

    send(pid, :one)
    Process.sleep(50)

    assert Process.alive?(watcher)
    assert :ok = Animus.unwatch(watch_ref)

    send(pid, :release)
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

  defp mailbox_process do
    spawn(fn ->
      receive do
        :release -> :ok
      end
    end)
  end

  defp restore_env(key, nil), do: Application.delete_env(:animus, key)
  defp restore_env(key, value), do: Application.put_env(:animus, key, value)

  defmodule FailingRepo do
    def insert(_changeset, _opts), do: {:error, :down}
  end
end
