# Current Capabilities

Animus is an operational memory library for Elixir/OTP systems. It helps teams
reconstruct production incidents from runtime memories, telemetry events, trace
context, process lifecycle signals, and time-window queries.

It is designed for Phoenix applications, background job systems, realtime
infrastructure, distributed OTP systems, and teams already using tools such as
OpenTelemetry, Oban, Broadway, Phoenix PubSub, Finch, Req, or Ecto.

## What Animus Records

Runtime memories:

- `process_exited`
- `mailbox_warning`
- process watch starts
- mailbox watch starts

Domain memories:

- `payment_started`
- `checkout_failed`
- `user_authenticated`
- any application-specific memory recorded with `Animus.record/3`

External and telemetry memories:

- `db_query`
- `external_timeout`
- `http_request`
- dependency-specific telemetry events

Animus records meaningful transitions. It does not globally trace every BEAM
message or every process by default.

## Automatic Adapters

Animus can attach to common telemetry events your application already emits:

```elixir
config :animus,
  repo: MyApp.Repo,
  adapters: [:phoenix, :ecto, :oban]
```

You can also attach them at runtime:

```elixir
Animus.attach_adapters([:phoenix, :ecto, :oban])
```

Production capture can be bounded per adapter:

```elixir
Animus.attach_adapters(
  phoenix: [sample_rate: 0.25, redact_keys: [:card_number]],
  ecto: [sample_rate: 0.10, max_value_size: 256],
  oban: [redact_keys: [:args]]
)
```

Adapters redact common secret keys by default, including authorization headers,
passwords, tokens, cookies, and API keys. Additional `:redact_keys` are merged
with those defaults and applied through nested maps and lists before storage.

Built-in adapters currently normalize:

- Phoenix endpoint and router dispatch events into HTTP request memories
- Ecto repo query telemetry into `:db_query`
- Oban job lifecycle events into job memories

Manual `Animus.record/3` calls are still useful for domain bookmarks, but they
are not required for Animus to start collecting runtime and framework signals.

## Causal Context

Memories are connected through:

- `trace_id`
- `parent_id`
- `causation_id`
- process identity
- timestamps

This lets Animus reconstruct an incident as a sequence instead of a pile of
unrelated logs, metrics, and spans.

```elixir
Animus.trace("payment_flow", [trace_id: request_id], fn ->
  Animus.record(:payment_started, %{amount: 42})
end)
```

Trace boundary and watcher capture are best-effort. If the configured memory
sink is temporarily unavailable, Animus still runs the wrapped application code,
keeps watchers alive, and preserves the original application exception when one
is raised.

Animus emits operator telemetry when capture degrades or mutates payloads before
storage:

```elixir
[
  [:animus, :memory, :dropped],
  [:animus, :memory, :sink_failed],
  [:animus, :adapter, :sampled_out],
  [:animus, :adapter, :payload_redacted],
  [:animus, :adapter, :payload_truncated]
]
```

These events carry counts and safe metadata such as `:memory_type`, `:source`,
`:adapter`, `:event_name`, `:reason`, and redacted key names. They never include
memory payload values.

Context can cross process boundaries:

```elixir
context = Animus.current_context()

Task.start(fn ->
  Animus.with_context(context, fn ->
    Animus.record(:worker_started)
  end)
end)
```

## Runtime Capture

Process lifecycle capture:

```elixir
{:ok, watch_ref} = Animus.watch(worker)
:ok = Animus.unwatch(watch_ref)
```

Targeted mailbox pressure capture:

```elixir
{:ok, watch_ref} =
  Animus.watch_mailbox(worker, threshold: 500, interval_ms: 1_000)
```

Animus records mailbox pressure as `:mailbox_warning`. The watch is scoped to the
process or registered name you choose.

## Investigation Mode

Capture can be paused without removing instrumentation:

```elixir
Animus.disable()
Animus.enable()
Animus.enabled?()
```

Host applications can start with capture disabled:

```elixir
config :animus, enabled: false
```

This is useful when a team wants Animus installed and ready, but only active
during an investigation window.

## Querying Memory

Timeline:

```elixir
Animus.timeline(trace_id)
```

Causal tree:

```elixir
Animus.causal_tree(trace_id)
```

Human-readable explanation:

```elixir
Animus.explain(trace_id)
```

Crash inspection:

```elixir
Animus.inspect_crash(trace_id)
```

Time travel by date or range:

```elixir
Animus.memories_on(~D[2026-05-14])
Animus.memories_between(~U[2026-05-14 13:00:00Z], ~U[2026-05-14 14:00:00Z])
```

## Bleeding Effect

The bleeding effect is what remains after leaving the Animus: the trace is over,
but the system carries forward what it learned.

```elixir
{:ok, effect} = Animus.bleeding_effect(trace_id)
```

It returns:

- memory counts
- duration
- severity counts
- source counts
- memory type counts
- suspected causes
- detected patterns
- crash memory, when one exists
- deterministic story

```text
The trace ends.
The pattern remains.
The system remembers enough to teach the next investigation.
```

## Storage

Animus uses the host application's Ecto repo. It does not start or own a
database connection pool.

```elixir
config :animus, repo: MyApp.Repo
```

Install the migration into the host app:

```sh
mix animus.install
mix ecto.migrate
```

Animus stores rows in `animus_memories`.

Retention defaults to 30 days:

```elixir
config :animus,
  retention_days: 30,
  retention_interval_ms: :timer.hours(1)
```

Use `retention_days: :infinity` only for development or intentionally bounded
experiments.

## Current Boundary

Animus currently focuses on deterministic forensic reconstruction. It does not
provide:

- AI anomaly detection
- full BEAM message tracing
- distributed replay
- machine learning
- predictive analysis
- dashboards
- non-Elixir runtimes
