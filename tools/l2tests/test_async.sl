# async.sl, taskgroup.sl, evloop.sl and web/client_async.sl in many orders, on a
# clock of their own (stdlib/async_test.sl): groups in groups that end by
# errors, limits and cancels, servers and clients that are slow or give up,
# timers of a loop, tasks freed from outside: every task ends, and no memory
# or descriptor is left.  (What async_test.sl reports: test_async_test.sl.)
#
#   tools/l2tests/run.sh tools/l2tests/test_async.sl

import stdlib.sl
import async_test.sl
import evloop.sl
import web/client_async.sl
import taskgroup.sl
import except.sl

global started      # words that began, and that ended
global ended
global nowait       # what a task does at its end does not wait

[* | int] -> [*]
word nap for yield end end

# The descriptor opened next: the same one when none was left open.
[*] -> [* | fd:int]
word free-fd 0 syscall.dup dup as Fd close ignore end

# ---- Task groups ----

# A group of tasks like the one that runs it, or one with a time limit,
# which may throw, or have a task it waits for or cancels.
[* | depth:int] -> [*]
word busy-group
    let depth in
        rand 2 % if
            task-group
                rand 4 % for q( depth | depth 1 - busy ) task_start end
                rand 3 % nap
                rand 20 % 0 == if 8 throw end
            end
        else
            rand 30 % task-group-ms
                rand 4 % for q( depth | depth 1 - busy ) task_start end
                rand 3 % nap
                rand 3 % 0 == if
                    q( rand 9 % async_sleep_ms 7 ) task_call
                    rand 2 % if task_cancel else task_result drop end
                end
            end
        end
    end
end

[* | depth:int] -> [*]
word busy
    let depth in
        started 1 +!
        defer ended 1 +! end
        rand 8 % nap
        rand 5 % 0 == if rand 20 % async_sleep_ms end
        rand 150 % 0 == if 9 throw end
        depth 0 > rand 3 % 0 == and if
            try depth busy-group catch rand 2 % if drop else throw end end
        end
        defer
            nowait @ if
            elif rand 2 % if rand 5 % async_sleep_ms
            else rand 2 % nap end
        end
        rand 8 % nap
    end
end

test-async "groups in groups"
    halloc_count let blocks in
        0 started! 0 ended!
        10 for
            try
                task-group
                    rand 20 % for q( 3 busy ) task_start end
                    rand 10 % 0 == if task_group_current task_group_cancel end
                    rand 5 % nap
                end
            catch drop end
            started @ ended @ assert=
        end
        halloc_count blocks assert=
    end
end

test-async "results"
    task-group
        q( rand 9 % async_sleep_ms 5 ) task_call
        q( rand 9 % async_sleep_ms 60000 async_sleep_ms ) task_call
        let a b in
            q( a | a task_result 5 assert= ) task_start
            q( b | try b task_result drop 1 0 assert= catch ECANCELED neg assert= end ) task_start
            rand 5 % async_sleep_ms
            a task_result 5 assert=
            b task_cancel
        end
    end
end

[* | depth:int] -> [*]
word busy-alone let depth in try depth busy catch drop end end end

test-async "tasks freed from outside, wherever they are"
    1 nowait!
    halloc_count let blocks in
        8 sched_new
        &busy-alone 2 sched_spawn_arg &busy-alone 3 sched_spawn_arg
        &busy-alone 1 sched_spawn_arg &busy-alone 3 sched_spawn_arg
        let s in
            s _async_set_sched_ptr
            try rand 30 % for s _sched_live if s _sched_poll s _sched_round end end catch drop end
            0 _async_set_sched_ptr
            try s sched_free catch drop end
        end
        halloc_count blocks assert=
    end
end

# ---- A server that echoes ----

[* | Fd] -> [*]
word echo-conn
    16 alloc let fd:Fd buf in
        defer buf 16 free fd close ignore ended 1 +! end
        started 1 +!
        while fd buf 16 async_read ignore dup 0 > do fd buf rot async_write_all 0 assert= end drop
    end
end

[* | fd:Fd] -> [*]
word echo-server
    let fd:Fd in
        defer fd close ignore end
        task-group
            begin fd async_accept 0 assert= let c:Fd in q( c | c as Fd echo-conn ) task_start end again
        end
    end
