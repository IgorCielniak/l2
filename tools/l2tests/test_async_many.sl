# async.sl's scheduler with many descriptors: it goes over from poll() to epoll
# by itself, and the tasks do the same as with poll(), in the same order.  What
# epoll does otherwise: files, two tasks that wait for one descriptor, one that is
# closed (and its number used again) while a task waits or while a dup has it
# open, fork.
#
#   tools/l2tests/run.sh tools/l2tests/test_async_many.sl

import stdlib.sl
import async.sl
import errno.sl
import evloop.sl
import except.sl
import fmt.sl
import fs.sl
import core/linux.sl
import process.sl
import lang/quot.sl
import net.sl
import rand.sl
import strbuf.sl
import taskgroup.sl
import test.sl
import time.sl

const CROWD 1000
global crowd                    # the pipes of the tasks that only wait
global log                      # what the tasks did, in order
global done

# A pipe that does not block.
[*] -> [*, r:Fd | w:Fd]
word new_pipe
    8 alloc let ends in
        ends O_NONBLOCK syscall.pipe2 0 assert=
        ends u32@ as Fd ends 4 + u32@ as Fd
        ends 8 free
    end
end

[*] -> [*]
word crowd-open raise_open_files drop CROWD 16 * alloc crowd! CROWD for i in new_pipe let r w in crowd @ i 16 * + dup r ! 8 + w ! end end end
[*] -> [*]
word crowd-close CROWD 2 * for i in crowd @ i 8 * + @ as Fd close ignore end crowd @ CROWD 16 * free end

# Whether the scheduler of the task that runs uses epoll now.
[*] -> [* | bool]
word epoll? sched_current 136 + @ 1 u> end

[*] -> [* | fd:int]
word epoll-fd sched_current 136 + @ @ end

[*] -> [*]
word crowd-end task_group_current task_group_cancel end

# Runs work in a task-group beside them; not on: with poll() only.
[*, work:ptr | on:bool] -> [*]
word many
    let work on in
        crowd-open
        task-group
            on not if sched_current 136 + 1 ! end
            CROWD for i in q( i | crowd @ i 16 * + @ as Fd await_readable ) task_start end
            150 for yield end
            epoll? on assert=
            # (epoll has two descriptors: the numbers are the same without it)
            on not if 0 syscall.dup 0 syscall.dup else -1 -1 end let x y in
                work call
                on not if x as Fd close ignore y as Fd close ignore end
            end
            crowd-end
        end
        crowd-close
    end
end

[* | w:Fd] -> [*]
word put let w:Fd in w "x" syscall.write 1 assert= end end
# (the count, or the error)
[* | Fd] -> [* | int]
word get
    8 alloc let r:Fd b in
        defer b 8 free end
        r b 8 async_read let n err in err if err as int else n end end
    end
end

# ---- What is the same ----

[*] -> [*]
word reads-and-writes
    new_pipe new_pipe let r1 w1 r2 w2 in
        0 done!
        task-group
            q( r1 w2 | 300 for r1 as Fd get 1 assert= w2 as Fd put end ) task_start
            300 for w1 put r2 get 1 assert= done 1 +! end
        end
        done @ 300 assert=
        epoll? assert-true
        r1 close ignore w1 close ignore r2 close ignore w2 close ignore
    end
end
test "a task that reads what another writes" &reads-and-writes 1 many end

[*] -> [*]
word sleeps
    monotonic_ns 0 done!
    let t0 in
        task-group 3 for i in q( i | 20 i 5 * + async_sleep_ms done @ i assert= done 1 +! ) task_start end end
        monotonic_ns t0 - 30000000 assert>=
        epoll? assert-true
    end
end
test "tasks that sleep wake in the order of their times" &sleeps 1 many end

# Descriptors of the same number, one after another: each is another one to epoll.
[*] -> [*]
word one-number
    0 200 for
        new_pipe let r w in
            dup if r over assert= else drop r end
            q( w | yield yield w as Fd put ) task_start
            r get 1 assert=
            r close ignore w close ignore
        end
    end drop
    epoll? assert-true
end
test "a number that is closed and used again" &one-number 1 many end

# ---- One descriptor, several tasks ----

