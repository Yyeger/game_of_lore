defmodule LifeAi.Renderer do
  @moduledoc "ANSI grid printer. Grid on top, chronicle underneath."

  alias LifeAi.{Species, Chronicle, Genome}

  @colors %{
    red: "\e[31m",
    green: "\e[32m",
    yellow: "\e[33m",
    blue: "\e[34m",
    magenta: "\e[35m",
    cyan: "\e[36m",
    white: "\e[37m"
  }
  @reset "\e[0m"
  @dim "\e[90m"
  @clear "\e[H\e[2J"

  def render(grid, {w, h}, opts \\ []) do
    tick = Keyword.get(opts, :tick, 0)
    species = Species.all()
    pop = population_by_species(grid)

    rows =
      for y <- 0..(h - 1) do
        for x <- 0..(w - 1) do
          case Map.get(grid, {x, y}) do
            nil -> " "
            %{species_id: sid} -> paint(species, sid)
          end
        end
        |> Enum.join()
      end

    legend =
      species
      |> Map.values()
      |> Enum.map(fn g ->
        count = Map.get(pop, g.id, 0)
        "#{paint(species, g.id)} #{g.name} #{Genome.rule_string(g)} (#{count})"
      end)
      |> Enum.join("  ")

    chronicle_block = render_chronicle()

    IO.puts([
      @clear,
      "tick #{tick}  pop #{map_size(grid)}  species #{map_size(species)}\n",
      Enum.join(rows, "\n"),
      "\n",
      legend,
      "\n",
      chronicle_block,
      @reset
    ])
  end

  defp paint(species, sid) do
    case Map.get(species, sid) do
      nil ->
        "?"

      g ->
        color = Map.get(@colors, g.color, @colors.white)
        "#{color}#{g.glyph}#{@reset}"
    end
  end

  defp population_by_species(grid) do
    Enum.reduce(grid, %{}, fn {_, %{species_id: sid}}, acc ->
      Map.update(acc, sid, 1, &(&1 + 1))
    end)
  end

  defp render_chronicle do
    case Chronicle.recent() do
      [] ->
        "\n#{@dim}(the historian is watching...)#{@reset}"

      entries ->
        lines =
          entries
          |> Enum.map(&format_entry/1)
          |> Enum.join("\n")

        "\n#{@dim}── chronicle ──────────────────────────────────────────────#{@reset}\n#{lines}"
    end
  end

  defp format_entry(%{tag: :species, text: text}),
    do: "#{@colors.magenta}✦ #{text}#{@reset}"

  defp format_entry(%{tag: _, text: text}),
    do: "#{@dim}• #{text}#{@reset}"
end
