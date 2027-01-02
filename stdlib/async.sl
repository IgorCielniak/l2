# Async — cooperative tasks with non-blocking I/O
#
# Lightweight cooperative multitasking built on context switching.  Each
# task has its own data stack, return stack and native (call) stack, so a
# task can `yield` from any depth: inside nested words, `for` loops and so
# on.  The scheduler resumes the ready tasks in turn; a task waiting for a
# file descriptor (await_readable / await_writable) is resumed once poll()
# reports it ready, and when every task is waiting the scheduler sleeps in
# poll() instead of spinning, until the first of the sleeping tasks is due.  With many descriptors of which few are ready
# at a time it goes over to epoll by itself.
#
# Usage:
#   16 sched_new                     # a scheduler (it grows as needed)
#   &worker1 sched_spawn             # spawn a task running worker1
#   &worker2 42 sched_spawn_arg      # ... one that starts with 42 on its stack
#   sched_run                        # run until every task has finished
#   sched_free
#
# Tasks may spawn further tasks while the scheduler runs (sched_current);
# the slots of finished tasks are reused.  `let` locals live on the task's
# own return stack, so they are safe in code that yields.
#
# task_free of a task that waits or has yielded (from another task, or by
# sched_free) ends it as a throw nothing catches would: its open defers,
# finally parts and arena-scopes run, no catch part does.  They cannot wait:
# a yield there ends the program with a message.
#
# Tasks that belong together, end together and hand their errors on:
# taskgroup.sl's task-group, which also cancels tasks.
#
# Task layout (392 bytes):
#   [task +  0]  status       0=ready, 1=running, 2=done, 3=waiting, 4=parked,
#                             5=asleep
#   [task +  8]  data_sp      saved data stack pointer (r12)
#   [task + 16]  ret_sp       saved native stack pointer (0 until it first runs)
#   [task + 24]  stack_base   base of the task's stack block
#   [task + 32]  stack_size   size of its data stack
#   [task + 40]  entry_fn     the word the task runs
#   [task + 48]  rstack_sp    saved return stack pointer (r13)
#   [task + 56]  wait_fd      fd waited for (status 3)
#   [task + 64]  wait_events  poll() events waited for
#   [task + 72]  native_top   top of its native stack
#   [task + 80]  frame        saved `let` frame pointer (rbp)
#   [task + 88]  try          its innermost try (except.sl's), while it
#                             does not run; the scheduler's while it does
#   [task + 96]  its data stack's lowest address and top (stack_bounds_set),
#                while it does not run; the scheduler's while it does
#   [task + 112] its chain of scopes with defers (except.sl's), while it
#                does not run; the scheduler's while it does
#   [task + 120] its innermost arena-scope (arena.sl's), the same way
#   [task + 128] the generator it runs (gen.sl's), the same way
#   [task + 136] its innermost finally part (except.sl's), the same way
#   [task + 144] the scheduler it was added to, 0 before
#   [task + 152] async_uring.sl's: not 0 while the kernel has its operation
#   [task + 160] taskgroup.sl's (its __Member), 0 while the task has no part
#                in a group (208 bytes)
#   [task + 368] its slot in its scheduler
#   [task + 376] 1: the record is blk_alloc's, 0: a mapping
#   [task + 384] its place among the sleeping tasks, 0 when it is not there
#
# Scheduler layout (184 bytes):
#   [sched +  0]  task_count    [sched +  8]  current_idx
#   [sched + 16]  tasks_ptr     [sched + 24]  main data sp
#   [sched + 32]  main native sp
#   [sched + 40]  max_tasks     [sched + 48]  main return stack sp
#   [sched + 56]  pollfds       [sched + 64]  task index of each pollfd, and
#                 after these a bit for each slot whose task may be ready (or
#                 waits, and epoll may not know), then one for each whose task
#                 may have finished, one for each told to end and one for each
#                 that may wait for a descriptor
#   [sched + 72]  main `let` frame pointer (rbp)
#   [sched + 80]  no slot below this one is of a finished task
#   [sched + 88]  a word called with the scheduler after the round, or 0
#                 (taskgroup.sl's)
#   [sched + 96]  1 once a task was parked
#   [sched + 104] the sleeping tasks (__sleepers), 0 before the first
#   [sched + 112] async_uring.sl's: its ring, 0 before, 1 when it has none
#   [sched + 120] ev_sched_run's (evloop.sl): its loop's descriptor + 1, waited for
#                 beside the tasks'; 0 without one
#   [sched + 128] 1: any task may be ready, or wait, whatever the bits and
#                 epoll know
#   [sched + 136] its __Epoll while it uses one, 0 when it does not, 1 when it
#                 does without for good
#   [sched + 144] what poll(), or epoll, has cost more than the other would
#                 have (in descriptors poll() looks at)
#   [sched + 152] 1: the loop has events
#   [sched + 160] how many watchers the loop has
#   [sched + 168] 1: always epoll (async_epoll)
#   [sched + 176] a slot whose task had not finished when it was looked at last

import core/mem.sl
import core/linux.sl
import blk.sl
import errno.sl
import gen.sl
import core/io.sl
import lang/short_circuit.sl

# ── Constants ─────────────────────────────────────────────────

# Per-task stack sizes: data stack, return stack, native stack.
# (The memory of a page is there once it is used: a task that needs little costs
# as little as with small ones.  OpenSSL's handshake takes more than 32 KB.)
const ASYNC_STACK_SIZE 16384
const ASYNC_RSTACK_SIZE 16384
const ASYNC_NATIVE_STACK_SIZE 131072
# The three in one allocation per task, a page no access is allowed to
# before each (so going past a stack's end faults, not writes into the
# next): guard, data stack, guard, return stack, guard, native stack.
const ASYNC_GUARD_SIZE 4096
const ASYNC_BLOCK_SIZE 176128

# Task status values
const TASK_READY 0
const TASK_RUNNING 1
const TASK_DONE 2
const TASK_WAITING 3
const TASK_PARKED 4
const __TASK_ASLEEP 5
# A task's record's size, and that of the part a new task has zeroed.
const TASK_SIZE 392
const __TASK_STATE 168
# A scheduler's.
const __SCHED_SIZE 184

# poll()'s events (POLLIN, POLLOUT) and fcntl's F_GETFL, F_SETFL are in
# linux.sl.

# ── Task accessors ────────────────────────────────────────────

# The task's status: TASK_READY, TASK_RUNNING, TASK_DONE, TASK_WAITING or
# TASK_PARKED.
[* | task:ptr] -> [* | status:int]
word task_status @ end

# Sets the task's status (TASK_READY, TASK_RUNNING, TASK_DONE or
# TASK_WAITING).
[*, task:ptr | status:int] -> [*]
word task_set_status
    2dup !
    over 144 + @ not if 2drop ret end
    # (its scheduler looks at it, or takes its slot)
    TASK_DONE == if __task_slot_free else _task_mark end
end

# The task's saved data stack pointer.
[* | task:ptr] -> [* | sp:ptr]
word task_data_sp 8 + @ end

# Sets the task's saved data stack pointer.
[*, task:ptr | sp:ptr] -> [*]
word task_set_data_sp swap 8 + swap ! end

# The saved native stack pointer; 0 until the task first runs.
[* | task:ptr] -> [* | ret:ptr]
word task_ret_sp 16 + @ end

# Sets the task's saved native stack pointer (see task_ret_sp).
[*, task:ptr | ret:any] -> [*]
word task_set_ret_sp swap 16 + swap ! end

# The base of the task's stack block, which holds its data, return and
# native stacks (ASYNC_BLOCK_SIZE bytes).
[* | task:ptr] -> [* | base:ptr]
word task_stack_base 24 + @ end

# The size of the task's data stack in bytes (ASYNC_STACK_SIZE).
[* | task:ptr] -> [* | size:int]
word task_stack_size 32 + @ end

# The address of the word the task runs.
[* | task:ptr] -> [* | fn_ptr:ptr]
word task_entry_fn 40 + @ end

# ── Scheduler accessors ──────────────────────────────────────

# The number of task slots in use, finished tasks included (sched_add
# reuses their slots).
[* | sched:ptr] -> [* | n:int]
word sched_task_count @ end

# The index of the task the scheduler is running, or ran last.
[* | sched:ptr] -> [* | idx:int]
word sched_current_idx 8 + @ end