[*] -> [*]
word two-readers
    new_pipe let r w in
        0 done!
        task-group
            3 for q( r | r as Fd await_readable done 1 +! ) task_start end
            5 for yield end done @ 0 assert=
            w put
            5 for yield end done @ 3 assert=
        end
        r close ignore w close ignore
    end
end
test "all the tasks that wait for a descriptor are told" &two-readers 1 many end

[*] -> [*]
word reader-and-writer
    8 alloc let s in
        1 1 O_NONBLOCK bor 0 s syscall.socketpair 0 assert=
        s u32@ as Fd s 4 + u32@ as Fd let a b in
            # (a is full: one waits to write, one to read)
            65536 alloc let buf in
                while a buf 65536 syscall.write 0 > do end
                0 done!
                task-group
                    q( a | a as Fd await_writable 10 done+! ) task_start
                    q( a | a as Fd await_readable 1 done+! ) task_start
                    q( a | a as Fd await_writable 10 done+! ) task_start
                    5 for yield end done @ 0 assert=
                    b put
                    5 for yield end done @ 1 assert=
                    while b buf 65536 syscall.read 0 > do end
                    5 for yield end done @ 21 assert=
                end
                buf 65536 free
            end
            a close ignore b close ignore
        end
        s 8 free
    end
end
test "a task that reads and tasks that write the same socket" &reader-and-writer 1 many end

# ---- What epoll does not say, or not so ----

# ---- Descriptors that had no more (await_drained) ----

# A read of up to n bytes, that waits when a read has shown that there is nothing.
[*, r:Fd | n:int] -> [* | n:int]
word get-new
    8 alloc let r:Fd n b in
        defer b 8 free end
        begin
            r b n syscall.read let got in
                got EAGAIN neg != if got break end
                r POLLIN await_drained
            end
        again
    end
end

[*] -> [* | n:int]
word epoll-calls sched_current 136 + @ 8 + @ end

[*] -> [*]
word new-only
    new_pipe new_pipe let r1 w1 r2 w2 in
        r1 as Fd async_fd_new r2 as Fd async_fd_new
        task-group
            q( r1 w2 | 300 for r1 as Fd 8 get-new 1 assert= w2 as Fd put end ) task_start
            2 for w1 put r2 8 get-new 1 assert= end
            epoll-calls let before in
                298 for w1 put r2 8 get-new 1 assert= end
                # (a call for each time they wait would be 600)
                epoll-calls before - 20 assert<
            end
        end
        epoll? assert-true
        r1 close ignore w1 close ignore r2 close ignore w2 close ignore
    end
end
test "waiting again for a descriptor that had no more takes no call" &new-only 1 many end

[*] -> [*]
word new-meanwhile
    new_pipe let r w in
        r async_fd_new
        0 done!
        task-group
            q( r | r as Fd 1 get-new 1 assert= done 1 +!
                   # (more comes while it does something else)
                   10 for yield end
                   3 for r as Fd 1 get-new 1 assert= done 1 +! end
                   # (and then the end)
                   r as Fd 8 get-new 0 assert= done 1 +! ) task_start
            5 for yield end  done @ 0 assert=
            w put  5 for yield end  done @ 1 assert=
            w put w put  20 for yield end  done @ 3 assert=
            w put  5 for yield end  done @ 4 assert=
            w close ignore  5 for yield end  done @ 5 assert=
        end
        r close ignore
    end
end
test "what comes while no task waits for it is not lost" &new-meanwhile 1 many end

[*] -> [*]
word new-end
    8 alloc let s in
        1 1 O_NONBLOCK bor 0 s syscall.socketpair 0 assert=
        s u32@ as Fd s 4 + u32@ as Fd let a b in
            a async_fd_new
            0 done!
            task-group
                q( a | a as Fd 8 get-new 1 assert= done 1 +!
                       # (less than there was room for: the next read is only tried when there is something)
                       a as Fd POLLIN await_drained  a as Fd 8 get-new 0 assert= done 1 +! ) task_start
                5 for yield end  done @ 0 assert=
                # (both at once)
                b put b SHUT_WR sock_shutdown ignore
                5 for yield end  done @ 2 assert=
            end
            a close ignore b close ignore
        end
        s 8 free
    end
end
test "the end that came with the last bytes is told" &new-end 1 many end

