# Ranges of characters in a match's patterns, `['0'..'9']`: in the program,
# in a macro's template, at compile time, and in the
# check that a match on an enum has all its members.
import stdlib.sl
import lang/enum.sl

[* | c:int] -> [* | s:str]
word kind
    match
        ['0'..'9'] => "digit"
        ['a'..'z' | 'A'..'Z' | '_'] => "letter"
        [' ' | '\t'..'\r'] => "space"
        ['!'..'.' | '/'] => "sign"
        [0x7f..'é'] => "high"
        ['ê'..300] => "higher"
        [_] => "other"
    end
end

# A guard, and a jump table's worth of cases.
[* | c:int] -> [* | n:int]
word hex
    match
        ['0'..'9'] => 0
        ['a' .. 'f'] when 'e' < => 1
        ['e'..'f'] => 2
        ['A'] => 3 ['B'] => 4 ['C'] => 5 ['D'] => 6 ['E'] => 7 ['F'] => 8
        [_] => -1
    end
end

# A macro's text has the pattern.
macro classify 0 `match ['a'..'e'] => 1 ['f'..'z'] => 2 [_] => 3 end` emit ;
[* | c:int] -> [* | n:int]
word vowels classify end

# At compile time: the tokens that follow.
macro token-kind 0
    match
        ['0'..'9'] => `"digit"` emit
        ['a'..'z' | 'A' .. 'Z'] => `"letter"` emit
        [0..9] => `"small number"` emit
        [*] => `"other"` emit
    end
;

enum Key tab 9 zero 48 one a 97 b end

# (all of them: no warning)
[* | k:Key] -> [* | n:int]
word known
    match
        [Key.tab] => 1
        ['0'..'9'] => 2
        [97 | 'b'] => 3
    end
end

word show write_buf " " write_buf end

word main
    "0" drop u8@ kind show 'q' kind show '_' kind show '\n' kind show '.' kind show '/' kind show
    'é' kind show 'ê' kind show 300 kind show 301 kind show 0 kind show cr
    '7' hex puti ' ' putc 'b' hex puti ' ' putc 'f' hex puti ' ' putc 'D' hex puti ' ' putc 'g' hex puti cr
    'c' vowels puti 'q' vowels puti '1' vowels puti cr
    token-kind '5' show token-kind 'x' show token-kind 5 show token-kind '-' show token-kind x show cr
    Key.one known puti Key.b known puti cr
    0
end
