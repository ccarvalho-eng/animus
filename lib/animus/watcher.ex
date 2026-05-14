defmodule Animus.Watcher do
  @moduledoc false

  use GenServer

  @type watch_state :: %{
          target: pid() | atom(),
          trace_id: term(),
          parent_id: term() | nil
        }

  @spec start_link(keyword()) :: GenServer.on_start()
  def start_link(opts) do
    GenServer.start_link(__MODULE__, %{}, Keyword.put_new(opts, :name, __MODULE__))
  end

  @spec watch(pid() | atom(), keyword()) :: {:ok, reference()} | {:error, :process_not_found}
  def watch(target, opts) do
    GenServer.call(__MODULE__, {:watch, target, opts})
  end

  @spec unwatch(reference()) :: :ok | {:error, :watch_not_found}
  def unwatch(watch_ref) do
    GenServer.call(__MODULE__, {:unwatch, watch_ref})
  end

  @impl true
  def init(state), do: {:ok, state}

  @impl true
  def handle_call({:watch, target, opts}, _from, watches) do
    case resolve_target(target) do
      {:ok, pid} ->
        watch_ref = Process.monitor(pid)
        trace_id = Keyword.fetch!(opts, :trace_id)
        parent_id = Keyword.get(opts, :parent_id)

        {:ok, started} =
          Animus.record(
            :process_watch_started,
            %{target: inspect(target), pid: inspect(pid), monitor_ref: inspect(watch_ref)},
            trace_id: trace_id,
            parent_id: parent_id,
            source: :runtime,
            severity: :info
          )

        watch = %{
          target: target,
          trace_id: trace_id,
          parent_id: started.id
        }

        {:reply, {:ok, watch_ref}, Map.put(watches, watch_ref, watch)}

      {:error, :process_not_found} ->
        {:reply, {:error, :process_not_found}, watches}
    end
  end

  def handle_call({:unwatch, watch_ref}, _from, watches) do
    case Map.pop(watches, watch_ref) do
      {nil, watches} ->
        {:reply, {:error, :watch_not_found}, watches}

      {_watch, watches} ->
        Process.demonitor(watch_ref, [:flush])
        {:reply, :ok, watches}
    end
  end

  @impl true
  def handle_info({:DOWN, watch_ref, :process, pid, reason}, watches) do
    {watch, watches} = Map.pop(watches, watch_ref)

    if watch do
      {:ok, _memory} =
        Animus.record(
          :process_exited,
          %{
            target: inspect(watch.target),
            pid: inspect(pid),
            monitor_ref: inspect(watch_ref),
            reason: inspect(reason)
          },
          trace_id: watch.trace_id,
          parent_id: watch.parent_id,
          source: :runtime,
          severity: exit_severity(reason)
        )
    end

    {:noreply, watches}
  end

  defp resolve_target(pid) when is_pid(pid) do
    if Process.alive?(pid) do
      {:ok, pid}
    else
      {:error, :process_not_found}
    end
  end

  defp resolve_target(name) when is_atom(name) do
    case Process.whereis(name) do
      nil -> {:error, :process_not_found}
      pid -> {:ok, pid}
    end
  end

  defp exit_severity(reason) when reason in [:normal, :shutdown], do: :info
  defp exit_severity({:shutdown, _reason}), do: :info
  defp exit_severity(_reason), do: :error
end
