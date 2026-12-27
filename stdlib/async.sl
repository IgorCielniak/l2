# Async — cooperative tasks with non-blocking I/O
#
# Lightweight cooperative multitasking built on context switching.  Each
# task has its own data stack, return stack and native (call) stack, so a
# task can `yield` from any depth: inside nested words, `for` loops and so
# on.  The scheduler resumes the ready tasks in turn; a task waiting for a
# file descriptor (await_readable / await_writable) is resumed once poll()
# reports it ready, and when every task is waiting the scheduler sleeps in
# poll() instead of spinning.  With many descriptors of which few are ready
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
# the slots of finished tasks are reused.  `with` locals live on the task's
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
# Task layout (376 bytes):
#   [task +  0]  status       0=ready, 1=running, 2=done, 3=waiting, 4=parked
#   [task +  8]  data_sp      saved data stack pointer (r12)
#   [task + 16]  ret_sp       saved native stack pointer (0 until it first runs)
#   [task + 24]  stack_base   base of the task's stack block
#   [task + 32]  stack_size   size of its data stack
#   [task + 40]  entry_fn     the word the task runs
#   [task + 48]  rstack_sp    saved return stack pointer (r13)
#   [task + 56]  wait_fd      fd waited for (status 3)
#   [task + 64]  wait_events  poll() events waited for
#   [task + 72]  native_top   top of its native stack
#   [task + 80]  frame        saved `with` frame pointer (rbp)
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
#
# Scheduler layout (168 bytes):
#   [sched +  0]  task_count    [sched +  8]  current_idx
#   [sched + 16]  tasks_ptr     [sched + 24]  main data sp
#   [sched + 32]  main native sp
#   [sched + 40]  max_tasks     [sched + 48]  main return stack sp
#   [sched + 56]  pollfds       [sched + 64]  task index of each pollfd, and
#                 after these a bit for each slot whose task may be ready (or
#                 waits, and epoll may not know), then one for each whose task
#                 may have finished, then one for each told to end
#   [sched + 72]  main `with` frame pointer (rbp)
#   [sched + 80]  no slot below this one is of a finished task
#   [sched + 88]  a word called with the scheduler after the round, or 0
#                 (taskgroup.sl's)
#   [sched + 96]  1 once a task was parked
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

import mem.sl
import linux.sl
import errno.sl
import gen.sl
import io.sl

# ── Constants ─────────────────────────────────────────────────

# Per-task stack sizes: data stack, return stack, native stack.
const ASYNC_STACK_SIZE 8192
const ASYNC_RSTACK_SIZE 4096
const ASYNC_NATIVE_STACK_SIZE 32768
# The three in one allocation per task, a page no access is allowed to
# before each (so going past a stack's end faults, not writes into the
# next): guard, data stack, guard, return stack, guard, native stack.
const ASYNC_GUARD_SIZE 4096
const ASYNC_BLOCK_SIZE 57344

#__async_guard [* | addr:ptr] -> [*]
# Makes the page at addr inaccessible (mprotect PROT_NONE).
word __async_guard ASYNC_GUARD_SIZE 0 syscall.mprotect drop end

# Task status values
const TASK_READY 0
const TASK_RUNNING 1
const TASK_DONE 2
const TASK_WAITING 3
const TASK_PARKED 4
# A task's record's size, and that of the part a new task has zeroed.
const TASK_SIZE 376
const __TASK_STATE 168
# A scheduler's.
const __SCHED_SIZE 168

# poll()'s events (POLLIN, POLLOUT) and fcntl's F_GETFL, F_SETFL are in
# linux.sl.

# ── Task accessors ────────────────────────────────────────────

#task_status [* | task:ptr] -> [* | status:int]
# The task's status: TASK_READY, TASK_RUNNING, TASK_DONE, TASK_WAITING or
# TASK_PARKED.
word task_status @ end

#task_set_status [*, task:ptr | status:int] -> [*]
# Sets the task's status (TASK_READY, TASK_RUNNING, TASK_DONE or
# TASK_WAITING).
word task_set_status
    2dup !
    over 144 + @ not if 2drop ret end
    # (its scheduler looks at it, or takes its slot)
    TASK_DONE == if __task_slot_free else _task_mark end
end

#task_data_sp [* | task:ptr] -> [* | sp:ptr]
# The task's saved data stack pointer.
word task_data_sp 8 + @ end

