%% Pratt parser. Parenthesize nested action lists to make their scope explicit.
-module(pitia_parser).
-export([parse/2]).

parse(Source, File) ->
    T0 = pitia_lexer:tokens(Source, File),
    T1 = expect(<<"----">>, T0),
    T2 = expect(<<"MODULE">>, T1),
    {Name, T3} = identifier(T2),
    T4 = expect(<<"----">>, T3),
    declarations(T4, #{
        name => Name, variables => [], constants => [], extends => [], definitions => #{}
    }).

declarations([{symbol, <<"====">>, _}, {eof, _}], M) ->
    M;
declarations([{symbol, <<"----">>, _} | Rest], M) ->
    declarations(Rest, M);
declarations([{id, Keyword, _} | Rest], M) when
    Keyword =:= <<"VARIABLE">>;
    Keyword =:= <<"VARIABLES">>;
    Keyword =:= <<"CONSTANT">>;
    Keyword =:= <<"CONSTANTS">>;
    Keyword =:= <<"EXTENDS">>
->
    {Names, Tail} = names(Rest),
    Key =
        case Keyword of
            <<"VARIABLE", _/binary>> -> variables;
            <<"CONSTANT", _/binary>> -> constants;
            <<"EXTENDS">> -> extends
        end,
    declarations(Tail, M#{Key => maps:get(Key, M) ++ Names});
declarations([{id, Name, L} | Rest], M) ->
    {Params, T1} =
        case Rest of
            [{symbol, <<"(">>, _} | R] ->
                {Ps, R1} = names(R),
                {Ps, expect(<<")">>, R1)};
            _ ->
                {[], Rest}
        end,
    T2 = expect(<<"==">>, T1),
    {Body, Tail} = expression(T2, 0),
    Defs = maps:get(definitions, M),
    maps:is_key(Name, Defs) andalso fail(L, {duplicate_definition, Name}),
    length(Params) =:= length(lists:usort(Params)) orelse fail(L, duplicate_parameters),
    declarations(Tail, M#{
        definitions => Defs#{Name => #{params => Params, body => Body, location => L}}
    });
declarations([T | _], _) ->
    fail(token_location(T), expected_declaration_or_definition).

names(Tokens) ->
    {Name, Rest} = identifier(Tokens),
    case Rest of
        [{symbol, <<",">>, _} | Tail] ->
            {Others, End} = names(Tail),
            {[Name | Others], End};
        _ ->
            {[Name], Rest}
    end.

expression(Tokens, Min) ->
    {Left, Rest} = prefix(Tokens),
    infix(Left, Rest, Min).

prefix([{integer, Value, L} | Rest]) ->
    {{lit, Value, L}, Rest};
prefix([{string, Value, L} | Rest]) ->
    {{lit, Value, L}, Rest};
prefix([{id, <<"IF">>, L} | Rest]) ->
    {If, R1} = expression(Rest, 0),
    {Then, R2} = expression(expect(<<"THEN">>, R1), 0),
    {Else, R3} = expression(expect(<<"ELSE">>, R2), 0),
    {{op, <<"$IfThenElse">>, [If, Then, Else], L}, R3};
prefix([{id, <<"UNCHANGED">>, L} | Rest]) ->
    {Arg, Tail} = expression(Rest, 60),
    {{op, <<"UNCHANGED">>, [Arg], L}, Tail};
prefix([{id, Name, L}, {symbol, <<"(">>, _} | Rest]) ->
    {Args, Tail} = arguments(Rest, <<")">>),
    {{call, Name, Args, L}, Tail};
prefix([{id, Name, L} | Rest]) ->
    {{name, Name, L}, Rest};
prefix([{symbol, <<"[]">>, L} | Rest]) ->
    {E, Tail} = expression(Rest, 60),
    {{always, E, L}, Tail};
prefix([{symbol, <<"[">>, L} | Rest]) ->
    {E, R1} = expression(Rest, 0),
    {Subscript, R2} = subscript(expect(<<"]">>, R1)),
    {{box, E, Subscript, L}, R2};
prefix([{symbol, <<"(">>, _} | Rest]) ->
    {E, Tail} = expression(Rest, 0),
    {E, expect(<<")">>, Tail)};
prefix([{symbol, <<"<<">>, L} | Rest]) ->
    {Args, Tail} = arguments(Rest, <<">>">>),
    {{op, <<"$Tuple">>, Args, L}, Tail};
