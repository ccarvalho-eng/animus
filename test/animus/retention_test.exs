defmodule Animus.RetentionTest do
  use ExUnit.Case

  alias Animus.Event

  setup do
    Animus.EventStore.clear()
    original_days = Application.get_env(:animus, :retention_days)

    on_exit(fn ->
      restore_env(:retention_days, original_days)
    end)

    :ok
  end

  test "prunes events older than the default thirty day retention window" do
    old_event = event("old-trace", DateTime.add(DateTime.utc_now(), -31, :day))
    recent_event = event("recent-trace", DateTime.add(DateTime.utc_now(), -29, :day))

    :ok = Animus.EventStore.insert(old_event)
    :ok = Animus.EventStore.insert(recent_event)

    assert {:ok, 1} = Animus.prune_events()

    assert [] = Animus.events("old-trace")
    assert [^recent_event] = Animus.events("recent-trace")
  end

  test "uses the configured retention window" do
    Application.put_env(:animus, :retention_days, 7)

    old_event = event("old-trace", DateTime.add(DateTime.utc_now(), -8, :day))
    recent_event = event("recent-trace", DateTime.add(DateTime.utc_now(), -6, :day))

    :ok = Animus.EventStore.insert(old_event)
    :ok = Animus.EventStore.insert(recent_event)

    assert {:ok, 1} = Animus.prune_events()

    assert [] = Animus.events("old-trace")
    assert [^recent_event] = Animus.events("recent-trace")
  end

  test "can disable retention pruning" do
    Application.put_env(:animus, :retention_days, :infinity)

    old_event = event("old-trace", DateTime.add(DateTime.utc_now(), -365, :day))
    :ok = Animus.EventStore.insert(old_event)

    assert {:ok, 0} = Animus.prune_events()
    assert [^old_event] = Animus.events("old-trace")
  end

  defp event(trace_id, timestamp) do
    {:ok, event} =
      Event.new(%{
        id: Animus.Context.generate_id(),
        timestamp: timestamp,
        trace_id: trace_id,
        event_type: :test_event,
        source: :test
      })

    event
  end

  defp restore_env(key, nil), do: Application.delete_env(:animus, key)
  defp restore_env(key, value), do: Application.put_env(:animus, key, value)
end
