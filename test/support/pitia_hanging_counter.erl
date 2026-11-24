-module(pitia_hanging_counter).
-export([start/1, call/3, observe/1, stop/1, postcondition/5]).
start(Context) ->
    {ok, Pid} = pitia_counter:start(Context),
    {ok, {Pid, self()}}.
call({_, Owner}, _, _) ->
    Owner ! {pitia_counter_worker, self()},
    receive
        never -> unreachable
    end.
observe({Pid, _}) -> pitia_counter:observe(Pid).
stop({Pid, Owner}) ->
    pitia_counter:stop(Pid),
    Owner ! {pitia_counter_stopped, Pid},
    ok.
postcondition(Before, Name, Args, Result, After) ->
    pitia_counter:postcondition(Before, Name, Args, Result, After).