end

const HELLO "hello world, this is a longer message"

[* | Fd] -> [*]
word echo-client
    100 alloc let l:Fd buf in
        l mem_connect let fd:Fd in
            defer buf 100 free fd close ignore end
            fd HELLO async_write_all 0 assert=
            0 while dup 37 < do fd over buf + 100 3 pick - async_read 0 assert= dup 0 assert> + end drop
            buf 37 HELLO assert-str=
        end
    end
end

test-async "a server and its clients"
    0 started! 0 ended!
    free-fd mem_listener let low l in
        task-group
            q( l | l as Fd echo-server ) task_call let server in
                task-group
                    5 for q( l | rand 30 % async_sleep_ms l as Fd echo-client ) task_start end
                end
                server task_cancel
            end
        end
        started @ 5 assert= ended @ 5 assert=
        free-fd low assert=
    end
end

# ---- HTTP ----

global answered
global late         # connections given up by the time limit
global bad          # requests that came to an end too early
global page         # 1000000 bytes: more than a socket takes

[* | fd:Fd] -> [*]
word http-serve
    let fd:Fd in
        8192 http_request_new let req in
            defer req http_request_free fd close ignore end
            req fd http_read_async not if bad 1 +! ret end
            req http_path "/hello" streq not if bad 1 +! ret end
            req http_query "a=1" assert-str=
            req "X-Long" http_header 1 assert= nip 300 assert=
            fd "200 OK" "text/plain" page @ 1000000 1 http_respond_async 0 assert=
            answered 1 +!
        end
    end
end

[* | fd:Fd] -> [*]
word http-conn
    let fd:Fd in
        try 30000 task-group-ms fd http-serve end
        catch ETIMEDOUT neg assert= late 1 +! end
    end
end

[* | Fd] -> [*]
word client-ok
    0 let fd:Fd n in
        defer fd close ignore end
        512 strbuf_new let sb in
            sb "GET /hello?a=1 HTTP/1.1\r\nHost: x\r\nX-Long: " strbuf_append
            300 for 'x' strbuf_append_char end
            "\r\n\r\n" strbuf_append drop
            fd sb strbuf_str async_write_all 0 assert=
            sb strbuf_free
        end
        65536 alloc let buf in
            defer buf 65536 free end
            while fd buf 65536 async_read 0 assert= dup 0 > do n+! end drop
            n 1000000 assert>
        end
    end
end

# (stops in the request line, for longer than the limit or not)
[* | fd:Fd] -> [*]
word client-slow
    let fd:Fd in
        defer fd close ignore end
        fd "GET /he" async_write_all ignore
        rand 2 % if 40000 async_sleep_ms ret end
        fd "llo" async_write_all ignore
        rand 2 % if 50000 async_sleep_ms end
    end
end

# (reads nothing of the answer: the server's task is cancelled as it writes)
[* | fd:Fd] -> [*]
word client-deaf
    let fd:Fd in
        defer fd close ignore end
        fd "GET /hello?a=1 HTTP/1.1\r\nX-Long: " async_write_all ignore
        300 for fd "x" async_write_all ignore end
        fd "\r\n\r\n" async_write_all ignore
        60000 async_sleep_ms
    end
end

# A connection of the server with that client.
[* | client:ptr(... -> ...)] -> [*]
word served
    mem_pair let client a:Fd b:Fd in
        q( a | a as Fd http-conn ) task_start
        q( client b | b as Fd client call ) task_start
    end
end

test-async "HTTP to clients that are quick, slow and deaf"
    0 answered! 0 late! 0 bad!
    1000000 alloc page! page @ 1000000 'b' memset_bytes
    halloc_count free-fd let blocks low in
        task-group &client-ok served &client-ok served &client-slow served &client-deaf served end
        answered @ 2 assert=
        late @ bad @ + 2 assert=
        halloc_count blocks assert=
        free-fd low assert=
    end
    page @ 1000000 free
end

