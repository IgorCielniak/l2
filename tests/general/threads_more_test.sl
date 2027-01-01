# threads.sl's words no other test calls: futex_wait (a value that
# differs: -11; a sleep ended by futex_wake) and futex_wake (no one
# waiting: 0); thread_yield in a spin loop; cond_init, cond_new,
# cond_free and cond_broadcast (one broadcast wakes all three waiting
# threads); rw_read_lock and rw_read_unlock (two readers at once, a writer
# kept waiting until the last reader leaves); thread_puts, thread_eputs and
# thread_puti from a thread; thread_hrealloc (the bytes kept); and
# exit_process from a thread ending the whole process (in a child process,
# whose main thread waits for that thread forever); and core.sl's
# _tls_lock in a cell at an odd address (as a global's may be): a thread
# waiting for it sleeps.
import stdlib.sl
import hma.sl
import core/mem.sl
import process.sl
import threads.sl
import lang/gvars.sl

# (futex-cell, not cell: a global's cell! would replace core's)
global futex-cell
global flag
global cond
global lock
global waiting
global rw

# Sleeps on the futex cell while it holds 0: futex_wait's result.
[* | arg:any] -> [* | res:int]
word sleeper drop futex-cell @ 0 futex_wait end

word futexes
    8 alloc futex-cell!
    futex-cell @ 0 !
    # the value is not the one expected: at once
    futex-cell @ 5 futex_wait puti 32 putc
    futex-cell @ 1 futex_wake puti cr
    &sleeper 0 thread_spawn ignore
    let t in
        # wake it (again and again, until it was sleeping when woken)
        begin futex-cell @ 1 futex_wake 0 > t thread_done? or if break end thread_yield again
        t thread_join puti cr
        t thread_free
    end
    futex-cell @ 8 free
end

# Waits for the flag with thread_yield, then answers with arg + 1.
[* | arg:int] -> [* | res:int]
word spinner
    begin flag @ atomic_load 0 != if 1 + ret end thread_yield again
end

word yielding
    8 alloc flag!
    flag @ 0 atomic_store
    &spinner 41 thread_spawn ignore
    let t in
        thread_yield
        flag @ 1 atomic_store
        t thread_join puti cr
        t thread_free
    end
    flag @ 8 free
end

# Counts itself waiting, then waits on the condition variable until the
# flag is set: 1.
[* | arg:any] -> [* | res:int]
word waiter
    drop
    lock @ mutex_lock
    waiting 1 atomic_add drop
    while flag @ @ 0 == do cond @ lock @ cond_wait end
    lock @ mutex_unlock
    1
end

word conditions
    cond_new cond!
    mutex_new lock!
    # a condition variable made in a cell of one's own: 0
    8 alloc dup 99 ! dup cond_init dup @ puti cr 8 free
    8 alloc flag!
    flag @ 0 !
    0 waiting!
    &waiter 0 thread_spawn ignore &waiter 0 thread_spawn ignore &waiter 0 thread_spawn ignore
    let a b c in
        # all three waiting (each counted itself, under the lock)
        begin waiting atomic_load 3 == if break end thread_yield again
        lock @ mutex_lock
        flag @ 1 !
        cond @ cond_broadcast
        lock @ mutex_unlock
        a thread_join b thread_join + c thread_join + puti cr
        a thread_free b thread_free c thread_free
    end
    flag @ 8 free
    cond @ cond_free lock @ mutex_free
end

# Takes the lock for reading (while main holds it so too), says so through
# the flag, and gives it back: 1.
[* | arg:any] -> [* | res:int]
word reader
    drop
    rw @ rw_read_lock
    flag @ 1 atomic_store
    rw @ rw_read_unlock
    1
end

# Takes the lock for writing and records that in the flag: 2.
[* | arg:any] -> [* | res:int]
word writer
    drop
    rw @ rw_write_lock
    flag @ 2 atomic_store
    rw @ rw_write_unlock
    2
end

word readwrite
    rw_new rw!
    8 alloc flag!
    flag @ 0 atomic_store
    rw @ rw_read_lock
    # a second reader gets in while main reads
    &reader 0 thread_spawn ignore
    let t in
        t thread_join puti 32 putc
        flag @ atomic_load puti cr
        t thread_free
    end
    # a writer waits while main reads
    flag @ 0 atomic_store
    &writer 0 thread_spawn ignore
    let t in
        10 for thread_yield end
        flag @ atomic_load puti 32 putc
        rw @ rw_read_unlock
        t thread_join puti 32 putc
        flag @ atomic_load puti cr
        t thread_free
    end
    flag @ 8 free
    rw @ rw_free
end

# Prints lines of its own, and grows a block of the heap: 1 when its
# bytes were kept.
[* | arg:any] -> [* | res:bool]
word printer
    drop
    "from a thread" thread_puts
    12345 thread_puti
    "to stderr from a thread" thread_eputs
    16 thread_halloc
    dup 16 77 memset_bytes
    8192 thread_hrealloc
    dup 15 + u8@ 77 == swap
    dup 8191 + 1 u8!
    thread_hfree
end

word printing
    &printer 0 thread_spawn ignore
    let t in
        t thread_join puti cr
        t thread_free
    end
end

# Ends the whole process with exit code arg.
[* | arg:int] -> [* | res:int]
word ender exit_process 0 end

word ending
    fork if "no fork" die end
    dup 0 == if
        drop
        &ender 7 thread_spawn ignore
        # only the thread's exit_process ends this
        thread_join 100 exit
    end
    0 waitpid ignore nip exit_code puti cr
end

# The CPU time the calling thread used.
[*] -> [* | ms:int]
word thread_cpu_ms
    16 alloc
    let ts in
        3 ts syscall.clock_gettime drop
        ts @ 1000 * ts 8 + @ 1000000 / +
        ts 16 free
    end
end

# Waits for the lock: 1 when it slept meanwhile.
[* | cell:ptr] -> [* | res:bool]
word locker
    flag @ 1 atomic_store
    dup _tls_lock _tls_unlock
    thread_cpu_ms 30 <
end

word odd-lock
    8 alloc flag!
    flag @ 0 atomic_store
    16 alloc
    let block in
        block 16 memzero
        block 1 +
        let cell in
            # (the lock is one once a thread runs)
            &spinner 0 flag @ 1 atomic_store thread_spawn ignore dup thread_join drop thread_free
            flag @ 0 atomic_store
            cell _tls_lock
            &locker cell thread_spawn ignore
            let t in
                begin flag @ atomic_load if break end thread_yield again
                400 sleep_ms
                cell _tls_unlock
                t thread_join puti 32 putc
                # (free again, nothing beside the cell written)
                block @ block 8 + @ bor puti cr
                t thread_free
            end
        end
        block 16 free
    end
    flag @ 8 free
end

word main futexes yielding conditions readwrite printing odd-lock ending 0 end
