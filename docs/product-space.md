# Product Space

Animus should live in its own space: causal operational memory for OTP systems.
If it becomes a logging library, a metrics package, a generic telemetry wrapper,
or a process-monitoring dashboard, it loses the reason to exist.

## Unique Bet

Animus records enough runtime memory to reconstruct an incident as an actor
story:

- which process was involved
- what trace or request it belonged to
- what memory caused the next memory
- what changed immediately before failure
- what supervisor or dependency amplified the failure
- where context was lost

The product is not the raw capture mechanism. The product is the reconstructed
memory sequence.

## What Existing Tools Already Do

Animus should not try to replace:

- logs for human-written messages
- metrics for aggregate health
- tracing for request spans
- dashboards for operational overview
- BEAM observer tools for live VM inspection
- OpenTelemetry for vendor-neutral signal transport

Those tools expose signals. Animus should preserve causality between signals in
the language OTP engineers use during an incident: processes, supervisors,
mailboxes, restarts, jobs, requests, dependencies, and retries.

## What Animus Adds

Animus should focus on the layer that is usually reconstructed manually after a
production failure.

1. Causal memory graph

   Every stored memory should be linkable by trace, parent, causation, process,
   and time. A memory that cannot help reconstruct cause should be sampled,
   aggregated, or ignored.

2. OTP actor lens

   Runtime capture should describe meaningful actor transitions, not raw VM
   noise. Useful examples include process exits, supervisor restarts, mailbox
   pressure, job failures, dependency timeouts, and retry amplification.

3. Domain bookmarks

   Inline `Animus.record/3` calls are still valuable, but they should behave like
   forensic bookmarks in a memory sequence. Users should add them at important
   business transitions, not around every function call.

4. Investigation mode

   Animus can be installed with instrumentation ready but capture paused. Teams
   can synchronize around an issue window, collect targeted memories, then pause
   capture again.

5. Incident replay foundation

   V1 does not replay BEAM execution. It should still store memory sequences in
   a shape that can later support replay-style investigation: timeline, causal
   tree, crash inspector, and time-window lookup.

## Capture Strategy

Capture should be layered.

Telemetry adapters capture outer framework and dependency events:

- Phoenix request boundaries
- Ecto query failures and latency pressure
- Oban job starts, failures, retries, and exhaustion
- Broadway pressure and failed messages
- Finch or Req external failures

OTP adapters capture actor transitions:

- watched process exited
- watched supervisor restarted a child
- watched process mailbox crossed a threshold
- linked task failed
- named process disappeared

Domain bookmarks capture business meaning:

- payment started
- checkout failed
- user authenticated
- retry budget exhausted

The first two layers reduce boilerplate. The third layer gives incident stories
the business context that lower-level tooling cannot infer.

## Naming Language

Animus should use memory vocabulary consistently and lightly:

- memory: one operational fact
- memory sequence: ordered incident timeline
- synchronization: entering a capture context
- desynchronization: context loss, abnormal exit, or broken causal continuity
- subject: the process, job, request, or actor being investigated
- bleeding effect: the patterns and stats an engineer carries out of a memory
  sequence after the incident has ended

These names should clarify the product. They should not obscure the API or make
ordinary Elixir code feel theatrical.

## V1 Differentiation Test

Before adding a feature, ask:

> Does this help reconstruct why an OTP incident unfolded the way it did?

If the answer is no, it probably belongs in an existing observability tool, not
Animus.

Examples that pass:

- correlate an Oban retry storm with DB pool exhaustion
- show that a Phoenix request failed after a worker crash
- show that a supervisor restart followed a dependency timeout
- identify the process whose mailbox pressure preceded a cascade
- reopen a time window and explain the incident sequence

Examples that fail:

- generic charts
- arbitrary log search
- raw process lists
- unbounded message tracing
- vendor-style APM span collection without OTP causality
