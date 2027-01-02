# evloop - an event loop: descriptors, timers, signals, file changes and
# children, each with a quotation to run
#
#   import evloop.sl
#   import except.sl                                # ?fail
#
#   ev_new ?fail "no event loop"
#   dup 500 0 q( drop "half a second" puts ) ev_timer ignore drop
#   dup SIGINT q( drop "interrupted" puts ) ev_signal ignore drop
#   dup sock EPOLLIN q( ... ) ev_on_fd ignore drop  # sock is readable
#   dup ev_run                                      # until ev_stop, or no
#   ev_free                                         # watcher is left
#
# A watcher is what ev_on_fd, ev_timer, ev_signal, ev_watch and ev_child
# give; ev_cancel ends one.  The loop owns the quotations it is given
# (quot.sl): it frees each with qfree when its watcher ends, so a
# `q( a b | ... )` capturing values can be passed and forgotten.  What a
# quotation is called with:
#
#   ev_on_fd   [* | events:any] -> [*]     EPOLLIN, EPOLLOUT, ... (linux.sl);
#                                      ev_events changes what is waited for
#   ev_timer   [* | count:int] -> [*]      the expirations since the last call
#   ev_signal  [* | sig:any] -> [*]        once for each signal received
#   ev_watch   [*, mask:any, name_addr:ptr | name_len:int] -> [*]   once per event
#   ev_child   [* | code:any] -> [*]       the exit code (process.sl's)
#
# A timer with an interval of 0 runs once and then ends, and so does a
# child's watcher; the others run until ev_cancel.  A quotation may add
# watchers, cancel any of them (its own too) and stop the loop: capture
# the loop to do so, `q( loop | ... loop @ ev_stop )`.
#
# ev_signal blocks the signal (signalfd.sl), so it reaches the loop and not
# a handler; cancelling its watcher unblocks it.  ev_watch takes inotify
# bits (inotify.sl: IN_CREATE, IN_MODIFY, ...).  A watcher's word leaves an
# error beside it (a descriptor that cannot be made, a path that is not
# there).
#
# async.sl's tasks run on a loop with ev_sched_run (in place of
# sched_run): a task waiting on a descriptor or a timer waits in the loop,
# and the loop's watchers run meanwhile.
#
#   ev_new ignore 8 sched_new &task sched_spawn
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
import core/linux.sl
import hma.sl
import dyn_arr.sl
import lang/quot.sl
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

# A new loop with no watchers.
[*] -> [*, own loop:ptr | err:Err]
word ev_new
    poller_new ?ret
    56 halloc
    tuck swap !
    dup 48 + 0 !
    dup 8 + 0 !
    dup 16 + 8 da_new !
    dup 24 + 8 da_new !
    dup 32 + EV_BATCH POLL_EVENT_SIZE * alloc !
    dup 40 + 4096 alloc ! 0
end

# Frees the watchers ended since the last round.
[* | loop:ptr] -> [*]
word __ev_free_dead
    24 + @
    let dead in
        dead da_len for j in
            j dead swap da_get hfree
        end
        dead da_clear drop
    end
end

# Ends the watcher: it is not called again, its descriptor (one the loop
# made) is closed and its quotation freed.  Again on one that has ended
# does nothing.
[* | w:ptr] -> [*]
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

# Ends every watcher and frees the loop.
[* | own loop:ptr] -> [*]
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

# A watcher of the descriptor, added to the loop.
[*, loop:ptr, kind:int, fd:Fd, events:int, q:Quot | extra:int] -> [*, w:ptr | err:Err]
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
            dup if
                kind EV_FD != if fd close ignore end
                kind EV_SIGNAL == if extra sig_unblock drop end
                w hfree q qfree fail-ret
            end
            drop
            loop 16 + dup @ w da_push !
            w 0
        end
    end
end

# Calls q each time fd has some of the events (EPOLLIN,
# EPOLLOUT, ... or'd; EPOLLERR and EPOLLHUP always count).  The loop does
# not close fd.
[*, loop:ptr, fd:Fd, events:int | q:(events:int -> )] -> [*, w:ptr | err:Err]
word ev_on_fd
    let loop fd ev q in loop EV_FD fd ev q 0 __ev_add end
end

# Other events for ev_on_fd's watcher (EPOLLOUT too while there is something
# to write).
[*, w:ptr | events:int] -> [*]
word ev_events
    let w ev in
        w 32 + @ not if w 24 + @ @ w 8 + @ ev w poller_mod ignore end
    end
end

# Calls q ms milliseconds from now, then every every_ms
# (0: once, and the watcher ends); count is the expirations since the last call.
[*, loop:ptr, ms:int, every_ms:int | q:(count:int -> )] -> [*, w:ptr | err:Err]
word ev_timer
    let loop ms every q in
        timerfd_new dup if q qfree fail-ret end drop
        let fd in
            fd ms 1000000 * 1 max every 1000000 * timerfd_set
            dup if fd close ignore q qfree fail-ret end drop
            loop EV_TIMER fd EPOLLIN q every __ev_add
        end
    end
end