#task_set_data_sp [*, task:ptr | sp:ptr] -> [*]
# Sets the task's saved data stack pointer.
word task_set_data_sp swap 8 + swap ! end

#task_ret_sp [* | task:ptr] -> [* | ret:ptr]
# The saved native stack pointer; 0 until the task first runs.
word task_ret_sp 16 + @ end

#task_set_ret_sp [*, task:ptr | ret] -> [*]
# Sets the task's saved native stack pointer (see task_ret_sp).
word task_set_ret_sp swap 16 + swap ! end

#task_stack_base [* | task:ptr] -> [* | base:ptr]
# The base of the task's stack block, which holds its data, return and
# native stacks (ASYNC_BLOCK_SIZE bytes).
word task_stack_base 24 + @ end

#task_stack_size [* | task:ptr] -> [* | size:int]
# The size of the task's data stack in bytes (ASYNC_STACK_SIZE).
word task_stack_size 32 + @ end

#task_entry_fn [* | task:ptr] -> [* | fn_ptr:ptr]
# The address of the word the task runs.
word task_entry_fn 40 + @ end

# ── Scheduler accessors ──────────────────────────────────────

#sched_task_count [* | sched:ptr] -> [* | n:int]
# The number of task slots in use, finished tasks included (sched_add
# reuses their slots).
word sched_task_count @ end

#sched_current_idx [* | sched:ptr] -> [* | idx:int]
# The index of the task the scheduler is running, or ran last.
word sched_current_idx 8 + @ end

#sched_set_current_idx [*, sched:ptr | idx:int] -> [*]
# Sets the index of the task the scheduler is running.
word sched_set_current_idx swap 8 + swap ! end

#sched_tasks_ptr [* | sched:ptr] -> [* | ptr:ptr]
# The address of the array of task pointers (sched_max_tasks cells).
word sched_tasks_ptr 16 + @ end

#sched_main_sp [* | sched:ptr] -> [* | sp:ptr]
# The data stack pointer of the code that called sched_run, saved while a
# task runs.
word sched_main_sp 24 + @ end

#sched_main_ret [* | sched:ptr] -> [* | ret:ptr]
# The saved native stack pointer of the code that called sched_run.
word sched_main_ret 32 + @ end

#sched_max_tasks [* | sched:ptr] -> [* | max_tasks:int]
# The number of tasks the task array has room for; sched_add doubles it
# when it is full.
word sched_max_tasks 40 + @ end

#sched_task [*, sched:ptr | i:int] -> [* | task:ptr]
# Task i; i is not checked against sched_task_count.
word sched_task 8 * swap sched_tasks_ptr + @ end

# ── The running scheduler (one at a time) ────────────────────

# The scheduler sched_run is running is kept in the first cell of the
# thread's block (core.sl's tls), where the context switch code finds it:
# a thread runs a scheduler of its own.

#__async_sched_ptr [*] -> [* | ptr:ptr]
# The scheduler sched_run is running (the first cell of `tls`).
word __async_sched_ptr tls @ end

#_async_set_sched_ptr [* | sched:ptr] -> [*]
# Makes sched the scheduler that yield and the task words use.
word _async_set_sched_ptr tls swap ! end

#sched_current [*] -> [* | sched:ptr]
# The scheduler running the current task (to spawn more tasks from it).
word sched_current __async_sched_ptr end

#current_task [*] -> [* | task:ptr]
# The task the running scheduler is running now (call it from a task).
word current_task
    __async_sched_ptr
    dup 0 == if "async.sl: no scheduler runs this code (nor can a task that is freed wait)" die end
    dup sched_current_idx sched_task
end

# ── Task creation ─────────────────────────────────────────────

#_task_init [*, task:ptr, fn:WordAddr | base:ptr] -> [*]
# Fills in the zeroed record of a task that will run fn on the stacks at
# base.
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

#task_new [* | fn_ptr:WordAddr] -> [* | task:ptr]
# A ready task that will run the given word.
word task_new
    TASK_SIZE map_alloc ASYNC_BLOCK_SIZE map_alloc
    let fn task base in
        base __async_guard
        base ASYNC_GUARD_SIZE + ASYNC_STACK_SIZE + __async_guard
        base ASYNC_GUARD_SIZE 2 * + ASYNC_STACK_SIZE + ASYNC_RSTACK_SIZE + __async_guard
        task fn base _task_init
        task
    end
