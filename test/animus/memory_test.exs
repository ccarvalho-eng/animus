defmodule Animus.MemoryTest do
  use ExUnit.Case

  alias Animus.Memory

  test "builds a memory with the required causal fields" do
    timestamp = DateTime.utc_now()

    assert {:ok, memory} =
             Memory.new(%{
               id: "memory-1",
               timestamp: timestamp,
               trace_id: "trace-1",
               memory_type: :payment_started,
               source: :domain
             })

    assert memory.id == "memory-1"
    assert memory.timestamp == timestamp
    assert memory.trace_id == "trace-1"
    assert memory.memory_type == :payment_started
    assert memory.source == :domain
    assert memory.data == %{}
  end

  test "returns a structured error when required fields are missing" do
    assert {:error, {:missing_fields, [:id, :timestamp, :trace_id, :memory_type, :source]}} =
             Memory.new(%{})
  end

  test "returns a structured error for unknown fields" do
    assert {:error, {:unknown_fields, [:extra]}} =
             Memory.new(%{
               id: "memory-1",
               timestamp: DateTime.utc_now(),
               trace_id: "trace-1",
               memory_type: :payment_started,
               source: :domain,
               extra: true
             })
  end

  test "returns a structured error for invalid attributes" do
    assert {:error, {:invalid_attrs, :not_a_map}} = Memory.new(:invalid)
  end
end
