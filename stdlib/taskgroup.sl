# taskgroup - tasks that start together and end together
#
#   import taskgroup.sl
#
#   task-group                              # async.sl's tasks, in a block:
#       q( "a.txt" fetch ) task_start       # each a quotation,
#       q( "b.txt" fetch ) task_start
#   end                                     # both are done here
#
#   2000 task-group-ms                      # with a time limit
#       q( "AAPL" price ) task_call         # a task with a result
#       q( "MSFT" price ) task_call
#       task_result swap task_result +      # waits for each
#   end
#
# `task-group BODY end` is left only when every task started in it has
# finished: at its `end`, and at every other way out (ret, break, a throw).
# So no task outlives its group, and what was there before the group can be
# used by its tasks.  (What BODY itself frees at its end, by a defer or an
# arena-scope in it, is gone while the tasks still run: make that before the
# group.)
#
# Errors.  When a task throws an error that it does not catch, or BODY does,
# the group fails: its other tasks, and BODY when it waits, are cancelled,
# and once all have ended the error is thrown at the group's `end`, where a
# try around it catches it.  The first error counts; later ones are dropped.
# With task-group-ms the group fails with -ETIMEDOUT when its time is up.
#
# Cancelling.  A cancelled task is thrown out of what it waits for: a yield,
# await_fd, async_read, async_write_all, async_accept, async_sleep_ms,
# task_result, task_park or a group's end.  Its open defers, finally parts
# and arena-scopes run; its catch parts do not, so a loop that catches every
# error ends too.  They may wait (to say goodbye, say) and are not cancelled
# again: give what may wait for ever there a time limit (task-group-ms).
# Nothing stops a task that is not waiting: it goes on until it next waits
# or returns, and the group waits for it.  So one that computes for long
# should `yield` now and then.  A task cancelled before it first ran starts,
# and ends where it first waits: what it was given is still freed.
# (When a defer of a task that ends throws an error, and a catch part of the
# task takes that, the task goes on from there and is not cancelled again.)
#
# task_group_cancel ends a group that is no longer needed (the first answer
# came, the server stops).  That is no error: the code after `end` goes on.
# Only when BODY itself was cut off by it does `end` throw -ECANCELED, for
# what BODY would have left is missing.
#
# Groups nest: when an outer one is cancelled, the groups inside end first.
# A task may start others in the group it belongs to (task_start), or in any
# that it was given (task_group_start).
#
# A group opened by a task runs in that task's scheduler.  Opened by code
# that is no task (main, say) it has a scheduler of its own until its end,
# and BODY is a task there: main needs no sched_new, and may wait in it.
#
# Not for compile-time code.  A block with a group costs what a try and a
# defer do and a heap block; a task_start what sched_spawn does.

import stdlib.sl
import errno.sl
import hma.sl
import lang/quot.sl
import except.sl
import async.sl
import lang/short_circuit.sl

# What a cancelled task is thrown, except.sl's and gen.sl's number: no catch
# part is given it.
const __GEN_CLOSING -0x67656e636c6f7365

# How far out a cancelled task is to go is a depth: 1 the whole task, more
# the group it opened that has that depth.

struct TaskGroup
    field first ptr             # its tasks, linked by their next
    field count i64             # how many
    field opener ptr            # the task BODY runs in
    field outer ptr             # the innermost group open there before
    field depth i64
    field failed bool
    field error i64
    field cancelled bool        # its tasks were told to end
    field closing bool          # BODY is over
    field sched ptr
    field before ptr            # the scheduler that was current
    field loop ptr              # with a scheduler of its own: whose stacks it runs on
    field timer ptr             # the time limit's task, 0 for none
    field timer_fd Fd
    field calls ptr             # the task_calls made in it
    field shield ptr            # the opener was ending (it cleans up with
    field old_cancel i64        # this group): its state, for the group's end
    field late i64              # and what it was told meanwhile
    field rec u8 120            # an except.sl record: BODY's, then the end's
    field place u8 96           # --debug: where the error was thrown
end

# A task's result to be.
struct TaskCall
    field state i64             # 0 not yet, 1 done, 2 it ended without
    field value i64
    field task ptr
    field waiter ptr            # the tasks waiting for it
    field next ptr              # in the group's list
end

