defmodule LifeAi.Grid do
  @moduledoc """
  Multi-species cellular automaton. Each species runs its own B/S rule
  against its friendly neighbors (same species + allies). Predation
  (a neighbor considers us prey) overrides survival. Toroidal grid.

  The tick is a pure reduction; the GenServer just drives a timer,
  broadcasts snapshots, and enqueues mating events.
  """

  use GenServer
  require Logger
  alias LifeAi.{Species, Genome, Renderer}

  @default_size {80, 30}
  @default_interval_ms 400

  defmodule Cell do
    defstruct [:species_id, age: 0]
  end

  # ─── Public API ──────────────────────────────────────────────────────

  def start_link(opts) do
    GenServer.start_link(__MODULE__, opts, name: __MODULE__)
  end

  @doc "Seed the grid with a scatter of cells for the given species id."
  def seed(species_id, count \\ 30) do
    GenServer.call(__MODULE__, {:seed, species_id, count})
  end

  @doc """
  Drop `n_clusters` dense clusters of this species. Each cluster has
  `size` cells within `radius` of a random center. Dense seeding is
  essential — Conway-like rules die instantly when scattered.
  """
  def seed_clusters(species_id, n_clusters, size, radius) do
    GenServer.call(__MODULE__, {:seed_clusters, species_id, n_clusters, size, radius})
  end

  @doc "Return {grid_map, size, tick, events_since_last_snapshot}."
  def snapshot do
    GenServer.call(__MODULE__, :snapshot)
  end

  @doc "Drop a single cell at {x, y}."
  def place(species_id, {x, y}) do
    GenServer.cast(__MODULE__, {:place, species_id, {x, y}})
  end

  # ─── GenServer ───────────────────────────────────────────────────────

  @impl true
  def init(opts) do
    size = Keyword.get(opts, :size, @default_size)
    interval = Keyword.get(opts, :interval_ms, @default_interval_ms)
    render? = Keyword.get(opts, :render, true)

    state = %{
      grid: %{},
      size: size,
      tick: 0,
      interval: interval,
      render: render?,
      events: []
    }

    schedule_tick(interval)
    {:ok, state}
  end

  @impl true
  def handle_info(:tick, state) do
    {grid, events} = step(state.grid, state.size)
    tick = state.tick + 1

    if state.render, do: Renderer.render(grid, state.size, tick: tick)

    # Notify subscribers for mating events (Crossbreeder listens).
    Enum.each(events, fn
      {:mating, _, _} = ev -> send_if_alive(LifeAi.Crossbreeder, ev)
      _ -> :ok
    end)

    schedule_tick(state.interval)
    {:noreply, %{state | grid: grid, tick: tick, events: state.events ++ events}}
  end

  @impl true
  def handle_call({:seed, species_id, count}, _from, state) do
    {w, h} = state.size

    seeded =
      Enum.reduce(1..count, state.grid, fn _, acc ->
        pos = {:rand.uniform(w) - 1, :rand.uniform(h) - 1}
        Map.put(acc, pos, %Cell{species_id: species_id})
      end)

    {:reply, :ok, %{state | grid: seeded}}
  end

  def handle_call({:seed_clusters, species_id, n_clusters, size, radius}, _from, state) do
    {w, h} = state.size

    grid =
      Enum.reduce(1..n_clusters, state.grid, fn _, acc0 ->
        cx = :rand.uniform(w) - 1
        cy = :rand.uniform(h) - 1

        Enum.reduce(1..size, acc0, fn _, acc ->
          dx = :rand.uniform(2 * radius + 1) - radius - 1
          dy = :rand.uniform(2 * radius + 1) - radius - 1
          pos = {Integer.mod(cx + dx, w), Integer.mod(cy + dy, h)}
          Map.put(acc, pos, %Cell{species_id: species_id})
        end)
      end)

    {:reply, :ok, %{state | grid: grid}}
  end

  def handle_call(:snapshot, _from, state) do
    reply = %{
      grid: state.grid,
      size: state.size,
      tick: state.tick,
      events: state.events
    }

    {:reply, reply, %{state | events: []}}
  end

  @impl true
  def handle_cast({:place, species_id, pos}, state) do
    {:noreply, %{state | grid: Map.put(state.grid, pos, %Cell{species_id: species_id})}}
  end

  # ─── Simulation step ─────────────────────────────────────────────────

  defp step(grid, size) do
    species = Species.all()

    candidates =
      grid
      |> Map.keys()
      |> Enum.flat_map(&[&1 | neighbors(&1, size)])
      |> Enum.uniq()

    next =
      candidates
      |> Enum.reduce(%{}, fn pos, acc ->
        case next_cell(pos, grid, species, size) do
          nil -> acc
          cell -> Map.put(acc, pos, cell)
        end
      end)

    events = detect_mating_events(next, size)
    {next, events}
  end

  defp next_cell(pos, grid, species, size) do
    neighbor_cells =
      pos
      |> neighbors(size)
      |> Enum.map(&Map.get(grid, &1))
      |> Enum.reject(&is_nil/1)

    case Map.get(grid, pos) do
      nil -> try_birth(neighbor_cells, species)
      %Cell{} = cell -> try_survive(cell, neighbor_cells, species)
    end
  end

  defp try_survive(%Cell{species_id: sid} = cell, neighbors, species) do
    genome = Map.get(species, sid)

    if is_nil(genome) do
      nil
    else
      friends = count_friends(sid, neighbors, species)
      predators = count_predators(sid, neighbors, species)

      cond do
        predators >= 2 -> nil
        too_old?(cell, genome) -> nil
        MapSet.member?(genome.survive, friends) -> %Cell{cell | age: cell.age + 1}
        true -> nil
      end
    end
  end

  defp try_birth([], _species), do: nil

  defp try_birth(neighbors, species) do
    # For each candidate species, count friendly neighbors.
    # If any species' birth rule matches, they get the cell.
    # Tie-breaker: most friendly neighbors, then random.
    neighbors
    |> Enum.map(& &1.species_id)
    |> Enum.uniq()
    |> Enum.flat_map(fn sid ->
      case Map.get(species, sid) do
        nil ->
          []

        %Genome{birth: birth} ->
          friends = count_friends(sid, neighbors, species)
          if MapSet.member?(birth, friends), do: [{sid, friends}], else: []
      end
    end)
    |> case do
      [] ->
        nil

      candidates ->
        {sid, _} = Enum.max_by(candidates, fn {_, n} -> n end)
        %Cell{species_id: sid, age: 0}
    end
  end

  defp count_friends(sid, neighbors, species) do
    Enum.count(neighbors, fn %Cell{species_id: nsid} ->
      nsid == sid or stance_between(species, sid, nsid) == :ally
    end)
  end

  defp count_predators(sid, neighbors, species) do
    Enum.count(neighbors, fn %Cell{species_id: nsid} ->
      nsid != sid and stance_between(species, nsid, sid) == :prey
    end)
  end

  defp too_old?(%Cell{age: age}, %{max_age: max}) when is_integer(max), do: age >= max
  defp too_old?(_, _), do: false

  defp stance_between(species, a, b) do
    case Map.get(species, a) do
      nil -> :neutral
      %Genome{diplomacy: d} -> Map.get(d, b, :neutral)
    end
  end

  defp neighbors({x, y}, {w, h}) do
    for dx <- -1..1, dy <- -1..1, {dx, dy} != {0, 0} do
      {Integer.mod(x + dx, w), Integer.mod(y + dy, h)}
    end
  end

  # ─── Mating detection ────────────────────────────────────────────────
  # One mating event per tick at most, to rate-limit LLM calls. We sample
  # a cell at random; if it has an allied neighbor of a different species,
  # emit an event.

  defp detect_mating_events(grid, _size) when map_size(grid) < 2, do: []

  defp detect_mating_events(grid, size) do
    species = Species.all()

    pairs =
      grid
      |> Enum.take_random(min(map_size(grid), 20))
      |> Enum.flat_map(fn {pos, %Cell{species_id: sid}} ->
        pos
        |> neighbors(size)
        |> Enum.flat_map(fn npos ->
          case Map.get(grid, npos) do
            %Cell{species_id: other_sid} when other_sid != sid ->
              if stance_between(species, sid, other_sid) == :ally and
                   stance_between(species, other_sid, sid) == :ally do
                [List.to_tuple(Enum.sort([sid, other_sid]))]
              else
                []
              end

            _ ->
              []
          end
        end)
      end)
      |> Enum.uniq()

    case pairs do
      [] ->
        []

      _ ->
        {a, b} = Enum.random(pairs)
        [{:mating, a, b}]
    end
  end

  defp schedule_tick(interval), do: Process.send_after(self(), :tick, interval)

  defp send_if_alive(name, msg) do
    case Process.whereis(name) do
      nil -> :ok
      pid -> send(pid, msg)
    end
  end
end
