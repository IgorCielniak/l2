import stdlib.sl
import float.sl
import gvars.sl

# L2 words called from C (`callback`): NAME.cb is a C function pointer.

extern void qsort(void* base, long n, long size, void* cmp)
extern double apply_twice(void* fn, double x)
extern long call8(void* fn)
extern long call_nested(void* fn, long x)
extern long labs(long n)
extern void* signal(int sig, void* handler)
extern int raise(int sig)

# qsort's comparison: [*, a_ptr | b_ptr] -> [* | order]
word cmp_longs @ swap @ swap - end
callback int cmp_longs(const void* a, const void* b)

word halve 0.5 f* end
callback double halve(double x)

# eight arguments: two arrive on the C stack; the first is deepest
word weigh
    with a b c d e f g h in
        a @ b @ 2 * + c @ 3 * + d @ 4 * + e @ 5 * + f @ 6 * + g @ 7 * + h @ 8 * +
    end
end
callback long weigh(long a, long b, long c, long d, long e, long f, long g, long h)

# a callback that calls C itself
word negabs neg labs 1 + end
callback long negabs(long x)

global hits
word on_signal drop hits @ 1 + hits swap ! end
callback void on_signal(int sig)

word main
    40 alloc
    dup 5 ! dup 8 + 3 ! dup 16 + 9 ! dup 24 + 1 ! dup 32 + 7 !
    dup 5 8 cmp_longs.cb qsort
    dup 5 for dup @ puti " " write_buf 8 + end drop cr
    40 free
    halve.cb 10.0 apply_twice fputln
    weigh.cb call8 puti cr
    negabs.cb 41 call_nested puti cr
    10 on_signal.cb signal drop
    10 raise drop 10 raise drop
    hits @ puti cr
    0
end
