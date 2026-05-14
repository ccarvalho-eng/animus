defmodule Animus.QueryTest do
  use ExUnit.Case

  setup do
    Animus.Memories.clear()
    :ok
  end

  test "returns a timeline for a trace" do
    assert {:ok, payment} =
             Animus.trace("payment_flow", fn ->
               {:ok, memory} = Animus.record(:payment_started)
               memory
             end)

    assert {:ok, memories} = Animus.timeline(payment.trace_id)

    assert [
             %{memory_type: :trace_started},
             ^payment,
             %{memory_type: :trace_finished}
           ] = memories
  end

  test "returns not found for missing timelines" do
    assert {:error, :trace_not_found} = Animus.timeline("missing")
    assert {:error, :trace_not_found} = Animus.explain("missing")
    assert {:error, :trace_not_found} = Animus.causal_tree("missing")
    assert {:error, :trace_not_found} = Animus.inspect_crash("missing")
  end

  test "builds a causal tree from parent links" do
    assert {:ok, payment} =
             Animus.trace("payment_flow", fn ->
               {:ok, payment} = Animus.record(:payment_started)
               {:ok, timeout} = Animus.record(:stripe_timeout)

               {payment, timeout}
             end)

    {payment_memory, timeout_memory} = payment

    assert {:ok, [root]} = Animus.causal_tree(payment_memory.trace_id)
    assert root.memory.memory_type == :trace_started

    assert [%{memory: ^payment_memory, children: [%{memory: ^timeout_memory}]}] = root.children
  end

  test "explains a trace with narrative and suspected causes" do
    assert_raise RuntimeError, "stripe unavailable", fn ->
      Animus.trace("payment_flow", fn ->
        {:ok, _memory} = Animus.record(:payment_started)
        {:ok, _memory} = Animus.record(:stripe_timeout, %{service: "stripe"}, severity: :error)

        raise "stripe unavailable"
      end)
    end

    assert [%{trace_id: trace_id}] = Animus.memories_by_type(:trace_failed)

    assert {:ok, explanation} = Animus.explain(trace_id)

    assert explanation.trace_id == trace_id
    assert explanation.memory_count == 4

    assert explanation.narrative == [
             "Trace payment_flow started",
             "Payment started",
             "Stripe timeout",
             "Trace payment_flow failed: stripe unavailable"
           ]

    assert [%{memory_type: :stripe_timeout, severity: :error}] = explanation.suspected_causes
  end

  test "inspects a crash with the failure memory and preceding causes" do
    assert_raise RuntimeError, "stripe unavailable", fn ->
      Animus.trace("payment_flow", fn ->
        {:ok, _memory} = Animus.record(:payment_started)
        {:ok, _memory} = Animus.record(:stripe_timeout, %{service: "stripe"}, severity: :error)

        {:ok, _memory} =
          Animus.record(:retry_budget_exhausted, %{attempts: 3}, severity: :warning)

        raise "stripe unavailable"
      end)
    end

    assert [%{trace_id: trace_id}] = Animus.memories_by_type(:trace_failed)

    assert {:ok, inspection} = Animus.inspect_crash(trace_id)

    assert inspection.trace_id == trace_id
    assert inspection.crash.memory_type == :trace_failed

    assert Enum.map(inspection.preceding_memories, & &1.memory_type) == [
             :trace_started,
             :payment_started,
             :stripe_timeout,
             :retry_budget_exhausted
           ]

    assert Enum.map(inspection.suspected_causes, & &1.memory_type) == [
             :stripe_timeout,
             :retry_budget_exhausted
           ]

    assert inspection.narrative == [
             "Payment started",
             "Stripe timeout",
             "Retry budget exhausted",
             "Trace payment_flow failed: stripe unavailable"
           ]

    assert inspection.story ==
             "Failure point: Trace payment_flow failed: stripe unavailable. Suspected causes before the failure: Stripe timeout, Retry budget exhausted."
  end

  test "returns a structured error when a trace has no crash" do
    assert {:ok, memory} = Animus.record(:payment_started, %{}, trace_id: "healthy-trace")

    assert [^memory] = Animus.memories("healthy-trace")
    assert {:error, :crash_not_found} = Animus.inspect_crash("healthy-trace")
  end

  test "does not treat failed domain memories as the crash point" do
    assert {:ok, _memory} =
             Animus.record(:request_failed, %{},
               trace_id: "failed-domain-trace",
               severity: :error
             )

    assert {:error, :crash_not_found} = Animus.inspect_crash("failed-domain-trace")
  end

  test "builds crash stories from persisted string memories" do
    assert :ok =
             insert_memory(%{
               id: "persisted-start",
               timestamp: ~U[2026-05-14 13:00:00Z],
               trace_id: "persisted-trace",
               memory_type: "trace_started",
               source: "domain",
               data: %{"name" => "payment_flow"}
             })

    assert :ok =
             insert_memory(%{
               id: "persisted-timeout",
               timestamp: ~U[2026-05-14 13:00:01Z],
               trace_id: "persisted-trace",
               parent_id: "persisted-start",
               memory_type: "stripe_timeout",
               source: "domain",
               severity: "error",
               data: %{"service" => "stripe"}
             })

    assert :ok =
             insert_memory(%{
               id: "persisted-failed",
               timestamp: ~U[2026-05-14 13:00:02Z],
               trace_id: "persisted-trace",
               parent_id: "persisted-timeout",
               memory_type: "trace_failed",
               source: "domain",
               data: %{"name" => "payment_flow", "error" => "stripe unavailable"}
             })

    assert {:ok, inspection} = Animus.inspect_crash("persisted-trace")

    assert inspection.narrative == [
             "Stripe timeout",
             "Trace payment_flow failed: stripe unavailable"
           ]

    assert inspection.story ==
             "Failure point: Trace payment_flow failed: stripe unavailable. Suspected cause before the failure: Stripe timeout."
  end

  defp insert_memory(attrs) do
    attrs
    |> Map.put_new(:data, %{})
    |> Animus.Memory.new()
    |> case do
      {:ok, memory} -> Animus.Memories.insert(memory)
      error -> error
    end
  end
end
