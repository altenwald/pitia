%% Find one serialization satisfying results, safety monitors AND the final state.
%% Preserve each worker's order; this is not a real-time linearizability checker.
-module(pitia_serial).
-export([check/4]).

check(State, Histories, Observed, Limit) ->
    case search(State, Histories, Observed, Limit) of
        {ok, Final, _} -> #{status => ok, final => Final};
        {none, _} -> #{status => no_matching_final_state};
        limit -> #{status => inconclusive, reason => serialization_limit}
    end.

search(#{state := Final}, Histories, Observed, Budget) when Histories =:= [] ->
    case is_map(Observed) andalso maps:with(maps:keys(Final), Observed) =:= Final of
        true -> {ok, Final, Budget};
        false -> {none, Budget}
    end;
search(State, Histories, Observed, Budget) ->
    Remaining = [H || H <- Histories, H =/= []],
    case Remaining of
        [] -> search(State, [], Observed, Budget);
        _ when Budget =:= 0 -> limit;
        _ -> choices(State, Remaining, Observed, Budget, 1)
    end.

choices(_, Histories, _, Budget, Index) when Index > length(Histories) -> {none, Budget};
choices(_, _, _, 0, _) ->
    limit;
choices(State, Histories, Observed, Budget, Index) ->
    [{{set, _, Call}, Result} | Tail] = lists:nth(Index, Histories),
    case pitia_parallel:postcondition(State, Call, Result) of
        false ->
            choices(State, Histories, Observed, Budget - 1, Index + 1);
        true ->
            Next = pitia_parallel:next_state(State, Result, Call),
            Updated = replace(Histories, Index, Tail),
            case search(Next, Updated, Observed, Budget - 1) of
                {none, Left} -> choices(State, Histories, Observed, Left, Index + 1);
                Result0 -> Result0
            end
    end.

replace([_ | Tail], 1, Value) -> [Value | Tail];
replace([Head | Tail], Index, Value) -> [Head | replace(Tail, Index - 1, Value)].
