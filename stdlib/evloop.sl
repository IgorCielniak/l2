# evloop - an event loop: descriptors, timers, signals, file changes and
# children, each with a quotation to run
#
#   ev_new                                          # a loop
#   dup 500 0 q( drop "half a second" puts ) ev_timer drop
#   dup SIGINT q( drop "interrupted" puts ) ev_signal drop
#   dup sock EPOLLIN q( ... ) ev_on_fd drop         # sock is readable
#   dup ev_run                                      # until ev_stop, or no
#   ev_free                                         # watcher is left
#
# A watcher is what ev_on_fd, ev_timer, ev_signal, ev_watch and ev_child
# give; ev_cancel ends one.  The loop owns the quotations it is given
# (quot.sl): it frees each with qfree when its watcher ends, so a
# `q( a b | ... )` capturing values can be passed and forgotten.  What a
# quotation is called with:
#
#   ev_on_fd   [* | events] -> [*]     EPOLLIN, EPOLLOUT, ... (linux.sl)
#   ev_timer   [* | count] -> [*]      the expirations since the last call
#   ev_signal  [* | sig] -> [*]        once for each signal received
#   ev_watch   [*, mask, name_addr | name_len] -> [*]   once per event
#   ev_child   [* | code] -> [*]       the exit code (process.sl's)
#
# A timer with an interval of 0 runs once and then ends, and so does a
# child's watcher; the others run until ev_cancel.  A quotation may add
# watchers, cancel any of them (its own too) and stop the loop: capture
# the loop to do so, `q( loop | ... loop @ ev_stop )`.
#
# ev_signal blocks the signal (signalfd.sl), so it reaches the loop and not
# a handler; cancelling its watcher unblocks it.  ev_watch takes inotify
# bits (inotify.sl: IN_CREATE, IN_MODIFY, ...).  Errors (a descriptor that
# cannot be made, a path that is not there) give a negative errno in place
# of the watcher.
#
# async.sl's tasks run on a loop with ev_sched_run (in place of
# sched_run): a task waiting on a descriptor or a timer waits in the loop,
# and the loop's watchers run meanwhile.
#
#   ev_new 8 sched_new &task sched_spawn
#   over swap ev_sched_run sched_free           # until the tasks finish
#
# Loop layout (48 bytes):
#   [loop +  0]  the epoll descriptor
#   [loop +  8]  1 while it runs, until ev_stop
#   [loop + 16]  the live watchers (a dyn_arr)
#   [loop + 24]  watchers ended since the last round (freed after it)
#   [loop + 32]  the event buffer (EV_BATCH events)
#   [loop + 40]  the buffer inotify events are read into (4096 bytes)
# Watcher layout (48 bytes):
#   [w +  0]  kind (EV_FD, EV_TIMER, EV_SIGNAL, EV_WATCH, EV_CHILD)
#   [w +  8]  the descriptor watched
#   [w + 16]  the quotation
#   [w + 24]  the loop
#   [w + 32]  1 once it has ended
#   [w + 40]  the signal (EV_SIGNAL), the interval (EV_TIMER)

import stdlib.sl
import linux.sl
import hma.sl
import dyn_arr.sl
import quot.sl
import poll.sl
import signalfd.sl
import inotify.sl
import process.sl
import async.sl

const EV_FD 1
const EV_TIMER 2
const EV_SIGNAL 3
const EV_WATCH 4
const EV_CHILD 5
const EV_BATCH 64

#ev_new [*] -> [* | loop]
# A new loop with no watchers (or a negative errno).
word ev_new
    poller_new dup 0 < if ret end
    48 halloc
    tuck swap !
    dup 8 + 0 !
    dup 16 + 8 da_new !
    dup 24 + 8 da_new !
    dup 32 + EV_BATCH POLL_EVENT_SIZE * alloc !
    dup 40 + 4096 alloc !
end

#__ev_free_dead [* | loop] -> [*]
# Frees the watchers ended since the last round.
word __ev_free_dead
    24 + @
    with dead in
        dead @ da_len upto
            dead @ swap da_get hfree
        end
        dead @ da_clear drop
    end
end

