defmodule Pitia do
  @moduledoc """
  Compile a supported TLA+ model in memory and test an Erlang or Elixir implementation.

  Compilation has no external dependencies. The calling project must install PropEr
  to execute properties. Model variable names and action names are strings.
  """

  @doc "Compiles a TLA+ file into a reusable immutable model."
  def compile(path, options \\ []), do: :pitia.compile(path, Map.new(options))

  @doc "Compiles a TLA+ file or raises with its diagnostic."
  def compile!(path, options \\ []) do
    case compile(path, options) do
      {:ok, model} -> model
      {:error, diagnostic} -> raise ArgumentError, "Pitia: #{inspect(diagnostic)}"
    end
  end

  @doc "Compiles TLA+ source without creating a file."
  def compile_source(source, options \\ []), do: :pitia.compile_source(source, Map.new(options))

  @doc "Returns a PropEr property; each execution and shrink gets a fresh adapter instance."
  def property(model, adapter), do: :pitia.property(model, adapter)

  @doc "Checks a compiled model using PropEr options."
  def check(model, adapter, options \\ []), do: :pitia.check(model, adapter, options)

  @doc "Replays a list of {action_name, arguments} pairs and returns a diagnostic report."
  def replay(model, adapter, actions), do: :pitia.replay(model, adapter, actions)
end
