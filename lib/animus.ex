defmodule Animus do
  @moduledoc """
  Operational memory for Elixir and OTP systems.
  """

  alias Animus.{
    Adapters,
    Context,
    Memory,
    Memories,
    Query,
    Retention,
    RuntimeConfig,
    Telemetry,
    Watcher
  }

  @type memory_type :: atom() | String.t()
  @type memory_data :: map()

  @doc """
  Records a domain memory in the current trace context.
  """
  @spec record(memory_type(), memory_data(), keyword()) ::
          {:ok, Memory.t()}
          | {:ok, nil}
          | {:error, {:invalid_data, :not_a_map}}
          | Memory.error()
  def record(memory_type, data \\ %{}, opts \\ [])

  def record(_memory_type, data, _opts) when not is_map(data) do
    {:error, {:invalid_data, :not_a_map}}
  end

  def record(memory_type, data, opts) do
    if enabled?() do
      context = Context.current()

      memory_type
      |> memory_attrs(data, opts, context)
      |> Memory.new()
      |> insert_memory(advance_context?: context != nil)
    else
      Telemetry.emit_memory_dropped(:disabled,
        memory_type: memory_type,
        source: Keyword.get(opts, :source, :domain)
      )

      {:ok, nil}
    end
  end

  @doc """
  Runs a function inside a trace and records trace boundary memories.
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

    started =
      record_trace_boundary(:trace_started, %{name: name}, opts, trace_id, nil,
        advance_context?: false
      )

    Context.put(%{trace_id: trace_id, parent_id: trace_parent_id(started)})

    try do
      result = fun.()

      _finished =
        record_trace_boundary(:trace_finished, %{name: name}, opts, trace_id, Context.current(),
          advance_context?: true
        )

      {:ok, result}
    rescue
      exception ->
        _failed =
          record_trace_boundary(
            :trace_failed,
            %{name: name, error: Exception.message(exception)},
            opts,
            trace_id,
            Context.current(),
            advance_context?: true
          )

        reraise exception, __STACKTRACE__
    after
      Context.restore(previous_context)
    end
  end

  defp record_trace_boundary(memory_type, data, opts, trace_id, context, insert_opts) do
    memory_type
    |> memory_attrs(data, Keyword.put(opts, :trace_id, trace_id), context)
    |> Memory.new()
    |> insert_memory(insert_opts)
  end

  defp trace_parent_id({:ok, %Memory{id: id}}), do: id
  defp trace_parent_id(_result), do: nil

  @doc """
  Returns memories for a trace ordered by the time they were recorded.
  """
  @spec memories(term()) :: [Memory.t()]
  def memories(trace_id), do: Memories.list_by_trace(trace_id)

  @doc """
  Returns the ordered memory timeline for a trace.
  """
  @spec timeline(term()) :: {:ok, [Memory.t()]} | {:error, :trace_not_found}
  def timeline(trace_id), do: Query.timeline(memories(trace_id))

  @doc """
  Returns the causal tree for a trace using memory parent links.
  """
  @spec causal_tree(term()) :: {:ok, [Query.causal_node()]} | {:error, :trace_not_found}
  def causal_tree(trace_id), do: Query.causal_tree(memories(trace_id))

  @doc """
  Explains a trace with a compact narrative and suspected causes.
  """
  @spec explain(term()) :: {:ok, Query.explanation()} | {:error, :trace_not_found}
  def explain(trace_id), do: Query.explain(trace_id, memories(trace_id))

  @doc """
  Inspects the failure point of a trace and the preceding suspected causes.
  """
  @spec inspect_crash(term()) ::
          {:ok, Query.crash_inspection()} | {:error, :trace_not_found | :crash_not_found}
  def inspect_crash(trace_id), do: Query.inspect_crash(trace_id, memories(trace_id))

  @doc """
  Returns deterministic stats and detected patterns for a trace.
  """
  @spec bleeding_effect(term()) :: {:ok, Query.bleeding_effect()} | {:error, :trace_not_found}
  def bleeding_effect(trace_id), do: Query.bleeding_effect(trace_id, memories(trace_id))

  @doc """
  Returns memories of a specific type ordered by the time they were recorded.
  """
  @spec memories_by_type(memory_type()) :: [Memory.t()]
  def memories_by_type(memory_type), do: Memories.list_by_type(memory_type)

  @doc """
  Returns memories recorded between two datetimes.

  The start is inclusive and the end is exclusive.
  """
  @spec memories_between(DateTime.t(), DateTime.t()) ::
          [Memory.t()] | {:error, :invalid_date_range}
  def memories_between(start_at, end_at) do
    Memories.list_between(start_at, end_at)
  end

  @doc """
  Returns memories recorded on a UTC date.
  """
  @spec memories_on(Date.t()) :: [Memory.t()]
  def memories_on(date) do
    start_at = DateTime.new!(date, ~T[00:00:00], "Etc/UTC")
    end_at = DateTime.add(start_at, 1, :day)

    memories_between(start_at, end_at)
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
  Watches a process mailbox and records a warning when queued messages cross a threshold.
  """
  @spec watch_mailbox(pid() | atom(), keyword()) ::
          {:ok, reference()}
          | {:ok, nil}
          | {:error, :process_not_found}
          | {:error, {:invalid_option, :threshold | :interval_ms}}
  def watch_mailbox(target, opts \\ []) do
    if enabled?() do
      with {:ok, threshold} <- positive_integer_option(opts, :threshold, 1_000),
           {:ok, interval_ms} <- positive_integer_option(opts, :interval_ms, 1_000) do
        context = Context.current()

        trace_id =
          Keyword.get(opts, :trace_id) ||
            context_trace_id(context) ||
            Context.generate_id()

        parent_id = Keyword.get(opts, :parent_id) || context_parent_id(context)

        Watcher.watch_mailbox(
          target,
          opts
          |> Keyword.put(:trace_id, trace_id)
          |> Keyword.put(:parent_id, parent_id)
          |> Keyword.put(:threshold, threshold)
          |> Keyword.put(:interval_ms, interval_ms)
        )
      end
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
  Attaches Animus to telemetry memories and records normalized telemetry memories.
  """
  @spec attach_telemetry(term(), [:telemetry.event_name()], keyword()) ::
          :ok | {:error, :already_exists}
  def attach_telemetry(handler_id, telemetry_names, opts \\ []) do
    Telemetry.attach(handler_id, telemetry_names, opts)
  end

  @doc """
  Detaches a telemetry handler installed by `attach_telemetry/3`.
  """
  @spec detach_telemetry(term()) :: :ok | {:error, :not_found}
  def detach_telemetry(handler_id), do: Telemetry.detach(handler_id)

  @doc """
  Attaches built-in telemetry adapters.

  Supported per-adapter options:

    * `:sample_rate` - float between `0.0` and `1.0`, defaults to `1.0`
    * `:redact_keys` - metadata or measurement keys to redact, merged with
      default secret keys and applied through nested maps and lists
    * `:max_value_size` - maximum captured binary value size, defaults to `512`
  """
  @spec attach_adapters([atom()] | keyword()) ::
          :ok | {:error, {:unknown_adapters, [term()]} | {:invalid_option, atom()}}
  def attach_adapters(adapters), do: Adapters.attach(adapters)

  @doc """
  Detaches built-in telemetry adapters.
  """
  @spec detach_adapters([atom()] | keyword()) :: :ok | {:error, {:unknown_adapters, [term()]}}
  def detach_adapters(adapters), do: Adapters.detach(adapters)

  @doc """
  Prunes memories outside the configured retention window.
  """
  @spec prune_memories() :: {:ok, non_neg_integer()}
  def prune_memories, do: Retention.prune_now()

  @doc """
  Returns whether Animus is currently recording runtime memory.
  """
  @spec enabled?() :: boolean()
  def enabled?, do: RuntimeConfig.enabled?()

  @doc """
  Enables memory recording.
  """
  @spec enable() :: :ok
  def enable, do: RuntimeConfig.enable()

  @doc """
  Pauses memory recording without detaching application instrumentation.
  """
  @spec disable() :: :ok
  def disable, do: RuntimeConfig.disable()

  defp memory_attrs(memory_type, data, opts, context) do
    trace_id = Keyword.get(opts, :trace_id) || context_trace_id(context) || Context.generate_id()

    %{
      id: Context.generate_id(),
      timestamp: DateTime.utc_now(),
      trace_id: trace_id,
      parent_id: Keyword.get(opts, :parent_id) || context_parent_id(context),
      causation_id: Keyword.get(opts, :causation_id),
      pid: self(),
      node: node(),
      memory_type: memory_type,
      source: Keyword.get(opts, :source, :domain),
      severity: Keyword.get(opts, :severity),
      data: data
    }
  end

  defp insert_memory({:ok, memory}, opts) do
    case Memories.insert(memory) do
      :ok ->
        if Keyword.get(opts, :advance_context?, true) do
          Context.advance(memory)
        end

        {:ok, memory}

      {:error, reason} ->
        Telemetry.emit_memory_sink_failed(memory, reason)

        {:error, {:memory_sink_failed, reason}}
    end
  end

  defp insert_memory({:error, reason}, _opts), do: {:error, reason}

  defp context_trace_id(nil), do: nil
  defp context_trace_id(%{trace_id: trace_id}), do: trace_id

  defp context_parent_id(nil), do: nil
  defp context_parent_id(%{parent_id: parent_id}), do: parent_id

  defp positive_integer_option(opts, key, default) do
    value = Keyword.get(opts, key, default)

    if is_integer(value) and value > 0 do
      {:ok, value}
    else
      {:error, {:invalid_option, key}}
    end
  end
end