[*] -> [*]
word new-both
    8 alloc let s in
        1 1 O_NONBLOCK bor 0 s syscall.socketpair 0 assert=
        s u32@ as Fd s 4 + u32@ as Fd let a b in
            a async_fd_new
            65536 alloc let buf in
                while a buf 65536 syscall.write 0 > do end
                0 done!
                task-group
                    q( a | a as Fd POLLOUT await_drained 10 done+! ) task_start
                    q( a | a as Fd POLLIN await_drained 1 done+! ) task_start
                    5 for yield end done @ 0 assert=
                    b put
                    5 for yield end done @ 1 assert=
                    # (beside them one that waits in the other way)
                    q( a | a as Fd await_writable 100 done+! ) task_start
                    5 for yield end done @ 1 assert=
                    while b buf 65536 syscall.read 0 > do end
                    5 for yield end done @ 111 assert=
                end
                buf 65536 free
            end
            a close ignore b close ignore
        end
        s 8 free
    end
end
test "one reads and one writes a descriptor that had no more" &new-both 1 many end

[*] -> [*]
word new-number
    0 200 for
        new_pipe let r w in
            dup if r over assert= else drop r end
            r async_fd_new
            q( w | yield yield w as Fd put ) task_start
            r 8 get-new 1 assert=
            r close ignore w close ignore
        end
    end drop
    epoll? assert-true
end
test "a number that is used again, told by async_fd_new" &new-number 1 many end

[*] -> [*]
word a-file
    "/proc/self/exe" file_open_read let f:Fd in
        0 done!
        task-group
            q( f | f as Fd await_readable done 1 +! ) task_start
            q( f | f as Fd get 8 assert= done 1 +! ) task_start
            5 for yield end
            done @ 2 assert=
        end
        epoll? assert-true
        f close ignore
    end
end
[*, ptr | int] -> [* | Fd]
word file_open_read drop O_RDONLY 0 syscall.open as Fd end
test "a file is ready at once" &a-file 1 many end

[*] -> [*]
word closed-while-waiting
    new_pipe let r w in
        0 done!
        task-group
            q( r | r as Fd get done! ) task_start
            3 for yield end
            # (not by `close`: nothing in the library sees it)
            r syscall.close drop
        end
        done @ EBADF neg assert=
        w close ignore
    end
end
test "a descriptor closed while a task waits for it: the task is told" &closed-while-waiting 1 many end

[*] -> [*]
word taken-over
    new_pipe let r w in
        0 done!
        task-group
            q( r | r as Fd get done! ) task_start
            3 for yield end
            r syscall.close drop
            new_pipe let r2 w2 in
                r2 r assert=
                w2 put
                task-group 2000 task-group-ms while done @ 0 == do 1 async_sleep_ms end end end
                done @ 1 assert=
                w2 close ignore
            end
        end
        r close ignore w close ignore
    end
end
test "a number that is another descriptor's while a task waits: the task gets that one's" &taken-over 1 many end

# The old one is still open by a dup, and tells epoll what comes for it.
[*] -> [*]
word old-by-dup
    new_pipe let r w in
        w put r get 1 assert=
        # (epoll was asked to tell of it, and has not yet)
        task-group q( r | r as Fd get drop ) task_start 3 for yield end crowd-end end
        r syscall.dup as Fd let copy in
            r close ignore
            new_pipe let r2 w2 in
                r2 r assert=
                0 done!
                task-group
                    q( r2 | r2 as Fd await_readable done 1 +! ) task_start
                    3 for yield end
                    w put
                    10 for yield end
                    done @ 0 assert=
                    w2 put
                end
                done @ 1 assert=
                r2 close ignore w2 close ignore
            end
            copy close ignore w close ignore
        end
    end
end
test "the descriptor a number had before, open by a dup, wakes no one" &old-by-dup 1 many end

# ---- Tasks that stop waiting ----

[*] -> [*]
word given-up
    new_pipe new_pipe let r w r2 w2 in
        100 for
            task-group q( r | r as Fd get drop ) task_start 2 for yield end crowd-end end
        end
        try 5 task-group-ms q( r | r as Fd get drop ) task_start end 0 catch end ETIMEDOUT neg assert=
        0 done!
        task-group
            q( r2 | r2 as Fd get done! ) task_start
            3 for yield end
            w put 3 for yield end done @ 0 assert=
            w2 put
        end
        done @ 1 assert=
        r get 1 assert=
        r close ignore w close ignore r2 close ignore w2 close ignore
    end