# Sets the index of the task the scheduler is running.
[*, sched:ptr | idx:int] -> [*]
word sched_set_current_idx swap 8 + swap ! end

# The address of the array of task pointers (sched_max_tasks cells).
[* | sched:ptr] -> [* | ptr]
word sched_tasks_ptr 16 + @ end

# The data stack pointer of the code that called sched_run, saved while a
# task runs.
[* | sched:ptr] -> [* | sp:ptr]
word sched_main_sp 24 + @ end

# The saved native stack pointer of the code that called sched_run.
[* | sched:ptr] -> [* | ret:ptr]
word sched_main_ret 32 + @ end

# The number of tasks the task array has room for; sched_add doubles it
# when it is full.
[* | sched:ptr] -> [* | max_tasks:int]
word sched_max_tasks 40 + @ end

# Task i; i is not checked against sched_task_count.
[*, sched:ptr | i:int] -> [* | task:ptr]
word sched_task 8 * swap sched_tasks_ptr + @ end

# ── The running scheduler (one at a time) ────────────────────

# The scheduler sched_run is running is kept in the first cell of the
# thread's block (core.sl's tls), where the context switch code finds it:
# a thread runs a scheduler of its own.

# The scheduler sched_run is running (the first cell of `tls`).
[*] -> [* | ptr]
word __async_sched_ptr tls @ end

# Makes sched the scheduler that yield and the task words use.
[* | sched:ptr] -> [*]
word _async_set_sched_ptr tls swap ! end

# The scheduler running the current task (to spawn more tasks from it).
[*] -> [* | sched:ptr]
word sched_current __async_sched_ptr end

# The task the running scheduler is running now (call it from a task).
[*] -> [* | task:ptr]
word current_task
    __async_sched_ptr
    dup 0 == if "async.sl: no scheduler runs this code (nor can a task that is freed wait)" die end
    dup sched_current_idx sched_task
end

# ── Task creation ─────────────────────────────────────────────

# Fills in the zeroed record of a task that will run fn on the stacks at
# base.
[*, task:ptr, fn:ptr(... -> ...) | base:ptr] -> [*]
word _task_init
    let task fn base in
        task 24 + base !
        task 32 + ASYNC_STACK_SIZE !
        task 40 + fn !
        # (64 bytes kept free above the stack: -O3 code may read a cell or
        # two past an empty one)
        base ASYNC_GUARD_SIZE + ASYNC_STACK_SIZE + 64 -
        task 8 + over !
        task 104 + swap !
        task 96 + base ASYNC_GUARD_SIZE + !
        task 48 + base ASYNC_GUARD_SIZE 2 * + ASYNC_STACK_SIZE + ASYNC_RSTACK_SIZE + !
        # (two empty cells above it, where a walk through the callers ends)
        task 72 + base ASYNC_BLOCK_SIZE + 16 - !
    end
end

# A ready task that will run the given word.
[* | fn_ptr:ptr(... -> ...)] -> [* | own task:ptr]
word task_new
    TASK_SIZE blk_alloc0 ASYNC_BLOCK_SIZE map_alloc
    let fn task base in
        task 376 + 1 !
        base _guard_page
        base ASYNC_GUARD_SIZE + ASYNC_STACK_SIZE + _guard_page
        base ASYNC_GUARD_SIZE 2 * + ASYNC_STACK_SIZE + ASYNC_RSTACK_SIZE + _guard_page
        task fn base _task_init
        task
    end
end
must-use

# The task's record freed.
[* | task:ptr] -> [*]
word __task_rec_free TASK_SIZE over 376 + @ if blk_free else map_free end end

# Pushes a value onto a task's data stack before it starts.
[*, task:ptr | value:any] -> [*]
word task_push_arg
    over task_data_sp 8 -
    dup >r swap !
    r> task_set_data_sp
end

# What gen.sl throws in what it ends (its own number, as in except.sl).
const __GEN_CLOSING -0x67656e636c6f7365

# Where the word of a task that is freed returns to, when it goes on to its
# end (a catch part of its took what a defer threw).
[*] -> [*]
word __task_over __GEN_CLOSING _gen_unwind end
noreturn

# Ends what a suspended task has open: the error that left it (or
# __GEN_CLOSING) and throw's address, when it was thrown.  The task ends as
# a generator does: a record of one stands for it, its chains' ends linked
# to that one's.
[* | task:ptr] -> [*, err:any | thrower:any]
word __task_close
    GEN_SIZE map_alloc
    let task g in
        g GEN_SUSPENDED !
        g 8 + task 8 + @ !                  # its stacks
        g 16 + task 16 + @ !
        g 48 + task 48 + @ !
        g 80 + task 80 + @ !
        g 128 + task 96 + @ !
        g 136 + task 104 + @ !
        task 72 + @ 8 - &__task_over !
        g 144 + task 88 + @ !               # try, arena-scope, finally part
        g 152 + task 120 + @ !
        g 208 + task 136 + @ !
        g 160 + task 112 + @ !              # its defers' scopes, then g's frame
        g 176 + &_gen_left !
        g 160 +
        while dup @ do @ 8 - end
        g 192 + !
        # (a try entered with no such scope open goes back to g's frame)
        task 88 + @
        while dup do
            dup 72 + @ 0 == if dup 72 + g 192 + ! end
            64 + @
        end
        drop
        # the generators running in it: the try around the outermost ones is
        # g's, and each goes on ending the code that ran it
        task 128 + @
        while dup do
            dup 192 + @ 0 == if dup 192 + g 224 + ! end
            dup 216 + &_gen_unwind !
            112 + @
        end
        drop
        # (no scheduler and no arena-scope around it)
        tls @ tls 32 + @
        let sched arena in
            tls 0 ! tls 32 + 0 !
            task TASK_RUNNING !
            g task 128 + @ _gen_close
            tls sched ! tls 32 + arena !
        end
        g 208 + @ 0 _gen_recs_free
        g 224 + 88 + @
        g GEN_SIZE map_free
    end
end

# The bit of each slot whose task may be ready.
[* | sched:ptr] -> [* | bits:ptr]
inline word __bits let sched in sched 64 + @ sched 40 + @ 8 * + end end

# The bit of each slot whose task may have finished.
[* | sched:ptr] -> [* | bits:ptr]
inline word __done_bits let sched in sched __bits sched 40 + @ 64 / 1 + 8 * + end end

# The bit of each slot whose task was told to end and has not begun to.
[* | sched:ptr] -> [* | bits:ptr]
inline word __told_bits let sched in sched __bits sched 40 + @ 64 / 1 + 16 * + end end

# The bit of each slot whose task may wait for a descriptor.
[* | sched:ptr] -> [* | bits:ptr]
inline word __wait_bits let sched in sched __bits sched 40 + @ 64 / 1 + 24 * + end end

# The room for the pollfds' task indexes and the four kinds of bits.
[* | max_tasks:int] -> [* | bytes:int]
word __idx_size dup 8 * swap 64 / 1 + 32 * + end

[*, bits:ptr | i:int] -> [*]
inline word __bit_on let bits i in bits i 6 shr 8 * + dup @ 1 i 63 band shl bor ! end end

# A task of a scheduler has finished: its slot is another's.
[* | task:ptr] -> [*]
word __task_slot_free
    dup 144 + @ swap 368 + @
    let sched i in
        sched __done_bits i __bit_on
        sched 80 + @ i > if sched 80 + i ! end
    end
end

# The task may be ready: its scheduler looks at it in the next round (in
# this one, when its slot is still to come).
[* | task:ptr] -> [*]
word _task_mark
    let task in
        task 144 + @ let sched in
            sched if
                task 368 + @ let i in
                    sched __bits i __bit_on
                end
            end
        end
    end
end

# Makes a task that waits, or is parked, ready before what it waits for.
[* | task:ptr] -> [*]
word _task_rouse
    dup _task_mark
    dup _sleeper_gone
    TASK_READY !
end

# Whether async_test.sl's clock and order run the tasks (it has its own; not
# inline, here and below: with --debug and --check-rstack an inline word is
# expanded as it is where it is read, whatever is defined after that).
[*] -> [* | bool]
word _async_faked? 0 end

# Whether what a task waits for has been done for it already, so that it has to
# go on with the result before it can be cancelled.  Never here, where a task
# reads by itself once it can; async_uring.sl has its own.
[* | task:ptr] -> [* | bool]
word _task_settled? drop 0 end

