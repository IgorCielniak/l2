# NAME-! subtracts from a let local, or from a field by the local's name: `V n-!` is
# `n V - n!`.
import stdlib.sl
import float.sl
import str.sl

struct Tank
    field level int
    field heat float
end

# (in compile-time code)
[*] -> [*]
word early 10 let n in 3 n-! 1 1 + n-! "literal" n ct-op-emit end end compile-only immediate

[*] -> [*]
word locals
    10 let n in
        3 n-! n puti cr
        # (only the top value is taken)
        1 2 n-! puti 32 putc n puti cr
        n 1 - n-! n puti cr
        n n-! n puti cr
        -4 n-! n puti cr
    end
    1.5 let x in 0.25 x-! x fputln end
    100 let left in 5 for i in i left-! end left puti cr end
    "abcdef" let s:str in 2 s.len-! s puts end
    1 let n in defer 10 n-! n puti cr end 3 n-! n puti cr end
end

[*] -> [*]
word fields
    Tank.size alloc as Tank let t:Tank in
        7 t.level! 2 t.level-! t.level@ puti cr
        t.level@ t.level-! t.level@ puti cr
        2.0 t.heat! 0.5 t.heat-! t.heat@ fputln
        t Tank.size free
    end
end

[*] -> [* | code:int]
word main locals fields early puti cr 0 end
