defmodule Animus.Memories do
  @moduledoc false

  use GenServer

  alias Animus.Memory

  @spec start_link(keyword()) :: GenServer.on_start()
  def start_link(opts) do
    GenServer.start_link(__MODULE__, [], Keyword.put_new(opts, :name, __MODULE__))
  end

  @spec insert(Memory.t()) :: :ok | {:error, term()}
  def insert(memory) do
    case repo() do
      nil -> GenServer.call(__MODULE__, {:insert, memory})
      repo -> Animus.Memories.Postgres.insert(repo, memory)
    end
  end

  @spec list_by_trace(term()) :: [Memory.t()]
  def list_by_trace(trace_id) do
    case repo() do
      nil -> GenServer.call(__MODULE__, {:list_by_trace, trace_id})
      repo -> Animus.Memories.Postgres.list_by_trace(repo, trace_id)
    end
  end

  @spec list_by_type(term()) :: [Memory.t()]
  def list_by_type(memory_type) do
    case repo() do
      nil -> GenServer.call(__MODULE__, {:list_by_type, memory_type})
      repo -> Animus.Memories.Postgres.list_by_type(repo, memory_type)
    end
  end

  @spec list_between(DateTime.t(), DateTime.t()) :: [Memory.t()] | {:error, :invalid_date_range}
  def list_between(start_at, end_at) do
    case repo() do
      nil -> GenServer.call(__MODULE__, {:list_between, start_at, end_at})
      repo -> Animus.Memories.Postgres.list_between(repo, start_at, end_at)
    end
  end

  @spec clear() :: :ok
  def clear do
    case repo() do
      nil -> GenServer.call(__MODULE__, :clear)
      repo -> Animus.Memories.Postgres.clear(repo)
    end
  end

  @spec prune_older_than(DateTime.t()) :: non_neg_integer()
  def prune_older_than(cutoff) do
    case repo() do
      nil -> GenServer.call(__MODULE__, {:prune_older_than, cutoff})
      repo -> Animus.Memories.Postgres.prune_older_than(repo, cutoff)
    end
  end

  @impl true
  def init(_opts), do: {:ok, []}

  @impl true
  def handle_call({:insert, memory}, _from, memories) do
    {:reply, :ok, memories ++ [memory]}
  end

  def handle_call({:list_by_trace, trace_id}, _from, memories) do
    {:reply, Enum.filter(memories, &(&1.trace_id == trace_id)), memories}
  end

  def handle_call({:list_by_type, memory_type}, _from, memories) do
    {:reply, Enum.filter(memories, &(&1.memory_type == memory_type)), memories}
  end

  def handle_call({:list_between, start_at, end_at}, _from, memories) do
    if DateTime.compare(start_at, end_at) == :gt do
      {:reply, {:error, :invalid_date_range}, memories}
    else
      {:reply, Enum.filter(memories, &between?(&1, start_at, end_at)), memories}
    end
  end

  def handle_call(:clear, _from, _memories) do
    {:reply, :ok, []}
  end

  def handle_call({:prune_older_than, cutoff}, _from, memories) do
    {expired, retained} =
      Enum.split_with(memories, fn memory ->
        DateTime.compare(memory.timestamp, cutoff) == :lt
      end)

    {:reply, length(expired), retained}
  end

  defp between?(memory, start_at, end_at) do
    DateTime.compare(memory.timestamp, start_at) in [:eq, :gt] and
      DateTime.compare(memory.timestamp, end_at) == :lt
  end

  defp repo do
    Application.get_env(:animus, :repo)
  end
end
