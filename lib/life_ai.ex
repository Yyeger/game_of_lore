defmodule LifeAi do
  @moduledoc """
  Entry-point helpers: seed starter species and scatter initial cells.
  """

  alias LifeAi.{Genome, Species, Grid, Chronicle}

  @doc """
  Register the three starter species and seed the grid.

  Rock-paper-scissors food web:
    Conwyn ↔ Vines  (allies)
    Sparks  → Vines (prey)
    Conwyn  → Sparks (prey)

  Vines uses the Maze rule (space-filling) but has a short max_age so
  old growth decays — prevents grid-wide takeover.
  """
  def seed_world do
    conway =
      Genome.new(%{
        id: "conway",
        name: "Conwyn",
        description: "classical cells; balanced gliders and blinkers",
        birth: [3],
        survive: [2, 3],
        glyph: "O",
        color: :cyan,
        diplomacy: %{"vines" => :ally, "sparks" => :prey}
      })

    vines =
      Genome.new(%{
        id: "vines",
        name: "Vines",
        description: "HighLife creepers; replicate in fertile ground",
        birth: [3, 6],
        survive: [2, 3],
        glyph: "#",
        color: :green,
        diplomacy: %{"conway" => :ally}
      })

    sparks =
      Genome.new(%{
        id: "sparks",
        name: "Sparks",
        description: "DryLife hunters; lean and patient",
        birth: [3, 7],
        survive: [2, 3],
        glyph: "*",
        color: :yellow,
        diplomacy: %{"vines" => :prey}
      })

    Enum.each([conway, vines, sparks], &Species.register/1)

    Grid.seed_clusters("conway", 5, 20, 3)
    Grid.seed_clusters("vines", 4, 18, 3)
    Grid.seed_clusters("sparks", 5, 16, 3)

    Chronicle.add("three species emerge on the grid: Conwyn, Vines, Sparks.", :story)
  end
end
