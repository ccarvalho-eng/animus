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

  defmodule Repo do
    def config do
      [telemetry_prefix: [:animus, :test_repo]]
    end
  end
end
