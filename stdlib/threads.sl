# threads - OS threads, mutexes, condition variables, semaphores and atomics
#
#   word square dup * end           # [* | arg] -> [* | result]
#   &square 7 thread_spawn          # a handle, or a negative errno
#   dup thread_join puti cr         # 49: what the word left on its stack
#   thread_free
#
#   mutex_new                       # unlocked
#   dup mutex_lock ... dup mutex_unlock
#   mutex_free
#
#   counter 1 atomic_add drop       # an atomic increment of the cell
#
# A thread is a clone(2) of this process sharing its memory, files and
# signal handlers.  It runs its word on stacks of its own: a data stack
# (64 KiB), a return stack (64 KiB) and a native stack (256 KiB), in one
# mapping with an inaccessible guard page below each stack, so an overflow
# faults instead of overwriting the next one (thread_spawn_sized picks the
# sizes), and an alternate signal stack of its own (16 KiB) on which
# --crash-handler reports a fault in the thread, its stack overflows too.  The word starts with its argument on its data stack; the cell
# it leaves on top when it returns is the thread's result, which
# thread_join hands back (0 when it leaves nothing).  `exit` in a thread
# ends only that thread (its result is then 0); exit_process ends them all.
# A program whose main returns goes on until its last thread ends, so join
# every thread first.  thread_free waits for the thread and unmaps its
# stacks: call it once per thread, from any thread.
#
# Mutexes, condition variables and semaphores are 8-byte cells, made by
# mutex_new / cond_new / sem_new (a page each) or set up in memory of
# your own with mutex_init / cond_init / sem_init.  They wait in the kernel
# (futex) instead of spinning.  Condition variables may wake spuriously:
# wait in a loop that tests the condition.
#
# Thread safety.  The stdlib is safe in any number of threads at once:
# what it keeps for the code running is in a block of the thread's own
# (core.sl's tls: the innermost try and the deferred words, rand's state,
# the async scheduler and the generator running, regex's last error, the
# buffers of int>str, uint>str, utc_string, the path, stat, float and
# sha256 words, json's last error, bw_stdout's writer), list literals
# [ ... ] are built on a capture stack of the thread's, and depth,
# stack_bounds and is_stack_addr? measure the data stack the code runs on
# (the thread's, or a coroutine's: mem.sl's stack_bounds_set).  The
# shared heaps (hma.sl's halloc, hfree and hrealloc, slab.sl's and
# sma.sl's) and regex's compiler and matcher (regex_compile and
# regex_search_from: one thread at a time) take a lock.  All of it costs a
# test of a flag while no thread has been started (the first thread_spawn
# sets it), and the locks a locked instruction each when there is no
# contention.
# What stays the program's (use it from one thread at a time, or under a
# mutex):
#   - an object two threads use at once: a strbuf, hashmap, regex (it
#     keeps its captures), writer, arena, pool, scheduler, ...
#   - printing: puti, putu, putc, cr and puts are a write or two each, so
#     the pieces of two threads' lines can mix: thread_puts, thread_puti
#     and thread_putsi print a line in one write
#   - settings: log.sl's level and descriptor, hinit and hshutdown,
#     signal handlers, the current directory
#   - test.sl's runner (its tally and fixtures)
#   - C functions (extern): these threads share the main thread's
#     thread-local storage (errno, malloc's caches), so only one thread
#     at a time may call a function that uses it.  Threads made with
#     pthread_create have their own
# A callback (NAME.cb, see docs/reference/c.md) may be called on any
# thread, also on one that C started: that one gets a block of its own and
# stacks at its first callback, and keeps them until the program ends.
#
# Under --leak-check only the main thread's system calls are recorded:
# memory a thread maps must be unmapped by that same thread (or by the
# main thread when the main thread mapped it).  --check-dstack (and
# --debug) checks the words that run on the main thread's data stack; the
# words a thread runs on its own stack are not checked.  A failing check
# (--check-dstack, --check-rstack) ends the whole program, every thread.
#
# Thread layout (one mapping):
#   [t +    0]  thread id while the thread runs, 0 once it has ended (the
#               kernel clears the 32-bit value and wakes join's futex)
#   [t +    8]  the word it runs        [t + 16]  its argument
#   [t +   24]  its result              [t + 32]  size of the mapping
#   [t +   40]  data stack top          [t + 48]  return stack top
#   [t +   56]  native stack top        [t + 64]  thread id (kept)
#   [t + 4096]  alternate signal stack (16 KiB), starting with what the
#               crash handler knows of the thread's stacks: the data
#               stack's top and lowest address, the start and end of the
#               data stack's guard page, then of the return stack's, and
#               the native stack's top
#   [t + 20480] its header, its GS segment's base (see core.sl's tls and
#               TLS_HDR_): itself, its block, its capture block, its data
#               stack's top and lowest address, its C calls' record (its
#               own, at 48), the thread pointer
#   [t + 20608] its block (TLS_SIZE bytes), then its list literals'
#               capture block (the count, then 1024 cells)
#   [t + 98304] guard page, native stack, guard page, return stack,
#               guard page, data stack (its top 64 bytes below the
#               mapping's end: optimized code may read a cell or two
#               above an empty stack, which must not be another mapping)

import stdlib.sl
import linux.sl
import hma.sl
import errno.sl
import quot.sl

const THREAD_DATA_STACK 65536
const THREAD_RETURN_STACK 65536
const THREAD_NATIVE_STACK 262144

# CLONE_VM, CLONE_FS, CLONE_FILES, CLONE_SIGHAND, CLONE_THREAD,
# CLONE_SYSVSEM, CLONE_PARENT_SETTID and CLONE_CHILD_CLEARTID.
const __THREAD_CLONE_FLAGS 3477248

