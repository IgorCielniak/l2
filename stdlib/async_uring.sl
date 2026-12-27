# async_uring - async.sl's tasks on io_uring: the kernel reads, writes and waits
# for them, and files no longer hold them up
#
#   import async_uring.sl
#
# That line is all a program needs.  async_read, async_write_all, async_accept,
# async_connect, await_fd, async_sleep_ms, sched_run, task-group and evloop.sl's
# ev_sched_run are used as before and do the same.  Where the kernel does not
# allow io_uring (one before 5.11, a container's seccomp filter,
# /proc/sys/kernel/io_uring_disabled) they are async.sl's, silently;
# async_uring? and async_uring_error tell which it is.  A program that does not
# import this file has none of it.
#
# What it brings: a task hands its read to the kernel and is resumed with the
# bytes, so one system call serves all the tasks that ran in a round, and a
# connection that is idle costs nothing.  It pays from some connections on:
# docs/reference/stdlib.md has the numbers.
#
# Files.  A read of a file is never "not ready" for poll or epoll: it holds up
# all tasks until the disk has answered.  With a ring only the task that reads
# waits:
#
#   async_open         [*, path, path_len, flags | mode] -> [* | fd]
#   async_read_at      [*, fd, buf, len | offset] -> [* | n]
#   async_write_at     [*, fd, buf, len | offset] -> [* | n]
#   async_fsync        [* | fd] -> [* | res]
#   async_stat         [*, path, path_len | st] -> [* | res]
#   async_file_read    [*, path | path_len] -> [*, addr, len | ok]
#   async_file_write   [*, path, path_len, data | data_len] -> [* | res]
#
# Without a ring, and outside a task, they do the same as ordinary calls (all
# wait).  async_read and async_write_all of a file go by its current place.
#
# Cancelling a task (task_group_cancel, a time limit, task_free) takes its
# operation back from the kernel and waits until that is certain: a buffer can be
# freed by the task's defers.  An operation that was already done is not undone:
# the task goes on with what it read, and ends where it next waits.  (Freed by
# task_free or sched_free it cannot go on: what it read is gone, a connection it
# accepted is closed.)  A read of a disk cannot be broken off, and the wait for
# it holds up the others.
#
# close ends the operations the scheduler's tasks have on the descriptor: they
# give -EBADF.  (syscall.close does not: the kernel would keep the connection
# open.)
#
# Threads: each scheduler has a ring of its own.  fork: the child has no ring; its
# tasks go on with async.sl's words, and ask again for what they waited for.
#
# With async_test.sl's test-async the tasks run on its clock, without a ring.

import stdlib.sl
import linux.sl
import errno.sl
import async.sl
import evloop.sl
import uring.sl
import fs.sl
import on_failure.sl
import strbuf.sl
import hma.sl

#__replace [*] -> [*]
# Gives the words this file has its own of another name, _au_plain_NAME.
word __replace
    list-new
    "_sched_poll" list-append "_sched_round" list-append "_sched_unmap" list-append
    "_sched_task" list-append "sched_add" list-append "task_wake" list-append
    "task_set_status" list-append "_task_rouse" list-append "_task_settled?" list-append
    "await_fd" list-append "async_sleep_ms" list-append "async_read" list-append
    "async_write_all" list-append "async_accept" list-append "async_connect" list-append
    "ev_sched_run" list-append "close" list-append "hshutdown" list-append
    let names in
        names list-length for i in
            names i list-get dup "_au_plain_" swap string-append ct-definition-rename-by-name drop
        end
    end
end
compile-only
compile-time __replace

# ---------------------------------------------------------------------------
#  A scheduler's ring
# ---------------------------------------------------------------------------

# What a task's record holds of its operation:
#   [task +  56]  while the kernel has it: its number in the ring's queue;
#                 then its result
#   [task +  64]  the operation (IORING_OP_), and 256 * its descriptor
#   [task + 152]  0 none, 1 the kernel has it, 2 done and the task has not run since
const __AU_OUT 1
const __AU_DONE 2

const __AU_ENTRIES 256
const __AU_FDS 65536            # descriptors told apart (others share a place)
const __AU_LIST 1024

