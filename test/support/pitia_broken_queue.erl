-module(pitia_broken_queue).
-export([start/1, call/3, observe/1, stop/1]).
start(_) -> gen_server:start_link(pitia_queue, broken, []).
call(Pid, Name, Args) -> pitia_queue:call(Pid, Name, Args).
observe(Pid) -> pitia_queue:observe(Pid).
stop(Pid) -> pitia_queue:stop(Pid).
