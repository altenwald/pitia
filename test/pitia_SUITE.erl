-module(pitia_SUITE).
-export([all/0, model_from_test/1, parallel_safety/1]).
all() -> [model_from_test, parallel_safety].
model_from_test(_Config) ->
    Source =
        <<"---- MODULE Queue ----\nEXTENDS Naturals, Sequences\nVARIABLE queue\n",
            "Init == queue = <<>>\nEnqueue(x) == queue' = Append(queue, x)\n",
            "Next == \\E x \\in 0..3 : Enqueue(x)\n====">>,
    {ok, Model} = pitia:compile_source(Source, #{}),
    true = pitia:check(Model, pitia_queue, [{numtests, 50}, quiet]),
    ok.

parallel_safety(_Config) ->
    Source =
        <<"---- MODULE Counter ----\nEXTENDS Naturals\nVARIABLE count\n",
            "Init == count = 0\nIncrement == count' = count + 1\nNext == Increment\n",
            "Safe == [][count' >= count]_count\n====">>,
    {ok, Model} = pitia:compile_source(Source, #{properties => [<<"Safe">>]}),
    true = pitia:check(Model, pitia_counter, #{mode => parallel}, [{numtests, 30}, quiet]),
    ok.
