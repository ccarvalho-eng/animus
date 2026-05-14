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
  end

  test "builds a causal tree from parent links" do
    assert {:ok, payment} =
             Animus.trace("payment_flow", fn ->
               {:ok, payment} = Animus.record(:payment_started)
               {:ok, timeout} = Animus.record(:stripe_timeout)

               {payment, timeout}
             end)

    {payment_event, timeout_event} = payment

    assert {:ok, [root]} = Animus.causal_tree(payment_event.trace_id)
    assert root.memory.memory_type == :trace_started

    assert [%{memory: ^payment_event, children: [%{memory: ^timeout_event}]}] = root.children
  end

  test "explains a trace with narrative and suspected causes" do
    assert_raise RuntimeError, "stripe unavailable", fn ->
      Animus.trace("payment_flow", fn ->
        {:ok, _event} = Animus.record(:payment_started)
        {:ok, _event} = Animus.record(:stripe_timeout, %{service: "stripe"}, severity: :error)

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
end
