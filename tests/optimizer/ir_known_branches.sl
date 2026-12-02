import stdlib.sl

# Branches the branches above them settle (l2c -O3 drops them): the same
# test again, the operands the other way round, and ranges of one value
# against constants (signed, unsigned, at their edges).

#repeat_test [* | x] -> [* | v]
word repeat_test
    dup 10 < if
        dup 5 < if drop 1 else 10 < if 2 else 3 end end
    else drop 4 end
end noinline

#mirrored [*, a | b] -> [* | v]
word mirrored
    2dup < if swap > if 1 else 2 end else 2drop 3 end
end noinline

#ranges [* | x] -> [* | v]
word ranges
    dup 0 < if drop -1 ret end
    dup 24 >= if drop -2 ret end
    # 0 <= x < 24 here
    dup 40 < if
        dup 0 >= if
            dup -1 > if 100 + else drop -3 end
        else drop -4 end
    else drop -5 end
end noinline

#below8 [* | x] -> [* | v]
word below8
    dup 8 u< if
        dup 0 >= if dup 7 <= if 50 + else drop -6 end else drop -7 end
    else
        drop -8
    end
end noinline

# a choice the test above settles (x is not -1: x stays x), and a branch
# on what it chose: on x, not on which way the choice went
#settled_choice [* | x] -> [* | v]
word settled_choice
    dup -1 > if
        dup -1 == if 100 + end
        if 1 else 2 end
    else
        drop 3
    end
end noinline

word main
    -3 repeat_test puti 32 putc 4 repeat_test puti 32 putc 5 repeat_test puti 32 putc 9 repeat_test puti 32 putc 10 repeat_test puti cr
    1 2 mirrored puti 32 putc 2 1 mirrored puti 32 putc 2 2 mirrored puti cr
    -1 ranges puti 32 putc 0 ranges puti 32 putc 23 ranges puti 32 putc 24 ranges puti
    32 putc -9223372036854775807 1 - ranges puti 32 putc 9223372036854775807 ranges puti cr
    0 below8 puti 32 putc 7 below8 puti 32 putc 8 below8 puti 32 putc -1 below8 puti cr
    0 settled_choice puti 32 putc 5 settled_choice puti 32 putc -1 settled_choice puti cr
    0
end
