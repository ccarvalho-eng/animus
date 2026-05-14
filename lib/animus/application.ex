defmodule Animus.Application do
  @moduledoc false

  use Application

  @impl true
  def start(_type, _args) do
    children = [
      Animus.RuntimeConfig,
      Animus.Memories,
      Animus.Watcher,
      Animus.Retention
    ]

    opts = [strategy: :one_for_one, name: Animus.Supervisor]

    with {:ok, supervisor} <- Supervisor.start_link(children, opts),
         :ok <- Animus.Adapters.attach_configured() do
      {:ok, supervisor}
    end
  end
end
