import stdlib.sl

# Bounds checks: y < 0 one way, then y >= n (n a constant) the same way
# (l2c -O3 makes them one unsigned test).  The edges: the least and the
# greatest cells, n itself, n of 0.

#clip [* | y] -> [* | v]
word clip dup 0 < if drop -1 else dup 10 >= if drop -1 end end end noinline

#clip0 [* | y] -> [* | v]
word clip0 dup 0 < if drop -1 else dup 0 >= if drop -2 end end end noinline

#in_grid [*, x | y] -> [* | flag]
word in_grid
    dup 0 < if 2drop 0 ret end
    dup 24 >= if 2drop 0 ret end
    drop dup 0 < if drop 0 ret end
    40 >= if 0 else 1 end
end noinline

word show clip puti 32 putc end

word main
    -5 show 0 show 9 show 10 show 11 show
    -9223372036854775807 1 - show 9223372036854775807 show cr
    -1 clip0 puti 32 putc 0 clip0 puti 32 putc 5 clip0 puti cr
    0 0 in_grid puti 39 23 in_grid puti 40 23 in_grid puti 39 24 in_grid puti
    -1 0 in_grid puti 0 -1 in_grid puti cr
    0
end
