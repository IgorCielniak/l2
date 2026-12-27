import stdlib.sl

# Values living across calls in registers stored before the calls rather
# than when made, in the SSA form (-O3): a call on a branch seldom taken in
# a loop, calls on both arms of an if, two calls one after the other, a
# call in a loop the value is made outside of (stored when made), a
# syscall, and a value read after two calls with no read between.

[* | int] -> [* | y:int]
word slow 3 * 1 + end noinline

[* | n:int] -> [* | sum:any]
word rare
    0 swap for
        r@ 2 * r@ 7 % 0 == if slow end
        r@ 1 + + +
    end
end noinline

# more values living across the seldom made call than rbx and r14 hold
[* | n:int] -> [* | v:any]
word many
    0 0 0 3 pick for
        r@ 5 % 0 == if slow end
        r@ +
        swap r@ 2 * + swap
        rot r@ 3 * + rot rot
    end
    + + nip
end noinline

[*, int | f:int] -> [* | v:int]
word arms
    over 5 + swap if slow else 2 * slow end +
end noinline

[* | int] -> [* | v:int]
word seq dup 9 + over slow drop slow + end noinline

[*, int | n:int] -> [* | v:any]
word outside
    over 11 * swap 0 swap for over slow + end nip +
end noinline

[* | int] -> [* | v:int]
word sys dup 4 + 33 putc 10 putc + end noinline

[* | int] -> [* | v:int]
word twice dup 6 * over slow over slow + + nip end noinline

word main
    20 rare puti cr
    12 many puti cr
    4 1 arms puti 32 putc 4 0 arms puti cr
    5 seq puti cr
    3 4 outside puti cr
    8 sys puti cr
    2 twice puti cr
    0
end
