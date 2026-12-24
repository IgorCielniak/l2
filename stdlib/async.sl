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
# Task layout (144 bytes):
#   [task +  0]  status       0=ready, 1=running, 2=done, 3=waiting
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
#
# Scheduler layout (80 bytes):
#   [sched +  0]  task_count    [sched +  8]  current_idx
#   [sched + 16]  tasks_ptr     [sched + 24]  main data sp
#   [sched + 32]  main native sp
#   [sched + 40]  max_tasks     [sched + 48]  main return stack sp
#   [sched + 56]  pollfds       [sched + 64]  task index of each pollfd
#   [sched + 72]  main `with` frame pointer (rbp)

import mem.sl
import linux.sl
import errno.sl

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

#__async_guard [* | addr] -> [*]
# Makes the page at addr inaccessible (mprotect PROT_NONE).
word __async_guard ASYNC_GUARD_SIZE 0 syscall.mprotect drop end

# Task status values
const TASK_READY 0
const TASK_RUNNING 1
const TASK_DONE 2
const TASK_WAITING 3
# A task's record's size.
const TASK_SIZE 144

# poll()'s events (POLLIN, POLLOUT) and fcntl's F_GETFL, F_SETFL are in
# linux.sl.

# ── Task accessors ────────────────────────────────────────────

#task_status [* | task] -> [* | status]
# The task's status: TASK_READY, TASK_RUNNING, TASK_DONE or TASK_WAITING.
word task_status @ end

#task_set_status [*, task | status] -> [*]
# Sets the task's status (TASK_READY, TASK_RUNNING, TASK_DONE or
# TASK_WAITING).
word task_set_status ! end

#task_data_sp [* | task] -> [* | sp]
# The task's saved data stack pointer.
word task_data_sp 8 + @ end

#task_set_data_sp [*, task | sp] -> [*]
# Sets the task's saved data stack pointer.
word task_set_data_sp swap 8 + swap ! end

#task_ret_sp [* | task] -> [* | ret]
# The saved native stack pointer; 0 until the task first runs.
word task_ret_sp 16 + @ end

#task_set_ret_sp [*, task | ret] -> [*]
# Sets the task's saved native stack pointer (see task_ret_sp).
word task_set_ret_sp swap 16 + swap ! end

#task_stack_base [* | task] -> [* | base]
# The base of the task's stack block, which holds its data, return and
# native stacks (ASYNC_BLOCK_SIZE bytes).
word task_stack_base 24 + @ end

#task_stack_size [* | task] -> [* | size]
# The size of the task's data stack in bytes (ASYNC_STACK_SIZE).
word task_stack_size 32 + @ end

#task_entry_fn [* | task] -> [* | fn_ptr]
# The address of the word the task runs.
word task_entry_fn 40 + @ end

# ── Scheduler accessors ──────────────────────────────────────

#sched_task_count [* | sched] -> [* | n]
# The number of task slots in use, finished tasks included (sched_add
# reuses their slots).
word sched_task_count @ end

#sched_current_idx [* | sched] -> [* | idx]
# The index of the task the scheduler is running, or ran last.
word sched_current_idx 8 + @ end

#sched_set_current_idx [*, sched | idx] -> [*]
# Sets the index of the task the scheduler is running.
word sched_set_current_idx swap 8 + swap ! end

#sched_tasks_ptr [* | sched] -> [* | ptr]
# The address of the array of task pointers (sched_max_tasks cells).
word sched_tasks_ptr 16 + @ end

#sched_main_sp [* | sched] -> [* | sp]
# The data stack pointer of the code that called sched_run, saved while a
# task runs.
word sched_main_sp 24 + @ end

#sched_main_ret [* | sched] -> [* | ret]
# The saved native stack pointer of the code that called sched_run.
word sched_main_ret 32 + @ end

#sched_max_tasks [* | sched] -> [* | max_tasks]
# The number of tasks the task array has room for; sched_add doubles it
# when it is full.
word sched_max_tasks 40 + @ end

#sched_task [*, sched | i] -> [* | task]
# Task i; i is not checked against sched_task_count.
word sched_task 8 * swap sched_tasks_ptr + @ end

# ── The running scheduler (one at a time) ────────────────────

# The scheduler sched_run is running is kept in the first cell of the
# thread's block (core.sl's tls), where the context switch code finds it:
# a thread runs a scheduler of its own.

