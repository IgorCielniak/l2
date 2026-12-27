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
#   ev_on_fd   [* | events] -> [*]     EPOLLIN, EPOLLOUT, ... (linux.sl);
#                                      ev_events changes what is waited for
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
# Loop layout (56 bytes):
#   [loop +  0]  the epoll descriptor
#   [loop +  8]  1 while it runs, until ev_stop
#   [loop + 16]  the live watchers (a dyn_arr)
#   [loop + 24]  watchers ended since the last round (freed after it)
#   [loop + 32]  the event buffer (EV_BATCH events)
#   [loop + 40]  the buffer inotify events are read into (4096 bytes)
#   [loop + 48]  how many ev_run_once are running (a quotation may call it)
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

#ev_new [*] -> [* | own loop:ptr]
# A new loop with no watchers (or a negative errno).
word ev_new
    poller_new ?ret
    56 halloc
    tuck swap !
    dup 48 + 0 !
    dup 8 + 0 !
    dup 16 + 8 da_new !
    dup 24 + 8 da_new !
    dup 32 + EV_BATCH POLL_EVENT_SIZE * alloc !
    dup 40 + 4096 alloc !
end
must-use

#__ev_free_dead [* | loop:ptr] -> [*]
# Frees the watchers ended since the last round.
word __ev_free_dead
    24 + @
    let dead in
        dead da_len for j in
            j dead swap da_get hfree
        end
        dead da_clear drop
    end
end

#ev_cancel [* | w:ptr] -> [*]
# Ends the watcher: it is not called again, its descriptor (one the loop
# made) is closed and its quotation freed.  Again on one that has ended
# does nothing.
word ev_cancel
    let w in
        w 32 + @ if ret end
        w 32 + 1 !
        w 24 + @
        let loop in
            loop @ w 8 + @ poller_remove drop
            w @ EV_FD != if w 8 + @ close ignore end
            w @ EV_SIGNAL == if w 40 + @ sig_unblock drop end
            w 16 + @ qfree
            # off the live list, onto the ended one
            loop 16 + @ dup w da_find
            dup 0 >= if da_swap_remove 2drop else 2drop end
            loop 24 + dup @ w da_push !
        end
    end
end

#ev_free [* | loop:ptr] -> [*]
# Ends every watcher and frees the loop.
word ev_free
    let loop in
        while loop 16 + @ da_len 0 > do
            loop 16 + @ dup da_len 1 - da_get ev_cancel
        end
        loop __ev_free_dead
        loop 24 + @ da_free
        loop 16 + @ da_free
        loop 32 + @ EV_BATCH POLL_EVENT_SIZE * free
        loop 40 + @ 4096 free
        loop @ close ignore
        loop hfree
    end
end

#__ev_add [*, loop:ptr, kind:int, fd:Fd, events:int, q:Quot | extra:int] -> [* | w]
# A watcher of the descriptor, added to the loop.
word __ev_add
    let loop kind fd ev q extra in
        48 halloc
        let w in
            w kind !
            w 8 + fd !
            w 16 + q !
            w 24 + loop !
            w 32 + 0 !
            w 40 + extra !
            loop @ fd ev w poller_add
            dup 0 < if
                kind EV_FD != if fd close ignore end
                w hfree q qfree ret
            end
            drop
            loop 16 + dup @ w da_push !
            w
        end
    end
end

#ev_on_fd [*, loop:ptr, fd:Fd, events:int | q:Quot] -> [* | w]
# Calls q [* | events:int] -> [*] each time fd has some of the events (EPOLLIN,
# EPOLLOUT, ... or'd; EPOLLERR and EPOLLHUP always count).  The loop does
# not close fd.
word ev_on_fd
    let loop fd ev q in loop EV_FD fd ev q 0 __ev_add end
end

#ev_events [*, w:ptr | events:int] -> [*]
# Other events for ev_on_fd's watcher (EPOLLOUT too while there is something
# to write).
word ev_events
    let w ev in
        w 32 + @ not if w 24 + @ @ w 8 + @ ev w poller_mod drop end
    end
end

#ev_timer [*, loop:ptr, ms:int, every_ms:int | q:Quot] -> [* | w]
# Calls q [* | count:int] -> [*] ms milliseconds from now, then every every_ms
# (0: once, and the watcher ends); count is the expirations since the last call.
word ev_timer
    let loop ms every q in
        timerfd_new dup 0 < if q qfree ret end
        let fd in
            fd ms 1000000 * 1 max every 1000000 * timerfd_set
            dup 0 < if fd close ignore q qfree ret end
            drop
            loop EV_TIMER fd EPOLLIN q every __ev_add
        end
    end
end

#ev_signal [*, loop:ptr, sig:int | q:Quot] -> [* | w]
# Blocks the signal and calls q [* | sig:int] -> [*] each time it comes.
word ev_signal
    let loop sig q in
        sig signalfd_new dup 0 < if q qfree ret end
        loop EV_SIGNAL rot EPOLLIN q sig __ev_add
    end
end

