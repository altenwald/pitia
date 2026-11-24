-module(pitia_wrong_initial).
-export([start/1, call/3, observe/1, stop/1]).
start(Context) -> pitia_lifecycle_adapter:start(Context).
call(Handle, Name, Args) -> pitia_lifecycle_adapter:call(Handle, Name, Args).
observe(_) -> #{<<"queue">> => [99]}.
stop(Handle) -> pitia_lifecycle_adapter:stop(Handle).
