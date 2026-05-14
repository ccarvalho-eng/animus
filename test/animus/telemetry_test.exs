defmodule Animus.TelemetryTest do
  use ExUnit.Case

  setup do
    Animus.EventStore.clear()
    handler_id = {:animus_test, self(), System.unique_integer([:positive])}

    on_exit(fn ->
      Animus.detach_telemetry(handler_id)
    end)

    {:ok, handler_id: handler_id}
  end

  test "records normalized telemetry events", %{handler_id: handler_id} do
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
               event_type: :telemetry_event,
               source: :telemetry,
               trace_id: "telemetry-trace",
               data: %{
                 event_name: "phoenix.endpoint.stop",
                 measurements: %{duration: 12},
                 metadata: %{route: "/payments", conn: ":not_serialized"}
               }
             }
           ] = Animus.events("telemetry-trace")
  end

  test "uses telemetry metadata trace ids when present", %{handler_id: handler_id} do
    assert :ok = Animus.attach_telemetry(handler_id, [[:oban, :job, :exception]])

    :telemetry.execute(
      [:oban, :job, :exception],
      %{duration: 20},
      %{trace_id: "metadata-trace", reason: :timeout}
    )

    assert [%{trace_id: "metadata-trace"}] = Animus.events("metadata-trace")
  end
end
