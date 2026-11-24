defmodule Pitia.MixTaskTest do
  use ExUnit.Case, async: false

  test "the Mix task uses the same library API" do
    Code.compile_string("""
    defmodule Pitia.TaskQueue do
      defdelegate start(context), to: :pitia_queue
      defdelegate call(handle, action, args), to: :pitia_queue
      defdelegate observe(handle), to: :pitia_queue
      defdelegate stop(handle), to: :pitia_queue
    end
    """)

    assert :ok ==
             Mix.Tasks.Pitia.Check.run([
               Path.expand("../fixtures/Queue.tla", __DIR__),
               "Pitia.TaskQueue",
               "--constant",
               "Capacity=2",
               "--invariant",
               "Bounded",
               "--numtests",
               "10"
             ])
  end

  test "the Mix task selects parallel execution and temporal properties" do
    Code.compile_string("""
    defmodule Pitia.TaskCounter do
      defdelegate start(context), to: :pitia_counter
      defdelegate call(handle, action, args), to: :pitia_counter
      defdelegate observe(handle), to: :pitia_counter
      defdelegate stop(handle), to: :pitia_counter
      defdelegate postcondition(before, action, args, result, next), to: :pitia_counter
    end
    """)

    assert :ok ==
             Mix.Tasks.Pitia.Check.run([
               Path.expand("../fixtures/Counter.tla", __DIR__),
               "Pitia.TaskCounter",
               "--parallel",
               "--timeout",
               "5000",
               "--property",
               "Monotonic",
               "--numtests",
               "10"
             ])

    assert_raise Mix.Error, ~r/--timeout requires --parallel/, fn ->
      Mix.Tasks.Pitia.Check.run([
        Path.expand("../fixtures/Counter.tla", __DIR__),
        "Pitia.TaskCounter",
        "--timeout",
        "1"
      ])
    end
  end

  test "unknown task options fail" do
    assert_raise Mix.Error, ~r/Usage/, fn -> Mix.Tasks.Pitia.Check.run(["--unknown"]) end
  end
end
