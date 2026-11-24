%% Deterministic actions are compiled to guards and simultaneous updates.
-module(pitia_model).
-export([prepare/1, transitions/2, invariants/2]).

prepare(#{variables := Vars, init := Init, next := Next, invariants := Invs} = M) ->
    Vars =/= [] orelse fail(#{}, no_variables),
    InitPlan = plan(Init, Vars, initial),
    NextPlan = prepare_next(Next, Vars),
    lists:foreach(fun({_, E}) -> pitia_eval:validate(E) end, Invs),
    {true, Initial} = apply_plan(InitPlan, #{}, maps:get(constants, M), maps:get(max_choices, M)),
    Model = M#{initial => Initial, next => NextPlan},
    case invariants(Model, Initial) of
        [] -> Model;
        Failures -> fail(#{}, {initial_invariant_failure, Failures})
    end.

prepare_next({choice, Branches, L}, Vars) ->
    {choice, [prepare_next(B, Vars) || B <- Branches], L};
prepare_next({exists, Bindings, Body, L}, Vars) ->
    lists:foreach(fun({_, E}) -> pitia_eval:validate(E) end, Bindings),
    {exists, Bindings, prepare_next(Body, Vars), L};
prepare_next({action, Name, Args, Body, L}, Vars) ->
    lists:foreach(fun pitia_eval:validate/1, Args),
    {action, Name, Args, plan(Body, Vars, action), L}.

plan(Body, Vars, Mode) ->
    {Guards, Updates} = lists:foldl(
        fun(E, Acc) -> clause(E, Acc, Mode) end,
        {[], []},
        conjuncts(Body)
    ),
    Names = [Name || {Name, _} <- Updates],
    lists:sort(Names) =:= lists:sort(Vars) orelse
        fail(pitia_eval:location(Body), {incomplete_or_duplicate_updates, Vars, Names}),
    lists:foreach(fun pitia_eval:validate/1, Guards ++ [E || {_, E} <- Updates]),
    #{guards => lists:reverse(Guards), updates => Updates}.

conjuncts({op, Op, Args, _}) when Op =:= <<"$ConjList">>; Op =:= <<"\\land">> ->
    lists:append([conjuncts(A) || A <- Args]);
conjuncts(E) ->
    [E].

clause({op, <<"=">>, [{var, Name, _}, Value], _}, {G, U}, initial) ->
    {G, [{Name, Value} | U]};
clause({op, <<"=">>, [{op, <<"'">>, [{var, Name, _}], _}, Value], _}, {G, U}, action) ->
    {G, [{Name, Value} | U]};
clause({op, <<"UNCHANGED">>, [Value], _}, {G, U}, action) ->
    {G, unchanged(Value) ++ U};
clause(E, {G, U}, _) ->
    {[E | G], U}.

unchanged({var, Name, _} = E) -> [{Name, E}];
unchanged({op, <<"$Tuple">>, Args, _}) -> lists:append([unchanged(A) || A <- Args]);
unchanged(E) -> fail(pitia_eval:location(E), invalid_unchanged).

apply_plan(#{guards := Guards, updates := Updates}, Old, Constants, Limit) ->
    Env = maps:merge(Constants, Old),
    case lists:all(fun(E) -> pitia_eval:eval(E, Env, Limit) end, Guards) of
        false -> false;
        true -> {true, maps:from_list([{N, pitia_eval:eval(E, Env, Limit)} || {N, E} <- Updates])}
    end.

transitions(M, State) ->
    Limit = maps:get(max_choices, M),
    {Ts, _} = walk(maps:get(next, M), maps:get(constants, M), State, Limit, Limit),
    %% Two branches with the same observable command must not predict different states.
    _ = lists:foldl(
        fun(#{action := A, args := Args, state := S, location := L}, Seen) ->
            Key = {A, Args},
            case maps:find(Key, Seen) of
                {ok, Other} when Other =/= S -> fail(L, {nondeterministic_action, A});
                _ -> Seen#{Key => S}
            end
        end,
        #{},
        Ts
    ),
    Ts.

walk({choice, Branches, _}, Env, State, Limit, Budget) ->
    lists:foldl(
        fun(B, {Ts, Left}) ->
            {More, Rest} = walk(B, Env, State, Limit, Left),
            {Ts ++ More, Rest}
        end,
        {[], Budget},
        Branches
    );
walk({exists, Bindings, Body, L}, Env, State, Limit, Budget) ->
    bind(Bindings, Body, Env, State, Limit, Budget, L);
walk({action, Name, Args, Plan, L}, Env, State, Limit, Budget) ->
    Budget > 0 orelse fail(L, choice_limit_exceeded),
    case apply_plan(Plan, State, Env, Limit) of
        false ->
            {[], Budget - 1};
        {true, NewState} ->
            Values = [pitia_eval:eval(E, maps:merge(Env, State), Limit) || E <- Args],
            {[#{action => Name, args => Values, state => NewState, location => L}], Budget - 1}
    end.

bind([], Body, Env, State, Limit, Budget, _) ->
    walk(Body, Env, State, Limit, Budget);
bind([{Id, Domain} | Rest], Body, Env, State, Limit, Budget, L) ->
    case pitia_eval:eval(Domain, maps:merge(Env, State), Limit) of
        {set, Values} when length(Values) =< Limit ->
            lists:foldl(
                fun(V, {Ts, Left}) ->
                    {More, Remaining} = bind(
                        Rest, Body, Env#{{local, Id} => V}, State, Limit, Left, L
                    ),
                    {Ts ++ More, Remaining}
                end,
                {[], Budget},
                Values
            );
        _ ->
            fail(L, non_finite_domain)
    end.

invariants(M, State) ->
    Env = maps:merge(maps:get(constants, M), State),
    [
        #{name => N, location => pitia_eval:location(E)}
     || {N, E} <- maps:get(invariants, M),
        not pitia_eval:eval(E, Env, maps:get(max_choices, M))
    ].

fail(L, Reason) -> error({pitia, L#{kind => unsupported_spec, reason => Reason}}).
