# stdlib/async_test.sl: tests of programs with tasks, on a clock of their own
# and in many orders.  Programs with such tests are built and run, and what
# they print is read: what fails, with which steps, that a seed gives the same
# run again, and what waits for the real world.  (The stdlib's own tasks run
# through it in test_async.sl.)
#
#   tools/l2tests/run.sh tools/l2tests/test_async_test.sl

import ./support.sl

# Builds the program (after imports of the library, task groups and loops).
[*, text:ptr, text_len:int, flags:ptr | flags_len:int] -> [*]
word program
    let t tn f fn in
        "t.sl" "import async_test.sl\nimport taskgroup.sl\nimport evloop.sl\nglobal n\n" t tn str_cat write-scratch
        let p pn in
            scratch compiler-path _sup_command p pn cmd_arg "--no-cache -o t" args f fn args
            target-env 120000 cmd_timeout run
        end
        code if "the program does not build:\n" out+err str_cat fail-test end
    end
end

# Runs its tests with seed 7.
[*, args:ptr | args_len:int] -> [*]
word tests
    let a an in
        "t" scratch-path cmd_new "--seed 7 --no-timing" args a an args 60000 cmd_timeout run
    end
end

# Runs them with L2_ASYNC_SEED.
[*, seed:ptr | seed_len:int] -> [*]
word seeded
    let s sn in
        "t" scratch-path cmd_new "--seed 7 --no-timing" args "L2_ASYNC_SEED" s sn cmd_env 60000 cmd_timeout run
    end
end

[*, text:ptr | text_len:int] -> [*]
word shown
    let t tn in
        out+err t tn index_of 0 < if "not shown: " t tn str_cat "\n" str_cat out+err str_cat fail-test end
    end
end

# The seed of the run it names.
[*] -> [*, addr:ptr | len:int]
word seed-named
    out+err "L2_ASYNC_SEED=" index_of
    let at in
        out+err at 14 + - swap at 14 + + swap
        let a n in
            0
            while a over + u8@ dup '0' >= over '9' <= and swap '/' == or do 1 + end
            a swap
        end
    end
end

# What it printed from the failed check on.
[*] -> [*, addr:ptr | len:int]
word steps
    out+err 2dup "assert= failed" index_of
    dup 0 < if "no failed check:\n" out+err str_cat fail-test end
    let a n at in a at + n at - end
end

const RACE "word add n @ yield 1 + n! end
test-async \"a race\"
    0 n!
    task-group
        3 for i in q( i | i 10 * async_sleep_ms add ) task_start end
        q( 25 async_sleep_ms add ) task_start
        q( 20 async_sleep_ms add ) task_start
    end
    n @ 5 assert=
end
"

test "time jumps to the next timer"
    "word at let ms in ms async_sleep_ms n @ 10 * ms 1000000 / + n! end end
test-async \"hours\"
    monotonic_ns time realtime_ns let t0 s0 r0 in
        s0 1767225600 assert=
        task-group
            q( 3000000 at ) task_start
            q( 1000000 at ) task_start
            q( 2000000 at ) task_start
        end
        n @ 123 assert=
        t0 elapsed_ms 3000000 assert=
        time s0 - 3000 assert=
        realtime_ns r0 - 3000000000000 assert=
        5000 sleep_ms t0 elapsed_ms 3005000 assert=
    end
end
test-async \"limits\"
    monotonic_ns let t0 in
        try
            5000 task-group-ms q( 3600000 async_sleep_ms ) task_start end
            1 0 assert=
        catch ETIMEDOUT neg assert= end
        t0 elapsed_ms 5000 assert=
    end
end
test-async \"a loop\"
    monotonic_ns ev_new ignore let t0 loop in
        loop 86400000 0 q( drop 7 n! ) ev_timer ignore drop
        loop ev_run loop ev_free
        n @ 7 assert=
        t0 elapsed_ms 86400000 assert=
    end
end
" "" program
    "" tests
    out "3 passed (seed 7)" assert-contains
    code 0 assert=
