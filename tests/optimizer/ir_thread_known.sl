import stdlib.sl

# Joins that test what the ways into them settle: under -O3 a way whose
# test is known goes straight to where the join's branch would take it.

# a flag made by an if, then tested
#twice_tested [*, a | b] -> [* | c]
word twice_tested
    over 10 < if 1 else 0 end
    with a b flag in
        flag @ if a @ 2 * else b @ 3 * end
        flag @ if 7 + else 9 - end
    end
end noinline

# the value tested is read again past the join
#sign_scaled [* | x] -> [* | y]
word sign_scaled
    dup 0 < if neg 1 else 0 end
    if 100 + else 3 * end
end noinline

# nested tests of the same value
#classify [* | x] -> [* | c]
word classify
    dup 0 < if drop -1 else dup 100 > if drop 1 else drop 0 end end
    dup 0 == if drop 50 end
end noinline

# a loop that runs while a flag is set: the ways that clear it leave
#first_over [*, limit | n] -> [* | i]
word first_over
    0 1
    with limit n i ok in
        while ok @ i @ n @ < and do
            i @ i @ * limit @ > if ok 0 ! else i i @ 1 + ! end
        end
        ok @ if -1 else i @ end
    end
end noinline

# a join where one way's comparison is settled by a range above it
#bucket [* | x] -> [* | b]
word bucket
    dup 0 >= over 8 < and if 1 else 0 end
    swap 4 < if 10 else 20 end +
end noinline

# a grid's cells read with bounds tests, the row's tested again at each
# cell's join (the values dropped there aside)
#grid_get [*, g, x | y] -> [* | v]
word grid_get
    dup 0 < if 2drop drop 0
    else dup 3 >= if 2drop drop 0
    else over 0 < if 2drop drop 0
    else over 4 >= if 2drop drop 0
    else 4 * + 8 * + @
    end end end end
end

#row_sum [*, g, x | y] -> [* | s]
word row_sum
    with g x y in
        g @ x @ 1 - y @ grid_get
        g @ x @ y @ grid_get +
        g @ x @ 1 + y @ grid_get +
    end
end noinline

# the 3x3 cells around one summed: each join adds what its ways in read
# (made on them, where not 0) and tests the row again
#around [*, g, x | y] -> [* | s]
word around
    with g x y in
        g @ x @ 1 - y @ 1 - grid_get
        g @ x @ y @ 1 - grid_get +
        g @ x @ 1 + y @ 1 - grid_get +
        g @ x @ 1 - y @ grid_get +
        g @ x @ 1 + y @ grid_get +
        g @ x @ 1 - y @ 1 + grid_get +
        g @ x @ y @ 1 + grid_get +
        g @ x @ 1 + y @ 1 + grid_get +
    end
end noinline

# a join's sub, and, xor of what its ways in pass, then a test
#mixed [*, a | b] -> [* | v]
word mixed
    over 0 > if 5 else over 3 * end
    2 pick swap - over band 7 bxor
    over 10 > if 100 + else 1 - end
    nip nip
end noinline

# an operation of values made before the join, one of them the test the
# block above it ends with: it stays in the join
#reads_test [*, p, a | b] -> [* | c]
word reads_test not neg 2dup if 3 pick 7 ! end drop bxor nip end noinline

word main
    3 5 twice_tested puti cr
    20 5 twice_tested puti cr
    -7 sign_scaled puti cr
    7 sign_scaled puti cr
    0 sign_scaled puti cr
    -4 classify puti cr
    400 classify puti cr
    50 classify puti cr
    0 classify puti cr
    50 10 first_over puti cr
    50 5 first_over puti cr
    1000 40 first_over puti cr
    -3 bucket puti cr
    2 bucket puti cr
    6 bucket puti cr
    9 bucket puti cr
    96 alloc 12 for dup r@ 1 - 8 * + r@ ! end
    dup 1 1 row_sum puti 32 putc dup 0 0 row_sum puti 32 putc dup 3 2 row_sum puti 32 putc dup 1 3 row_sum puti 32 putc
    dup 2 -1 row_sum puti cr
    dup 1 1 around puti 32 putc dup 0 0 around puti 32 putc dup 3 2 around puti 32 putc dup 5 5 around puti cr 96 free
    4 20 mixed puti 32 putc -4 20 mixed puti 32 putc 4 3 mixed puti 32 putc -9 -9 mixed puti cr
    8 alloc dup 5 0 reads_test puti 32 putc dup @ puti 32 putc dup 0 ! dup 5 3 reads_test puti 32 putc dup @ puti cr 8 free
    0
end