end
must-use

#task_push_arg [*, task:ptr | value] -> [*]
# Pushes a value onto a task's data stack before it starts.
word task_push_arg
    over task_data_sp 8 -
    dup >r swap !
    r> task_set_data_sp
end

# What gen.sl throws in what it ends (its own number, as in except.sl).
const __GEN_CLOSING -0x67656e636c6f7365

#__task_over [*] -> (does not return)
# Where the word of a task that is freed returns to, when it goes on to its
# end (a catch part of its took what a defer threw).
word __task_over __GEN_CLOSING _gen_unwind end
noreturn

#__task_close [* | task:ptr] -> [*, err | thrower]
# Ends what a suspended task has open: the error that left it (or
# __GEN_CLOSING) and throw's address, when it was thrown.  The task ends as
# a generator does: a record of one stands for it, its chains' ends linked
# to that one's.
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

#__bits [* | sched:ptr] -> [* | bits:ptr]
# The bit of each slot whose task may be ready.
inline word __bits let sched in sched 64 + @ sched 40 + @ 8 * + end end

#__done_bits [* | sched:ptr] -> [* | bits:ptr]
# The bit of each slot whose task may have finished.
inline word __done_bits let sched in sched __bits sched 40 + @ 64 / 1 + 8 * + end end

#__told_bits [* | sched:ptr] -> [* | bits:ptr]
# The bit of each slot whose task was told to end and has not begun to.
inline word __told_bits let sched in sched __bits sched 40 + @ 64 / 1 + 16 * + end end

#__idx_size [* | max_tasks:int] -> [* | bytes:int]
# The room for the pollfds' task indexes and the three kinds of bits.
word __idx_size dup 8 * swap 64 / 1 + 24 * + end

#__bit_on [*, bits:ptr | i:int] -> [*]
inline word __bit_on let bits i in bits i 6 shr 8 * + dup @ 1 i 63 band shl bor ! end end

#__task_slot_free [* | task:ptr] -> [*]
# A task of a scheduler has finished: its slot is another's.
word __task_slot_free
    dup 144 + @ swap 368 + @
    let sched i in
        sched __done_bits i __bit_on
        sched 80 + @ i > if sched 80 + i ! end
    end
end

#_task_mark [* | task:ptr] -> [*]
# The task may be ready: its scheduler looks at it in the next round (in
# this one, when its slot is still to come).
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

#_task_rouse [* | task:ptr] -> [*]
# Makes a task that waits, or is parked, ready before what it waits for.
word _task_rouse
    dup _task_mark
    TASK_READY !
end

#_async_faked? [*] -> [* | flag:flag]
# Whether async_test.sl's clock and order run the tasks (it has its own; not
# inline, here and below: with --debug and --check-rstack an inline word is
# expanded as it is where it is read, whatever is defined after that).
word _async_faked? 0 end

#_task_settled? [* | task:ptr] -> [* | flag:flag]
# Whether what a task waits for has been done for it already, so that it has to
# go on with the result before it can be cancelled.  Never here, where a task
# reads by itself once it can; async_uring.sl has its own.
word _task_settled? drop 0 end

#__task_end [* | task:ptr] -> [*, err | thrower]
# A task's stacks freed, after what it has open has ended (__task_close's
# results; __GEN_CLOSING 0 when nothing was).
word __task_end
    let task in
        task task_status TASK_RUNNING == if "task_free: the task is running" die end
        task 152 + @ if task _task_rouse end
        __GEN_CLOSING 0
        task task_status TASK_DONE != task 112 + @ task 88 + @ bor 0 != and if
            2drop task __task_close
        end
        task task_stack_base if task task_stack_base ASYNC_BLOCK_SIZE map_free end
        task 24 + 0 !
        task TASK_DONE task_set_status
    end
end

#__task_rethrow [*, err | thrower] -> [*]
# The error a task that was freed ended with, if any, thrown here.
word __task_rethrow
    over __GEN_CLOSING == if 2drop else call end
end

#task_free [* | task:ptr] -> [*]
# Frees a task and its stacks.  One that has not finished ends first: its
# open defers, finally parts and arena-scopes run (see the top of the
# file); an error of theirs that nothing in it catches is thrown when it is
# freed.  Of a task in a scheduler the record stays, done, until the
# scheduler uses its slot again or is freed.
word task_free
    dup 144 + @
    let task sched in
        task __task_end
        sched not if task TASK_SIZE map_free end
        __task_rethrow
    end