#__async_sched_ptr [*] -> [* | ptr]
# The scheduler sched_run is running (the first cell of `tls`).
word __async_sched_ptr tls @ end

#_async_set_sched_ptr [* | sched] -> [*]
# Makes sched the scheduler that yield and the task words use.
word _async_set_sched_ptr tls swap ! end

#sched_current [*] -> [* | sched]
# The scheduler running the current task (to spawn more tasks from it).
word sched_current __async_sched_ptr end

#current_task [*] -> [* | task]
# The task the running scheduler is running now (call it from a task).
word current_task
    __async_sched_ptr dup sched_current_idx sched_task
end

# ── Task creation ─────────────────────────────────────────────

#task_new [* | fn_ptr] -> [* | task]
# A ready task that will run the given word.
word task_new
    TASK_SIZE map_alloc ASYNC_BLOCK_SIZE map_alloc
    with fn task base in
        base @ __async_guard
        base @ ASYNC_GUARD_SIZE + ASYNC_STACK_SIZE + __async_guard
        base @ ASYNC_GUARD_SIZE 2 * + ASYNC_STACK_SIZE + ASYNC_RSTACK_SIZE + __async_guard
        task @ 24 + base @ !
        task @ 32 + ASYNC_STACK_SIZE !
        task @ 40 + fn @ !
        # (64 bytes kept free above the stack: -O3 code may read a cell or
        # two past an empty one)
        task @ 8 + base @ ASYNC_GUARD_SIZE + ASYNC_STACK_SIZE + 64 - !
        task @ 96 + base @ ASYNC_GUARD_SIZE + !
        task @ 104 + task @ 8 + @ !
        task @ 48 + base @ ASYNC_GUARD_SIZE 2 * + ASYNC_STACK_SIZE + ASYNC_RSTACK_SIZE + !
        task @ 72 + base @ ASYNC_BLOCK_SIZE + !
        task @
    end
end
must-use

#task_push_arg [*, task | value] -> [*]
# Pushes a value onto a task's data stack before it starts.
word task_push_arg
    over task_data_sp 8 -
    dup >r swap !
    r> task_set_data_sp
end

#task_free [* | task] -> [*]
# Frees a task and its stacks: one that has finished or has not run yet.
# (sched_run returns only when each task has finished, so there is no other
# after it.  One freed in between, when it waits or has yielded, does not
# run its defers.)
word task_free
    dup task_stack_base ASYNC_BLOCK_SIZE map_free
    TASK_SIZE map_free
end

# ── Scheduler creation ───────────────────────────────────────

#sched_new [* | max_tasks] -> [* | sched]
# A scheduler with room for max_tasks tasks to begin with.
word sched_new
    1 max
    80 map_alloc
    let cap sched in
        sched 40 + cap !
        sched 16 + cap 8 * map_alloc !
        sched 56 + cap 8 * map_alloc !
        sched 64 + cap 8 * map_alloc !
        sched
    end
end
must-use

#sched_free [* | sched] -> [*]
# Frees the scheduler and all its tasks.
word sched_free
    dup sched_task_count
    0
    while 2dup > do
        2 pick over sched_task task_free
        1 +
    end
    2drop
    dup sched_tasks_ptr over sched_max_tasks 8 * map_free
    dup 56 + @ over sched_max_tasks 8 * map_free
    dup 64 + @ over sched_max_tasks 8 * map_free
    80 map_free
end

#__sched_grow [* | sched] -> [* | sched]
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

#sched_add [*, sched | task] -> [* | sched]
# Adds a task, in the slot of a finished one when there is one.
word sched_add
    let sched task in
        -1
        0 while dup sched sched_task_count < do
            sched over sched_task task_status TASK_DONE == if
                nip sched sched_task_count        # found = i; ends the loop
            else
                1 +
            end
        end
        drop
        dup 0 >= if
            sched over sched_task task_free
            8 * sched sched_tasks_ptr + task !
        else
            drop
            sched dup sched_task_count swap sched_max_tasks >= if
                sched __sched_grow drop
            end
            sched sched_tasks_ptr sched sched_task_count 8 * + task !
            sched dup @ 1 + !
        end
        sched
    end
end

#sched_spawn [*, sched | fn_ptr] -> [* | sched]
# Spawns a task running the given word.
word sched_spawn
    task_new sched_add
end

#sched_spawn_arg [*, sched, fn_ptr | arg] -> [* | sched]
# Spawns a task running the given word with `arg` on its data stack.
word sched_spawn_arg
    swap task_new
    dup rot task_push_arg
    sched_add
