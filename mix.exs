defmodule Pitia.MixProject do
  use Mix.Project

  def project do
    [
      app: :pitia,
      build_path: "_build/mix",
      version: "0.1.1",
      elixir: "~> 1.17",
      erlc_paths: erlc_paths(),
      erlc_options: [:debug_info, :warnings_as_errors],
      test_paths: ["test/elixir"],
      deps: [{:proper, "~> 1.5", only: :test}],
      description: "On-demand TLA+ model-based testing for Erlang and Elixir",
      package: [
        files: ~w(src lib priv assets mix.exs rebar.config rebar.lock README.md LICENSE),
        licenses: ["MIT"],
        links: %{"GitHub" => "https://github.com/altenwald/pitia"}
      ]
    ]
  end

  def application, do: [extra_applications: []]
  defp erlc_paths, do: if(Mix.env() == :test, do: ["src", "test/support"], else: ["src"])
end
