defmodule PostgresMemory do
  @moduledoc """
  Host-repo persistence smoke scenario for Animus.
  """

  @spec run() :: {:ok, map()}
  def run do
    Animus.enable()
    Animus.Memories.clear()

    {:ok, result} =
      Animus.trace("postgres_memory", [trace_id: "postgres-memory"], fn ->
        {:ok, _memory} = Animus.record(:payment_started, %{amount: 42})
        {:ok, _memory} = Animus.record(:payment_failed, %{reason: "timeout"}, severity: :error)

        :failed
      end)

    {:ok, timeline} = Animus.timeline("postgres-memory")
    {:ok, explanation} = Animus.explain("postgres-memory")

    {:ok, %{result: result, timeline: timeline, explanation: explanation}}
  end
end
