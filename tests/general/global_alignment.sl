# A global, a sized_global and the stdlib's own cells are at multiples of 8,
# whatever stands before them in the program's data; so a mutex in a global
# sleeps when it is contended (the kernel waits on no unaligned word).

import stdlib.sl
import gvars.sl
import threads.sl
import time.sl

#raw-bss [*] -> [*]
word raw-bss "raw_bss: resb 5" ct-output-append-bss end
immediate compile-only
raw-bss

import slab.sl

sized_global odd-a 3
global after-a
sized_global odd-b 13
sized_global buffer 32
#raw-byte [*] -> [*]
word raw-byte "raw_byte: db 7" ct-output-append-data end
immediate compile-only
raw-byte
global lock
sized_global odd-c 1
sized_global ready 8

#slab-state [*] -> [* | addr]
# slab.sl's cells, in the bss after raw_bss.
:asm slab-state {
    sub r12, 8
    lea rax, [rel slab_state]
    mov [r12], rax
}
;

#raw@ [*] -> [* | n]
:asm raw@ {
    sub r12, 8
    movzx eax, byte [rel raw_byte]
    add al, [rel raw_bss]
    mov [r12], rax
}
;

#thread-cpu-ms [*] -> [* | ms]
# The CPU time the calling thread used.
word thread-cpu-ms
    16 alloc
    let ts in
        3 ts syscall.clock_gettime drop
        ts @ 1000 * ts 8 + @ 1000000 / +
        ts 16 free
    end
end

#waiter [* | mutex] -> [* | slept]
# Takes the lock main holds: 1 when it slept meanwhile, 0 when it spun.
word waiter
    ready 1 atomic_store
    dup mutex_lock mutex_unlock
    thread-cpu-ms 60 <
end

word contended
    lock mutex_init
    lock mutex_lock
    &waiter lock thread_spawn
    let t in
        begin ready atomic_load if break end thread_yield again
        400 sleep_ms
        lock mutex_unlock
        t thread_join puti cr
        t thread_free
    end
end

#misaligned [* | addr] -> [* | rest]
word misaligned 7 band end

word main
    "text of an odd size" puts
    after-a misaligned puti 32 putc
    buffer misaligned puti 32 putc
    lock misaligned puti 32 putc
    ready misaligned puti 32 putc
    slab-state misaligned puti 32 putc
    raw@ puti cr
    # (each still a cell of its own)
    after-a -1 ! odd-a u8@ odd-a 2 + u8@ bor odd-b u8@ bor puti cr
    contended
    0
end
