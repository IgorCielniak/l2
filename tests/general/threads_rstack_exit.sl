import stdlib.sl
import threads.sl

# A failing --check-rstack check in a thread ends the whole program, not
# only that thread: main sleeps on a semaphore the thread would post after
# `bad`, which leaves a cell on its return stack (exit 134, the word named
# on stderr).

word bad 1 >r end

#bad_then_post [* | sem] -> [* | zero]
word bad_then_post bad sem_post 0 end

word main
    0 sem_new
    &bad_then_post over thread_spawn ignore
    sem_wait
    "not reached" puts
    0
end
