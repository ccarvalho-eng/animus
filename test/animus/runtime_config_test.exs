defmodule Animus.RuntimeConfigTest do
  use ExUnit.Case

  setup do
    Animus.EventStore.clear()
    Animus.enable()

    on_exit(fn ->
      Animus.enable()
    end)

    :ok
  end

  test "records events while enabled" do
    assert Animus.enabled?()

    assert {:ok, event} = Animus.record(:payment_started)
    assert [^event] = Animus.events(event.trace_id)
  end

  test "pauses event recording while disabled" do
    assert :ok = Animus.disable()
    refute Animus.enabled?()

    assert {:ok, nil} = Animus.record(:payment_started)
    assert [] = Animus.events_by_type(:payment_started)
  end

  test "pauses trace boundary events while disabled" do
    assert :ok = Animus.disable()

    assert {:ok, :result} =
             Animus.trace("payment_flow", fn ->
               {:ok, nil} = Animus.record(:payment_started)
               :result
             end)

    assert [] = Animus.events_by_type(:trace_started)
    assert [] = Animus.events_by_type(:payment_started)
  end

  test "pauses process watchers while disabled" do
    assert :ok = Animus.disable()

    pid =
      spawn(fn ->
        receive do
          :stop -> :ok
        end
      end)

    assert {:ok, nil} = Animus.watch(pid)
    send(pid, :stop)
    Process.sleep(50)

    assert [] = Animus.events_by_type(:process_exited)
  end

  test "can resume recording after being disabled" do
    assert :ok = Animus.disable()
    assert {:ok, nil} = Animus.record(:paused_event)

    assert :ok = Animus.enable()
    assert {:ok, event} = Animus.record(:resumed_event)

    assert [] = Animus.events_by_type(:paused_event)
    assert [^event] = Animus.events_by_type(:resumed_event)
  end
end
