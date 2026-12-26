# db_target - a program for the tests of attaching a debugger: two threads
# at work and a main thread that reads its input, which any process may
# trace (PR_SET_PTRACER: where kernel.yama.ptrace_scope is 1 only an
# ancestor could).  It says what the debugger must not have spoilt.

import ./tools_support.sl
import poll.sl
import time.sl

const TARGET "import stdlib.sl
import threads.sl
import time.sl

global g_n
global g_stop

word tick
    let k in
        g_n k atomic_add drop
    end
end noinline

word worker
    let k in
        while g_stop @ not do
            k tick
            1 sleep_ms
        end
        k 100 *
    end
end

word serve
    16 alloc
    let buf in
        begin
            0 buf 16 syscall.read
            let n in
                n 0 <= if break end
                \"got \" write_buf n puti cr
            end
        again
    end
end

word main
    0x59616d61 -1 0 0 0 syscall.prctl drop
    &worker 1 thread_spawn &worker 2 thread_spawn
    let a b in
        \"ready\" puts
        serve
        1 g_stop!
        a thread_join puti cr b thread_join puti cr
    end
    3
end
"

global g_target             # its pid
global g_target_in
global g_target_out
global g_target_cmd

#target-build [*, options | options_len] -> [*]
# Built as t in the scratch directory.
word target-build
    "t.sl" TARGET write-scratch 2drop
    "t.sl -o t " 2swap str_cat comp ok
end

#target-start [*] -> [*]
# Started, its threads at work and the main one reading.
word target-start
    "t" scratch-path cmd_new scratch cmd_cwd cmd_tied dup g_target_cmd!
    cmd_spawn_pipes g_target_out! g_target_in! g_target!
    g_target @ 0 assert>
    "ready\n" target-says
    20 sleep_ms
end

#target-says [*, addr | len] -> [*]
# The next it writes is the text.
word target-says
    let a n in
        n 1 + alloc
        let buf in
            0
            let have in
                while have n < do
                    g_target_out @ POLLIN 20000 wait_fd 0 <= if break end
                    g_target_out @ buf have + n have - syscall.read
                    dup 0 <= if drop break end
                    have + have!
                end
                buf have a n assert-str=
            end
        end
    end
end

#target-ends [*] -> [*]
# It goes on unharmed: it reads, its threads end with their results, its
# exit code is its own.
word target-ends
    g_target_in @ "hi\n" write_all ignore "got 3\n" target-says
    g_target_in @ close ignore
    "100\n200\n" target-says
    g_target_cmd @ g_target @ cmd_wait_status wexitstatus 3 assert=
    g_target_out @ close ignore
end
