defmodule PaymentIncident.PaymentWorker do
  @moduledoc false

  @spec start(keyword()) :: {:ok, pid()}
  def start(opts) do
    parent = Keyword.fetch!(opts, :parent)
    animus_context = Keyword.fetch!(opts, :animus_context)
    pid = spawn(fn -> loop(parent, animus_context) end)

    {:ok, pid}
  end

  defp loop(parent, animus_context) do
    receive do
      {:charge, payment} ->
        Animus.with_context(animus_context, fn ->
          {:ok, _memory} = Animus.record(:payment_worker_started, payment)

          :telemetry.execute(
            [:oban, :job, :exception],
            %{duration: 3_000},
            %{
              trace_id: "payment-incident",
              worker: __MODULE__,
              attempt: 3,
              reason: :stripe_timeout
            }
          )

          {:ok, _memory} =
            Animus.record(:stripe_timeout, %{service: "stripe", operation: "charge"},
              severity: :error
            )
        end)

        send(parent, :worker_failed)
        exit(:stripe_timeout)
    end
  end
end
