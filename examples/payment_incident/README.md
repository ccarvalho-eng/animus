# Payment Incident Example

End-to-end QA app for Animus.

The smoke test runs a deterministic payment failure and asserts that Animus can
reconstruct the operational timeline, suspected causes, process lifecycle
memories, and telemetry memories.

```sh
mix deps.get
mix smoke
```
