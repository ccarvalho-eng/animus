defmodule Animus.EventStore do
  @moduledoc false

  use GenServer

  alias Animus.Event

  @spec start_link(keyword()) :: GenServer.on_start()
  def start_link(opts) do
    GenServer.start_link(__MODULE__, [], Keyword.put_new(opts, :name, __MODULE__))
  end

  @spec insert(Event.t()) :: :ok
  def insert(event) do
    GenServer.call(__MODULE__, {:insert, event})
  end

  @spec list_by_trace(term()) :: [Event.t()]
  def list_by_trace(trace_id) do
    GenServer.call(__MODULE__, {:list_by_trace, trace_id})
  end

  @spec list_by_type(term()) :: [Event.t()]
  def list_by_type(event_type) do
    GenServer.call(__MODULE__, {:list_by_type, event_type})
  end

  @spec clear() :: :ok
  def clear do
    GenServer.call(__MODULE__, :clear)
  end

  @spec prune_older_than(DateTime.t()) :: non_neg_integer()
  def prune_older_than(cutoff) do
    GenServer.call(__MODULE__, {:prune_older_than, cutoff})
  end

  @impl true
  def init(_opts), do: {:ok, []}

  @impl true
  def handle_call({:insert, event}, _from, events) do
    {:reply, :ok, events ++ [event]}
  end

  def handle_call({:list_by_trace, trace_id}, _from, events) do
    {:reply, Enum.filter(events, &(&1.trace_id == trace_id)), events}
  end

  def handle_call({:list_by_type, event_type}, _from, events) do
    {:reply, Enum.filter(events, &(&1.event_type == event_type)), events}
  end

  def handle_call(:clear, _from, _events) do
    {:reply, :ok, []}
  end

  def handle_call({:prune_older_than, cutoff}, _from, events) do
    {expired, retained} =
      Enum.split_with(events, fn event ->
        DateTime.compare(event.timestamp, cutoff) == :lt
      end)

    {:reply, length(expired), retained}
  end
end
