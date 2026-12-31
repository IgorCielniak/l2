# At -O2 and -O3 a call of a word with a known quotation on top is a call of
# a copy of the word, in which the qcalls of its quotation are calls of the
# quotation's word.

import stdlib.sl
import arr.sl
import lang/quot.sl
import math.sl
import lang/gvars.sl

[*, a:any | b:any] -> [* | order:any]
word down swap - end
[* | int] -> [* | y:int]
word inc3 3 + end noinline

# f run n times on x: in a loop, past an early return.
[*, x:any, n:int | f:any] -> [* | y:any]
word times-of
    let x n f in
        n 0 <= if -1 ret end
        x n for f qcall end
    end
end

# A constant loop (unrolled), a block of its own around another run.
[*, any | f:any] -> [* | y:any]
word fours
    let x f in
        x 4 for f qcall end
        5 let y in f qcall y + end
    end
end

# Calls itself with the quotation; breaks out of a loop.
[*, n:int | f:any] -> [* | sum:any]
word tree
    let n f in
        n 1 <= if 1 f qcall ret end
        0
        begin
            n 1 - f tree +
            dup 40 > if break end
            1 +
        again
    end
end

# A named loop index and the quotation in the same loop.
[*, n:int | f:any] -> [* | sum:any]
word indexed
    let n f in 0 n for i in i f qcall + end end
end

# Only gives it to words that run it.
[*, any | f:any] -> [* | y:any]
word pass-on let x f in x 2 f times-of f fours end end

# Its local is set: no copy.
[*, any | f:any] -> [* | y:any]
word changed
    let x f in
        x f qcall
        q( 100 + ) f!
        f qcall
    end
end

# Only stores it: no copy either.
global g_kept
[*, a | f:any] -> [* | a]
word kept let x f in f g_kept swap ! x end end

# A block closed, then another with a local at the same place.
[*, any | f:any] -> [* | y:any]
word shadow
    let x f in x f qcall end
    q( 1000 + ) let y g in y g qcall end
end

[*, a:ptr | n:int] -> [*]
word show let a n in n for j in j a swap cell@ puti 32 putc end end cr end

word main
    [ 5 3 9 1 7 2 8 6 4 0 5 3 11 19 17 12 18 10 13 16 15 14 ] 8 +
    let a in
        a 22 &cmp quot sort_by a 22 show
        a 22 &down quot sort_by a 22 show
        a 22 q( swap - ) sort_by a 22 show
        a 22 q( - ) sort_by a 22 show
        # (one with a cell is not known)
        a 22 1 q( let a b m in a b - m * end ) curry sort_by a 22 show
        a 8 - 23 8 * free
    end
    1 5 &inc3 quot times-of puti cr
    1 0 &inc3 quot times-of puti cr
    1 argc q( 2 * ) times-of puti cr
    1 q( 2 * ) fours puti cr
    3 &inc3 quot fours puti cr
    4 q( 1 + ) tree puti cr
    6 q( dup * ) indexed puti cr
    2 &inc3 quot pass-on puti cr
    2 q( 7 * ) changed puti cr
    2 q( 7 * ) kept puti cr
    5 g_kept @ qcall puti cr
    3 q( 7 * ) shadow puti cr
    0
end