end

# ── Context switch ───────────────────────────────────────────

#__async_resume [* | task] -> [*]
# Scheduler side: saves the scheduler's stacks and runs the task until it
# yields or finishes.
:asm __async_resume {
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
    ret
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
    ret                         ; out of __async_resume, into the scheduler
} ;

# ── Scheduler loop ───────────────────────────────────────────

#_sched_any [*, sched | status] -> [* | bool]
# 1 when some task has the given status.
word _sched_any
    let sched status in
        0
        0 while dup sched sched_task_count < do
            sched over sched_task task_status status == if
                nip 1 swap
            end
            1 +
        end
        drop
    end
end

#_sched_live [* | sched] -> [* | bool]
# 1 while some task has not finished.
word _sched_live
    dup TASK_READY _sched_any
    over TASK_WAITING _sched_any or
    swap TASK_RUNNING _sched_any or
end

#__sched_poll [* | sched] -> [*]
# Polls the fds of the waiting tasks and makes the ready ones runnable.
# Blocks when no task is ready to run.
word __sched_poll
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
        end
    end
end

#_sched_round [* | sched] -> [*]
# Resumes each ready task once.
word _sched_round
    0
    while 2dup swap sched_task_count < do
        2dup sched_task dup task_status TASK_READY == if
            >r 2dup sched_set_current_idx r> __async_resume
        else
            drop
        end
        1 +
    end
    2drop
end

#sched_run [* | sched] -> [* | sched]
# Runs the tasks until all of them have finished.
word sched_run
    dup _async_set_sched_ptr
    while dup _sched_live do
        dup __sched_poll
        dup _sched_round
    end
end

# ── Waiting for file descriptors ─────────────────────────────

#await_fd [*, fd | events] -> [*]
# Suspends the current task until poll() reports one of the events
# (POLLIN, POLLOUT) on fd.
word await_fd
    current_task
    dup 64 + rot !
    dup 56 + rot !
    TASK_WAITING !
    yield
end

#await_readable [* | fd] -> [*]
# Suspends the current task until fd is readable (POLLIN).
word await_readable POLLIN await_fd end

#await_writable [* | fd] -> [*]
# Suspends the current task until fd is writable (POLLOUT).
word await_writable POLLOUT await_fd end

#async_sleep_ms [* | ms] -> [*]
# Suspends the current task for ms milliseconds (it waits on a timer
# descriptor, so the other tasks run meanwhile, and the scheduler sleeps
# when none can); 0 or less only yields.
word async_sleep_ms
    dup 0 <= if drop yield ret end
    CLOCK_MONOTONIC 526336 syscall.timerfd_create
    dup 0 < if drop drop yield ret end
    let ms fd in
        # an itimerspec: no interval, then the first expiry
        tls TLS_SLEEP +
        dup 0 ! dup 8 + 0 !
        dup 16 + ms 1000 / ! dup 24 + ms 1000 % 1000000 * !
        fd 0 rot 0 syscall.timerfd_settime drop
        fd await_readable
        fd syscall.close drop
    end
end

# ── Non-blocking I/O for tasks ───────────────────────────────

#set_nonblocking [* | fd] -> [* | result]
# Makes reads, writes and accepts on fd return -EAGAIN instead of blocking.
word set_nonblocking
    dup F_GETFL 0 syscall.fcntl
    dup 0 < if nip else O_NONBLOCK bor F_SETFL swap syscall.fcntl end
end

#async_read [*, fd, buf | len] -> [* | n] || [* | neg_errno]
# One read, waiting (and letting other tasks run) until data is there.
# 0 at the end of the input.
word async_read
    while 1 do
        2 pick 2 pick 2 pick syscall.read
        dup EAGAIN neg == if
            drop 2 pick await_readable
        elif dup EINTR neg == if
            drop
        else
            nip nip nip break
        end
    end
end

#async_write_all [*, fd, buf | len] -> [* | written] || [* | neg_errno]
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

#async_accept [* | fd] -> [* | client_fd] || [* | neg_errno]
# Waits for a connection on a non-blocking listening socket; the new socket
# is non-blocking too.
word async_accept
    while 1 do
        dup 0 0 O_NONBLOCK O_CLOEXEC bor syscall.accept4
        dup EAGAIN neg == if
            drop dup await_readable
        elif dup EINTR neg == if
            drop
        else
            nip break
        end
    end
end
must-use
