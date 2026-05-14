defmodule Animus.Query do
  @moduledoc false

  alias Animus.Memory

  defmodule Explanation do
    @moduledoc false

    @enforce_keys [:trace_id, :memory_count, :narrative, :suspected_causes]
    defstruct [:trace_id, :memory_count, :narrative, :suspected_causes]
  end

  defmodule CrashInspection do
    @moduledoc false

    @enforce_keys [:trace_id, :crash, :preceding_memories, :suspected_causes, :narrative, :story]
    defstruct [:trace_id, :crash, :preceding_memories, :suspected_causes, :narrative, :story]
  end

  @type causal_node :: %{memory: Memory.t(), children: [causal_node()]}
  @type explanation :: %Explanation{
          trace_id: term(),
          memory_count: non_neg_integer(),
          narrative: [String.t()],
          suspected_causes: [Memory.t()]
        }
  @type crash_inspection :: %CrashInspection{
          trace_id: term(),
          crash: Memory.t(),
          preceding_memories: [Memory.t()],
          suspected_causes: [Memory.t()],
          narrative: [String.t()],
          story: String.t()
        }

  @spec timeline([Memory.t()]) :: {:ok, [Memory.t()]} | {:error, :trace_not_found}
  def timeline([]), do: {:error, :trace_not_found}
  def timeline(memories), do: {:ok, memories}

  @spec causal_tree([Memory.t()]) :: {:ok, [causal_node()]} | {:error, :trace_not_found}
  def causal_tree([]), do: {:error, :trace_not_found}

  def causal_tree(memories) do
    by_parent = Enum.group_by(memories, & &1.parent_id)
    ids = MapSet.new(memories, & &1.id)

    roots =
      memories
      |> Enum.reject(&MapSet.member?(ids, &1.parent_id))
      |> Enum.map(&build_node(&1, by_parent))

    {:ok, roots}
  end

  @spec explain(term(), [Memory.t()]) :: {:ok, explanation()} | {:error, :trace_not_found}
  def explain(_trace_id, []), do: {:error, :trace_not_found}

  def explain(trace_id, memories) do
    explanation = %Explanation{
      trace_id: trace_id,
      memory_count: length(memories),
      narrative: Enum.map(memories, &narrative_line/1),
      suspected_causes: Enum.filter(memories, &suspected_cause?/1)
    }

    {:ok, explanation}
  end

  @spec inspect_crash(term(), [Memory.t()]) ::
          {:ok, crash_inspection()} | {:error, :trace_not_found | :crash_not_found}
  def inspect_crash(_trace_id, []), do: {:error, :trace_not_found}

  def inspect_crash(trace_id, memories) do
    with {:ok, crash, index} <- find_crash(memories) do
      preceding_memories =
        memories
        |> Enum.take(index)
        |> Enum.reject(&trace_boundary?/1)

      suspected_causes = Enum.filter(preceding_memories, &suspected_cause?/1)
      narrative = Enum.map(preceding_memories ++ [crash], &narrative_line/1)

      inspection = %CrashInspection{
        trace_id: trace_id,
        crash: crash,
        preceding_memories: Enum.take(memories, index),
        suspected_causes: suspected_causes,
        narrative: narrative,
        story: crash_story(crash, suspected_causes)
      }

      {:ok, inspection}
    end
  end

  defp build_node(memory, by_parent) do
    children =
      by_parent
      |> Map.get(memory.id, [])
      |> Enum.map(&build_node(&1, by_parent))

    %{memory: memory, children: children}
  end

  defp find_crash(memories) do
    memories
    |> Enum.with_index()
    |> Enum.reverse()
    |> Enum.find(fn {memory, _index} -> crash_memory?(memory) end)
    |> case do
      {memory, index} -> {:ok, memory, index}
      nil -> {:error, :crash_not_found}
    end
  end

  defp crash_memory?(%Memory{memory_type: memory_type, severity: severity})
       when memory_type in [:process_exited, "process_exited"] and severity in [:error, "error"] do
    true
  end

  defp crash_memory?(%Memory{memory_type: memory_type})
       when memory_type in [:trace_failed, "trace_failed"] do
    true
  end

  defp crash_memory?(%Memory{memory_type: memory_type}) do
    memory_type
    |> to_string()
    |> String.contains?(["crashed", "failed", "exception"])
  end

  defp trace_boundary?(%Memory{memory_type: memory_type})
       when memory_type in [:trace_started, :trace_finished, :trace_failed] do
    true
  end

  defp trace_boundary?(%Memory{memory_type: memory_type})
       when memory_type in ["trace_started", "trace_finished", "trace_failed"] do
    true
  end

  defp trace_boundary?(%Memory{}), do: false

  defp crash_story(crash, []),
    do: "Failure point: #{narrative_line(crash)}. No earlier suspected cause was recorded."

  defp crash_story(crash, [cause]) do
    "Failure point: #{narrative_line(crash)}. Suspected cause before the failure: #{narrative_line(cause)}."
  end

  defp crash_story(crash, suspected_causes) do
    causes =
      suspected_causes
      |> Enum.map(&narrative_line/1)
      |> Enum.join(", ")

    "Failure point: #{narrative_line(crash)}. Suspected causes before the failure: #{causes}."
  end

  defp narrative_line(%Memory{memory_type: memory_type, data: data})
       when memory_type in [:trace_started, "trace_started"] do
    "Trace #{data_value(data, :name)} started"
  end

  defp narrative_line(%Memory{memory_type: memory_type, data: data})
       when memory_type in [:trace_finished, "trace_finished"] do
    "Trace #{data_value(data, :name)} finished"
  end

  defp narrative_line(%Memory{memory_type: memory_type, data: data})
       when memory_type in [:trace_failed, "trace_failed"] do
    "Trace #{data_value(data, :name)} failed: #{data_value(data, :error)}"
  end

  defp narrative_line(%Memory{memory_type: memory_type}) do
    memory_type
    |> to_string()
    |> String.replace("_", " ")
    |> sentence_case()
  end

  defp suspected_cause?(%Memory{severity: severity})
       when severity in [:error, :warning, "error", "warning"] do
    true
  end

  defp suspected_cause?(%Memory{memory_type: memory_type})
       when memory_type in [
              :trace_started,
              :trace_finished,
              :trace_failed,
              "trace_started",
              "trace_finished",
              "trace_failed"
            ] do
    false
  end

  defp suspected_cause?(%Memory{memory_type: memory_type}) do
    memory_type
    |> to_string()
    |> String.contains?(["failed", "failure", "timeout", "exhausted", "down"])
  end

  defp sentence_case(<<first::binary-size(1), rest::binary>>) do
    String.upcase(first) <> rest
  end

  defp sentence_case(""), do: ""

  defp data_value(data, key) do
    Map.get(data, key) || Map.get(data, Atom.to_string(key)) || "unknown"
  end
end
