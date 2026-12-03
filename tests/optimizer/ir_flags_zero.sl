import stdlib.sl

# A branch on x ^ 0 (or x + 0, x | 0, x - 0) left to the lowering (the
# folding of known values off: L2_IR_OFF in the meta file) does not read
# the flags of that instruction, which the assembly's peephole drops as
# doing nothing: the flags of what came before it (a min's compare) were
# read in its place.

#t_xor [* | x] -> [* | v]
word t_xor 0 2dup - dup min bxor match [0] => 100 [1 | 2] => 200 [_] => 300 end nip end noinline

#t_add [* | x] -> [* | v]
word t_add dup dup min 0 + if 1 else 2 end nip end noinline

#t_or [* | x] -> [* | v]
word t_or dup dup max 0 bor if 1 else 2 end nip end noinline

#t_sub [* | x] -> [* | v]
word t_sub dup dup min 0 - if 1 else 2 end nip end noinline

word main
    33 t_xor puti 32 putc 0 t_xor puti 32 putc 2 t_xor puti cr
    5 t_add puti 32 putc 0 t_add puti cr
    5 t_or puti 32 putc 0 t_or puti cr
    5 t_sub puti 32 putc 0 t_sub puti cr
    0
end
