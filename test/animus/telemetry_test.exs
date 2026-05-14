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
end
