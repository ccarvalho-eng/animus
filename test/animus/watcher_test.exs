defmodule Animus.WatcherTest do
  use ExUnit.Case

  setup do
    Animus.EventStore.clear()
    :ok
  end

  test "records process lifecycle events for a watched pid" do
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

    assert_event(:process_exited, fn event ->
      event.trace_id == "watch-trace" and event.data.monitor_ref == inspect(watch_ref)
    end)

    assert [
             %{event_type: :process_watch_started},
             %{event_type: :process_exited, severity: :info}
           ] = Animus.events("watch-trace")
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

    assert_event(:process_exited, fn event ->
      event.trace_id == "crash-trace" and event.severity == :error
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
    refute_event(:process_exited, "unwatched-trace")
  end

  defp assert_event(event_type, predicate) do
    deadline = System.monotonic_time(:millisecond) + 1_000
    assert_event_until(event_type, predicate, deadline)
  end

  defp assert_event_until(event_type, predicate, deadline) do
    event = Enum.find(Animus.events_by_type(event_type), predicate)

    cond do
      event ->
        event

      System.monotonic_time(:millisecond) >= deadline ->
        flunk("expected #{event_type} event")

      true ->
        Process.sleep(10)
        assert_event_until(event_type, predicate, deadline)
    end
  end

  defp refute_event(event_type, trace_id) do
    Process.sleep(50)

    refute Enum.any?(Animus.events_by_type(event_type), &(&1.trace_id == trace_id))
  end
end