# A task's stacks freed, after what it has open has ended (__task_close's
# results; __GEN_CLOSING 0 when nothing was).
[* | task:ptr] -> [*, err:any | thrower:any]
word __task_end
    let task in
        task task_status TASK_RUNNING == if "task_free: the task is running" die end
        task 152 + @ if task _task_rouse end
        task _sleeper_gone
        __GEN_CLOSING 0
        task task_status TASK_DONE != task 112 + @ task 88 + @ bor 0 != and if
            2drop task __task_close
        end
        task task_stack_base if task task_stack_base ASYNC_BLOCK_SIZE map_free end
        task 24 + 0 !
        task TASK_DONE task_set_status
    end
end

# The error a task that was freed ended with, if any, thrown here.
[*, err:any | thrower:any] -> [*]
word __task_rethrow
    over __GEN_CLOSING == if 2drop else call end
end

# Frees a task and its stacks.  One that has not finished ends first: its
# open defers, finally parts and arena-scopes run (see the top of the
# file); an error of theirs that nothing in it catches is thrown when it is
# freed.  Of a task in a scheduler the record stays, done, until the
# scheduler uses its slot again or is freed.
[* | task:ptr] -> [*]
word task_free
    dup 144 + @
    let task sched in
        task __task_end
        sched not if task __task_rec_free end
        __task_rethrow
    end
end

# ── Scheduler creation ───────────────────────────────────────

# A scheduler with room for max_tasks tasks to begin with.
[* | max_tasks:int] -> [* | own sched:ptr]
word sched_new
    1 max
    __SCHED_SIZE map_alloc
    let cap sched in
        sched 40 + cap !
        sched 16 + cap 8 * map_alloc !
        sched 56 + cap 1 + 8 * map_alloc !
        sched 64 + cap __idx_size map_alloc !
        sched 128 + 1 !
        sched
    end
end
must-use

# The scheduler's own memory freed.
[* | sched:ptr] -> [*]
word _sched_unmap
    dup __ep_free
    dup 104 + @ dup if dup 8 + @ 1 + 16 * blk_free else drop end
    dup sched_tasks_ptr over sched_max_tasks 8 * map_free
    dup 56 + @ over sched_max_tasks 1 + 8 * map_free
    dup 64 + @ over sched_max_tasks __idx_size map_free
    __SCHED_SIZE map_free
end

# Frees the scheduler and all its tasks, as task_free does (the last of
# their errors is thrown once all is freed).
[* | sched:ptr] -> [*]
word sched_free
    __GEN_CLOSING 0
    let sched err thrower in
        0
        while dup sched sched_task_count < do
            sched over sched_task
            __task_end
            over __GEN_CLOSING == if 2drop else thrower! err! end
            1 +
        end
        drop
        # (the records last: what ends in one task may look at another)
        sched sched_task_count for i in sched i sched_task __task_rec_free end
        sched_current sched == if 0 _async_set_sched_ptr end
        sched _sched_unmap
        # (except.sl's pages of try records, when the tasks needed any)
        tls TLS_EXC + 30872 + @ dup if call else drop end
        err thrower __task_rethrow
    end
end

# Doubles the room for tasks.
[* | sched:ptr] -> [* | sched:ptr]
word __sched_grow
    let sched in
        sched sched_max_tasks
        dup 2 * 8 * map_alloc
        let old_cap tasks in
            tasks sched sched_tasks_ptr old_cap 8 * memcpy 2drop
            sched sched_tasks_ptr old_cap 8 * map_free
            sched 16 + tasks !
            sched 56 + @ old_cap 1 + 8 * map_free
            sched 56 + old_cap 2 * 1 + 8 * map_alloc !
            old_cap 2 * __idx_size map_alloc
            let idx in
                old_cap 64 / 1 + 8 * old_cap 2 * 64 / 1 + 8 *
                let had has in
                    4 for k in
                        idx old_cap 16 * + k has * + sched __bits k had * + had memcpy 2drop
                    end
                end
                sched 64 + @ old_cap __idx_size map_free
                sched 64 + idx !
            end
            sched 40 + old_cap 2 * !
        end
        sched
    end
end

# The first bit from i on that is set, or n (or more).
[*, bits:ptr:rdi, i:int:rsi | n:int:rdx] -> [* | j:int:rax]
:asm __bit_next {
    mov rax, rdx
    cmp rsi, rdx
    jge .done
    mov rcx, rsi
    mov r8, rsi
    shr r8, 6
    mov r9, [rdi + r8*8]
    shr r9, cl
    shl r9, cl
.word:
    test r9, r9
    jnz .found
    inc r8
    mov rcx, r8
    shl rcx, 6
    cmp rcx, rdx
    jge .done
    mov r9, [rdi + r8*8]
    jmp .word
.found:
    bsf rax, r9
    shl r8, 6
    add rax, r8
.done:
} ;

[*, bits:ptr | i:int] -> [*]
inline word __bit_off let bits i in bits i 6 shr 8 * + dup @ 1 i 63 band shl -1 bxor band ! end end

# The first slot of a finished task, or -1.  (No slot below the one at
# sched + 80 is.)
[* | sched:ptr] -> [* | i:int]
word __sched_done_slot
    dup 80 + @ over sched_task_count
    let sched i n in
        begin
            sched __done_bits i n __bit_next i!
            i n >= if sched 80 + n ! -1 ret end
            sched i sched_task task_status TASK_DONE == if sched 80 + i ! i ret end
            # (it was taken since)
            sched __done_bits i __bit_off
        again
    end
end

# Adds a task, in the slot of a finished one when there is one.
[*, sched:ptr | task:ptr] -> [* | sched:ptr]
word sched_add
    over __sched_done_slot
    let sched task i in
        task 144 + sched !
        i 0 >= if
            sched i sched_task dup __task_end 2drop __task_rec_free
            i 8 * sched sched_tasks_ptr + task !
            sched 80 + i !
        else
            sched sched_task_count sched sched_max_tasks >= if
                sched __sched_grow drop
            end
            sched sched_task_count i!
            sched sched_tasks_ptr i 8 * + task !
            sched 1 +!
        end
        task 368 + i !
        task _task_mark
        sched
    end
end

# A new task in the scheduler that will run the given word: on the stacks
# and in the record of a finished one when there is one.
[*, sched:ptr | fn_ptr:ptr(... -> ...)] -> [* | task:ptr]
word _sched_task
    over __sched_done_slot
    let sched fn i in
        i 0 >= if
            sched i sched_task dup task_stack_base
            let task base in
                base if
                    task __TASK_STATE memzero
                    task fn base _task_init
                    task 144 + sched !
                    task _task_mark
                    task ret
                end
            end
        end
        fn task_new
        sched over sched_add drop
    end
end

# Spawns a task running the given word.
[*, sched:ptr | fn_ptr:ptr(... -> ...)] -> [* | sched:ptr]
word sched_spawn
    over swap _sched_task drop
end

# Spawns a task running the given word with `arg` on its data stack.
[*, sched:ptr, fn_ptr:ptr(... -> ...) | arg:any] -> [* | sched:ptr]
word sched_spawn_arg
    -rot over swap _sched_task
    rot task_push_arg
end

# ── Context switch ───────────────────────────────────────────

