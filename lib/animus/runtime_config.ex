defmodule Animus.RuntimeConfig do
  @moduledoc false

  use GenServer

  @spec start_link(keyword()) :: GenServer.on_start()
  def start_link(opts) do
    GenServer.start_link(__MODULE__, opts, Keyword.put_new(opts, :name, __MODULE__))
  end

  @spec enabled?() :: boolean()
  def enabled? do
    GenServer.call(__MODULE__, :enabled?)
  end

  @spec enable() :: :ok
  def enable do
    GenServer.call(__MODULE__, {:set_enabled, true})
  end

  @spec disable() :: :ok
  def disable do
    GenServer.call(__MODULE__, {:set_enabled, false})
  end

  @impl true
  def init(_opts) do
    {:ok, %{enabled?: Application.get_env(:animus, :enabled, true)}}
  end

  @impl true
  def handle_call(:enabled?, _from, state) do
    {:reply, state.enabled?, state}
  end

  def handle_call({:set_enabled, enabled?}, _from, state) do
    {:reply, :ok, %{state | enabled?: enabled?}}
  end
end
