defmodule Animus.Adapters do
  @moduledoc false

  @known_adapters [:phoenix, :ecto, :oban]
  @default_redact_keys [
    :authorization,
    :password,
    :token,
    :access_token,
    :refresh_token,
    :secret,
    :api_key,
    :cookie,
    :"set-cookie"
  ]
  @default_opts [sample_rate: 1.0, redact_keys: @default_redact_keys, max_value_size: 512]
  @known_opts Keyword.keys(@default_opts)

  @spec attach([atom()] | keyword()) ::
          :ok | {:error, {:unknown_adapters, [term()]} | {:invalid_option, atom()}}
  def attach(adapters) do
    with {:ok, adapter_configs} <- normalize_adapters(adapters) do
      Enum.each(adapter_configs, fn {adapter, opts} -> attach_adapter(adapter, opts) end)
      :ok
    end
  end

  @spec detach([atom()] | keyword()) :: :ok | {:error, {:unknown_adapters, [term()]}}
  def detach(adapters) do
    with {:ok, adapters} <- normalize_adapter_names(adapters) do
      Enum.each(adapters, &detach_adapter/1)
      :ok
    end
  end

  @spec attach_configured() ::
          :ok | {:error, {:unknown_adapters, [term()]} | {:invalid_option, atom()}}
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
    adapter_configs = Enum.map(adapters, &normalize_adapter_config/1)
    adapters = Enum.map(adapter_configs, fn {adapter, _opts} -> adapter end)

    unknown_adapters = Enum.reject(adapters, &(&1 in @known_adapters))

    cond do
      unknown_adapters != [] ->
        {:error, {:unknown_adapters, unknown_adapters}}

      true ->
        adapter_configs
        |> Enum.uniq_by(fn {adapter, _opts} -> adapter end)
        |> validate_adapter_configs()
    end
  end

  defp normalize_adapter_config({adapter, opts}), do: {adapter, opts}
  defp normalize_adapter_config(adapter), do: {adapter, []}

  defp normalize_adapter_names(adapters) when is_list(adapters) do
    adapter_names =
      Enum.map(adapters, fn
        {adapter, _opts} -> adapter
        adapter -> adapter
      end)

    unknown_adapters = Enum.reject(adapter_names, &(&1 in @known_adapters))

    if unknown_adapters == [] do
      {:ok, Enum.uniq(adapter_names)}
    else
      {:error, {:unknown_adapters, unknown_adapters}}
    end
  end

  defp validate_adapter_configs(adapter_configs) do
    Enum.reduce_while(adapter_configs, {:ok, []}, fn {adapter, opts}, {:ok, configs} ->
      case validate_opts(opts) do
        {:ok, opts} -> {:cont, {:ok, [{adapter, opts} | configs]}}
        {:error, reason} -> {:halt, {:error, reason}}
      end
    end)
    |> case do
      {:ok, configs} -> {:ok, Enum.reverse(configs)}
      error -> error
    end
  end

  defp validate_opts(opts) when not is_list(opts), do: {:error, {:invalid_option, :opts}}

  defp validate_opts(opts) do
    with true <- Keyword.keyword?(opts),
         :ok <- validate_known_opts(opts) do
      opts = Keyword.merge(@default_opts, opts)

      with :ok <- validate_sample_rate(opts[:sample_rate]),
           :ok <- validate_redact_keys(opts[:redact_keys]),
           :ok <- validate_max_value_size(opts[:max_value_size]) do
        {:ok, Keyword.update!(opts, :redact_keys, &Enum.uniq(@default_redact_keys ++ &1))}
      end
    else
      false -> {:error, {:invalid_option, :opts}}
      error -> error
    end
  end

  defp validate_known_opts(opts) do
    opts
    |> Keyword.keys()
    |> Enum.reject(&(&1 in @known_opts))
    |> case do
      [] -> :ok
      [unknown_opt | _opts] -> {:error, {:invalid_option, unknown_opt}}
    end
  end

  defp validate_sample_rate(sample_rate)
       when is_float(sample_rate) and sample_rate >= 0.0 and sample_rate <= 1.0,
       do: :ok

  defp validate_sample_rate(sample_rate) when is_integer(sample_rate) and sample_rate in 0..1,
    do: :ok

  defp validate_sample_rate(_sample_rate), do: {:error, {:invalid_option, :sample_rate}}

  defp validate_redact_keys(redact_keys) when is_list(redact_keys), do: :ok
  defp validate_redact_keys(_redact_keys), do: {:error, {:invalid_option, :redact_keys}}

  defp validate_max_value_size(max_value_size)
       when is_integer(max_value_size) and max_value_size > 0, do: :ok

  defp validate_max_value_size(_max_value_size), do: {:error, {:invalid_option, :max_value_size}}

  defp attach_adapter(:phoenix, opts) do
    attach_many(
      :phoenix,
      [
        [:phoenix, :endpoint, :start],
        [:phoenix, :endpoint, :stop],
        [:phoenix, :endpoint, :exception],
        [:phoenix, :router_dispatch, :start],
        [:phoenix, :router_dispatch, :stop],
        [:phoenix, :router_dispatch, :exception]
      ],
      opts
    )
  end

  defp attach_adapter(:oban, opts) do
    attach_many(
      :oban,
      [
        [:oban, :job, :start],
        [:oban, :job, :stop],
        [:oban, :job, :exception]
      ],
      opts
    )
  end

  defp attach_adapter(:ecto, opts) do
    attach_many(:ecto, ecto_events(), opts)
  end

  defp detach_adapter(adapter) do
    _result = :telemetry.detach(handler_id(adapter))
    :ok
  end

  defp attach_many(_adapter, [], _opts), do: :ok

  defp attach_many(adapter, events, opts) do
    detach_adapter(adapter)

    :telemetry.attach_many(handler_id(adapter), events, &__MODULE__.handle_event/4,
      adapter: adapter,
      opts: opts
    )
  end

  @spec handle_event(:telemetry.event_name(), map(), map(), keyword()) :: :ok
  def handle_event(event_name, measurements, metadata, config) do
    adapter = Keyword.fetch!(config, :adapter)
    opts = Keyword.fetch!(config, :opts)
    memory_type = memory_type(adapter, event_name)
    event_label = Enum.join(event_name, ".")
    trace_id = Map.get(metadata, :trace_id)
    severity = severity(adapter, event_name, metadata)

    if sampled?(opts[:sample_rate]) do
      {measurements, measurement_stats} = normalize_map(measurements, opts)
      {metadata, metadata_stats} = normalize_map(metadata, opts)
      stats = merge_stats(measurement_stats, metadata_stats)

      _result =
        Animus.record(
          memory_type,
          %{
            adapter: adapter,
            event_name: event_label,
            measurements: measurements,
            metadata: metadata
          },
          trace_id: trace_id,
          source: :telemetry,
          severity: severity
        )

      Animus.Telemetry.emit_adapter_payload_redacted(
        adapter,
        event_label,
        memory_type,
        stats.redacted_count,
        MapSet.to_list(stats.redacted_keys)
      )

      Animus.Telemetry.emit_adapter_payload_truncated(
        adapter,
        event_label,
        memory_type,
        stats.truncated_count
      )
    else
      Animus.Telemetry.emit_adapter_sampled_out(adapter, event_label, memory_type)
    end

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

  defp exception_event?(event_name) when is_list(event_name),
    do: List.last(event_name) == :exception

  defp exception_event?(event_name), do: String.ends_with?(event_name, ".exception")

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

  defp sampled?(1.0), do: true
  defp sampled?(1), do: true
  defp sampled?(0), do: false

  defp sampled?(sample_rate) when sample_rate == 0.0, do: false

  defp sampled?(sample_rate) do
    :rand.uniform() <= sample_rate
  end

  defp empty_stats do
    %{redacted_count: 0, redacted_keys: MapSet.new(), truncated_count: 0}
  end

  defp normalize_map(map, opts) do
    Enum.reduce(map, {%{}, empty_stats()}, fn {key, value}, {normalized, stats} ->
      {value, stats} = normalize_value(key, value, opts, stats)

      {Map.put(normalized, key, value), stats}
    end)
  end

  defp normalize_value(key, value, opts, stats) do
    if redacted_key?(key, opts[:redact_keys]) do
      {"[REDACTED]", record_redaction(stats, key)}
    else
      normalize_value(value, opts, stats)
    end
  end

  defp normalize_value(value, opts, stats) when is_binary(value),
    do: bound_value(value, opts[:max_value_size], stats)

  defp normalize_value(value, _opts, stats) when is_number(value), do: {value, stats}
  defp normalize_value(value, _opts, stats) when is_boolean(value), do: {value, stats}
  defp normalize_value(nil, _opts, stats), do: {nil, stats}

  defp normalize_value(value, opts, stats) when is_atom(value) do
    value
    |> inspect()
    |> bound_value(opts[:max_value_size], stats)
  end

  defp normalize_value(value, opts, stats) when is_map(value) do
    if is_struct(value) do
      value
      |> inspect()
      |> bound_value(opts[:max_value_size], stats)
    else
      {value, nested_stats} = normalize_map(value, opts)
      {value, merge_stats(stats, nested_stats)}
    end
  end

  defp normalize_value(value, opts, stats) when is_list(value) do
    if Keyword.keyword?(value) do
      {value, nested_stats} =
        value
        |> Map.new()
        |> normalize_map(opts)

      {value, merge_stats(stats, nested_stats)}
    else
      Enum.reduce(value, {[], stats}, fn item, {items, stats} ->
        {item, stats} = normalize_value(item, opts, stats)
        {[item | items], stats}
      end)
      |> then(fn {items, stats} -> {Enum.reverse(items), stats} end)
    end
  end

  defp normalize_value(value, opts, stats) do
    value
    |> inspect()
    |> bound_value(opts[:max_value_size], stats)
  end

  defp bound_value(value, max_value_size, stats) when is_binary(value) do
    if byte_size(value) > max_value_size do
      {"[TRUNCATED]", record_truncation(stats)}
    else
      {value, stats}
    end
  end

  defp bound_value(value, _max_value_size, stats), do: {value, stats}

  defp record_redaction(stats, key) do
    %{
      stats
      | redacted_count: stats.redacted_count + 1,
        redacted_keys: MapSet.put(stats.redacted_keys, key)
    }
  end

  defp record_truncation(stats) do
    %{stats | truncated_count: stats.truncated_count + 1}
  end

  defp merge_stats(left, right) do
    %{
      redacted_count: left.redacted_count + right.redacted_count,
      redacted_keys: MapSet.union(left.redacted_keys, right.redacted_keys),
      truncated_count: left.truncated_count + right.truncated_count
    }
  end

  defp redacted_key?(key, redact_keys) do
    key_name = to_string(key)
    Enum.any?(redact_keys, &(to_string(&1) == key_name))
  end
end
