-module(pitia_parser_tests).
-include_lib("eunit/include/eunit.hrl").

long_module_delimiters_test() ->
    ?assertMatch(
        {ok, _},
        pitia:compile_source(
            <<"---------------- MODULE Test ----------------\nVARIABLE x\n",
                "Init == x = 0\nStay == UNCHANGED x\nNext == Stay\n================">>,
            #{}
        )
    ).

initial_invariant_test() ->
    Source =
        <<"---- MODULE Test ----\nEXTENDS Naturals\nVARIABLE x\nInit == x = 1\n",
            "Stay == UNCHANGED x\nNext == Stay\nZero == x = 0\n====">>,
    ?assertMatch(
        {error, #{reason := {initial_invariant_failure, [_]}}},
        pitia:compile_source(Source, #{invariants => [<<"Zero">>]})
    ).

lexical_helper_test() ->
    Source =
        <<"---- MODULE Test ----\nVARIABLE x, y\nHelper == y\n", "Init == /\\ x = 0 /\\ y = 2\n",
            "Set(y) == /\\ x' = Helper /\\ UNCHANGED <<x, y>>\nNext == Set(7)\n====">>,
    %% Formal parameters cannot masquerade as state variables in UNCHANGED.
    ?assertMatch({error, #{reason := invalid_unchanged}}, pitia:compile_source(Source, #{})).

free_variable_scope_test() ->
    Source =
        <<"---- MODULE Test ----\nVARIABLE x\nCONSTANT y\nHelper == y\n",
            "Init == x = 0\nSet(y) == x' = Helper\nNext == Set(7)\n====">>,
    {ok, M} = pitia:compile_source(Source, #{constants => #{<<"y">> => 2}}),
    ?assertMatch([#{state := #{<<"x">> := 2}}], pitia_model:transitions(M, #{<<"x">> => 0})).

undeclared_symbol_test() ->
    ?assertMatch(
        {error, #{reason := {unknown_operator, <<"missing">>}}},
        compile(<<"Init == x = 0\nStep == x' = missing\nNext == Step">>)
    ).

unterminated_comment_test() ->
    ?assertMatch({error, #{reason := unterminated_comment}}, compile(<<"(* unfinished">>)).

bad_string_escape_test() ->
    ?assertMatch({error, #{reason := invalid_string_escape}}, compile(<<"Init == x = \"\\z\"">>)).

native_counter_test() ->
    {ok, M} = compile(<<"Init == x = 0\nStep == /\\ x < 3 /\\ x' = x + 1\nNext == Step">>),
    [#{state := State}] = pitia_model:transitions(M, #{<<"x">> => 0}),
    ?assertEqual(#{<<"x">> => 1}, State),
    ?assertEqual([], pitia_model:transitions(M, #{<<"x">> => 3})).

unchanged_test() ->
    {ok, M} = compile(<<"Init == x = 0\nIdle == UNCHANGED x\nNext == Idle">>),
    ?assertMatch([#{state := #{<<"x">> := 0}}], pitia_model:transitions(M, #{<<"x">> => 0})).

conditional_test() ->
    {ok, M} = compile(<<"Init == x = 0\nFlip == x' = IF x = 0 THEN 1 ELSE 0\nNext == Flip">>),
    ?assertMatch([#{state := #{<<"x">> := 1}}], pitia_model:transitions(M, #{<<"x">> => 0})).

comments_and_strings_test() ->
    {ok, M} = compile(
        <<"(* outer (* inner *) *) Init == x = \"a\\n\"\n",
            "Stay == UNCHANGED x \\* ignored\nNext == Stay">>
    ),
    ?assertEqual(#{<<"x">> => <<"a\n">>}, maps:get(initial, M)).

finite_set_domain_test() ->
    {ok, M} = compile(<<"Init == x = 0\nSet(v) == x' = v\nNext == \\E v \\in {1, 2} : Set(v)">>),
    ?assertEqual(2, length(pitia_model:transitions(M, #{<<"x">> => 0}))).

lexical_scope_test() ->
    {error, Diagnostic} = compile(
        <<"Helper == x\nInit == x = 0\nSet(x) == x' = Helper\n", "Next == \\E a \\in {7} : Set(a)">>
    ),
    %% A formal parameter shadows x even on the primed left-hand side: reject, never miscompile.
    ?assertMatch(#{reason := {incomplete_or_duplicate_updates, _, _}}, Diagnostic).

nonfinite_domain_test() ->
    ?assertMatch(
        {error, #{reason := non_finite_domain}},
        compile(<<"Init == x = 0\nSet(v) == x' = v\nNext == \\E v \\in Nat : Set(v)">>)
    ).

recursive_operator_test() ->
    ?assertMatch(
        {error, #{reason := {recursive_operator, <<"Loop">>}}},
        compile(<<"Loop == Loop\nInit == x = 0\nStep == x' = Loop\nNext == Step">>)
    ).

reject_temporal_test() ->
    ?assertMatch(
        {error, #{kind := unsupported_spec, line := 6}},
        compile(<<"Init == x = 0\nStep == x' = x\nNext == []Step">>)
    ).

duplicate_update_test() ->
    ?assertMatch(
        {error, #{reason := {incomplete_or_duplicate_updates, _, _}}},
        compile(<<"Init == x = 0\nStep == /\\ x' = 1 /\\ x' = 2\nNext == Step">>)
    ).

missing_update_test() ->
    ?assertMatch(
        {error, #{reason := {incomplete_or_duplicate_updates, _, _}}},
        compile(<<"Init == x = 0\nStep == x > 0\nNext == Step">>)
    ).

bad_syntax_location_test() ->
    ?assertMatch(
        {error, #{kind := syntax_error, file := <<"<memory>">>, line := 4}},
        compile(<<"Init == x = @\nNext == Init">>)
    ).

unknown_module_test() ->
    ?assertMatch(
        {error, #{reason := {unsupported_module, <<"Other">>}}},
        pitia:compile_source(
            <<"---- MODULE Test ----\nEXTENDS Other\nVARIABLE x\n",
                "Init == x = 0\nStep == UNCHANGED x\nNext == Step\n====">>,
            #{}
        )
    ).

compile(Body) ->
    pitia:compile_source(
        <<"---- MODULE Test ----\nEXTENDS Naturals\nVARIABLE x\n", Body/binary, "\n====">>, #{}
    ).