# A task's record with this file's part of it.
struct __Member
    field task u8 160
    field used bool             # 0: the rest is not set yet
    field cancel i64            # the depth it is to go out to, 0 for none
    field thrown bool           # it was thrown that, and is on its way
    field group ptr             # the group it was started in
    field next ptr
    field prev ptr
    field open ptr              # the innermost group it opened
    field shield ptr            # the innermost one opened while on its way
    field wait_next ptr         # the next one waiting for the same call
    field work ptr              # its quotation
    field rec u8 120            # its outermost try's record
    field call ptr              # its call, 0 for task_start's
end

# This file's part of a task's record zeroed, the first time.
[* | t:__Member] -> [*]
word __member_set
    let t:__Member in
        t.used@ not if
            t 160 + __Member.size 160 - memzero
            1 t.used!
        end
    end
end

# ---------------------------------------------------------------------------
#  Cancelling
# ---------------------------------------------------------------------------

# Where a cancelled task goes on, as if its yield had called it.
[*] -> [*]
word __task_cancelled __GEN_CLOSING throw end
noreturn

# A task that waits is made ready, to be thrown out of its wait.
[* | t:__Member] -> [*]
word __throw_into
    let t:__Member in
        1 t.thrown!
        t t task_ret_sp 8 - task_set_ret_sp
        t task_ret_sp &__task_cancelled !
        t _task_rouse
    end
end

# The task waits at the end of a group.
[* | t:__Member] -> [* | bool]
word __at_end?
    __Member.open@ dup if TaskGroup.closing@ end
end

# A task that cannot be thrown out now is looked at after the round.
[* | t:__Member] -> [*]
word __cancel_later dup _task_told 144 + @ 88 + &__cancel_pending ! end

# After a round: the tasks that were told to end while they ran, or before
# they ever did, and wait now.
[* | sched:ptr] -> [*]
word __cancel_pending
    0
    let sched i in
        sched 88 + 0 !
        begin
            sched i _sched_told i!
            i 0 < if break end
            sched i sched_task
            let t:__Member in
                t.used@ t.cancel@ 0 != and t.thrown@ not and t task_status TASK_DONE != and if
                    t task_ret_sp 0 == if
                        t __cancel_later
                    elif t __at_end? not if
                        # (what was done for it already it is to have first)
                        t _task_settled? if t __cancel_later else t __throw_into end
                    end
                end
            end
            1 i+!
        again
    end
end

# Tells a task to go out to that depth.
[*, t:__Member | depth:int] -> [*]
word __cancel
    let t:__Member depth in
        t task_status TASK_DONE == if ret end
        t.shield@
        let s:TaskGroup in
            # (it cleans up: what is told now counts after that)
            s if
                depth s.depth@ < if
                    s.late@ 0 == depth s.late@ < or if depth s.late! end
                    ret
                end
            end
        end
        t.cancel@
        let before in
            before 0 != before depth <= and if ret end
            depth t.cancel!
            t.thrown@ if ret end
        end
        t __at_end? if t.open@ __cancel_all ret end
        t task_status TASK_RUNNING == t task_ret_sp 0 == or or-if t _task_settled? end if
            t __cancel_later
        else
            t __throw_into
        end
    end
end

# Tells the group's tasks to end, and its BODY.
[* | g:TaskGroup] -> [*]
word __cancel_all
    let g:TaskGroup in
        g.cancelled@ if ret end
        1 g.cancelled!
        g.first@
        while dup do dup 1 __cancel __Member.next@ end
        drop
        g.closing@ not if g.opener@ g.depth@ __cancel end
    end
end

# The group's error, when it is the first, and the end of its tasks.
[*, g:TaskGroup | err:int] -> [*]
word __group_fail
    let g:TaskGroup err in
        g.failed@ if
            err err_free
        else
            1 g.failed!
            err g.error!
            ifdef L2_DEBUG_NAMES
            g.place.addr _exc_place
            endif
        end
        g __cancel_all
    end
end

# ---------------------------------------------------------------------------
#  The tasks
# ---------------------------------------------------------------------------

# A call's task has ended: those that wait for it go on.
[*, c:TaskCall, state:int | value:int] -> [*]
word __call_over
    let c:TaskCall state value in
        value c.value!
        state c.state!
        0 c.task!
        c.waiter@ 0 c.waiter!
        while dup do dup __Member.wait_next@ swap task_wake end
        drop
    end
end

