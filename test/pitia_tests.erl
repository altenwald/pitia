-module(pitia_tests).
-include_lib("eunit/include/eunit.hrl").

initial_state_cleanup_test() ->
    erase(pitia_test_stops),
    ?assertMatch(
        #{status := initial_state_mismatch},
        pitia:replay(queue_model(), pitia_wrong_initial, [])
    ),
    ?assertEqual(1, get(pitia_test_stops)).

terminal_state_test() ->
    {ok, M} = pitia:compile(fixture(), #{constants => #{<<"Capacity">> => 0}}),
    ?assertEqual(true, pitia:check(M, pitia_queue, [{numtests, 20}, quiet])).

queue_property_test_() ->
    {timeout, 30, fun() ->
        M = queue_model(),
        ?assertEqual(true, pitia:check(M, pitia_queue, [{numtests, 150}, {max_size, 35}, quiet]))
    end}.

broken_queue_shrinks_test_() ->
    {timeout, 30, fun() ->
        M = queue_model(),
        ?assertEqual(
            false,
            pitia:check(
                M,
                pitia_broken_queue,
                [{numtests, 200}, {start_size, 15}, {max_size, 35}, quiet]
            )
        ),
        [Commands] = proper:counterexample(),
        Actions = [
            {Name, Args}
         || {set, _, {call, pitia_statem, execute, [Name, Args]}} <- Commands
        ],
        ?assertEqual(3, length(Actions)),
        ?assertMatch(
            #{status := {postcondition, false}}, pitia:replay(M, pitia_broken_queue, Actions)
        ),
        ?assertMatch(#{status := ok}, pitia:replay(M, pitia_queue, Actions))
    end}.

compile_and_replay_test() ->
    M = queue_model(),
    ?assertEqual(#{<<"queue">> => []}, maps:get(initial, M)),
    Actions = [{<<"Enqueue">>, [1]}, {<<"Enqueue">>, [2]}, {<<"Dequeue">>, []}],
    ?assertMatch(
        #{status := ok, final := #{<<"queue">> := [2]}}, pitia:replay(M, pitia_queue, Actions)
    ),
    ?assertMatch(
        #{
            diagnostic := #{
                expected := #{<<"queue">> := [2]},
                observed := #{<<"queue">> := [1]}
            }
        },
        pitia:replay(M, pitia_broken_queue, Actions)
    ).

cleanup_after_exception_test() ->
    erase(pitia_test_starts),
    erase(pitia_test_stops),
    _ = pitia:replay(queue_model(), pitia_lifecycle_adapter, [{<<"Enqueue">>, [1]}]),
    ?assertEqual(1, get(pitia_test_starts)),
    ?assertEqual(1, get(pitia_test_stops)),
    ?assertEqual(undefined, get(pitia_execution)).

invalid_sequence_test() ->
    ?assertMatch(
        #{status := {precondition, false}},
        pitia:replay(queue_model(), pitia_queue, [{<<"Dequeue">>, []}])
    ).

parallel_models_test() ->
    Parent = self(),
    Refs = [spawn_check(Parent, N) || N <- [1, 2, 3, 4]],
    [
        ?assert(
            receive
                {Ref, Result} -> Result
            after 10000 -> false
            end
        )
     || Ref <- Refs
    ].

missing_constant_test() ->
    ?assertMatch(
        {error, #{reason := {missing_constant, <<"Capacity">>}}}, pitia:compile(fixture())
    ).

unknown_option_test() ->
    ?assertMatch({error, #{kind := invalid_option}}, pitia:compile_source(<<>>, #{typo => true})).

file_error_test() ->
    ?assertMatch({error, #{kind := file_error}}, pitia:compile("no-such-spec.tla")).

queue_model() ->
    {ok, M} = pitia:compile(fixture(), #{
        constants => #{<<"Capacity">> => 3}, invariants => [<<"Bounded">>]
    }),
    M.
fixture() -> filename:join(filename:dirname(?FILE), "fixtures/Queue.tla").

spawn_check(Parent, N) ->
    Ref = make_ref(),
    spawn(fun() ->
        {ok, M} = pitia:compile(fixture(), #{constants => #{<<"Capacity">> => N}}),
        Parent ! {Ref, pitia:check(M, pitia_queue, [{numtests, 30}, quiet])}
    end),
    Ref.
