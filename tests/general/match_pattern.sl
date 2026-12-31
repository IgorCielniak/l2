# match_pattern.sl: patterns of a library in a match, beside the language's own.
import stdlib.sl
import lang/match_pattern.sl
import lang/match_name.sl
import regex.sl
import lang/is.sl

const BIG 1000

match-pattern re str str regex_matches?

[* | n:int] -> [* | bool]
word odd? 2 % 0 != end
match-pattern odd int odd?

[*, n:int, step:int | from:int] -> [* | bool]
word every? let n step from in n from >= n from - step % 0 == and end end
match-pattern every int int int every?

[*, text:ptr | len:int] -> [*]
word request
    match
        ["quit" | "exit" | starts "bye"] => "leave" puts
        [starts "GET "] when nip 6 > => "long get" puts
        [starts "GET " | starts "HEAD "] => "get" puts
        [re "^[0-9]+$"] => "number" puts
        [ends "!" | contains "??"] => "loud" puts
        [_] => "other" puts
    end
end

# only named patterns, no default: the value's two cells are dropped
[*, text:ptr | len:int] -> [*]
word only match [starts "a" | ends "z"] => "a or z" puts end end

[* | n:int] -> [*]
word number
    match
        [5] => "five" puts
        [below 0 | 7 | '0'..'9' | above BIG] => "odd one out" puts
        [odd] when 100 > => "odd over 100" puts
        [odd] => 1 match [below 3] => "small odd" puts [_] => end
        [every 10 20] => "ten" puts
        [_] => "even" puts
    end
end

# with match_name.sl: the name is after the pattern's arguments
[*, text:ptr | len:int] -> [*]
word named
    match
        [starts "GET " s] when s.len 6 > => s 4 - swap 4 + swap puts
        ["x" | starts "GET " s] => s puts
        [* s] => s.len puti cr
    end
end

[* | n:int] -> [* | int]
word away match [every 10 0 n] => n 10 / [above 50 n] => n [_] => -1 end end

word main
    "quit" request "bye now" request "GET /" request "GET /a/b" request "HEAD /" request
    "123" request "hey!" request "what??no" request "hm" request
    "abc" only "xyz" only "mm" only
    5 number -4 number 7 number 50 number 2000 number 101 number 3 number 4 number 40 number
    "GET /index" named "GET /" named "x" named "four" named
    30 away puti ' ' putc 55 away puti ' ' putc 7 away puti cr
    0
end
