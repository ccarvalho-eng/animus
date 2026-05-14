defmodule Animus.Telemetry do
  @moduledoc false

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

    {:ok, _memory} =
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

  defp normalize_map(map) do
    Map.new(map, fn {key, value} -> {key, normalize_value(value)} end)
  end

  defp normalize_value(value) when is_binary(value), do: value
  defp normalize_value(value) when is_number(value), do: value
  defp normalize_value(value) when is_boolean(value), do: value
  defp normalize_value(nil), do: nil
  defp normalize_value(value) when is_atom(value), do: inspect(value)
  defp normalize_value(value), do: inspect(value)
end
