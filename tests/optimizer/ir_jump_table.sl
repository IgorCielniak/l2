import stdlib.sl

# A dense match or if/elif chain on one value is a jump table in the SSA
# form (-O3): values below, above and in the holes of the table, negative
# ones, a value tested twice (the first counts), clauses that share code.

[* | n:int] -> [* | r:int]
word name
    match
        [0] => 100
        [1] => 111
        [2 | 3] => 123
        [5] => 155
        [6] => 166
        [7] => 177
        [_] => -1
    end
end noinline

[* | n:int] -> [* | r:int]
word chain
    let n in
        n -3 == if 1
        elif n -2 == if 2
        elif n -1 == if 3
        elif n 0 == if 4
        elif n 1 == if 5
        elif n -2 == if 6
        elif n 3 == if n 2 *
        else n 1000 + end
    end
end noinline

# (in a loop, each clause going on to the next round)
[* | n:int] -> [* | s:any]
word steps
    0 swap for
        r@ 6 %
        dup 0 == if drop 1 +
        elif dup 1 == if drop 2 *
        elif dup 2 == if drop 3 -
        elif dup 3 == if drop 5 bxor
        elif dup 4 == if drop 7 +
        else drop 1 bxor end
    end
end noinline

word main
    -2 12 for r@ 3 - name puti cr end drop
    12 for r@ 6 - chain puti cr end
    0x7fffffffffffffff name puti cr
    0x7fffffffffffffff neg 1 - chain puti cr
    40 steps puti cr
    0
end