struct __Ring
    field ring ptr              # a Uring
    field out i64               # how many operations the kernel has
    field fd Fd                 # its descriptor (a child of fork finds ring empty)
    field sched ptr
    field fds ptr               # for each descriptor 4 bytes: what it is (0 not
                                # known, 1 a socket, 2 none), and 4 * its operations
    field ready ptr             # slots of the tasks whose operation is done
    field ready_n i64
    field all flag              # other tasks may be ready too: all are looked at
    field times ptr             # a time for each entry of the queue
    field loop i64              # ev_sched_run's loop: 1 polled by the ring, 2 it has
                                # events, 0 neither
end

# The data of an operation is its task's slot + 2; that of the others:
const __AU_NOBODY 1             # cancelling, an entry taken back
const __AU_LOOP 0               # the poll of ev_sched_run's loop

global __au_off                 # async_uring_off
global __au_spare               # a ring of the main thread's, kept for its next scheduler

#__au_error [*] -> [* | cell:ptr]
# Why the thread's last ring could not be had.
word __au_error tls 49464 + end

#__au_main_thread? [*] -> [* | flag:flag]
word __au_main_thread? syscall.getpid syscall.gettid == end

#__au_ring_free [* | r:__Ring] -> [*]
word __au_ring_free
    let r:__Ring in
        r.ring@ uring_free
        r.times@ __AU_ENTRIES 16 * map_free
        r.ready@ __AU_LIST 8 * map_free
        r.fds@ __AU_FDS 4 * map_free
        r __Ring.size map_free
    end
end

#__au_ring_new [*] -> [* | r:__Ring] || [* | none:int]
# A ring for a scheduler, or 0.
word __au_ring_new
    # (the main thread's alone: no other looks at it)
    __au_main_thread? if
        __au_spare @ 0 __au_spare!
        let r:__Ring in
            r if
                r.ring@ uring_live? if r ret end
                r __au_ring_free
            end
        end
    end
    __AU_ENTRIES uring_new
    dup 0 < if __au_error swap ! 0 ret end
    __au_error 0 !
    __Ring.size map_alloc
    let ring r:__Ring in
        ring r.ring!
        ring Uring.fd@ r.fd!
        __AU_FDS 4 * map_alloc r.fds!
        __AU_LIST 8 * map_alloc r.ready!
        __AU_ENTRIES 16 * map_alloc r.times!
        r
    end
end

#__au_ring_over [* | r:__Ring] -> [*]
# A scheduler is done with its ring.
word __au_ring_over
    let r:__Ring in
        # (making one takes longer than a small task-group)
        r.out@ 0 == __au_main_thread? and if
            __au_spare @ 0 == r.ring@ uring_live? and if
                0 r.ready_n!
                # (MADV_DONTNEED: all zeros again)
                r.fds@ __AU_FDS 4 * 4 syscall.madvise drop
                r __au_spare!
                ret
            end
        end
        r __au_ring_free
    end
end

#hshutdown [*] -> [*]
# hma.sl's: gives the heap's memory back, and the ring kept for later.
word hshutdown
    __au_spare @ dup if __au_ring_free 0 __au_spare! else drop end
    _au_plain_hshutdown
end

#__au_lost [*, sched:ptr | r:__Ring] -> [*]
# In a child of fork: the operations are the parent's.  The tasks ask again.
word __au_lost
    let sched r:__Ring in
        sched 112 + 1 !
        sched 128 + 1 !
        sched sched_task_count for i in
            sched i sched_task
            let t in
                t 152 + @ __AU_OUT == if
                    t 56 + EINTR neg !
                    t 152 + 0 !
                    t TASK_READY !
                end
            end
        end
        # (the rest stays: a round that is under way still looks at it)
        r.fd@ _au_plain_close ignore
    end
end

#__au_of [* | sched:ptr] -> [* | r:__Ring] || [* | none:int]
# The scheduler's ring, or 0.
word __au_of
    dup 112 + @
    let sched r:__Ring in
        r 1 u<= if 0 ret end
        r.ring@ uring_live? if r ret end
        sched r __au_lost
        0
    end
end

#__au_here [*] -> [* | r:__Ring] || [* | none:int]
# The ring of the task that runs this code; 0 without one, and outside a task.
word __au_here
    sched_current dup 0 == if ret end
    dup 112 + @ 1 == if drop 0 ret end
    dup sched_task_count 0 == if drop 0 ret end
    dup dup sched_current_idx sched_task task_status TASK_RUNNING != if drop 0 ret end
    dup 112 + @ 0 == if _async_faked? not if dup __au_begin end end
    __au_of
