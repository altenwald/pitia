%% Resolve local definitions and compile the native AST to the execution IR.
-module(pitia_compiler).
-export([compile/2]).

compile(AST, Options) ->
    Imports = imports(AST),
    Allowed = standard_modules(),
    [fail(#{}, {unsupported_module, N}) || N <- Imports, not lists:member(N, Allowed)],
    Vars = maps:get(variables, AST),
    Constants = maps:get(constants, Options, #{}),
    ConstNames = maps:get(constants, AST),
    Symbols = Vars ++ ConstNames ++ maps:keys(maps:get(definitions, AST)),
    length(Symbols) =:= length(lists:usort(Symbols)) orelse fail(#{}, duplicate_symbol),
    [fail(#{}, {missing_constant, N}) || N <- ConstNames, not maps:is_key(N, Constants)],
    [
        fail(#{}, {unknown_constant, N})
     || N <- maps:keys(Constants), not lists:member(N, ConstNames)
    ],
    Init = maps:get(init, Options, <<"Init">>),
    Next = maps:get(next, Options, <<"Next">>),
    InitDef = definition(Init, AST),
    NextDef = definition(Next, AST),
    [] = maps:get(params, InitDef),
    [] = maps:get(params, NextDef),
    InitExpr = resolve(maps:get(body, InitDef), AST, #{}, [Init]),
    NextExpr = next(maps:get(body, NextDef), AST, #{}, [Next]),
    Invs = [{N, expand(N, [], AST, [], #{})} || N <- maps:get(invariants, Options, [])],
    Monitors = lists:append([
        pitia_monitor:compile(N, expand(N, [], AST, [], #{}), Vars)
     || N <- maps:get(properties, Options, [])
    ]),
    pitia_model:prepare(#{
        name => maps:get(name, AST),
        variables => Vars,
        constants => Constants,
        init => InitExpr,
        next => NextExpr,
        invariants => Invs,
        monitors => Monitors,
        max_choices => maps:get(max_choices, Options, 1000)
    }).

next({op, <<"\\lor">>, Args, L}, AST, Env, Stack) ->
    {choice, [next(E, AST, Env, Stack) || E <- Args], L};
next({exists, Bindings, Body, L}, AST, Env, Stack) ->
    {Bs, E1} = bindings(Bindings, AST, Env, Stack, L),
    {exists, Bs, next(Body, AST, E1, Stack), L};
next({name, Name, L}, AST, Env, Stack) ->
    next({call, Name, [], L}, AST, Env, Stack);
next({call, Name, Args, L}, AST, Env, Stack) ->
    Actual = resolve_args(Args, AST, Env, Stack),
    Body = expand(Name, Actual, AST, Stack, L),
    {action, Name, Actual, Body, L};
next(E, _, _, _) ->
    fail(pitia_eval:location(E), unsupported_next).

resolve({always, E, L}, AST, Env, Stack) ->
    {always, resolve(E, AST, Env, Stack), L};
resolve({box, E, Subscript, L}, AST, Env, Stack) ->
    {box, resolve(E, AST, Env, Stack), resolve(Subscript, AST, Env, Stack), L};
resolve({lit, _, _} = E, _, _, _) ->
    E;
resolve({name, Name, L}, AST, Env, Stack) ->
    case maps:find(Name, Env) of
        {ok, Value} ->
            Value;
        error ->
            case lists:member(Name, maps:get(variables, AST) ++ maps:get(constants, AST)) of
                true -> {var, Name, L};
                false -> resolve({call, Name, [], L}, AST, Env, Stack)
            end
    end;
resolve({call, Name, Args, L}, AST, Env, Stack) ->
    Actual = resolve_args(Args, AST, Env, Stack),
    case maps:is_key(Name, maps:get(definitions, AST)) of
        true ->
            expand(Name, Actual, AST, Stack, L);
        false ->
            builtin(Name, AST) orelse fail(L, {unknown_operator, Name}),
            {op, Name, Actual, L}
    end;
resolve({op, Name, Args, L}, AST, Env, Stack) ->
    check_operator_import(Name, AST, L),
    {op, Name, [resolve(E, AST, Env, Stack) || E <- Args], L};
resolve(E, _, _, _) ->
    fail(pitia_eval:location(E), unsupported_expression).

expand(Name, Args, AST, Stack, L) ->
    lists:member(Name, Stack) andalso fail(L, {recursive_operator, Name}),
    Def = definition(Name, AST),
    Params = maps:get(params, Def),
    length(Params) =:= length(Args) orelse fail(L, {operator_arity, Name}),
    %% Lexical scope: free variables resolve in the definition's module, not its caller.
    resolve(maps:get(body, Def), AST, maps:from_list(lists:zip(Params, Args)), [Name | Stack]).

bindings(Bindings, AST, Env, Stack, L) ->
    lists:foldl(
        fun({Name, Domain}, {Bs, E}) ->
            Id = {Name, L},
            {Bs ++ [{Id, resolve(Domain, AST, E, Stack)}], E#{Name => {local, Id, L}}}
        end,
        {[], Env},
        Bindings
    ).

definition(Name, AST) ->
    case maps:find(Name, maps:get(definitions, AST)) of
        {ok, D} -> D;
        error -> fail(#{}, {unknown_operator, Name})
    end.

builtin(Name, AST) ->
    Imports = imports(AST),
    lists:member(Name, [<<"TRUE">>, <<"FALSE">>, <<"BOOLEAN">>]) orelse
        (lists:member(<<"Sequences">>, Imports) andalso
            lists:member(Name, [<<"Len">>, <<"Append">>, <<"Head">>, <<"Tail">>])) orelse
        (lists:member(<<"FiniteSets">>, Imports) andalso Name =:= <<"Cardinality">>) orelse
        (numeric(AST) andalso Name =:= <<"Nat">>) orelse
        (lists:member(<<"Integers">>, Imports) andalso Name =:= <<"Int">>).

imports(AST) -> maps:get(extends, AST).

resolve_args(Args, AST, Env, Stack) -> [resolve(E, AST, Env, Stack) || E <- Args].

numeric(AST) ->
    lists:any(
        fun(N) -> lists:member(N, maps:get(extends, AST)) end,
        standard_modules()
    ).

check_operator_import(Name, AST, L) ->
    case
        lists:member(Name, [
            <<"+">>,
            <<"-">>,
            <<"*">>,
            <<"%">>,
            <<"\\div">>,
            <<"..">>,
            <<"<">>,
            <<">">>,
            <<"\\leq">>,
            <<"\\geq">>
        ])
    of
        true -> numeric(AST) orelse fail(L, missing_numeric_module);
        false -> ok
    end.

fail(L, Reason) -> error({pitia, L#{kind => unsupported_spec, reason => Reason}}).

standard_modules() -> [<<"Naturals">>, <<"Integers">>, <<"Sequences">>, <<"FiniteSets">>].
