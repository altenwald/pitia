-module(pitia_model_tests).
-include_lib("eunit/include/eunit.hrl").

later_invariant_failure_test() ->
    Source =
        <<"---- MODULE Test ----\nEXTENDS Naturals\nVARIABLE x\n",
            "Init == x = 0\nStep == x' = x + 1\nNext == Step\nSmall == x < 2\n====">>,
    {ok, M} = pitia:compile_source(Source, #{invariants => [<<"Small">>]}),
    ?assertEqual([], pitia_model:invariants(M, #{<<"x">> => 1})),
    ?assertMatch([#{name := <<"Small">>}], pitia_model:invariants(M, #{<<"x">> => 2})).

choice_budget_test() ->
    Source =
        <<"---- MODULE Test ----\nEXTENDS Naturals\nVARIABLE x\n",
            "Init == x = 0\nSet(v, w) == x' = v + w\n",
            "Next == \\E v \\in 1..4, w \\in 1..4 : Set(v, w)\n====">>,
    ?assertMatch(
        {error, #{reason := choice_limit_exceeded}},
        pitia:compile_source(Source, #{max_choices => 5})
    ).

simultaneous_updates_test() ->
    Model = pitia_model:prepare(#{
        variables => [<<"x">>, <<"y">>],
        constants => #{},
        init => conjunction([eq(var(<<"x">>), lit(1)), eq(var(<<"y">>), lit(2))]),
        next =>
            {action, <<"Swap">>, [],
                conjunction([
                    eq(prime(<<"x">>), var(<<"y">>)), eq(prime(<<"y">>), var(<<"x">>))
                ]), #{}},
        invariants => [],
        max_choices => 100
    }),
    [#{state := Result}] = pitia_model:transitions(Model, maps:get(initial, Model)),
    ?assertEqual(#{<<"x">> => 2, <<"y">> => 1}, Result).

missing_update_test() ->
    ?assertError(
        {pitia, #{kind := unsupported_spec}},
        pitia_model:prepare(#{
            variables => [<<"x">>, <<"y">>],
            constants => #{},
            init => eq(var(<<"x">>), lit(0)),
            next => unused,
            invariants => [],
            max_choices => 100
        })
    ).

unsupported_temporal_operator_test() ->
    ?assertError(
        {pitia, #{reason := {unsupported_operator, <<"[]">>, 1}}},
        pitia_eval:validate({op, <<"[]">>, [lit(true)], #{line => 12}})
    ).

set_and_sequence_semantics_test() ->
    Values = [lit(2), lit(1), lit(2)],
    Set = {op, <<"$SetEnumerate">>, Values, #{}},
    ?assertEqual({set, [1, 2]}, pitia_eval:eval(Set, #{}, 100)),
    ?assertEqual(
        [2, 1, 2],
        pitia_eval:eval(
            {op, <<"$Tuple">>, Values, #{}}, #{}, 100
        )
    ).

guard_short_circuit_test() ->
    E = conjunction([lit(false), {op, <<"Head">>, [lit([])], #{}}]),
    ?assertEqual(false, pitia_eval:eval(E, #{}, 100)).

negative_division_test() ->
    ?assertEqual(-2, pitia_eval:eval({op, <<"\\div">>, [lit(-3), lit(2)], #{}}, #{}, 100)),
    ?assertEqual(1, pitia_eval:eval({op, <<"%">>, [lit(-3), lit(2)], #{}}, #{}, 100)).

range_limit_test() ->
    ?assertError({pitia, _}, pitia_eval:eval({op, <<"..">>, [lit(0), lit(100)], #{}}, #{}, 10)).

lit(V) -> {lit, V, #{}}.
var(N) -> {var, N, #{}}.
prime(N) -> {op, <<"'">>, [var(N)], #{}}.
eq(A, B) -> {op, <<"=">>, [A, B], #{}}.
conjunction(Es) -> {op, <<"$ConjList">>, Es, #{}}.
