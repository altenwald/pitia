%% Native lexer for Pitia's supported TLA+ subset. All source names are binaries.
-module(pitia_lexer).
-export([tokens/2]).

tokens(Source, File) -> scan(unicode:characters_to_list(Source), File, 1, 1, []).

scan([], F, L, C, Acc) ->
    lists:reverse([{eof, location(F, L, C)} | Acc]);
scan([$-, $-, $-, $- | _] = Input, F, L, C, Acc) ->
    delimiter(Input, $-, <<"----">>, F, L, C, Acc);
scan([$=, $=, $=, $= | _] = Input, F, L, C, Acc) ->
    delimiter(Input, $=, <<"====">>, F, L, C, Acc);
scan([$\n | Rest], F, L, _, Acc) ->
    scan(Rest, F, L + 1, 1, Acc);
scan([Ch | Rest], F, L, C, Acc) when Ch =:= $\s; Ch =:= $\t; Ch =:= $\r ->
    scan(Rest, F, L, C + 1, Acc);
scan([$\\, $* | Rest], F, L, C, Acc) ->
    {_, Tail} = lists:splitwith(fun(Ch) -> Ch =/= $\n end, Rest),
    scan(Tail, F, L, C, Acc);
scan([$(, $* | Rest], F, L, C, Acc) ->
    {Tail, NewLine, NewCol} = comment(Rest, F, L, C + 2, 1),
    scan(Tail, F, NewLine, NewCol, Acc);
scan([$" | Rest], F, L, C, Acc) ->
    {Value, Tail, NewCol} = string(Rest, F, L, C + 1, []),
    scan(Tail, F, L, NewCol, [{string, Value, location(F, L, C)} | Acc]);
scan([Ch | _] = Input, F, L, C, Acc) when Ch >= $0, Ch =< $9 ->
    {Digits, Rest} = lists:splitwith(fun digit/1, Input),
    scan(
        Rest,
        F,
        L,
        C + length(Digits),
        [{integer, list_to_integer(Digits), location(F, L, C)} | Acc]
    );
scan([Ch | _] = Input, F, L, C, Acc) when
    Ch >= $a, Ch =< $z; Ch >= $A, Ch =< $Z; Ch =:= $_
->
    {Name, Rest} = lists:splitwith(fun identifier/1, Input),
    scan(
        Rest,
        F,
        L,
        C + length(Name),
        [{id, list_to_binary(Name), location(F, L, C)} | Acc]
    );
scan(Input, F, L, C, Acc) ->
    case [Op || Op <- operators(), lists:prefix(Op, Input)] of
        [Op | _] ->
            scan(
                lists:nthtail(length(Op), Input),
                F,
                L,
                C + length(Op),
                [{symbol, list_to_binary(Op), location(F, L, C)} | Acc]
            );
        [] ->
            fail(location(F, L, C), {unexpected_character, hd(Input)})
    end.

delimiter(Input, Character, Token, F, L, C, Acc) ->
    {Run, Rest} = lists:splitwith(fun(Ch) -> Ch =:= Character end, Input),
    scan(Rest, F, L, C + length(Run), [{symbol, Token, location(F, L, C)} | Acc]).

operators() ->
    [
        "----",
        "====",
        "==",
        "<<",
        ">>",
        "/\\",
        "\\/",
        "<=",
        ">=",
        "/=",
        "..",
        "\\notin",
        "\\in",
        "\\div",
        "\\E",
        "\\A",
        "\\o",
        "[]",
        "<>",
        "(",
        ")",
        "{",
        "}",
        "[",
        "]",
        ",",
        ":",
        "'",
        "=",
        "<",
        ">",
        "+",
        "-",
        "*",
        "%",
        "~"
    ].

comment([], F, L, C, _) -> fail(location(F, L, C), unterminated_comment);
comment([$(, $* | Rest], F, L, C, Depth) -> comment(Rest, F, L, C + 2, Depth + 1);
comment([$*, $) | Rest], _, L, C, 1) -> {Rest, L, C + 2};
comment([$*, $) | Rest], F, L, C, Depth) -> comment(Rest, F, L, C + 2, Depth - 1);
comment([$\n | Rest], F, L, _, Depth) -> comment(Rest, F, L + 1, 1, Depth);
comment([_ | Rest], F, L, C, Depth) -> comment(Rest, F, L, C + 1, Depth).

string([], F, L, C, _) ->
    fail(location(F, L, C), unterminated_string);
string([$" | Rest], _, _, C, Acc) ->
    {unicode:characters_to_binary(lists:reverse(Acc)), Rest, C + 1};
string([$\\, Ch | Rest], F, L, C, Acc) ->
    Value =
        case Ch of
            $n -> $\n;
            $t -> $\t;
            $r -> $\r;
            $" -> $";
            $\\ -> $\\;
            _ -> fail(location(F, L, C), invalid_string_escape)
        end,
    string(Rest, F, L, C + 2, [Value | Acc]);
string([$\n | _], F, L, C, _) ->
    fail(location(F, L, C), newline_in_string);
string([Ch | Rest], F, L, C, Acc) ->
    string(Rest, F, L, C + 1, [Ch | Acc]).

digit(Ch) -> Ch >= $0 andalso Ch =< $9.
identifier(Ch) ->
    digit(Ch) orelse (Ch >= $a andalso Ch =< $z) orelse
        (Ch >= $A andalso Ch =< $Z) orelse Ch =:= $_.
location(F, L, C) -> #{file => F, line => L, column => C}.
fail(L, Reason) -> error({pitia, L#{kind => syntax_error, reason => Reason}}).