# Scheduler side: saves the scheduler's stacks and runs the task until it
# yields or finishes.
[* | task:ptr] -> [*]
:asm _async_resume {
    mov rax, [r12]              ; task
    add r12, 8
    lea rcx, [rel __tls_main]
    cmp qword [rel l2_tls_on], 0
    je .tls1
    mov rcx, [gs:8]
.tls1:
    mov rcx, [rcx]              ; scheduler
    mov [rcx + 24], r12         ; scheduler data stack
    mov [rcx + 48], r13         ; scheduler return stack
    mov [rcx + 32], rsp         ; scheduler native stack ([rsp] = our return address)
    mov [rcx + 72], rbp         ; scheduler `let` frame
    mov qword [rax], 1          ; running
    lea rdx, [rel __tls_main]
    cmp qword [rel l2_tls_on], 0
    je .tls2
    mov rdx, [gs:8]
.tls2:   ; the task's innermost try in, the
    mov rsi, [rdx + 16]         ; scheduler's out (except.sl)
    mov rdi, [rax + 88]
    mov [rdx + 16], rdi
    mov [rax + 88], rsi
    mov rsi, [rdx + 49408]      ; the data stack's bounds: the task's in, the scheduler's out
    mov rdi, [rax + 96]         ; (stack_bounds_set)
    mov [rdx + 49408], rdi
    mov [rax + 96], rsi
    mov rsi, [rdx + 49416]
    mov rdi, [rax + 104]
    mov [rdx + 49416], rdi
    mov [rax + 104], rsi
    mov rsi, [rdx + 24]         ; the chain of defers' scopes (except.sl)
    mov rdi, [rax + 112]
    mov [rdx + 24], rdi
    mov [rax + 112], rsi
    mov rsi, [rdx + 32]         ; the innermost arena-scope (arena.sl)
    mov rdi, [rax + 120]
    mov [rdx + 32], rdi
    mov [rax + 120], rsi
    mov rsi, [rdx + 56]         ; the generator running (gen.sl)
    mov rdi, [rax + 128]
    mov [rdx + 56], rdi
    mov [rax + 128], rsi
    mov rsi, [rdx + 12312]      ; the innermost finally part (except.sl)
    mov rdi, [rax + 136]
    mov [rdx + 12312], rdi
    mov [rax + 136], rsi
    mov rsi, [rax + 16]
    test rsi, rsi
    jz .first_run
    mov r12, [rax + 8]          ; resume after the task's yield
    mov r13, [rax + 48]
    mov rbp, [rax + 80]
    mov rsp, rsi
    pop rdx                     ; (a ret would be predicted to go back to the
    jmp rdx                     ; caller: some 15 cycles lost at each switch)
.first_run:
    mov r12, [rax + 8]
    mov r13, [rax + 48]
    xor ebp, ebp
    mov rsp, [rax + 72]
    mov rdi, [rax + 40]
    call rdi
    ; The task's word returned: it is done.
    lea rcx, [rel __tls_main]
    cmp qword [rel l2_tls_on], 0
    je .tls3
    mov rcx, [gs:8]
.tls3:
    mov rcx, [rcx]
    mov rdx, [rcx + 8]
    mov rax, [rcx + 16]
    mov rax, [rax + rdx*8]
    mov qword [rax], 2          ; done
    mov rsi, [rcx + 40]         ; (__done_bits)
    mov rdi, rsi
    shr rdi, 6
    add rdi, rsi
    shl rdi, 3
    add rdi, [rcx + 64]
    bts qword [rdi + 8], rdx
    cmp rdx, [rcx + 80]         ; the first slot that may be of a done one
    jge .slot_kept
    mov [rcx + 80], rdx
.slot_kept:
    lea rdx, [rel __tls_main]
    cmp qword [rel l2_tls_on], 0
    je .tls4
    mov rdx, [gs:8]
.tls4:   ; the scheduler's innermost try back
    mov rsi, [rax + 88]
    mov [rdx + 16], rsi
    mov rsi, [rax + 96]         ; and its data stack's bounds
    mov [rdx + 49408], rsi
    mov rsi, [rax + 104]
    mov [rdx + 49416], rsi
    mov rsi, [rax + 112]
    mov [rdx + 24], rsi
    mov rsi, [rax + 120]
    mov [rdx + 32], rsi
    mov rsi, [rax + 128]
    mov [rdx + 56], rsi
    mov rsi, [rax + 136]
    mov [rdx + 12312], rsi
    mov r12, [rcx + 24]
    mov r13, [rcx + 48]
    mov rbp, [rcx + 72]
    mov rsp, [rcx + 32]
    ret
} ;

# Task side: saves this task's stacks and returns to the scheduler, which
# resumes the other ready tasks before this one runs again.
[*] -> [*]  R: [*] -> [*]
:asm yield {
    lea rcx, [rel __tls_main]
    cmp qword [rel l2_tls_on], 0
    je .tls5
    mov rcx, [gs:8]
.tls5:
    mov rcx, [rcx]              ; scheduler
    test rcx, rcx
    jz .none
    mov rdx, [rcx + 8]
    mov rax, [rcx + 16]
    mov rax, [rax + rdx*8]      ; current task
    mov [rax + 8], r12
    mov [rax + 48], r13
    mov [rax + 16], rsp         ; [rsp] = where the task continues
    mov [rax + 80], rbp
    lea rdx, [rel __tls_main]
    cmp qword [rel l2_tls_on], 0
    je .tls6
    mov rdx, [gs:8]
.tls6:   ; the task's innermost try out, the
    mov rsi, [rdx + 16]         ; scheduler's in (except.sl)
    mov rdi, [rax + 88]
    mov [rdx + 16], rdi
    mov [rax + 88], rsi
    mov rsi, [rdx + 49408]      ; the data stack's bounds: the scheduler's in, the task's out
    mov rdi, [rax + 96]         ; (stack_bounds_set)
    mov [rdx + 49408], rdi
    mov [rax + 96], rsi
    mov rsi, [rdx + 49416]
    mov rdi, [rax + 104]
    mov [rdx + 49416], rdi
    mov [rax + 104], rsi
    mov rsi, [rdx + 24]         ; the chain of defers' scopes (except.sl)
    mov rdi, [rax + 112]
    mov [rdx + 24], rdi
    mov [rax + 112], rsi
    mov rsi, [rdx + 32]         ; the innermost arena-scope (arena.sl)
    mov rdi, [rax + 120]
    mov [rdx + 32], rdi
    mov [rax + 120], rsi
    mov rsi, [rdx + 56]         ; the generator running (gen.sl)
    mov rdi, [rax + 128]
    mov [rdx + 56], rdi
    mov [rax + 128], rsi
    mov rsi, [rdx + 12312]      ; the innermost finally part (except.sl)
    mov rdi, [rax + 136]
    mov [rdx + 12312], rdi
    mov [rax + 136], rsi
    cmp qword [rax], 1
    jne .keep_status            ; a waiting task stays waiting
    mov qword [rax], 0          ; ready
.keep_status:
    mov r12, [rcx + 24]
    mov r13, [rcx + 48]
    mov rbp, [rcx + 72]
    mov rsp, [rcx + 32]
    pop rdx                     ; out of _async_resume, into the scheduler
    jmp rdx                     ; (no ret, as there)
.none:
    mov edi, 2
    lea rsi, [rel .text]
    mov edx, 78
    mov eax, 1
    syscall
    mov edi, 1
    mov eax, 231
    syscall
.text:
    db "error: yield: no scheduler runs this code (nor can a task that is freed wait)", 10
} ; throws

# ── Scheduler loop ───────────────────────────────────────────

# 1 when some task has the given status.
[*, sched:ptr | status:int] -> [* | bool]
word _sched_any
    0 let sched status i in
        while i sched sched_task_count < do
            sched i sched_task task_status status == if 1 ret end
            1 i+!
        end
        0
    end
end

# 1 while some task has not finished.
[* | sched:ptr] -> [* | bool]
word _sched_live
    dup sched_task_count over 176 + @ let sched n from in
        # (most often the one it was the last time)
        n for i in
            i from + dup n >= if n - end
            sched over sched_task task_status TASK_DONE != if sched 176 + swap ! 1 ret end
            drop
        end
        0
    end
end

# As __bit_next, and the bit is cleared; -1 when there is none.
[*, bits:ptr:rdi, i:int:rsi | n:int:rdx] -> [* | j:int:rax]
:asm __bit_take {
    cmp rsi, rdx
    jge .none
    mov rcx, rsi
    mov r8, rsi
    shr r8, 6
    mov r9, [rdi + r8*8]
    shr r9, cl
    shl r9, cl
.word:
    test r9, r9
    jnz .found
    inc r8
    mov rcx, r8
    shl rcx, 6
    cmp rcx, rdx
    jge .none
    mov r9, [rdi + r8*8]
    jmp .word
.found:
    bsf rcx, r9
    mov rax, r8
    shl rax, 6
    add rax, rcx
    cmp rax, rdx
    jge .none
    mov r9d, 1
    shl r9, cl
    not r9
    and [rdi + r8*8], r9
    jmp .done
.none:
    mov rax, -1
.done:
} ;

# Notes a task that was told to end and cannot yet (taskgroup.sl's).
[* | task:ptr] -> [*]
word _task_told dup 144 + @ __told_bits swap 368 + @ __bit_on end

# The first slot from i on of a task noted so, its note taken away; -1 without one.
[*, sched:ptr | i:int] -> [* | j:int]
word _sched_told over __told_bits swap rot sched_task_count __bit_take end