# A task leaves its group; the last one wakes the opener at the group's end.
[* | t:__Member] -> [*]
word __member_gone
    let t:__Member in
        t.work@ qfree
        t.group@
        let g:TaskGroup in
            t.prev@ if t.prev@ t.next@ __Member.next! else t.next@ g.first! end
            t.next@ if t.next@ t.prev@ __Member.prev! end
            g.count.addr -1 +!
            g.count@ 0 == g.closing@ and if g.opener@ task_wake end
        end
    end
end

# What a group's task runs: its quotation, in a try.
[*] -> [*]
word __member
    current_task
    let t:__Member in
        t.rec.addr dup _try_enter _try_save if
            t.work@ qcall
            depth 0 < if "taskgroup.sl: a task took a value from its stack, which is its own and empty at the start: give it what it needs as q( x | x ... )" die end
            depth 0 > if else 0 end
            t.rec.addr _try_leave
            t.call@ if t.call@ 1 rot __call_over else drop end
            t __member_gone
        else
            t.rec.addr _try_thrown
            t.call@ if t.call@ 2 0 __call_over end
            t.group@
            let err g in
                t __member_gone
                err __GEN_CLOSING != if g err __group_fail end
            end
        end
    end
end

# The code of the quotation a group's task runs, 0 for another task.
[* | t:__Member] -> [* | code:ptr]
word _task_work
    let t:__Member in
        t task_entry_fn &__member == if t.work@ @ else 0 end
    end
end

# A task runs this code (not main, nor an event loop's quotation).
[*] -> [* | bool]
word __in_task?
    sched_current
    dup 0 == if ret end
    dup sched_task_count 0 == if drop 0 ret end
    dup sched_current_idx sched_task task_status TASK_RUNNING ==
end

# The innermost group around this code: one it opened, else the one its task
# was started in; 0 outside one.  Hand it to the code that is to cancel the
# group or to start tasks in it.
[*] -> [* | g:TaskGroup]
word task_group_current
    __in_task? not if 0 ret end
    current_task
    let t:__Member in
        t.used@ not if 0 ret end
        t.open@ dup not if drop t.group@ end
    end
end

# A task in the group running q, c its call or 0.
[*, g:TaskGroup, q:Quot | c:TaskCall] -> [*]
word __start
    let g:TaskGroup q c in
        g.sched@ &__member _sched_task
        let t:__Member in
            t __member_set
            q t.work!
            c t.call!
            c if c t TaskCall.task! end
            g t.group!
            g.first@ t.next!
            0 t.prev!
            g.first@ if g.first@ t __Member.prev! end
            t g.first!
            g.count.addr 1 +!
            g.cancelled@ if t 1 __cancel end
        end
    end
end

# task_start in the given group, which must not have ended.
[*, g:TaskGroup | q:Quot] -> [*]
word task_group_start 0 __start end

[*] -> [* | g:TaskGroup]
word __group_here
    task_group_current
    dup 0 == if "taskgroup.sl: a task is started outside a task-group" die end
end

# Starts a task running the quotation q in the innermost group.
# It first runs when the code here waits.  The group owns the quotation: a
# `q( fd | fd @ client )` can be passed and forgotten.
[* | q:( -> )] -> [*]
word task_start __group_here swap 0 __start end

# task_start for a quotation with a result, the cell it leaves on top (0
# when it leaves none): task_result waits for it.  The call is the group's
# and lasts until its end.
[* | q:Quot] -> [* | c:TaskCall]
word task_call
    __group_here
    TaskCall.size halloc
    let q g:TaskGroup c:TaskCall in
        c TaskCall.size memzero
        g.calls@ c.next!
        c g.calls!
        g q c __start
        c
    end
end

# 1 when the call's task has ended.
[* | c:TaskCall] -> [* | bool]
word task_done? TaskCall.state@ 0 != end

# A task no longer waits for the call.
[*, c:TaskCall | t:__Member] -> [*]
word __call_unwait
    let c:TaskCall t:__Member in
        c.waiter.addr
        while dup @ dup t != and do @ __Member.wait_next.addr end
        dup @ if t.wait_next@ ! else drop end
    end
end

# Waits until the call's task has ended.
[* | c:TaskCall] -> [*]
word __call_wait
    current_task
    let c:TaskCall t:__Member in
        c.waiter@ t.wait_next!
        t c.waiter!
        defer c t __call_unwait end
        task_park
    end
end