const FUTEX_WAIT_PRIVATE 128
const FUTEX_WAKE_PRIVATE 129

# ---------------------------------------------------------------------------
#  Atomics
# ---------------------------------------------------------------------------

#atomic_load [* | addr:ptr] -> [* | x]
# Reads the cell at addr (an aligned load: atomic, and not reordered with
# later loads and stores).
:asm atomic_load [* | addr:ptr:rax] -> [* | x:rax] { mov rax, [rax] }
;

#atomic_store [*, addr:ptr | x] -> [*]
# Writes x to the cell at addr, ordered with every load and store around
# it (xchg).
:asm atomic_store [*, addr:ptr:rdi | x:rax] -> [*] { xchg [rdi], rax }
;

#atomic_add [*, addr:ptr | n:int] -> [* | old:int]
# Adds n to the cell at addr (lock xadd); the value before.
:asm atomic_add [*, addr:ptr:rdi | n:int:rax] -> [* | old:int:rax] { lock xadd [rdi], rax }
;

#atomic_sub [*, addr:ptr | n:int] -> [* | old:int]
# Subtracts n from the cell at addr; the value before.
:asm atomic_sub [*, addr:ptr:rdi | n:int:rax] -> [* | old:int:rax] {
    neg rax
    lock xadd [rdi], rax
}
;

#atomic_xchg [*, addr:ptr | x] -> [* | old]
# Stores x in the cell at addr; the value it replaced.
:asm atomic_xchg [*, addr:ptr:rdi | n:int:rax] -> [* | old:rax] { xchg [rdi], rax }
;

#atomic_cas [*, addr:ptr, expected | new] -> [* | flag:flag]
# When the cell at addr holds expected, stores new there and leaves 1;
# else leaves 0 and the cell unchanged (lock cmpxchg).
:asm atomic_cas [*, addr:ptr:rdi, expected:rax | new:rcx] -> [* | flag:flag:rax] {
    lock cmpxchg [rdi], rcx
    sete al
    movzx eax, al
}
;

#atomic_cmpxchg [*, addr:ptr, expected | new] -> [* | old]
# atomic_cas that leaves the value the cell held: expected when new was
# stored.
:asm atomic_cmpxchg [*, addr:ptr:rdi, expected:rax | new:rcx] -> [* | expected] {
    lock cmpxchg [rdi], rcx
}
;

#atomic_fence [*] -> [*]
# A full memory barrier (mfence): no load or store moves across it.
:asm atomic_fence [*] -> [*] { mfence }
;

#cpu_pause [*] -> [*]
# A hint for spin-wait loops (pause).
:asm cpu_pause [*] -> [*] { pause }
;

# ---------------------------------------------------------------------------
#  Futexes: the kernel's wait queues on a 32-bit value
# ---------------------------------------------------------------------------

#__sync_unaligned [* | addr:ptr] -> [*]
# Ends the program: the address is no mutex's, condition variable's,
# semaphore's or futex's, as the kernel waits only on an aligned 32-bit
# word (EINVAL: a loop round the wait would spin for ever).
word __sync_unaligned
    drop
    "error: a mutex, condition variable, semaphore or futex must be at an address that is a multiple of 4\n" ewrite_buf
    1 exit_process
end
noreturn

#__sync_at [* | addr:ptr] -> [* | addr:ptr]
# The address checked (see __sync_unaligned).
inline word __sync_at dup 3 band if __sync_unaligned end end

#futex_wait [*, addr:ptr | expected:int] -> [* | res:int]
# Sleeps while the 32-bit value at addr (a multiple of 4, else the program
# ends with an error) is expected, until a futex_wake on addr: 0 when
# woken, -11 (EAGAIN) when the value differed, -4 (EINTR) for a signal.
# It may also return 0 without a wake.
word futex_wait swap __sync_at swap __futex_wait end

#__futex_wait [*, addr:ptr | expected:int] -> [* | res:int]
:asm __futex_wait [*, addr:ptr:rdi | n:int:rdx] -> [* | res:int:rax] {
    mov esi, 128
    xor r10d, r10d
    mov eax, 202
    syscall
}
;

#futex_wake [*, addr:ptr | count:int] -> [* | woken:int]
# Wakes up to count threads sleeping in futex_wait on addr; how many woke.
:asm futex_wake [*, addr:ptr:rdi | n:int:rdx] -> [* | res:int:rax] {
    mov esi, 129
    mov eax, 202
    syscall
}
;

# ---------------------------------------------------------------------------
#  Threads
# ---------------------------------------------------------------------------

#__thread_pages [* | bytes:int] -> [* | bytes:int]
# Rounds up to whole 4096-byte pages, at least one.
word __thread_pages 4096 max 4095 + -4096 band end

#__thread_guard [* | addr:ptr] -> [*]
# Makes the page at addr inaccessible.
word __thread_guard 4096 PROT_NONE syscall.mprotect drop end

