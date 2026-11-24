-module(pitia_parallel_tests).
-include_lib("eunit/include/eunit.hrl").

counter_parallel_property_test_() ->
    {timeout, 30, fun() ->
        ?assertEqual(
            true,
            pitia:check(
                model(),
                pitia_counter,
                #{mode => parallel},
                [quiet, {numtests, 50}, {max_size, 15}]
            )
        )
    end}.

counter_parallel_replay_test() ->
    ?assertMatch(
        #{status := ok, observed := #{<<"count">> := 2}},
        pitia:replay_parallel(model(), pitia_counter, pair())
    ).

lost_update_test() ->
    ?assertMatch(
        #{status := no_possible_interleaving},
        pitia:replay_parallel(model(), pitia_racy_counter, pair())
    ).

lost_update_shrinks_test_() ->
    {timeout, 30, fun() ->
        ?assertEqual(
            false,
            pitia:check(
                model(),
                pitia_racy_counter,
                #{mode => parallel},
                [quiet, {numtests, 30}, {start_size, 5}, {max_size, 10}]
            )
        ),
        [Raw] = proper:counterexample(),
        #{prefix := Prefix, workers := Workers} = Actions = pitia:parallel_actions(Raw),
        ?assertEqual(2, length(Prefix) + lists:sum([length(W) || W <- Workers])),
        ?assertMatch(
            #{status := no_possible_interleaving},
            pitia:replay_parallel(model(), pitia_racy_counter, Actions)
        ),
        ?assertMatch(#{status := ok}, pitia:replay_parallel(model(), pitia_counter, Actions))
    end}.

queue_producers_test_() ->
    {timeout, 30, fun() ->
        {ok, M} = pitia:compile_source(
            <<"---- MODULE Producers ----\n",
                "EXTENDS Naturals, Sequences\nVARIABLE queue\nInit == queue = <<>>\n",
                "Enqueue(x) == queue' = Append(queue, x)\nNext == \\E x \\in 1..3 : Enqueue(x)\n",
                "Safe == [](Len(queue) >= 0)\n====">>,
            #{properties => [<<"Safe">>]}
        ),
        ?assertEqual(
            true,
            pitia:check(
                M,
                pitia_queue,
                #{mode => parallel},
                [quiet, {numtests, 30}, {max_size, 10}]
            )
        )
    end}.

quiescent_observation_test() ->
    %% The adapter refuses observation while calls are in progress.
    ?assertMatch(
        #{status := ok},
        pitia:replay_parallel(model(), pitia_counter, #{
            prefix => [{<<"Increment">>, []}],
            workers => [[{<<"Increment">>, []}], [{<<"Increment">>, []}]]
        })
    ).

required_result_contract_test() ->
    ?assertError(
        {missing_parallel_postcondition, pitia_broken_queue},
        pitia:property(model(), pitia_broken_queue, #{mode => parallel})
    ).

timeout_cleanup_test() ->
    Report = pitia:replay_parallel(model(), pitia_hanging_counter, pair(), #{timeout => 30}),
    ?assertMatch(#{status := timeout}, Report),
    receive
        {pitia_counter_stopped, Pid} -> ?assertNot(is_process_alive(Pid))
    after 1000 -> ?assert(false)
    end,
    assert_workers_stopped().

serialization_budget_test() ->
    ?assertMatch(
        #{status := inconclusive, reason := serialization_limit},
        pitia:replay_parallel(model(), pitia_counter, pair(), #{max_serializations => 1})
    ).

invalid_execution_options_test() ->
    ?assertError(
        {invalid_execution_option, timeout},
        pitia:property(model(), pitia_counter, #{mode => parallel, timeout => 0})
    ),
    ?assertError(
        {invalid_execution_option, typo},
        pitia:property(model(), pitia_counter, #{mode => parallel, typo => true})
    ),
    ?assertError(
        {invalid_execution_options, _},
        pitia:property(model(), pitia_counter, #{mode => wrong})
    ).

invalid_replay_test() ->
    ?assertError(invalid_parallel_testcase, pitia:replay_parallel(model(), pitia_counter, #{})),
    ?assertError(
        invalid_parallel_action,
        pitia:replay_parallel(
            model(),
            pitia_counter,
            #{prefix => [invalid], workers => [[], []]}
        )
    ).

empty_workers_test() ->
    ?assertMatch(
        #{status := ok, observed := #{<<"count">> := 0}},
        pitia:replay_parallel(model(), pitia_counter, #{prefix => [], workers => [[], []]})
    ).

final_state_mismatch_test() ->
    ?assertMatch(
        #{status := no_matching_final_state},
        pitia:replay_parallel(model(), pitia_wrong_final_counter, pair())
    ).

parallel_safety_test() ->
    {ok, M} = pitia:compile_source(
        <<"---- MODULE C ----\nEXTENDS Naturals\nVARIABLE count\n",
            "Init == count = 0\nIncrement == count' = count + 1\nNext == Increment\n",
            "Small == [](count < 2)\n====">>,
        #{properties => [<<"Small">>]}
    ),
    ?assertMatch(
        #{status := no_possible_interleaving},
        pitia:replay_parallel(M, pitia_counter, pair())
    ).

model() ->
    Path = filename:join(filename:dirname(?FILE), "fixtures/Counter.tla"),
    {ok, M} = pitia:compile(Path, #{properties => [<<"NonNegative">>, <<"Monotonic">>]}),
    M.
pair() -> #{prefix => [], workers => [[{<<"Increment">>, []}], [{<<"Increment">>, []}]]}.

assert_workers_stopped() ->
    receive
        {pitia_counter_worker, Pid} ->
            ?assertNot(is_process_alive(Pid)),
            assert_workers_stopped()
    after 0 -> ok
    end.
