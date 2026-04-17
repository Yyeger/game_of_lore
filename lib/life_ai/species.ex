defmodule LifeAi.Species do
  @moduledoc "In-memory registry of species genomes keyed by id."

  use Agent
  alias LifeAi.Genome

  def start_link(_opts) do
    Agent.start_link(fn -> %{} end, name: __MODULE__)
  end

  def register(%Genome{} = g) do
    Agent.update(__MODULE__, &Map.put(&1, g.id, g))
    g
  end

  def get(id), do: Agent.get(__MODULE__, &Map.get(&1, id))

  def all, do: Agent.get(__MODULE__, & &1)

  def count, do: Agent.get(__MODULE__, &map_size/1)

  @doc "Stance of species `a` toward species `b`, defaulting to :neutral."
  def stance(a_id, b_id) do
    case get(a_id) do
      nil -> :neutral
      %Genome{diplomacy: d} -> Map.get(d, b_id, :neutral)
    end
  end
end