# The call's result, waited for; -ECANCELED is thrown when its task ended
# without one.  It can be asked for again until the group ends.
[* | c:TaskCall] -> [* | value:int]
word task_result
    let c:TaskCall in
        while c.state@ 0 == do c __call_wait end
        c.state@ 1 != if ECANCELED neg throw end
        c.value@
    end
end

# Cancels the call's task alone (see the top of the file); its group goes on.
[* | c:TaskCall] -> [*]
word task_cancel
    TaskCall.task@ dup if 1 __cancel else drop end
end

# task_cancel for a task that task_start began, by what current_task gives in it.
# It must not have ended: let a defer of the task's forget it.
[* | task:ptr] -> [*]
word cancel_task 1 __cancel end

# ---------------------------------------------------------------------------
#  The group
# ---------------------------------------------------------------------------

# Cancels the group's tasks, and its BODY when that has not ended (see the
# top of the file).  The code that calls it goes on until it next waits.
[* | g:TaskGroup] -> [*]
word task_group_cancel __cancel_all end

# The number of its tasks that have not ended.
[* | g:TaskGroup] -> [* | n:int]
word task_group_count TaskGroup.count@ end

# A scheduler for a group opened outside a task: this code is its first
# task, on the stacks it has, and the scheduler's loop gets a task's stacks.
[* | g:TaskGroup] -> [*]
word __own_sched
    8 sched_new &_sched_loop task_new TASK_SIZE map_alloc
    let g:TaskGroup sched loop t in
        loop g.loop!
        t TASK_RUNNING !
        t 96 + loop 96 + @ !
        t 104 + loop 104 + @ !
        loop 72 + @ 16 -
        dup &_sched_loop !
        sched 32 + swap !
        sched 24 + loop task_data_sp !
        sched 48 + loop 48 + @ !
        sched t sched_add _async_set_sched_ptr
    end
end

[* | timer_fd:Fd] -> [* | g:TaskGroup]
word __group_open
    TaskGroup.size halloc
    let fd g:TaskGroup in
        g TaskGroup.size memzero
        fd g.timer_fd!
        sched_current g.before!
        __in_task? not if g __own_sched end
        sched_current g.sched!
        current_task
        let t:__Member in
            t __member_set
            t g.opener!
            t.open@ g.outer!
            g.outer@ dup if TaskGroup.depth@ else drop 1 end 1 + g.depth!
            g t.open!
            t.thrown@ if
                t.shield@ g.shield!
                t.cancel@ g.old_cancel!
                g t.shield!
                0 t.cancel! 0 t.thrown!
            end
        end
        g.rec.addr _try_enter
        g
    end
end

# task-group's start.
[*] -> [* | g:TaskGroup]
word _group_open -1 as Fd __group_open end

# The task of a time limit.
[* | g:TaskGroup] -> [*]
word __group_timer
    let g:TaskGroup in
        g.timer_fd@ await_readable
        0 g.timer!
        g.count@ 0 == g.closing@ and not if g ETIMEDOUT neg __group_fail end
    end
end

# task-group-ms's start.
[* | ms:int] -> [* | g:TaskGroup]
word _group_open_ms
    dup 0 <= if drop -1 as Fd __group_open dup ETIMEDOUT neg __group_fail ret end
    _async_timer dup if as int throw end drop
    let fd in
        fd __group_open
        let g:TaskGroup in
            g.sched@ &__group_timer _sched_task
            dup g task_push_arg
            g.timer!
            g
        end
    end
end

[* | g:TaskGroup] -> [* | rec:ptr]
word _group_try TaskGroup.rec.addr end

# The opener is being freed (task_free, sched_free), where nothing can wait:
# so are the group's tasks.
[* | g:TaskGroup] -> [*]
word __group_freed
    let g:TaskGroup in
        while g.first@ do
            g.first@
            let t in
                t task_ret_sp t task_free
                # (one that ran has left the group by itself)
                0 == if t __member_gone end
            end
        end
    end
end

# BODY is over: waits until the group's tasks have ended.
[* | g:TaskGroup] -> [* | freed:bool]
word __group_wait
    let g:TaskGroup in
        1 g.closing!
        g.opener@ __Member.cancel@ if g __cancel_all end
        sched_current 0 == if g __group_freed 1 ret end
        g.count@ 0 == if 0 ret end
        g.rec.addr dup _try_enter _try_save if
            while g.count@ do task_park end
            g.rec.addr _try_leave
            0
        else
            # (nothing else throws there)
            g.rec.addr _try_thrown drop
            g __group_freed
            1
        end
    end
