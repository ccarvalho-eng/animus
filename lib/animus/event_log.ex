defmodule Animus.EventLog do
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

  @spec list_between(DateTime.t(), DateTime.t()) :: [Event.t()] | {:error, :invalid_date_range}
  def list_between(start_at, end_at) do
    GenServer.call(__MODULE__, {:list_between, start_at, end_at})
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

  def handle_call({:list_between, start_at, end_at}, _from, events) do
    if DateTime.compare(start_at, end_at) == :gt do
      {:reply, {:error, :invalid_date_range}, events}
    else
      {:reply, Enum.filter(events, &between?(&1, start_at, end_at)), events}
    end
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

  defp between?(event, start_at, end_at) do
    DateTime.compare(event.timestamp, start_at) in [:eq, :gt] and
      DateTime.compare(event.timestamp, end_at) == :lt
  end
end
