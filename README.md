# Animus

Operational memory for Elixir and OTP systems.

Animus reconstructs what distributed systems experienced. It combines runtime
events, telemetry, trace context, and process lifecycle signals into causal
timelines that help engineers understand what happened, why it happened, and
which actor or dependency propagated failure.

Animus is not another logging platform, metrics dashboard, or generic APM clone.
It is OTP-native forensic tooling for production incident reconstruction.

## V1 Goal

Build the smallest useful operational memory system for Elixir/OTP teams.

The first proof is concrete: a real production incident should be solved
materially faster with Animus than with disconnected logs, metrics, and traces.

## V1 Scope

Included:

- Event ingestion
- Telemetry integration
- Trace context propagation
- Process lifecycle monitoring
- Timeline reconstruction
- Basic causal explanations
- Lightweight UI/API
- Postgres persistence

Excluded:

- AI anomaly detection
- Full BEAM message tracing
- Distributed replay
- Machine learning
- Predictive analysis
- Fancy dashboards
- Multi-language support

See [V1 scope](docs/v1-scope.md) for the initial product and technical boundary.

## Development

```sh
mix test
```
