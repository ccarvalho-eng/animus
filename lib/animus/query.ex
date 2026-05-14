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

  defmodule BleedingEffect do
    @moduledoc false

    @enforce_keys [
      :trace_id,
      :memory_count,
      :started_at,
      :ended_at,
      :duration_ms,
      :severity_counts,
      :source_counts,
      :memory_type_counts,
      :suspected_causes,
      :crash,
      :story,
      :patterns
    ]
    defstruct [
      :trace_id,
      :memory_count,
      :started_at,
      :ended_at,
      :duration_ms,
      :severity_counts,
      :source_counts,
      :memory_type_counts,
      :suspected_causes,
      :crash,
      :story,
      :patterns
    ]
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
  @type pattern :: %{type: atom(), evidence: [Memory.t()]}
  @type bleeding_effect :: %BleedingEffect{
          trace_id: term(),
          memory_count: non_neg_integer(),
          started_at: DateTime.t(),
          ended_at: DateTime.t(),
          duration_ms: non_neg_integer(),
          severity_counts: %{String.t() => non_neg_integer()},
          source_counts: %{String.t() => non_neg_integer()},
          memory_type_counts: %{String.t() => non_neg_integer()},
          suspected_causes: [Memory.t()],
          crash: Memory.t() | nil,
          story: String.t(),
          patterns: [pattern()]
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

  @spec bleeding_effect(term(), [Memory.t()]) ::
          {:ok, bleeding_effect()} | {:error, :trace_not_found}
  def bleeding_effect(_trace_id, []), do: {:error, :trace_not_found}

  def bleeding_effect(trace_id, memories) do
    crash_inspection = inspect_crash(trace_id, memories)
    suspected_causes = bleeding_effect_suspected_causes(memories, crash_inspection)
    crash = bleeding_effect_crash(crash_inspection)

    bleeding_effect = %BleedingEffect{
      trace_id: trace_id,
      memory_count: length(memories),
      started_at: started_at(memories),
      ended_at: ended_at(memories),
      duration_ms: duration_ms(memories),
      severity_counts: count_by(memories, &normalize_count_key(&1.severity, "none")),
      source_counts: count_by(memories, &normalize_count_key(&1.source, "unknown")),
      memory_type_counts: count_by(memories, &normalize_count_key(&1.memory_type, "unknown")),
      suspected_causes: suspected_causes,
      crash: crash,
      story: bleeding_effect_story(crash_inspection),
      patterns: detect_patterns(memories, crash)
    }

    {:ok, bleeding_effect}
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
    |> String.contains?(["crashed", "exception"])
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

  defp bleeding_effect_suspected_causes(_memories, {:ok, crash_inspection}) do
    crash_inspection.suspected_causes
  end

  defp bleeding_effect_suspected_causes(memories, {:error, _reason}) do
    Enum.filter(memories, &suspected_cause?/1)
  end

  defp bleeding_effect_crash({:ok, crash_inspection}), do: crash_inspection.crash
  defp bleeding_effect_crash({:error, _reason}), do: nil

  defp bleeding_effect_story({:ok, crash_inspection}), do: crash_inspection.story

  defp bleeding_effect_story({:error, :crash_not_found}),
    do: "No crash memory was recorded for this trace."

  defp started_at([first | _memories]), do: first.timestamp

  defp ended_at(memories) do
    memories
    |> List.last()
    |> then(& &1.timestamp)
  end

  defp duration_ms(memories) do
    DateTime.diff(ended_at(memories), started_at(memories), :millisecond)
  end

  defp count_by(memories, fun) do
    Enum.reduce(memories, %{}, fn memory, counts ->
      Map.update(counts, fun.(memory), 1, &(&1 + 1))
    end)
  end

  defp normalize_count_key(nil, default), do: default
  defp normalize_count_key(value, _default), do: to_string(value)

  defp detect_patterns(memories, crash) do
    [
      pattern(
        :mailbox_pressure_before_crash,
        before_crash(memories, crash, &memory_type?(&1, "mailbox_warning"))
      ),
      pattern(:external_timeout_before_crash, before_crash(memories, crash, &timeout_memory?/1)),
      pattern(:db_failure_before_crash, before_crash(memories, crash, &db_failure?/1)),
      pattern(:job_failure_before_crash, before_crash(memories, crash, &job_failure?/1)),
      pattern(:retry_exhaustion, Enum.filter(memories, &retry_exhaustion?/1)),
      pattern(:process_crash, Enum.filter(memories, &process_crash?/1)),
      pattern(:telemetry_error, Enum.filter(memories, &telemetry_error?/1)),
      pattern(:missing_context, missing_context_memories(memories))
    ]
    |> Enum.reject(&(&1.evidence == []))
  end

  defp pattern(type, evidence), do: %{type: type, evidence: evidence}

  defp before_crash(_memories, nil, _predicate), do: []

  defp before_crash(memories, crash, predicate) do
    memories
    |> Enum.take_while(&(&1.id != crash.id))
    |> Enum.filter(predicate)
  end

  defp timeout_memory?(%Memory{memory_type: memory_type}) do
    memory_type
    |> to_string()
    |> String.contains?("timeout")
  end

  defp db_failure?(%Memory{memory_type: memory_type, severity: severity}) do
    to_string(memory_type) == "db_query" and error_or_warning?(severity)
  end

  defp job_failure?(%Memory{memory_type: memory_type, severity: severity}) do
    memory_type = to_string(memory_type)

    String.contains?(memory_type, "job") and
      String.contains?(memory_type, ["failed", "exception"]) and
      error_or_warning?(severity)
  end

  defp retry_exhaustion?(%Memory{memory_type: memory_type}) do
    memory_type = to_string(memory_type)

    String.contains?(memory_type, "retry") and String.contains?(memory_type, "exhausted")
  end

  defp process_crash?(memory),
    do: crash_memory?(memory) and memory_type?(memory, "process_exited")

  defp telemetry_error?(%Memory{source: source, severity: severity}) do
    to_string(source) == "telemetry" and error_or_warning?(severity)
  end

  defp error_or_warning?(severity), do: severity in [:error, "error", :warning, "warning"]

  defp missing_context_memories([]), do: []

  defp missing_context_memories([_first | memories]) do
    Enum.filter(memories, &missing_context?/1)
  end

  defp missing_context?(%Memory{parent_id: nil} = memory) do
    not trace_boundary?(memory)
  end

  defp missing_context?(%Memory{}), do: false

  defp memory_type?(%Memory{memory_type: memory_type}, expected),
    do: to_string(memory_type) == expected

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
