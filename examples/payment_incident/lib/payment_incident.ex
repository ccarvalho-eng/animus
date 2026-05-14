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
        {:ok, _mailbox_ref} = Animus.watch_mailbox(worker, threshold: 2, interval_ms: 10)

        send(worker, {:retry_signal, 1})
        send(worker, {:retry_signal, 2})
        assert_memory(:mailbox_warning, "payment-incident")
        send(worker, {:charge, %{amount: 42}})
        assert_worker_exit(worker)
        assert_memory(:process_exited, "payment-incident")

        {:ok, _memory} =
          Animus.record(:request_failed, %{reason: "stripe timeout"}, severity: :error)

        :failed
      end)

    Animus.detach_telemetry(handler_id)
    {:ok, explanation} = Animus.explain("payment-incident")
    {:ok, crash_inspection} = Animus.inspect_crash("payment-incident")
    {:ok, bleeding_effect} = Animus.bleeding_effect("payment-incident")
    {:ok, timeline} = Animus.timeline("payment-incident")

    {:ok,
     %{
       result: result,
       explanation: explanation,
       crash_inspection: crash_inspection,
       bleeding_effect: bleeding_effect,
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

  defp assert_memory(memory_type, trace_id) do
    deadline = System.monotonic_time(:millisecond) + 1_000
    assert_memory_until(memory_type, trace_id, deadline)
  end

  defp assert_memory_until(memory_type, trace_id, deadline) do
    if Enum.any?(Animus.memories_by_type(memory_type), &(&1.trace_id == trace_id)) do
      :ok
    else
      if System.monotonic_time(:millisecond) >= deadline do
        raise "expected #{memory_type} memory"
      else
        Process.sleep(10)
        assert_memory_until(memory_type, trace_id, deadline)
      end
    end
  end
end