end

#__au_all [* | task:ptr] -> [*]
# The task may be ready by other means than its operation.
word __au_all
    144 + @ dup if __au_of dup if let r:__Ring in 1 r.all! end else drop end else drop end
end

#__au_sqe [* | r:__Ring] -> [* | sqe:ptr]
# An empty entry.
word __au_sqe
    let r:__Ring in
        begin
            r.ring@ uring_sqe dup if ret end drop
            # (the kernel takes no more before its completions are taken)
            r.ring@ 0 0 uring_wait drop
            r __au_reap
        again
    end
end

#__au_place [*, r:__Ring | fd:Fd] -> [* | place:ptr]
# The descriptor's 4 bytes in fds.
word __au_place as int __AU_FDS 1 - band 4 * swap __Ring.fds@ + end

#__au_count [*, r:__Ring, task:ptr | n:int] -> [*]
# n more operations on the descriptor of the task's (a time has none).
word __au_count
    let r:__Ring t n in
        t 64 + @ 8 sar let fd in
        fd 0 < if ret end
        r fd __au_place dup u32@ n 4 * + u32!
        end
    end
end

#__au_start [*, sched:ptr, i:int, r:__Ring, op:int, fd:any, addr:any, len:int, offset:any | flags:int] -> [*]
# Gives the kernel an operation of the task in slot i, which waits for it.
word __au_start
    let sched i r:__Ring op fd addr len offset flags in
        r __au_sqe
        let e in
            e op fd addr len offset uring_op!
            e flags uring_op_flags!
            e i 2 + uring_data!
        end
        sched i sched_task
        let t in
            t 56 + r.ring@ Uring.tail@ 1 - !
            t 64 + fd 256 * op + !
            t 152 + __AU_OUT !
            t TASK_WAITING !
        end
        r sched i sched_task 1 __au_count
        r.out@ 1 + r.out!
    end
end

#__au_op [*, r:__Ring, op:int, fd:any, addr:any, len:int, offset:any | flags:int] -> [* | res]
# Has the kernel do an operation for the current task: its result.
word __au_op
    let r op fd addr len offset flags in
        sched_current dup sched_current_idx
        let sched i in
            sched i r op fd addr len offset flags __au_start
            yield
            sched i sched_task
            let t in t 152 + 0 ! t 56 + @ end
        end
    end
end

#__au_reap [* | r:__Ring] -> [*]
# Takes the completions that are there: their tasks are ready.
word __au_reap
    dup __Ring.sched@
    let r:__Ring sched in
        begin
            r.ring@ uring_cqe dup 0 == if drop ret end
            dup uring_data swap uring_res r.ring@ uring_seen
            let i res in
                i __AU_LOOP == if
                    res ECANCELED neg == if 0 else 2 end r.loop!
                elif i __AU_NOBODY != if
                    sched i 2 - sched_task
                    let t in
                        r t -1 __au_count
                        t 56 + res !
                        t 152 + __AU_DONE !
                        t TASK_READY !
                    end
                    r.out@ 1 - r.out!
                    r.ready_n@ __AU_LIST < if
                        r.ready@ r.ready_n@ 8 * + i 2 - !
                        r.ready_n@ 1 + r.ready_n!
                    else
                        1 r.all!
                    end
                end
            end
        again
    end
end

#__au_take_back [*, r:__Ring, sched:ptr | i:int] -> [*]
# Cancels the operation of the task in slot i and waits until the kernel is
# done with it.
word __au_take_back
    let r:__Ring sched i in
        sched i sched_task
        let t in
            t 56 + @ r.ring@ Uring.sent@ >= if
                # (the kernel has not seen it yet)
                r.ring@ dup Uring.sqes@ swap Uring.sq_mask@ t 56 + @ band URING_SQE_SIZE * +
                let e in
                    e URING_SQE_SIZE memzero
                    e __AU_NOBODY uring_data!
                end
                r t -1 __au_count
                r.out@ 1 - r.out!
                t 56 + ECANCELED neg !
                t 152 + __AU_DONE !
                ret
            end
            r __au_sqe
            let e in
                e IORING_OP_ASYNC_CANCEL -1 i 2 + 0 0 uring_op!
                e __AU_NOBODY uring_data!
            end
            while t 152 + @ __AU_OUT == do
                r.ring@ 1 -1 uring_wait drop
                r __au_reap
            end
        end
    end
