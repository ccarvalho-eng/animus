defmodule Animus.PublicApiTest do
  use ExUnit.Case

  setup do
    Animus.EventStore.clear()
    :ok
  end

  test "records a domain event with generated runtime context" do
    assert {:ok, event} = Animus.record(:payment_started, %{amount: 42})

    assert event.id
    assert event.trace_id
    assert event.event_type == :payment_started
    assert event.source == :domain
    assert event.data == %{amount: 42}
    assert event.pid == self()
    assert event.node == node()

    assert [^event] = Animus.events(event.trace_id)
  end

  test "standalone records do not leak context into later standalone records" do
    assert {:ok, first} = Animus.record(:first_event)
    assert {:ok, second} = Animus.record(:second_event)

    refute first.trace_id == second.trace_id
    refute second.parent_id == first.id
  end

  test "links events recorded inside a trace" do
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
             %{event_type: :trace_started},
             %{event_type: :payment_started},
             %{event_type: :stripe_timeout},
             %{event_type: :trace_finished}
           ] = Animus.events(first.trace_id)
  end

  test "restores the previous context after a trace exits" do
    assert {:ok, outer} =
             Animus.trace("outer", fn ->
               {:ok, event} = Animus.record(:outer_event)

               assert {:ok, :inner_result} =
                        Animus.trace("inner", fn ->
                          {:ok, inner} = Animus.record(:inner_event)
                          refute inner.trace_id == event.trace_id
                          :inner_result
                        end)

               {:ok, after_inner} = Animus.record(:after_inner)
               assert after_inner.trace_id == event.trace_id

               event
             end)

    assert [%{event_type: :trace_started}, %{event_type: :outer_event}, _, _] =
             Animus.events(outer.trace_id)
  end

  test "records a failed trace before reraising" do
    assert_raise RuntimeError, "stripe unavailable", fn ->
      Animus.trace("payment_flow", fn ->
        raise "stripe unavailable"
      end)
    end

    assert [%{trace_id: trace_id}] = Animus.events_by_type(:trace_failed)

    assert [
             %{event_type: :trace_started},
             %{event_type: :trace_failed}
           ] = Animus.events(trace_id)
  end

  test "rejects non-map payloads" do
    assert {:error, {:invalid_data, :not_a_map}} = Animus.record(:payment_started, :invalid)
  end
end