end
test "tasks that are cancelled while they wait"
    &given-up 1 many
end

# ---- Back to poll() ----

# (a hundred of the crowd wait on)
[*] -> [*]
word all-busy
    1 done!
    epoll? assert-true
    CROWD 100 - for i in crowd @ i 16 * + 8 + @ as Fd put end
    new_pipe let r w in
        w put
        # (these are ready each time)
        task-group
            CROWD for q( r | 150 for r as Fd await_readable end ) task_start end
            q( r | 140 for r as Fd await_readable end epoll? done! ) task_start
        end
        done @ 0 assert=
        r close ignore w close ignore
    end
    100 for i in crowd @ CROWD 1 - i - 16 * + 8 + @ as Fd put end
end
test "when many are ready it is poll() again" &all-busy 1 many end

# (each round takes longer than the time after which all are looked at)
[*] -> [*]
word all-busy-long
    1 done!
    epoll? assert-true
    CROWD 100 - for i in crowd @ i 16 * + 8 + @ as Fd put end
    new_pipe let r w in
        w put
        task-group
            CROWD for q( r | 10 for r as Fd await_readable end ) task_start end
            # (after the others, whose turns have set the time)
            q( r | 10 for r as Fd await_readable 30 sleep_ms end epoll? done! ) task_start
        end
        done @ 0 assert=
        r close ignore w close ignore
    end
    100 for i in crowd @ CROWD 1 - i - 16 * + 8 + @ as Fd put end
end
test "when many are ready it is poll() again, however long a round takes" &all-busy-long 1 many end

# ---- fork ----

test "a child of fork and its parent go on, each with its own"
    crowd-open
    new_pipe new_pipe let r w r2 w2 in
        task-group
            CROWD for i in q( i | crowd @ i 16 * + @ as Fd await_readable ) task_start end
            150 for yield end epoll? assert-true
            q( r | r as Fd get done! ) task_start
            5 for yield end
            epoll-fd fork 0 assert= let shared pid in
                pid 0 == if
                    # (the child: its own wakes, and what it reads is not lost to it)
                    1 9 0 0 0 syscall.prctl drop
                    150 for yield end
                    epoll? if epoll-fd shared == else 1 end if 3 syscall.exit_group drop end
                    new_pipe let r3 w3 in
                        q( w3 | 5 async_sleep_ms w3 as Fd put ) task_start
                        r3 get 1 == if w2 put 0 else 4 end syscall.exit_group drop
                    end
                end
                r2 get 1 assert=
                epoll? assert-true
                50 for q( w | w as Fd drop yield ) task_start yield end
                w put
                5 async_sleep_ms
                done @ 1 assert=
                8 alloc let st in pid st 0 0 syscall.wait4 pid assert= st u32@ 0 assert= st 8 free end
            end
            crowd-end
        end
        r close ignore w close ignore r2 close ignore w2 close ignore
    end
    crowd-close
end

# ---- A listening socket of several processes ----

const TAKERS 3

# Takes connections for ever; at `counts`: how many it took.
[*, listener:Fd, counts:ptr | shared:bool] -> [*]
word takes
    let listener:Fd counts shared in
        8 sched_new q( listener shared counts |
            async_epoll
            begin
                shared if listener await_shared else listener await_readable end
                begin
                    listener 0 0 O_NONBLOCK syscall.accept4 dup 0 < if drop break end
                    syscall.close drop
                    counts 1 +!
                again
            again
        ) swap over &qcall swap sched_spawn_arg nip sched_run drop
    end
end

# How often the process went to sleep.
[* | pid:int] -> [* | n:int]
word sleeps-of
    "/proc/%d/status" sprintf let path:str in
        path file_read 0 assert= let text:str in
            text "voluntary_ctxt_switches:\t" index_of 25 + let at in text.ptr at + text.len at - '\n' cut_char 2drop parse_int drop end
            text str_free
        end
        path str_free
    end
end

