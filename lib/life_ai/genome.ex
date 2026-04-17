defmodule LifeAi.Genome do
  @moduledoc """
  A species' "physics": the B/S rules that govern birth and survival,
  a name, a description, and a diplomacy map toward other species.

  Encoded as plain data so the LLM can describe and mutate it but
  cannot execute code. All numeric inputs are clamped to valid ranges
  before being trusted.
  """

  @type species_id :: String.t()
  @type stance :: :ally | :prey | :neutral
  @type t :: %__MODULE__{
          id: species_id,
          name: String.t(),
          description: String.t(),
          birth: MapSet.t(0..8),
          survive: MapSet.t(0..8),
          diplomacy: %{species_id => stance},
          glyph: String.t(),
          color: atom(),
          max_age: pos_integer() | nil,
          generation: non_neg_integer()
        }

  defstruct [
    :id,
    :name,
    :description,
    :birth,
    :survive,
    :diplomacy,
    :glyph,
    :color,
    :max_age,
    generation: 0
  ]

  @valid_counts 0..8

  @doc "Create a genome from raw values, clamping counts to 0..8."
  def new(fields) do
    %__MODULE__{
      id: Map.fetch!(fields, :id),
      name: Map.get(fields, :name, "unnamed"),
      description: Map.get(fields, :description, ""),
      birth: fields |> Map.get(:birth, [3]) |> sanitize_counts(),
      survive: fields |> Map.get(:survive, [2, 3]) |> sanitize_counts(),
      diplomacy: Map.get(fields, :diplomacy, %{}),
      glyph: Map.get(fields, :glyph, "o"),
      color: Map.get(fields, :color, :white),
      max_age: Map.get(fields, :max_age),
      generation: Map.get(fields, :generation, 0)
    }
  end

  defp sanitize_counts(list) when is_list(list) do
    list
    |> Enum.filter(&is_integer/1)
    |> Enum.filter(&(&1 in @valid_counts))
    |> MapSet.new()
  end

  defp sanitize_counts(_), do: MapSet.new([3])

  @doc "Short rule notation, e.g. \"B3/S23\"."
  def rule_string(%__MODULE__{birth: b, survive: s}) do
    "B#{b |> Enum.sort() |> Enum.join()}/S#{s |> Enum.sort() |> Enum.join()}"
  end

  @doc "Human-readable one-line description for LLM prompts."
  def to_brief(%__MODULE__{} = g) do
    "#{g.name} (#{rule_string(g)}): #{g.description}"
  end

  @doc "Parse an LLM-produced JSON map into a new child genome."
  def from_llm(map, id, parents) when is_map(map) do
    [a, b] = parents

    new(%{
      id: id,
      name: Map.get(map, "name", "#{a.name}-#{b.name}"),
      description: Map.get(map, "description", "offspring of #{a.name} and #{b.name}"),
      birth: Map.get(map, "birth", MapSet.to_list(a.birth)),
      survive: Map.get(map, "survive", MapSet.to_list(a.survive)),
      diplomacy: Map.merge(a.diplomacy, b.diplomacy),
      glyph: Map.get(map, "glyph", a.glyph),
      color: pick_color([a.color, b.color]),
      generation: max(a.generation, b.generation) + 1
    })
  end

  defp pick_color(colors), do: Enum.random(colors)
end
