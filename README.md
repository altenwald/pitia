<p align="center">
  <img src="assets/logo.png" alt="Pitia Logo" width="160">
</p>

# Pitia

> Pitia takes its name from the oracle of Delphi. Your specification is the
> oracle; Pitia checks whether your implementation follows it.

**Pitia** compiles a supported subset of **TLA+** into an immutable executable
model and derives **PropEr** state-machine tests for **Erlang and Elixir**.
Call it directly inside an EUnit, Common Test, or ExUnit test. No code generation
step, Java installation, external TLA+ tool, or runtime Hex dependency is required.

The native lexer, parser, compiler, and evaluator are written in Erlang. Both
language APIs use the same model and execution engine. PropEr is supplied by the
calling project; Pitia itself uses it only in its test profile.

> **Status:** initial 0.1.0 implementation. This is a bounded, sequential
> model-based testing tool, not a complete TLA+ implementation or model checker.
> The API and supported language subset may change before 1.0. Not yet published to Hex.

---

## How it looks

```elixir
test "the queue follows its specification" do
  model =
    Pitia.compile!("spec/Queue.tla",
      constants: %{"Capacity" => 3},
      invariants: ["Bounded"]
    )

  assert :proper.quickcheck(Pitia.property(model, MyApp.QueueAdapter), numtests: 200)
end
```

The transformation happens when the test runs. A model is plain immutable BEAM
data: reuse it across properties or compile it in each test. Pitia does not create
atoms from specification names, load generated modules, keep a global compilation
cache, or write generated files. Each property execution, including every shrink
attempt, starts a fresh adapter instance and stops it in an `after` block.

## Requirements

- Erlang/OTP **28+**; tested on OTP 29.
- `rebar3` for Erlang projects.
- Elixir **1.17+** and Mix for the Elixir API; tested on Elixir 1.20.
- PropEr **1.5** in the consumer's test dependencies to execute properties.

Compilation and model inspection work without PropEr. There is no Java, SANY,
TLC, Apalache, NIF, or shell-process requirement.

## Build & Test

```sh
rebar3 compile
rebar3 eunit
rebar3 ct

mix deps.get
mix test
```

The quality tooling follows PinchPi: `erlfmt`, Elvis (`rebar3_lint`), `xref`,
Prisma, coverage, `rebar3_ex_doc`, and `rebar3_hex`.

```sh
rebar3 check
mix format --check-formatted
```

`rebar3 check` also checks for outdated Hex packages, which requires network
access. Mix uses `_build/mix` so its artifacts do not interfere with rebar3 or
Erlang coverage. Development tools are project plugins, not runtime dependencies.

## Using a local checkout

Until a release is published, an Elixir consumer can use:

```elixir
defp deps do
  [
    {:pitia, path: "../pitia", only: :test},
    {:proper, "~> 1.5", only: :test}
  ]
end
```

For rebar3, place or link the Pitia checkout at `_checkouts/pitia`, and declare
`pitia` and PropEr in the test profile:

```erlang
{profiles, [{test, [{deps, [pitia, {proper, "~> 1.5"}]}]}]}.
```

## The specification

The runnable fixture at [`test/fixtures/Queue.tla`](test/fixtures/Queue.tla) defines:

```tla
---- MODULE Queue ----
EXTENDS Naturals, Sequences
CONSTANT Capacity
VARIABLE queue

Init == queue = <<>>

Enqueue(x) == /\ Len(queue) < Capacity
              /\ queue' = Append(queue, x)

Dequeue == /\ Len(queue) > 0
           /\ queue' = Tail(queue)

Next == (\E x \in 0..3 : Enqueue(x)) \/ Dequeue
Bounded == Len(queue) <= Capacity
====
```

Pitia derives enabled commands from `Next`, evaluates guards against the model,
and applies updates simultaneously to predict the next state. Every state
variable must be assigned exactly once by an action or explicitly `UNCHANGED`.
An omitted assignment is an error, never an implicit frame condition.

