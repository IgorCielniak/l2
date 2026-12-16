flags "--ct-run-main --no-artifact"

import stdlib.sl

# A callback handed to C by main run at compile time (--ct-run-main): C
# calls the word, which runs in the compiler's VM.
extern void qsort(long base, long n, long size, long cmp)
extern long bsearch(long key, long base, long n, long size, long cmp)

word cmp_longs
    @ swap @ swap -
end
callback int cmp_longs(long a, long b)

# [*] -> [* | buf]
word sorted-five
    40 alloc
    dup 50 ! dup 8 + 10 ! dup 16 + 40 ! dup 24 + 20 ! dup 32 + 30 !
    dup 5 8 cmp_longs.cb qsort
end

word main
    sorted-five
    with buf in
        0 while dup 5 < do buf @ over 8 * + @ puti cr 1 + end drop
        8 alloc dup 40 !
        buf @ 5 8 cmp_longs.cb bsearch buf @ - puti cr
    end
    0
end
