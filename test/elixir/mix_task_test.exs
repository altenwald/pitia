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

  test "unknown task options fail" do
    assert_raise Mix.Error, ~r/Usage/, fn -> Mix.Tasks.Pitia.Check.run(["--unknown"]) end
  end
end
