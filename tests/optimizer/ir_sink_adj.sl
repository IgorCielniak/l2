import stdlib.sl

# r12's moves made later in the SSA form (-O3): into the next call's (the
# cells written before it renumbered), a register body's return (an early
# return moves r12 by nothing), the ways out of a block that only it leads
# to; not past a register call.

#asum [*, a | b] -> [* | s]
:asm asum {
    mov rax, [r12]
    add r12, 8
    add [r12], rax
}
;

#sq [* | x] -> [* | y]
word sq dup * end noinline

# a word on the stack (a pick it cannot know)
#dyn [*, a, b | n] -> [* | v]
word dyn pick nip nip end noinline

#early [*, x | y] -> [* | v]
word early
    over 0 == if nip ret end
    2dup asum sq swap 1 dyn +
end noinline

#ways [*, x | y] -> [* | v]
word ways
    dup 0 > if 2dup asum 0 dyn else over 10 < if sq 1 dyn else nip end end
end noinline

word main
    0 5 early puti 32 putc 2 3 early puti 32 putc -1 4 early puti cr
    3 4 ways puti 32 putc 3 -4 ways puti 32 putc 30 -4 ways puti cr
    0
end
