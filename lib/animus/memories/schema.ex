defmodule Animus.Memories.Schema do
  @moduledoc false

  use Ecto.Schema

  alias Animus.Memory

  @primary_key {:id, :string, autogenerate: false}
  @foreign_key_type :string

  schema "animus_memories" do
    field(:timestamp, :utc_datetime_usec)
    field(:trace_id, :string)
    field(:parent_id, :string)
    field(:causation_id, :string)
    field(:pid, :string)
    field(:node, :string)
    field(:source, :string)
    field(:memory_type, :string)
    field(:severity, :string)
    field(:payload, :map)

    timestamps(type: :utc_datetime_usec)
  end

  @spec from_memory(Memory.t()) :: %__MODULE__{}
  def from_memory(memory) do
    %__MODULE__{
      id: to_string(memory.id),
      timestamp: memory.timestamp,
      trace_id: nullable_to_string(memory.trace_id),
      parent_id: nullable_to_string(memory.parent_id),
      causation_id: nullable_to_string(memory.causation_id),
      pid: inspect_if_present(memory.pid),
      node: nullable_to_string(memory.node),
      source: to_string(memory.source),
      memory_type: to_string(memory.memory_type),
      severity: nullable_to_string(memory.severity),
      payload: memory.data
    }
  end

  @spec to_memory(%__MODULE__{}) :: Memory.t()
  def to_memory(row) do
    {:ok, memory} =
      Memory.new(%{
        id: row.id,
        timestamp: row.timestamp,
        trace_id: row.trace_id,
        parent_id: row.parent_id,
        causation_id: row.causation_id,
        pid: row.pid,
        node: row.node,
        source: row.source,
        memory_type: row.memory_type,
        severity: row.severity,
        data: row.payload || %{}
      })

    memory
  end

  defp nullable_to_string(nil), do: nil
  defp nullable_to_string(value), do: to_string(value)

  defp inspect_if_present(nil), do: nil
  defp inspect_if_present(value), do: inspect(value)
end
