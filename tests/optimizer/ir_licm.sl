import stdlib.sl

# Arithmetic on values made outside a loop with no calls is made once
# before it in the SSA form (-O3): a counted loop, a loop entered from a
# branch (a block of its own on the way in), the inner loop of two (on the
# outer's count), a choice between values one of which the loop makes (not
# moved), a loop run no times, a loop with a call (as it was).

[*, a:int, k:int | n:int] -> [* | s:any]
word sum3
    let a k n in
        0 n for a k 3 * + r@ + + end
    end
end noinline

[*, base:int, step:int | n:int] -> [* | s:any]
word upto
    let base step n in
        0 0 while dup n < do
            dup step 5 * base - band rot + swap
            1 +
        end drop
    end
end noinline

[*, w:int | h:int] -> [* | s:any]
word grid
    let w h in
        0 h for
            r@ 7 * w + 0 w for over r@ + + end nip +
        end
    end
end noinline

[*, a:int, b:int | n:int] -> [* | s:any]
word chosen
    let a b n in
        0 n for
            a b < if r@ else a b - end +
        end
    end
end noinline

[*, a:int | n:int] -> [* | s:any]
word called
    let a n in
        0 n for a 2 * r@ + abs + end
    end
end noinline

word main
    1 2 1000 sum3 puti 32 putc 1 2 0 sum3 puti 32 putc -5 4 3 sum3 puti cr
    3 2 10 upto puti 32 putc 3 2 0 upto puti 32 putc 0 -1 100 upto puti cr
    4 3 grid puti 32 putc 1 1 grid puti 32 putc 5 0 grid puti cr
    1 2 5 chosen puti 32 putc 9 2 5 chosen puti 32 putc 1 2 0 chosen puti cr
    -50 10 called puti 32 putc 3 4 called puti cr
    0
end