# Every task may be ready.
[* | sched:ptr] -> [*]
word __mark_all
    let sched in
        sched sched_task_count 63 + 64 / 8 * let size in
            sched __bits size 255 memset_bytes sched __wait_bits size 255 memset_bytes
        end
    end
end

# The task at i cannot run now: what it waits for, if it does, is to be looked at.
[*, sched:ptr | i:int] -> [*]
word __not_ready
    let sched i in
        sched i sched_task task_status TASK_WAITING == if sched __wait_bits i __bit_on end
        sched 136 + @ 1 u> if sched i __ep_ran end
    end
end

# 1 when a task can run.
[* | sched:ptr] -> [* | bool]
word _sched_ready?
    let sched in
        sched 128 + @ if sched 128 + 0 ! sched __mark_all end
        sched __bits sched sched_task_count 0
        let bits n i in
            begin
                bits i n __bit_next i!
                i n >= if 0 ret end
                sched i sched_task task_status TASK_READY == if 1 ret end
                bits i __bit_off
                sched i __not_ready
            again
        end
    end
end

# Of the events a task waits for (await_drained): only what is new counts.
const __AWAIT_NEW 0x100000000
# (await_shared): one of the processes that wait is told.
const __AWAIT_SHARED 0x200000000

# ── Sleeping tasks ───────────────────────────────────────────
#
# A heap by the time each is due (monotonic_ns's): how many there are, for how many
# there is room, then for each the time and the task, which knows its place.

# How many tasks sleep.
[* | sched:ptr] -> [* | n:int]
word _sched_sleepers 104 + @ dup if @ end end

# Entry i (from 1 on).
[*, heap:ptr | i:int] -> [* | at:ptr]
inline word __sleeper 16 * + end

# The task, due then, put at place i.
[*, heap:ptr, i:int, due:int | task:ptr] -> [*]
inline word __sleeper!
    let heap i due task in
        heap i __sleeper let at in at due ! at 8 + task ! end
        task 384 + i !
    end
end

# A task due then put in at the free place i, or further up.
[*, heap:ptr, i:int, due:int | task:ptr] -> [*]
word __sleeper_up
    let heap i due task in
        while i 1 > and-if heap i 2 / __sleeper @ due > end do
            heap i 2 / __sleeper let at in heap i at @ at 8 + @ __sleeper! end
            i 2 / i!
        end
        heap i due task __sleeper!
    end
end

# A task added.
[*, sched:ptr, due:int | task:ptr] -> [*]
word __sleeper_add
    let sched due task in
        sched 104 + @ let heap in
            heap 0 == if
                512 blk_alloc heap! heap 0 ! heap 8 + 31 ! sched 104 + heap !
            elif heap @ heap 8 + @ == if
                heap 8 + @ 1 + 16 * let size in
                    heap size size 2 * blk_realloc heap! heap 8 + size 8 / 1 - ! sched 104 + heap !
                end
            end
            heap 1 +!
            heap heap @ due task __sleeper_up
        end
    end
end

# The one at place i taken out.
[*, heap:ptr | i:int] -> [*]
word __sleeper_out
    over @ let heap i n in
        heap i __sleeper 8 + @ 384 + 0 !
        heap n 1 - !
        i n == if ret end
        # (the last one takes its place, or one further up or down)
        heap n __sleeper let at in at @ at 8 + @ let due task in
            i 1 > and-if heap i 2 / __sleeper @ due > end if heap i due task __sleeper_up ret end
            begin
                i 2 * let k in
                    k n >= if break end
                    k 1 + n < and-if heap k 1 + __sleeper @ heap k __sleeper @ < end if 1 k+! end
                    heap k __sleeper @ due >= if break end
                    heap k __sleeper let from in heap i from @ from 8 + @ __sleeper! end
                    k i!
                end
            again
            heap i due task __sleeper!
        end end
    end
end

# The task is not among them any more.
[* | task:ptr] -> [*]
word _sleeper_gone
    dup 384 + @ if dup 144 + @ 104 + @ swap 384 + @ __sleeper_out else drop end
end

# In how many nanoseconds the first is due (0: now); -1 when none sleeps.
[* | sched:ptr] -> [* | ns:int]
word __due_in
    dup _sched_sleepers not if drop -1 ret end
    104 + @ 1 __sleeper @ __async_now - 0 max
end

# Those that are due are ready.
[* | sched:ptr] -> [*]
word __wake_due
    104 + @ __async_now let heap now in
        while heap @ and-if heap 1 __sleeper @ now <= end do
            heap 1 __sleeper 8 + @
            heap 1 __sleeper_out
            # (one that was made ready before goes its way)
            dup task_status __TASK_ASLEEP == if dup _task_mark TASK_READY ! else drop end
        end
    end
end

# The monotonic clock.
[*] -> [* | ns:int]
word __async_now CLOCK_MONOTONIC clock_read swap 1000000000 * + end

# Nanoseconds as the milliseconds of poll() and epoll_wait, not fewer; -1 stays.
[* | ns:int] -> [* | ms:int]
word __ns_ms dup 0 > if 999999 + 1000000 / 0x7fffffff min end end

# The time limit for a system call (0 for -1, none).
[* | ns:int] -> [* | spec:ptr]
word __limit
    dup 0 < if drop 0 as ptr ret end
    tls TLS_SLEEP + let ns at in at ns 1000000000 / ! at 8 + ns 1000000000 % ! at end
end

# poll() for ns nanoseconds at most, -1: without a limit.
[*, fds:ptr, n:int | ns:int] -> [* | res:int]
word __poll_ns
    let fds n ns in
        ns 0 > if
            fds n ns __limit 0 8 syscall.ppoll
            dup ENOSYS neg != over EPERM neg != and if dup ENOMEM neg == over EINVAL neg == or if drop fds n ns __poll_each end ret end
            drop
        end
        fds n ns __ns_ms syscall.poll
        dup ENOMEM neg == over EINVAL neg == or if drop fds n ns __poll_each end
    end
end

# poll() did not take so many (there is no memory for them, or RLIMIT_NOFILE is lower by now):
# each is asked alone, and when none is ready some milliseconds pass before all are asked again.
[*, fds:ptr, n:int | ns:int] -> [* | res:int]
word __poll_each
    0 let fds n ns ready in
        n for j in
            fds j 8 * + 1 0 syscall.poll
            dup EINVAL neg == if "async.sl: poll() takes no descriptor (RLIMIT_NOFILE is 0)" die end
            0 > if 1 ready+! end
        end
        ready 0 == ns 0 != and if
            fds 0 ns 0 < if 10 else ns __ns_ms 10 min end syscall.poll drop
        end
        ready
    end
end
noinline

# epoll_wait the same way.
[*, fd:int, evs:ptr, n:int | ns:int] -> [* | res:int]
word __epoll_ns
    let fd evs n ns in
        ns 0 > if
            fd evs n ns __limit 0 8 syscall.epoll_pwait2
            # (kernels before 5.11 have none)
            dup ENOSYS neg != over EPERM neg != and if ret end
            drop
        end
        fd evs n ns __ns_ms syscall.epoll_wait
    end
end

# Polls the fds of the waiting tasks and makes the ready ones runnable; with
# block it waits until there is one.  ready: less those that wait for what is new, of
# which epoll tells without a call before.
[*, sched:ptr | block:bool] -> [*, waiting:int | ready:int]
word __poll_all
    0 0 0
    let sched block n i cheap in
        # Gather a pollfd (fd, events) for each waiting task.
        begin
            sched __wait_bits i sched sched_task_count __bit_next i!
            i sched sched_task_count >= if break end
            sched i sched_task
            let t in
                t task_status TASK_WAITING == if
                    n 8 * sched 56 + @ + t 56 + @ 0xffffffff band t 64 + @ 0xffff band 32 shl bor !
                    n 8 * sched 64 + @ + i !
                    1 n+!
                else
                    sched __wait_bits i __bit_off
                end
            end
            1 i+!
        again
        # (the last one the loop's)
        sched 160 + @ if
            n 8 * sched 56 + @ + sched 120 + @ 1 - POLLIN 32 shl bor !
            1 n+!
        end
        n 0 == if
            # (no task waits for a descriptor: one must be ready, or asleep)
            block not if 0 0 ret end
            sched _sched_sleepers if sched 56 + @ 0 sched __due_in __poll_ns drop 0 0 ret end
            sched 96 + @ if
                "async.sl: every task left waits for another one: none of them can go on" die
            end
            0 0 ret
        end
        sched 56 + @ n block if sched __due_in else 0 end __poll_ns
        let got in
            got 0 > if
                n for j in
                    j 8 * sched 56 + @ + @ 48 shr 65535 band if
                        j 1 + n == sched 160 + @ 0 != and if
                            sched 152 + 1 !
                        else
                            sched j 8 * sched 64 + @ + @ sched_task
                            # (epoll would have told of it without a call before)
                            dup 64 + @ __AWAIT_NEW band if 1 cheap+! end
                            dup _task_mark TASK_READY !
                        end
                    end
                end
            end
            n got 0 > if got cheap - else got end
        end
    end
