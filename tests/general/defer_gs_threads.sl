import stdlib.sl
import except.sl
import threads.sl
import gen.sl
import arr.sl

# Scopes with defers a throw leaves, on the main thread before any thread
# has started, while threads run and after, on threads.sl's threads and on
# one C started (its callback), in and around a generator: each thread
# finds its own chain of them.

extern int pthread_create(void* t, void* attr, void* fn, void* arg)
extern int pthread_join(long t, void* res)

#fall [* | n] -> [*]
word fall 0 < if 7 throw end end noinline

#scopes [*, cell | n] -> [*]
# Two scopes, one in the other, left by a throw when n is negative; the
# cell counts 1 for the inner defer and 100 for the outer.
word scopes
    let p n in
        defer p 100 +! end
        n if defer p 1 +! end n fall end
        1 fall
    end
end
noinline

#rounds [* | n] -> [* | sum]
# n rounds of scopes left by a throw and as many left at their end.
word rounds
    0
    let n sum_ in
        n for
            try &sum_ -1 scopes &sum_ 1000000 +! catch 7 - sum_ + sum_! end
            &sum_ 1 scopes
        end
        sum_
    end
end

#in-gen [*] -> [*]
# A generator's scopes, the caller's around its gen_next.
word in-gen
    0
    let sum_ in
        defer sum_ 1000 + sum_! end
        sum_ 5 rounds + sum_!
        1 gen_yield
        sum_ gen_yield
        -1 fall
    end
end

word started rounds end
callback void* started(void* arg)

word main
    "alone " write_buf 1000 rounds puti cr
    [ 0 0 0 0 ] arr_data
    let hs in
        4 for i in hs i cells + &rounds 20000 thread_spawn ! end
        "beside " write_buf 20000 rounds puti cr
        4 for i in hs i cells + @ dup thread_join puti cr thread_free end
        hs 1 cells - arr_free
    end
    "after " write_buf 1000 rounds puti cr
    0
    let t in
        &t 0 started.cb 5000 pthread_create drop
        5000 rounds puti cr
        0
        let res in t &res pthread_join drop "C's " write_buf res puti cr end
    end
    &in-gen gen_new
    let g in
        try
            defer "closed" puts end
            g gen_next puti space puti cr
            g gen_next puti space puti cr
            g gen_next puti space puti cr
        catch "caught " write_buf puti cr end
        g gen_free
    end
    0
end
