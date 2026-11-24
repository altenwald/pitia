-module(pitia_queue).
-behaviour(gen_server).
-export([start/1, call/3, observe/1, stop/1, postcondition/5]).
-export([init/1, handle_call/3, handle_cast/2]).

start(_) -> gen_server:start_link(?MODULE, correct, []).
call(Pid, <<"Enqueue">>, [Value]) -> gen_server:call(Pid, {enqueue, Value});
call(Pid, <<"Dequeue">>, []) -> gen_server:call(Pid, dequeue).
observe(Pid) -> #{<<"queue">> => gen_server:call(Pid, observe)}.
stop(Pid) -> gen_server:stop(Pid).
postcondition(_, <<"Enqueue">>, _, Result, _) -> Result =:= ok;
postcondition(#{<<"queue">> := [Head | _]}, <<"Dequeue">>, [], Result, _) -> Result =:= Head.
init(Mode) -> {ok, {Mode, []}}.
handle_call({enqueue, Value}, _, {Mode, Queue}) ->
    {reply, ok, {Mode, Queue ++ [Value]}};
handle_call(dequeue, _, {correct, [Head | Tail]}) ->
    {reply, Head, {correct, Tail}};
handle_call(dequeue, _, {broken, [Head | _] = Queue}) ->
    {reply, Head, {broken, lists:droplast(Queue)}};
handle_call(observe, _, {_, Queue} = State) ->
    {reply, Queue, State}.
handle_cast(_, State) -> {noreply, State}.