# How often all of them slept for 60 connections that came one after the other.
[* | shared:bool] -> [* | n:int]
word wakes
    INADDR_LOOPBACK 0 64 tcp_listen 0 assert= 0 as ptr 4096 3 MAP_SHARED 32 bor -1 0 syscall.mmap TAKERS 8 * alloc
    let shared listener:Fd counts pids in
        listener set_nonblocking ignore
        TAKERS for i in
            fork 0 assert= let pid in
                pid 0 == if 1 9 0 0 0 syscall.prctl drop listener counts i 8 * + shared takes 0 syscall.exit_group drop end
                pids i 8 * + pid !
            end
        end
        50 sleep_ms
        60 for INADDR_LOOPBACK listener sock_local_port 0 assert= tcp_connect 0 assert= close ignore 2 sleep_ms end
        50 sleep_ms
        0 TAKERS for i in pids i 8 * + @ sleeps-of + end
        0 TAKERS for i in counts i 8 * + @ + end
        TAKERS for i in pids i 8 * + @ as Pid SIGKILL kill ignore pids i 8 * + @ as Pid wait_code ignore end
        listener close ignore pids TAKERS 8 * free counts 4096 syscall.munmap drop
        60 assert=
    end
end
test "a connection wakes one of the processes that wait with await_shared"
    1 wakes 0 wakes let one all in one all 2 / assert< end
end

# ---- The same as with poll(), at random ----

const PIPES 12
global pipes
global by_epoll                 # how many of main's 400 rounds were with epoll
[*] -> [* | any]
word pipe-end PIPES rand_below 8 * pipes @ + end
[* | int] -> [* | int]
word rand_below rand swap % end
[*, a:int, b:int | c:any] -> [*]
word say let a b c in log @ a strbuf_append_int " " strbuf_append b strbuf_append_int " " strbuf_append c as int strbuf_append_int "\n" strbuf_append log! end end

[* | me:int] -> [*]
word step
    let me in
        rand 10 % let op in
            op 4 < if pipe-end u32@ as Fd get me 1 rot say
            elif op 7 < if pipe-end 4 + u32@ as Fd "abc" syscall.write me 2 rot say
            elif op 7 == if
                # (numbers used again and again)
                new_pipe let r w in
                    q( w | rand 3 % for yield end w as Fd put ) task_start
                    r get me 3 rot say
                    me 3 r say
                    r close ignore w close ignore
                end
            elif op 8 == if pipe-end u32@ as Fd await_readable me 4 0 say
            else rand 5 % for yield end end
        end
    end
end
[*] -> [*]
word steps
    PIPES 8 * alloc pipes!
    PIPES for i in pipes @ i 8 * + O_NONBLOCK syscall.pipe2 0 assert= end
    task-group
        30 for i in q( i | 40 for i step end ) task_start end
        0 by_epoll!
        400 for yield epoll? if by_epoll 1 +! end PIPES for i in pipes @ i 8 * + 4 + u32@ as Fd "q" syscall.write drop end end
        task_group_current task_group_cancel
    end
    PIPES 2 * for i in pipes @ i 4 * + u32@ as Fd close ignore end
    pipes @ PIPES 8 * free
end

test-each "at random: what the tasks do, in order, is what they do with poll()" ( 1 ) ( 2 ) ( 3 ) ( 4 ) ( 5 ) ( 6 ) ( 7 ) ( 8 )
    let seed in
        65536 strbuf_new log! seed srand &steps 0 many log @ strbuf_str str_copy
        log @ strbuf_free
        65536 strbuf_new log! seed srand &steps 1 many
        let polled:str in
            polled.len 5000 assert>
            by_epoll @ 300 assert>
            log @ strbuf_str polled assert-str=
        end
        log @ strbuf_free
    end
end

# ---- What one task costs beside them ----

# op, 20 times, tells epoll of a descriptor at most `most` times each: what waits
# and has not changed is not told again.
[*, op:Quot | most:int] -> [*]
word calls-for
    let op most in
        2 for op qcall end
        epoll? assert-true
        sched_current 136 + @ 8 + @
        let before in
            20 for op qcall end
            epoll? assert-true
            # (some for all: a look at them may come in between)
            sched_current 136 + @ 8 + @ before - most 20 * 5 + assert<=
        end
    end
end

