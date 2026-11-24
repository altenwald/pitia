-module(pitia_monitor_tests).
-include_lib("eunit/include/eunit.hrl").

state_safety_test() ->
    M = model([<<"NonNegative">>]),
    ?assertMatch(
        #{status := prefix_safe, checked_states := 3},
        pitia:monitor(M, [state(0), state(1), state(2)])
    ),
    ?assertMatch(
        #{
            status := violated,
            index := 1,
            failures := [#{property := <<"NonNegative">>}]
        },
        pitia:monitor(M, [state(0), state(-1)])
    ).

action_safety_test() ->
    M = model([<<"Monotonic">>]),
    ?assertMatch(#{status := prefix_safe}, pitia:monitor(M, [state(0), state(0), state(2)])),
    ?assertMatch(
        #{status := violated, index := 2},
        pitia:monitor(M, [state(0), state(2), state(1)])
    ).

empty_and_single_state_test() ->
    M = model([<<"Monotonic">>]),
    ?assertMatch(#{status := inconclusive, reason := empty_trace}, pitia:monitor(M, [])),
    ?assertMatch(#{status := prefix_safe, checked_transitions := 0}, pitia:monitor(M, [state(0)])).

incomplete_state_test() ->
    ?assertMatch(
        #{status := error, reason := incomplete_state, index := 0},
        pitia:monitor(model([<<"NonNegative">>]), [#{}])
    ).

initial_failure_test() ->
    ?assertMatch(
        #{status := violated, index := 0},
        pitia:monitor(model([<<"NonNegative">>]), [state(-1)])
    ).

unselected_properties_test() ->
    ?assertMatch(
        #{status := error, reason := no_temporal_properties}, pitia:monitor(model([]), [state(0)])
    ).

reject_liveness_test() ->
    ?assertMatch(
        {error, #{kind := syntax_error}},
        source(<<"Eventually == <> (count = 3)">>, [<<"Eventually">>])
    ).

reject_nested_always_test() ->
    ?assertMatch(
        {error, #{reason := unsupported_temporal_formula}},
        source(<<"Nested == [][](count >= 0)">>, [<<"Nested">>])
    ).

reject_unboxed_action_test() ->
    ?assertMatch(
        {error, #{reason := action_requires_box}},
        source(<<"Bad == [](count' >= count)">>, [<<"Bad">>])
    ).

conjunction_test() ->
    {ok, M} = source(<<"Safe == [](count >= 0) /\\ [][count' >= count]_count">>, [<<"Safe">>]),
    ?assertMatch(#{status := violated}, pitia:monitor(M, [state(2), state(1)])).

prime_expression_test() ->
    {ok, M} = source(<<"Safe == [][(count + 1)' >= count]_count">>, [<<"Safe">>]),
    ?assertMatch(#{status := prefix_safe}, pitia:monitor(M, [state(2), state(1)])),
    ?assertMatch(#{status := violated}, pitia:monitor(M, [state(3), state(1)])).

boxed_stuttering_test() ->
    {ok, M} = source(<<"Safe == [][FALSE]_count">>, [<<"Safe">>]),
    ?assertMatch(#{status := prefix_safe}, pitia:monitor(M, [state(2), state(2)])),
    ?assertMatch(#{status := violated}, pitia:monitor(M, [state(2), state(3)])).

sequential_monitor_test() ->
    {ok, M} = source(<<"Small == [](count < 1)">>, [<<"Small">>]),
    ?assertMatch(
        #{status := {postcondition, false}, diagnostic := #{temporal := [_]}},
        pitia:replay(M, pitia_counter, [{<<"Increment">>, []}])
    ).

initial_execution_failure_test() ->
    {ok, M} = source(<<"Positive == [](count > 0)">>, [<<"Positive">>]),
    ?assertMatch(
        #{status := temporal_violation, index := 0},
        pitia:replay(M, pitia_counter, [])
    ),
    ?assertMatch(
        #{status := temporal_violation, index := 0},
        pitia:replay_parallel(M, pitia_counter, #{prefix => [], workers => [[], []]})
    ).

unchanged_tuple_test() ->
    {ok, M} = source(<<"vars == <<count>>\nSafe == [][UNCHANGED count]_vars">>, [<<"Safe">>]),
    ?assertMatch(#{status := prefix_safe}, pitia:monitor(M, [state(1), state(1)])),
    ?assertMatch(#{status := violated}, pitia:monitor(M, [state(1), state(2)])).

invalid_temporal_expressions_test() ->
    ?assertMatch(
        {error, #{reason := invalid_action_subscript}},
        source(<<"Safe == [][TRUE]_(0)">>, [<<"Safe">>])
    ),
    ?assertMatch(
        {error, #{reason := nested_prime}},
        source(<<"Safe == [][count'' = count]_count">>, [<<"Safe">>])
    ),
    {ok, M} = source(<<"Safe == []count">>, [<<"Safe">>]),
    ?assertMatch(
        #{status := error, diagnostic := #{reason := non_boolean_property}},
        pitia:monitor(M, [state(0)])
    ).

model(Properties) ->
    Path = filename:join(filename:dirname(?FILE), "fixtures/Counter.tla"),
    {ok, M} = pitia:compile(Path, #{properties => Properties}),
    M.
state(N) -> #{<<"count">> => N}.
source(Definition, Properties) ->
    pitia:compile_source(
        <<"---- MODULE C ----\nEXTENDS Naturals\nVARIABLE count\n",
            "Init == count = 0\nIncrement == count' = count + 1\nNext == Increment\n",
            Definition/binary, "\n====">>,
        #{properties => Properties}
    ).
