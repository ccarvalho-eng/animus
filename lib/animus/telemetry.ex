defmodule Animus.Telemetry do
  @moduledoc false

  alias Animus.Memory

  @spec attach(term(), [:telemetry.event_name()], keyword()) :: :ok | {:error, :already_exists}
  def attach(handler_id, telemetry_names, opts) do
    :telemetry.attach_many(handler_id, telemetry_names, &__MODULE__.handle_memory/4, opts)
  end

  @spec detach(term()) :: :ok | {:error, :not_found}
  def detach(handler_id) do
    :telemetry.detach(handler_id)
  end

  @spec handle_memory(:telemetry.event_name(), map(), map(), keyword()) :: :ok
  def handle_memory(event_name, measurements, metadata, config) do
    trace_id = Keyword.get(config, :trace_id) || Map.get(metadata, :trace_id)

    _result =
      Animus.record(
        :telemetry_memory,
        %{
          event_name: Enum.join(event_name, "."),
          measurements: normalize_map(measurements),
          metadata: normalize_map(metadata)
        },
        trace_id: trace_id,
        source: :telemetry,
        severity: Keyword.get(config, :severity)
      )

    :ok
  end

  @spec emit_memory_dropped(atom(), keyword()) :: :ok
  def emit_memory_dropped(reason, metadata) do
    execute(
      [:animus, :memory, :dropped],
      %{count: 1},
      Map.put(Map.new(metadata), :reason, reason)
    )
  end

  @spec emit_memory_sink_failed(Memory.t(), term()) :: :ok
  def emit_memory_sink_failed(%Memory{} = memory, reason) do
    execute([:animus, :memory, :sink_failed], %{count: 1}, %{
      memory_type: memory.memory_type,
      source: memory.source,
      trace_id: memory.trace_id,
      reason: normalize_reason(reason)
    })
  end

  @spec emit_adapter_sampled_out(atom(), String.t(), atom()) :: :ok
  def emit_adapter_sampled_out(adapter, event_name, memory_type) do
    execute([:animus, :adapter, :sampled_out], %{count: 1}, %{
      adapter: adapter,
      event_name: event_name,
      memory_type: memory_type
    })
  end

  @spec emit_adapter_payload_redacted(atom(), String.t(), atom(), non_neg_integer(), [term()]) ::
          :ok
  def emit_adapter_payload_redacted(_adapter, _event_name, _memory_type, 0, _keys), do: :ok

  def emit_adapter_payload_redacted(adapter, event_name, memory_type, count, keys) do
    execute([:animus, :adapter, :payload_redacted], %{count: count}, %{
      adapter: adapter,
      event_name: event_name,
      memory_type: memory_type,
      keys: Enum.sort_by(keys, &to_string/1)
    })
  end

  @spec emit_adapter_payload_truncated(atom(), String.t(), atom(), non_neg_integer()) :: :ok
  def emit_adapter_payload_truncated(_adapter, _event_name, _memory_type, 0), do: :ok

  def emit_adapter_payload_truncated(adapter, event_name, memory_type, count) do
    execute([:animus, :adapter, :payload_truncated], %{count: count}, %{
      adapter: adapter,
      event_name: event_name,
      memory_type: memory_type
    })
  end

  defp normalize_map(map) do
    Map.new(map, fn {key, value} -> {key, normalize_value(value)} end)
  end

  defp execute(event_name, measurements, metadata) do
    :telemetry.execute(event_name, measurements, metadata)
    :ok
  end

  defp normalize_reason(reason) when is_atom(reason), do: reason
  defp normalize_reason(reason) when is_binary(reason), do: reason
  defp normalize_reason(reason) when is_number(reason), do: reason
  defp normalize_reason(reason), do: inspect(reason)

  defp normalize_value(value) when is_binary(value), do: value
  defp normalize_value(value) when is_number(value), do: value
  defp normalize_value(value) when is_boolean(value), do: value
  defp normalize_value(nil), do: nil
  defp normalize_value(value) when is_atom(value), do: inspect(value)
  defp normalize_value(value), do: inspect(value)
end