[*] -> [*]
word idle-end crowd @ @ as Fd await_readable end
[*] -> [*]
word op-task task-group q( 0 drop ) task_start end end
[*] -> [*]
word op-client
    new_pipe let r w in
        task-group
            q( r | 30000 task-group-ms r as Fd get 1 assert= end ) task_start
            yield w put
        end
        r close ignore w close ignore
    end
end
[*] -> [*]
word op-limit 30000 task-group-ms yield end end
[*] -> [*]
word op-cancel task-group q( idle-end ) task_call yield task_cancel end end
[*] -> [*]
word op-cancel-new task-group q( idle-end ) task_call task_cancel end end
[*] -> [*]
word op-cancel-group
    try
        task-group q( idle-end ) task_start yield task_group_current task_group_cancel end
    catch ECANCELED neg assert= end
end

[*] -> [*]
word costs
    q( op-task ) 1 calls-for
    q( op-client ) 8 calls-for
    q( op-limit ) 3 calls-for
    q( op-cancel ) 2 calls-for
    q( op-cancel-new ) 2 calls-for
    q( op-cancel-group ) 2 calls-for
end
test "a task that starts, ends, has a time limit or is cancelled: only its own descriptors are told to epoll" &costs 1 many end

global sleeper
[*] -> [*]
word set-from-outside
    new_pipe let r w in
        0 done!
        task-group
            q( current_task sleeper! task_park done 1 +! ) task_start
            3 for yield end
            sleeper @ let t in t 56 + r ! t 64 + POLLIN ! t TASK_WAITING task_set_status end
            5 for yield end done @ 0 assert=
            w put
            5 for yield end done @ 1 assert=
        end
        r get 1 assert=
        # (by one in a later slot, and then no task can run)
        task-group
            q( current_task sleeper! task_park done 1 +! ) task_start
            q( r w |
                sleeper @ let t in t 56 + r ! t 64 + POLLIN ! t TASK_WAITING task_set_status end
                1 async_sleep_ms
                w as Fd put
                5 for yield end done @ 2 assert=
            ) task_start
        end
        epoll? assert-true
        r close ignore w close ignore
    end
end
test "a task that another one has wait (task_set_status) waits" &set-from-outside 1 many end

# ---- One that ends while others wait ----

[*] -> [*]
word ends-beside-others
    new_pipe let r w in
        0 done! 0 log!
        task-group
            q( r | defer log 1 +! end r as Fd await_readable done 100 +! ) task_call
            3 for q( r | r as Fd await_readable done 1 +! ) task_start end
            q( r | try 1 task-group-ms r as Fd await_readable done 100 +! end catch ETIMEDOUT neg assert= log 10 +! end ) task_start
            3 for yield end
            task_cancel
            while log @ 11 < do 1 async_sleep_ms end
            done @ 0 assert=
            w put
            5 for yield end
            done @ 3 assert= log @ 11 assert=
        end
        epoll? assert-true
        r close ignore w close ignore
    end
end
test "a task that is cancelled, or whose time is up, while others wait for the same descriptor" &ends-beside-others 1 many end

[*] -> [*]
word same-turn
    0 done!
    50 for
        new_pipe let r w in
            task-group
                q( r | r as Fd await_readable done 1000 +! ) task_call
                yield
                # (all this before any other task runs)
                task_cancel
                r close ignore w close ignore
                new_pipe let r2 w2 in
                    r2 r assert=
                    q( r2 | r2 as Fd get 1 assert= done 1 +! ) task_start
                    3 for yield end
                    w2 put
                    5 for yield end
                    r2 close ignore w2 close ignore
                end
            end
        end
    end
    done @ 50 assert=
    epoll? assert-true
end
test "a number closed and used again by a new task in the same turn" &same-turn 1 many end

const LIMITED 1500
test "1500 tasks that wait, each with a time limit: one more costs what it costs alone, and each is told once that its time is up"
    raise_open_files drop
    new_pipe let r w in
        0 done! 0 log!
        task-group
            LIMITED for i in
                # (every third one's time is up soon)
                r syscall.dup i 3 % 0 == if 300 else 600000 end
                let fd ms in
                    q( fd ms |
                        defer fd as Fd close ignore end
                        try ms task-group-ms fd as Fd await_readable done 1 +! end
                        catch ETIMEDOUT neg assert= log 1 +! end
                    ) task_start
                end
            end
            50 for yield end
            epoll? assert-true
            sched_current 136 + @ 8 + @
            let before in
                20 for op-task op-limit op-client end
                # (and those whose time was up meanwhile, twice each at most)
                sched_current 136 + @ 8 + @ before - 12 20 * log @ 2 * + 5 + assert<=
            end
            while log @ LIMITED 3 / < do 5 async_sleep_ms end
            log @ 500 assert= done @ 0 assert=
            w put
            while done @ 1000 < do yield end
            log @ 500 assert=
        end
        r close ignore w close ignore
    end