end

#__au_slot [*, sched:ptr | task:ptr] -> [* | i:int]
# The task's slot.
word __au_slot
    let sched t in
        sched sched_task_count for i in sched i sched_task t == if i ret end end
        -1
    end
end

# ---------------------------------------------------------------------------
#  The scheduler
# ---------------------------------------------------------------------------

#__au_begin [* | sched:ptr] -> [*]
# The scheduler's ring, asked for once.
word __au_begin
    let sched in
        __au_off @ if ret end
        __au_ring_new
        let r:__Ring in
            r 0 == if sched 112 + 1 ! ret end
            sched 112 + r !
            sched r.sched!
            1 r.all!
            # (a task that is the program's own code may wait already)
            sched sched_task_count for i in
                sched i sched_task
                let t in
                    t task_status TASK_WAITING == if
                        sched i r IORING_OP_POLL_ADD t 56 + @ 0 0 0 t 64 + @ __au_start
                    end
                end
            end
        end
    end
end

#_sched_poll [* | sched:ptr] -> [*]
# async.sl's: hands over what the tasks have asked for, and waits when none can
# run.
word _sched_poll
    _async_faked? if _au_plain__sched_poll ret end
    dup 112 + @ 0 == if dup __au_begin end
    dup __au_of
    let sched r:__Ring in
        r 0 == if sched _au_plain__sched_poll ret end
        r.all@ r.ready_n@ 0 != or
        let busy in
            r.out@ 0 == if
                # (nothing to wait for; when none can run either, async.sl says so)
                busy not if sched _au_plain__sched_poll 1 r.all! end
                ret
            end
            r.ring@ busy if 0 else 1 end -1 uring_wait drop
            r __au_reap
        end
    end
end

#__au_run [*, sched:ptr, r:__Ring | i:int] -> [*]
# Resumes the task in slot i when it is ready.
word __au_run
    let sched r:__Ring i in
        sched i sched_task
        let t in
            t task_status TASK_READY == if
                sched i sched_set_current_idx
                t _async_resume
                # (it only yielded, or its record is another task's now)
                sched i sched_task task_status TASK_READY == if 1 r.all! end
            end
        end
    end
end

#_sched_round [* | sched:ptr] -> [*]
# async.sl's: resumes each ready task once.  Only those whose operation is done
# are looked at, when no other can be ready: idle connections cost no time.
word _sched_round
    dup 112 + @ 1 u<= _async_faked? or if _au_plain__sched_round ret end
    dup __au_of
    let sched r:__Ring in
        r 0 == if sched _au_plain__sched_round ret end
        r.all@ if
            0 r.all! 0 r.ready_n!
            0 let i in
                while i sched sched_task_count < do sched r i __au_run i 1 + i! end
            end
        else
            0 let k in
                while k r.ready_n@ < do
                    sched r r.ready@ k 8 * + @ __au_run
                    k 1 + k!
                    # (a task forked, and this is the child)
                    sched 112 + @ r != if break end
                end
            end
            sched 112 + @ r == if 0 r.ready_n! end
        end
        sched 88 + @ if sched _round_over end
    end
end

#_sched_unmap [* | sched:ptr] -> [*]
# async.sl's: the scheduler's memory freed, its ring too.
word _sched_unmap
    dup 112 + @
    let r:__Ring in r 1 u> if r __au_ring_over end end
    _au_plain__sched_unmap
end

#sched_add [*, sched:ptr | task:ptr] -> [* | sched:ptr]
# Adds a task, in the slot of a finished one when there is one.
word sched_add _au_plain_sched_add dup __au_of dup if let r:__Ring in 1 r.all! end else drop end end

#_sched_task [*, sched:ptr | fn_ptr:WordAddr] -> [* | task:ptr]
# A new task in the scheduler that will run the given word.
word _sched_task _au_plain__sched_task dup __au_all end

#task_wake [* | task:ptr] -> [*]
# Makes a parked task ready; one that is not parked stays as it is.
word task_wake dup _au_plain_task_wake __au_all end

#task_set_status [*, task:ptr | status:int] -> [*]
# Sets a task's status.
word task_set_status over swap _au_plain_task_set_status __au_all end

