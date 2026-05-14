defmodule Animus.Query do
  @moduledoc false

  alias Animus.Memory

  defmodule Explanation do
    @moduledoc false

    @enforce_keys [:trace_id, :memory_count, :narrative, :suspected_causes]
    defstruct [:trace_id, :memory_count, :narrative, :suspected_causes]
  end

  @type causal_node :: %{memory: Memory.t(), children: [causal_node()]}
  @type explanation :: %Explanation{
          trace_id: term(),
          memory_count: non_neg_integer(),
          narrative: [String.t()],
          suspected_causes: [Memory.t()]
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

  defp build_node(memory, by_parent) do
    children =
      by_parent
      |> Map.get(memory.id, [])
      |> Enum.map(&build_node(&1, by_parent))

    %{memory: memory, children: children}
  end

  defp narrative_line(%Memory{memory_type: :trace_started, data: %{name: name}}) do
    "Trace #{name} started"
  end

  defp narrative_line(%Memory{memory_type: :trace_finished, data: %{name: name}}) do
    "Trace #{name} finished"
  end

  defp narrative_line(%Memory{memory_type: :trace_failed, data: %{name: name, error: error}}) do
    "Trace #{name} failed: #{error}"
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
       when memory_type in [:trace_started, :trace_finished, :trace_failed] do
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
end
