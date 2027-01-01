# A signal handler that interrupts a callback's word, called from C: it runs
# above that word's cells, not on the stacks as they were at the C call.

import stdlib.sl
import lang/gvars.sl
import process.sl

extern void qsort(void* base, long n, long size, void* cmp)

global hits
global clobbered

[* | sig:any] -> [*]
word on-signal
    drop 1 hits+!
    1000 for 7777 end 1000 for drop end
    7777 >r 7777 >r 7777 >r r> r> r> drop drop drop
end noinline
callback void on-signal(int sig)

[*, a:any | b:any] -> [* | order:any]
word compare
    300 for r@ end
    11 >r 22 >r
    SIGUSR1 raise ignore
    r> 22 != r> 11 != or if 1 clobbered+! end
    300 for 301 r@ - != if 1 clobbered+! end end
    @ swap @ swap -
end
callback int compare(const void* a, const void* b)

word main
    SIGUSR1 on-signal.cb signal_handle ignore
    24 alloc
    let a in
        a 3 ! a 8 + 1 ! a 16 + 2 !
        a 3 8 compare.cb qsort
        a @ puti a 8 + @ puti a 16 + @ puti cr
        a 24 free
    end
    hits @ 0 > puti clobbered @ puti cr
    0
end