#_task_settled? [* | task:ptr] -> [* | flag:flag]
# Whether the task's operation is done and its result must reach it: a task to
# be cancelled goes on with that first.  An operation that is not done is taken
# back.
word _task_settled?
    dup 144 + @ dup if __au_of end
    let t r:__Ring in
        r 0 == t 152 + @ 0 == or if 0 ret end
        t 152 + @ __AU_OUT == if r t 144 + @ dup t __au_slot __au_take_back end
        t 64 + @ 255 band
        let op in
            op IORING_OP_POLL_ADD == op IORING_OP_TIMEOUT == or t 56 + @ ECANCELED neg == or if
                t 152 + 0 !
                0
            else
                1 r.all!
                1
            end
        end
    end
end

#_task_rouse [* | task:ptr] -> [*]
# async.sl's: makes a task that waits, or is parked, ready before what it waits
# for.
word _task_rouse
    let t in
        t 144 + @ dup if __au_of end if
            t _task_settled? if
                # (it is freed: what it would have got is nobody's)
                t 64 + @ 255 band
                dup IORING_OP_ACCEPT == swap IORING_OP_OPENAT == or t 56 + @ 0 >= and if
                    t 56 + @ as Fd _au_plain_close ignore
                end
                t 152 + 0 !
            end
        end
        t _au_plain__task_rouse
        t __au_all
    end
end

# ---------------------------------------------------------------------------
#  On an event loop
# ---------------------------------------------------------------------------

# (The ring waits for the loop, not the loop for the ring: epoll is told of a
# ring's completions some milliseconds late.)

#__au_loop_poll [*, r:__Ring | loop:ptr] -> [*]
# Has the ring tell when the loop has events.
word __au_loop_poll
    let r:__Ring loop in
        r.loop@ 0 == loop ev_count 0 > and if
            r __au_sqe
            let e in
                e IORING_OP_POLL_ADD loop @ 0 0 0 uring_op!
                e POLLIN uring_op_flags!
                e __AU_LOOP uring_data!
            end
            1 r.loop!
        end
    end
end

#__au_loop_off [* | r:__Ring] -> [*]
# The loop is no longer polled.
word __au_loop_off
    let r:__Ring in
        r.loop@ 1 == if
            r __au_sqe
            let e in
                e IORING_OP_ASYNC_CANCEL -1 __AU_LOOP 0 0 uring_op!
                e __AU_NOBODY uring_data!
            end
            while r.loop@ 1 == do
                r.ring@ 1 -1 uring_wait drop
                r __au_reap
            end
        end
        0 r.loop!
    end
end

#ev_sched_run [*, loop:ptr | sched:ptr] -> [* | sched:ptr]
# evloop.sl's: runs the tasks on the loop, until every one has finished.
word ev_sched_run
    _async_faked? if _au_plain_ev_sched_run ret end
    let loop sched in
        sched _async_set_sched_ptr
        sched 112 + @ 0 == if sched __au_begin end
        sched __au_of
        let r:__Ring in
            r 0 == if loop sched _au_plain_ev_sched_run ret end
            defer sched __au_of if r __au_loop_off end end
            while sched _sched_live do
                r loop __au_loop_poll
                r.all@ r.ready_n@ 0 != or r.loop@ 2 == or
                let busy in
                    busy not r.out@ 0 == and loop ev_count 0 == and if
                        "ev_sched_run: every task left waits for another one: none of them can go on" die
                    end
                    r.ring@ busy if 0 else 1 end -1 uring_wait drop
                end
                r __au_reap
                r.loop@ 2 == if 0 r.loop! loop 0 ev_run_once drop end
                sched _sched_round
                # (a child of fork)
                sched __au_of 0 == if loop sched _au_plain_ev_sched_run ret end
            end
            sched
        end
    end
end

# ---------------------------------------------------------------------------
#  async.sl's words
# ---------------------------------------------------------------------------

#await_fd [*, fd:Fd | events:int] -> [*]
# Suspends the current task until fd has one of the events (POLLIN, POLLOUT).
word await_fd
    __au_here
    let fd events r in
        r 0 == if fd events _au_plain_await_fd ret end
        r IORING_OP_POLL_ADD fd 0 0 0 events __au_op
        EINTR neg == if fd events await_fd end
    end
end