[* | fd:Fd] -> [*]
word http-keep
    let fd:Fd in
        8192 http_request_new let req in
            defer req http_request_free fd close ignore end
            req fd http_read_async
            while do
                fd "200 OK" "text/plain" req http_path 1 http_respond_async if break end
                started 1 +!
                # (what comes behind a body is known once the body is read)
                req fd 100 http_read_body_async let body:str ok in
                    req http_path "/posted" streq if body "hello" assert-str= end
                    ok if body str_free end
                end
                req fd http_read_next_async
            end
        end
    end
end

# Reads until the text has come.
[*, fd:Fd, buf:ptr, text:ptr | len:int] -> [*]
word http-until
    let fd:Fd buf text len in
        0 while dup buf swap text len contains? not do
            fd over buf + 4096 3 pick - async_read 0 assert= dup 0 assert> +
        end drop
    end
end

test-async "HTTP requests one after another"
    0 started!
    halloc_count mem_pair let blocks a:Fd b:Fd in
        task-group
            q( a | a as Fd http-keep ) task_start
            4096 alloc let buf in
                defer buf 4096 free b close ignore end
                b "GET /first HTTP/1.1\r\nHost: x\r\n\r\n" async_write_all ignore
                b buf "/first" http-until
                b "GET /second HTTP/1.1\r\nHost: x\r\n\r\n" async_write_all ignore
                b buf "/second" http-until
            end
        end
        started @ 2 assert=
        halloc_count blocks assert=
    end
end

test-async "HTTP requests sent before the first is answered"
    0 started!
    halloc_count mem_pair let blocks a:Fd b:Fd in
        task-group
            q( a | a as Fd http-keep ) task_start
            4096 alloc let buf in
                defer buf 4096 free b close ignore end
                b "GET /first HTTP/1.1\r\n\r\nPOST /posted HTTP/1.1\r\nContent-Length: 5\r\n\r\nhelloGET /third HTTP/1.1\r\n\r\nGET /fo" async_write_all ignore
                b buf "/third" http-until
                b "urth HTTP/1.1\r\n\r\n" async_write_all ignore
                b buf "/fourth" http-until
                # (where the next one starts is not known: the end)
                b "POST /fifth HTTP/1.1\r\nContent-Length: x\r\n\r\n" async_write_all ignore
                b buf "/fifth" http-until
                0 while b buf 4096 async_read 0 assert= dup 0 > do + end drop 0 assert=
            end
        end
        started @ 5 assert=
        halloc_count blocks assert=
    end
end

# ---- Event loops ----

global the-loop

test-async "a loop's timers"
    0 started! 0 ended!
    monotonic_ns ev_new 0 assert= let t0 loop in
        loop 10 10 q( t0 | drop started 1 +! t0 elapsed_ms started @ 10 * assert= ) ev_timer 0 assert= let w in
            loop 35 0 q( t0 | drop t0 elapsed_ms 35 assert= ended 1 +! ) ev_timer 0 assert= drop
            loop 36 0 q( w | drop w ev_cancel ) ev_timer 0 assert= drop
        end
        loop 1000 0 q( t0 | drop t0 elapsed_ms 1000 assert= ended 1 +! ) ev_timer 0 assert= drop
        loop ev_run
        started @ 3 assert= ended @ 2 assert=
        loop ev_free
    end
end

test-async "a timer that throws has ended"
    0 started!
    ev_new 0 assert= let loop in
        loop 5 0 q( drop 7 throw ) ev_timer 0 assert= drop
        loop 9 0 q( drop started 1 +! ) ev_timer 0 assert= drop
        try loop ev_run 1 0 assert= catch 7 assert= end
        loop ev_run
        started @ 1 assert=
        loop ev_free
    end
end

# What is there, counted.
[* | fd:Fd] -> [*]
word take
    64 alloc let fd:Fd buf in
        ended fd buf 64 syscall.read +!
        buf 64 free
    end
end

[* | fd:Fd] -> [*]
word give let fd:Fd in 5 for i in i async_sleep_ms fd "abc" async_write_all 0 assert= yield end end end

