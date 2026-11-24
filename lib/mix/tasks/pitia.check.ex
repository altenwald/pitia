defmodule Mix.Tasks.Pitia.Check do
  use Mix.Task

  @shortdoc "Checks a TLA+ model against an adapter"
  @moduledoc """
  Run in the test environment:

      MIX_ENV=test mix pitia.check spec/Queue.tla MyApp.QueueAdapter \
        --constant Capacity=5 --invariant Bounded --numtests 200

  Constant values on the command line are integers. Use the library API for other values.
  """

  @impl Mix.Task
  def run(args) do
    Mix.Task.run("app.start")

    {opts, positional, invalid} =
      OptionParser.parse(args,
        strict: [
          constant: :keep,
          invariant: :keep,
          property: :keep,
          parallel: :boolean,
          timeout: :integer,
          numtests: :integer
        ]
      )

    unless invalid == [] and length(positional) == 2 do
      Mix.raise(
        "Usage: mix pitia.check MODEL.tla Adapter [--constant Name=integer] [--invariant Name]"
      )
    end

    [file, adapter_name] = positional
    # Adapter module names come from the local project's command line, never a TLA+ file.
    adapter = Module.concat([adapter_name])
    Code.ensure_loaded!(adapter)

    constants =
      for value <- Keyword.get_values(opts, :constant), into: %{} do
        case String.split(value, "=", parts: 2) do
          [name, value] ->
            case Integer.parse(value) do
              {integer, ""} -> {name, integer}
              _ -> Mix.raise("Expected an integer in --constant #{name}=#{value}")
            end

          _ ->
            Mix.raise("Expected --constant Name=integer")
        end
      end

    model =
      Pitia.compile!(file,
        constants: constants,
        invariants: Keyword.get_values(opts, :invariant),
        properties: Keyword.get_values(opts, :property)
      )

    execution =
      if Keyword.get(opts, :parallel, false) do
        [mode: :parallel, timeout: Keyword.get(opts, :timeout, 5000)]
      else
        if Keyword.has_key?(opts, :timeout), do: Mix.raise("--timeout requires --parallel")
        [mode: :sequential]
      end

    unless Pitia.check(model, adapter, execution, numtests: Keyword.get(opts, :numtests, 100)) ==
             true do
      Mix.raise("Pitia found a counterexample")
    end

    :ok
  end
end
