import stdlib.sl

# A join's load of memory every way into it knows (loaded or stored there,
# nothing written since) but one that jumps there: that way loads it, the
# join takes it as a parameter (-O3).  A buffer's append (its length read
# before growing it, read again after the growth's call), both ways
# loading, a way storing the value, a way writing through another pointer
# (may be the same memory: loaded again), bytes.

# [data, len, cap]
#grow [* | b] -> [* | b]
word grow
    dup 16 + @ 2 * over 16 + swap !
    dup 8 + @ 1 + 0 == if 99 puti cr end
end noinline

#append [*, b | c] -> [* | b]
word append
    with b c in
        b @ 8 + @ 1 + b @ 16 + @ > if b @ grow drop end
        b @ @ b @ 8 + @ + c @ c!
        b @ 8 + b @ 8 + @ 1 + !
        b @
    end
end noinline

#both [*, p | f] -> [* | v]
word both
    with p f in
        f @ if p @ 8 + @ 1 + else p @ 8 + @ 2 * end
        p @ 8 + @ +
    end
end noinline

#stored [*, p | f] -> [* | v]
word stored
    with p f in
        f @ if p @ 8 + 7 ! else p @ 8 + @ drop end
        p @ 8 + @
    end
end noinline

#other [*, p, q | f] -> [* | v]
word other
    with p q f in
        p @ 8 + @ drop
        f @ if q @ 5 ! end
        p @ 8 + @
    end
end noinline

#bytes [*, p | f] -> [* | v]
word bytes
    with p f in
        p @ 2 + c@ drop
        f @ if p @ 3 + 9 c! else p @ 2 + 4 c! end
        p @ 2 + c@ 10 * p @ 3 + c@ +
    end
end noinline

word main
    24 alloc
    dup 4 alloc ! dup 8 + 0 ! dup 16 + 4 !
    10 for 97 r@ + append end
    dup 8 + @ puti 32 putc dup 16 + @ puti 32 putc dup @ 9 + c@ puti cr
    dup @ 16 free 24 free
    32 alloc
    dup 8 + 5 !
    dup 1 both puti 32 putc dup 0 both puti cr
    dup 1 stored puti 32 putc dup 8 + 6 ! dup 0 stored puti cr
    dup dup 8 + 1 other puti 32 putc dup 8 + 3 ! dup dup 0 other puti 32 putc
    dup dup 16 + 1 other puti cr
    dup 2 + 1 c! dup 3 + 2 c! dup 1 bytes puti 32 putc dup 0 bytes puti cr
    32 free
    0
end
