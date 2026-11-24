%% A single reusable PropEr state machine; generated models stay immutable data.
-module(pitia_statem).
%% Failure output is part of the public testing interface, not a debug statement.
-elvis([{elvis_style, no_debug_call, #{ignore => [{pitia_statem, property, 2}]}}]).
-export([
    property/2,
    replay/3,
    initial_state/0,
    command/1,
    precondition/2,
    next_state/3,
    postcondition/3,
    execute/2,
    stutter/0
]).
-ignore_xref([
    {proper, forall, 2},
    {proper, whenfail, 2},
    {proper_statem, commands, 2},
    {proper_statem, run_commands, 2},
    {proper_types, elements, 1}
]).

property(Model, Adapter) ->
    Initial = initial(Model, Adapter),
    proper:forall(proper_statem:commands(?MODULE, Initial), fun(Commands) ->
        Report = run(Model, Adapter, Commands),
        proper:whenfail(
            fun() -> io:format("Pitia failure: ~tp~n", [Report]) end,
            fun() -> maps:get(status, Report) =:= ok end
        )
    end).

replay(Model, Adapter, Actions) ->
    Calls = [
        {set, {var, Index}, {call, ?MODULE, execute, [Name, Args]}}
     || {Index, {Name, Args}} <- lists:enumerate(Actions)
    ],
    run(Model, Adapter, [{init, initial(Model, Adapter)} | Calls]).

initial(Model, Adapter) -> #{model => Model, adapter => Adapter, state => maps:get(initial, Model)}.
initial_state() -> error(use_pitia_property).

command(#{model := Model, state := State}) ->
    Calls = [
        {call, ?MODULE, execute, [maps:get(action, T), maps:get(args, T)]}
     || T <- pitia_model:transitions(Model, State)
    ],
    %% A terminal model state permits observation-only stuttering, not a SUT action.
    proper_types:elements(
        case Calls of
            [] -> [{call, ?MODULE, stutter, []}];
            _ -> Calls
        end
    ).

precondition(S, {call, ?MODULE, execute, [Name, Args]}) ->
    find(S, Name, Args) =/= [];
precondition(#{model := M, state := State}, {call, ?MODULE, stutter, []}) ->
    pitia_model:transitions(M, State) =:= [].

next_state(S, _, {call, ?MODULE, execute, [Name, Args]}) ->
    [T | _] = find(S, Name, Args),
    S#{state => maps:get(state, T)};
next_state(S, _, {call, ?MODULE, stutter, []}) ->
    S.

postcondition(
    #{model := M, adapter := Adapter, state := Before} = S,
    Call,
    {pitia_result, Result, Observed}
) ->
    #{state := Expected} = next_state(S, Result, Call),
    StateOK = matches(Expected, Observed),
    Invariants = pitia_model:invariants(M, Expected),
    Temporal = pitia_monitor:step(M, Before, Expected),
    ReturnOK =
        case Call of
            {call, ?MODULE, execute, [Name, Args]} ->
                case erlang:function_exported(Adapter, postcondition, 5) of
                    true ->
                        pitia_adapter:postcondition(Adapter, Before, Name, Args, Result, Expected);
                    false ->
                        true
                end;
            _ ->
                true
        end,
    OK = StateOK andalso Invariants =:= [] andalso Temporal =:= [] andalso ReturnOK,
    case OK of
        true ->
            ok;
        false ->
            Location =
                case Call of
                    {call, ?MODULE, execute, [Action, Values]} ->
                        [Transition | _] = find(S, Action, Values),
                        maps:get(location, Transition);
                    _ ->
                        #{}
                end,
            put(pitia_diagnostic, #{
                expected => Expected,
                observed => Observed,
                invariants => Invariants,
                temporal => Temporal,
                return_value => Result,
                return_ok => ReturnOK,
                command => Call,
                location => Location
            })
    end,
    OK.

execute(Name, Args) ->
    {Adapter, Handle} = get(pitia_execution),
    Result = pitia_adapter:call(Adapter, Handle, Name, Args),
    {pitia_result, Result, pitia_adapter:observe(Adapter, Handle)}.

stutter() ->
    {Adapter, Handle} = get(pitia_execution),
    {pitia_result, ok, pitia_adapter:observe(Adapter, Handle)}.

find(#{model := M, state := State}, Name, Args) ->
    [
        T
     || T = #{action := A, args := Values} <- pitia_model:transitions(M, State),
        A =:= Name,
        Values =:= Args
    ].

run(Model, Adapter, Commands) ->
    %% Save/restore process-local context so nested callers do not leak handles.
    Previous = get(pitia_execution),
    PreviousDiagnostic = get(pitia_diagnostic),
    erase(pitia_diagnostic),
    try
        {ok, Handle} = pitia_adapter:start(Adapter, #{
            constants => maps:get(constants, Model),
            initial => maps:get(initial, Model)
        }),
        put(pitia_execution, {Adapter, Handle}),
        run_started(Model, Handle, Commands, Adapter)
    catch
        Class:Reason:Stack ->
            #{
                status => exception,
                class => Class,
                reason => Reason,
                stacktrace => Stack,
                diagnostic => get(pitia_diagnostic)
            }
    after
        restore(pitia_execution, Previous),
        restore(pitia_diagnostic, PreviousDiagnostic)
    end.

run_started(Model, Handle, Commands, Adapter) ->
    try
        Observed = pitia_adapter:observe(Adapter, Handle),
        case matches(maps:get(initial, Model), Observed) of
            false ->
                #{
                    status => initial_state_mismatch,
                    observed => Observed,
                    expected => maps:get(initial, Model)
                };
            true ->
                case pitia_monitor:initial(Model, maps:get(initial, Model)) of
                    [] -> run_checked(Commands);
                    Failures -> #{status => temporal_violation, index => 0, failures => Failures}
                end
        end
    after
        pitia_adapter:stop(Adapter, Handle)
    end.

matches(Expected, Observed) when is_map(Observed) ->
    maps:with(maps:keys(Expected), Observed) =:= Expected;
matches(_, _) ->
    false.
restore(Key, undefined) -> erase(Key);
restore(Key, Value) -> put(Key, Value).

run_checked(Commands) ->
    {History, Final, Result} = proper_statem:run_commands(?MODULE, Commands),
    #{
        status => Result,
        history => History,
        final => maps:get(state, Final),
        diagnostic => get(pitia_diagnostic)
    }.
