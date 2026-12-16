import stdlib.sl
import math.sl

# Integer math: ipow, gcd, lcm, isqrt, signum, saturating and checked
# arithmetic, and the bit counts, at their edges (0, 1, -1, INT_MIN, INT_MAX).

#sp [*] -> [*]
word sp 32 putc end
#pair [*, a | b] -> [*]
# Prints "a b".
word pair swap puti sp puti cr end

word main
    2 10 ipow puti sp 3 0 ipow puti sp 0 0 ipow puti sp -2 3 ipow puti sp
    2 63 ipow puti sp 2 64 ipow puti sp 10 18 ipow puti sp 3 40 ipow puti cr
    5 -1 ipow puti sp 1 -5 ipow puti sp -1 -3 ipow puti sp -1 -4 ipow puti sp 7 2 ipow puti cr

    12 18 gcd puti sp -12 18 gcd puti sp 12 -18 gcd puti sp 0 5 gcd puti sp
    5 0 gcd puti sp 0 0 gcd puti sp 17 5 gcd puti sp INT_MIN 6 gcd puti sp INT_MIN 0 gcd putu cr
    4 6 lcm puti sp -4 6 lcm puti sp 0 5 lcm puti sp 21 6 lcm puti sp 7 7 lcm puti cr

    0 isqrt puti sp 1 isqrt puti sp 2 isqrt puti sp 3 isqrt puti sp 4 isqrt puti sp
    15 isqrt puti sp 16 isqrt puti sp 99 isqrt puti sp 1000000000000000000 isqrt puti cr
    4611686018427387904 isqrt puti sp -1 isqrt puti sp
    18446744065119617025 isqrt puti sp 18446744065119617024 isqrt puti cr

    -5 signum puti sp 0 signum puti sp 9 signum puti cr

    INT_MAX 1 sat+ puti sp INT_MIN -1 sat+ puti sp 5 7 sat+ puti sp -5 -7 sat+ puti cr
    INT_MIN 1 sat- puti sp INT_MAX -1 sat- puti sp -5 3 sat- puti sp 0 INT_MIN sat- puti cr
    INT_MAX 2 sat* puti sp INT_MIN 2 sat* puti sp INT_MAX -2 sat* puti sp
    -3 -4 sat* puti sp INT_MIN -1 sat* puti sp 0 INT_MIN sat* puti cr
    -1 1 usat+ putu sp 2 3 usat+ puti sp 3 5 usat- puti sp 5 3 usat- puti sp
    4294967296 4294967296 usat* putu sp 4294967296 3 usat* puti cr

    INT_MAX 1 checked+ pair 1 2 checked+ pair INT_MIN 1 checked- pair -1 INT_MAX checked- pair
    INT_MAX 2 checked* pair 6 7 checked* pair INT_MIN -1 checked* pair
    -1 1 uchecked+ pair 1 2 uchecked+ pair 0 1 uchecked- pair 5 3 uchecked- pair
    4294967296 4294967296 uchecked* pair 4294967295 4294967297 uchecked* pair

    0 popcount puti sp -1 popcount puti sp 255 popcount puti sp
    0x8000000000000001 popcount puti sp 0x5555 popcount puti cr
    0 clz puti sp 1 clz puti sp -1 clz puti sp 256 clz puti sp INT_MAX clz puti cr
    0 ctz puti sp 1 ctz puti sp 256 ctz puti sp INT_MIN ctz puti sp 12 ctz puti cr
    0 ilog2 puti sp 1 ilog2 puti sp 1000 ilog2 puti sp -1 ilog2 puti cr
    0 is_pow2? puti sp 1 is_pow2? puti sp 64 is_pow2? puti sp 65 is_pow2? puti sp INT_MIN is_pow2? puti cr
    0 next_pow2 puti sp 1 next_pow2 puti sp 2 next_pow2 puti sp 3 next_pow2 puti sp
    1000 next_pow2 puti sp 4611686018427387905 next_pow2 puti sp
    9223372036854775809 next_pow2 puti cr

    # values loaded from memory at run time
    8 alloc with m in
        m @ 10 !
        m @ @ 2 ipow puti sp m @ @ 90 + isqrt puti sp m @ @ 2 + 22 gcd puti cr
        m @ 8 free
    end
    0
end
