import stdlib.sl
import math.sl
import arr.sl
import rand.sl
import lang/gvars.sl
# gcd and isqrt: numbers of every size, squares and their neighbours, the edges, as a hash
global H
[* | x:int] -> [*]
word mix H @ bxor 1099511628211 * dup 29 shr bxor H! end
wrapping
word main
    RNG_SIZE alloc 11 xs64_init let r in
        20000 for
            r rng_next r 64 rng_below shr let a in
                r rng_next r 64 rng_below shr let b in
                    a b gcd mix
                    r 1000 rng_below let c in a c * b c * gcd mix a c gcd mix end
                    a isqrt mix
                    a isqrt dup * dup isqrt mix dup 1 - isqrt mix 1 + isqrt mix
                end
            end
        end
        [0 1 2 3 4 -1 -2 0x7fffffffffffffff 0x8000000000000000 0x8000000000000001 0xfffffffe00000000 0xfffffffe00000001 0xfffffffe00000002 0x3fffffff00000001 0x3fffffff00000000] let edges in
            edges as Arr(int) foreach let a in
                a isqrt mix
                edges as Arr(int) foreach let b in a b gcd mix end end
            end end
            edges arr_free
        end
        r RNG_SIZE free
    end
    H @ putu cr
    0
end
wrapping
