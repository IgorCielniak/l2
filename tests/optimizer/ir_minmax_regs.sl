import stdlib.sl

# min/max with the result in the second operand's register (the operands
# the other way round), abs into its operand's own register or another,
# and values passed to a register call made in the registers it takes.

#mx [*, a | b] -> [* | v]
word mx swap 3 * swap 5 + max end noinline

#mn [*, a | b] -> [* | v]
word mn 2 * min end noinline

#umx [*, a | b] -> [* | v]
word umx 1 + umax end noinline

#ab [* | x] -> [* | v]
word ab abs end noinline

#ab2 [* | x] -> [*, v | x]
word ab2 dup 7 - abs swap end noinline

#callee [*, a, b | c] -> [* | v]
word callee rot - * end noinline

#caller [*, p | q] -> [* | v]
word caller over 2 * over max over 3 + rot callee end noinline

word main
    4 9 mx puti 32 putc 9 4 mx puti 32 putc -3 -20 mx puti cr
    4 9 mn puti 32 putc 9 4 mn puti 32 putc -3 -20 mn puti cr
    -1 5 umx puti 32 putc 5 -1 umx puti cr
    -5 ab puti 32 putc 5 ab puti 32 putc -9223372036854775807 ab puti cr
    3 ab2 puti 32 putc puti 32 putc 10 ab2 puti 32 putc puti cr
    5 2 caller puti 32 putc -5 2 caller puti cr
    0
end
