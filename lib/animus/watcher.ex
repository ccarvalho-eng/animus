defmodule Animus.Watcher do
  @moduledoc false

  use GenServer

  @type watch_state :: %{
          target: pid() | atom(),
          pid: pid(),
          monitor_ref: reference(),
          trace_id: term(),
          parent_id: term() | nil,
          kind: :lifecycle | :mailbox
        }

  @default_mailbox_threshold 1_000
  @default_mailbox_interval_ms 1_000

  @spec start_link(keyword()) :: GenServer.on_start()
  def start_link(opts) do
    GenServer.start_link(__MODULE__, %{}, Keyword.put_new(opts, :name, __MODULE__))
  end

  @spec watch(pid() | atom(), keyword()) :: {:ok, reference()} | {:error, :process_not_found}
  def watch(target, opts) do
    GenServer.call(__MODULE__, {:watch, target, opts})
  end

  @spec watch_mailbox(pid() | atom(), keyword()) ::
          {:ok, reference()} | {:error, :process_not_found}
  def watch_mailbox(target, opts) do
    GenServer.call(__MODULE__, {:watch_mailbox, target, opts})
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

        started =
          Animus.record(
            :process_watch_started,
            %{target: inspect(target), pid: inspect(pid), monitor_ref: inspect(watch_ref)},
            trace_id: trace_id,
            parent_id: parent_id,
            source: :runtime,
            severity: :info
          )

        watch = %{
          kind: :lifecycle,
          target: target,
          pid: pid,
          monitor_ref: watch_ref,
          trace_id: trace_id,
          parent_id: recorded_parent_id(started, parent_id)
        }

        {:reply, {:ok, watch_ref}, Map.put(watches, watch_ref, watch)}

      {:error, :process_not_found} ->
        {:reply, {:error, :process_not_found}, watches}
    end
  end

  def handle_call({:watch_mailbox, target, opts}, _from, watches) do
    case resolve_target(target) do
      {:ok, pid} ->
        watch_ref = make_ref()
        monitor_ref = Process.monitor(pid)
        trace_id = Keyword.fetch!(opts, :trace_id)
        parent_id = Keyword.get(opts, :parent_id)
        threshold = Keyword.get(opts, :threshold, @default_mailbox_threshold)
        interval_ms = Keyword.get(opts, :interval_ms, @default_mailbox_interval_ms)

        started =
          Animus.record(
            :mailbox_watch_started,
            %{
              target: inspect(target),
              pid: inspect(pid),
              threshold: threshold,
              interval_ms: interval_ms
            },
            trace_id: trace_id,
            parent_id: parent_id,
            source: :runtime,
            severity: :info
          )

        watch = %{
          kind: :mailbox,
          target: target,
          pid: pid,
          monitor_ref: monitor_ref,
          trace_id: trace_id,
          parent_id: recorded_parent_id(started, parent_id),
          threshold: threshold,
          interval_ms: interval_ms,
          warned?: false,
          timer_ref: schedule_mailbox_check(watch_ref, interval_ms)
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

      {watch, watches} ->
        cancel_watch(watch)
        {:reply, :ok, watches}
    end
  end

  @impl true
  def handle_info({:DOWN, watch_ref, :process, pid, reason}, watches) do
    {watch_ref, watch} = find_watch_by_monitor(watches, watch_ref)
    watches = Map.delete(watches, watch_ref)

    if watch && watch.kind == :lifecycle do
      _result =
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

    if watch && watch.kind == :mailbox do
      cancel_timer(watch)
    end

    _pid = pid
    {:noreply, watches}
  end

  def handle_info({:mailbox_check, watch_ref}, watches) do
    case Map.fetch(watches, watch_ref) do
      {:ok, watch} ->
        {:noreply, check_mailbox(watch_ref, watch, watches)}

      :error ->
        {:noreply, watches}
    end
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

  defp check_mailbox(watch_ref, watch, watches) do
    with true <- Process.alive?(watch.pid),
         {:message_queue_len, message_queue_len} <- Process.info(watch.pid, :message_queue_len) do
      watch =
        if message_queue_len >= watch.threshold and not watch.warned? do
          _result =
            Animus.record(
              :mailbox_warning,
              %{
                target: inspect(watch.target),
                pid: inspect(watch.pid),
                message_queue_len: message_queue_len,
                threshold: watch.threshold
              },
              trace_id: watch.trace_id,
              parent_id: watch.parent_id,
              source: :runtime,
              severity: :warning
            )

          %{watch | warned?: true}
        else
          %{watch | warned?: message_queue_len >= watch.threshold}
        end

      Map.put(watches, watch_ref, %{
        watch
        | timer_ref: schedule_mailbox_check(watch_ref, watch.interval_ms)
      })
    else
      _result ->
        cancel_watch(watch)
        Map.delete(watches, watch_ref)
    end
  end

  defp find_watch_by_monitor(watches, monitor_ref) do
    Enum.find(watches, {nil, nil}, fn {_watch_ref, watch} ->
      watch.monitor_ref == monitor_ref
    end)
  end

  defp cancel_watch(watch) do
    Process.demonitor(watch.monitor_ref, [:flush])
    cancel_timer(watch)
  end

  defp cancel_timer(%{kind: :mailbox, timer_ref: timer_ref}), do: Process.cancel_timer(timer_ref)
  defp cancel_timer(_watch), do: false

  defp schedule_mailbox_check(watch_ref, interval_ms) do
    Process.send_after(self(), {:mailbox_check, watch_ref}, interval_ms)
  end

  defp recorded_parent_id({:ok, %{id: id}}, _fallback), do: id
  defp recorded_parent_id(_result, fallback), do: fallback

  defp exit_severity(reason) when reason in [:normal, :shutdown], do: :info
  defp exit_severity({:shutdown, _reason}), do: :info
  defp exit_severity(_reason), do: :error
end
