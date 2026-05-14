defmodule Animus.Context do
  @moduledoc false

  @key {__MODULE__, :context}

  @type t :: %{required(:trace_id) => term(), required(:parent_id) => term() | nil}

  @spec current() :: t() | nil
  def current, do: Process.get(@key)

  @spec put(t()) :: t()
  def put(context) do
    Process.put(@key, context)
  end

  @spec restore(t() | nil) :: t() | nil
  def restore(nil), do: Process.delete(@key)
  def restore(context), do: Process.put(@key, context)

  @spec advance(Animus.Memory.t()) :: t()
  def advance(memory) do
    put(%{trace_id: memory.trace_id, parent_id: memory.id})
  end

  @spec generate_id() :: String.t()
  def generate_id do
    "evt_" <> Base.url_encode64(:crypto.strong_rand_bytes(16), padding: false)
  end
end
