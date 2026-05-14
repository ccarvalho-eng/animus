defmodule PaymentIncident do
  @moduledoc """
  End-to-end Animus example that reconstructs a payment failure.
  """

  @spec run() :: {:ok, map()}
  def run do
    Animus.Memories.clear()
    Animus.enable()

    handler_id = {__MODULE__, :telemetry}
    Animus.detach_telemetry(handler_id)

    :ok =
      Animus.attach_telemetry(handler_id, [[:payment_incident, :stripe, :timeout]],
        trace_id: "payment-incident"
      )

    {:ok, result} =
      Animus.trace("payment_flow", [trace_id: "payment-incident"], fn ->
        {:ok, _memory} =
          Animus.record(:http_request_started, %{method: "POST", path: "/payments"})

        {:ok, worker} =
          PaymentIncident.PaymentWorker.start(
            parent: self(),
            animus_context: Animus.current_context()
          )

        {:ok, _watch_ref} = Animus.watch(worker)

        send(worker, {:charge, %{amount: 42}})
        assert_worker_exit(worker)

        {:ok, _memory} =
          Animus.record(:request_failed, %{reason: "stripe timeout"}, severity: :error)

        :failed
      end)

    Animus.detach_telemetry(handler_id)
    {:ok, explanation} = Animus.explain("payment-incident")
    {:ok, crash_inspection} = Animus.inspect_crash("payment-incident")
    {:ok, timeline} = Animus.timeline("payment-incident")

    {:ok,
     %{
       result: result,
       explanation: explanation,
       crash_inspection: crash_inspection,
       timeline: timeline
     }}
  end

  defp assert_worker_exit(worker) do
    ref = Process.monitor(worker)

    receive do
      {:DOWN, ^ref, :process, ^worker, :stripe_timeout} -> :ok
    after
      1_000 -> raise "payment worker did not exit"
    end
  end
end