end

# ── Many descriptors ─────────────────────────────────────────
#
# poll() looks at every descriptor each time.  When there are many and few of
# them are ready, a scheduler goes over to epoll, and back when many are.
# A task that waits has its descriptor registered for one event (EPOLLONESHOT:
# what no task waits for wakes nobody), with one call, which also finds one
# that is ready already.
#
# What epoll does not do as poll() does:
# - It does not take every descriptor (not a file's): then poll() is asked.
# - A descriptor is registered once: the tasks that wait for it are in a list,
#   and it is registered for what they all want.
# - One that is closed while a task waits for it is forgotten without a word,
#   and its number may be another's by then.  So all are looked at with poll()
#   some milliseconds after a task has run (once, not again while all wait).
# - One whose number was closed here but that another process or a dup has open
#   still tells: by a number for each registration it is known to be old.
# - A child of fork would share it with its parent: the child finds the page
#   `alive` empty, and starts again with poll().
#
# await_drained is for a descriptor that has nothing more now, as a read has shown: it
# stays registered for all, and tells only what is new (EPOLLET), so that waiting for it
# again takes no call.  What comes while no task waits for it is noted beside it.

struct __Epoll
    field fd i64
    field calls i64             # how often it was told of a descriptor (for the tests)
    field alive ptr             # a page whose first cell is 1, 0 in a child
    field fds ptr               # for each descriptor, 4 bytes each: the first task that
                                # waits for it (its slot + 1), its registration's number,
    field fds_n i64             # 1 while it tells what is new, 2 one shared, and what was told that
                                # nobody waited for; how many
    field links ptr             # for each slot the next task that waits for the
    field links_n i64           # same (its slot + 1), and the descriptor + 1
    field last i64              # the last registration's number
    field odd i64               # the slot + 1 of a task epoll did not take
    field timer i64             # a timer in the epoll: all are to be looked at
    field ran bool              # it goes: a task has run since they were
    field waiting i64           # how many waited then
    field ev 32                 # for the calls
end

const __EP_EVENTS 128
const __EP_MANY 16              # fewer descriptors are left to poll()
# poll() looks at so many in the time of the call that epoll takes for a task
# that waits again.
const __EP_BUSY 20
const __EP_FDS_MAX 16777216

# Its epoll is no more; the scheduler is as one that never had it.
[* | sched:ptr] -> [*]
word __ep_free
    dup 136 + @ swap 136 + 0 !
    dup 1 u<= if drop ret end
    let e:__Epoll in
        # (in a child of fork the number may be another's by now)
        e.alive@ @ if e.fd@ syscall.close drop e.timer@ syscall.close drop end
        e.alive@ 4096 map_free
        e.fds@ e.fds_n@ 16 * map_free
        e.links@ e.links_n@ 8 * map_free
        e __Epoll.size __EP_EVENTS 12 * + map_free
    end
end

# An epoll for the scheduler; 0 (and none is tried again) when there is none.
[* | sched:ptr] -> [* | ok:bool]
word __ep_new
    O_CLOEXEC syscall.epoll_create1 CLOCK_MONOTONIC 526336 syscall.timerfd_create 4096 map_alloc
    let sched fd timer alive in
        sched 136 + 1 !
        fd timer bor 0 < or-if alive 4096 18 syscall.madvise end    # MADV_WIPEONFORK
        if
            fd 0 >= if fd syscall.close drop end
            timer 0 >= if timer syscall.close drop end
            alive 4096 map_free
            0 ret
        end
        alive 1 !
        __Epoll.size __EP_EVENTS 12 * + map_alloc
        let e:__Epoll in
            fd e.fd! timer e.timer! alive e.alive!
            1024 e.fds_n! 16384 map_alloc e.fds!
            sched sched_max_tasks e.links_n! e.links_n@ 8 * map_alloc e.links!
            # (told each time it is over; no registration has its number)
            e.ev.addr 0x80000001 u32! e.ev.addr 4 + 0 !
            fd 1 timer e.ev.addr syscall.epoll_ctl drop
            # (the loop's, told of as long as it has events)
            sched 120 + @ dup if
                e.ev.addr POLLIN u32! e.ev.addr 4 + 1 !
                fd 1 rot 1 - e.ev.addr syscall.epoll_ctl drop
            else drop end
            sched 136 + e !
        end
        1
    end
end

# The n cells moved to a room for more.
[*, addr:ptr, n:int | more:int] -> [* | addr:ptr]
word __grown
    let a n more in
        more 8 * map_alloc
        dup a n 8 * memcpy 2drop
        a n 8 * map_free
    end
end

# The task at i is in no descriptor's list any more.
[*, e:__Epoll | i:int] -> [*]
word __ep_unlink
    let e:__Epoll i in
        e.links@ i 8 * +
        let l in
            l 4 + u32@ dup 0 == if drop ret end
            1 - 16 * e.fds@ +
            # (the 4 bytes that name i: the descriptor's or another task's)
            begin
                dup u32@ dup 0 == if 2drop break end
                dup 1 - i == if drop l u32@ u32! break end
                nip 1 - 8 * e.links@ +
            again
            l 0 !
        end
    end
end

# What the task at i waits for of the descriptor; 0 when it does not (it was
# woken, or freed, before).
[*, sched:ptr, e:__Epoll, i:int | fd:int] -> [* | events:int]
word __ep_wants
    let sched e i fd in
        i sched sched_task_count >= if 0 ret end
        sched i sched_task
        let t in
            t task_status TASK_WAITING == t 56 + @ fd == and if t 64 + @ 0xffffffff band else 0 end
        end
    end
end

# Registers the descriptor for one of the events (EPOLLONESHOT), or for what is new.
const __EP_ONCE 0x40000000
const __EP_NEW 0x80000000
# Or for as long as it is not taken back, and of the processes that wait for it only one is
# told (EPOLLEXCLUSIVE).
const __EP_SHARED 0x10000000
[*, e:__Epoll, fd:int, events:int | how:int] -> [* | res:int]
word __ep_set
    let e:__Epoll fd events how in
        e.fds@ fd 16 * + 4 +
        e.calls.addr 1 +!
        let gen in
            # (the kernel changes nothing about a shared one)
            gen 4 + u32@ 2 == how __EP_SHARED == or gen u32@ and if e.fd@ 2 fd e.ev.addr syscall.epoll_ctl drop 0 gen swap u32! end
            gen 4 + how __EP_NEW == if 1 elif how __EP_SHARED == if 2 else 0 end u32!  gen 8 + 0 u32!
            e.ev.addr events how bor u32!
            e.ev.addr 4 + fd u32!
            gen u32@ if
                e.ev.addr 8 + gen u32@ u32!
                e.fd@ 3 fd e.ev.addr syscall.epoll_ctl      # EPOLL_CTL_MOD
                dup ENOENT neg != if ret end
                drop
            end
            # (a descriptor not seen before, or another one of that number)
            e.last@ 1 + 0xffffffff band 1 max e.last!
            gen e.last@ u32!
            e.ev.addr 8 + e.last@ u32!
            e.fd@ 1 fd e.ev.addr syscall.epoll_ctl          # EPOLL_CTL_ADD
            dup EEXIST neg == if
                drop e.fd@ 3 fd e.ev.addr syscall.epoll_ctl
            end
        end
    end
end

# What a descriptor that tells what is new is registered for (EPOLLIN, EPOLLOUT, EPOLLRDHUP).
const __EP_ALL 0x2005