#ev_cancel [* | w] -> [*]
# Ends the watcher: it is not called again, its descriptor (one the loop
# made) is closed and its quotation freed.  Again on one that has ended
# does nothing.
word ev_cancel
    with w in
        w @ 32 + @ if ret end
        w @ 32 + 1 !
        w @ 24 + @
        with loop in
            loop @ @ w @ 8 + @ poller_remove drop
            w @ @ EV_FD != if w @ 8 + @ close drop end
            w @ @ EV_SIGNAL == if w @ 40 + @ sig_unblock drop end
            w @ 16 + @ qfree
            # off the live list, onto the ended one
            loop @ 16 + @ dup w @ da_find
            dup 0 >= if da_swap_remove 2drop else 2drop end
            loop @ 24 + dup @ w @ da_push !
        end
    end
end

#ev_free [* | loop] -> [*]
# Ends every watcher and frees the loop.
word ev_free
    with loop in
        while loop @ 16 + @ da_len 0 > do
            loop @ 16 + @ dup da_len 1 - da_get ev_cancel
        end
        loop @ __ev_free_dead
        loop @ 24 + @ da_free
        loop @ 16 + @ da_free
        loop @ 32 + @ EV_BATCH POLL_EVENT_SIZE * free
        loop @ 40 + @ 4096 free
        loop @ @ close drop
        loop @ hfree
    end
end

#__ev_add [*, loop, kind, fd, events, q | extra] -> [* | w]
# A watcher of the descriptor, added to the loop.
word __ev_add
    with loop kind fd ev q extra in
        48 halloc
        with w in
            w @ kind @ !
            w @ 8 + fd @ !
            w @ 16 + q @ !
            w @ 24 + loop @ !
            w @ 32 + 0 !
            w @ 40 + extra @ !
            loop @ @ fd @ ev @ w @ poller_add
            dup 0 < if
                kind @ EV_FD != if fd @ close drop end
                w @ hfree q @ qfree ret
            end
            drop
            loop @ 16 + dup @ w @ da_push !
            w @
        end
    end
end

#ev_on_fd [*, loop, fd, events | q] -> [* | w]
# Calls q with the events each time fd has some of them (EPOLLIN,
# EPOLLOUT, ... or'd; EPOLLERR and EPOLLHUP always count).  The loop does
# not close fd.
word ev_on_fd
    with loop fd ev q in loop @ EV_FD fd @ ev @ q @ 0 __ev_add end
end

#ev_timer [*, loop, ms, every_ms | q] -> [* | w]
# Calls q ms milliseconds from now, then every every_ms (0: once, and the
# watcher ends).
word ev_timer
    with loop ms every q in
        timerfd_new dup 0 < if q @ qfree ret end
        with fd in
            fd @ ms @ 1000000 * 1 max every @ 1000000 * timerfd_set
            dup 0 < if fd @ close drop q @ qfree ret end
            drop
            loop @ EV_TIMER fd @ EPOLLIN q @ every @ __ev_add
        end
    end
end

#ev_signal [*, loop, sig | q] -> [* | w]
# Blocks the signal and calls q with it each time it comes.
word ev_signal
    with loop sig q in
        sig @ signalfd_new dup 0 < if q @ qfree ret end
        loop @ EV_SIGNAL rot EPOLLIN q @ sig @ __ev_add
    end
end

#ev_watch [*, loop, path_addr, path_len, mask | q] -> [* | w]
# Calls q for each inotify event on the file or directory: its mask and
# the name of the file in the directory ("" for the watched one).
word ev_watch
    with loop a n mask q in
        inotify_new dup 0 < if q @ qfree ret end
        with fd in
            fd @ a @ n @ mask @ inotify_add
            dup 0 < if fd @ close drop q @ qfree ret end
            drop
            loop @ EV_WATCH fd @ EPOLLIN q @ 0 __ev_add
        end
    end
end

#ev_child [*, loop, pid | q] -> [* | w]
# Calls q with the child's exit code when it ends (the child is reaped);
# then the watcher ends.
word ev_child
    with loop pid q in
        pid @ pidfd_open dup 0 < if q @ qfree ret end
        loop @ EV_CHILD rot EPOLLIN q @ pid @ __ev_add
    end
end

#__ev_call [*, ... | w] -> [*, ...]
# Runs the watcher's quotation on what is below it.
word __ev_call 16 + @ qcall end

