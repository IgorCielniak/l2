# More tries and finally parts open at once than the 256 records a thread
# starts with, in tasks and in generators that are freed in the middle; tries
# in each other still end at 256.
import stdlib.sl
import except.sl
import gen.sl
import async.sl
import gvars.sl

global caught
global cleaned

#thr [* | n] -> [*]
word thr throw end

#client [* | n] -> [*]
word client
    let n in
        try
            try yield finally yield cleaned 1 +! end
            n 3 % 0 == if n thr end
            yield
        catch drop caught 1 +! end
    end
end

#suspended [*] -> [*]
word suspended
    try 1 gen_yield finally cleaned 1 +! end
end

#deep [* | n] -> [*]
word deep
    dup 0 == if thr end
    try 1 - deep catch 1 + thr end
end

word main
    3 for
        # (their records go back: the same pages do for each round, and the
        # scheduler's end gives them back)
        600 cells alloc
        let gens in
            600 for i in &suspended gen_new dup gen_next 2drop gens i 8 * + swap ! end
            600 for i in gens i 8 * + @ gen_free end
            gens 600 cells free
        end
        cleaned @ puti cr
        0 cleaned!
        16 sched_new
        1000 for i in &client i sched_spawn_arg end
        sched_run sched_free
        caught @ puti " " write_buf cleaned @ puti cr
        0 caught! 0 cleaned!
    end
    try 255 deep catch puti cr end
    exc_depth puti cr
    0
end