# The task at i waits: its descriptor registered.
[*, sched:ptr, e:__Epoll | i:int] -> [*]
word __ep_wait
    2 pick over sched_task
    let sched e:__Epoll i t in
        t 56 + @ t 64 + @ 0xffffffff band
        let fd events in
            fd 0 < fd __EP_FDS_MAX >= or if i 1 + e.odd! ret end
            fd e.fds_n@ >= if
                e.fds_n@ begin 2 * dup fd > if break end again
                let n in e.fds@ e.fds_n@ 2 * n 2 * __grown e.fds! n e.fds_n! end
            end
            i e.links_n@ >= if
                e.links@ e.links_n@ sched sched_max_tasks __grown e.links! sched sched_max_tasks e.links_n!
            end
            e.links@ i 8 * + e.fds@ fd 16 * +
            let l head in
                l 4 + u32@ fd 1 + != if
                    e i __ep_unlink
                    l head u32@ u32!
                    l 4 + fd 1 + u32!
                    head i 1 + u32!
                end
                t 64 + @ __AWAIT_SHARED band if
                    head 8 + u32@ 2 != and-if e fd events __EP_SHARED __ep_set end if i 1 + e.odd! end
                    ret
                end
                t 64 + @ __AWAIT_NEW band if
                    head 8 + u32@ 1 == if
                        # (POLLERR and POLLHUP are told unasked, and the client's end, POLLRDHUP,
                        # may have come with what was read last)
                        head 12 + u32@ events 24 bor events POLLIN band 13 shl bor let seen for_ in
                            seen for_ band if
                                head 12 + seen for_ -1 bxor band u32!
                                e i __ep_unlink t TASK_READY task_set_status
                            end
                        end
                    elif e fd __EP_ALL __EP_NEW __ep_set if i 1 + e.odd! end
                    ret
                end
                # (what the others want too)
                l u32@ head u32@ i 1 + != or if
                    head u32@
                    while dup do
                        1 - dup sched e rot fd __ep_wants events bor events!
                        8 * e.links@ + u32@
                    end
                    drop
                end
            end
            e fd events __EP_ONCE __ep_set if i 1 + e.odd! end
        end
    end
end

# The descriptor has the events: the tasks that wait for them are ready.
[*, sched:ptr, e:__Epoll, fd:int | events:int] -> [*]
word __ep_told
    0
    let sched e:__Epoll fd events rest in
        e.fds@ fd 16 * + let at in at 8 + u32@ if at 12 + dup u32@ events bor u32! end end
        e.fds@ fd 16 * + u32@
        while dup do
            1 -
            let i in
                e.links@ i 8 * + u32@
                sched e i fd __ep_wants
                let want in
                    # (POLLERR, POLLHUP and POLLNVAL are told unasked)
                    want events want 56 bor band 0 == and if
                        rest want bor rest!
                    else
                        e i __ep_unlink
                        # (it takes what it was told; what is new after that is noted)
                        e.fds@ fd 16 * + 12 + dup u32@ want 56 bor -1 bxor band u32!
                        want if sched i sched_task dup _task_mark TASK_READY ! end
                    end
                end
            end
        end
        drop
        rest and-if e.fds@ fd 16 * + 8 + u32@ not end if e fd rest __EP_ONCE __ep_set drop end
    end
end

# Every task that waits is registered.
[*, sched:ptr | e:__Epoll] -> [*]
word __ep_all
    let sched e in
        sched sched_task_count for i in
            sched i sched_task task_status TASK_WAITING == if sched e i __ep_wait end
        end
    end
end

# A task runs: all are to be looked at, the later the more there are.
[* | e:__Epoll] -> [*]
word __ep_later
    let e:__Epoll in
        e.ran@ if ret end
        1 e.ran!
        e.ev.addr 0 ! e.ev.addr 8 + 0 ! e.ev.addr 16 + 0 !
        e.ev.addr 24 + 4000000 e.waiting@ 7812 * + 900000000 min !
        e.timer@ 0 e.ev.addr 0 syscall.timerfd_settime drop
    end
end

# The task at i has run, or was changed by another one, and epoll is used: what
# it waits for registered.
[*, sched:ptr | i:int] -> [*]
word __ep_ran
    over 136 + @
    let sched i e:__Epoll in
        e __ep_later
        # (not one whose operation the kernel has: async_uring.sl)
        sched i sched_task dup task_status TASK_WAITING == swap 152 + @ 0 == and if sched e i __ep_wait end
    end
end

# All are looked at with poll(), without waiting; `told` waited until now.
[*, sched:ptr, e:__Epoll | told:int] -> [*]
word __ep_look
    let sched e:__Epoll told in
        sched 0 __poll_all drop told +
        let n in
            n e.waiting! 0 e.ran!
            n __EP_MANY 2 / < sched 168 + @ 0 == and if sched __ep_free sched 144 + 0 ! end
        end
    end
end

# Whether to go over to the other: this one has cost `more`, in this round, and in
# all more than it costs to go over (each task that waits is registered).
[*, sched:ptr, waiting:int | more:int] -> [* | bool]
word __ep_wrong?
    let sched n more in
        sched 144 + @ more + 0 max
        let sum in
            sum n __EP_BUSY * > if sched 144 + 0 ! 1 else sched 144 + sum ! 0 end
        end
    end
end

# _sched_poll with epoll.
[*, sched:ptr | e:__Epoll] -> [*]
word __ep_poll
    let sched e:__Epoll in
        # (which registers what waits and has changed)
        sched _sched_ready? if 0 else sched __due_in end
        let limit in
        e.odd@ if
            # (one epoll does not take: poll() knows it, or it is poll() for good)
            e.odd@ 1 - 0 e.odd!
            let i in
                sched e 0 __ep_look
                i sched sched_task_count < if
                    sched i sched_task task_status TASK_WAITING == if sched __ep_free sched 136 + 1 ! end
                end
                ret
            end
        end
        e __Epoll.size + 0 0 0
        let evs told due cheap in
            begin
                e.fd@ evs __EP_EVENTS limit __epoll_ns
                let n in
                    n 0 < if
                        # (a signal: the round goes on, as after poll())
                        n EINTR neg != if sched __ep_free sched 136 + 1 ! ret end
                        break
                    end
                    n for i in
                        evs i 12 * +
                        let v in
                            v 8 + u32@ dup 0 == if
                                drop v 4 + u32@ if sched 152 + 1 ! else 1 due! end
                            elif v 4 + u32@ 16 * e.fds@ + 4 + u32@ == if
                                v 4 + u32@ 16 * e.fds@ + 8 + u32@ if 1 cheap+! end
                                sched e v 4 + u32@ v u32@ __ep_told
                            end
                        end
                    end
                    n told+!
                    n __EP_EVENTS < if break end
                    0 limit!
                end
            again
            sched 168 + @ if 0 else sched e.waiting@ told cheap - __EP_BUSY * e.waiting@ - __ep_wrong? end if
                # (poll() from the next round on; a descriptor that stays registered
                # would cost the kernel a word to the epoll for all that comes)
                sched __ep_free
            elif due if
                sched e told __ep_look
            end
        end
        end
    end
end

# After a poll(): when it has looked at too many for too few, epoll takes over.
[*, sched:ptr, waiting:int | ready:int] -> [*]
word __ep_better?
    let sched n got in
        got 0 < if ret end
        sched n n got __EP_BUSY * - __ep_wrong? not if ret end
        sched __ep_new not if ret end
        sched 136 + @
        let e:__Epoll in
            n e.waiting!
            sched e __ep_all
            e __ep_later
        end
    end
end

# Makes the waiting tasks whose fds are ready, and the sleeping ones that are due,
# runnable.  Blocks when no task is ready to run.
[* | sched:ptr] -> [*]
word _sched_poll dup __poll_fds dup _sched_sleepers if __wake_due else drop end end

# The waiting tasks' part of it.
[* | sched:ptr] -> [*]
word __poll_fds
    dup 136 + @
    let sched e:__Epoll in
        e 1 u> if
            e.alive@ @ 0 == if sched __ep_free 0 e! end
        end
        e 1 u> if sched e __ep_poll ret end
        e 0 == sched 168 + @ and and-if sched __ep_new end if
            sched 136 + @ e!
            sched e __ep_all
            e __ep_later
            sched e __ep_poll ret
        end
        sched dup sched _sched_ready? not __poll_all
        # (few descriptors, or no epoll: nothing to decide)
        over __EP_MANY < e 1 == or if 2drop drop else __ep_better? end
    end
