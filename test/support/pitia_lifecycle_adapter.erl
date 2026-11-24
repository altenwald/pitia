-module(pitia_lifecycle_adapter).
-export([start/1, call/3, observe/1, stop/1]).
start(_) ->
    put(pitia_test_starts, count(pitia_test_starts) + 1),
    {ok, make_ref()}.
call(_, _, _) -> error(deliberate_failure).
observe(_) -> #{<<"queue">> => []}.
stop(_) ->
    put(pitia_test_stops, count(pitia_test_stops) + 1),
    ok.
count(Key) ->
    case get(Key) of
        undefined -> 0;
        N -> N
    end.
