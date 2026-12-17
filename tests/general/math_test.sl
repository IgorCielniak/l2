import stdlib.sl
import math.sl

# Integer math: ipow, gcd, lcm, isqrt, signum, saturating and checked
# arithmetic, and the bit counts, at their edges (0, 1, -1, INT_MIN, INT_MAX).

#pair [*, a | b] -> [*]
# Prints "a b".
word pair swap puti space puti cr end

word main
    2 10 ipow puti space 3 0 ipow puti space 0 0 ipow puti space -2 3 ipow puti space
    2 63 ipow puti space 2 64 ipow puti space 10 18 ipow puti space 3 40 ipow puti cr
    5 -1 ipow puti space 1 -5 ipow puti space -1 -3 ipow puti space -1 -4 ipow puti space 7 2 ipow puti cr

    12 18 gcd puti space -12 18 gcd puti space 12 -18 gcd puti space 0 5 gcd puti space
    5 0 gcd puti space 0 0 gcd puti space 17 5 gcd puti space INT_MIN 6 gcd puti space INT_MIN 0 gcd putu cr
    4 6 lcm puti space -4 6 lcm puti space 0 5 lcm puti space 21 6 lcm puti space 7 7 lcm puti cr

    0 isqrt puti space 1 isqrt puti space 2 isqrt puti space 3 isqrt puti space 4 isqrt puti space
    15 isqrt puti space 16 isqrt puti space 99 isqrt puti space 1000000000000000000 isqrt puti cr
    4611686018427387904 isqrt puti space -1 isqrt puti space
    18446744065119617025 isqrt puti space 18446744065119617024 isqrt puti cr

    -5 signum puti space 0 signum puti space 9 signum puti cr

    INT_MAX 1 sat+ puti space INT_MIN -1 sat+ puti space 5 7 sat+ puti space -5 -7 sat+ puti cr
    INT_MIN 1 sat- puti space INT_MAX -1 sat- puti space -5 3 sat- puti space 0 INT_MIN sat- puti cr
    INT_MAX 2 sat* puti space INT_MIN 2 sat* puti space INT_MAX -2 sat* puti space
    -3 -4 sat* puti space INT_MIN -1 sat* puti space 0 INT_MIN sat* puti cr
    -1 1 usat+ putu space 2 3 usat+ puti space 3 5 usat- puti space 5 3 usat- puti space
    4294967296 4294967296 usat* putu space 4294967296 3 usat* puti cr

    INT_MAX 1 checked+ pair 1 2 checked+ pair INT_MIN 1 checked- pair -1 INT_MAX checked- pair
    INT_MAX 2 checked* pair 6 7 checked* pair INT_MIN -1 checked* pair
    -1 1 uchecked+ pair 1 2 uchecked+ pair 0 1 uchecked- pair 5 3 uchecked- pair
    4294967296 4294967296 uchecked* pair 4294967295 4294967297 uchecked* pair

    0 popcount puti space -1 popcount puti space 255 popcount puti space
    0x8000000000000001 popcount puti space 0x5555 popcount puti cr
    0 clz puti space 1 clz puti space -1 clz puti space 256 clz puti space INT_MAX clz puti cr
    0 ctz puti space 1 ctz puti space 256 ctz puti space INT_MIN ctz puti space 12 ctz puti cr
    0 ilog2 puti space 1 ilog2 puti space 1000 ilog2 puti space -1 ilog2 puti cr
    0 is_pow2? puti space 1 is_pow2? puti space 64 is_pow2? puti space 65 is_pow2? puti space INT_MIN is_pow2? puti cr
    0 next_pow2 puti space 1 next_pow2 puti space 2 next_pow2 puti space 3 next_pow2 puti space
    1000 next_pow2 puti space 4611686018427387905 next_pow2 puti space
    9223372036854775809 next_pow2 puti cr

    # values loaded from memory at run time
    8 alloc with m in
        m @ 10 !
        m @ @ 2 ipow puti space m @ @ 90 + isqrt puti space m @ @ 2 + 22 gcd puti cr
        m @ 8 free
    end
    0
end
