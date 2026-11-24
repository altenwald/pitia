%% Public Erlang API. Compilation is pure Erlang; PropEr is supplied by the caller.
-module(pitia).
-export([
    compile/1, compile/2,
    compile_source/2,
    property/2, property/3,
    check/3, check/4,
    replay/3,
    replay_parallel/3, replay_parallel/4,
    parallel_actions/1,
    monitor/2
]).
-export_type([model/0, diagnostic/0]).
-type model() :: map().
-type diagnostic() :: map().
-ignore_xref([{proper, quickcheck, 2}]).

-spec compile(file:filename_all()) -> {ok, model()} | {error, diagnostic()}.
compile(Path) -> compile(Path, #{}).

-spec compile(file:filename_all(), map()) -> {ok, model()} | {error, diagnostic()}.
compile(Path, Options) ->
    case file:read_file(Path) of
        {ok, Source} -> compile_source(Source, Options#{file => Path});
        {error, Reason} -> {error, #{kind => file_error, file => Path, reason => Reason}}
    end.

-spec compile_source(binary(), map()) -> {ok, model()} | {error, diagnostic()}.
compile_source(Source, Options0) ->
    try
        Options = options(Options0),
        File = maps:get(file, Options, <<"<memory>">>),
        AST = pitia_parser:parse(Source, File),
        Model = pitia_compiler:compile(AST, Options),
        %% Check the initial action domains before constructing a property.
        _ = pitia_model:transitions(Model, maps:get(initial, Model)),
        {ok, Model#{format => pitia_v1}}
    catch
        error:{pitia, Diagnostic} -> {error, Diagnostic};
        error:Reason -> {error, #{kind => compile_error, reason => Reason}}
    end.

-spec property(model(), module()) -> term().
property(Model, Adapter) -> property(Model, Adapter, #{}).

-spec property(model(), module(), map()) -> term().
property(#{format := pitia_v1} = Model, Adapter, Options) ->
    ensure_proper(),
    case maps:get(mode, Options, sequential) of
        sequential when map_size(Options) =:= 0; Options =:= #{mode => sequential} ->
            pitia_statem:property(Model, Adapter);
        parallel ->
            pitia_parallel:property(Model, Adapter, maps:remove(mode, Options));
        _ ->
            error({invalid_execution_options, Options})
    end.

-spec check(model(), module(), list()) -> term().
check(Model, Adapter, Options) -> proper:quickcheck(property(Model, Adapter), Options).

-spec replay(model(), module(), [{binary(), [term()]}]) -> map().
replay(Model, Adapter, Actions) ->
    ensure_proper(),
    pitia_statem:replay(Model, Adapter, Actions).

-spec check(model(), module(), map(), list()) -> term().
check(Model, Adapter, Execution, Options) ->
    proper:quickcheck(property(Model, Adapter, Execution), Options).

-spec replay_parallel(model(), module(), map()) -> map().
replay_parallel(Model, Adapter, Testcase) -> replay_parallel(Model, Adapter, Testcase, #{}).

-spec replay_parallel(model(), module(), map(), map()) -> map().
replay_parallel(Model, Adapter, Testcase, Options) ->
    ensure_proper(),
    pitia_parallel:replay(Model, Adapter, Testcase, Options).

-spec parallel_actions(term()) -> map().
parallel_actions(Testcase) -> pitia_parallel:actions(Testcase).

-spec monitor(model(), [map()]) -> map().
monitor(Model, States) -> pitia_monitor:trace(Model, States).

ensure_proper() ->
    case code:ensure_loaded(proper) of
        {module, proper} -> ok;
        _ -> error({missing_dependency, proper, "Add PropEr to your project's test dependencies"})
    end.

options(Options) ->
    Allowed = [constants, invariants, properties, init, next, max_choices, file],
    [
        error({pitia, #{kind => invalid_option, reason => K}})
     || K <- maps:keys(Options), not lists:member(K, Allowed)
    ],
    Limit = maps:get(max_choices, Options, 1000),
    (is_integer(Limit) andalso Limit > 0) orelse
        error({pitia, #{kind => invalid_option, reason => max_choices}}),
    Constants = maps:from_list([
        {name(K), V}
     || {K, V} <- maps:to_list(maps:get(constants, Options, #{}))
    ]),
    Options#{
        constants => Constants,
        init => name(maps:get(init, Options, <<"Init">>)),
        next => name(maps:get(next, Options, <<"Next">>)),
        invariants => [name(N) || N <- maps:get(invariants, Options, [])],
        properties => [name(N) || N <- maps:get(properties, Options, [])]
    }.

name(N) when is_atom(N) -> atom_to_binary(N, utf8);
name(N) when is_binary(N) -> N;
name(N) when is_list(N) -> unicode:characters_to_binary(N).