end

[* | g:TaskGroup] -> [*]
word __group_end_timer
    let g:TaskGroup in
        g.timer@ if g.timer@ _task_rouse g.timer@ TASK_DONE task_set_status end
        g.timer_fd@ 0 >= if g.timer_fd@ close ignore end
    end
end

# The group's tasks have ended: frees it, and throws what is to be thrown.
# closing: BODY was left by the end of its task or generator.
[*, g:TaskGroup | closing:bool] -> [*]
word __group_over
    let g:TaskGroup closing in
        g __group_end_timer
        g.calls@
        while dup do dup TaskCall.next@ swap hfree end
        drop
        g.opener@ g.depth@ g.failed@ g.error@
        let t:__Member depth failed err in
            g.outer@ t.open!
            t.cancel@
            let cancel in
                cancel depth == if 0 cancel! end
                cancel 0 != if 1 closing! end
                cancel t.cancel!
                cancel 0 != t.thrown!
                # (back to what the opener was ending for)
                t.shield@ g == if
                    g.shield@ t.shield!
                    g.old_cancel@ t.cancel!
                    1 t.thrown!
                    g.late@ if t g.late@ __cancel end
                end
            end
            g.loop@ if
                g.before@ _async_set_sched_ptr
                t TASK_DONE task_set_status
                g.sched@ sched_free
                g.before@ _async_set_sched_ptr
                g.loop@ task_free
            end
            ifdef L2_DEBUG_NAMES
            failed if g.place.addr _exc_place_back end
            endif
            g hfree
            closing if
                failed if err err_free end
                __GEN_CLOSING throw
            end
            failed if err rethrow end
        end
    end
end

# Where task-group's BODY is left.  (On a throw's way out nothing:
# _group_thrown follows.)
[* | g:TaskGroup] -> [*]
word _group_close
    dup _group_try _try_threw? if drop ret end
    dup _group_try _try_leave
    dup __group_wait __group_over
end

# BODY was left by a throw.
[* | g:TaskGroup] -> [*]
word _group_thrown
    dup _group_try _try_thrown
    let g:TaskGroup err in
        1 g.closing!
        g.opener@ __Member.cancel@
        let cancel in
            err __GEN_CLOSING != if
                g err __group_fail
            elif cancel g.depth@ == g.failed@ not and if
                g ECANCELED neg __group_fail
            end
            g __cancel_all
            g __group_wait
            err __GEN_CLOSING == cancel g.depth@ != and or
        end
        g swap __group_over
    end
end
noreturn

# ---------------------------------------------------------------------------
#  The blocks
# ---------------------------------------------------------------------------

# Compile time: a token of each text, at the block's word, added.
[*, tokens:a | texts:any] -> [* | tokens:a]
word _group_tokens
    dup list-length for i in
        swap ct-parser-current 2 pick i list-get token-with-lexeme list-append swap
    end
    drop
end
compile-only

# Compile time: a scope that opener starts and _group_close ends, with a try
# whose record is the group's.
[* | opener:any] -> [*]
word _group_block
    "word" swap ct-op-emit
    "task-group" ct-control-frame-new
    "exits" 1 ct-control-set
    "locals" list-new list-new "__group" list-append _group_tokens ct-control-set
    ct-control-push
    list-new
    list-new "__group" list-append "_group_close" list-append
    _group_tokens ct-scope-on-exit
    list-new
    list-new "__group" list-append "_group_try" list-append "_try_save" list-append
    "0" list-append "==" list-append "if" list-append "__group" list-append
    "_group_thrown" list-append "end" list-append
    _group_tokens ct-parser-inject
end
compile-only

# Compile time: `task-group BODY end`: a block that ends when all the tasks
# started in it have (see the top of the file).
[*] -> [*]
word task-group "_group_open" _group_block end
immediate compile-only throws

# Compile time: `MS task-group-ms BODY end`: a task-group that fails with
# -ETIMEDOUT when it has not ended after so many milliseconds.
[*] -> [*]
word task-group-ms "_group_open_ms" _group_block end
immediate compile-only throws

# Compile time: the blocks end with an `end`, for the scans ahead for one.
[*] -> [*]
word __group_register
    "task-group" ct-parser-register-block-opener
    "task-group-ms" ct-parser-register-block-opener
end
immediate compile-only
__group_register
