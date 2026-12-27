import stdlib.sl
import short_circuit.sl

# and-if and or-if in compile-time code, in words both run, and in a macro.

#small? [* | n:int] -> [* | r:int]
word small? let n in n 0 > and-if n 10 < if 1 else 0 end end end end
#edge? [* | n:int] -> [* | r:int]
word edge? let n in n 0 == or-if n 9 == and-if n end end end end

#mid? [* | n:int] -> [* | r:int]
# (compile-only: its body is read on its own)
word mid? let n in n 1 > and-if n 9 < end end end compile-only

word at-parse
    1 mid? puti 2 mid? puti 9 mid? puti
    0 small? puti 5 small? puti 10 small? puti 0 edge? puti 9 edge? puti 4 edge? puti cr
    ct-parser-peek-name and-if 1 end puti cr
end immediate
word ct-parser-peek-name 0 ct-parser-peek dup nil? if drop 0 else token-lexeme "at-parse" string-equal? end end compile-only
at-parse
at-parse

macro safe-div (a b) `$b and-if $a $b / end` emit ;
macro when-one () match [one] => 0 or-if 1 end if `1` emit end [_] => end ;

word main
    0 small? puti 5 small? puti 10 small? puti 0 edge? puti 9 edge? puti 4 edge? puti cr
    safe-div 7 2 puti safe-div 7 0 puti when-one one puti cr
    0
end
