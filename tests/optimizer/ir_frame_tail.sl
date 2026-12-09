import stdlib.sl

# A word that gives another the address of its local, the call its last:
# not a jump in the SSA form (-O3), which would free the frame the local
# is kept in before the callee reads it.

#show [*, a | n] -> [*]
word show
    with a n in
        n @ puti 32 putc a @ @ puti cr
    end
end noinline

#pass [* | x] -> [*]
word pass
    with x in
        x 1 show
    end
end noinline

word main
    42 pass 7 pass
    0
end
