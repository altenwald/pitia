%% Safety monitoring of finite prefixes; no inference about an infinite suffix.
-module(pitia_monitor).
-export([compile/3, initial/2, step/3, trace/2]).

compile(Name, {op, <<"\\land">>, Args, _}, Vars) ->
    lists:append([compile(Name, E, Vars) || E <- Args]);
compile(Name, {always, {box, E, Subscript, _}, L}, Vars) ->
    Names = subscript(Subscript, Vars),
    Predicate = rewrite(E, Vars, action),
    pitia_eval:validate(Predicate),
    [
        #{
            property => Name,
            kind => action,
            predicate => Predicate,
            subscript => Names,
            location => L
        }
    ];
compile(Name, {always, E, L}, Vars) ->
    Predicate = rewrite(E, Vars, state),
    pitia_eval:validate(Predicate),
    [#{property => Name, kind => state, predicate => Predicate, location => L}];
compile(_, E, _) ->
    fail(pitia_eval:location(E), unsupported_temporal_formula).

initial(M, State) -> evaluate(M, State, State, state).
step(M, Before, After) -> evaluate(M, Before, After, all).

evaluate(M, Before, After, Mode) ->
    Constants = maps:get(constants, M),
    [
        maps:with([property, kind, location], P)
     || P <- maps:get(monitors, M, []),
        (Mode =:= all orelse maps:get(kind, P) =:= state),
        not holds(P, Before, After, Constants, maps:get(max_choices, M))
    ].

holds(#{kind := state, predicate := E}, _, After, Constants, Limit) ->
    boolean(pitia_eval:eval(E, maps:merge(Constants, After), Limit), E);
holds(#{kind := action, predicate := E, subscript := Vars}, Before, After, Constants, Limit) ->
    maps:with(Vars, Before) =:= maps:with(Vars, After) orelse
        boolean(
            pitia_eval:eval(
                E,
                maps:merge(
                    maps:merge(Constants, Before),
                    maps:from_list([{{next, K}, V} || {K, V} <- maps:to_list(After)])
                ),
                Limit
            ),
            E
        ).

trace(M, States) when is_list(States) ->
    case maps:get(monitors, M, []) of
        [] -> #{status => error, reason => no_temporal_properties};
        _ -> walk(M, States, undefined, 0)
    end;
trace(_, _) ->
    #{status => error, reason => invalid_trace}.

walk(_, [], _, 0) ->
    #{status => inconclusive, reason => empty_trace};
walk(_, [], _, Count) ->
    #{status => prefix_safe, checked_states => Count, checked_transitions => Count - 1};
walk(M, [State | Rest], Previous, Index) ->
    case complete(M, State) of
        false -> #{status => error, reason => incomplete_state, index => Index};
        true -> check_state(M, State, Rest, Previous, Index)
    end.

check_state(M, State, Rest, Previous, Index) ->
    try
        Failures =
            case Previous of
                undefined -> initial(M, State);
                _ -> step(M, Previous, State)
            end,
        case Failures of
            [] ->
                walk(M, Rest, State, Index + 1);
            _ ->
                #{
                    status => violated,
                    index => Index,
                    failures => Failures,
                    before => Previous,
                    state => State
                }
        end
    catch
        error:{pitia, Diagnostic} -> #{status => error, index => Index, diagnostic => Diagnostic}
    end.

complete(#{variables := Vars}, State) when is_map(State) ->
    lists:all(fun(V) -> maps:is_key(V, State) end, Vars);
complete(_, _) ->
    false.

rewrite({op, <<"'">>, [E], _}, Vars, action) ->
    rewrite(E, Vars, primed);
rewrite({op, <<"'">>, _, L}, _, state) ->
    fail(L, action_requires_box);
rewrite({op, <<"'">>, _, L}, _, primed) ->
    fail(L, nested_prime);
rewrite({op, <<"UNCHANGED">>, [E], L}, Vars, action) ->
    {op, <<"=">>, [rewrite(E, Vars, state), rewrite(E, Vars, primed)], L};
rewrite({var, Name, L}, Vars, primed) ->
    case lists:member(Name, Vars) of
        true -> {var, {next, Name}, L};
        false -> {var, Name, L}
    end;
rewrite({op, Name, Args, L}, Vars, Mode) ->
    {op, Name, [rewrite(E, Vars, Mode) || E <- Args], L};
rewrite({always, _, L}, _, _) ->
    fail(L, unsupported_temporal_formula);
rewrite({box, _, _, L}, _, _) ->
    fail(L, unsupported_temporal_formula);
rewrite(E, _, _) ->
    E.

subscript({var, Name, L}, Vars) ->
    lists:member(Name, Vars) orelse fail(L, invalid_action_subscript),
    [Name];
subscript({op, <<"$Tuple">>, Args, _}, Vars) ->
    lists:usort(lists:append([subscript(E, Vars) || E <- Args]));
subscript(E, _) ->
    fail(pitia_eval:location(E), invalid_action_subscript).

boolean(true, _) -> true;
boolean(false, _) -> false;
boolean(_, E) -> fail(pitia_eval:location(E), non_boolean_property).
fail(L, Reason) -> error({pitia, L#{kind => temporal_error, reason => Reason}}).
