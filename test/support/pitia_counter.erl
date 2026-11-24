-module(pitia_counter).
-behaviour(gen_server).
-export([start/1, start_mode/1, call/3, observe/1, stop/1, postcondition/5]).
-export([init/1, handle_call/3, handle_cast/2, handle_info/2]).

start(_) -> start_mode(atomic).
start_mode(Mode) -> gen_server:start_link(?MODULE, Mode, []).
call(Pid, <<"Increment">>, []) ->
    Reply = gen_server:call(Pid, begin_increment),
    Result =
        case Reply of
            {atomic, Value} -> Value;
            {snapshot, Value} -> gen_server:call(Pid, {write, Value + 1})
        end,
    erlang:yield(),
    ok = gen_server:call(Pid, finish_increment),
    Result.
observe(Pid) ->
    {ok, Count} = gen_server:call(Pid, observe),
    #{<<"count">> => Count}.
stop(Pid) -> gen_server:stop(Pid).
postcondition(#{<<"count">> := Before}, <<"Increment">>, [], Result, _) -> Result =:= Before + 1.

init(Mode) -> {ok, #{mode => Mode, count => 0, active => 0, pending => []}}.
handle_call(
    begin_increment, From, #{mode := racy, count := N, pending := Pending, active := A} = S
) ->
    case Pending of
        [] ->
            erlang:send_after(10, self(), flush),
            {noreply, S#{pending => [{From, N}], active => A + 1}};
        _ ->
            lists:foreach(
                fun({Caller, Snapshot}) -> gen_server:reply(Caller, {snapshot, Snapshot}) end,
                [{From, N} | Pending]
            ),
            {noreply, S#{pending => [], active => A + 1}}
    end;
handle_call(begin_increment, _, #{count := N, active := A} = S) ->
    {reply, {atomic, N + 1}, S#{count => N + 1, active => A + 1}};
handle_call({write, N}, _, S) ->
    {reply, N, S#{count => N}};
handle_call(finish_increment, _, #{active := A} = S) ->
    {reply, ok, S#{active => A - 1}};
handle_call(observe, _, #{active := 0, count := N} = S) ->
    {reply, {ok, N}, S};
handle_call(observe, _, S) ->
    {reply, unsafe_observation, S}.
handle_cast(_, S) -> {noreply, S}.
handle_info(flush, #{pending := Pending} = S) ->
    lists:foreach(fun({Caller, N}) -> gen_server:reply(Caller, {snapshot, N}) end, Pending),
    {noreply, S#{pending => []}}.
