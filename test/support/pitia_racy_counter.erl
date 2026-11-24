-module(pitia_racy_counter).
-export([start/1, call/3, observe/1, stop/1, postcondition/5]).
start(_) -> pitia_counter:start_mode(racy).
call(Pid, Name, Args) -> pitia_counter:call(Pid, Name, Args).
observe(Pid) -> pitia_counter:observe(Pid).
stop(Pid) -> pitia_counter:stop(Pid).
postcondition(Before, Name, Args, Result, After) ->
    pitia_counter:postcondition(Before, Name, Args, Result, After).
