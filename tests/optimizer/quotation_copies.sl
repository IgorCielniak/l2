# At -O2 and -O3 a call of a word with a known quotation on top is a call of
# a copy of the word, in which the qcalls of its quotation are calls of the
# quotation's word.

import stdlib.sl
import arr.sl
import quot.sl
import math.sl
import gvars.sl

#down [*, a | b] -> [* | order]
word down swap - end
#inc3 [* | x] -> [* | y]
word inc3 3 + end noinline

#times-of [*, x, n | f] -> [* | y]
# f run n times on x: in a loop, past an early return.
word times-of
    with x n f in
        n @ 0 <= if -1 ret end
        x @ n @ for f @ qcall end
    end
end

#fours [*, x | f] -> [* | y]
# A constant loop (unrolled), a block of its own around another run.
word fours
    let x f in
        x 4 for f qcall end
        5 let y in f qcall y + end
    end
end

#tree [*, n | f] -> [* | sum]
# Calls itself with the quotation; breaks out of a loop.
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

#indexed [*, n | f] -> [* | sum]
# A named loop index and the quotation in the same loop.
word indexed
    let n f in 0 n for i in i f qcall + end end
end

#pass-on [*, x | f] -> [* | y]
# Only gives it to words that run it.
word pass-on let x f in x 2 f times-of f fours end end

#changed [*, x | f] -> [* | y]
# Its local is set: no copy.
word changed
    with x f in
        x @ f @ qcall
        q( 100 + ) f swap !
        f @ qcall
    end
end

#kept [*, x | f] -> [* | y]
# Only stores it: no copy either.
global g_kept
word kept let x f in f g_kept swap ! x end end

#shadow [*, x | f] -> [* | y]
# A block closed, then another with a local at the same place.
word shadow
    let x f in x f qcall end
    q( 1000 + ) let y g in y g qcall end
end

#show [*, a | n] -> [*]
word show let a n in n upto a swap cell@ puti 32 putc end end cr end

word main
    [ 5 3 9 1 7 2 8 6 4 0 5 3 11 19 17 12 18 10 13 16 15 14 ] 8 +
    let a in
        a 22 &cmp quot sort_by a 22 show
        a 22 &down quot sort_by a 22 show
        a 22 q( swap - ) sort_by a 22 show
        a 22 q( - ) sort_by a 22 show
        # (one with a cell is not known)
        a 22 1 q( with a b m in a @ b @ - m @ * end ) curry sort_by a 22 show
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
