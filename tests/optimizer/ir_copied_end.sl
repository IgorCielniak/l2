import stdlib.sl

# -O3: only the way of ends that calls has a frame, and the end after the if is
# copied into it.  The two results of each u/mod in the copy were the
# first one's: they stayed in the registers that the next u/mod changes.

[*, p:ptr | n:int] -> [* | r:int]
word far-off
    let p n in p @ n + 0 for end end
end noinline wrapping

[*, a:int, b:int, p:ptr | n:int] -> [*, q:int, r:int | s:int]
word ends
    let a b p n in
        n 100 > if
            a b + a b * a b bxor a 3 * b 7 *
            let c d e f g in
                p c far-off a+!
                p a far-off c + d + e bxor f + g bxor b+!
            end
        end
        b 1000 u/mod a 77 u/mod +
    end
end noinline wrapping

word main
    8 alloc
    let p in
        p 1000 !
        5 70000 p 3 ends puti 32 putc puti 32 putc puti cr
        5 70000 p 300 ends puti 32 putc puti 32 putc puti cr
        p 8 free
    end
    0
end