end

test-each "a race is found, and shown by its shortest run" ( "" ) ( "-O3" ) ( "--check-memory" ) ( "--debug" )
    let f fn in
    RACE f fn program
    "" tests
    code 1 assert=
    "0 passed, 1 failed (seed 7)" shown
    "of 100 runs fail, the shortest with " shown
    "      the steps of the tasks:\n            0 ms  task 2 (t.sl:9): yields, in " shown
    # (-O3 puts async_sleep_ms in place where it is called)
    "            0 ms  task 4 (t.sl:9): sleeps until 20 ms, in " f fn "-O3" streq if "t.sl:9\n" else "async_sleep_ms < t.sl:9\n" end str_cat shown
    "           25 ms  task 5 (t.sl:10): ends\n" shown
    # (the run it names is the same again)
    seed-named str_copy
    steps str_copy
    let seed sn a an in
        seed sn seeded
        code 1 assert=
        "the run has " shown
        steps a an assert-str=
        seed sn seeded
        steps a an assert-str=
    end
    end
end

test "a race only other orders have: the seed gives the same steps"
    "word digit let d in
    10 async_sleep_ms 3 for yield end n @ 10 * d + n!
end end
test-async \"in order\"
    0 n!
    task-group 4 for i in q( i | i 1 + digit ) task_start end end
    n @ 1234 assert=
end
" "" program
    "" tests
    code 1 assert=
    out+err "/0 (async.sl's own order)" assert-not-contains
    seed-named str_copy steps str_copy
    let seed sn a an in
        3 for
            seed sn seeded
            code 1 assert=
            steps a an assert-str=
        end
    end
end

test "the program is not wrong: every run passes"
    RACE "yield 1 + n!" "1 + yield drop n @ 1 + n!" replace "" program
    "" tests
    code 0 assert=
    # (one run alone)
    "12" seeded code 0 assert=
    "12/3" seeded code 0 assert=
    "x" seeded code 0 assert!=
    "L2_ASYNC_SEED is SEED or SEED/CHOICES" shown
end

test "the number of runs"
    "test-async \"hundred\" 1 0 assert= end
@runs 3 test-async \"three\" 1 0 assert= end
" "" program
    "" tests
    "100 of 100 runs fail" shown
    "3 of 3 runs fail" shown
end

test "skipped, and a wrong use"
    "test-async \"later\" \"not today\" skip-test end
" "" program
    "" tests code 0 assert=
    "1 skipped" shown
end

test "a deadlock says what each task waits for"
    "word lost task_park end
test-async \"stuck\"
    mem_pair let a:Fd b:Fd in
    task-group
        q( 10 async_sleep_ms lost ) task_start
        q( a | a as Fd await_readable ) task_start
    end
    end
end
" "" program
    "" tests code 1 assert=
    "a deadlock at 10 ms: no task can run, and no timer or descriptor will change that" shown
    "the test's body: waits to be woken\n" shown
    "task 2 (t.sl:9): waits to be woken\n" shown
    "task 3 (t.sl:10): waits for descriptor " shown
    " (a socket) to be readable, in t.sl:10\n" shown
end

test "a loop that waits for a time without sleeping"
    "test-async \"yields\"
    1000 async_max_steps
    task-group q( monotonic_ns begin yield dup elapsed_ms 5 >= if break end again drop ) task_start end
end
test-async \"reads the clock\"
    monotonic_ns begin dup elapsed_ms 5 >= if break end again drop
end
" "" program
    "" tests code 1 assert=
    "1000 steps and no end at 0 ms: time stands still while a task can run" shown
    "0 passed, 2 failed" shown
end

test "a crash, a throw and a failed exit are the run's"
    "test-async \"crash\"
    task-group q( 3 async_sleep_ms 0 @ drop ) task_start end
end
test-async \"throw\"
    task-group q( 3 async_sleep_ms 42 throw ) task_start end
