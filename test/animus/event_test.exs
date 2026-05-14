defmodule Animus.EventTest do
  use ExUnit.Case

  alias Animus.Event

  test "builds an event with the required causal fields" do
    timestamp = DateTime.utc_now()

    assert {:ok, event} =
             Event.new(%{
               id: "event-1",
               timestamp: timestamp,
               trace_id: "trace-1",
               event_type: :payment_started,
               source: :domain
             })

    assert event.id == "event-1"
    assert event.timestamp == timestamp
    assert event.trace_id == "trace-1"
    assert event.event_type == :payment_started
    assert event.source == :domain
    assert event.data == %{}
  end

  test "returns a structured error when required fields are missing" do
    assert {:error, {:missing_fields, [:id, :timestamp, :trace_id, :event_type, :source]}} =
             Event.new(%{})
  end

  test "returns a structured error for unknown fields" do
    assert {:error, {:unknown_fields, [:extra]}} =
             Event.new(%{
               id: "event-1",
               timestamp: DateTime.utc_now(),
               trace_id: "trace-1",
               event_type: :payment_started,
               source: :domain,
               extra: true
             })
  end

  test "returns a structured error for invalid attributes" do
    assert {:error, {:invalid_attrs, :not_a_map}} = Event.new(:invalid)
  end
end
