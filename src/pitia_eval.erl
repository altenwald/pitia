%% Evaluation of the explicitly supported, finite TLA+ expression subset.
-module(pitia_eval).
-export([eval/3, validate/1, location/1]).

eval({lit, Value, _}, _, _) ->
    Value;
eval({var, Name, L}, Env, _) ->
    lookup(Name, Env, L);
eval({local, Id, L}, Env, _) ->
    lookup({local, Id}, Env, L);
eval({op, <<"$IfThenElse">>, [If, Then, Else], _}, E, Limit) ->
    case eval(If, E, Limit) of
        true -> eval(Then, E, Limit);
        false -> eval(Else, E, Limit)
    end;
eval({op, Op, Args, _}, E, Limit) when Op =:= <<"\\land">>; Op =:= <<"$ConjList">> ->
    lists:all(fun(A) -> eval(A, E, Limit) end, Args);
eval({op, Op, Args, _}, E, Limit) when Op =:= <<"\\lor">>; Op =:= <<"$DisjList">> ->
    lists:any(fun(A) -> eval(A, E, Limit) end, Args);
eval({op, Op, Args, L}, E, Limit) ->
    Values = [eval(A, E, Limit) || A <- Args],
    try
        apply_op(Op, Values, Limit)
    catch
        error:Reason -> fail(L, {evaluation_error, Op, Reason})
    end.

validate({lit, _, _}) ->
    ok;
validate({var, _, _}) ->
    ok;
validate({local, _, _}) ->
    ok;
validate({op, Name, Args, L}) ->
    Arity = length(Args),
    (lists:member({Name, Arity}, supported()) orelse
        variadic(Name)) orelse
        fail(L, {unsupported_operator, Name, Arity}),
    lists:foreach(fun validate/1, Args).

variadic(Name) ->
    lists:member(Name, [<<"$Tuple">>, <<"$SetEnumerate">>, <<"$ConjList">>, <<"$DisjList">>]).

supported() ->
    [
        {<<"TRUE">>, 0},
        {<<"FALSE">>, 0},
        {<<"BOOLEAN">>, 0},
        {<<"Nat">>, 0},
        {<<"Int">>, 0},
        {<<"=">>, 2},
        {<<"/=">>, 2},
        {<<"<">>, 2},
        {<<">">>, 2},
        {<<"\\leq">>, 2},
        {<<"\\geq">>, 2},
        {<<"+">>, 2},
        {<<"-">>, 2},
        {<<"*">>, 2},
        {<<"\\div">>, 2},
        {<<"%">>, 2},
        {<<"..">>, 2},
        {<<"\\in">>, 2},
        {<<"\\notin">>, 2},
        {<<"\\lnot">>, 1},
        {<<"\\land">>, 2},
        {<<"\\lor">>, 2},
        {<<"$IfThenElse">>, 3},
        {<<"Len">>, 1},
        {<<"Append">>, 2},
        {<<"Head">>, 1},
        {<<"Tail">>, 1},
        {<<"\\o">>, 2},
        {<<"Cardinality">>, 1}
    ].

apply_op(<<"TRUE">>, [], _) ->
    true;
apply_op(<<"FALSE">>, [], _) ->
    false;
apply_op(<<"BOOLEAN">>, [], _) ->
    {set, [false, true]};
apply_op(<<"Nat">>, [], _) ->
    {domain, nat};
apply_op(<<"Int">>, [], _) ->
    {domain, int};
apply_op(<<"=">>, [A, B], _) ->
    A =:= B;
apply_op(<<"/=">>, [A, B], _) ->
    A =/= B;
apply_op(<<"<">>, [A, B], _) when is_integer(A), is_integer(B) -> A < B;
apply_op(<<">">>, [A, B], _) when is_integer(A), is_integer(B) -> A > B;
apply_op(<<"\\leq">>, [A, B], _) when is_integer(A), is_integer(B) -> A =< B;
apply_op(<<"\\geq">>, [A, B], _) when is_integer(A), is_integer(B) -> A >= B;
apply_op(<<"+">>, [A, B], _) when is_integer(A), is_integer(B) -> A + B;
apply_op(<<"-">>, [A, B], _) when is_integer(A), is_integer(B) -> A - B;
apply_op(<<"*">>, [A, B], _) when is_integer(A), is_integer(B) -> A * B;
apply_op(<<"\\div">>, [A, B], _) when is_integer(A), is_integer(B), B > 0 ->
    (A - ((A rem B + B) rem B)) div B;
apply_op(<<"%">>, [A, B], _) when is_integer(A), is_integer(B), B > 0 -> (A rem B + B) rem B;
apply_op(<<"..">>, [A, B], Limit) when is_integer(A), is_integer(B), B - A < Limit ->
    {set,
        case B < A of
            true -> [];
            false -> lists:seq(A, B)
        end};
apply_op(<<"$Tuple">>, Values, _) ->
    Values;
apply_op(<<"$SetEnumerate">>, Values, _) ->
    {set, lists:usort(Values)};
apply_op(<<"\\in">>, [Value, Domain], _) ->
    member(Value, Domain);
apply_op(<<"\\notin">>, [Value, Domain], _) ->
    not member(Value, Domain);
apply_op(<<"\\lnot">>, [Value], _) when is_boolean(Value) -> not Value;
apply_op(<<"Len">>, [Seq], _) ->
    length(Seq);
apply_op(<<"Append">>, [Seq, Value], _) when is_list(Seq) -> Seq ++ [Value];
apply_op(<<"Head">>, [Seq], _) ->
    hd(Seq);
apply_op(<<"Tail">>, [Seq], _) ->
    tl(Seq);
apply_op(<<"\\o">>, [A, B], _) when is_list(A), is_list(B) -> A ++ B;
apply_op(<<"Cardinality">>, [{set, Values}], _) ->
    length(Values).

member(V, {set, Values}) -> lists:member(V, Values);
member(V, {domain, nat}) -> is_integer(V) andalso V >= 0;
member(V, {domain, int}) -> is_integer(V).
lookup(Key, Env, L) ->
    case maps:find(Key, Env) of
        {ok, V} -> V;
        error -> fail(L, {unbound_variable, Key})
    end.
location(Expr) -> element(tuple_size(Expr), Expr).
fail(L, Reason) -> error({pitia, L#{kind => invalid_expression, reason => Reason}}).
