defmodule Animus.Query do
  @moduledoc false

  alias Animus.Event

  defmodule Explanation do
    @moduledoc false

    @enforce_keys [:trace_id, :event_count, :narrative, :suspected_causes]
    defstruct [:trace_id, :event_count, :narrative, :suspected_causes]
  end

  @type causal_node :: %{event: Event.t(), children: [causal_node()]}
  @type explanation :: %Explanation{
          trace_id: term(),
          event_count: non_neg_integer(),
          narrative: [String.t()],
          suspected_causes: [Event.t()]
        }

  @spec timeline([Event.t()]) :: {:ok, [Event.t()]} | {:error, :trace_not_found}
  def timeline([]), do: {:error, :trace_not_found}
  def timeline(events), do: {:ok, events}

  @spec causal_tree([Event.t()]) :: {:ok, [causal_node()]} | {:error, :trace_not_found}
  def causal_tree([]), do: {:error, :trace_not_found}

  def causal_tree(events) do
    by_parent = Enum.group_by(events, & &1.parent_id)
    ids = MapSet.new(events, & &1.id)

    roots =
      events
      |> Enum.reject(&MapSet.member?(ids, &1.parent_id))
      |> Enum.map(&build_node(&1, by_parent))

    {:ok, roots}
  end

  @spec explain(term(), [Event.t()]) :: {:ok, explanation()} | {:error, :trace_not_found}
  def explain(_trace_id, []), do: {:error, :trace_not_found}

  def explain(trace_id, events) do
    explanation = %Explanation{
      trace_id: trace_id,
      event_count: length(events),
      narrative: Enum.map(events, &narrative_line/1),
      suspected_causes: Enum.filter(events, &suspected_cause?/1)
    }

    {:ok, explanation}
  end

  defp build_node(event, by_parent) do
    children =
      by_parent
      |> Map.get(event.id, [])
      |> Enum.map(&build_node(&1, by_parent))

    %{event: event, children: children}
  end

  defp narrative_line(%Event{event_type: :trace_started, data: %{name: name}}) do
    "Trace #{name} started"
  end

  defp narrative_line(%Event{event_type: :trace_finished, data: %{name: name}}) do
    "Trace #{name} finished"
  end

  defp narrative_line(%Event{event_type: :trace_failed, data: %{name: name, error: error}}) do
    "Trace #{name} failed: #{error}"
  end

  defp narrative_line(%Event{event_type: event_type}) do
    event_type
    |> to_string()
    |> String.replace("_", " ")
    |> sentence_case()
  end

  defp suspected_cause?(%Event{severity: severity})
       when severity in [:error, :warning, "error", "warning"] do
    true
  end

  defp suspected_cause?(%Event{event_type: event_type})
       when event_type in [:trace_started, :trace_finished, :trace_failed] do
    false
  end

  defp suspected_cause?(%Event{event_type: event_type}) do
    event_type
    |> to_string()
    |> String.contains?(["failed", "failure", "timeout", "exhausted", "down"])
  end

  defp sentence_case(<<first::binary-size(1), rest::binary>>) do
    String.upcase(first) <> rest
  end

  defp sentence_case(""), do: ""
end