#async_sleep_ms [* | ms:int] -> [*]
# Suspends the current task for ms milliseconds; 0 or less only yields.
word async_sleep_ms
    __au_here
    let ms r:__Ring in
        r 0 == ms 0 <= or if ms _au_plain_async_sleep_ms ret end
        # (read by the kernel when it takes the entry)
        r.times@ r.ring@ Uring.tail@ __AU_ENTRIES 1 - band 16 * +
        let time in
            time ms 1000 / ! time 8 + ms 1000 % 1000000 * !
            r IORING_OP_TIMEOUT -1 time 1 0 0 __au_op drop
        end
    end
end

#__au_kind [*, r:__Ring | fd:Fd] -> [* | kind:int]
# What the descriptor is: 1 a socket, 2 something else.
word __au_kind
    let r:__Ring fd in
        r fd __au_place
        let place in
            place u32@ 3 band dup if ret end drop
            144 halloc
            let st in
                fd st syscall.fstat 0 == if st 24 + u32@ 61440 band 0xc000 == else 0 end
                st hfree
            end
            if 1 else 2 end
            dup r fd rot __au_kind!
        end
    end
end

#__au_kind! [*, r:__Ring, fd:Fd | kind:int] -> [*]
word __au_kind!
    let r:__Ring fd kind in
        r fd __au_place dup u32@ 3 bor 3 bxor kind bor u32!
    end
end

#async_read [*, fd:Fd, buf:ptr | len:int] -> [* | n:int] || [* | neg_errno:int]
# One read, waiting (and letting other tasks run) until data is there.
# 0 at the end of the input.
word async_read
    let fd buf len in
        begin
            __au_here
            let r in
                r 0 == if fd buf len _au_plain_async_read ret end
                r fd __au_kind 1 == if
                    r IORING_OP_RECV fd buf len 0 0 __au_op
                    # (another file has the number now)
                    dup ENOTSOCK neg == if drop r fd 2 __au_kind! continue end
                else
                    r IORING_OP_READ fd buf len -1 0 __au_op
                    # (before Linux 6 a non-blocking descriptor does not wait)
                    dup EAGAIN neg == if drop fd await_readable continue end
                end
                dup EINTR neg != if ret end
                drop
            end
        again
    end
end

#async_write_all [*, fd:Fd, buf:ptr | len:int] -> [* | written:int] || [* | neg_errno:int]
# Writes all len bytes, waiting while fd cannot take more; an error is
# returned only when nothing was written.
word async_write_all
    0
    let fd buf len done in
        while done len < do
            __au_here
            let r in
                r 0 == if
                    fd buf done + len done - _au_plain_async_write_all
                    dup 0 < if done if drop done end else done + end ret
                end
                r fd __au_kind 1 == if
                    # (MSG_WAITALL: a part of it is not enough)
                    r IORING_OP_SEND fd buf done + len done - 0 0x100 __au_op
                    dup ENOTSOCK neg == if drop r fd 2 __au_kind! continue end
                    # (write's signal, which a ring's send leaves out)
                    dup EPIPE neg == if syscall.getpid syscall.gettid 13 syscall.tgkill drop end
                else
                    r IORING_OP_WRITE fd buf done + len done - -1 0 __au_op
                    dup EAGAIN neg == if drop fd await_writable continue end
                end
                dup EINTR neg == if drop continue end
                dup 0 < if done if drop done end ret end
                done + done!
            end
        end
        done
    end
end
must-use

#async_accept [* | fd:Fd] -> [* | client_fd:Fd] || [* | neg_errno:int]
# Waits for a connection on a non-blocking listening socket; the new socket
# is non-blocking too.
word async_accept
    let fd in
        begin
            __au_here
            let r in
                r 0 == if fd _au_plain_async_accept ret end
                r IORING_OP_ACCEPT fd 0 0 0 O_NONBLOCK O_CLOEXEC bor __au_op
                dup EAGAIN neg == if drop fd await_readable continue end
                dup EINTR neg == if drop continue end
                dup 0 >= if r over 1 __au_kind! end
                ret
            end
        again
    end
end
must-use

#async_connect [*, fd:Fd, sa:ptr | sa_len:int] -> [* | res:int]
# Connects a socket to the address (net.sl's sockaddr_ip! and sockaddr_len),
# waiting without holding up the other tasks: 0, or a negative errno.
word async_connect
    __au_here
    let fd sa n r in
        r 0 == if fd sa n _au_plain_async_connect ret end
        r IORING_OP_CONNECT fd sa 0 n 0 __au_op
        # (the child of a fork asks again)
        dup EINTR neg == if drop fd sa n _au_plain_async_connect end
    end