end

# ---- Slots ----

test "a task gets the slot of a finished one whenever there is one, also as the scheduler grows"
    7 srand
    task-group
        0 let peak in
            400 for
                rand 12 % for
                    task_group_current task_group_count 1 + peak max peak!
                    q( rand 40 % for yield end ) task_start
                end
                yield
            end
            peak 100 assert>
            sched_current sched_task_count peak 1 + assert=
        end
    end
end

# (each runs until it first waits)
test "tasks cancelled before they ran end there, also when the scheduler grows meanwhile"
    0 done!
    task-group
        200 for i in
            q( done 1 +! 1000 async_sleep_ms ) task_call
            i 3 % 0 == if task_cancel else drop end
        end
        3 for yield end
        done @ 200 assert=
        task_group_current task_group_count 133 assert=
        task_group_current task_group_cancel
    end
end

# ---- ev_sched_run ----

global ticks
global loop_now
[*] -> [*]
word on-the-loop
    0 done! 0 ticks!
    ev_new 0 assert= let loop in
        loop loop_now!
        loop 1 1 q( drop ticks 1 +! ) ev_timer 0 assert= drop
        loop 8 sched_new &loop-tasks sched_spawn ev_sched_run sched_free
        loop ev_count 1 assert=
        loop ev_free
    end
    done @ 200 assert=
    ticks @ 1 assert>=
end
[*] -> [*]
word loop-work
    new_pipe let r w in
        200 for
            task-group q( r | r as Fd get 1 assert= done 1 +! ) task_start yield w put end
        end
        # (the timer's turn too, by its descriptor alone)
        3 for 2 async_sleep_ms end
        # (and alone, when all have been looked at: that is 12 ms after a task ran)
        loop_now @ 100 0 q( drop sleeper @ task_wake ) ev_timer 0 assert= drop
        current_task sleeper! task_park
        r close ignore w close ignore
    end
    epoll? assert-true
end
[*] -> [*]
word loop-tasks &loop-work 1 many end
test "on an event loop: its timer and the tasks, with epoll beside many that wait" &on-the-loop call end

[*] -> [*]
word loop-only-parked
    ev_new 0 assert= let loop in
        loop 5 0 q( drop sleeper @ task_wake ) ev_timer 0 assert= drop
        loop 8 sched_new &parks sched_spawn ev_sched_run sched_free
        loop ev_free
    end
end
[*] -> [*]
word parks current_task sleeper! task_park done 1 +! end
test "on an event loop: a watcher wakes the only task, which is parked"
    0 done! loop-only-parked done @ 1 assert=
end
test "on an event loop: tasks that all wait for each other, and no watcher"
    assert-raises ( ev_new 0 assert= 8 sched_new &parks sched_spawn ev_sched_run drop )
end

test "on an event loop: a task waits for a descriptor that a watcher has too, and for a file"
    new_pipe let r w in
        0 done! 0 ticks!
        ev_new 0 assert= let loop in
            loop r EPOLLIN q( drop ticks 1 +! ) ev_on_fd 0 assert= let watcher in
                loop 8 sched_new
                q( r w watcher |
                    task-group
                        q( r | r as Fd await_readable done 1 +! ) task_start
                        q( "/proc/self/exe" file_open_read let f:Fd in f get 8 assert= f close ignore done 10 +! end ) task_start
                        5 for yield end
                        done @ 10 assert= ticks @ 0 assert=
                        w as Fd put
                        while done @ 11 < ticks @ 0 == or do yield end
                        watcher ev_cancel
                    end
                ) swap over &qcall swap sched_spawn_arg nip ev_sched_run sched_free
            end
            loop ev_free
        end
        r close ignore w close ignore
    end
end