#__thread_clone [* | t:ptr] -> [* | tid:int] || [* | neg_errno:int]
# Starts the thread of block t: clone(2) onto its native stack, where the
# child sets up its alternate signal stack, switches to its data and
# return stacks and runs the word.  When
# the word returns, the child keeps its result and ends with exit(2),
# which clears the thread id and wakes thread_join.
:asm __thread_clone {
    mov r15, [r12]              ; the thread block
    mov rsi, [r15 + 56]         ; its native stack top
    sub rsi, 16
    mov [rsi + 8], r15          ; the block, for the child to find again
    mov rdi, [r15 + 72]         ; clone's flags
    mov rdx, r15                ; parent_tid: the thread id cell
    mov r10, r15                ; child_tid: cleared and woken at exit
    xor r8d, r8d                ; no TLS of its own
    mov eax, 56                 ; clone
    syscall
    test rax, rax
    jz .child
    mov [r12], rax              ; the parent: tid or a negative errno
    jmp .out
.child:
    lea rax, [r15 + 4096]       ; its alternate signal stack (sigaltstack)
    push 16384
    push 0
    push rax
    mov rdi, rsp
    xor esi, esi
    mov eax, 131
    syscall
    add rsp, 24
    mov edi, 0x1001             ; ARCH_SET_GS: its header
    lea rsi, [r15 + 20480]
    mov eax, 158                ; arch_prctl
    syscall
    mov r12, [r15 + 40]         ; its data stack, with the argument
    sub r12, 8
    mov r13, [r15 + 48]         ; its return stack
    xor ebp, ebp
    mov rax, [r15 + 8]
    call rax
    mov r15, [rsp + 8]          ; the block again
    xor eax, eax
    cmp r12, [r15 + 40]         ; anything left on its data stack?
    jae .result
    mov rax, [r12]
.result:
    mov [r15 + 24], rax
    xor edi, edi
    mov eax, 60                 ; exit: this thread only
    syscall
.out:
}
;

