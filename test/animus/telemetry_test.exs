defmodule Animus.TelemetryTest do
  use ExUnit.Case

  setup do
    Animus.Memories.clear()
    handler_id = {:animus_test, self(), System.unique_integer([:positive])}

    on_exit(fn ->
      Animus.detach_telemetry(handler_id)
    end)

    {:ok, handler_id: handler_id}
  end

  test "records normalized telemetry memories", %{handler_id: handler_id} do
    assert :ok =
             Animus.attach_telemetry(handler_id, [[:phoenix, :endpoint, :stop]],
               trace_id: "telemetry-trace"
             )

    :telemetry.execute(
      [:phoenix, :endpoint, :stop],
      %{duration: 12},
      %{route: "/payments", conn: :not_serialized}
    )

    assert [
             %{
               memory_type: :telemetry_memory,
               source: :telemetry,
               trace_id: "telemetry-trace",
               data: %{
                 event_name: "phoenix.endpoint.stop",
                 measurements: %{duration: 12},
                 metadata: %{route: "/payments", conn: ":not_serialized"}
               }
             }
           ] = Animus.memories("telemetry-trace")
  end

  test "uses telemetry metadata trace ids when present", %{handler_id: handler_id} do
    assert :ok = Animus.attach_telemetry(handler_id, [[:oban, :job, :exception]])

    :telemetry.execute(
      [:oban, :job, :exception],
      %{duration: 20},
      %{trace_id: "metadata-trace", reason: :timeout}
    )

    assert [%{trace_id: "metadata-trace"}] = Animus.memories("metadata-trace")
  end

  test "keeps custom telemetry handlers alive when capture is disabled", %{handler_id: handler_id} do
    assert :ok = Animus.attach_telemetry(handler_id, [[:my_app, :custom, :event]])

    Animus.disable()

    on_exit(fn ->
      Animus.enable()
    end)

    :telemetry.execute(
      [:my_app, :custom, :event],
      %{duration: 12},
      %{trace_id: "disabled-telemetry-trace"}
    )

    assert [] = Animus.memories("disabled-telemetry-trace")

    Animus.enable()

    :telemetry.execute(
      [:my_app, :custom, :event],
      %{duration: 13},
      %{trace_id: "enabled-telemetry-trace"}
    )

    assert [%{trace_id: "enabled-telemetry-trace"}] = Animus.memories("enabled-telemetry-trace")
  end

  test "emits telemetry when capture is disabled" do
    attach_animus_events([[:animus, :memory, :dropped]])

    Animus.disable()

    on_exit(fn ->
      Animus.enable()
    end)

    assert {:ok, nil} = Animus.record(:payment_started, %{amount: 42}, source: :domain)

    assert_receive {:animus_event, [:animus, :memory, :dropped], %{count: 1},
                    %{reason: :disabled, memory_type: :payment_started, source: :domain}}
  end

  test "emits telemetry when the memory sink fails" do
    attach_animus_events([[:animus, :memory, :sink_failed]])

    previous_repo = Application.get_env(:animus, :repo)
    Application.put_env(:animus, :repo, Animus.TelemetryTest.FailingRepo)

    on_exit(fn ->
      restore_env(:repo, previous_repo)
    end)

    assert {:error, {:memory_sink_failed, :down}} =
             Animus.record(:payment_started, %{amount: 42}, trace_id: "sink-failed-trace")

    assert_receive {:animus_event, [:animus, :memory, :sink_failed], %{count: 1},
                    %{
                      memory_type: :payment_started,
                      source: :domain,
                      trace_id: "sink-failed-trace",
                      reason: :down
                    }}
  end

  test "records semantic memories from phoenix telemetry adapters" do
    assert :ok = Animus.attach_adapters([:phoenix])

    on_exit(fn ->
      Animus.detach_adapters([:phoenix])
    end)

    :telemetry.execute(
      [:phoenix, :endpoint, :start],
      %{system_time: 1},
      %{trace_id: "phoenix-trace", method: "POST", request_path: "/payments"}
    )

    :telemetry.execute(
      [:phoenix, :endpoint, :exception],
      %{duration: 12},
      %{trace_id: "phoenix-trace", kind: :error, reason: :timeout}
    )

    assert [
             %{memory_type: :http_request_started, severity: :info},
             %{memory_type: :http_request_failed, severity: :error}
           ] = Animus.memories("phoenix-trace")
  end

  test "samples automatic adapter memories" do
    attach_animus_events([[:animus, :adapter, :sampled_out]])

    assert :ok = Animus.attach_adapters(phoenix: [sample_rate: 0.0])

    on_exit(fn ->
      Animus.detach_adapters([:phoenix])
    end)

    :telemetry.execute(
      [:phoenix, :endpoint, :start],
      %{system_time: 1},
      %{trace_id: "sampled-trace", method: "POST", request_path: "/payments"}
    )

    assert [] = Animus.memories("sampled-trace")

    assert_receive {:animus_event, [:animus, :adapter, :sampled_out], %{count: 1},
                    %{
                      adapter: :phoenix,
                      event_name: "phoenix.endpoint.start",
                      memory_type: :http_request_started
                    }}
  end

  test "rejects invalid adapter capture options" do
    assert {:error, {:invalid_option, :sample_rate}} =
             Animus.attach_adapters(phoenix: [sample_rate: 1.5])

    assert {:error, {:invalid_option, :redact_keys}} =
             Animus.attach_adapters(phoenix: [redact_keys: :password])

    assert {:error, {:invalid_option, :max_value_size}} =
             Animus.attach_adapters(phoenix: [max_value_size: 0])

    assert {:error, {:invalid_option, :opts}} =
             Animus.attach_adapters(phoenix: %{sample_rate: 1.0})

    assert {:error, {:invalid_option, :opts}} =
             Animus.attach_adapters(phoenix: [:sample_rate])

    assert {:error, {:invalid_option, :opts}} =
             Animus.attach_adapters(phoenix: [{123, true}])

    assert {:error, {:invalid_option, :unknown}} =
             Animus.attach_adapters(phoenix: [unknown: true])
  end

  test "redacts configured metadata keys from adapter memories" do
    assert :ok = Animus.attach_adapters(phoenix: [redact_keys: [:authorization, :password]])

    on_exit(fn ->
      Animus.detach_adapters([:phoenix])
    end)

    :telemetry.execute(
      [:phoenix, :endpoint, :start],
      %{system_time: 1},
      %{
        trace_id: "redacted-trace",
        authorization: "Bearer secret",
        password: "secret",
        request_path: "/payments"
      }
    )

    assert [
             %{
               data: %{
                 metadata: %{
                   authorization: "[REDACTED]",
                   password: "[REDACTED]",
                   request_path: "/payments"
                 }
               }
             }
           ] = Animus.memories("redacted-trace")
  end

  test "redacts default and nested adapter payload secrets" do
    attach_animus_events([
      [:animus, :adapter, :payload_redacted],
      [:animus, :adapter, :payload_truncated]
    ])

    assert :ok = Animus.attach_adapters(phoenix: [redact_keys: [:card_number], max_value_size: 8])

    on_exit(fn ->
      Animus.detach_adapters([:phoenix])
    end)

    :telemetry.execute(
      [:phoenix, :endpoint, :start],
      %{system_time: 1},
      %{
        trace_id: "nested-redacted-trace",
        authorization: "Bearer secret",
        params: %{
          password: "secret",
          card_number: "4111111111111111",
          note: "longer than eight"
        },
        attempts: [
          %{token: "token-secret", status: :failed}
        ]
      }
    )

    assert [
             %{
               data: %{
                 metadata: %{
                   authorization: "[REDACTED]",
                   params: %{
                     password: "[REDACTED]",
                     card_number: "[REDACTED]",
                     note: "[TRUNCATED]"
                   },
                   attempts: [
                     %{token: "[REDACTED]", status: ":failed"}
                   ]
                 }
               }
             }
           ] = Animus.memories("nested-redacted-trace")

    assert_receive {:animus_event, [:animus, :adapter, :payload_redacted], %{count: 4},
                    %{
                      adapter: :phoenix,
                      event_name: "phoenix.endpoint.start",
                      memory_type: :http_request_started,
                      keys: [:authorization, :card_number, :password, :token]
                    }}

    assert_receive {:animus_event, [:animus, :adapter, :payload_truncated], %{count: 2},
                    %{
                      adapter: :phoenix,
                      event_name: "phoenix.endpoint.start",
                      memory_type: :http_request_started
                    }}
  end

  test "drops oversized adapter payload values" do
    assert :ok = Animus.attach_adapters(phoenix: [max_value_size: 4])

    on_exit(fn ->
      Animus.detach_adapters([:phoenix])
    end)

    :telemetry.execute(
      [:phoenix, :endpoint, :start],
      %{system_time: 1},
      %{trace_id: "bounded-trace", request_path: "/very-long-path"}
    )

    assert [
             %{data: %{metadata: %{request_path: "[TRUNCATED]"}}}
           ] = Animus.memories("bounded-trace")
  end

  test "records semantic memories from oban telemetry adapters" do
    assert :ok = Animus.attach_adapters([:oban])

    on_exit(fn ->
      Animus.detach_adapters([:oban])
    end)

    :telemetry.execute(
      [:oban, :job, :exception],
      %{duration: 20},
      %{trace_id: "oban-trace", worker: "PaymentWorker", attempt: 3}
    )

    assert [
             %{
               memory_type: :oban_job_failed,
               source: :telemetry,
               severity: :error,
               trace_id: "oban-trace",
               data: %{adapter: :oban, event_name: "oban.job.exception"}
             }
           ] = Animus.memories("oban-trace")
  end

  test "derives ecto telemetry prefixes from configured repos" do
    previous_ecto_repos = Application.get_env(:animus, :ecto_repos)
    Application.put_env(:animus, :ecto_repos, [Animus.TelemetryTest.Repo])

    on_exit(fn ->
      restore_env(:ecto_repos, previous_ecto_repos)
      Animus.detach_adapters([:ecto])
    end)

    assert :ok = Animus.attach_adapters([:ecto])

    :telemetry.execute(
      [:animus, :test_repo, :query],
      %{query_time: 10},
      %{trace_id: "ecto-trace", query: "select 1", result: {:error, :timeout}}
    )

    assert [
             %{
               memory_type: :db_query,
               severity: :error,
               trace_id: "ecto-trace"
             }
           ] = Animus.memories("ecto-trace")
  end

  defp restore_env(key, nil), do: Application.delete_env(:animus, key)
  defp restore_env(key, value), do: Application.put_env(:animus, key, value)

  defp attach_animus_events(events) do
    test = self()
    handler_id = {:animus_internal_telemetry_test, self(), System.unique_integer([:positive])}

    :ok =
      :telemetry.attach_many(
        handler_id,
        events,
        &__MODULE__.handle_animus_event/4,
        test
      )

    on_exit(fn ->
      :telemetry.detach(handler_id)
    end)
  end

  defmodule Repo do
    def config do
      [telemetry_prefix: [:animus, :test_repo]]
    end
  end

  defmodule FailingRepo do
    def insert(_changeset, _opts), do: {:error, :down}
  end

  def handle_animus_event(event_name, measurements, metadata, test) do
    send(test, {:animus_event, event_name, measurements, metadata})
  end
end