end

# ── Scheduler creation ───────────────────────────────────────

#sched_new [* | max_tasks:int] -> [* | sched:ptr]
# A scheduler with room for max_tasks tasks to begin with.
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

#_sched_unmap [* | sched:ptr] -> [*]
# The scheduler's own memory freed.
word _sched_unmap
    dup __ep_free
    dup sched_tasks_ptr over sched_max_tasks 8 * map_free
    dup 56 + @ over sched_max_tasks 1 + 8 * map_free
    dup 64 + @ over sched_max_tasks __idx_size map_free
    __SCHED_SIZE map_free
end

#sched_free [* | sched:ptr] -> [*]
# Frees the scheduler and all its tasks, as task_free does (the last of
# their errors is thrown once all is freed).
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
        sched sched_task_count for i in sched i sched_task TASK_SIZE map_free end
        sched_current sched == if 0 _async_set_sched_ptr end
        sched _sched_unmap
        # (except.sl's pages of try records, when the tasks needed any)
        tls TLS_EXC + 30872 + @ dup if call else drop end
        err thrower __task_rethrow
    end
end

#__sched_grow [* | sched:ptr] -> [* | sched:ptr]
# Doubles the room for tasks.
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
                    3 for k in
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

#__bit_next [*, bits:ptr, i:int | n:int] -> [* | j:int]
# The first bit from i on that is set, or n (or more).
:asm __bit_next [*, bits:ptr:rdi, i:int:rsi | n:int:rdx] -> [* | j:int:rax] {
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

#__bit_off [*, bits:ptr | i:int] -> [*]
inline word __bit_off let bits i in bits i 6 shr 8 * + dup @ 1 i 63 band shl -1 bxor band ! end end

#__sched_done_slot [* | sched:ptr] -> [* | i:int]
# The first slot of a finished task, or -1.  (No slot below the one at
# sched + 80 is.)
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

#sched_add [*, sched:ptr | task:ptr] -> [* | sched:ptr]
# Adds a task, in the slot of a finished one when there is one.
word sched_add
    over __sched_done_slot
    let sched task i in
        task 144 + sched !
        i 0 >= if
            sched i sched_task dup __task_end 2drop TASK_SIZE map_free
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

#_sched_task [*, sched:ptr | fn_ptr:WordAddr] -> [* | task:ptr]
# A new task in the scheduler that will run the given word: on the stacks
# and in the record of a finished one when there is one.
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

#sched_spawn [*, sched:ptr | fn_ptr:WordAddr] -> [* | sched:ptr]
# Spawns a task running the given word.
word sched_spawn
    over swap _sched_task drop
end

#sched_spawn_arg [*, sched:ptr, fn_ptr:WordAddr | arg] -> [* | sched:ptr]
# Spawns a task running the given word with `arg` on its data stack.
word sched_spawn_arg
    -rot over swap _sched_task
    rot task_push_arg
end

# ── Context switch ───────────────────────────────────────────

#_async_resume [* | task:ptr] -> [*]
# Scheduler side: saves the scheduler's stacks and runs the task until it
# yields or finishes.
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
    mov [rcx + 72], rbp         ; scheduler `with` frame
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

#yield [*] -> [*]  R: [*] -> [*]
# Task side: saves this task's stacks and returns to the scheduler, which
# resumes the other ready tasks before this one runs again.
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
} ;

# ── Scheduler loop ───────────────────────────────────────────

#_sched_any [*, sched:ptr | status:int] -> [* | bool:flag]
# 1 when some task has the given status.
word _sched_any
    0 let sched status i in
        while i sched sched_task_count < do
            sched i sched_task task_status status == if 1 ret end
            i 1 + i!
        end
        0
    end
end

#_sched_live [* | sched:ptr] -> [* | bool:flag]
# 1 while some task has not finished.
word _sched_live
    0 let sched i in
        while i sched sched_task_count < do
            sched i sched_task task_status TASK_DONE != if 1 ret end
            i 1 + i!
        end
        0
    end
end