end
must-use

#__au_close [*, r:__Ring | fd:Fd] -> [*]
# The descriptor's operations end: the kernel keeps its file open for them.
word __au_close
    sched_current
    let r:__Ring fd sched in
        r fd __au_place
        let place in
            place u32@ 4 >= if
                sched sched_task_count for i in
                    sched i sched_task
                    let t in
                        t 152 + @ __AU_OUT == t 64 + @ 8 sar fd == and if
                            r sched i __au_take_back
                            t 56 + @ ECANCELED neg == if t 56 + EBADF neg ! end
                            t TASK_READY !
                            1 r.all!
                        end
                    end
                end
            end
            place dup u32@ 3 bor 3 bxor u32!
        end
    end
end

#close [* | fd:Fd] -> [* | res:int]
# io.sl's: closes the descriptor.  Tasks that wait for it are told (-EBADF).
word close
    sched_current dup if
        dup 112 + @ 1 u> if __au_of dup if over __au_close else drop end else drop end
    else drop end
    _au_plain_close
end
must-use

# ---------------------------------------------------------------------------
#  Files
# ---------------------------------------------------------------------------

#__au_zpath [*, path:ptr | path_len:int] -> [* | z]
# The path with a NUL, a string of its own: other tasks use fs.sl's place
# before the kernel reads it.
word __au_zpath
    0 _fs_cpath dup 0 < if ret end
    dup strlen 1 + dup halloc
    let from n z in z from n memcpy 2drop z end
end

#async_open [*, path:ptr, path_len:int, flags:int | mode:int] -> [* | fd:Fd] || [* | neg_errno:int]
# open_file for a task (O_RDONLY, ...; mode: the permissions of a new file).
word async_open
    __au_here
    let path n flags mode r in
        r 0 == if path n flags mode open_file ret end
        path n __au_zpath dup 0 < if ret end
        let z in
            defer z hfree end
            r IORING_OP_OPENAT -100 z mode 0 flags __au_op
        end
        dup EINTR neg == if drop path n flags mode open_file end
    end
end
must-use

#__au_file_op [*, op:int, fd:Fd, buf:ptr, len:int | offset:int] -> [* | n]
# One read or write of a file at an offset.
word __au_file_op
    __au_here
    let op fd buf len offset r in
        r if r op fd buf len offset 0 __au_op ret end
        op IORING_OP_READ == if fd buf len offset syscall.pread64 else fd buf len offset syscall.pwrite64 end
    end
end

#__au_file_all [*, op:int, fd:Fd, buf:ptr, len:int | offset:int] -> [* | n:int]
# As many as it takes for all of len.
word __au_file_all
    0
    let op fd buf len offset done in
        while done len < do
            op fd buf done + len done - offset done + __au_file_op
            dup EINTR neg == if drop continue end
            dup 0 < if done if drop done end ret end
            dup 0 == if drop break end
            done + done!
        end
        done
    end
end

#async_read_at [*, fd:Fd, buf:ptr, len:int | offset:int] -> [* | n:int] || [* | neg_errno:int]
# Reads len bytes of a file from offset on, fewer only where the file ends.
# Its current place stays.
word async_read_at
    let fd buf len offset in IORING_OP_READ fd buf len offset __au_file_all end
end
must-use

#async_write_at [*, fd:Fd, buf:ptr, len:int | offset:int] -> [* | n:int] || [* | neg_errno:int]
# Writes all len bytes to a file from offset on: fewer only when an error came
# after some.
word async_write_at
    let fd buf len offset in IORING_OP_WRITE fd buf len offset __au_file_all end
end
must-use

#async_fsync [* | fd:Fd] -> [* | res:int]
# Waits until what was written to the file is on the disk (fsync).
word async_fsync
    __au_here
    let fd r in
        r if r IORING_OP_FSYNC fd 0 0 0 0 __au_op else EINTR neg end
        dup EINTR neg == if drop fd syscall.fsync end
    end
end
must-use

