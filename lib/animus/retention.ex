defmodule Animus.Retention do
  @moduledoc false

  use GenServer

  @default_retention_days 30
  @default_interval_ms :timer.hours(1)

  @spec start_link(keyword()) :: GenServer.on_start()
  def start_link(opts) do
    GenServer.start_link(__MODULE__, opts, Keyword.put_new(opts, :name, __MODULE__))
  end

  @spec prune_now() :: {:ok, non_neg_integer()}
  def prune_now do
    GenServer.call(__MODULE__, :prune_now)
  end

  @impl true
  def init(_opts) do
    schedule_prune()
    {:ok, %{}}
  end

  @impl true
  def handle_call(:prune_now, _from, state) do
    {:reply, {:ok, prune_expired_memories()}, state}
  end

  @impl true
  def handle_info(:prune, state) do
    _count = prune_expired_memories()
    schedule_prune()

    {:noreply, state}
  end

  defp prune_expired_memories do
    case cutoff() do
      :infinity -> 0
      cutoff -> Animus.Memories.prune_older_than(cutoff)
    end
  end

  defp cutoff do
    case Application.get_env(:animus, :retention_days, @default_retention_days) do
      :infinity ->
        :infinity

      days when is_integer(days) and days > 0 ->
        DateTime.add(DateTime.utc_now(), -days, :day)
    end
  end

  defp schedule_prune do
    interval = Application.get_env(:animus, :retention_interval_ms, @default_interval_ms)
    Process.send_after(self(), :prune, interval)
  end
end