## The adapter

Implement the `pitia_adapter` behaviour to connect actions to a real system:

| Callback | Contract |
| --- | --- |
| `start(Context)` | Return `{ok, Handle}` for a fresh system. Context contains `constants` and `initial`. |
| `call(Handle, Action, Args)` | Execute one named action and return its result. |
| `observe(Handle)` | Return a map with binary/string keys for all model state variables. Extra keys are ignored. |
| `stop(Handle)` | Clean up the system. Called after successful startup, including failures and shrinking. |
| `postcondition(Before, Action, Args, Result, After)` | Optional: check API return values in addition to automatic state comparison. |

Action names are binaries in Erlang and strings in Elixir, preserving TLA+ case.
State maps also use binary/string keys. Use lists for TLA+ sequences, integers for
integer values, booleans for `TRUE`/`FALSE`, and `{set, SortedUniqueValues}` (or
`{:set, sorted_unique_values}`) for finite sets. Strings are UTF-8 binaries.

Here is a complete Elixir adapter using an Agent as the example implementation:

```elixir
defmodule MyApp.QueueAdapter do
  @behaviour :pitia_adapter

  @impl true
  def start(_context), do: Agent.start_link(fn -> [] end)

  @impl true
  def call(pid, "Enqueue", [value]), do: Agent.update(pid, &(&1 ++ [value]))
  def call(pid, "Dequeue", []), do: Agent.get_and_update(pid, fn [head | tail] -> {head, tail} end)

  @impl true
  def observe(pid), do: %{"queue" => Agent.get(pid, & &1)}

  @impl true
  def stop(pid), do: Agent.stop(pid)
end
```

Use your application's actual API instead of the Agent in a real project.
If return values matter, implement the optional postcondition; observing state
alone cannot detect an incorrect return value that leaves the state unchanged.
The [Erlang queue adapter](test/support/pitia_queue.erl) demonstrates this check.
Adapters must own their resources, synchronize asynchronous operations before
observation, and avoid global names if tests run concurrently. Untrappable exits
or external process termination can prevent normal cleanup.

## EUnit and Common Test

```erlang
queue_model_test_() ->
    {timeout, 60, fun() ->
        {ok, Model} = pitia:compile("spec/Queue.tla", #{
            constants => #{<<"Capacity">> => 3},
            invariants => [<<"Bounded">>]
        }),
        ?assertEqual(true, pitia:check(Model, queue_adapter, [{numtests, 200}]))
    end}.
```

In a Common Test suite, the same call belongs inside the test case:

```erlang
queue_model(_Config) ->
    {ok, Model} = pitia:compile("spec/Queue.tla", #{
        constants => #{<<"Capacity">> => 3}
    }),
    true = pitia:check(Model, queue_adapter, [{numtests, 200}]),
    ok.
```

Run with `rebar3 eunit` or `rebar3 ct`. For CT projects that change the working
directory, resolve the specification from your suite's data directory or use an
absolute path. See [`test/pitia_SUITE.erl`](test/pitia_SUITE.erl) for an in-memory
source example that is independent of the current directory.

## Mix task

The optional task calls the same public API:

```sh
MIX_ENV=test mix pitia.check spec/Queue.tla MyApp.QueueAdapter \
  --constant Capacity=3 --invariant Bounded --numtests 200
```

The adapter must be compiled and available on the code path. CLI constants are
integers; use the library API for other values. A compilation error, invalid
option, or counterexample makes the task fail.

## API and diagnostics

