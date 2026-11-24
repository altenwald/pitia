%% Bound a parallel run and stop registered call workers before stopping the SUT.
-module(pitia_session).
-export([run/4, call/3]).
%% DOWN must be consumed before resource teardown; these monitored local processes
%% have already finished or received an untrappable kill signal.
-elvis([
    {elvis_style, no_receive_without_timeout, #{
        ignore => [{pitia_session, bounded, 2}, {pitia_session, stop_worker, 1}]
    }}
]).

run(Model, Adapter, Timeout, Fun) ->
    try
        {ok, Handle} = pitia_adapter:start(Adapter, #{
            mode => parallel,
            constants => maps:get(constants, Model),
            initial => maps:get(initial, Model)
        }),
        started(Adapter, Handle, Timeout, Fun)
    catch
        Class:Reason:Stack ->
            #{
                status => exception,
                class => Class,
                reason => Reason,
                stacktrace => Stack
            }
    end.

started(Adapter, Handle, Timeout, Fun) ->
    Workers = ets:new(pitia_workers, [public, set]),
    Context = {Adapter, Handle, Workers},
    try
        bounded(fun() -> Fun(Context) end, Timeout)
    after
        finish(Context)
    end.

bounded(Fun, Timeout) ->
    Owner = self(),
    Ref = make_ref(),
    {Pid, Monitor} = spawn_monitor(fun() ->
        Result = capture(Fun),
        Owner ! {Ref, Result}
    end),
    receive
        {Ref, Result} ->
            receive
                {'DOWN', Monitor, process, Pid, _} -> Result
            end;
        {'DOWN', Monitor, process, Pid, Reason} ->
            #{status => worker_exit, reason => Reason}
    after Timeout ->
        exit(Pid, kill),
        receive
            {'DOWN', Monitor, process, Pid, _} -> ok
        end,
        receive
            {Ref, _} -> ok
        after 0 -> ok
        end,
        #{status => timeout, timeout => Timeout}
    end.

capture(Fun) ->
    try
        Fun()
    catch
        Class:Reason:Stack ->
            #{status => exception, class => Class, reason => Reason, stacktrace => Stack}
    end.

call({Adapter, Handle, Workers}, Name, Args) ->
    %% Register before touching the SUT. The owner retains the entry until teardown.
    true = ets:insert(Workers, {self()}),
    pitia_adapter:call(Adapter, Handle, Name, Args).

finish({Adapter, Handle, Workers}) ->
    lists:foreach(fun({Pid}) -> stop_worker(Pid) end, ets:tab2list(Workers)),
    try
        pitia_adapter:stop(Adapter, Handle)
    after
        ets:delete(Workers)
    end.

stop_worker(Pid) ->
    Ref = monitor(process, Pid),
    exit(Pid, kill),
    receive
        {'DOWN', Ref, process, Pid, _} -> ok
    end.
