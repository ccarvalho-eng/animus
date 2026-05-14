defmodule Animus.Memories.Postgres do
  @moduledoc false

  import Ecto.Query

  alias Animus.{Memory, Memories.Schema}

  @spec insert(module(), Memory.t()) :: :ok | {:error, term()}
  def insert(repo, memory) do
    memory
    |> Schema.from_memory()
    |> repo.insert(on_conflict: :nothing)
    |> case do
      {:ok, _row} -> :ok
      {:error, reason} -> {:error, reason}
    end
  rescue
    exception -> {:error, Exception.message(exception)}
  end

  @spec clear(module()) :: :ok
  def clear(repo) do
    repo.delete_all(Schema)
    :ok
  end

  @spec list_by_trace(module(), term()) :: [Memory.t()]
  def list_by_trace(repo, trace_id) do
    Schema
    |> where([memory], memory.trace_id == ^trace_id)
    |> order_by([memory], asc: memory.timestamp, asc: memory.inserted_at)
    |> repo.all()
    |> Enum.map(&Schema.to_memory/1)
  end

  @spec list_by_type(module(), term()) :: [Memory.t()]
  def list_by_type(repo, memory_type) do
    memory_type = normalize(memory_type)

    Schema
    |> where([memory], memory.memory_type == ^memory_type)
    |> order_by([memory], asc: memory.timestamp, asc: memory.inserted_at)
    |> repo.all()
    |> Enum.map(&Schema.to_memory/1)
  end

  @spec list_between(module(), DateTime.t(), DateTime.t()) ::
          [Memory.t()] | {:error, :invalid_date_range}
  def list_between(repo, start_at, end_at) do
    if DateTime.compare(start_at, end_at) == :gt do
      {:error, :invalid_date_range}
    else
      do_list_between(repo, start_at, end_at)
    end
  end

  defp do_list_between(repo, start_at, end_at) do
    Schema
    |> where([memory], memory.timestamp >= ^start_at and memory.timestamp < ^end_at)
    |> order_by([memory], asc: memory.timestamp, asc: memory.inserted_at)
    |> repo.all()
    |> Enum.map(&Schema.to_memory/1)
  end

  @spec prune_older_than(module(), DateTime.t()) :: non_neg_integer()
  def prune_older_than(repo, cutoff) do
    {count, _rows} =
      Schema
      |> where([memory], memory.timestamp < ^cutoff)
      |> repo.delete_all()

    count
  end

  defp normalize(value) when is_atom(value), do: Atom.to_string(value)
  defp normalize(value), do: to_string(value)
end
