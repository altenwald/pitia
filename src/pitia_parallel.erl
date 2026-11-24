%% Parallel return-value contracts plus a quiescent final-state witness.
-module(pitia_parallel).
-export([
    property/3,
    replay/4,
    actions/1,
    initial_state/0,
    command/1,
    precondition/2,
    next_state/3,
    postcondition/3,
    execute/3,
    stutter/1
]).
-ignore_xref([
    {proper, forall, 2},
    {proper, whenfail, 2},
    {proper_statem, parallel_commands, 2},
    {proper_statem, run_parallel_commands, 3},
    {proper_types, elements, 1}
]).
%% Counterexample diagnostics are intentional user-facing output.
-elvis([{elvis_style, no_debug_call, #{ignore => [{pitia_parallel, property, 3}]}}]).

property(Model, Adapter, Options0) ->
    Options = validate(Adapter, Options0),
    Initial = initial(Model, Adapter),
    proper:forall(proper_statem:parallel_commands(?MODULE, Initial), fun(Testcase) ->
        Report = run(Model, Adapter, Testcase, Options),
        proper:whenfail(
            fun() -> io:format("Pitia parallel failure: ~tp~n", [Report]) end,
            fun() -> maps:get(status, Report) =:= ok end
        )
    end).

replay(Model, Adapter, #{prefix := Prefix, workers := [A, B]} = Testcase, Options0) when
    map_size(Testcase) =:= 2
->
    Options = validate(Adapter, Options0),
    {Seq, Index1} = commands(Prefix, 1),
    {First, Index2} = commands(A, Index1),
    {Second, _} = commands(B, Index2),
    Raw = {[{init, initial(Model, Adapter)} | Seq], [First, Second]},
    run(Model, Adapter, Raw, Options);
replay(_, _, _, _) ->
    error(invalid_parallel_testcase).

actions({Sequential, Parallel}) ->
    #{prefix => action_list(Sequential), workers => [action_list(Cs) || Cs <- Parallel]}.

action_list(Commands) ->
    [{Name, Args} || {set, _, {call, ?MODULE, execute, [_, Name, Args]}} <- Commands].

commands([], Index) ->
    {[], Index};
commands([{Name, Args} | Rest], Index) when is_binary(Name), is_list(Args) ->
    {Tail, Next} = commands(Rest, Index + 1),
    {[{set, {var, Index}, call(Name, Args)} | Tail], Next};
commands(_, _) ->
    error(invalid_parallel_action).

initial(Model, Adapter) -> #{model => Model, adapter => Adapter, state => maps:get(initial, Model)}.
initial_state() -> error(use_pitia_property).

command(#{model := M, state := State}) ->
    Calls = [
        call(maps:get(action, T), maps:get(args, T))
     || T <- pitia_model:transitions(M, State)
    ],
    proper_types:elements(
        case Calls of
            [] -> [{call, ?MODULE, stutter, [{var, pitia_context}]}];
            _ -> Calls
        end
    ).

call(Name, Args) -> {call, ?MODULE, execute, [{var, pitia_context}, Name, Args]}.

precondition(S, {call, ?MODULE, execute, [_, Name, Args]}) ->
    find(S, Name, Args) =/= [];
precondition(#{model := M, state := State}, {call, ?MODULE, stutter, [_]}) ->
    pitia_model:transitions(M, State) =:= [].

next_state(S, _, {call, ?MODULE, execute, [_, Name, Args]}) ->
    [T | _] = find(S, Name, Args),
    S#{state => maps:get(state, T)};
next_state(S, _, {call, ?MODULE, stutter, [_]}) ->
    S.

postcondition(
    #{model := M, adapter := Adapter, state := Before} = S,
    Call,
    {pitia_parallel_result, Result}
) ->
    case precondition(S, Call) of
        false ->
            false;
        true ->
            #{state := After} = next_state(S, Result, Call),
            pitia_model:invariants(M, After) =:= [] andalso
                pitia_monitor:step(M, Before, After) =:= [] andalso
                return_ok(Adapter, Before, After, Call, Result)
    end.

return_ok(Adapter, Before, After, {call, ?MODULE, execute, [_, Name, Args]}, Result) ->
    pitia_adapter:postcondition(Adapter, Before, Name, Args, Result, After);
return_ok(_, _, _, {call, ?MODULE, stutter, [_]}, _) ->
    true.

execute(Context, Name, Args) -> {pitia_parallel_result, pitia_session:call(Context, Name, Args)}.
stutter(_) -> {pitia_parallel_result, ok}.

find(#{model := M, state := State}, Name, Args) ->
    [
        T
     || #{action := A, args := Values} = T <- pitia_model:transitions(M, State),
        A =:= Name,
        Values =:= Args
    ].

run(Model, Adapter, Testcase, Options) ->
    Report = pitia_session:run(Model, Adapter, maps:get(timeout, Options), fun(Context) ->
        run_started(Model, Adapter, Context, Testcase, Options)
    end),
    Report#{testcase => actions(Testcase)}.

run_started(Model, Adapter, {_, Handle, _} = Context, Testcase, Options) ->
    Observed = pitia_adapter:observe(Adapter, Handle),
    Expected = maps:get(initial, Model),
    case matches(Expected, Observed) of
        false ->
            #{status => initial_state_mismatch, expected => Expected, observed => Observed};
        true ->
            case pitia_monitor:initial(Model, Expected) of
                [] -> execute_test(Model, Adapter, Context, Testcase, Options);
                Failures -> #{status => temporal_violation, failures => Failures, index => 0}
            end
    end.

execute_test(Model, Adapter, {_, Handle, _} = Context, {Seq, _} = Testcase, Options) ->
    {SeqHistory, ParHistory, Result} = proper_statem:run_parallel_commands(
        ?MODULE, Testcase, [{pitia_context, Context}]
    ),
    case Result of
        ok ->
            Start = lists:foldl(
                fun
                    ({init, _}, S) -> S;
                    ({set, _, Call}, S) -> next_state(S, undefined, Call)
                end,
                initial(Model, Adapter),
                Seq
            ),
            FinalObserved = pitia_adapter:observe(Adapter, Handle),
            Verdict = pitia_serial:check(
                Start,
                ParHistory,
                FinalObserved,
                maps:get(max_serializations, Options)
            ),
            Verdict#{
                observed => FinalObserved,
                sequential_history => SeqHistory,
                parallel_history => ParHistory
            };
        _ ->
            #{status => Result, sequential_history => SeqHistory, parallel_history => ParHistory}
    end.

matches(Expected, Observed) when is_map(Observed) ->
    maps:with(maps:keys(Expected), Observed) =:= Expected;
matches(_, _) ->
    false.

validate(Adapter, Options) ->
    {module, Adapter} = code:ensure_loaded(Adapter),
    erlang:function_exported(Adapter, postcondition, 5) orelse
        error({missing_parallel_postcondition, Adapter}),
    [
        error({invalid_execution_option, Key})
     || Key <- maps:keys(Options),
        not lists:member(Key, [timeout, max_serializations])
    ],
    Result = maps:merge(#{timeout => 5000, max_serializations => 10000}, Options),
    [
        error({invalid_execution_option, K})
     || {K, V} <- maps:to_list(Result),
        not (is_integer(V) andalso V > 0)
    ],
    Result.
