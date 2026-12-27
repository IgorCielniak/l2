import stdlib.sl

# r12's moves made later in the SSA form (-O3): into the next call's (the
# cells written before it renumbered), a register body's return (an early
# return moves r12 by nothing), the ways out of a block that only it leads
# to, a join (the ways in leaving another move make it, a branch's on a
# block of its own), a loop's head (its way back makes it again); not past
# a register call.

[*, a:any | b:any] -> [* | s:any]
:asm asum {
    mov rax, [r12]
    add r12, 8
    add [r12], rax
}
;

[* | int] -> [* | y:int]
word sq dup * end noinline

# a word on the stack (a pick it cannot know)
[*, a:int, b:int | n:int] -> [* | v:any]
word dyn pick nip nip end noinline

[*, int | y:int] -> [* | v:any]
word early
    over 0 == if nip ret end
    2dup asum sq swap 1 dyn +
end noinline

[*, int | y:int] -> [* | v:any]
word ways
    dup 0 > if 2dup asum 0 dyn nip elif over 10 < if sq 1 dyn else nip end
end noinline

# joins of ways that called and ways that did not
[*, int | y:int] -> [* | v:any]
word two_branches
    over 0 > if
        dup 0 > if 2dup asum 0 dyn else over 1 dyn end
    else
        over 5 < if dup 2 dyn else 2dup asum 1 dyn end
    end
    nip
end noinline

# a loop whose way in leaves a move, a call in it on some rounds
[*, int | n:int] -> [* | v:any]
word loop_in
    over 3 > if 2dup asum drop end
    0 swap for over + dup 1 band if 2dup asum 1 dyn end end nip
end noinline

word main
    0 5 early puti 32 putc 2 3 early puti 32 putc -1 4 early puti cr
    3 4 ways puti 32 putc 3 -4 ways puti 32 putc 30 -4 ways puti cr
    3 4 two_branches puti 32 putc 3 -4 two_branches puti 32 putc -3 4 two_branches puti 32 putc 7 9 two_branches puti cr
    5 4 loop_in puti 32 putc 1 6 loop_in puti 32 putc 2 0 loop_in puti cr
    0
end
