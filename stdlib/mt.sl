# mt - the Mersenne Twister (MT19937), as Python's random module
#
#   12345 mt_new                  # a generator seeded as random.seed(12345)
#   dup mt_random fputln          # as random.random()
#   dup 1 6 mt_randint puti cr    # as random.randint(1, 6)
#   mt_free
#
# An mt_* generator gives the numbers Python's random gives for the same
# integer seed: mt_random as random.random(), mt_getrandbits as
# random.getrandbits(k) for k up to 64, mt_randbelow and mt_randrange as
# random.randrange, mt_randint as random.randint, mt_shuffle as
# random.shuffle (on cells).  Not cryptographic; rand.sl has faster
# generators when Python's sequence is not needed.
#
# Layout: 624 32-bit words of state, then the index of the next one.

import stdlib.sl
import hma.sl
import float.sl
import arr.sl

const MT_SIZE 2504

#__mt_word [*, mt:ptr | i:int] -> [* | addr:ptr]
word __mt_word 4 * + end

#__mt_init [*, mt:ptr | s:int] -> [*]
# init_genrand: the state from one 32-bit seed.
word __mt_init
    let mt s in
        mt s 4294967295 band u32!
        623 for
            624 r@ -
            let i in
                mt i 1 - __mt_word u32@ dup 30 shr bxor 1812433253 * i + 4294967295 band
                mt i __mt_word swap u32!
            end
        end
        mt 2496 + 624 !
    end
end

#mt_seed [*, mt:ptr | seed:int] -> [*]
# Seeds the generator as Python's random.seed(seed) does for an integer
# (init_by_array with the 32-bit words of |seed|, the lowest first).
word mt_seed
    let mt seed in
        seed abs dup 32 shr if 2 else 1 end
        let key keylen in
            mt 19650218 __mt_init
            1 0 624 keylen max
            with i j k in
                k @ for
                    mt i @ __mt_word u32@
                    mt i @ 1 - __mt_word u32@ dup 30 shr bxor 1664525 * bxor
                    key j @ 32 * shr 4294967295 band + j @ + 4294967295 band
                    mt i @ __mt_word swap u32!
                    i 1 +! j 1 +!
                    i @ 624 >= if mt mt 623 __mt_word u32@ u32! i 1 ! end
                    j @ keylen >= if j 0 ! end
                end
                623 for
                    mt i @ __mt_word u32@
                    mt i @ 1 - __mt_word u32@ dup 30 shr bxor 1566083941 * bxor
                    i @ - 4294967295 band
                    mt i @ __mt_word swap u32!
                    i 1 +!
                    i @ 624 >= if mt mt 623 __mt_word u32@ u32! i 1 ! end
                end
                mt 2147483648 u32!
            end
        end
    end
end
wrapping

#mt_new [* | seed:int] -> [* | own mt:ptr]
# A new generator seeded with seed (free it with mt_free).
word mt_new MT_SIZE halloc dup rot mt_seed end
must-use

#mt_free [* | mt:ptr] -> [*]
word mt_free hfree end

#__mt_twist [* | mt:ptr] -> [*]
# The next 624 words of state.
word __mt_twist
    let mt in
        624 upto
            let i in
                mt i __mt_word u32@ 2147483648 band
                mt i 1 + 624 % __mt_word u32@ 2147483647 band bor
                dup 1 shr swap 1 band if 2567483615 bxor end
                mt i 397 + 624 % __mt_word u32@ bxor
                mt i __mt_word swap u32!
            end
        end
        mt 2496 + 0 !
    end
end

#mt_next32 [* | mt:ptr] -> [* | n:int]
# The next 32 random bits (genrand_uint32).
word mt_next32
    dup 2496 + @ 624 >= if dup __mt_twist end
    dup 2496 + dup @ swap 1 +! __mt_word u32@
    dup 11 shr bxor
    dup 7 shl 2636928640 band bxor
    dup 15 shl 4022730752 band bxor
    dup 18 shr bxor
end

#mt_random [* | mt:ptr] -> [* | xf:float]
# A double in [0, 1) with 53 random bits, as random.random().
word mt_random
    dup mt_next32 5 shr swap mt_next32 6 shr
    swap 67108864 * + int>float 9007199254740992 int>float f/
end

#mt_getrandbits [*, mt:ptr | k:int] -> [* | n:int]
# k random bits (0 to 64), as random.getrandbits(k).
word mt_getrandbits
    let mt k in
        k 0 <= if 0 ret end
        k 32 <= if mt mt_next32 32 k - shr ret end
        mt mt_next32
        mt mt_next32 64 k - shr 32 shl bor
    end
end

#mt_randbelow [*, mt:ptr | n:int] -> [* | r:int]
# A number from 0 to n - 1 (n > 0), as random's _randbelow: k-bit numbers
# drawn until one is below n.
word mt_randbelow
    let mt n in
        n 1 < if 0 ret end
        # k: the bits of n (n.bit_length())
        0 n while dup do 1 shr swap 1 + swap end drop
        let k in
            begin mt k mt_getrandbits dup n u< if ret end drop again
        end
    end
end

#mt_randrange [*, mt:ptr, a:int | b:int] -> [* | r:int]
# A number from a to b - 1, as random.randrange(a, b) (a < b).
word mt_randrange
    over - rot swap mt_randbelow +
end

#mt_randint [*, mt:ptr, a:int | b:int] -> [* | r:int]
# A number from a to b, as random.randint(a, b).
word mt_randint 1 + mt_randrange end

#mt_shuffle [*, mt:ptr, addr:ptr | n:int] -> [*]
# Shuffles the n cells at addr as random.shuffle does a list.
word mt_shuffle
    let mt a n in
        n 1 > if
            n 1 - for
                r@
                let i in
                    mt i 1 + mt_randbelow
                    a i cells + swap cells a + cells_swap
                end
            end
        end
    end
end
