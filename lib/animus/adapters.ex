defmodule Animus.Adapters do
  @moduledoc false

  @known_adapters [:phoenix, :ecto, :oban]

  @spec attach([atom()] | keyword()) :: :ok | {:error, {:unknown_adapters, [term()]}}
  def attach(adapters) do
    with {:ok, adapters} <- normalize_adapters(adapters) do
      Enum.each(adapters, &attach_adapter/1)
      :ok
    end
  end

  @spec detach([atom()] | keyword()) :: :ok | {:error, {:unknown_adapters, [term()]}}
  def detach(adapters) do
    with {:ok, adapters} <- normalize_adapters(adapters) do
      Enum.each(adapters, &detach_adapter/1)
      :ok
    end
  end

  @spec attach_configured() :: :ok | {:error, {:unknown_adapters, [term()]}}
  def attach_configured do
    :animus
    |> Application.get_env(:adapters, [])
    |> attach()
  end

  @spec detach_configured() :: :ok | {:error, {:unknown_adapters, [term()]}}
  def detach_configured do
    :animus
    |> Application.get_env(:adapters, [])
    |> detach()
  end

  defp normalize_adapters(adapters) when is_list(adapters) do
    adapters =
      Enum.map(adapters, fn
        {adapter, _opts} -> adapter
        adapter -> adapter
      end)

    unknown_adapters = Enum.reject(adapters, &(&1 in @known_adapters))

    if unknown_adapters == [] do
      {:ok, Enum.uniq(adapters)}
    else
      {:error, {:unknown_adapters, unknown_adapters}}
    end
  end

  defp attach_adapter(:phoenix) do
    attach_many(:phoenix, [
      [:phoenix, :endpoint, :start],
      [:phoenix, :endpoint, :stop],
      [:phoenix, :endpoint, :exception],
      [:phoenix, :router_dispatch, :start],
      [:phoenix, :router_dispatch, :stop],
      [:phoenix, :router_dispatch, :exception]
    ])
  end

  defp attach_adapter(:oban) do
    attach_many(:oban, [
      [:oban, :job, :start],
      [:oban, :job, :stop],
      [:oban, :job, :exception]
    ])
  end

  defp attach_adapter(:ecto) do
    attach_many(:ecto, ecto_events())
  end

  defp detach_adapter(adapter) do
    _result = :telemetry.detach(handler_id(adapter))
    :ok
  end

  defp attach_many(_adapter, []), do: :ok

  defp attach_many(adapter, events) do
    detach_adapter(adapter)

    :telemetry.attach_many(handler_id(adapter), events, &__MODULE__.handle_event/4,
      adapter: adapter
    )
  end

  @spec handle_event(:telemetry.event_name(), map(), map(), keyword()) :: :ok
  def handle_event(event_name, measurements, metadata, config) do
    adapter = Keyword.fetch!(config, :adapter)

    _result =
      Animus.record(
        memory_type(adapter, event_name),
        %{
          adapter: adapter,
          event_name: Enum.join(event_name, "."),
          measurements: normalize_map(measurements),
          metadata: normalize_map(metadata)
        },
        trace_id: Map.get(metadata, :trace_id),
        source: :telemetry,
        severity: severity(adapter, event_name, metadata)
      )

    :ok
  end

  defp memory_type(:phoenix, [:phoenix, :endpoint, :start]), do: :http_request_started
  defp memory_type(:phoenix, [:phoenix, :endpoint, :stop]), do: :http_request_finished
  defp memory_type(:phoenix, [:phoenix, :endpoint, :exception]), do: :http_request_failed
  defp memory_type(:phoenix, [:phoenix, :router_dispatch, :start]), do: :http_request_routed
  defp memory_type(:phoenix, [:phoenix, :router_dispatch, :stop]), do: :http_request_completed
  defp memory_type(:phoenix, [:phoenix, :router_dispatch, :exception]), do: :http_request_failed

  defp memory_type(:oban, [:oban, :job, :start]), do: :oban_job_started
  defp memory_type(:oban, [:oban, :job, :stop]), do: :oban_job_finished
  defp memory_type(:oban, [:oban, :job, :exception]), do: :oban_job_failed

  defp memory_type(:ecto, _event_name), do: :db_query

  defp severity(_adapter, event_name, metadata) do
    cond do
      exception_event?(event_name) -> :error
      error_result?(metadata) -> :error
      true -> :info
    end
  end

  defp exception_event?(event_name), do: List.last(event_name) == :exception

  defp error_result?(%{result: {:error, _reason}}), do: true
  defp error_result?(_metadata), do: false

  defp ecto_events do
    :animus
    |> configured_repos()
    |> Enum.flat_map(&repo_telemetry_events/1)
    |> Enum.uniq()
  end

  defp configured_repos(otp_app) do
    otp_app
    |> Application.get_env(:repo)
    |> List.wrap()
    |> Kernel.++(Application.get_env(otp_app, :ecto_repos, []))
    |> Enum.reject(&is_nil/1)
    |> Enum.uniq()
  end

  defp repo_telemetry_events(repo) do
    case repo.config()[:telemetry_prefix] do
      nil -> []
      prefix -> [prefix ++ [:query]]
    end
  rescue
    _exception -> []
  end

  defp handler_id(adapter), do: {__MODULE__, adapter}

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
