import stdlib.sl

# Register bodies whose calls are all past a test: rbx/r14 are kept and
# the slots made only on the ways into that part (a base case returns
# without them), the values made before it copied there; callers keep
# their values in rbx/r14 across the calls either way.  Parts apart from
# each other get the frame each on their own ways in (a way between them
# without it), a short block returning that a part leaves to copied onto
# that way.

[* | n:int] -> [* | f:any]
word fibr dup 2 < if else dup 1 - fibr swap 2 - fibr + end end

# a loop before the part with the calls
[*, p:int | n:int] -> [* | s:any]
word skip_then_sum
    while dup 0 > over 3 % 0 != and do 1 - end
    dup 0 > if
        dup 1 - fibr swap fibr + +
    else
        +
    end
end noinline

# two ways into the part, the same value going to rbx on both
[*, a:int | b:int] -> [* | v:int]
word two_ways
    over 0 < if dup 7 > if 1 + else 2 + end else drop 0 swap end
    dup 10 < if drop else over fibr swap fibr * + end
end noinline

# two ways in passing different values
[*, a:int | b:int] -> [* | v:any]
word diff_ways
    dup 0 > if over else dup end
    dup 3 < if nip nip else fibr rot fibr rot + + end
end noinline

# many values across the calls (slots)
[* | n:int] -> [* | v:any]
word many
    dup 1 < if
    else
        dup 1 + over 2 + over 3 + over 4 + over 5 + over 6 +
        3 fibr drop
        + + + + + + 3 fibr +
    end
end noinline

# a caller keeping values in rbx/r14 across the calls
[* | n:int] -> [* | v:any]
word keep
    0 swap for r@ 7 % fibr + r@ many + end
end noinline

# two parts with calls: a base case calling on a rare way only, joining a
# short tail that returns (copied), and the recursive part
[*, acc:int | n:int] -> [* | v:any]
word digits
    dup 10 < if
        dup 7 == if swap fibr swap end
        +
    else
        dup 10 % swap 10 / rot swap digits +
    end
end noinline

word main
    20 fibr puti 32 putc 1 fibr puti 32 putc 0 fibr puti cr
    5 9 skip_then_sum puti 32 putc 5 0 skip_then_sum puti 32 putc 5 7 skip_then_sum puti cr
    -1 12 two_ways puti 32 putc -1 3 two_ways puti 32 putc 4 2 two_ways puti 32 putc 4 11 two_ways puti cr
    5 6 diff_ways puti 32 putc 2 1 diff_ways puti 32 putc -4 1 diff_ways puti 32 putc 11 9 diff_ways puti cr
    0 many puti 32 putc 5 many puti cr
    12 keep puti 32 putc 0 keep puti cr
    5 3 digits puti 32 putc 5 7 digits puti 32 putc 0 1234 digits puti 32 putc 3 77 digits puti 32 putc 9 707 digits puti cr
    0
end