#__bit_take [*, bits:ptr, i:int | n:int] -> [* | j:int]
# As __bit_next, and the bit is cleared; -1 when there is none.
:asm __bit_take [*, bits:ptr:rdi, i:int:rsi | n:int:rdx] -> [* | j:int:rax] {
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

#_task_told [* | task:ptr] -> [*]
# Notes a task that was told to end and cannot yet (taskgroup.sl's).
word _task_told dup 144 + @ __told_bits swap 368 + @ __bit_on end

#_sched_told [*, sched:ptr | i:int] -> [* | j:int]
# The first slot from i on of a task noted so, its note taken away; -1 without one.
word _sched_told over __told_bits swap rot sched_task_count __bit_take end

#__mark_all [* | sched:ptr] -> [*]
# Every task may be ready.
word __mark_all
    let sched in sched __bits sched sched_task_count 63 + 64 / 8 * 255 memset_bytes end
end

#_sched_ready? [* | sched:ptr] -> [* | flag:flag]
# 1 when a task can run.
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
                sched 136 + @ 1 u> if sched i __ep_ran end
            again
        end
    end
end

#__poll_all [*, sched:ptr | block:flag] -> [*, waiting:int | ready:int]
# Polls the fds of the waiting tasks and makes the ready ones runnable; with
# block it waits until there is one.
word __poll_all
    0 0
    let sched block n i in
        # Gather a pollfd (fd, events) for each waiting task.
        while i sched sched_task_count < do
            sched i sched_task
            let t in
                t task_status TASK_WAITING == if
                    n 8 * sched 56 + @ + t 56 + @ 0xffffffff band t 64 + @ 32 shl bor !
                    n 8 * sched 64 + @ + i !
                    n 1 + n!
                end
            end
            i 1 + i!
        end
        # (the last one the loop's)
        sched 160 + @ if
            n 8 * sched 56 + @ + sched 120 + @ 1 - POLLIN 32 shl bor !
            n 1 + n!
        end
        n 0 == if
            # (no task waits for a descriptor: one must be ready)
            sched 96 + @ block and if
                "async.sl: every task left waits for another one: none of them can go on" die
            end
            0 0 ret
        end
        sched 56 + @ n block if -1 else 0 end syscall.poll
        let got in
            got 0 > if
                n for j in
                    j 8 * sched 56 + @ + @ 48 shr 65535 band if
                        j 1 + n == sched 160 + @ 0 != and if
                            sched 152 + 1 !
                        else
                            sched j 8 * sched 64 + @ + @ sched_task
                            dup _task_mark TASK_READY !
                        end
                    end
                end
            end
            n got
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

struct __Epoll
    field fd i64
    field calls i64             # how often it was told of a descriptor (for the tests)
    field alive ptr             # a page whose first cell is 1, 0 in a child
    field fds ptr               # for each descriptor the first task that waits for
    field fds_n i64             # it (its slot + 1) and its registration's number, 4
                                # bytes each; how many
    field links ptr             # for each slot the next task that waits for the
    field links_n i64           # same (its slot + 1), and the descriptor + 1
    field last i64              # the last registration's number
    field odd i64               # the slot + 1 of a task epoll did not take
    field timer i64             # a timer in the epoll: all are to be looked at
    field ran flag              # it goes: a task has run since they were
    field waiting i64           # how many waited then
    field ev 32                 # for the calls
end

const __EP_EVENTS 128
const __EP_MANY 64              # fewer descriptors are left to poll()
# poll() looks at so many in the time of the call that epoll takes for a task
# that waits again.
const __EP_BUSY 20
const __EP_FDS_MAX 16777216

#__ep_free [* | sched:ptr] -> [*]
# Its epoll is no more; the scheduler is as one that never had it.
word __ep_free
    dup 136 + @ swap 136 + 0 !
    dup 1 u<= if drop ret end
    let e:__Epoll in
        # (in a child of fork the number may be another's by now)
        e.alive@ @ if e.fd@ syscall.close drop e.timer@ syscall.close drop end
        e.alive@ 4096 map_free
        e.fds@ e.fds_n@ 8 * map_free
        e.links@ e.links_n@ 8 * map_free
        e __Epoll.size __EP_EVENTS 12 * + map_free
    end
end

#__ep_new [* | sched:ptr] -> [* | ok:flag]
# An epoll for the scheduler; 0 (and none is tried again) when there is none.
word __ep_new
    O_CLOEXEC syscall.epoll_create1 CLOCK_MONOTONIC 526336 syscall.timerfd_create 4096 map_alloc
    let sched fd timer alive in
        sched 136 + 1 !
        fd timer bor 0 < if 1 else alive 4096 18 syscall.madvise end    # MADV_WIPEONFORK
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
            1024 e.fds_n! 8192 map_alloc e.fds!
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

#__grown [*, addr:ptr, n:int | more:int] -> [* | addr':ptr]
# The n cells moved to a room for more.
word __grown
    let a n more in
        more 8 * map_alloc
        dup a n 8 * memcpy 2drop
        a n 8 * map_free
    end
end

#__ep_unlink [*, e:__Epoll | i:int] -> [*]
# The task at i is in no descriptor's list any more.
word __ep_unlink
    let e:__Epoll i in
        e.links@ i 8 * +
        let l in
            l 4 + u32@ dup 0 == if drop ret end
            1 - 8 * e.fds@ +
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

#__ep_wants [*, sched:ptr, e:__Epoll, i:int | fd:int] -> [* | events:int]
# What the task at i waits for of the descriptor; 0 when it does not (it was
# woken, or freed, before).
word __ep_wants
    let sched e i fd in
        i sched sched_task_count >= if 0 ret end
        sched i sched_task
        let t in
            t task_status TASK_WAITING == t 56 + @ fd == and if t 64 + @ 0xffffffff band else 0 end
        end
    end
end

#__ep_set [*, e:__Epoll, fd:int | events:int] -> [* | res:int]
# Registers the descriptor for one of the events.
word __ep_set
    let e:__Epoll fd events in
        e.fds@ fd 8 * + 4 +
        e.calls.addr 1 +!
        let gen in
            e.ev.addr events 0x40000000 bor u32!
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

#__ep_wait [*, sched:ptr, e:__Epoll | i:int] -> [*]
# The task at i waits: its descriptor registered.
word __ep_wait
    2 pick over sched_task
    let sched e:__Epoll i t in
        t 56 + @ t 64 + @ 0xffffffff band
        let fd events in
            fd 0 < fd __EP_FDS_MAX >= or if i 1 + e.odd! ret end
            fd e.fds_n@ >= if
                e.fds_n@ begin 2 * dup fd > if break end again
                let n in e.fds@ e.fds_n@ n __grown e.fds! n e.fds_n! end
            end
            i e.links_n@ >= if
                e.links@ e.links_n@ sched sched_max_tasks __grown e.links! sched sched_max_tasks e.links_n!
            end
            e.links@ i 8 * + e.fds@ fd 8 * +
            let l head in
                l 4 + u32@ fd 1 + != if
                    e i __ep_unlink
                    l head u32@ u32!
                    l 4 + fd 1 + u32!
                    head i 1 + u32!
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
            e fd events __ep_set if i 1 + e.odd! end
        end
    end
end

#__ep_told [*, sched:ptr, e:__Epoll, fd:int | events:int] -> [*]
# The descriptor has the events: the tasks that wait for them are ready.
word __ep_told
    0
    let sched e:__Epoll fd events rest in
        e.fds@ fd 8 * + u32@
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
                        want if sched i sched_task dup _task_mark TASK_READY ! end
                    end
                end
            end
        end
        drop
        rest if e fd rest __ep_set drop end
    end
end

#__ep_all [*, sched:ptr | e:__Epoll] -> [*]
# Every task that waits is registered.
word __ep_all
    let sched e in
        sched sched_task_count for i in
            sched i sched_task task_status TASK_WAITING == if sched e i __ep_wait end
        end
    end
end

#__ep_later [* | e:__Epoll] -> [*]
# A task runs: all are to be looked at, the later the more there are.
word __ep_later
    let e:__Epoll in
        e.ran@ if ret end
        1 e.ran!
        e.ev.addr 0 ! e.ev.addr 8 + 0 ! e.ev.addr 16 + 0 !
        e.ev.addr 24 + 4000000 e.waiting@ 7812 * + 900000000 min !
        e.timer@ 0 e.ev.addr 0 syscall.timerfd_settime drop
    end
end

#__ep_ran [*, sched:ptr | i:int] -> [*]
# The task at i has run, or was changed by another one, and epoll is used: what
# it waits for registered.
word __ep_ran
    over 136 + @
    let sched i e:__Epoll in
        e __ep_later
        # (not one whose operation the kernel has: async_uring.sl)
        sched i sched_task dup task_status TASK_WAITING == swap 152 + @ 0 == and if sched e i __ep_wait end
    end
end

#__ep_look [*, sched:ptr, e:__Epoll | told:int] -> [*]
# All are looked at with poll(), without waiting; `told` waited until now.
word __ep_look
    let sched e:__Epoll told in
        sched 0 __poll_all drop told +
        let n in
            n e.waiting! 0 e.ran!
            n __EP_MANY 2 / < if sched __ep_free sched 144 + 0 ! end
        end
    end
end

#__ep_wrong? [*, sched:ptr, waiting:int | more:int] -> [* | flag:flag]
# Whether to go over to the other: this one has cost `more`, in this round, and in
# all more than it costs to go over (each task that waits is registered).
word __ep_wrong?
    let sched n more in
        sched 144 + @ more + 0 max
        let sum in
            sum n __EP_BUSY * > if sched 144 + 0 ! 1 else sched 144 + sum ! 0 end
        end
    end
end

#__ep_poll [*, sched:ptr | e:__Epoll] -> [*]
# _sched_poll with epoll.
word __ep_poll
    let sched e:__Epoll in
        # (which registers what waits and has changed)
        sched _sched_ready? if 0 else -1 end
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
        e __Epoll.size + 0 0
        let evs told due in
            begin
                e.fd@ evs __EP_EVENTS limit syscall.epoll_wait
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
                            elif v 4 + u32@ 8 * e.fds@ + 4 + u32@ == if
                                sched e v 4 + u32@ v u32@ __ep_told
                            end
                        end
                    end
                    told n + told!
                    n __EP_EVENTS < if break end
                    0 limit!
                end
            again
            sched e.waiting@ told __EP_BUSY * e.waiting@ - __ep_wrong? if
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

#__ep_better? [*, sched:ptr, waiting:int | ready:int] -> [*]
# After a poll(): when it has looked at too many for too few, epoll takes over.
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

#_sched_poll [* | sched:ptr] -> [*]
# Makes the waiting tasks whose fds are ready runnable.  Blocks when no task
# is ready to run.
word _sched_poll
    dup 136 + @
    let sched e:__Epoll in
        e 1 u> if
            e.alive@ @ 0 == if sched __ep_free 0 e! end
        end
        e 1 u> if sched e __ep_poll ret end
        sched dup sched _sched_ready? not __poll_all
        # (few descriptors, or no epoll: nothing to decide)
        over __EP_MANY < e 1 == or if 2drop drop else __ep_better? end
    end
end

#_sched_watch [*, sched:ptr | fd:Fd] -> [*]
# The descriptor of an event loop is waited for beside the tasks' from now on;
# -1: none is.
word _sched_watch
    let sched fd in
        sched 136 + @ 1 != if sched __ep_free end
        sched 120 + fd 1 + !
        sched 128 + 1 !
        sched 144 + 0 ! sched 152 + 0 ! sched 160 + 0 !
    end
end

#_round_over [* | sched:ptr] -> [*]
# Calls the word the scheduler has for the end of a round.
word _round_over dup 88 + @ call end
noinline

#_sched_round [* | sched:ptr] -> [*]
# Resumes each ready task once.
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
                    elif sched 136 + @ 1 u> if
                        sched i __ep_ran
                    end
                elif sched 136 + @ 1 u> if
                    sched i __ep_ran
                end
            end
            i 1 + i!
        again
        sched 88 + @ if sched _round_over end
    end
end

#_sched_loop [*] -> (does not return)
# Runs the current scheduler's tasks for ever: what goes on when a task that
# is the program's own code waits (taskgroup.sl).
word _sched_loop
    sched_current
    dup 128 + 1 !
    # (the code that waits now has run since the round before)
    dup 88 + @ if dup _round_over end
    begin dup _sched_poll dup _sched_round again
end
noreturn

#sched_run [* | sched:ptr] -> [* | sched:ptr]
# Runs the tasks until all of them have finished.  (Run by a task, its own
# scheduler is the current one again after it.)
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

#task_park [*] -> [*]
# Suspends the current task until another one calls task_wake for it: what
# queues and locks between tasks are made of.  Test what is waited for in a
# loop around it.
word task_park
    current_task
    dup 144 + @ 96 + 1 !
    TASK_PARKED !
    yield
end

#task_wake [* | task:ptr] -> [*]
# Makes a parked task ready; one that is not parked stays as it is.
word task_wake
    dup task_status TASK_PARKED == if dup _task_mark TASK_READY ! else drop end
end

# ── Waiting for file descriptors ─────────────────────────────

#await_fd [*, fd:Fd | events:int] -> [*]
# Suspends the current task until poll() reports one of the events
# (POLLIN, POLLOUT) on fd.
word await_fd
    current_task
    dup 64 + rot !
    dup 56 + rot !
    TASK_WAITING !
    yield
end

#await_readable [* | fd:Fd] -> [*]
# Suspends the current task until fd is readable (POLLIN).
word await_readable POLLIN await_fd end

#await_writable [* | fd:Fd] -> [*]
# Suspends the current task until fd is writable (POLLOUT).
word await_writable POLLOUT await_fd end

#_async_timer [* | ms:int] -> [* | fd:Fd] || [* | neg_errno:int]
# A timer descriptor that is readable once, ms milliseconds from now (1 or
# more).  async_test.sl puts one of its clock's in its place.
word _async_timer
    CLOCK_MONOTONIC 526336 syscall.timerfd_create
    dup 0 < if nip ret end
    let ms fd in
        # an itimerspec: no interval, then the first expiry
        tls TLS_SLEEP +
        dup 0 ! dup 8 + 0 !
        dup 16 + ms 1000 / ! dup 24 + ms 1000 % 1000000 * !
        fd 0 rot 0 syscall.timerfd_settime drop
        fd
    end
end

#async_sleep_ms [* | ms:int] -> [*]
# Suspends the current task for ms milliseconds (it waits on a timer
# descriptor, so the other tasks run meanwhile, and the scheduler sleeps
# when none can); 0 or less only yields.
word async_sleep_ms
    dup 0 <= if drop yield ret end
    _async_timer
    dup 0 < if drop yield ret end
    let fd in
        defer fd close ignore end
        fd await_readable
    end
end

# ── Non-blocking I/O for tasks ───────────────────────────────

#set_nonblocking [* | fd:Fd] -> [* | result:int]
# Makes reads, writes and accepts on fd return -EAGAIN instead of blocking.
word set_nonblocking
    dup F_GETFL 0 syscall.fcntl
    dup 0 < if nip else O_NONBLOCK bor F_SETFL swap syscall.fcntl end
end

#async_read [*, fd:Fd, buf:ptr | len:int] -> [* | n:int] || [* | neg_errno:int]
# One read, waiting (and letting other tasks run) until data is there.
# 0 at the end of the input.
word async_read
    begin
        2 pick 2 pick 2 pick syscall.read
        dup EAGAIN neg == if
            drop 2 pick await_readable
        elif dup EINTR neg == if
            drop
        else
            nip nip nip break
        end
    again
end

#async_write_all [*, fd:Fd, buf:ptr | len:int] -> [* | written:int] || [* | neg_errno:int]
# Writes all len bytes, waiting while fd cannot take more; an error is
# returned only when nothing was written.
word async_write_all
    0
    while 2dup > do
        3 pick 3 pick 2 pick + 3 pick 3 pick - syscall.write
        dup EAGAIN neg == if
            drop 3 pick await_writable
        elif dup EINTR neg == if
            drop
        elif dup 0 < if
            over 0 == if nip else drop end
            nip nip nip ret
        else
            +
        end
    end
    nip nip nip
end
must-use

#async_accept [* | fd:Fd] -> [* | client_fd:Fd] || [* | neg_errno:int]
# Waits for a connection on a non-blocking listening socket; the new socket
# is non-blocking too.
word async_accept
    begin
        dup 0 0 O_NONBLOCK O_CLOEXEC bor syscall.accept4
        dup EAGAIN neg == if
            drop dup await_readable
        elif dup EINTR neg == if
            drop
        else
            nip break
        end
    again
end
must-use

#async_connect [*, fd:Fd, sa:ptr | sa_len:int] -> [* | res:int]
# Connects a non-blocking socket to the address (net.sl's sockaddr_ip! and
# sockaddr_len), waiting without holding up the other tasks: 0, or a negative
# errno.
word async_connect
    let fd sa n in
        fd sa n syscall.connect
        # (EINPROGRESS; a signal does not stop it either)
        dup -115 != over EINTR neg != and if ret end
        drop
        fd await_writable
        0 4 with err len in
            fd 1 4 err len syscall.getsockopt       # SOL_SOCKET, SO_ERROR
            dup 0 == if drop err u32@ neg end
        end
    end
end
must-use