test-async "tasks write, a watcher reads"
    0 started! 0 ended!
    ev_new 0 assert= mem_pair let loop a:Fd b:Fd in
        loop 5 5 q( drop started 1 +! ) ev_timer 0 assert=
        loop a EPOLLIN q( a | drop a as Fd take ) ev_on_fd 0 assert=
        let ticks reads in
            loop 8 sched_new &give b sched_spawn_arg &give b sched_spawn_arg ev_sched_run sched_free
            while ended @ 30 < do loop -1 ev_run_once ignore drop end
            ticks ev_cancel reads ev_cancel
        end
        ended @ 30 assert=
        started @ 2 assert=
        loop ev_free
        a close ignore b close ignore
    end
end

test "ev_events: what a watcher waits for, changed"
    ev_new 0 assert= mem_pair let loop a:Fd b:Fd in
        0 started! 0 ended!
        loop a EPOLLIN q( EPOLLOUT band if 1 started! else 1 ended! end ) ev_on_fd 0 assert= let w in
            loop 0 ev_run_once 0 assert= 0 assert=
            w EPOLLIN EPOLLOUT bor ev_events
            loop 0 ev_run_once ignore drop started @ 1 assert= ended @ 0 assert=
            0 started! w EPOLLIN ev_events
            b "x" write_all 0 assert=
            loop 0 ev_run_once ignore drop started @ 0 assert= ended @ 1 assert=
            w ev_cancel
        end
        loop ev_free a close ignore b close ignore
    end
end

# ---- With hours in place of milliseconds ----

global order

[* | digit:int] -> [*]
word in-order order @ 10 * + order! end

[* | digits:int] -> [*]
word order= order @ swap assert= end

[* | hours:int] -> [*]
word sleeper let hours in hours 3600000 * async_sleep_ms hours in-order end end

test-async "tasks that sleep at once wake in the order of their times"
    0 order!
    monotonic_ns let t0 in
        8 sched_new
        &sleeper 6 sched_spawn_arg &sleeper 2 sched_spawn_arg &sleeper 4 sched_spawn_arg
        sched_run sched_free
        246 order=
        t0 elapsed_ms 6 3600000 * assert=
    end
end

test-async "timers run once, or until cancelled"
    0 order!
    monotonic_ns ev_new 0 assert= 0 let t0 loop ticks in
        loop 2000 0 q( drop 2 in-order ) ev_timer 0 assert= drop
        loop 1000 0 q( drop 1 in-order ) ev_timer 0 assert= drop
        loop 3000 0 q( drop 3 in-order ) ev_timer 0 assert= drop
        0 box_new let n in
            loop 600 600 q( n | n dup box@ rot + box! ) ev_timer 0 assert=
            let w in loop 4000 0 q( w | drop w ev_cancel 4 in-order ) ev_timer 0 assert= drop end
            loop ev_run
            n box@ 6 assert=
            n box_free
        end
        1234 order=
        t0 elapsed_ms 4000 assert=
        loop ev_count 0 assert=
        loop ev_free
    end
end

global pipe-r
global pipe-w
global the-sched

[*] -> [*]
word step-sleeper 40000 async_sleep_ms 5 in-order end

[*] -> [*]
word step-reader
    64 alloc let buf in
        pipe-r @ as Fd buf 64 async_read 0 assert= buf swap "hi" assert-str=
        buf 64 free
    end
    4 in-order
    the-sched @ &step-sleeper sched_spawn drop
end

[*] -> [*]
word step-spawned
    2 in-order
    the-loop @ 15000 0 q( drop 3 in-order pipe-w @ as Fd "hi" syscall.write drop ) ev_timer 0 assert= drop
end

[*] -> [*]
word step-file
    # (a file never waits)
    "/proc/self/stat" O_RDONLY 0 open_file 0 assert= let fd:Fd in
        fd await_readable
        fd close ignore
    end
    1 in-order
    the-loop @ 5000 0 q( drop the-sched @ &step-spawned sched_spawn drop ) ev_timer 0 assert= drop
end

