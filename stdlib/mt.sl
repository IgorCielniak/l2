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

[*, mt:ptr | i:int] -> [* | addr:ptr]
word __mt_word 4 * + end

# init_genrand: the state from one 32-bit seed.
[*, mt:ptr | s:int] -> [*]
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

# Seeds the generator as Python's random.seed(seed) does for an integer
# (init_by_array with the 32-bit words of |seed|, the lowest first).
[*, mt:ptr | seed:int] -> [*]
word mt_seed
    let mt seed in
        seed abs dup 32 shr if 2 else 1 end
        let key keylen in
            mt 19650218 __mt_init
            1 0 624 keylen max
            let i j k in
                k for
                    mt i __mt_word u32@
                    mt i 1 - __mt_word u32@ dup 30 shr bxor 1664525 * bxor
                    key j 32 * shr 4294967295 band + j + 4294967295 band
                    mt i __mt_word swap u32!
                    1 i+! 1 j+!
                    i 624 >= if mt mt 623 __mt_word u32@ u32! 1 i! end
                    j keylen >= if 0 j! end
                end
                623 for
                    mt i __mt_word u32@
                    mt i 1 - __mt_word u32@ dup 30 shr bxor 1566083941 * bxor
                    i - 4294967295 band
                    mt i __mt_word swap u32!
                    1 i+!
                    i 624 >= if mt mt 623 __mt_word u32@ u32! 1 i! end
                end
                mt 2147483648 u32!
            end
        end
    end
end
wrapping

# A new generator seeded with seed (free it with mt_free).
[* | seed:int] -> [* | own mt:ptr]
word mt_new MT_SIZE halloc dup rot mt_seed end
must-use

[* | own mt:ptr] -> [*]
word mt_free hfree end

# The next 624 words of state.
[* | mt:ptr:rdi] -> [*]
:asm __mt_twist {
    ; rsi the word, rcx the one after it, rdx the one 397 on (each from the first
    ; again after the last)
    xor esi, esi
    mov edx, 397
    mov r8d, [rdi]
.next:
    lea ecx, [rsi + 1]
    xor eax, eax
    cmp ecx, 624
    cmove ecx, eax
    and r8d, 0x80000000
    mov r9d, [rdi + rcx*4]
    mov r10d, r9d
    and r10d, 0x7fffffff
    or r8d, r10d
    mov r10d, r8d
    shr r8d, 1
    and r10d, 1
    neg r10d
    and r10d, 0x9908b0df
    xor r8d, r10d
    xor r8d, [rdi + rdx*4]
    mov [rdi + rsi*4], r8d
    mov r8d, r9d
    inc edx
    cmp edx, 624
    cmove edx, eax
    inc esi
    cmp esi, 624
    jb .next
    mov qword [rdi + 2496], 0
}
;

# The next 32 random bits (genrand_uint32).
[* | mt:ptr] -> [* | n:int]
word mt_next32
    dup 2496 + @ 624 >= if dup __mt_twist end
    dup 2496 + dup @ swap 1 +! __mt_word u32@
    dup 11 shr bxor
    dup 7 shl 2636928640 band bxor
    dup 15 shl 4022730752 band bxor
    dup 18 shr bxor
end

# A double in [0, 1) with 53 random bits, as random.random().
[* | mt:ptr] -> [* | xf:float]
word mt_random
    dup mt_next32 5 shr swap mt_next32 6 shr
    swap 67108864 * + int>float 9007199254740992 int>float f/
end

# k random bits (0 to 64), as random.getrandbits(k).
[*, mt:ptr | k:int] -> [* | n:int]
word mt_getrandbits
    let mt k in
        k 0 <= if 0 ret end
        k 32 <= if mt mt_next32 32 k - shr ret end
        mt mt_next32
        mt mt_next32 64 k - shr 32 shl bor
    end
end

# How many bits n has (n > 0), as n.bit_length().
[* | n:int:rax] -> [* | bits:int:rax]
:asm __mt_bits {
    bsr rax, rax
    inc rax
}
;

# mt_randbelow for an unsigned n that is not 0.
[*, mt:ptr | n:int] -> [* | r:int]
word __mt_below
    let mt n in
        n __mt_bits let k in
            begin mt k mt_getrandbits dup n u< if ret end drop again
        end
    end
end

# A number from 0 to n - 1 (n > 0), as random's _randbelow: k-bit numbers
# drawn until one is below n.
[*, mt:ptr | n:int] -> [* | r:int]
word mt_randbelow dup 1 < if 2drop 0 else __mt_below end end

# A number from a to b - 1, as random.randrange(a, b) (a < b).
[*, mt:ptr, a:int | b:int] -> [* | r:int]
word mt_randrange
    let mt a b in a b < if mt b a - __mt_below a + else a end end
end
wrapping

# A number from a to b, as random.randint(a, b).
[*, mt:ptr, a:int | b:int] -> [* | r:int]
word mt_randint
    let mt a b in
        b a - 1 + let n in
            a b <= n 0 != and if mt n __mt_below a + ret end
        end
        a b > if a ret end
        # (all 2^64 numbers: 65 bits drawn until the highest of them is 0)
        begin mt 64 mt_getrandbits mt mt_next32 31 shr if drop else a + ret end again
    end
end
wrapping

# Shuffles the n cells at addr as random.shuffle does a list.
[*, mt:ptr, addr:ptr | n:int] -> [*]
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
