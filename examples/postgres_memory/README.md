# Postgres Memory Example

End-to-end host-repo QA app for Animus persistence.

The app owns `PostgresMemory.Repo` and configures Animus to use it:

```elixir
config :animus, repo: PostgresMemory.Repo
```

Run with a local Postgres available at `localhost:5432`:

```sh
mix deps.get
mix smoke
```