| Erlang | Elixir | Result |
| --- | --- | --- |
| `pitia:compile(Path, Options)` | `Pitia.compile(path, options)` | `{ok, Model}` or `{error, Diagnostic}` |
| — | `Pitia.compile!(path, options)` | Model or `ArgumentError` |
| `pitia:compile_source(Source, Options)` | `Pitia.compile_source(source, options)` | Compile a source binary/string |
| `pitia:property(Model, Adapter)` | `Pitia.property(model, adapter)` | A normal PropEr property |
| `pitia:check(Model, Adapter, Options)` | `Pitia.check(model, adapter, options)` | PropEr's result; assert it is exactly `true` |
| `pitia:replay(Model, Adapter, Actions)` | `Pitia.replay(model, adapter, actions)` | Execution report with status and failure details |

Compilation options are `constants`, `invariants`, `init` (default `Init`), `next`
(default `Next`), `max_choices` (default 1000), and `file` (diagnostic label).
Unknown options fail. `max_choices` bounds candidate enumeration per state; it is
not a trace length limit. Pass PropEr's `max_size` to control generated sequences.

Selected invariants are checked in the initial state and after each command.
Invariants are opt-in by operator name; arbitrary definitions are not assumed to
be invariants. Diagnostics include source locations where available, expected
and observed states, the failing command, and invariant failures.

PropEr shrinks failed command sequences while rechecking preconditions. Retrieve
its counterexample with `proper:counterexample()` / `:proper.counterexample()`.
For a stable regression test, replay action names and arguments:

```elixir
Pitia.replay(model, MyApp.QueueAdapter, [
  {"Enqueue", [1]}, {"Enqueue", [2]}, {"Dequeue", []}
])
```

The tests include a deliberately faulty queue, require PropEr to reduce its
failure to three commands, and replay those commands against both implementations.

## Supported TLA+ subset

- Single modules with `CONSTANT(S)`, `VARIABLE(S)`, and local operator definitions.
- `EXTENDS Naturals, Integers, Sequences, FiniteSets`, with the implemented operators below.
  These are native implementations of the subset, not imported upstream module files.
- Integer, string, boolean, finite-set, and sequence literals.
- Arithmetic `+ - * \div %`, comparisons, equality, membership, and finite intervals.
- Conjunction, disjunction, negation, `IF / THEN / ELSE`.
- `Len`, `Append`, `Head`, `Tail`, sequence concatenation `\o`, and `Cardinality`.
- Deterministic initial assignments and deterministic action updates, including `UNCHANGED`.
- `Next` as named actions, disjunctions, and bounded existential choices such as
  `\E x \in 0..3 : Enqueue(x)`.
- Line comments and nested block comments, with file/line/column diagnostics.

Parenthesize nested conjunction/disjunction lists and quantified branches: this
version does not implement TLA+'s indentation-sensitive bullet-list grouping.
At a terminal state, Pitia generates observation-only stuttering; it does not
report that state as a model-checker deadlock. Input choices can be nondeterministic,
but one action and concrete argument list must predict one next state.

Not supported yet: temporal specifications (`Spec`, `[]`, `<>`, fairness),
liveness checking, PlusCal, `.cfg` files, user-module imports/instances,
`LET/IN`, recursive operators, records, general functions, comprehensions,
unbounded quantification, relational/implicit updates, or parallel histories.
Unsupported syntax is rejected, including temporal syntax in unused definitions.
Supply a test-oriented module containing the supported `Init`, `Next`, actions,
helpers, and selected invariants.

Pitia tests finite sampled executions of an implementation. It does not prove
refinement, safety for all executions, or fairness/liveness properties.

## Architecture

```text
.tla source
    -> pitia_lexer -> pitia_parser -> pitia_compiler
    -> immutable model (guards, arguments, simultaneous updates)
    -> pitia_statem + pitia_adapter -> PropEr
    -> EUnit / Common Test / ExUnit
```

Compilation currently targets the shared model interpreter, not generated Erlang
or Elixir source or per-model BEAM modules. The native backend can evolve without
changing the public test API. The initial priorities are broader TLA+ syntax,
stronger static validation, and compact counterexample persistence.

## License

MIT License — see [LICENSE](LICENSE). PropEr is a separately installed test tool
with its own license; no PropEr or external TLA+ implementation is bundled.