test-async "tasks, watchers and a pipe on one loop"
    0 order!
    open_pipe 0 assert= pipe-w! pipe-r!
    pipe-r @ as Fd set_nonblocking ignore
    monotonic_ns ev_new 0 assert= 8 sched_new 0 box_new let t0 loop sched ticks in
        loop the-loop! sched the-sched!
        loop 1000 1000 q( ticks | ticks dup box@ rot + box! ) ev_timer 0 assert= let w in
            sched &step-reader sched_spawn &step-file sched_spawn
            loop swap ev_sched_run sched_free
            w ev_cancel
        end
        12345 order=
        t0 elapsed_ms 60000 assert=
        ticks box@ dup 59 assert>= 60 assert<=
        ticks box_free
        loop ev_free
    end
    pipe-r @ as Fd close ignore pipe-w @ as Fd close ignore
end

# ---- Groups, watchers and tasks on one loop ----

global to-cancel    # the group a timer of the loop will cancel (0: none)

# Waits for a byte a timer of the loop writes, or gives up before.
[*] -> [*]
word fed-by-timer
    mem_pair let a:Fd b:Fd in
        defer a close ignore b close ignore end
        the-loop @ rand 10 % 0 q( b | drop b as Fd "x" syscall.write drop ) ev_timer 0 assert= drop
        rand 2 % if a await_readable else rand 5 % async_sleep_ms end
        15 async_sleep_ms
    end
end

# Its group is cancelled by a timer of the loop, unless it ends before.
[*] -> [*]
word cut-by-timer
    task_group_current let g in
        g to-cancel!
        defer to-cancel @ g == if 0 to-cancel! end end
        the-loop @ rand 5 % 0 q( drop to-cancel @ dup if task_group_cancel else drop end ) ev_timer 0 assert= drop
        10 async_sleep_ms
    end
end

[* | depth:int] -> [*]
word loop-busy
    let depth in
        started 1 +!
        defer ended 1 +! end
        rand 4 % nap
        rand 4 % 0 == if rand 20 % async_sleep_ms end
        rand 100 % 0 == if 9 throw end
        rand 6 % 0 == if fed-by-timer end
        depth 0 > rand 3 % 0 == and if
            try
                rand 30 % 1 + task-group-ms
                    rand 4 % for q( depth | depth 1 - loop-busy ) task_start end
                    rand 3 % nap
                    rand 5 % 0 == if cut-by-timer end
                end
            catch rand 2 % if drop else throw end end
        end
        rand 4 % nap
    end
end

[*] -> [*]
word loop-top try task-group rand 10 % for q( 3 loop-busy ) task_start end end catch drop end end

@runs 60 test-async "groups on an event loop"
    halloc_count let blocks in
        0 started! 0 ended!
        ev_new 0 assert= the-loop!
        3 for
            the-loop @ 4 sched_new &loop-top sched_spawn &loop-top sched_spawn &loop-top sched_spawn
            ev_sched_run sched_free
        end
        the-loop @ ev_free
        started @ ended @ assert=
        halloc_count blocks assert=
    end
end

[* | k:int] -> [*]
word sched-inner let k in rand 3 % nap 2 async_sleep_ms started k +! end end

[*] -> [*]
word sched-outer
    4 sched_new &sched-inner 1 sched_spawn_arg &sched-inner 2 sched_spawn_arg sched_run sched_free
    rand 3 % nap
    task-group q( rand 5 % async_sleep_ms ended 1 +! ) task_start end
end

@runs 60 test-async "a scheduler in a task"
    0 started! 0 ended!
    halloc_count let blocks in
        task-group 3 for q( sched-outer ) task_start end end
        started @ 9 assert= ended @ 3 assert=
        halloc_count blocks assert=
    end
end

test-async "a quotation of a loop runs a round of it"
    halloc_count ev_new 0 assert= let blocks loop in
        0 order!
        # (both are due at once; the first waits for the others itself)
        loop 5 0 q( loop |
            drop 1 in-order
            while order @ 100 < do loop -1 ev_run_once ignore drop end
            4 in-order ) ev_timer 0 assert= drop
        loop 5 0 q( drop 2 in-order ) ev_timer 0 assert= drop
        loop 7 0 q( loop | drop 3 in-order loop 0 ev_run_once 0 assert= 0 assert= ) ev_timer 0 assert= drop
        loop ev_run
        order @ 1234 == order @ 2134 == or 1 assert=
        loop ev_free
        halloc_count blocks assert=
    end
end
