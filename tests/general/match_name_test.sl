import stdlib.sl
import enum.sl
import match_name.sl
import gvars.sl

# Match clauses that name the value, in their body and in their guard.

const LIMIT 900

enum Color red green blue end
variant Shape
    case circle r
    case rect w h
end

global g_ran
#once [*] -> [* | n:int]
# A value that counts how often it is computed.
word once g_ran@ 1 + dup g_ran! end

#sgr [* | n:int] -> [* | r:int]
word sgr
    match
        [30..37 c] => c 29 -
        [40..47 c] => c 39 -
        [LIMIT c] => c
        [* c] when c LIMIT > c 1000 < and => c LIMIT -
        [* c] when c 0 < => -1
        [7] => 70
        [_ c] => c c *
    end
end

#names [* | n:int] -> [* | r:int]
# A name of its own in each clause, and one that is changed.
word names
    match
        [1 | 2 | 3 low] => low 10 *
        [* n] when n 2 % => n 1 + n! n
        ['a'..'z' | 'A'..'Z' ch:int] => ch 32 bxor
        [_ other] => other
    end
end

#outer [*, c:int | n:int] -> [* | r:int]
# A clause without a name still has the c around the match.
word outer let c n in n match [1 c] => c 100 + [_] => c end end end

#word-of [* | s:str] -> [* | r:int]
word word-of
    match
        ["yes" | "on" s] => s.len
        [* s:str] when s.len 5 > => s puts s.len
        [* s] when s "no" streq => 0
        [""] => -1
        [_ s] => s.ptr u8@
    end
end

#colour [* | c:Color] -> [* | r:int]
word colour
    match
        [Color.red c] => c 10 +
        [Color.green | Color.blue c] => c 20 +
    end
end

#area [* | s:Shape] -> [* | r:int]
# Inside a match on a variant.
word area
    match
        [Shape.circle r] => r match [0] => -1 [_ x] => x x * 3 * end
        [Shape.rect w h] => w match [1 w] => w h + [_ k] => k h * end
    end
end

#deep [* | n:int] -> [* | r:int]
word deep
    match
        [0 a] => a match [0 b] => a b + 7 + [_] => 1 end
        [* a] when a match [5 x] => x [_] => 0 end => 55
        [_ a] => a 1 - match [1] => 100 [_ b] => b a * match [_ a] => a end end
    end
end

#loops [*] -> [* | r:int]
# break, continue and ret in a clause.
word loops
    0 20 for i in
        i match
            [5 n] => n + continue
            [* n] when n 9 > => n + break
            [_ n] => n 3 % if n + end
        end
    end
    match [* n] when n 1000 > => 0 [_ n] => n ret end
end

inline word small match [1..9 n] => n [_] => 0 end end

word all
    33 sgr puti ' ' putc 47 sgr puti ' ' putc 900 sgr puti ' ' putc 950 sgr puti ' ' putc -4 sgr puti ' ' putc
    7 sgr puti ' ' putc 12 sgr puti cr
    3 names puti ' ' putc 9 names puti ' ' putc 'b' names puti ' ' putc 10 names puti cr
    5 1 outer puti ' ' putc 5 2 outer puti cr
    "on" word-of puti cr "abcdef" word-of puti cr "no" word-of puti cr "" word-of puti cr "A" word-of puti cr
    Color.red colour puti ' ' putc Color.blue colour puti cr
    0 Shape.circle area puti ' ' putc 2 Shape.circle area puti ' ' putc 1 5 Shape.rect area puti ' ' putc 3 5 Shape.rect area puti cr
    0 deep puti ' ' putc 5 deep puti ' ' putc 2 deep puti ' ' putc 6 deep puti cr
    loops puti cr
    7 small puti 12 small puti cr
    once match [_ n] => n n + puti end g_ran@ puti cr
end

word main all 0 end
