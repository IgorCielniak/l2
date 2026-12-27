import stdlib.sl

# min/max with the result in the second operand's register (the operands
# the other way round), abs into its operand's own register or another, a
# choice of -x or x by x's sign as abs, and values passed to a register
# call made in the registers it takes.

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

# a choice of -x or x by x's sign: abs
#abs_lt [* | x] -> [* | v]
word abs_lt dup 0 < if neg end end noinline wrapping

#abs_ge [* | x] -> [* | v]
word abs_ge dup 0 >= if else neg end 1 + end noinline wrapping

#abs_gt_mirrored [* | x] -> [* | v]
word abs_gt_mirrored dup 0 swap < if else neg end end noinline

#not_abs [*, x | y] -> [* | v]
word not_abs over 0 < if nip neg else drop end end noinline

#callee [*, a, b | c] -> [* | v]
word callee rot - * end noinline

#caller [*, p | q] -> [*, p | v]
word caller over 2 * over max over 3 + rot callee end noinline

word main
    4 9 mx puti 32 putc 9 4 mx puti 32 putc -3 -20 mx puti cr
    4 9 mn puti 32 putc 9 4 mn puti 32 putc -3 -20 mn puti cr
    -1 5 umx puti 32 putc 5 -1 umx puti cr
    -5 ab puti 32 putc 5 ab puti 32 putc -9223372036854775807 ab puti cr
    3 ab2 puti 32 putc puti 32 putc 10 ab2 puti 32 putc puti cr
    5 2 caller puti 32 putc -5 2 caller puti cr
    -7 abs_lt puti 32 putc 7 abs_lt puti 32 putc 0 abs_lt puti 32 putc -9223372036854775807 1 - abs_lt puti cr
    -7 abs_ge puti 32 putc 7 abs_ge puti 32 putc 0 abs_ge puti cr
    -7 abs_gt_mirrored puti 32 putc 7 abs_gt_mirrored puti 32 putc 0 abs_gt_mirrored puti cr
    -7 3 not_abs puti 32 putc 7 3 not_abs puti cr
    0
end
