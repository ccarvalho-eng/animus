defmodule PaymentIncidentSmokeTest do
  use ExUnit.Case

  test "reconstructs a payment incident with Animus" do
    assert {:ok, report} = PaymentIncident.run()

    assert report.result == :failed

    memory_types = Enum.map(report.timeline, & &1.memory_type)

    assert :trace_started in memory_types
    assert :http_request_started in memory_types
    assert :process_watch_started in memory_types
    assert :mailbox_watch_started in memory_types
    assert :mailbox_warning in memory_types
    assert :payment_worker_started in memory_types
    assert :telemetry_memory in memory_types
    assert :stripe_timeout in memory_types
    assert :request_failed in memory_types
    assert :trace_finished in memory_types

    assert "Stripe timeout" in report.explanation.narrative
    assert "Mailbox warning" in report.explanation.narrative
    assert Enum.any?(report.explanation.suspected_causes, &(&1.memory_type == :stripe_timeout))

    assert report.crash_inspection.crash.memory_type == :process_exited
    assert report.crash_inspection.story =~ "Failure point: Process exited."
    assert report.bleeding_effect.crash.memory_type == :process_exited
    assert report.bleeding_effect.memory_type_counts["mailbox_warning"] == 1
    assert report.bleeding_effect.severity_counts["warning"] >= 1

    assert Enum.any?(
             report.crash_inspection.preceding_memories,
             &(&1.memory_type == :stripe_timeout)
           )

    assert Enum.any?(
             report.crash_inspection.suspected_causes,
             &(&1.memory_type == :mailbox_warning)
           )

    assert Enum.any?(
             report.crash_inspection.suspected_causes,
             &(&1.memory_type == :stripe_timeout)
           )

    assert :mailbox_pressure_before_crash in Enum.map(report.bleeding_effect.patterns, & &1.type)
    assert :external_timeout_before_crash in Enum.map(report.bleeding_effect.patterns, & &1.type)
    assert :process_crash in Enum.map(report.bleeding_effect.patterns, & &1.type)
  end

  test "can pause and resume Animus during investigation" do
    Animus.Memories.clear()

    assert :ok = Animus.disable()
    assert {:ok, nil} = Animus.record(:ignored_memory)
    assert [] = Animus.memories_by_type(:ignored_memory)

    assert :ok = Animus.enable()
    assert {:ok, memory} = Animus.record(:captured_memory)
    assert [^memory] = Animus.memories_by_type(:captured_memory)
  end
end
