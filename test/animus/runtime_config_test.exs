defmodule Animus.RuntimeConfigTest do
  use ExUnit.Case

  setup do
    Animus.Memories.clear()
    Animus.enable()

    on_exit(fn ->
      Animus.enable()
    end)

    :ok
  end

  test "records memories while enabled" do
    assert Animus.enabled?()

    assert {:ok, memory} = Animus.record(:payment_started)
    assert [^memory] = Animus.memories(memory.trace_id)
  end

  test "pauses memory recording while disabled" do
    assert :ok = Animus.disable()
    refute Animus.enabled?()

    assert {:ok, nil} = Animus.record(:payment_started)
    assert [] = Animus.memories_by_type(:payment_started)
  end

  test "pauses trace boundary memories while disabled" do
    assert :ok = Animus.disable()

    assert {:ok, :result} =
             Animus.trace("payment_flow", fn ->
               {:ok, nil} = Animus.record(:payment_started)
               :result
             end)

    assert [] = Animus.memories_by_type(:trace_started)
    assert [] = Animus.memories_by_type(:payment_started)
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

    assert [] = Animus.memories_by_type(:process_exited)
  end

  test "pauses mailbox watchers while disabled" do
    assert :ok = Animus.disable()

    pid =
      spawn(fn ->
        receive do
          :release -> :ok
        end
      end)

    assert {:ok, nil} = Animus.watch_mailbox(pid, threshold: 1, interval_ms: 10)
    send(pid, :message)
    send(pid, :release)

    assert [] = Animus.memories_by_type(:mailbox_warning)
  end

  test "can resume recording after being disabled" do
    assert :ok = Animus.disable()
    assert {:ok, nil} = Animus.record(:paused_memory)

    assert :ok = Animus.enable()
    assert {:ok, memory} = Animus.record(:resumed_memory)

    assert [] = Animus.memories_by_type(:paused_memory)
    assert [^memory] = Animus.memories_by_type(:resumed_memory)
  end
end
