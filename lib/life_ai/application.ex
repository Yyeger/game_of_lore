defmodule LifeAi.Application do
  @moduledoc false
  use Application

  @impl true
  def start(_type, _args) do
    children = [
      LifeAi.Species,
      LifeAi.Chronicle,
      LifeAi.Crossbreeder,
      {LifeAi.Grid, [size: {80, 30}, interval_ms: 400, render: true]},
      LifeAi.Narrator
    ]

    opts = [strategy: :one_for_one, name: LifeAi.Supervisor]
    result = Supervisor.start_link(children, opts)

    LifeAi.seed_world()

    result
  end
end
