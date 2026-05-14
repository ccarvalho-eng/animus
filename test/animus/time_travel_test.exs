defmodule Animus.TimeTravelTest do
  use ExUnit.Case

  alias Animus.Event

  setup do
    Animus.EventLog.clear()
    :ok
  end

  test "looks up events between datetimes" do
    before_window = event("before", ~U[2026-05-13 23:59:59Z])
    inside_window = event("inside", ~U[2026-05-14 10:00:00Z])
    after_window = event("after", ~U[2026-05-15 00:00:01Z])

    :ok = Animus.EventLog.insert(before_window)
    :ok = Animus.EventLog.insert(inside_window)
    :ok = Animus.EventLog.insert(after_window)

    assert [^inside_window] =
             Animus.events_between(~U[2026-05-14 00:00:00Z], ~U[2026-05-15 00:00:00Z])
  end

  test "looks up events on a date" do
    may_13 = event("may-13", ~U[2026-05-13 23:59:59Z])
    may_14_start = event("may-14-start", ~U[2026-05-14 00:00:00Z])
    may_14_end = event("may-14-end", ~U[2026-05-14 23:59:59Z])
    may_15 = event("may-15", ~U[2026-05-15 00:00:00Z])

    :ok = Animus.EventLog.insert(may_13)
    :ok = Animus.EventLog.insert(may_14_start)
    :ok = Animus.EventLog.insert(may_14_end)
    :ok = Animus.EventLog.insert(may_15)

    assert [^may_14_start, ^may_14_end] = Animus.events_on(~D[2026-05-14])
  end

  test "rejects invalid date ranges" do
    assert {:error, :invalid_date_range} =
             Animus.events_between(~U[2026-05-15 00:00:00Z], ~U[2026-05-14 00:00:00Z])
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
end
