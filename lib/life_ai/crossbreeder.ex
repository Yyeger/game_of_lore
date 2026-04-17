defmodule LifeAi.Crossbreeder do
  @moduledoc """
  Handles mating events from Grid. For each event (rate-limited by a
  cooldown) asks the LLM to blend two parent genomes into a child,
  validates the JSON, and registers the child species.
  """

  use GenServer
  require Logger
  alias LifeAi.{Species, Genome, Grid}

  @cooldown_ms 20_000
  @max_species 8

  def start_link(opts) do
    GenServer.start_link(__MODULE__, opts, name: __MODULE__)
  end

  @impl true
  def init(_opts) do
    {:ok, %{last_mating_at: 0}}
  end

  @impl true
  def handle_info({:mating, a_id, b_id}, state) do
    now = System.monotonic_time(:millisecond)

    cond do
      Species.count() >= @max_species ->
        {:noreply, state}

      now - state.last_mating_at < @cooldown_ms ->
        {:noreply, state}

      true ->
        breed_async(a_id, b_id)
        {:noreply, %{state | last_mating_at: now}}
    end
  end

  def handle_info(_msg, state), do: {:noreply, state}

  defp breed_async(a_id, b_id) do
    a = Species.get(a_id)
    b = Species.get(b_id)

    if is_nil(a) or is_nil(b) do
      :ok
    else
      Task.start(fn ->
        case LifeAi.Ollama.generate_json(prompt_for(a, b),
               system:
                 "You design fictional cellular-automaton species. Respond with ONLY a JSON object matching the schema. No prose."
             ) do
          {:ok, map} ->
            child_id = "sp_#{:erlang.unique_integer([:positive])}"
            child = Genome.from_llm(map, child_id, [a, b])
            # Make the child allied with both parents for visible interaction.
            child = %{
              child
              | diplomacy: Map.merge(child.diplomacy, %{a.id => :ally, b.id => :ally})
            }

            Species.register(child)
            seed_child_population(child)

            LifeAi.Chronicle.add(
              "a new species is born: #{child.name} #{Genome.rule_string(child)} — #{child.description}",
              :species
            )

          {:error, reason} ->
            Logger.debug("crossbreed skipped: #{inspect(reason)}")
        end
      end)
    end
  end

  defp seed_child_population(%Genome{id: id}), do: Grid.seed(id, 8)

  defp prompt_for(%Genome{} = a, %Genome{} = b) do
    """
    Two cellular-automaton species have interbred. Create their child.

    Parent A:
      name: #{a.name}
      rule: #{Genome.rule_string(a)}
      description: #{a.description}

    Parent B:
      name: #{b.name}
      rule: #{Genome.rule_string(b)}
      description: #{b.description}

    Return JSON with this exact schema:
    {
      "name": "short species name (1-2 words)",
      "description": "one short phrase about how they grow or behave",
      "birth": [integers 0-8, the neighbor counts that cause birth],
      "survive": [integers 0-8, the neighbor counts that let a cell survive],
      "glyph": "a single ASCII character"
    }

    Rules should blend the parents but may mutate slightly. Keep arrays non-empty.
    """
  end
end