end
" "" program
    "" tests code 1 assert=
    "the test crashed: signal 11 (SIGSEGV)" shown
    "42" shown
    "0 passed, 2 failed" shown
end


test "a real descriptor: the clock runs as a real one, and the message says so"
    "import process.sl
word first_byte
    let fd:Fd in 8 alloc let b in fd b 1 async_read ignore b 8 free end end
end
test-async \"a child\"
    monotonic_ns let t0 in
        8 alloc let ends in
            ends 2048 syscall.pipe2 0 assert=
            fork ignore let pid in
                pid 0 == if 30 syscall_sleep ends 4 + u32@ \"x\" syscall.write drop 0 exit end
                task-group
                    q( ends | ends u32@ as Fd first_byte 1 assert= 1 n! ) task_start
                end
                pid waitpid ignore 2drop
                task-group q( 3600000 async_sleep_ms 2 n! ) task_start end
            end
            ends 8 free
        end
        n @ 2 assert=
        t0 elapsed_ms 20 assert>=
        t0 elapsed_ms 3610000 assert<
        0 1 assert=
    end
end
word syscall_sleep 16 alloc let ms t in t 0 ! t 8 + ms 1000000 * ! t 0 syscall.nanosleep drop end end
" "" program
    "" tests code 1 assert=
    "assert= failed\n      0 1 assert=" shown
    "0 passed, 1 failed" shown
    "(it waited for a descriptor from outside the process, so it may not be the same each time)" shown
end

test-each "a clock and an order outside a test" ( "" ) ( "-O3" ) ( "--check-memory" )
    let f fn in
        "word main
    7 async_fake
    monotonic_ns let t0 in
        task-group 6 for i in q( i | 1000 async_sleep_ms 3 for yield end i puti ) task_start end end
        \" \" puts t0 elapsed_ms puti cr
    end
    async_fake_off
    monotonic_ns drop
    task-group q( 1 async_sleep_ms \"real\\n\" puts ) task_start end
    3 async_fake
    task-group q( task_park ) task_start end
    \"not reached\\n\" puts
    0
end
" f fn program
    end
    "" "t" scratch-path cmd_new 60000 cmd_timeout run 2drop
    code 1 assert=
    err "a deadlock at 0 ms" assert-contains
    out "not reached" assert-not-contains
    out " \n1000\nreal\n" assert-contains
    out str_copy
    let a an in
        "t" scratch-path cmd_new 60000 cmd_timeout run
        out a an assert-str=
    end
    # (async.sl's own order is 012345)
    out "012345" starts_with? 0 assert=
end

# No such process, or one that is only still to be waited for.
[* | pid:Pid] -> [* | bool]
word ended?
    as int int>str let n:str in
        "/proc/" n str_cat "/stat" str_cat file_read if 2drop 1 ret end
        let t:str in t ") Z" contains? end
    end
end

# (a test in a blocking read cannot be told anything, and has a process group of
# its own: it ends with the runner all the same)
test "a test that hangs ends when the runner is killed"
    "import process.sl
import fs.sl
test-async \"reads what never comes\"
    16 alloc let ends in
        ends 0 syscall.pipe2 0 assert=
        \"pids\" getppid int>str str_copy \" \" str_cat getpid int>str str_cat file_write_atomic ignore
        ends u32@ ends 8 + 1 syscall.read drop
    end
end
" "" program
    "t" scratch-path cmd_new scratch cmd_cwd
    let c in
        c cmd_spawn 0 assert= let pid in
            pid 0 > assert-true
            500 for "pids" scratch-path exists? if break end 20 sleep_ms end
            "pids" scratch-path file_read 0 assert= split_ws let pids in
                pid SIGKILL kill ignore
                c pid cmd_wait_status ignore
                pids strlist_len 2 assert=
                2 for i in
                    pids i strlist_get parse_int assert-true as Pid let p in
                        500 for p ended? if break end 20 sleep_ms end
                        p ended? dup not if p SIGKILL kill ignore end
                        assert-true
                    end
                end
            end
        end
    end
end