prefix([{symbol, <<"{">>, L} | Rest]) ->
    {Args, Tail} = arguments(Rest, <<"}">>),
    {{op, <<"$SetEnumerate">>, Args, L}, Tail};
prefix([{symbol, <<"\\E">>, L} | Rest]) ->
    {Bindings, R1} = bindings(Rest),
    {Body, R2} = expression(expect(<<":">>, R1), 0),
    {{exists, Bindings, Body, L}, R2};
prefix([{symbol, Op, _} | Rest]) when Op =:= <<"/\\">>; Op =:= <<"\\/">> ->
    {Prec, _} = precedence(Op),
    expression(Rest, Prec + 1);
prefix([{symbol, <<"~">>, L} | Rest]) ->
    {E, Tail} = expression(Rest, 60),
    {{op, <<"\\lnot">>, [E], L}, Tail};
prefix([{symbol, <<"-">>, L} | Rest]) ->
    {E, Tail} = expression(Rest, 60),
    {{op, <<"-">>, [{lit, 0, L}, E], L}, Tail};
prefix([T | _]) ->
    fail(token_location(T), {unsupported_expression, token_value(T)}).

infix(Left, [{symbol, <<"'">>, L} | Rest], Min) when Min =< 80 ->
    infix({op, <<"'">>, [Left], L}, Rest, Min);
infix(Left, [{symbol, Op, L} | Rest] = Tokens, Min) ->
    case precedence(Op) of
        {Prec, Name} when Prec >= Min ->
            {Right, Tail} = expression(Rest, Prec + 1),
            infix({op, Name, [Left, Right], L}, Tail, Min);
        _ ->
            {Left, Tokens}
    end;
infix(Left, Rest, _) ->
    {Left, Rest}.

precedence(<<"\\/">>) -> {10, <<"\\lor">>};
precedence(<<"/\\">>) -> {20, <<"\\land">>};
precedence(<<"=">>) -> {30, <<"=">>};
precedence(<<"/=">>) -> {30, <<"/=">>};
precedence(<<"<">>) -> {30, <<"<">>};
precedence(<<">">>) -> {30, <<">">>};
precedence(<<"<=">>) -> {30, <<"\\leq">>};
precedence(<<">=">>) -> {30, <<"\\geq">>};
precedence(<<"\\in">>) -> {30, <<"\\in">>};
precedence(<<"\\notin">>) -> {30, <<"\\notin">>};
precedence(<<"..">>) -> {35, <<"..">>};
precedence(Op) when Op =:= <<"+">>; Op =:= <<"-">>; Op =:= <<"\\o">> -> {40, Op};
precedence(Op) when Op =:= <<"*">>; Op =:= <<"%">>; Op =:= <<"\\div">> -> {50, Op};
precedence(_) -> none.

arguments([{symbol, End, _} | Rest], End) ->
    {[], Rest};
arguments(Tokens, End) ->
    {E, Rest} = expression(Tokens, 0),
    case Rest of
        [{symbol, <<",">>, _} | Tail] ->
            {Es, R1} = arguments(Tail, End),
            {[E | Es], R1};
        _ ->
            {[E], expect(End, Rest)}
    end.

bindings(Tokens) ->
    {Name, R1} = identifier(Tokens),
    {Domain, R2} = expression(expect(<<"\\in">>, R1), 0),
    case R2 of
        [{symbol, <<",">>, _} | Tail] ->
            {Others, R3} = bindings(Tail),
            {[{Name, Domain} | Others], R3};
        _ ->
            {[{Name, Domain}], R2}
    end.

expect(Value, [T | Rest]) ->
    case token_value(T) of
        Value -> Rest;
        Other -> fail(token_location(T), {expected, Value, got, Other})
    end.
identifier([{id, Name, _} | Rest]) -> {Name, Rest};
identifier([T | _]) -> fail(token_location(T), expected_identifier).
token_value({_, V, _}) -> V;
token_value({eof, _}) -> eof.
token_location(T) -> element(tuple_size(T), T).
fail(L, Reason) -> error({pitia, L#{kind => syntax_error, reason => Reason}}).

subscript([{id, <<"_">>, _} | Rest]) ->
    expression(Rest, 60);
subscript([{id, <<"_", Name/binary>>, L} | Rest]) when byte_size(Name) > 0 ->
    {{name, Name, L}, Rest};
subscript([T | _]) ->
    fail(token_location(T), expected_action_subscript).