#__au_stat_from [*, st:ptr | sx:ptr] -> [*]
# A struct stat from a struct statx.
word __au_stat_from
    let st sx in
        st 144 memzero
        # (a device's number is 12 bits, 20 bits and 12 bits)
        sx 136 + u32@ sx 140 + u32@ __au_dev st swap !
        st 8 + sx 32 + @ !
        st 16 + sx 16 + u32@ !
        st 24 + sx 28 + u16@ u32!
        st 28 + sx 20 + u32@ u32!
        st 32 + sx 24 + u32@ u32!
        sx 128 + u32@ sx 132 + u32@ __au_dev st 40 + swap !
        st 48 + sx 40 + @ !
        st 56 + sx 4 + u32@ !
        st 64 + sx 48 + @ !
        st 72 + sx 64 + @ ! st 80 + sx 72 + u32@ !
        st 88 + sx 112 + @ ! st 96 + sx 120 + u32@ !
        st 104 + sx 96 + @ ! st 112 + sx 104 + u32@ !
    end
end

#__au_dev [*, major:int | minor:int] -> [* | dev:int]
word __au_dev
    let major minor in
        minor 255 band major 0xfff band 8 shl bor
        minor 0xfff00 band 12 shl bor major 0xfffff000 band 32 shl bor
    end
end

#async_stat [*, path:ptr, path_len:int | st:ptr] -> [* | res:int]
# stat(2) for a task: fills the 144 bytes at st (st + 48: the size; st + 24, 4
# bytes: the mode; st + 88: when it was changed).  0, or a negative errno.
word async_stat
    __au_here
    let path n st r in
        path n __au_zpath dup 0 < if ret end
        let z in
            defer z hfree end
            r if
                256 halloc
                let sx in
                    defer sx hfree end
                    # (STATX_BASIC_STATS)
                    r IORING_OP_STATX -100 z 0x7ff sx 0 __au_op
                    dup 0 == if st sx __au_stat_from end
                end
                dup EINTR neg != if ret end
                drop
            end
            z st syscall.stat
        end
    end
end
must-use

#async_file_read [*, path:ptr | path_len:int] -> [*, addr:ptr, len:int | ok:flag]
# file_read for a task: the whole file as a new string (free it with str_free).
# On failure ok is 0, addr 0 and len the negative errno.
word async_file_read
    O_RDONLY O_CLOEXEC bor 0 async_open
    dup 0 < if 0 swap 0 ret end
    let fd in
        defer fd close ignore end
        # (the size is only a hint: files in /proc have 0)
        144 halloc let st in
            st 48 + 0 !
            fd st syscall.fstat drop
            st 48 + @ 0 max 1 + strbuf_new
            st hfree
        end
        let sb in
            defer on-failure sb strbuf_free end
            begin
                sb strbuf_cap sb strbuf_len == if sb 4096 strbuf_reserve drop end
                fd sb strbuf_data sb strbuf_len + sb strbuf_cap sb strbuf_len - async_read
                dup 0 < if sb strbuf_free 0 swap 0 ret end
                dup 0 == if drop break end
                sb 8 + sb strbuf_len rot + !
            again
            sb strbuf_detach 1
        end
    end
end
must-use

#async_file_write [*, path:ptr, path_len:int, data:ptr | data_len:int] -> [* | res:int]
# file_write for a task: creates or empties the file and writes the data (it is
# not yet on the disk then: async_fsync): the bytes written, or a negative errno.
word async_file_write
    let path n data len in
        path n O_WRONLY O_CREAT bor O_TRUNC bor O_CLOEXEC bor 438 async_open
        dup 0 < if ret end
        let fd in
            defer fd close ignore end
            fd data len async_write_all
        end
    end
end
must-use

# ---------------------------------------------------------------------------
#  Which it is
# ---------------------------------------------------------------------------

#async_uring? [*] -> [* | flag:flag]
# Whether the tasks run on a ring (call it from one).
word async_uring? __au_here 0 != end

#async_uring_error [*] -> [* | neg_errno:int]
# Why the kernel gave this thread's last scheduler no ring: a negative errno,
# or 0.
# -EPERM: it is forbidden; -ENOSYS: the kernel does not have it, or an old one.
word async_uring_error __au_error @ end

#async_uring_off [*] -> [*]
# Schedulers that start after this have no ring.
word async_uring_off 1 __au_off! end

#async_uring_on [*] -> [*]
# Schedulers that start after this have one again, where the kernel gives it.
word async_uring_on 0 __au_off! end
