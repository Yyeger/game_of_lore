defmodule LifeAi.Narrator do
  @moduledoc """
  Periodically reads a grid snapshot and asks the local LLM to write one
  chronicle sentence. Calls are chained (never overlapping) so a slow
  model can't stack up pending requests.
  """

  use GenServer
  require Logger
  alias LifeAi.{Grid, Genome, Species, Chronicle}

  @default_every_ms 4_000
  @first_delay_ms 2_000

  def start_link(opts) do
    GenServer.start_link(__MODULE__, opts, name: __MODULE__)
  end

  @impl true
  def init(opts) do
    every = Keyword.get(opts, :every_ms, @default_every_ms)
    Process.send_after(self(), :narrate, @first_delay_ms)
    {:ok, %{every: every, last_pop: %{}, task: nil}}
  end

  @impl true
  def handle_info(:narrate, %{task: task} = state) when not is_nil(task) do
    # Previous narration still running; try again after the interval.
    Process.send_after(self(), :narrate, state.every)
    {:noreply, state}
  end

  def handle_info(:narrate, state) do
    %{grid: grid, tick: tick, events: events} = Grid.snapshot()
    pop = population_by_species(grid)
    prompt = build_prompt(tick, pop, state.last_pop, events)

    task =
      Task.async(fn ->
        LifeAi.Ollama.generate(prompt,
          system:
            "You are a dry, laconic historian narrating a living cellular world. Reply with ONE vivid sentence. No preamble, no meta-commentary, no thinking out loud.",
          temperature: 0.9
        )
      end)

    _ = tick
    {:noreply, %{state | task: task, last_pop: pop}}
  end

  # Task.async result
  def handle_info({ref, result}, %{task: %Task{ref: ref}} = state) do
    Process.demonitor(ref, [:flush])

    case result do
      {:ok, text} when is_binary(text) and text != "" ->
        Chronicle.add(text, :story)

      {:ok, _empty} ->
        Logger.debug("narrator: empty response")

      {:error, reason} ->
        Logger.debug("narrator failed: #{inspect(reason)}")
    end

    Process.send_after(self(), :narrate, state.every)
    {:noreply, %{state | task: nil}}
  end

  # Task crashed
  def handle_info({:DOWN, _ref, :process, _pid, reason}, state) do
    Logger.debug("narrator task down: #{inspect(reason)}")
    Process.send_after(self(), :narrate, state.every)
    {:noreply, %{state | task: nil}}
  end

  def handle_info(_msg, state), do: {:noreply, state}

  defp population_by_species(grid) do
    Enum.reduce(grid, %{}, fn {_, %{species_id: sid}}, acc ->
      Map.update(acc, sid, 1, &(&1 + 1))
    end)
  end

  defp build_prompt(tick, pop, last_pop, events) do
    species = Species.all()

    pop_lines =
      species
      |> Enum.map(fn {sid, g} ->
        now = Map.get(pop, sid, 0)
        before = Map.get(last_pop, sid, 0)
        delta = now - before
        "- #{g.name} (#{Genome.rule_string(g)}): #{now} cells (#{format_delta(delta)})"
      end)
      |> Enum.join("\n")

    mating_lines =
      events
      |> Enum.filter(&match?({:mating, _, _}, &1))
      |> Enum.take(3)
      |> Enum.map(fn {:mating, a, b} ->
        "- ally contact: #{name(species, a)} <> #{name(species, b)}"
      end)
      |> Enum.join("\n")

    """
    World report at step #{tick}.

    Populations:
    #{pop_lines}

    Recent events:
    #{if mating_lines == "", do: "- (quiet)", else: mating_lines}

    Write ONE short sentence in the voice of a historian describing what is happening. Use species names. No preamble.
    """
  end

  defp format_delta(d) when d > 0, do: "+#{d}"
  defp format_delta(d), do: "#{d}"

  defp name(species, sid) do
    case Map.get(species, sid) do
      nil -> sid
      g -> g.name
    end
  end
end
