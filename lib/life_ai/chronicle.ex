defmodule LifeAi.Chronicle do
  @moduledoc """
  Rolling buffer of narration lines. Lives in its own process so the
  Renderer can read it each frame and both Narrator and Crossbreeder
  can write to it without racing.
  """

  use Agent

  @max 8

  def start_link(_opts) do
    Agent.start_link(fn -> [] end, name: __MODULE__)
  end

  def add(text, tag \\ :story) when is_binary(text) do
    text = String.trim(text)

    if text != "" do
      Agent.update(__MODULE__, fn lines ->
        [%{tag: tag, text: text} | lines] |> Enum.take(@max)
      end)
    end
  end

  @doc "Oldest-first list of recent entries."
  def recent do
    __MODULE__
    |> Agent.get(& &1)
    |> Enum.reverse()
  end
end
