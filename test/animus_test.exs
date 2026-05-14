defmodule AnimusTest do
  use ExUnit.Case
  doctest Animus

  test "greets the world" do
    assert Animus.hello() == :world
  end
end
