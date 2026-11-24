-module(pitia_wrong_final_counter).
-export([start/1, call/3, observe/1, stop/1, postcondition/5]).
start(Context) -> pitia_counter:start(Context).
call(Pid, Name, Args) -> pitia_counter:call(Pid, Name, Args).
observe(Pid) ->
    #{<<"count">> := N} = pitia_counter:observe(Pid),
    #{<<"count">> => max(0, N - 1)}.
stop(Pid) -> pitia_counter:stop(Pid).
postcondition(Before, Name, Args, Result, After) ->
    pitia_counter:postcondition(Before, Name, Args, Result, After).
