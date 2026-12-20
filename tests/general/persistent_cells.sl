import stdlib.sl
import async.sl
import gen.sl
import debug.sl

# The words keeping state in the thread's block (tls) use cells of their own:
# rand inside async tasks leaves the scheduler alone, try_call inside a
# generator leaves the generator running, and srand repeats rand's numbers.

word roll  3 for rand drop yield end "rolled" puts end

word fine  1 drop end
word checked
    3 for &fine try_call gen_yield end
end

word main
    2 sched_new
    &roll sched_spawn
    &roll sched_spawn
    sched_run
    sched_free

    &checked gen_new
    dup gen_next puti puti cr
    dup gen_next puti puti cr
    dup gen_next puti puti cr
    gen_free

    7 srand rand 7 srand rand == puti cr
    0
end