#ev_watch [*, loop:ptr, path_addr:ptr, path_len:int, mask:int | q:Quot] -> [* | w]
# Calls q [*, mask:int, name:str] -> [*] for each inotify event on the file or
# directory: the event's mask and the name of the file in the directory ("" for
# the watched one).
word ev_watch
    let loop a n mask q in
        inotify_new dup 0 < if q qfree ret end
        let fd in
            fd a n mask inotify_add
            dup 0 < if fd close ignore q qfree ret end
            drop
            loop EV_WATCH fd EPOLLIN q 0 __ev_add
        end
    end
end

#ev_child [*, loop:ptr, pid:Pid | q:Quot] -> [* | w]
# Calls q [* | code:int] -> [*] with the child's exit code when it ends (the child is reaped);
# then the watcher ends.
word ev_child
    let loop pid q in
        pid pidfd_open dup 0 < if q qfree ret end
        loop EV_CHILD rot EPOLLIN q pid as int __ev_add
    end
end

#__ev_call [*, ... | w:ptr] -> [*, ...]
# Runs the watcher's quotation on what is below it.
word __ev_call 16 + @ qcall end

#__ev_call_last [*, ... | w:ptr] -> [*, ...]
# Runs it for the only time: the watcher ends, with a throw out of the
# quotation too (it would never be called again and keep the loop waiting).
word __ev_call_last
    let w in
        defer w ev_cancel end
        w __ev_call
    end
end

#__ev_inotify [* | w:ptr] -> [*]
# Reads the waiting inotify events and calls q for each.
word __ev_inotify
    let w in
        begin
            w 32 + @ if ret end
            w 8 + @ w 24 + @ 40 + @ 4096 inotify_read
            dup 0 <= if drop ret end
            w 24 + @ 40 + @ swap
            while dup 0 > do
                inotify_next
                w 32 + @ if drop 2drop ret end
                dup inev_mask swap inev_name w __ev_call
            end
            2drop
        again
    end
end

#__ev_dispatch [*, w:ptr | events:int] -> [*]
# Runs a watcher for the events epoll reported.
word __ev_dispatch
    let w ev in
        w 32 + @ if ret end
        w @
        dup EV_FD == if drop ev w __ev_call ret end
        dup EV_TIMER == if
            drop
            w 8 + @ timerfd_read dup 0 <= if drop ret end
            w w 40 + @ if __ev_call else __ev_call_last end
            ret
        end
        dup EV_SIGNAL == if
            drop
            begin
                w 32 + @ if ret end
                w 8 + @ signalfd_read dup 0 <= if drop ret end
                w __ev_call
            again
        end
        dup EV_WATCH == if drop w __ev_inotify ret end
        EV_CHILD == if
            w 8 + @ pidfd_reap w __ev_call_last
        end
    end
end

#__ev_round [*, loop:ptr, events:ptr | timeout_ms:int] -> [* | n:int]
word __ev_round
    let loop events ms in
        loop @ events EV_BATCH ms poller_wait
        dup 0 > if
            dup for j in
                j events swap poll_event swap __ev_dispatch
            end
        end
    end
end

#__ev_nested [*, loop:ptr | timeout_ms:int] -> [* | n:int]
# ev_run_once called by a quotation of the loop: the events of the round
# that runs it are still to be read, and their watchers not to be freed.
word __ev_nested
    EV_BATCH POLL_EVENT_SIZE * halloc
    let loop ms events in
        loop 48 + 1 +!
        defer loop 48 + -1 +! events hfree end
        loop events ms __ev_round
    end
end

#ev_run_once [*, loop:ptr | timeout_ms:int] -> [* | n:int]
# Waits for events (timeout_ms at most, -1: no limit) and runs the
# watchers they are for: how many events, or a negative errno.  A quotation
# of the loop may call it too, to wait for another watcher.
word ev_run_once
    let loop ms in
        loop 48 + @ if loop ms __ev_nested ret end
        loop 48 + 1 !
        defer loop 48 + 0 ! end
        loop loop 32 + @ ms __ev_round
        loop __ev_free_dead
    end
end

#ev_run [* | loop:ptr] -> [*]
# Runs the loop until ev_stop or until no watcher is left.
word ev_run
    let loop in
        loop 8 + 1 !
        begin
            loop 8 + @ 0 == if ret end
            loop 16 + @ da_len 0 == if loop 8 + 0 ! ret end
            loop -1 ev_run_once drop
        again
    end
end

#ev_stop [* | loop:ptr] -> [*]
# Makes ev_run return after the watcher running now.
word ev_stop 8 + 0 ! end

#ev_count [* | loop:ptr] -> [* | n:int]
# The number of live watchers.
word ev_count 16 + @ da_len end

# ── Tasks on the loop ────────────────────────────────────────

#ev_sched_run [*, loop:ptr | sched:ptr] -> [* | sched:ptr]
# Runs async.sl's tasks as sched_run does, until every one has finished, and
# the loop's watchers meanwhile (a watcher's quotation may spawn tasks, and
# cancel a task-group).
word ev_sched_run
    let loop sched in
        sched _async_set_sched_ptr
        sched loop @ _sched_watch
        defer sched -1 as Fd _sched_watch end
        while sched _sched_live do
            sched 160 + loop ev_count !
            sched _sched_poll
            sched 152 + @ if sched 152 + 0 ! loop 0 ev_run_once drop end
            sched _sched_round
        end
        sched
    end
end
