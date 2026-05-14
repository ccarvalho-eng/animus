defmodule Animus.Application do
  @moduledoc false

  use Application

  @impl true
  def start(_type, _args) do
    children = [
      Animus.RuntimeConfig,
      Animus.EventStore,
      Animus.Watcher,
      Animus.Retention
    ]

    opts = [strategy: :one_for_one, name: Animus.Supervisor]
    Supervisor.start_link(children, opts)
  end
end
