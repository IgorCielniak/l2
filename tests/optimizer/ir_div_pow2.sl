import stdlib.sl

# -O3: a remainder and a quotient by a power of 2 or its negation, signed:
# x % 2^s is (x + bias) & (2^s - 1) - bias (bias 2^s - 1 when x < 0),
# x % -2^s the same, x / -2^s the negated x / 2^s; a dividend known to be
# 0 or more needs no bias; -2^31 (not an imm32 negated) is divided.

#m8 [* | x] -> [* | v]
word m8 8 % end noinline
#m2 [* | x] -> [* | v]
word m2 2 % end noinline
#mn8 [* | x] -> [* | v]
word mn8 -8 % end noinline
#dn8 [* | x] -> [* | v]
word dn8 -8 / end noinline
#dn2 [* | x] -> [* | v]
word dn2 -2 / end noinline
#mn2 [* | x] -> [* | v]
word mn2 -2 % end noinline
#dbig [* | x] -> [* | v]
word dbig -1073741824 / end noinline
#mbig [* | x] -> [* | v]
word mbig -1073741824 % end noinline
#mhuge [* | x] -> [* | v]
word mhuge -2147483648 % end noinline
#dpos [* | x] -> [* | v]
word dpos dup 0 < if drop 0 else -16 / end end noinline
#mpos [* | x] -> [* | v]
word mpos dup 0 < if drop 0 else -16 % end end noinline
#both [* | x] -> [* | v]
word both dup 8 % swap 8 / + end noinline
#many [*, a, b, c, d, e | f] -> [* | v]
word many with a b c d e f in a @ 8 % b @ 4 % + c @ -2 % + d @ 16 / + e @ -4 / + f @ 32 % + a @ * b @ + c @ + d @ + e @ + f @ + end end noinline
#t [* | x] -> [*]
word t
    with x in
        x @ m8 puti 32 putc x @ m2 puti 32 putc x @ mn8 puti 32 putc x @ dn8 puti 32 putc
        x @ dn2 puti 32 putc x @ mn2 puti 32 putc x @ dbig puti 32 putc x @ mbig puti 32 putc
        x @ mhuge puti 32 putc x @ dpos puti 32 putc x @ mpos puti 32 putc x @ both puti 32 putc
        x @ x @ 3 + x @ 5 - x @ 7 * x @ neg x @ 11 + many puti cr
    end
end
#main [*] -> [* | code]
word main
    -13 t 13 t 0 t -1 t 1 t 9223372036854775807 t -9223372036854775807 1 - t -4611686018427387904 t 4611686018427387903 t -1073741824 t 1073741825 t
    0
end
