# Concepts

Animus is operational memory for Elixir/OTP systems. It records selected runtime
facts and connects them into a causal memory sequence that can be queried after
an incident.

It complements logs, metrics, traces, and dashboards. Those tools show signals.
Animus focuses on the connective tissue: which process was involved, what trace
it belonged to, what happened before failure, and which actor or dependency
propagated the problem.

## Memory

A memory is one operational fact:

- a domain event
- a telemetry event
- a process exit
- a mailbox pressure warning
- a trace boundary

Examples:

```elixir
Animus.record(:payment_started, %{amount: 42})
Animus.record(:stripe_timeout, %{service: "stripe"}, severity: :error)
```

Animus also records memories automatically from supported telemetry adapters:

```elixir
Animus.attach_adapters([:phoenix, :ecto, :oban])
```

Memories carry:

- `trace_id`
- `parent_id`
- `causation_id`
- `pid`
- `node`
- `memory_type`
- `source`
- `severity`
- payload data

## Memory Sequence

A memory sequence is the ordered operational story for a trace.

```elixir
{:ok, timeline} = Animus.timeline(trace_id)
```

Example sequence:

```text
HTTP request started
Payment worker started
Mailbox warning
Stripe timeout
Request failed
Process exited
```

This gives engineers a reconstruction path without manually stitching together
logs, metrics, and spans.

## Causality

Animus connects memories with parent and causation links. A trace can also cross
process boundaries by capturing and restoring context:

```elixir
context = Animus.current_context()

Task.start(fn ->
  Animus.with_context(context, fn ->
    Animus.record(:worker_started)
  end)
end)
```

Without context, memories become isolated facts. With context, Animus can build
timelines, causal trees, explanations, crash inspections, and bleeding effects.

## Crash Inspection

Crash inspection focuses on the failure point and the suspicious memories that
preceded it.

```elixir
{:ok, inspection} = Animus.inspect_crash(trace_id)
```

It returns:

- the crash memory
- preceding memories
- suspected causes
- a deterministic story

Example:

```text
Failure point: Process exited.
Suspected causes before the failure: Mailbox warning, Stripe timeout.
```

## Bleeding Effect

The bleeding effect is what remains after leaving the Animus.

The incident has ended.
The memory has not.
What the system lived through becomes what the engineer can know.

```elixir
{:ok, effect} = Animus.bleeding_effect(trace_id)
```

It returns deterministic stats and patterns:

- memory count
- duration
- severity counts
- source counts
- memory type counts
- suspected causes
- crash memory
- detected patterns
- story

Pattern examples:

- `:mailbox_pressure_before_crash`
- `:external_timeout_before_crash`
- `:retry_exhaustion`
- `:process_crash`
- `:telemetry_error`
- `:missing_context`

## Investigation Mode

Animus can be installed with instrumentation ready and capture paused:

```elixir
config :animus, enabled: false
```

During an incident:

```elixir
Animus.enable()
```

After the investigation:

```elixir
Animus.disable()
```

## What Animus Is Not

Animus is not:

- a logging platform
- a metrics dashboard
- a generic APM clone
- a replacement for OpenTelemetry
- a live VM observer
- a full BEAM message tracer

Animus keeps the forensic memory that helps explain why an OTP incident unfolded
the way it did.