#__ev_inotify [* | w] -> [*]
# Reads the waiting inotify events and calls q for each.
word __ev_inotify
    with w in
        begin
            w @ 32 + @ if ret end
            w @ 8 + @ w @ 24 + @ 40 + @ 4096 inotify_read
            dup 0 <= if drop ret end
            w @ 24 + @ 40 + @ swap
            while dup 0 > do
                inotify_next
                w @ 32 + @ if drop 2drop ret end
                dup inev_mask swap inev_name w @ __ev_call
            end
            2drop
        again
    end
end

#__ev_dispatch [*, w | events] -> [*]
# Runs a watcher for the events epoll reported.
word __ev_dispatch
    with w ev in
        w @ 32 + @ if ret end
        w @ @
        dup EV_FD == if drop ev @ w @ __ev_call ret end
        dup EV_TIMER == if
            drop
            w @ 8 + @ timerfd_read dup 0 <= if drop ret end
            w @ __ev_call
            w @ 40 + @ 0 == if w @ ev_cancel end
            ret
        end
        dup EV_SIGNAL == if
            drop
            begin
                w @ 32 + @ if ret end
                w @ 8 + @ signalfd_read dup 0 <= if drop ret end
                w @ __ev_call
            again
        end
        dup EV_WATCH == if drop w @ __ev_inotify ret end
        EV_CHILD == if
            w @ 8 + @ pidfd_reap w @ __ev_call
            w @ ev_cancel
        end
    end
end

#ev_run_once [*, loop | timeout_ms] -> [* | n]
# Waits for events (timeout_ms at most, -1: no limit) and runs the
# watchers they are for: how many events, or a negative errno.
word ev_run_once
    with loop ms in
        loop @ @ loop @ 32 + @ EV_BATCH ms @ poller_wait
        dup 0 > if
            dup upto
                loop @ 32 + @ swap poll_event swap __ev_dispatch
            end
        end
        loop @ __ev_free_dead
    end
end

#ev_run [* | loop] -> [*]
# Runs the loop until ev_stop or until no watcher is left.
word ev_run
    with loop in
        loop @ 8 + 1 !
        begin
            loop @ 8 + @ 0 == if ret end
            loop @ 16 + @ da_len 0 == if loop @ 8 + 0 ! ret end
            loop @ -1 ev_run_once drop
        again
    end
end

#ev_stop [* | loop] -> [*]
# Makes ev_run return after the watcher running now.
word ev_stop 8 + 0 ! end

#ev_count [* | loop] -> [* | n]
# The number of live watchers.
word ev_count 16 + @ da_len end

# ── Tasks on the loop ────────────────────────────────────────

#ev_sched_run [*, loop | sched] -> [* | sched]
# Runs async.sl's tasks on the loop, until every one has finished: a task
# waiting on a descriptor (await_fd, async_read, async_accept,
# async_sleep_ms, ...) waits in the loop, whose other watchers run
# meanwhile (a watcher's quotation may spawn tasks).  A descriptor epoll
# does not take (a regular file, one the loop watches already) makes its
# task ready at once.
word ev_sched_run
    8 da_new 8 da_new
    with loop sched tasks ws in
        sched @ __async_set_sched_ptr
        while sched @ __sched_live do
            # (a watcher for each task that began to wait)
            sched @ sched_task_count upto
                sched @ swap sched_task@
                with t in
                    t @ task_status TASK_WAITING == tasks @ t @ da_find 0 < and if
                        loop @ t @ 56 + @ t @ 64 + @ q( t | drop t @ TASK_READY task_set_status ) ev_on_fd
                        dup 0 < if
                            drop t @ TASK_READY task_set_status
                        else
                            tasks tasks @ t @ da_push !
                            ws ws @ rot da_push !
                        end
                    end
                end
            end
            # (the loop's events: none waited for while a task can run)
            loop @ sched @ TASK_READY __sched_any if 0 else -1 end ev_run_once drop
            # (the watchers of the tasks that can run again ended)
            tasks @ da_len
            while dup 0 > do
                1 -
                tasks @ over da_get task_status TASK_WAITING != if
                    ws @ over da_get ev_cancel
                    tasks @ over da_swap_remove drop drop
                    ws @ over da_swap_remove drop drop
                end
            end
            drop
            sched @ __sched_round
        end
        tasks @ da_free ws @ da_free
        sched @
    end
end
