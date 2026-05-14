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
    assert {:error, :trace_not_found} = Animus.bleeding_effect("missing")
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

  test "builds a programmatic bleeding effect with stats and patterns" do
    assert :ok =
             insert_memory(%{
               id: "bleeding-effect-start",
               timestamp: ~U[2026-05-14 13:00:00Z],
               trace_id: "bleeding-effect-trace",
               memory_type: :payment_started,
               source: :domain
             })

    assert :ok =
             insert_memory(%{
               id: "bleeding-effect-mailbox",
               timestamp: ~U[2026-05-14 13:00:01Z],
               trace_id: "bleeding-effect-trace",
               parent_id: "bleeding-effect-start",
               memory_type: :mailbox_warning,
               source: :runtime,
               severity: :warning
             })

    assert :ok =
             insert_memory(%{
               id: "bleeding-effect-timeout",
               timestamp: ~U[2026-05-14 13:00:02Z],
               trace_id: "bleeding-effect-trace",
               parent_id: "bleeding-effect-mailbox",
               memory_type: :stripe_timeout,
               source: :domain,
               severity: :error
             })

    assert :ok =
             insert_memory(%{
               id: "bleeding-effect-retry",
               timestamp: ~U[2026-05-14 13:00:03Z],
               trace_id: "bleeding-effect-trace",
               parent_id: "bleeding-effect-timeout",
               memory_type: :retry_budget_exhausted,
               source: :domain,
               severity: :warning
             })

    assert :ok =
             insert_memory(%{
               id: "bleeding-effect-crash",
               timestamp: ~U[2026-05-14 13:00:04Z],
               trace_id: "bleeding-effect-trace",
               parent_id: "bleeding-effect-retry",
               memory_type: :process_exited,
               source: :runtime,
               severity: :error
             })

    assert {:ok, bleeding_effect} = Animus.bleeding_effect("bleeding-effect-trace")

    assert bleeding_effect.trace_id == "bleeding-effect-trace"
    assert bleeding_effect.memory_count == 5
    assert bleeding_effect.started_at == ~U[2026-05-14 13:00:00Z]
    assert bleeding_effect.ended_at == ~U[2026-05-14 13:00:04Z]
    assert bleeding_effect.duration_ms == 4_000

    assert bleeding_effect.severity_counts == %{"error" => 2, "none" => 1, "warning" => 2}
    assert bleeding_effect.source_counts == %{"domain" => 3, "runtime" => 2}

    assert bleeding_effect.memory_type_counts == %{
             "mailbox_warning" => 1,
             "payment_started" => 1,
             "process_exited" => 1,
             "retry_budget_exhausted" => 1,
             "stripe_timeout" => 1
           }

    assert bleeding_effect.crash.memory_type == :process_exited
    assert bleeding_effect.story =~ "Failure point: Process exited."

    assert Enum.map(bleeding_effect.suspected_causes, & &1.memory_type) == [
             :mailbox_warning,
             :stripe_timeout,
             :retry_budget_exhausted
           ]

    assert Enum.map(bleeding_effect.patterns, & &1.type) == [
             :mailbox_pressure_before_crash,
             :external_timeout_before_crash,
             :retry_exhaustion,
             :process_crash
           ]
  end

  test "builds a bleeding effect for traces without a crash" do
    assert {:ok, memory} =
             Animus.record(:payment_started, %{}, trace_id: "bleeding-effect-healthy-trace")

    assert {:ok, bleeding_effect} = Animus.bleeding_effect("bleeding-effect-healthy-trace")

    assert bleeding_effect.trace_id == "bleeding-effect-healthy-trace"
    assert bleeding_effect.memory_count == 1
    assert bleeding_effect.crash == nil
    assert bleeding_effect.story == "No crash memory was recorded for this trace."
    assert bleeding_effect.patterns == []
    assert bleeding_effect.started_at == memory.timestamp
    assert bleeding_effect.ended_at == memory.timestamp
    assert bleeding_effect.duration_ms == 0
  end

  test "detects missing context after a trace has started" do
    assert :ok =
             insert_memory(%{
               id: "context-start",
               timestamp: ~U[2026-05-14 13:00:00Z],
               trace_id: "context-trace",
               memory_type: :trace_started,
               source: :domain,
               data: %{name: "payment_flow"}
             })

    assert :ok =
             insert_memory(%{
               id: "context-loss",
               timestamp: ~U[2026-05-14 13:00:01Z],
               trace_id: "context-trace",
               memory_type: :worker_event,
               source: :domain
             })

    assert {:ok, bleeding_effect} = Animus.bleeding_effect("context-trace")

    assert [%{type: :missing_context, evidence: [%{id: "context-loss"}]}] =
             bleeding_effect.patterns
  end

  test "detects adapter failures before a crash" do
    assert :ok =
             insert_memory(%{
               id: "adapter-db",
               timestamp: ~U[2026-05-14 13:00:00Z],
               trace_id: "adapter-trace",
               memory_type: :db_query,
               source: :telemetry,
               severity: :error
             })

    assert :ok =
             insert_memory(%{
               id: "adapter-job",
               timestamp: ~U[2026-05-14 13:00:01Z],
               trace_id: "adapter-trace",
               parent_id: "adapter-db",
               memory_type: :oban_job_failed,
               source: :telemetry,
               severity: :error
             })

    assert :ok =
             insert_memory(%{
               id: "adapter-crash",
               timestamp: ~U[2026-05-14 13:00:02Z],
               trace_id: "adapter-trace",
               parent_id: "adapter-job",
               memory_type: :process_exited,
               source: :runtime,
               severity: :error
             })

    assert {:ok, bleeding_effect} = Animus.bleeding_effect("adapter-trace")

    assert :db_failure_before_crash in Enum.map(bleeding_effect.patterns, & &1.type)
    assert :job_failure_before_crash in Enum.map(bleeding_effect.patterns, & &1.type)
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
