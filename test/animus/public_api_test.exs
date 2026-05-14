defmodule Animus.PublicApiTest do
  use ExUnit.Case

  setup do
    Animus.Memories.clear()
    :ok
  end

  test "records a domain memory with generated runtime context" do
    assert {:ok, memory} = Animus.record(:payment_started, %{amount: 42})

    assert memory.id
    assert memory.trace_id
    assert memory.memory_type == :payment_started
    assert memory.source == :domain
    assert memory.data == %{amount: 42}
    assert memory.pid == self()
    assert memory.node == node()

    assert [^memory] = Animus.memories(memory.trace_id)
  end

  test "standalone records do not leak context into later standalone records" do
    assert {:ok, first} = Animus.record(:first_memory)
    assert {:ok, second} = Animus.record(:second_memory)

    refute first.trace_id == second.trace_id
    refute second.parent_id == first.id
  end

  test "links memories recorded inside a trace" do
    assert {:ok, result} =
             Animus.trace("payment_flow", fn ->
               {:ok, first} = Animus.record(:payment_started)
               {:ok, second} = Animus.record(:stripe_timeout, %{attempt: 1})

               {first, second}
             end)

    {first, second} = result

    assert first.trace_id == second.trace_id
    assert second.parent_id == first.id

    assert [
             %{memory_type: :trace_started},
             %{memory_type: :payment_started},
             %{memory_type: :stripe_timeout},
             %{memory_type: :trace_finished}
           ] = Animus.memories(first.trace_id)
  end

  test "restores the previous context after a trace exits" do
    assert {:ok, outer} =
             Animus.trace("outer", fn ->
               {:ok, memory} = Animus.record(:outer_memory)

               assert {:ok, :inner_result} =
                        Animus.trace("inner", fn ->
                          {:ok, inner} = Animus.record(:inner_memory)
                          refute inner.trace_id == memory.trace_id
                          :inner_result
                        end)

               {:ok, after_inner} = Animus.record(:after_inner)
               assert after_inner.trace_id == memory.trace_id

               memory
             end)

    assert [%{memory_type: :trace_started}, %{memory_type: :outer_memory}, _, _] =
             Animus.memories(outer.trace_id)
  end

  test "records a failed trace before reraising" do
    assert_raise RuntimeError, "stripe unavailable", fn ->
      Animus.trace("payment_flow", fn ->
        raise "stripe unavailable"
      end)
    end

    assert [%{trace_id: trace_id}] = Animus.memories_by_type(:trace_failed)

    assert [
             %{memory_type: :trace_started},
             %{memory_type: :trace_failed}
           ] = Animus.memories(trace_id)
  end

  test "runs traced work when the memory sink is unavailable" do
    previous_repo = Application.get_env(:animus, :repo)
    Application.put_env(:animus, :repo, Animus.PublicApiTest.FailingRepo)

    on_exit(fn ->
      restore_env(:repo, previous_repo)
    end)

    assert {:ok, :charged} =
             Animus.trace("payment_flow", [trace_id: "sink-down-trace"], fn ->
               assert {:error, {:memory_sink_failed, :down}} = Animus.record(:payment_started)

               :charged
             end)
  end

  test "preserves user exceptions when the memory sink is unavailable" do
    previous_repo = Application.get_env(:animus, :repo)
    Application.put_env(:animus, :repo, Animus.PublicApiTest.FailingRepo)

    on_exit(fn ->
      restore_env(:repo, previous_repo)
    end)

    assert_raise RuntimeError, "stripe unavailable", fn ->
      Animus.trace("payment_flow", [trace_id: "sink-down-failure-trace"], fn ->
        raise "stripe unavailable"
      end)
    end
  end

  test "rejects non-map payloads" do
    assert {:error, {:invalid_data, :not_a_map}} = Animus.record(:payment_started, :invalid)
  end

  defp restore_env(key, nil), do: Application.delete_env(:animus, key)
  defp restore_env(key, value), do: Application.put_env(:animus, key, value)

  defmodule FailingRepo do
    def insert(_changeset, _opts), do: {:error, :down}
  end
end