end

# The descriptor of an event loop is waited for beside the tasks' from now on;
# -1: none is.
[*, sched:ptr | fd:Fd] -> [*]
word _sched_watch
    let sched fd in
        sched 136 + @ 1 != if sched __ep_free end
        sched 120 + fd 1 + !
        sched 128 + 1 !
        sched 144 + 0 ! sched 152 + 0 ! sched 160 + 0 !
    end
end

# Calls the word the scheduler has for the end of a round.
[* | sched:ptr] -> [*]
word _round_over dup 88 + @ call end
noinline

# Resumes each ready task once.
[* | sched:ptr] -> [*]
word _sched_round
    0
    let sched i in
        begin
            sched __bits i sched @ __bit_take i!
            i 0 < if break end
            sched i sched_task
            let t in
                t @ TASK_READY == if
                    sched 8 + i !
                    t _async_resume
                    t @ TASK_READY == if
                        sched __bits i __bit_on
                    else
                        sched i __not_ready
                    end
                else
                    sched i __not_ready
                end
            end
            1 i+!
        again
        sched 88 + @ if sched _round_over end
    end
end

# Runs the current scheduler's tasks for ever: what goes on when a task that
# is the program's own code waits (taskgroup.sl).
[*] -> [*]
word _sched_loop
    sched_current
    dup 128 + 1 !
    # (the code that waits now has run since the round before)
    dup 88 + @ if dup _round_over end
    begin dup _sched_poll dup _sched_round again
end
noreturn

# Runs the tasks until all of them have finished.  (Run by a task, its own
# scheduler is the current one again after it.)
[* | sched:ptr] -> [* | sched:ptr]
word sched_run
    __async_sched_ptr
    let sched before in
        sched _async_set_sched_ptr
        sched 128 + 1 !
        while sched _sched_live do
            sched _sched_poll
            sched _sched_round
        end
        before if before _async_set_sched_ptr end
        sched
    end
end

# ── Waiting for another task ─────────────────────────────────

# Suspends the current task until another one calls task_wake for it: what
# queues and locks between tasks are made of.  Test what is waited for in a
# loop around it.
[*] -> [*]
word task_park
    current_task
    dup 144 + @ 96 + 1 !
    TASK_PARKED !
    yield
end

# Makes a parked task ready; one that is not parked stays as it is.
[* | task:ptr] -> [*]
word task_wake
    dup task_status TASK_PARKED == if dup _task_mark TASK_READY ! else drop end
end

# ── Waiting for file descriptors ─────────────────────────────

# Suspends the current task until poll() reports one of the events
# (POLLIN, POLLOUT) on fd.
[*, fd:Fd | events:int] -> [*]
word await_fd
    current_task
    dup 64 + rot !
    dup 56 + rot !
    TASK_WAITING !
    yield
end

# As await_fd, for a descriptor that has shown since then that it has no more: a read or a
# write gave -EAGAIN, or a read less than it asked for.  With many descriptors that saves a
# system call.  The number must have been given to async_fd_new when it was a new one, as
# async_accept does.
[*, fd:Fd | events:int] -> [*]
word await_drained __AWAIT_NEW bor await_fd end

# As await_readable, for a descriptor that other processes wait for too, a listening socket
# say: what comes wakes one of them, when their tasks run with async_epoll.  It is told of
# again and again until it is taken, so say await_shared_end before the task does anything
# else for long.
[* | fd:Fd] -> [*]
word await_shared POLLIN __AWAIT_SHARED bor await_fd end

[* | fd:Fd] -> [*]
word await_shared_end
    as int sched_current let fd sched in
        sched 0 == if ret end
        sched 136 + @ let e:__Epoll in
            e 1 u> and-if fd e.fds_n@ < end not if ret end
            e.fds@ fd 16 * + 8 + u32@ 2 == if
                e.fd@ 2 fd e.ev.addr syscall.epoll_ctl drop
                e.fds@ fd 16 * + 4 + 0 !
            end
        end
    end
end

# The tasks here are told by epoll from now on, also when there are few of them.
[*] -> [*]
word async_epoll sched_current dup if 168 + 1 ! else drop end end

# Tells that the number is a new descriptor's: what is known of an older one is no longer so.
[* | fd:Fd] -> [*]
word async_fd_new
    as int sched_current let fd sched in
        sched 0 == if ret end
        sched 136 + @ let e:__Epoll in
            e 1 u> and-if fd 0 >= fd e.fds_n@ < and end if e.fds@ fd 16 * + 8 + 0 ! end
        end
    end
end

# Suspends the current task until fd is readable (POLLIN).
[* | fd:Fd] -> [*]
word await_readable POLLIN await_fd end

# Suspends the current task until fd is writable (POLLOUT).
[* | fd:Fd] -> [*]
word await_writable POLLOUT await_fd end

# A timer descriptor that is readable once, ms milliseconds from now (1 or
# more).  async_test.sl puts one of its clock's in its place.
[* | ms:int] -> [*, fd:Fd | err:Err]
word _async_timer
    CLOCK_MONOTONIC 526336 syscall.timerfd_create checked ?ret
    let ms fd in
        # an itimerspec: no interval, then the first expiry
        tls TLS_SLEEP +
        dup 0 ! dup 8 + 0 !
        dup 16 + ms 1000 / ! dup 24 + ms 1000 % 1000000 * !
        fd 0 rot 0 syscall.timerfd_settime drop
        fd 0
    end
end

# Suspends the current task for ms milliseconds (the other tasks run
# meanwhile, and the scheduler sleeps when none can); 0 or less only yields.
[* | ms:int] -> [*]
word async_sleep_ms
    dup 0 <= if drop yield ret end
    _async_faked? not if
        # (at most 126 years)
        4000000000000 min 1000000 * __async_now + current_task let due t in
            t 144 + @ due t __sleeper_add
            t __TASK_ASLEEP !
            yield
            # (when task_set_status woke it)
            t _sleeper_gone
        end
        ret
    end
    _async_timer if drop yield ret end
    let fd in
        defer fd close ignore end
        fd await_readable
    end
end

# ── Non-blocking I/O for tasks ───────────────────────────────

# Makes reads, writes and accepts on fd return -EAGAIN instead of blocking.
[* | fd:Fd] -> [* | err:Err]
word set_nonblocking
    dup F_GETFL 0 syscall.fcntl checked ?ret
    O_NONBLOCK bor F_SETFL swap syscall.fcntl
end

# One read, waiting (and letting other tasks run) until data is there.
# 0 at the end of the input.
[*, fd:Fd, buf:ptr | len:int] -> [*, n:int | err:Err]
word async_read
    begin
        2 pick 2 pick 2 pick syscall.read
        dup EAGAIN neg == if
            drop 2 pick await_readable
        elif dup EINTR neg == if
            drop
        else
            nip nip nip checked break
        end
    again
end

# Writes all len bytes, waiting while fd cannot take more.
[*, fd:Fd, buf:ptr | len:int] -> [* | err:Err]
word async_write_all
    0
    while 2dup > do
        3 pick 3 pick 2 pick + 3 pick 3 pick - syscall.write
        dup EAGAIN neg == if
            drop 3 pick await_writable
        elif dup EINTR neg == if
            drop
        elif dup 0 < if
            fail-ret
        else
            +
        end
    end
    2drop 2drop 0
end

# Waits for a connection on a non-blocking listening socket; the new socket
# is non-blocking too.
[* | fd:Fd] -> [*, client_fd:Fd | err:Err]
word async_accept
    begin
        dup 0 0 O_NONBLOCK O_CLOEXEC bor syscall.accept4
        dup EAGAIN neg == if
            drop dup await_readable
        elif dup EINTR neg == if
            drop
        else
            nip dup async_fd_new checked break
        end
    again
end

# Connects a non-blocking socket to the address (net.sl's sockaddr_ip! and
# sockaddr_len), waiting without holding up the other tasks.
[*, fd:Fd, sa:ptr | sa_len:int] -> [* | err:Err]
word async_connect
    let fd sa n in
        fd sa n syscall.connect
        # (EINPROGRESS; a signal does not stop it either)
        dup -115 != over EINTR neg != and if ret end
        drop
        fd await_writable
        0 4 let err len in
            fd 1 4 &err &len syscall.getsockopt     # SOL_SOCKET, SO_ERROR
            dup 0 == if drop &err u32@ neg end
        end
    end
end
