defmodule Animus do
  @moduledoc """
  Operational memory for Elixir and OTP systems.
  """

  alias Animus.{Context, Event, EventLog, Query, Retention, RuntimeConfig, Telemetry, Watcher}

  @type event_type :: atom() | String.t()
  @type event_data :: map()

  @doc """
  Records a domain event in the current trace context.
  """
  @spec record(event_type(), event_data(), keyword()) ::
          {:ok, Event.t()}
          | {:ok, nil}
          | {:error, {:invalid_data, :not_a_map}}
          | Event.error()
  def record(event_type, data \\ %{}, opts \\ [])

  def record(_event_type, data, _opts) when not is_map(data) do
    {:error, {:invalid_data, :not_a_map}}
  end

  def record(event_type, data, opts) do
    if enabled?() do
      context = Context.current()

      event_type
      |> event_attrs(data, opts, context)
      |> Event.new()
      |> insert_event(advance_context?: context != nil)
    else
      {:ok, nil}
    end
  end

  @doc """
  Runs a function inside a trace and records trace boundary events.
  """
  @spec trace(String.t(), keyword(), (-> result)) :: {:ok, result} when result: term()
  def trace(name, opts \\ [], fun) when is_function(fun, 0) do
    unless enabled?() do
      {:ok, fun.()}
    else
      do_trace(name, opts, fun)
    end
  end

  defp do_trace(name, opts, fun) do
    trace_id = Keyword.get_lazy(opts, :trace_id, &Context.generate_id/0)
    previous_context = Context.current()

    {:ok, started} =
      :trace_started
      |> event_attrs(%{name: name}, Keyword.put(opts, :trace_id, trace_id), nil)
      |> Event.new()
      |> insert_event(advance_context?: false)

    Context.put(%{trace_id: trace_id, parent_id: started.id})

    try do
      result = fun.()

      {:ok, _finished} =
        :trace_finished
        |> event_attrs(%{name: name}, Keyword.put(opts, :trace_id, trace_id), Context.current())
        |> Event.new()
        |> insert_event(advance_context?: true)

      {:ok, result}
    rescue
      exception ->
        {:ok, _failed} =
          :trace_failed
          |> event_attrs(
            %{name: name, error: Exception.message(exception)},
            Keyword.put(opts, :trace_id, trace_id),
            Context.current()
          )
          |> Event.new()
          |> insert_event(advance_context?: true)

        reraise exception, __STACKTRACE__
    after
      Context.restore(previous_context)
    end
  end

  @doc """
  Returns events for a trace ordered by the time they were recorded.
  """
  @spec events(term()) :: [Event.t()]
  def events(trace_id), do: EventLog.list_by_trace(trace_id)

  @doc """
  Returns the ordered event timeline for a trace.
  """
  @spec timeline(term()) :: {:ok, [Event.t()]} | {:error, :trace_not_found}
  def timeline(trace_id), do: Query.timeline(events(trace_id))

  @doc """
  Returns the causal tree for a trace using event parent links.
  """
  @spec causal_tree(term()) :: {:ok, [Query.causal_node()]} | {:error, :trace_not_found}
  def causal_tree(trace_id), do: Query.causal_tree(events(trace_id))

  @doc """
  Explains a trace with a compact narrative and suspected causes.
  """
  @spec explain(term()) :: {:ok, Query.explanation()} | {:error, :trace_not_found}
  def explain(trace_id), do: Query.explain(trace_id, events(trace_id))

  @doc """
  Returns events of a specific type ordered by the time they were recorded.
  """
  @spec events_by_type(event_type()) :: [Event.t()]
  def events_by_type(event_type), do: EventLog.list_by_type(event_type)

  @doc """
  Returns events recorded between two datetimes.

  The start is inclusive and the end is exclusive.
  """
  @spec events_between(DateTime.t(), DateTime.t()) :: [Event.t()] | {:error, :invalid_date_range}
  def events_between(start_at, end_at) do
    EventLog.list_between(start_at, end_at)
  end

  @doc """
  Returns events recorded on a UTC date.
  """
  @spec events_on(Date.t()) :: [Event.t()]
  def events_on(date) do
    start_at = DateTime.new!(date, ~T[00:00:00], "Etc/UTC")
    end_at = DateTime.add(start_at, 1, :day)

    events_between(start_at, end_at)
  end

  @doc """
  Returns the current trace context for propagation across process boundaries.
  """
  @spec current_context() :: Context.t() | nil
  def current_context, do: Context.current()

  @doc """
  Runs a function with a previously captured trace context.
  """
  @spec with_context(Context.t() | nil, (-> result)) :: result when result: term()
  def with_context(context, fun) when is_function(fun, 0) do
    previous_context = Context.current()
    Context.restore(context)

    try do
      fun.()
    after
      Context.restore(previous_context)
    end
  end

  @doc """
  Watches a process and records meaningful lifecycle transitions.
  """
  @spec watch(pid() | atom(), keyword()) ::
          {:ok, reference()} | {:ok, nil} | {:error, :process_not_found}
  def watch(target, opts \\ []) do
    if enabled?() do
      context = Context.current()

      trace_id =
        Keyword.get(opts, :trace_id) ||
          context_trace_id(context) ||
          Context.generate_id()

      parent_id = Keyword.get(opts, :parent_id) || context_parent_id(context)

      Watcher.watch(target, trace_id: trace_id, parent_id: parent_id)
    else
      {:ok, nil}
    end
  end

  @doc """
  Stops watching a process.
  """
  @spec unwatch(reference()) :: :ok | {:error, :watch_not_found}
  def unwatch(watch_ref), do: Watcher.unwatch(watch_ref)

  @doc """
  Attaches Animus to telemetry events and records normalized telemetry events.
  """
  @spec attach_telemetry(term(), [:telemetry.event_name()], keyword()) ::
          :ok | {:error, :already_exists}
  def attach_telemetry(handler_id, event_names, opts \\ []) do
    Telemetry.attach(handler_id, event_names, opts)
  end

  @doc """
  Detaches a telemetry handler installed by `attach_telemetry/3`.
  """
  @spec detach_telemetry(term()) :: :ok | {:error, :not_found}
  def detach_telemetry(handler_id), do: Telemetry.detach(handler_id)

  @doc """
  Prunes events outside the configured retention window.
  """
  @spec prune_events() :: {:ok, non_neg_integer()}
  def prune_events, do: Retention.prune_now()

  @doc """
  Returns whether Animus is currently recording runtime memory.
  """
  @spec enabled?() :: boolean()
  def enabled?, do: RuntimeConfig.enabled?()

  @doc """
  Enables event recording.
  """
  @spec enable() :: :ok
  def enable, do: RuntimeConfig.enable()

  @doc """
  Pauses event recording without detaching application instrumentation.
  """
  @spec disable() :: :ok
  def disable, do: RuntimeConfig.disable()

  defp event_attrs(event_type, data, opts, context) do
    trace_id = Keyword.get(opts, :trace_id) || context_trace_id(context) || Context.generate_id()

    %{
      id: Context.generate_id(),
      timestamp: DateTime.utc_now(),
      trace_id: trace_id,
      parent_id: Keyword.get(opts, :parent_id) || context_parent_id(context),
      causation_id: Keyword.get(opts, :causation_id),
      pid: self(),
      node: node(),
      event_type: event_type,
      source: Keyword.get(opts, :source, :domain),
      severity: Keyword.get(opts, :severity),
      data: data
    }
  end

  defp insert_event({:ok, event}, opts) do
    EventLog.insert(event)

    if Keyword.get(opts, :advance_context?, true) do
      Context.advance(event)
    end

    {:ok, event}
  end

  defp insert_event({:error, reason}, _opts), do: {:error, reason}

  defp context_trace_id(nil), do: nil
  defp context_trace_id(%{trace_id: trace_id}), do: trace_id

  defp context_parent_id(nil), do: nil
  defp context_parent_id(%{parent_id: parent_id}), do: parent_id
end
