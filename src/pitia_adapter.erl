%% Implement these callbacks in Erlang or Elixir to connect a model to the SUT.
-module(pitia_adapter).
-export([start/2, call/4, observe/2, stop/2, postcondition/6]).
-export_type([state/0]).
-type state() :: #{binary() => term()}.
-callback start(map()) -> {ok, term()}.
-callback call(term(), binary(), [term()]) -> term().
-callback observe(term()) -> state().
-callback stop(term()) -> term().
-callback postcondition(state(), binary(), [term()], term(), state()) -> boolean().
%% Optional only for sequential execution; parallel checking requires a pure contract.
-optional_callbacks([postcondition/5]).

start(Adapter, Context) -> Adapter:start(Context).
call(Adapter, Handle, Name, Args) -> Adapter:call(Handle, Name, Args).
observe(Adapter, Handle) -> Adapter:observe(Handle).
stop(Adapter, Handle) -> Adapter:stop(Handle).
postcondition(Adapter, Before, Name, Args, Result, After) ->
    Adapter:postcondition(Before, Name, Args, Result, After).
