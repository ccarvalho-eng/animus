# Animus V1 Scope

## Positioning

Animus sells operational memory and causal reconstruction for OTP systems. It is
designed for experienced Elixir teams running Phoenix applications, distributed
systems, background jobs, realtime infrastructure, and websocket-heavy systems.

Ideal early adopters already use some combination of OpenTelemetry, Oban,
Broadway, Phoenix PubSub, and distributed Erlang clusters.

## Architecture

```text
Application Runtime
        |
        v
Animus SDK
        |
        v
Memory Collector
        |
        v
Memory Pipeline
        |
        v
Postgres Storage
        |
        v
Query Engine
        |
        v
UI / API
```

The SDK normalizes telemetry, tracks trace context, and records selected process
transitions. The collector and pipeline buffer, compress, sample, and persist
meaningful memories. The query layer reconstructs timelines and causal trees.

## Memory Categories

Runtime memories:

- `process_spawned`
- `process_exited`
- `mailbox_warning`
- `scheduler_pressure`
- `node_down`

OTP memories:

- `supervisor_restart`
- `task_failed`
- `pool_exhausted`
- `genserver_timeout`

Domain memories:

- `payment_started`
- `checkout_failed`
- `user_authenticated`

External memories:

- `db_query`
- `external_timeout`
- `http_request`
- `redis_failure`

## Core Behaviors

Timeline reconstruction should answer:

- What happened?
- Why did it happen?
- What changed beforehand?
- What chain propagated failure?
- Which actor destabilized the system?

Timeline lookup should also support date and date-range queries so engineers can
reopen an incident window later:

```elixir
Animus.memories_on(~D[2026-05-14])
Animus.memories_between(~U[2026-05-14 13:00:00Z], ~U[2026-05-14 14:00:00Z])
```

Context propagation links memories through `trace_id`, `parent_id`, and
`causation_id`. Without consistent context, Animus becomes memory noise.

Process lifecycle tracking records meaningful transitions only: spawn, exit,
restart, mailbox pressure, and abnormal behavior. V1 should avoid global process
tracing.

Mailbox pressure capture is targeted per process or registered name:

```elixir
Animus.watch_mailbox(worker, threshold: 500, interval_ms: 1_000)
```

Runtime capture can be paused without removing instrumentation:

```elixir
Animus.disable()
Animus.enable()
Animus.enabled?()
```

Applications can start with Animus disabled and enable it during an
investigation:

```elixir
config :animus, enabled: false
```

Telemetry normalization should start with Phoenix, Ecto, Oban, Finch, and
Broadway signals.

Crash correlation should reconstruct recent activity and correlate upstream
failures, retry amplification, resource pressure, and restart cascades.

The V1 API exposes that as a focused crash inspector:

```elixir
Animus.inspect_crash(trace_id)
```

The crash inspector should produce both structured data and a deterministic
human story. AI can later summarize or compare incidents, but V1 reconstruction
must be explainable and repeatable without a model.

The programmatic summary uses the Animus term bleeding effect. In Assassin's
Creed, the bleeding effect is what follows someone out of the Animus: learned
skill, inherited pattern, memory made usable.

```elixir
Animus.bleeding_effect(trace_id)
```

It returns stats, suspected causes, detected patterns, the crash memory, and a
deterministic story for downstream tools or later AI-assisted narration.

```text
The trace ends.
The pattern remains.
The system remembers enough to teach the next investigation.
```

## Storage

V1 uses the host application's Postgres repo. Animus does not start or own an
Ecto repo; host applications configure the repo they already operate:

```elixir
config :animus, repo: MyApp.Repo
```

It should remain simple, reliable, and operationally cheap before considering
columnar storage or long-term analytics systems.

Initial storage shape:

```sql
CREATE TABLE animus_memories (
  id TEXT PRIMARY KEY,
  timestamp TIMESTAMP NOT NULL,
  trace_id TEXT,
  parent_id TEXT,
  causation_id TEXT,
  pid TEXT,
  node TEXT,
  source TEXT,
  memory_type TEXT,
  severity TEXT,
  payload JSONB
);

CREATE INDEX idx_animus_memories_trace_id ON animus_memories(trace_id);
CREATE INDEX idx_animus_memories_timestamp ON animus_memories(timestamp);
CREATE INDEX idx_animus_memories_memory_type ON animus_memories(memory_type);
```

Host applications install the migration through:

```sh
mix animus.install
mix ecto.migrate
```

Retention is part of the storage contract. V1 keeps memories for 30 days by
default and prunes old rows through a supervised worker. Applications can change
the retention window or disable pruning:

```elixir
config :animus,
  retention_days: 30,
  retention_interval_ms: :timer.hours(1)
```

Use `retention_days: :infinity` only for short-lived development systems or
external storage experiments. Production installations should keep a bounded
retention window until long-term storage is intentionally designed.

## Initial API Sketch

```elixir
Animus.record(:payment_started, %{
  user_id: user.id,
  amount: amount
})

Animus.trace("payment_flow") do
  Payments.process(order)
end

Animus.watch(MyApp.PaymentSupervisor)
```

## Technical Risks

Memory explosion is the largest V1 risk. Record meaningful transitions only.
Sampling, aggregation, and adaptive tracing can follow after the first useful
incident workflow is proven.

Tracing overhead must stay bounded. Prefer telemetry-first instrumentation and
selective watchers instead of global tracing.

Context loss destroys the core value. Trace propagation, parent linkage, and
memory continuity are first-class design constraints.