#__thread_tls_on [*] -> [*]
# Before the first thread starts: the main thread's header filled in and
# made its GS base, then l2_tls_on set, after which the stdlib finds each
# thread's state through GS (core.sl's tls).
:asm __thread_tls_on [*] -> [*] {
    cmp qword [rel l2_tls_on], 0
    jne .done
    lea rsi, [rel __tls_main - 128]
    mov [rsi], rsi
    lea rax, [rel __tls_main]
    mov [rsi + 8], rax
    lea rax, [rel list_capture_sp]
    mov [rsi + 16], rax
    lea rax, [rel dstack_top]
    mov [rsi + 24], rax
    lea rax, [rel dstack]
    mov [rsi + 32], rax
    lea rax, [rel l2_c_stacks]  ; its C calls' record: the compilers'
    mov [rsi + 40], rax
    mov edi, 0x1003             ; ARCH_GET_FS: the thread pointer
    add rsi, 64
    mov eax, 158
    syscall
    sub rsi, 64
    test rax, rax
    jz .fs
    mov qword [rsi + 64], 0     ; (none)
.fs:
    mov edi, 0x1001             ; ARCH_SET_GS
    mov eax, 158                ; arch_prctl
    syscall
    test rax, rax
    jnz .done                   ; (refused: no threads' state, and no thread)
    mov qword [rel l2_tls_on], 1
.done:
}
;

#__thread_wait [* | t:ptr] -> [*]
# Waits until the thread of block t has ended (its thread id cell is 0).
# The kernel's wake at thread exit is a shared futex, so this waits on
# one (FUTEX_WAIT without the private flag).
:asm __thread_wait [* | t:ptr:rdi] -> [*] {
.check:
    mov edx, [rdi]
    test edx, edx
    jz .done
    xor esi, esi                ; FUTEX_WAIT
    xor r10d, r10d
    mov eax, 202
    syscall
    jmp .check
.done:
}
;

#_thread_spawn_flags [*, fn:WordAddr, arg, data_bytes:int, return_bytes:int, native_bytes:int | flags:int] -> [* | handle:ptr] || [* | neg_errno:int]
# thread_spawn_sized with clone(2)'s flags: __THREAD_CLONE_FLAGS, or these
# without CLONE_FS and CLONE_FILES (0x600) for a thread that begins with
# copies of the directory and the descriptors, its own from then on
# (unshare(2) in the thread would do it too, but containers refuse it).
word _thread_spawn_flags
    >r __thread_pages rot __thread_pages rot __thread_pages rot r>
    with fn arg ds rs ns flags in
        __thread_tls_on
        ds @ rs @ + ns @ + 110592 + dup map_alloc
        with size t in
            t @ 0 < if
                t @
            else
                t @ 102400 + ns @ +
                dup 4096 + rs @ +
                with ntop rtop in
                    t @ 8 + fn @ !
                    t @ 16 + arg @ !
                    t @ 32 + size @ !
                    t @ 40 + t @ size @ + 64 - !
                    t @ 48 + rtop @ !
                    t @ 56 + ntop @ !
                    t @ 72 + flags @ !
                    # its header (core.sl's TLS_HDR_): itself, its block,
                    # its capture block, its data stack's top and lowest
                    # address, its C calls' record, the thread pointer
                    # (this thread's: clone gives it no other)
                    t @ 20480 + dup !
                    t @ 20488 + t @ 20608 + !
                    t @ 20496 + t @ 86144 + !
                    t @ 20504 + t @ size @ + 64 - !
                    t @ 20512 + rtop @ 4096 + !
                    t @ 20520 + t @ 20528 + !
                    t @ 20544 + tls_header TLS_HDR_FS + @ !
                    # what the crash handler knows of the stacks
                    t @ 4096 + t @ size @ + 64 - !
                    t @ 4104 + rtop @ !
                    t @ 4112 + rtop @ !
                    t @ 4120 + rtop @ 4096 + !
                    t @ 4128 + ntop @ !
                    t @ 4136 + ntop @ 4096 + !
                    t @ 4144 + ntop @ !
                    t @ 98304 + __thread_guard
                    ntop @ __thread_guard
                    rtop @ __thread_guard
                    t @ size @ + 72 - arg @ !
                    t @ __thread_clone
                    dup 0 < if
                        t @ size @ map_free
                    else
                        t @ 64 + swap !
                        t @
                    end
                end
            end
        end
    end
end
must-use

#thread_spawn_sized [*, fn:WordAddr, arg, data_bytes:int, return_bytes:int | native_bytes:int] -> [* | own handle:ptr] || [* | neg_errno:int]
# thread_spawn with stacks of the given sizes (rounded up to whole pages).  max_stack.sl's
# stack-need gives those a word takes.
word thread_spawn_sized __THREAD_CLONE_FLAGS _thread_spawn_flags end
must-use

#_thread_spawn_own_files [*, fn:WordAddr, arg, data_bytes:int, return_bytes:int | native_bytes:int] -> [* | handle:ptr] || [* | neg_errno:int]
# thread_spawn_sized for a thread with a directory and descriptors of its
# own, copies of the program's as it starts.
word _thread_spawn_own_files __THREAD_CLONE_FLAGS 0x600 bnot band _thread_spawn_flags end
must-use

#thread_spawn [*, fn:WordAddr | arg] -> [* | own handle:ptr] || [* | neg_errno:int]
# Runs the word at fn (a word pointer, &name) in a new thread, with arg on
# its data stack.  A handle for thread_join and thread_free, or a negative
# errno when the thread could not be made.
word thread_spawn
    THREAD_DATA_STACK THREAD_RETURN_STACK THREAD_NATIVE_STACK thread_spawn_sized
end
must-use

#thread_join [* | handle:ptr] -> [* | value]
# Waits for the thread to end: the cell its word left on top of its stack
# (0 when it left none).  It may be called again (the same value).
word thread_join dup __thread_wait 24 + @ end

#thread_done? [* | handle:ptr] -> [* | flag:flag]
# 1 when the thread has ended (thread_join will not wait).
word thread_done? atomic_load 0 == end

#thread_free [* | handle:ptr] -> [*]
# Waits for the thread to end and unmaps its stacks.
word thread_free dup __thread_wait dup 32 + @ map_free end

#thread_id [* | handle:ptr] -> [* | tid:int]
# The thread's id (as gettid returns it in the thread).
word thread_id 64 + @ end

#thread_self_id [*] -> [* | tid:int]
# The id of the calling thread (the process id in the main thread).
word thread_self_id syscall.gettid end

#thread_yield [*] -> [*]
# Lets other threads run (sched_yield).
word thread_yield syscall.sched_yield drop end

ifdef __L2_CHECK_MEMORY
#exit_process [* | code:int] -> [*]
# Ends the whole program, every thread, with the exit code (exit_group),
# after memcheck.sl's last checks; `exit` ends only the calling thread.
word exit_process _mc_at_exit syscall.exit_group drop end
elsedef
#exit_process [* | code:int] -> [*]
# Ends the whole program, every thread, with the exit code (exit_group);
# `exit` ends only the calling thread.
word exit_process syscall.exit_group drop end
endif

#cpu_count [*] -> [* | n:int]
# The number of CPUs this process may run on (sched_getaffinity), at
# least 1.
:asm cpu_count [*] -> [* | n:int:rcx] {
    sub rsp, 128
    xor edi, edi
    mov esi, 128
    mov rdx, rsp
    mov eax, 204                ; sched_getaffinity
    syscall
    xor ecx, ecx                ; the count
    xor edx, edx                ; the byte offset
.next:
    cmp rdx, rax                ; the bytes the kernel wrote (none on error)
    jge .done
    popcnt r8, qword [rsp + rdx]
    add rcx, r8
    add rdx, 8
    jmp .next
.done:
    add rsp, 128
    mov eax, 1
    test rcx, rcx
    cmovz rcx, rax
}
;

# ---------------------------------------------------------------------------
#  Mutexes: 0 unlocked, 1 locked, 2 locked with threads waiting
# ---------------------------------------------------------------------------

#mutex_init [* | addr:ptr] -> [*]
# Makes the cell at addr an unlocked mutex.  (A mutex, a condition
# variable and a semaphore are at an address that is a multiple of 4, as a
# global's is: at another one these words and the waits end the program
# with an error.)
word mutex_init __sync_at 0 ! end

#mutex_new [*] -> [* | own mutex:ptr]
# An unlocked mutex.
word mutex_new 8 map_alloc end
must-use

#mutex_free [* | mutex:ptr] -> [*]
# Frees a mutex from mutex_new.
word mutex_free 8 map_free end

#mutex_lock [* | mutex:ptr] -> [*]
# Takes the mutex, waiting while another thread holds it.  It does not
# nest: the thread holding it must not lock it again.
word mutex_lock __sync_at __mutex_lock end

#__mutex_lock [* | mutex:ptr] -> [*]
:asm __mutex_lock [* | mutex:ptr:rdi] -> [*] {
    mov ecx, 1
    xor eax, eax
    lock cmpxchg [rdi], ecx     ; 0 -> 1: taken at once
    jz .done
    ; most are held for less time than a sleep and a wake take: looked at
    ; for a microsecond or two first
    mov edx, 40
.spin:
    pause
    dec edx
    jz .wait
    cmp dword [rdi], 0
    jne .spin
    xor eax, eax
    lock cmpxchg [rdi], ecx
    jz .done
    jmp .spin
.wait:
    mov ecx, 2
    xchg [rdi], ecx             ; marked as waited for
    test ecx, ecx
    jz .done                    ; it was free: taken (as 2)
    mov esi, 128                ; FUTEX_WAIT_PRIVATE while it is 2
    mov edx, 2
    xor r10d, r10d
    mov eax, 202
    syscall
    jmp .wait
.done:
}
;

#mutex_trylock [* | mutex:ptr] -> [* | flag:flag]
# Takes the mutex when it is free (1), else leaves 0 at once.
word mutex_trylock __sync_at __mutex_trylock end

#__mutex_trylock [* | mutex:ptr] -> [* | flag:flag]
:asm __mutex_trylock [* | mutex:ptr:rdi] -> [* | flag:flag:rax] {
    mov ecx, 1
    xor eax, eax
    lock cmpxchg [rdi], ecx
    sete al
    movzx eax, al
}
;

#mutex_unlock [* | mutex:ptr] -> [*]
# Releases the mutex (held by this thread), waking a waiting thread.
:asm mutex_unlock [* | mutex:ptr:rdi] -> [*] {
    xor ecx, ecx
    xchg [rdi], ecx
    cmp ecx, 2
    jne .done                   ; nobody waits
    mov esi, 129                ; FUTEX_WAKE_PRIVATE one
    mov edx, 1
    mov eax, 202
    syscall
.done:
}
;

#mutex_locked? [* | mutex:ptr] -> [* | flag:flag]
# 1 while some thread holds the mutex (it may change at once).
word mutex_locked? atomic_load 0 != end

# ---------------------------------------------------------------------------
#  Condition variables: a 32-bit sequence number bumped by each signal, and
#  above it the number of threads in a wait (none: a signal has no one to
#  wake, so it makes no system call)
# ---------------------------------------------------------------------------

#cond_init [* | addr:ptr] -> [*]
# Makes the cell at addr a condition variable.
word cond_init __sync_at 0 ! end

#cond_new [*] -> [* | own cond:ptr]
# A new condition variable; free it with cond_free.
word cond_new 8 map_alloc end
must-use

#cond_free [* | cond:ptr] -> [*]
# Frees a condition variable from cond_new.
word cond_free 8 map_free end

#__cond_wait [*, cond:ptr, mutex:ptr | timeout_ns:int] -> [* | res:int]
# Unlocks the mutex, sleeps until the condition variable is signalled (or
# the timeout passes, when it is not negative), locks the mutex again:
# futex_wait's result (-110 when the time ran out).
:asm __cond_wait {
    mov rax, [r12]              ; timeout in ns, negative for none
    mov rbx, [r12 + 8]          ; mutex
    mov r14, [r12 + 16]         ; cond
    add r12, 16
    lock inc dword [r14 + 4]    ; one more in a wait, before the sequence is
    mov r15d, [r14]             ; read: a signal sees it or is seen by it
    sub rsp, 16
    xor r10d, r10d
    test rax, rax
    js .unlock
    xor edx, edx
    mov rcx, 1000000000
    div rcx                     ; rax = seconds, rdx = nanoseconds
    mov [rsp], rax
    mov [rsp + 8], rdx
    mov r10, rsp
.unlock:
    xor ecx, ecx
    xchg [rbx], ecx
    cmp ecx, 2
    jne .sleep
    mov rdi, rbx
    mov esi, 129                ; FUTEX_WAKE_PRIVATE one
    mov edx, 1
    mov eax, 202
    syscall
.sleep:
    mov rdi, r14
    mov esi, 128                ; FUTEX_WAIT_PRIVATE while unchanged
    mov edx, r15d
    mov eax, 202
    syscall                     ; r10: the timeout (or none)
    mov [r12], rax
    lock dec dword [r14 + 4]
.relock:
    mov ecx, 2                  ; as waited for: others may be queued
    xchg [rbx], ecx
    test ecx, ecx
    jz .done
    mov rdi, rbx
    mov esi, 128
    mov edx, 2
    xor r10d, r10d
    mov eax, 202
    syscall
    jmp .relock
.done:
    add rsp, 16
}
;

#cond_wait [*, cond:ptr | mutex:ptr] -> [*]
# With the mutex held: releases it, sleeps until cond_signal or
# cond_broadcast (or a spurious wake), and holds the mutex again.
word cond_wait __sync_at swap __sync_at swap -1 __cond_wait drop end

#cond_wait_ms [*, cond:ptr, mutex:ptr | ms:int] -> [* | flag:flag]
# cond_wait for at most ms milliseconds: 0 when the time ran out, else 1.
word cond_wait_ms 1000000 * -rot __sync_at swap __sync_at swap rot __cond_wait -110 != end

#cond_signal [* | cond:ptr] -> [*]
# Wakes one thread waiting on the condition variable.
:asm cond_signal [* | cond:ptr:rdi] -> [*] {
    lock inc dword [rdi]
    cmp dword [rdi + 4], 0      ; anyone waiting?
    je .done
    mov esi, 129                ; FUTEX_WAKE_PRIVATE one
    mov edx, 1
    mov eax, 202
    syscall
.done:
}
;

#cond_broadcast [* | cond:ptr] -> [*]
# Wakes every thread waiting on the condition variable.
:asm cond_broadcast [* | cond:ptr:rdi] -> [*] {
    lock inc dword [rdi]
    cmp dword [rdi + 4], 0      ; anyone waiting?
    je .done
    mov esi, 129                ; FUTEX_WAKE_PRIVATE all
    mov edx, 2147483647
    mov eax, 202
    syscall
.done:
}
;

# ---------------------------------------------------------------------------
#  Semaphores: the count in the low 32 bits, sleeping threads in the high
# ---------------------------------------------------------------------------

#sem_init [*, addr:ptr | count:int] -> [*]
# Makes the cell at addr a semaphore holding count (its low 32 bits),
# with no thread waiting.
word sem_init 4294967295 band swap __sync_at swap ! end

#sem_new [* | count:int] -> [* | own sem:ptr]
# A semaphore holding count.
word sem_new 8 map_alloc dup rot sem_init end
must-use

#sem_free [* | sem:ptr] -> [*]
# Frees a semaphore from sem_new.
word sem_free 8 map_free end

#sem_value [* | sem:ptr] -> [* | count:int]
# The semaphore's count now (another thread may change it at once).
word sem_value atomic_load 4294967295 band end

#sem_post [* | sem:ptr] -> [*]
# Adds one to the count, waking a thread waiting in sem_wait.
:asm sem_post [* | sem:ptr:rdi] -> [*] {
    lock inc dword [rdi]
    mov eax, [rdi + 4]          ; anyone sleeping?
    test eax, eax
    jz .done
    mov esi, 129                ; FUTEX_WAKE_PRIVATE one
    mov edx, 1
    mov eax, 202
    syscall
.done:
}
;

#sem_wait [* | sem:ptr] -> [*]
# Takes one from the count, waiting while it is 0.
word sem_wait __sync_at __sem_wait end

#__sem_wait [* | sem:ptr] -> [*]
:asm __sem_wait [* | sem:ptr:rdi] -> [*] {
    mov eax, [rdi]
.fast:
    test eax, eax
    jz .slow
    lea ecx, [rax - 1]
    lock cmpxchg [rdi], ecx     ; on failure eax is the new count
    jnz .fast
    jmp .done
.slow:
    lock inc dword [rdi + 4]    ; one more sleeper
.again:
    mov eax, [rdi]
.retry:
    test eax, eax
    jz .sleep
    lea ecx, [rax - 1]
    lock cmpxchg [rdi], ecx
    jnz .retry
    lock dec dword [rdi + 4]
    jmp .done
.sleep:
    mov esi, 128                ; FUTEX_WAIT_PRIVATE while the count is 0
    xor edx, edx
    xor r10d, r10d
    mov eax, 202
    syscall
    jmp .again
.done:
}
;

#sem_trywait [* | sem:ptr] -> [* | flag:flag]
# Takes one from the count when it is not 0 (1), else leaves 0 at once.
:asm sem_trywait [* | sem:ptr:rdi] -> [* | flag:flag:rax] {
    mov eax, [rdi]
.try:
    test eax, eax
    jz .fail
    lea ecx, [rax - 1]
    lock cmpxchg [rdi], ecx
    jnz .try
    mov eax, 1
    jmp .done
.fail:
.done:
}
;

# ---------------------------------------------------------------------------
#  The shared heap (hma.sl) under a lock
# ---------------------------------------------------------------------------

#__threads_emit_data [*] -> [*]
# The mutex of heap_lock (aligned: a locked instruction on a value that
# crosses a cache line is slow, or a fault where split locks are refused).
word __threads_emit_data
    "align 8" ct-output-append-data
    "l2_heap_mutex: dq 0" ct-output-append-data
end
immediate compile-only

__threads_emit_data

#__heap_mutex [*] -> [* | mutex:ptr]
# The static mutex heap_lock takes.
:asm __heap_mutex [*] -> [* | mutex:ptr:rax] { lea rax, [rel l2_heap_mutex] }
;

#heap_lock [*] -> [*]
# Takes a lock of the program's, for code of its own to hold around a
# sequence of heap calls that must not be split (halloc, hfree and
# hrealloc each take hma.sl's lock themselves).
word heap_lock __heap_mutex mutex_lock end

#heap_unlock [*] -> [*]
# Releases the lock heap_lock took.
word heap_unlock __heap_mutex mutex_unlock end

#thread_halloc [* | size:int] -> [* | own ptr:ptr]
# halloc (safe in threads itself).
word thread_halloc halloc end
must-use

#thread_hfree [* | ptr:ptr] -> [*]
# hfree (safe in threads itself).
word thread_hfree hfree end

#thread_hrealloc [*, ptr:ptr | new_size:int] -> [* | own new_ptr:ptr]
# hrealloc (safe in threads itself).
word thread_hrealloc hrealloc end
must-use

# ---------------------------------------------------------------------------
#  Printing from threads: each line in one write
# ---------------------------------------------------------------------------

#__thread_writeln [*, fd:Fd, addr:ptr | len:int] -> [*]
# Writes the string and a newline to fd with one writev.
:asm __thread_writeln [*, fd:Fd:rdi, addr:ptr:rsi | len:int:rdx] -> [*] {
    sub rsp, 48
    mov [rsp], rsi
    mov [rsp + 8], rdx
    mov byte [rsp + 32], 10
    lea rax, [rsp + 32]
    mov [rsp + 16], rax
    mov qword [rsp + 24], 1
    mov rsi, rsp
    mov edx, 2
    mov eax, 20                 ; writev
    syscall
    add rsp, 48
}
;

#thread_puts [*, addr:ptr | len:int] -> [*]
# The string and a newline on stdout, in one write: lines printed by
# several threads do not mix.
word thread_puts 1 -rot __thread_writeln end

#thread_eputs [*, addr:ptr | len:int] -> [*]
# thread_puts on stderr.
word thread_eputs 2 -rot __thread_writeln end

#thread_putsi [*, addr:ptr, len:int | n:int] -> [*]
# The string, the number n in decimal and a newline on stdout, in one
# write (the digits are made on the thread's own native stack).
:asm thread_putsi [*, addr:ptr:rsi, len:int:rdx | n:int:rbx] -> [*] {
    sub rsp, 64
    mov [rsp], rsi              ; the text
    mov [rsp + 8], rdx
    mov r8, rbx                 ; its sign
    test rbx, rbx
    jns .positive
    neg rbx
.positive:
    lea rsi, [rsp + 63]
    mov byte [rsi], 10
    mov r10, 0xCCCCCCCCCCCCCCCD ; x / 10 is the high half of x * r10 >> 3
.digit:
    mov rax, rbx
    mul r10
    shr rdx, 3
    lea rax, [rdx + rdx*4]
    add rax, rax
    sub rbx, rax                ; the last digit
    add bl, '0'
    dec rsi
    mov [rsi], bl
    mov rbx, rdx
    test rbx, rbx
    jnz .digit
    test r8, r8
    jns .unsigned
    dec rsi
    mov byte [rsi], '-'
.unsigned:
    mov [rsp + 16], rsi         ; the number and the newline
    lea rax, [rsp + 64]
    sub rax, rsi
    mov [rsp + 24], rax
    mov edi, 1
    mov rsi, rsp
    mov edx, 2
    mov eax, 20                 ; writev
    syscall
    add rsp, 64
}
;

#thread_puti [* | n:int] -> [*]
# The number in decimal and a newline on stdout, in one write.
word thread_puti >r "" r> thread_putsi end

# ---------------------------------------------------------------------------
#  Channels
# ---------------------------------------------------------------------------
#
# A channel passes cells between threads through a queue of a fixed size:
# chan_put waits while it is full, chan_get while it is empty.  After
# chan_close, puts fail and gets drain what is left, then fail.
#
# Layout (64 bytes, then the queue):
#   [ch +  0]  the mutex           [ch + 32]  the queue's size
#   [ch +  8]  "not empty"         [ch + 40]  the index of the first cell
#   [ch + 16]  "not full"          [ch + 48]  the number of cells in it
#   [ch + 24]  the queue           [ch + 56]  1 once closed

#__cond_note [* | cond:ptr] -> [* | waiting:int]
# cond_signal without its wake: how many threads wait.  Done under the
# channel's mutex, and the wake (__chan_unlock_wake) after it is let go of, so that
# the thread woken does not run into it.
:asm __cond_note [* | cond:ptr:rdi] -> [* | waiting:int:rax] {
    lock inc dword [rdi]
    mov eax, [rdi + 4]
}
;

#__chan_unlock_wake [*, ch:ptr | cond:ptr] -> [*]
# Lets go of the channel and wakes a thread that waits on cond, if one does.
# (Once it is let go of, another thread may take what it waited for and free
# the channel: only the address is used then, and the kernel wakes nothing
# at one that is unmapped.)
word __chan_unlock_wake
    dup __cond_note
    let ch cond waiting in
        ch @ mutex_unlock
        waiting if cond 1 futex_wake drop end
    end
end

#chan_new [* | cap:int] -> [* | own ch:ptr]
# A new channel holding up to cap cells (at least 1).
word chan_new
    1 max
    dup 8 * 64 + map_alloc
    let cap ch in
        ch mutex_new !
        ch 8 + cond_new !
        ch 16 + cond_new !
        ch 24 + ch 64 + !
        ch 32 + cap !
        ch
    end
end
must-use

#chan_put [*, ch:ptr | x] -> [* | ok:flag]
# Adds x at the end of the queue, waiting while it is full: 1, or 0 when
# the channel is closed.
word chan_put
    let ch x in
        ch @ mutex_lock
        while ch 48 + @ ch 32 + @ >= ch 56 + @ 0 == and do
            ch 16 + @ ch @ cond_wait
        end
        ch 56 + @ if ch @ mutex_unlock 0 ret end
        # (the place after the last cell, round the queue's end)
        ch 24 + @ ch 40 + @ ch 48 + @ + dup ch 32 + @ >= if ch 32 + @ - end x cell!
        ch 48 + 1 +!
        ch ch 8 + @ __chan_unlock_wake
        1
    end
end

#__chan_take [* | ch:ptr] -> [*, x | ok:flag]
# The front cell of a channel that has one, and 1; the channel (locked by the caller) is
# unlocked and who waits to put is woken.
inline word __chan_take
    let ch in
        ch 24 + @ ch 40 + @ cell@
        ch 40 + dup @ 1 + dup ch 32 + @ == if drop 0 end !
        ch 48 + -1 +!
        ch ch 16 + @ __chan_unlock_wake
        1
    end
end

#chan_get [* | ch:ptr] -> [*, x | ok:flag]
# Takes the cell at the front of the queue, waiting while it is empty: x
# and 1, or 0 0 once the channel is closed and empty.
word chan_get
    let ch in
        ch @ mutex_lock
        while ch 48 + @ 0 == ch 56 + @ 0 == and do
            ch 8 + @ ch @ cond_wait
        end
        ch 48 + @ 0 == if ch @ mutex_unlock 0 0 ret end
        ch __chan_take
    end
end

#chan_try_get [* | ch:ptr] -> [*, x | ok:flag]
# chan_get without waiting: 0 0 when the queue is empty.
word chan_try_get
    let ch in
        ch @ mutex_lock
        ch 48 + @ 0 == if ch @ mutex_unlock 0 0 ret end
        ch __chan_take
    end
end

#chan_len [* | ch:ptr] -> [* | n:int]
# The number of cells waiting in the queue.
word chan_len dup @ mutex_lock dup 48 + @ swap @ mutex_unlock end

#chan_close [* | ch:ptr] -> [*]
# Closes the channel: waiting puts fail, gets drain the queue and then
# fail.
word chan_close
    let ch in
        ch @ mutex_lock
        ch 56 + 1 !
        ch 8 + @ cond_broadcast
        ch 16 + @ cond_broadcast
        ch @ mutex_unlock
    end
end

#chan_free [* | ch:ptr] -> [*]
# Frees the channel (no thread may still use it).
word chan_free
    let ch in
        ch @ mutex_free
        ch 8 + @ cond_free
        ch 16 + @ cond_free
        ch ch 32 + @ 8 * 64 + map_free
    end
end

# ---------------------------------------------------------------------------
#  Wait groups, once and read-write locks
# ---------------------------------------------------------------------------

#wg_new [*] -> [* | own wg:ptr]
# A wait group: a count that wg_wait waits to see at 0.
word wg_new 32 map_alloc dup 8 + mutex_init dup 16 + cond_init end
must-use

#wg_add [*, wg:ptr | n:int] -> [*]
# Adds n to the count (one per task to wait for).
word wg_add
    let wg n in
        wg 8 + mutex_lock
        wg n +!
        wg @ 0 <= if wg 16 + cond_broadcast end
        wg 8 + mutex_unlock
    end
end

#wg_done [* | wg:ptr] -> [*]
# One task is done: the count goes down by 1.
word wg_done -1 wg_add end

#wg_wait [* | wg:ptr] -> [*]
# Waits until the count is 0.
word wg_wait
    let wg in
        wg 8 + mutex_lock
        while wg @ 0 > do wg 16 + wg 8 + cond_wait end
        wg 8 + mutex_unlock
    end
end

#wg_free [* | wg:ptr] -> [*]
# Frees the wait group.
word wg_free 32 map_free end

#once [*, flag:ptr | fn:Quot] -> [*]
# Calls the quotation fn [*] -> [*] the first time any thread gets here with this flag
# (a cell holding 0 to start); later and concurrent callers wait until that
# call has returned.
word once
    with flag fn in
        flag @ atomic_load 2 == if ret end
        flag @ __sync_at 0 1 atomic_cas if
            fn @ qcall
            flag @ 2 atomic_store
            flag @ 2147483647 futex_wake drop
        else
            while flag @ atomic_load 1 == do flag @ 1 futex_wait drop end
        end
    end
end

#rw_new [*] -> [* | own rw:ptr]
# A read-write lock: many readers, or one writer.
word rw_new 32 map_alloc dup 16 + mutex_init dup 24 + cond_init end
must-use

#rw_read_lock [* | rw:ptr] -> [*]
# Waits while a writer holds the lock, then holds it for reading.
word rw_read_lock
    let rw in
        rw 16 + mutex_lock
        while rw 8 + @ do rw 24 + rw 16 + cond_wait end
        rw 1 +!
        rw 16 + mutex_unlock
    end
end

#rw_read_unlock [* | rw:ptr] -> [*]
# Gives back a read hold.
word rw_read_unlock
    let rw in
        rw 16 + mutex_lock
        rw -1 +!
        rw @ 0 == if rw 24 + cond_broadcast end
        rw 16 + mutex_unlock
    end
end

#rw_write_lock [* | rw:ptr] -> [*]
# Waits until no one holds the lock, then holds it for writing.
word rw_write_lock
    let rw in
        rw 16 + mutex_lock
        while rw @ rw 8 + @ or do rw 24 + rw 16 + cond_wait end
        rw 8 + 1 !
        rw 16 + mutex_unlock
    end
end

#rw_write_unlock [* | rw:ptr] -> [*]
# Gives back the write hold.
word rw_write_unlock
    let rw in
        rw 16 + mutex_lock
        rw 8 + 0 !
        rw 24 + cond_broadcast
        rw 16 + mutex_unlock
    end
end

#rw_free [* | rw:ptr] -> [*]
# Frees the lock.
word rw_free 32 map_free end

# ---------------------------------------------------------------------------
#  What --check-threads is told
# ---------------------------------------------------------------------------
#
# l2s --check-threads (threadcheck.sl) knows what the words above and system
# calls order.  Code that orders threads in a way of its own (:asm with a
# locked instruction, a futex) says so with these.  They do nothing in
# another build.

#thread_note_release [* | addr:ptr] -> [*]
# What this thread did up to here is before what a thread does after its
# thread_note_acquire of the same address.  (Written before the instruction
# the other one waits for.)
word thread_note_release drop end

#thread_note_acquire [* | addr:ptr] -> [*]
# Follows the thread_note_release calls of addr made so far.  (Written after the
# wait.)
word thread_note_acquire drop end

#thread_note_locked [* | lock:ptr] -> [*]
# This thread now holds the lock at that address, one of the program's own
# making: it orders as a mutex does, and is named in the reports.
word thread_note_locked drop end

#thread_note_unlocked [* | lock:ptr] -> [*]
# It is about to give that lock back.
word thread_note_unlocked drop end

#thread_note_read [*, addr:ptr | len:int] -> [*]
# :asm code here reads the len bytes at addr.
word thread_note_read 2drop end

#thread_note_write [*, addr:ptr | len:int] -> [*]
# :asm code here writes the len bytes at addr.
word thread_note_write 2drop end

#thread_note_races [*, addr:ptr, len:int, why:ptr | whylen:int] -> [*]
# Threads access the len bytes at addr with nothing that orders them, on
# purpose: races there are not reported, until the memory is freed.  why
# says why that is right ("a counter that may miss some").
word thread_note_races 2drop 2drop end

ifdef __L2_CHECK_THREADS
import threadcheck.sl
endif
ifdef __L2_ORDER_THREADS
import threadorder.sl
endif
