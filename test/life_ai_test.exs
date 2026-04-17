defmodule LifeAiTest do
  use ExUnit.Case
  doctest LifeAi

  test "greets the world" do
    assert LifeAi.hello() == :world
  end
end