# Blocks the signal and calls q each time it comes.
[*, loop:ptr, sig:int | q:(sig:int -> )] -> [*, w:ptr | err:Err]
word ev_signal
    let loop sig q in
        sig signalfd_new dup if q qfree fail-ret end drop
        loop EV_SIGNAL rot EPOLLIN q sig __ev_add
    end
end

# Calls q for each inotify event on the file or
# directory: the event's mask and the name of the file in the directory ("" for
# the watched one).
[*, loop:ptr, path_addr:ptr, path_len:int, mask:int | q:(mask:int name:str -> )] -> [*, w:ptr | err:Err]
word ev_watch
    let loop a n mask q in
        inotify_new dup if q qfree fail-ret end drop
        let fd in
            fd a n mask inotify_add nip
            dup if fd close ignore q qfree fail-ret end drop
            loop EV_WATCH fd EPOLLIN q 0 __ev_add
        end
    end
end

# Calls q with the child's exit code when it ends (the child is reaped);
# then the watcher ends.
[*, loop:ptr, pid:Pid | q:(code:int -> )] -> [*, w:ptr | err:Err]
word ev_child
    let loop pid q in
        pid pidfd_open dup if q qfree fail-ret end drop
        loop EV_CHILD rot EPOLLIN q pid as int __ev_add
    end
end

# Runs the watcher's quotation on what is below it.
[*, ... | w:ptr] -> [*, ...]
word __ev_call 16 + @ qcall end

# Runs it for the only time: the watcher ends, with a throw out of the
# quotation too (it would never be called again and keep the loop waiting).
[*, ... | w:ptr] -> [*, ...]
word __ev_call_last
    let w in
        defer w ev_cancel end
        w __ev_call
    end
end

# Reads the waiting inotify events and calls q for each.
[* | w:ptr] -> [*]
word __ev_inotify
    let w in
        begin
            w 32 + @ if ret end
            w 8 + @ w 24 + @ 40 + @ 4096 inotify_read ignore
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

# Runs a watcher for the events epoll reported.
[*, w:ptr | events:int] -> [*]
word __ev_dispatch
    let w ev in
        w 32 + @ if ret end
        w @
        dup EV_FD == if drop ev w __ev_call ret end
        dup EV_TIMER == if
            drop
            w 8 + @ timerfd_read ignore dup 0 <= if drop ret end
            w w 40 + @ if __ev_call else __ev_call_last end
            ret
        end
        dup EV_SIGNAL == if
            drop
            begin
                w 32 + @ if ret end
                w 8 + @ signalfd_read ignore dup 0 <= if drop ret end
                w __ev_call
            again
        end
        dup EV_WATCH == if drop w __ev_inotify ret end
        EV_CHILD == if
            w 8 + @ pidfd_reap w __ev_call_last
        end
    end
end

[*, loop:ptr, events:ptr | timeout_ms:int] -> [*, n:int | err:Err]
word __ev_round
    let loop events ms in
        loop @ events EV_BATCH ms poller_wait ?ret
        dup for j in
            j events swap poll_event swap __ev_dispatch
        end
        0
    end
end

# ev_run_once called by a quotation of the loop: the events of the round
# that runs it are still to be read, and their watchers not to be freed.
[*, loop:ptr | timeout_ms:int] -> [*, n:int | err:Err]
word __ev_nested
    EV_BATCH POLL_EVENT_SIZE * halloc
    let loop ms events in
        loop 48 + 1 +!
        defer loop 48 + -1 +! events hfree end
        loop events ms __ev_round
    end
end

# Waits for events (timeout_ms at most, -1: no limit) and runs the
# watchers they are for: how many events.  A quotation of the loop may call
# it too, to wait for another watcher.
[*, loop:ptr | timeout_ms:int] -> [*, n:int | err:Err]
word ev_run_once
    let loop ms in
        loop 48 + @ if loop ms __ev_nested ret end
        loop 48 + 1 !
        defer loop 48 + 0 ! end
        loop loop 32 + @ ms __ev_round
        loop __ev_free_dead
    end
end

# Runs the loop until ev_stop or until no watcher is left.
[* | loop:ptr] -> [*]
word ev_run
    let loop in
        loop 8 + 1 !
        begin
            loop 8 + @ 0 == if ret end
            loop 16 + @ da_len 0 == if loop 8 + 0 ! ret end
            loop -1 ev_run_once ignore drop
        again
    end
end

# Makes ev_run return after the watcher running now.
[* | loop:ptr] -> [*]
word ev_stop 8 + 0 ! end

# The number of live watchers.
[* | loop:ptr] -> [* | n:int]
word ev_count 16 + @ da_len end

# ── Tasks on the loop ────────────────────────────────────────

# Runs async.sl's tasks as sched_run does, until every one has finished, and
# the loop's watchers meanwhile (a watcher's quotation may spawn tasks, and
# cancel a task-group).
[*, loop:ptr | sched:ptr] -> [* | sched:ptr]
word ev_sched_run
    let loop sched in
        sched _async_set_sched_ptr
        sched loop @ _sched_watch
        defer sched -1 as Fd _sched_watch end
        while sched _sched_live do
            sched 160 + loop ev_count !
            sched _sched_poll
            sched 152 + @ if sched 152 + 0 ! loop 0 ev_run_once ignore drop end
            sched _sched_round
        end
        sched
    end
end
