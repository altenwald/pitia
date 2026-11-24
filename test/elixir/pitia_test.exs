defmodule PitiaTest.QueueAdapter do
  @behaviour :pitia_adapter
  @impl true
  def start(_), do: Agent.start_link(fn -> [] end)
  @impl true
  def call(pid, "Enqueue", [value]), do: Agent.update(pid, &(&1 ++ [value]))
  def call(pid, "Dequeue", []), do: Agent.get_and_update(pid, fn [h | t] -> {h, t} end)
  @impl true
  def observe(pid), do: %{"queue" => Agent.get(pid, & &1)}
  @impl true
  def stop(pid), do: Agent.stop(pid)
end

defmodule PitiaTest do
  use ExUnit.Case, async: true

  test "compiles in the test body and checks an Elixir adapter" do
    model =
      Pitia.compile!(Path.expand("../fixtures/Queue.tla", __DIR__),
        constants: %{"Capacity" => 3},
        invariants: ["Bounded"]
      )

    assert :proper.quickcheck(Pitia.property(model, PitiaTest.QueueAdapter), [
             :quiet,
             numtests: 100
           ])
  end

  test "shares the same model with an Erlang adapter" do
    model =
      Pitia.compile!(Path.expand("../fixtures/Queue.tla", __DIR__), constants: %{Capacity: 2})

    assert Pitia.check(model, :pitia_queue, [:quiet, numtests: 50])
  end

  test "compile! includes diagnostics" do
    assert_raise ArgumentError, ~r/missing_constant/, fn ->
      Pitia.compile!(Path.expand("../fixtures/Queue.tla", __DIR__))
    end
  end

  test "replays an explicit action sequence" do
    model =
      Pitia.compile!(Path.expand("../fixtures/Queue.tla", __DIR__), constants: %{"Capacity" => 3})

    assert %{status: :ok, final: %{"queue" => [2]}} =
             Pitia.replay(model, PitiaTest.QueueAdapter, [{"Enqueue", [2]}])
  end
end
