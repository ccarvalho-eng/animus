defmodule Animus.Memory do
  @moduledoc """
  Internal memory representation for causal runtime memory.
  """

  @required_fields [:id, :timestamp, :trace_id, :memory_type, :source]
  @optional_fields [:parent_id, :causation_id, :pid, :node, :severity, :data]
  @fields @required_fields ++ @optional_fields

  @enforce_keys @required_fields
  defstruct @required_fields ++
              [
                parent_id: nil,
                causation_id: nil,
                pid: nil,
                node: nil,
                severity: nil,
                data: %{}
              ]

  @type t :: %__MODULE__{
          id: term(),
          timestamp: DateTime.t(),
          trace_id: term(),
          parent_id: term() | nil,
          causation_id: term() | nil,
          pid: pid() | String.t() | nil,
          node: node() | String.t() | nil,
          memory_type: atom() | String.t(),
          source: atom() | String.t(),
          severity: atom() | String.t() | nil,
          data: map()
        }

  @type error ::
          {:error, {:missing_fields, [atom()]}}
          | {:error, {:unknown_fields, [term()]}}
          | {:error, {:invalid_attrs, :not_a_map}}

  @spec new(map()) ::
          {:ok, t()}
          | error()
  def new(attrs) when is_map(attrs) do
    missing_fields = missing_fields(attrs)
    unknown_fields = unknown_fields(attrs)

    cond do
      missing_fields != [] ->
        {:error, {:missing_fields, missing_fields}}

      unknown_fields != [] ->
        {:error, {:unknown_fields, unknown_fields}}

      true ->
        memory =
          attrs
          |> Map.put_new(:data, %{})
          |> then(&struct!(__MODULE__, &1))

        {:ok, memory}
    end
  end

  def new(_attrs), do: {:error, {:invalid_attrs, :not_a_map}}

  defp missing_fields(attrs) do
    Enum.reject(@required_fields, &Map.has_key?(attrs, &1))
  end

  defp unknown_fields(attrs) do
    attrs
    |> Map.keys()
    |> Enum.reject(&(&1 in @fields))
  end
end
