# Async — cooperative tasks with non-blocking I/O
#
# Lightweight cooperative multitasking built on context switching.  Each
# task has its own data stack, return stack and native (call) stack, so a
# task can `yield` from any depth: inside nested words, `for` loops and so
# on.  The scheduler resumes the ready tasks in turn; a task waiting for a
# file descriptor (await_readable / await_writable) is resumed once poll()
# reports it ready, and when every task is waiting the scheduler sleeps in
# poll() instead of spinning.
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
# Task layout (360 bytes):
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
#   [task + 152] what ev_sched_run (evloop.sl) wakes it by while it waits
#   [task + 160] taskgroup.sl's (its __Member), 0 while the task has no part
#                in a group
#
# Scheduler layout (120 bytes):
#   [sched +  0]  task_count    [sched +  8]  current_idx
#   [sched + 16]  tasks_ptr     [sched + 24]  main data sp
#   [sched + 32]  main native sp
#   [sched + 40]  max_tasks     [sched + 48]  main return stack sp
#   [sched + 56]  pollfds       [sched + 64]  task index of each pollfd
#   [sched + 72]  main `with` frame pointer (rbp)
#   [sched + 80]  no slot below this one is of a finished task
#   [sched + 88]  a word called with the scheduler after the round, or 0
#                 (taskgroup.sl's)
#   [sched + 96]  1 once a task was parked
#   [sched + 104] ev_sched_run's: the word that ends a task's wait in the loop
#   [sched + 112] async_uring.sl's: its ring, 0 before, 1 when it has none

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
const TASK_SIZE 360
const __TASK_STATE 168
# A scheduler's.
const __SCHED_SIZE 120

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
    # (its scheduler looks for finished tasks from the first slot on again)
    TASK_DONE == if 144 + @ dup if 80 + 0 ! else drop end else drop end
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
        task 72 + base ASYNC_BLOCK_SIZE + !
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

#__loop_wait_over [* | task:ptr] -> [*]
# Ends the task's wait in the event loop.  (Words of their own for the calls
# through a pointer: what holds one is compiled with its stack in memory.)
word __loop_wait_over dup 144 + @ 104 + @ call end
noinline

#_task_rouse [* | task:ptr] -> [*]
# Makes a task that waits, or is parked, ready before what it waits for.
word _task_rouse
    dup 152 + @ if dup __loop_wait_over end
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
        sched 56 + cap 8 * map_alloc !
        sched 64 + cap 8 * map_alloc !
        sched
    end
end
must-use

#_sched_unmap [* | sched:ptr] -> [*]
# The scheduler's own memory freed.
word _sched_unmap
    dup sched_tasks_ptr over sched_max_tasks 8 * map_free
    dup 56 + @ over sched_max_tasks 8 * map_free
    dup 64 + @ over sched_max_tasks 8 * map_free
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
            sched 56 + @ old_cap 8 * map_free
            sched 64 + @ old_cap 8 * map_free
            sched 56 + old_cap 16 * map_alloc !
            sched 64 + old_cap 16 * map_alloc !
            sched 40 + old_cap 2 * !
        end
        sched
    end
end

#__sched_done_slot [* | sched:ptr] -> [* | i:int]
# The first slot of a finished task, or -1.  (No slot below the one at
# sched + 80 is: spawning many tasks looks at each slot once.)
word __sched_done_slot
    dup 80 + @
    let sched i in
        while i sched sched_task_count < do
            sched i sched_task task_status TASK_DONE == if sched 80 + i ! i ret end
            i 1 + i!
        end
        sched 80 + i !
        -1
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
            sched sched_tasks_ptr sched sched_task_count 8 * + task !
            sched 1 +!
        end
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

#_sched_poll [* | sched:ptr] -> [*]
# Polls the fds of the waiting tasks and makes the ready ones runnable.
# Blocks when no task is ready to run.
word _sched_poll
    let sched in
        # Gather a pollfd (fd, events) for each waiting task.
        0
        0 while dup sched sched_task_count < do
            sched over sched_task
            dup task_status TASK_WAITING == if
                dup 56 + @ swap 64 + @ 32 shl bor
                2 pick 8 * sched 56 + @ + swap !
                over 8 * sched 64 + @ + over !
                swap 1 + swap
            else
                drop
            end
            1 +
        end
        drop
        dup 0 > if
            let n in
                sched TASK_READY _sched_any if 0 else -1 end
                sched 56 + @ n rot syscall.poll drop
                0 while dup n < do
                    dup 8 * sched 56 + @ + @ 48 shr 65535 band
                    0 != if
                        sched over 8 * sched 64 + @ + @ sched_task
                        TASK_READY !
                    end
                    1 +
                end
                drop
            end
        else
            drop
            # (no task waits for a descriptor: one must be ready)
            sched 96 + @ if
                sched TASK_READY _sched_any not if
                    "async.sl: every task left waits for another one: none of them can go on" die
                end
            end
        end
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
        while i sched sched_task_count < do
            sched i sched_task
            dup task_status TASK_READY == if
                sched i sched_set_current_idx _async_resume
            else
                drop
            end
            i 1 + i!
        end
        sched 88 + @ if sched _round_over end
    end
end

#_sched_loop [*] -> (does not return)
# Runs the current scheduler's tasks for ever: what goes on when a task that
# is the program's own code waits (taskgroup.sl).
word _sched_loop
    sched_current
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
    dup task_status TASK_PARKED == if TASK_READY ! else drop end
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
