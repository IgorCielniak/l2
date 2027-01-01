import stdlib.sl
import threads.sl

# A failing --check-dstack check ends the whole program, not only the
# thread it fails in: main's check fails while a thread sleeps in
# sem_wait on a semaphore that nothing posts (exit 134, the word named on
# stderr).  takes2 is called through its pointer, past the compiler's
# stack-effect checker.

[*, a:any | b:any] -> [* | sum:any]
word takes2 + end noinline

word main
    &sem_wait 0 sem_new thread_spawn ignore drop
    1 &takes2 call
    "not reached" puts
    0
end
