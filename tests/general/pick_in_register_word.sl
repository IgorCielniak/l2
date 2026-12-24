# A word with an effect comment that picks below its own cells (as fmt.sl's
# argument reader): -O3 gives it a register body, which must still see the
# caller's cells, with --leak-check too (whose :asm words stay calls).
import stdlib.sl
import fmt.sl

#arg-of [*, n, k | extra] -> [* | x]
# Cell k (0 the deepest) of n, extra cells above them.
word arg-of -rot - 1 - + pick end

word main
    10 20 30
    3 0 0 arg-of puti cr
    3 1 0 arg-of puti cr
    3 2 0 arg-of puti cr
    7 3 2 1 arg-of puti cr drop
    2drop drop
    5 7 "%d of %d\n" printf
    0
end
