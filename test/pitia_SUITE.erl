-module(pitia_SUITE).
-export([all/0, model_from_test/1]).
all() -> [model_from_test].
model_from_test(_Config) ->
    Source =
        <<"---- MODULE Queue ----\nEXTENDS Naturals, Sequences\nVARIABLE queue\n",
            "Init == queue = <<>>\nEnqueue(x) == queue' = Append(queue, x)\n",
            "Next == \\E x \\in 0..3 : Enqueue(x)\n====">>,
    {ok, Model} = pitia:compile_source(Source, #{}),
    true = pitia:check(Model, pitia_queue, [{numtests, 50}, quiet]),
    ok.
