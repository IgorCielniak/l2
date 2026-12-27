# l2db_rthreads - recording a program with several threads (a part of tools/l2db.sl).
#
# While recording, one thread runs at a time, the others stand or wait in the
# kernel.  Which one goes on is part of the recording: each switch is an event
# in the same list as the system calls (EV_SWITCH), so the order of everything
# the threads did is known, and is the same when it is gone through again.
#
# fork copies the thread that calls it and no other, so a copy (a Ck) is one
# thread of the kernel, whatever the program has: the other threads are only
# their registers (an Rt), and a switch in the past changes those.  Nothing else
# is needed there, as the system calls are not done.
#
# A switch comes where a system call would wait (the call goes on in the kernel
# and is an event once its thread is chosen again), after one when the thread
# had its share of the time, and where a thread ends.  A thread that calculates
# for long is held anywhere: that place cannot be found again, so a copy is made
# there and what led to it is a gap (see rc-anew).
#
# With `record order SEED` a random number says who goes on, and it is asked
# before and after each system call and at each word that orders threads
# (rt-places): errors that depend on the order come out.
# The same seed gives the same order, as far as the program itself makes it: what
# waits is known from the kernel's state of the thread, not from a time.
#
# With one thread none of this is used (g_rt is 0).

const RT_SELDOM 1048576         # g_rt_many of the orders that change next to never there
const TURN_CALL 19506           # the system call of stdlib/threadorder.sl
const EV_SWITCH -2              # the event: the thread it was, the one it is now, how (SW_...) and the
                                # number of the call that waits (above bit 8)
const SW_AFTER 0                # after something that was done
const SW_WAITS 1                # at a system call, which is still to be done
const SW_GONE 2                 # the thread that was has ended
const SW_PLACE 3                # at a place (rt-places): its address is above bit 16 of the thread's number, and
                                # above bit 8 of this is how often it was come to since the event before

const RT_READY 0                # it stands
const RT_CALL 1                 # it is in the kernel
const RT_DONE 2                 # ... and has come back: pend

const RT_SHARE 10000000         # ns a thread has before another one gets its turn, at a system call
const RT_LONG 50000000          # ... and in a calculation
const RT_QUICK 30000            # ns a system call has before it is one that waits
const RT_SETTLE 5000000000      # ... at most, when its state is looked at
const RT_HOLD 100               # changes at most a thread is held up for the others
const RT_SLOT 1048576           # room in the program for what the kernel writes while others run
const RT_SEEDED_LONG 200000000  # RT_LONG when a seed says who goes on: the time it ran on a CPU,
                                # so that a busy machine changes nothing
const NT_XSTATE 0x202
const PT_GETREGSET 0x4204
const PT_SETREGSET 0x4205

const NEW_THREAD -1             # among an event's memory: the thread that clone made (as rt-new-add has it)

# What a thread waits for, or a word orders
const WT_MUTEX 'm'
const WT_RW 'r'
const WT_COND 'c'
const WT_SEM 's'
const WT_END 'e'                # the end of a thread
const WT_FUTEX 'f'              # none of those: a futex

# A thread
struct Rt
    field num 8                 # its number (thread N)
    field tid Pid
    field st 8                  # RT_...
    field pend 8                # what waitpid said of it
    field ctid 8                # the cell that is 0 when it ends (0: none)
    field since 8               # when it stood still
    field regs 8                # its registers while it does not run (216 bytes), and
    field xs 8                  # those of SSE and AVX (0: none), so many bytes
    field xsn 8
    field class 8               # the system call it is in: how it is kept,
    field nr 8                  # its number, and
    field sum 8                 # its arguments
    field slot 8                # its room in the program (0: none)
    field moved 8               # how many places the call writes go there (MOVES at most)
    field moves 1600            # them: MOVE_CELLS each (rt-away)
    field rank 8                # with a seed: the one with the highest goes on
    field held 8                # ... how many locks it has (as its places say),
    field last 8                # ... the others go on as long as they can, until this many changes were made
    field did 8                 # what the word of the C library that it called last orders (WT_...), and
    field arg 8                 # that word's arguments
    field arg2 8
end

global g_rt                     # the program's threads (a dyn_arr of Rt; 0: it has had only one)
global g_rt_cur                 # the number of the one that runs
global g_rt_lead                # the process's id (g_pid is the thread's that runs)
global g_rt_since               # when it was chosen
global g_rt_want                # the thread a step is waited for (0: none), and
global g_rt_came                # that it runs again
global g_rt_slots               # rooms of threads that ended (a dyn_arr)
global g_rt_kid                 # a thread whose first stop came
global g_rt_viewed              # the thread that rt-view was called for

global g_rt_dead                # rt-break was called

global g_rt_order               # 1: g_rt_seed says who goes on
global g_rt_seed
global g_rt_changes             # how often another thread went on
global g_rt_many                # how many loads and stores there are between two turns, about (rt-turns)
global g_rt_asked               # and how often it was asked
global g_rt_tries               # so many seeds are tried, from g_rt_seed on (0: only that one)
global g_rt_trying              # 1: that is done now
global g_rt_code                # the exit code the program is about to end with (-1: it is not)
global g_rt_rng                 # the random numbers
global g_rt_rate                # another thread goes on once in so many times
global g_rt_ranked              # 1: it is the one with the highest rank, 0: any
global g_rt_low                 # the lowest rank

global g_rt_words               # what the places are of: WORD_CELLS each, the address, the sign (see
                                # RT_WORDS), what it orders (WT_...), where its argument is (ARG_...)
global g_rt_nested              # 1: a thread that takes a second lock is often made to wait before it
global g_rt_known               # rt-places was called
global g_rt_on                  # the place the thread that runs stands at, already counted (or not to be)

global g_rp_rt                  # the same of the process in the past, and
global g_rp_cur                 # the one it is
global g_rp_came                # how often it came to the next event's place (rp-place-at)
global g_rc_srt                 # ... of the one the user looks at (see g_rc_saved)
global g_rc_scur

# ---------------------------------------------------------------------------
#  The threads
# ---------------------------------------------------------------------------

#rt-new [* | num] -> [* | rt]
word rt-new
    Rt.size alloc
    let n t:Rt in
        t Rt.size memzero
        n t.num! 216 alloc t.regs!
        t
    end
end

#rt-free [* | rt] -> [*]
word rt-free
    let t:Rt in t.regs@ 216 free t.xs@ if t.xs@ t.xsn@ free end t Rt.size free end
end

#rt-clone-of [* | rt] -> [* | rt]
word rt-clone-of
    let t:Rt in
        0 rt-new
        let c:Rt in
            c.regs@
            let r in
                c t Rt.size memcpy 2drop
                r c.regs! r t.regs@ 216 memcpy 2drop
            end
            t.xs@ if t.xsn@ alloc c.xs! c.xs@ t.xs@ t.xsn@ memcpy 2drop end
            c
        end
    end
end

#rts-clone [* | set] -> [* | set]
word rts-clone
    let s in
        s not if 0 ret end
        s da_len da_new
        let c in
            s da_len for i in c s i da_get rt-clone-of da_push c! end
            c
        end
    end
end

#rts-free [* | set] -> [*]
word rts-free let s in s if s da_len for i in s i da_get rt-free end s da_free end end end

#rts-find [*, set | num] -> [* | rt]
# The thread of that number, or 0.
word rts-find
    let s n in
        s if s da_len for i in s i da_get Rt.num@ n == if s i da_get ret end end end
        0
    end
end

#rts-drop [*, set | num] -> [*]
word rts-drop
    let s n in
        s da_len for i in
            s i da_get Rt.num@ n == if s i da_remove rt-free drop ret end
        end
    end
end

#rt-of-tid [* | tid] -> [* | rt]
word rt-of-tid
    let id in
        g_rt @ if g_rt @ da_len for i in g_rt @ i da_get Rt.tid@ id == if g_rt @ i da_get ret end end end
        0
    end
end

#rt-now [*] -> [* | rt]
# The thread that runs.
word rt-now g_rt @ g_rt_cur @ rts-find end

#thr-id [*] -> [* | id]
# What tells the thread looked at from others: its number while recording, or its id.
word thr-id
    g_rc @ if
        g_rc_past @ g_rc_saved @ or if g_rp_rt @ if g_rp_cur @ else 1 end
        else g_rt @ if g_rt_cur @ else 1 end end
        ret
    end
    g_tid @
end

#rt-xs-get [* | rt] -> [*]
# The SSE and AVX registers of the thread g_pid kept.
word rt-xs-get
    let t:Rt in
        t.xs@ not if 8192 t.xsn! 8192 alloc t.xs! end
        g_rc_buf @ 200 + t.xs@ ! g_rc_buf @ 208 + t.xsn@ !
        PT_GETREGSET g_pid @ NT_XSTATE g_rc_buf @ 200 + pt 0 <
        g_rc_buf @ 208 + @
        let bad n in
            bad if t.xs@ t.xsn@ free 0 t.xs! 0 t.xsn! ret end
            # (no more room than they need, from the first time on)
            n t.xsn@ != if
                n alloc
                let b in b t.xs@ n memcpy 2drop t.xs@ t.xsn@ free b t.xs! n t.xsn! end
            end
        end
    end
end

#rt-xs-set [* | rt] -> [*]
word rt-xs-set
    let t:Rt in
        t.xs@ not if ret end
        g_rc_buf @ 200 + t.xs@ ! g_rc_buf @ 208 + t.xsn@ !
        PT_SETREGSET g_pid @ NT_XSTATE g_rc_buf @ 200 + pt drop
    end
end

#rt-keep [* | rt] -> [*]
# The registers (g_regs) of the thread g_pid kept: it does not run on.
word rt-keep let t:Rt in t.regs@ g_regs @ 216 memcpy 2drop t rt-xs-get end end

# ---------------------------------------------------------------------------
#  Recording: a thread starts and ends
# ---------------------------------------------------------------------------

#rt-start [*] -> [*]
# The program is about to have a second thread: the first one is known.
word rt-start
    g_rt @ if ret end
    8 da_new g_rt! 8 da_new g_rt_slots!
    g_pid @ g_rt_lead!
    0 thr-at let t:Thr in t.num@ g_rt_cur! end
    g_rt_cur @ rt-new
    let t:Rt in g_pid @ t.tid! t rt-rank g_rt @ t da_push g_rt! end
    monotonic_ns g_rt_since!
end

#rt-slot [* | rt] -> [*]
# Room for the thread in the program (the thread that runs maps it).
word rt-slot
    let t:Rt in
        t.slot@ if ret end
        g_rt_slots @ da_len if g_rt_slots @ da_pop t.slot! g_rt_slots! ret end
        rt-map let a in a 0 > if a t.slot! end end
    end
end

#rt-map [*] -> [* | address]
# RT_SLOT bytes mapped by the program.
word rt-map
    g_rc_save @ g_regs @ 216 memcpy 2drop
    R_RAX 9 rc-reg! R_ORIG -1 rc-reg! R_RIP g_rc_sys @ rc-reg!
    R_RDI 0 rc-reg! R_RSI RT_SLOT rc-reg! R_RDX 3 rc-reg! R_R10 0x4022 rc-reg! R_R8 -1 rc-reg! R_R9 0 rc-reg!
    rc-regs! rc-call-run drop rc-call-end
end

#thread-clone? [*] -> [* | flag]
# The system call the program enters makes a thread.
word thread-clone?
    R_ORIG reg 56 == if R_RDI reg
    elif R_ORIG reg 435 == if R_RDI reg 8 mem-load drop
    else 0 end
    0x10000 band 0 !=
end

#rt-spawn [*, nr | sum] -> [* | why]
# The program, stopped where it enters clone or clone3, through it: a thread
# more, which stands until it is chosen.
word rt-spawn
    rt-start
    let nr sum in
        nr 56 == if R_RDI reg R_RDX reg R_R10 reg
        else R_RDI reg let a in a 8 mem-load drop a 24 + 8 mem-load drop a 16 + 8 mem-load drop end end
        let flags ptid ctid in
            PT_O_CLONE rc-options
            0 0 g_rt_kid!
            let kid in
                begin
                    PT_SYSCALL 0 rc-resume rc-raw
                    let s in
                        s 255 band 127 != if s stop-of ret end
                        s 16 shr PT_EV_CLONE == if PT_GETEVENTMSG g_pid @ 0 g_rc_buf @ pt drop g_rc_buf @ @ kid! g_rt_kid @ kid != if kid wait-for 2drop end
                        else get-regs break end
                    end
                again
                0 rc-options
                R_RAX reg
                let r in
                    # (a signal came first: the call is as if not made yet)
                    kid not r -512 <= and r -516 >= and if -1 ret end
                    rc-clean-flags rip g_rc_exit! nr g_rc_exitnr!
                    0
                    let m in
                        kid if
                            rt-now rt-slot
                            flags 0x100000 band if m ptid 4 out-add m! end
                            m kid flags 0x200000 band if ctid else 0 end rt-new-add m!
                            flags 0x1000000 band if m ctid 4 out-add m! end
                        end
                        nr r sum m ev-keep
                    end
                end
            end
            rt-places g_rc_stepping @ not if bps-insert end
            rc-copy-now? if 0 rc-copy end
            rt-turn
        end
    end
end

#rt-new-add [*, mem, kid | ctid] -> [* | mem]
# The new thread known, and put into the event: NEW_THREAD, how many bytes,
# its number, its ctid, its id, its registers.
word rt-new-add
    let m kid ctid in
        1 g_thr_n+! g_thr_n @ rt-new g_pid @
        let t:Rt was in
            kid t.tid! ctid t.ctid! monotonic_ns t.since! t rt-rank
            kid rc-pid! get-regs
            0 rc-options rc-clean-flags get-regs
            t rt-keep
            g_rt @ t da_push g_rt!
            was rc-pid! get-regs
            t rt-slot
            m not if 32 strbuf_new m! end
            m NEW_THREAD 8 strbuf_append_le 240 8 strbuf_append_le
            t.num@ 8 strbuf_append_le ctid 8 strbuf_append_le kid 8 strbuf_append_le
            t.regs@ 216 strbuf_append
        end
    end
end

#rt-alone? [*] -> [* | flag]
# No other thread is there.
word rt-alone? g_rt @ if g_rt @ da_len 1 == else 1 end end

#rt-exit [* | sum] -> [* | why]
# The thread that runs, stopped where it enters exit, ends; another goes on.
word rt-exit
    let sum in
        rt-now
        let t:Rt in
            PT_SYSCALL 0 rc-resume
            begin
                t.tid@ WAIT_ALL WNOHANG bor waitpid
                let p s in p if break end end
                # (the main thread says nothing until the others have ended)
                t.tid@ g_rt_lead @ == if t.tid@ rt-zombie? if break end end
                20000 sleep_ns
            again
            0
            let m in
                t.ctid@ if 32 strbuf_new t.ctid@ 8 strbuf_append_le 4 8 strbuf_append_le 0 4 strbuf_append_le m! end
                60 0 sum m ev-keep
            end
            t.slot@ if g_rt_slots @ t.slot@ da_push g_rt_slots! end
            t.num@
            let n in
                g_rt @ n rts-drop
                rt-next n SW_GONE rt-to
            end
        end
    end
end

#rt-zombie? [* | tid:Pid] -> [* | flag]
word rt-zombie? rt-state dup 0 == swap 'Z' == or end

#rt-state [* | tid:Pid] -> [* | letter]
# What the kernel says it does: 'S' it waits, 'R' it runs, 't' it stands,
# 'Z' it has ended; 0 when it is gone.
word rt-state
    let id in
        id "stat" proc-path
        let pa pn in
            pa pn 0 0 open_file pa pn str_free
            let fd in
                fd 0 < if 0 ret end
                fd g_rc_buf @ 64 syscall.read fd close ignore
                let n in
                    n 0 <= if 0 ret end
                    g_rc_buf @ n ")" last_index_of let k in k 0 < k 2 + n >= or if 0 else g_rc_buf @ k + 2 + u8@ end end
                end
            end
        end
    end
end

# ---------------------------------------------------------------------------
#  Recording: whose turn it is
# ---------------------------------------------------------------------------

#rt-stash [*, tid | status] -> [*]
# What waitpid said of a thread that does not run now.
word rt-stash
    let id s in
        id rt-of-tid
        let t:Rt in
            # (a new thread's first stop may come before clone's)
            t not if id g_rt_kid! ret end
            # (a stop for all of them, SIGCONT's too: it says nothing)
            s 16 shr PT_EV_STOP == g_ctl_stop @ not and if PT_SYSCALL id 0 0 pt drop ret end
            s t.pend! RT_DONE t.st!
        end
    end
end

#rt-poll [*] -> [*]
# The threads whose system calls are done; the one that runs stands, or is
# itself in one.
word rt-poll
    g_rt @ da_len for i in
        g_rt @ i da_get
        let t:Rt in
            t.st@ RT_CALL == if
                t.tid@ WAIT_ALL WNOHANG bor waitpid
                let p s in p 0 > if p s rt-stash end end
            end
        end
    end
end

#rt-settle [*] -> [*]
# Each thread in the kernel waits there or has come back: what the last system
# call woke up is known.
word rt-settle
    monotonic_ns RT_SETTLE +
    let until in
        g_rt @ da_len for i in
            g_rt @ i da_get
            let t:Rt in
                while t.st@ RT_CALL == do
                    t.tid@ rt-state
                    t.tid@ WAIT_ALL WNOHANG bor waitpid
                    let state p s in
                        p 0 > if p s rt-stash
                        elif state 'S' == if break end
                    end
                    monotonic_ns until > if break end
                end
            end
        end
    end
end

#rt-dead? [*] -> [* | flag]
# Every thread waits in a futex, without a time, and nothing is there that could
# wake one up: no signal of a timer or a child that the program handles.
word rt-dead?
    g_rt @ da_len for i in
        g_rt @ i da_get
        let t:Rt in
            t.st@ RT_CALL != t.nr@ 202 != or if 0 ret end
            t.regs@ R_R10 + @ if 0 ret end
            t.regs@ R_RSI + @ 127 band
            # (FUTEX_WAIT, LOCK_PI, WAIT_BITSET, WAIT_REQUEUE_PI, LOCK_PI2)
            let op in op 0 == op 6 == or op 9 == or op 11 == or op 13 == or not if 0 ret end end
        end
    end
    g_ctl_stop @ if 0 ret end
    rt-settle
    g_rt @ da_len for i in
        g_rt @ i da_get let t:Rt in t.st@ RT_CALL != if 0 ret end t.tid@ rt-state 'S' != if 0 ret end end
    end
    "SigCgt:" 14 sig-in? "SigCgt:" 17 sig-in? or if 0 ret end
    31 for i in "SigCgt:" i 34 + sig-in? if 0 ret end end
    1
end

#rt-break [* | rt] -> [*]
# The thread is made to come out of its system call, which counts as not made.
word rt-break
    let t:Rt in
        1 g_rt_dead! 0 g_rc_exit!
        PT_INTERRUPT t.tid@ 0 0 pt drop
        t.tid@ wait-for rt-stash
    end
end

#rt-dead-say [*] -> [* | why]
# The program stands where one of the threads that wait for each other is
# about to.
word rt-dead-say
    W_ENTER 0 rec-way
    "Deadlock: every thread waits for another one" say
    0 g_hide! wt-tell
    "deadlock" reason Stop.signal
end

#rt-other [*] -> [* | rt]
# The thread, but the one that runs, whose turn it is: the one a step is
# waited for, else the one that stood longest, or what the seed says (0: none
# can go on).
word rt-other
    g_rt_order @ g_rt_want @ not and if rt-ready-most ret end
    0
    let best:Rt in
        g_rt @ da_len for i in
            g_rt @ i da_get
            let t:Rt in
                t.num@ g_rt_cur @ != t.st@ RT_CALL != and if
                    t.num@ g_rt_want @ == if t ret end
                    best 0 == if 1 else t.since@ best.since@ < end if t best! end
                end
            end
        end
        best
    end
end

#rt-next [*] -> [* | rt]
# ... waited for: the one that runs cannot go on.
word rt-next
    begin
        # (the end of a thread wakes who waits for it)
        g_rt_order @ if rt-settle else rt-poll end
        rt-other dup if ret end drop
        rt-dead? if g_rt @ 0 da_get rt-break else rt-wait end
    again
end

#rt-wait [*] -> [*]
# Until something happens; Ctrl-C and pause reach a thread that waits.
word rt-wait
    0 thr-at
    let t:Thr in
        # (one that went into its call as Ctrl-C came may not have heard it)
        rt-ask
        1 t.run! g_ctl_stop @ if 10 else -1 end wait-look 0 t.run!
        # (the one that ended does not hear it)
        rt-ask
    end
end

#rt-ask [*] -> [*]
# The stop asked for, told to each thread that waits.
word rt-ask
    g_ctl_stop @ not if ret end
    g_rt @ da_len for i in g_rt @ i da_get let o:Rt in o.st@ RT_CALL == if PT_INTERRUPT o.tid@ 0 0 pt drop end end end
end

#rt-to [*, rt, from | how] -> [* | why]
# The thread goes on instead of the one of the number from: an event (-1, or
# why the program stops).
word rt-to 0 rt-to-at end

#rt-to-at [*, rt, from, how | place] -> [* | why]
# ... with the address of the place it happens at (0: none).
word rt-to-at
    let t:Rt from how at in
        g_rc_evs @ EV_SWITCH da_push from da_push t.num@ at 16 shl bor da_push how da_push 0 da_push g_rc_evs!
        ev-count rec-event
        t.num@ g_rt_cur! monotonic_ns g_rt_since! 0 t.last! 1 g_rt_changes+!
        t.tid@ rc-pid! t.tid@ g_rc_live! 0 thr-at let h:Thr in t.num@ h.num! end
        get-regs rip g_rt_on!
        0 g_rc_exit! 0 g_rc_here! 0 g_rc_crowd!
        t.num@ g_rt_want @ == if 1 g_rt_came! end
        t.st@ RT_READY t.st!
        RT_DONE == if t.pend@ t.class@ t.nr@ t.sum@ rt-done else -1 end
    end
end

#rt-rank [* | rt] -> [*]
word rt-rank g_rt_order @ if 1000000 rt-lot 1 + Rt.rank! else drop end end

#rt-lot [* | n] -> [* | x]
# A random number below n.
word rt-lot g_rt_rng @ swap rng_below end

#rt-order-start [*] -> [*]
# A recording starts: the seed says how often another thread goes on, and
# whether it is any or each has a rank, which it loses now and then (so one may
# stand for long).
word rt-order-start
    -1 g_rt_code!
    g_rt_order @ not if ret end
    g_rt_rng @ not if RNG_SIZE alloc g_rt_rng! end
    g_rt_rng @ g_rt_seed @ xs64_init drop
    2 4 rt-lot shl g_rt_rate! 2 rt-lot g_rt_ranked! 4 rt-lot g_rt_nested! 0 g_rt_low! 0 g_rt_changes!
    # (in one of three orders next to never at loads and stores: where they change
    # there, threads rarely stand between two locks each)
    9 rt-lot dup 5 > if drop RT_SELDOM else 1 swap shl end g_rt_many! 0 g_rt_asked!
end

#rt-asks? [*] -> [* | flag]
# The system call just made is _tc_ask's, and another thread is to go on.  (It
# is made before each thread's start too: not there in the orders that leave loads
# and stores alone, or the first thread is through before the second one is.)
word rt-asks? g_rc_exitnr @ TURN_CALL == g_rt_order @ and g_rt_many @ RT_SELDOM < and end

#rt-turns [*] -> [* | n]
# How many loads and stores a program built with --check-threads=order makes until
# it asks again (_tc_ask): another thread is to go on then.  Few or many, as the seed
# says, and more as it goes on: a program that makes many of them is to end too.
word rt-turns
    1 g_rt_asked+!
    g_rt_many @ 2 * g_rt_asked @ 8 shr 40 min shl rt-lot 1 +
end

#rt-hold [* | rt] -> [*]
# The others go on as long as they can: but not for ever, as they may ask again
# and again for something this one is to do.
word rt-hold g_rt_changes @ RT_HOLD + Rt.last! end

#rt-held? [* | rt] -> [* | flag]
word rt-held? Rt.last@ g_rt_changes @ > end

#rt-ready-most [*] -> [* | rt]
# The thread that goes on by the seed, but the one that runs (0: none can).
word rt-ready-most
    0 0
    let best:Rt n in
        g_rt @ da_len for i in
            g_rt @ i da_get
            let t:Rt in
                t.num@ g_rt_cur @ != t.st@ RT_CALL != and best if t rt-held? best rt-held? <= else 1 end and if
                    best if t rt-held? best rt-held? < if 0 best! 0 n! end end
                    n 1 + n!
                    g_rt_ranked @ if best 0 == if 1 else t.rank@ best.rank@ > end else n rt-lot 0 == end
                    if t best! end
                end
            end
        end
        best
    end
end

#rt-chosen [* | once] -> [* | rt]
# The seed is asked: the thread to go on instead of the one that runs (0:
# none), once in so many times (1: it gives its turn up).
word rt-chosen
    let once in
        monotonic_ns g_rt_since!
        once rt-lot 0 ==
        let turn in
            g_rt_ranked @ not turn not and if 0 ret end
            rt-now rt-ready-most
            let t:Rt o:Rt in
                o if o rt-held? once 1 != and if 0 ret end end
                g_rt_ranked @ if
                    turn if g_rt_low @ 1 - dup g_rt_low! t.rank! end
                    o if o.rank@ t.rank@ < if 0 ret end end
                end
                o
            end
        end
    end
end

#rt-before [*] -> [* | why]
# The program, stopped where it enters a system call: another thread goes on
# before it is made, when the seed says so (-2: not).
word rt-before
    g_rt_order @ not g_rc_stepping @ or rt-alone? or R_ORIG reg TURN_CALL == or if -2 ret end
    g_rt_rate @ rt-chosen
    let o in
        o not if -2 ret end
        R_ORIG reg rc-cancel
        rt-now let nr t:Rt in t rt-keep o g_rt_cur @ SW_WAITS nr 8 shl bor rt-to end
    end
end

#rt-turn [*] -> [* | why]
# The program is just after a system call: another thread goes on, when this
# one had its share.
word rt-turn
    g_rt @ not if -1 ret end
    g_rc_stepping @ rt-alone? or if -1 ret end
    g_rt_order @ if rt-settle g_rc_exitnr @ 24 == rt-asks? or if 1 else g_rt_rate @ end rt-chosen
    else
        monotonic_ns g_rt_since @ - RT_SHARE < g_rc_exitnr @ 24 != and if -1 ret end
        rt-poll rt-other
    end
    let o in
        o not if -1 ret end
        # (between a load and a store: what the others do meanwhile is what is looked for)
        rt-asks? if 2 rt-lot if rt-now rt-hold end end
        rt-now let t:Rt in t rt-keep monotonic_ns t.since! end
        o g_rt_cur @ SW_AFTER rt-to
    end
end

# ---------------------------------------------------------------------------
#  Places where threads change
# ---------------------------------------------------------------------------

# A lock that is free is taken without a system call, so with `record order` the
# seed is asked at the words that order threads too: l2db has an int3 of its own
# at each (in g_bps, numbered BP_PLACE, how often the thread came there since
# the last event where others have g_hide), from the second thread on.  Asked
# before such a word is enough: what a thread does between two of them no other
# one sees, unless the program has a race.  The switch says the address and how
# manieth time it was, so it is found again exactly.
#
# Atomic words are always inlined: they are known by their bytes.  (A read or
# a write alone is as any other.)

const BP_PLACE -2
const WORD_CELLS 4
const ARG_RDI 0
const ARG_TOP 1                 # on the data stack
const ARG_NONE 2                # it is not known
const ARG_C 3                   # rdi and rsi, of a word of the C library
# (+: it takes a lock, -: it gives one back, ?: it takes it when it is free)
const RT_WORDS "+__mutex_lock ?__mutex_trylock -mutex_unlock .__cond_wait .cond_signal .cond_broadcast .__sem_wait .sem_post .sem_trywait +rw_read_lock +rw_write_lock -rw_read_unlock -rw_write_unlock"
const RT_C_WORDS "+pthread_mutex_lock ?pthread_mutex_trylock +pthread_mutex_timedlock +pthread_mutex_clocklock -pthread_mutex_unlock +pthread_rwlock_rdlock +pthread_rwlock_wrlock .pthread_rwlock_tryrdlock .pthread_rwlock_trywrlock +pthread_rwlock_timedrdlock +pthread_rwlock_timedwrlock -pthread_rwlock_unlock .pthread_cond_wait .pthread_cond_timedwait .pthread_cond_signal .pthread_cond_broadcast +pthread_spin_lock .pthread_spin_trylock -pthread_spin_unlock .sem_wait .sem_trywait .sem_timedwait .sem_post +mtx_lock ?mtx_trylock +mtx_timedlock -mtx_unlock .cnd_wait .cnd_timedwait .cnd_signal .cnd_broadcast"

#rt-places [*] -> [*]
# The places found (once in a recording, when the libraries are there).
word rt-places
    g_rt_order @ not g_rt_known @ or if ret end
    1 g_rt_known! 64 da_new g_rt_words!
    RT_WORDS split_ws RT_C_WORDS split_ws
    let ours cs in
        g_syms @ da_len for k in
            g_names @ k strlist_get rt-plain
            let a n in
                a n ours rt-one-of a n cs rt-one-of g_syms @ k da_get
                let how c s in
                    g_elf @ s elf_sym_value
                    let at in
                        how if at how a n rt-what g_elf @ s elf_sym_name rt-arg rt-place-add
                        elif c if at c a n rt-what a n rt-c-arg rt-place-add end
                    end
                end
            end
        end
        rt-places-atomic
        cs rt-places-lib
        ours strlist_free cs strlist_free
    end
end

#rt-plain [*, addr | len] -> [*, addr | len]
# A word's name without its file.
word rt-plain let a n in a n ":" last_index_of let k in a k 1 + + n k 1 + - end end end

#rt-one-of [*, addr, len | list] -> [* | how]
# The sign before the name in the list (0: it is not there).
word rt-one-of
    let a n l in
        l strlist_len for i in l i strlist_get let b m in b 1 + m 1 - a n streq if b u8@ ret end end end
        0
    end
end

#rt-what [*, name | len] -> [* | what]
# What the word orders.
word rt-what
    let a n in
        a n "cond" index_of 0 >= a n "cnd" index_of 0 >= or if WT_COND ret end
        a n "sem" index_of 0 >= if WT_SEM ret end
        a n "rw" index_of 0 >= if WT_RW ret end
        WT_MUTEX
    end
end

#rt-arg [*, symbol | len] -> [* | where]
# Where a word of threads.sl has its argument: a symbol "w_..." takes it from the data
# stack, "wr_..." has it in registers, an :asm word's only one in rdi.
word rt-arg
    let a n in
        a n "w_" starts_with? if ARG_TOP
        elif a n "wr_rw" starts_with? if ARG_NONE
        else ARG_RDI end
    end
end

#rt-c-arg [*, name | len] -> [* | where]
# The same of a C word.  (Whether a lock was got in time is not known: not noted.)
word rt-c-arg
    let a n in a n "timedlock" index_of 0 >= a n "timedrdlock" index_of 0 >= or a n "timedwrlock" index_of 0 >= or a n "clocklock" index_of 0 >= or end
    if ARG_NONE else ARG_C end
end

#rt-place-add [*, address, how, what | arg] -> [*]
word rt-place-add
    let a how what arg in
        a rt-place-at 0 >= if ret end
        a BP_PLACE 0 bp-add
        g_rt_words @ a da_push how da_push what da_push arg da_push g_rt_words!
    end
end

#rt-place-at [* | address] -> [* | i]
# The place at the address, or -1.
word rt-place-at
    let a in
        g_rt_known @ if bp-count for i in i bp-addr a == i bp-num BP_PLACE == and if i ret end end end
        -1
    end
end

#rt-places-atomic [*] -> [*]
# The locked instructions as atomic_add, atomic_sub, atomic_cas,
# atomic_cmpxchg and mutex_trylock have them, but for those in a word of
# RT_WORDS.
word rt-places-atomic
    g_rc_text @ not if ret end
    g_text_hi @ g_text_lo @ - 5 - 0 max for i in
        g_rc_text @ i +
        let p in
            p u8@ 0xf0 == if
                p 1 + u8@ 0x48 == if p 2 + else p 1 + end u32@ 0xffffff band
                let x in
                    x 0x0fb10f == x 0x07c10f == or if
                        g_text_lo @ i +
                        let a in
                            a sym-find let k in k 0 < if 1 else g_elf @ g_syms @ k da_get elf_sym_value rt-place-at 0 < end end
                            if
                                # (the 32-bit one is mutex_trylock's)
                                a p 1 + u8@ 0x48 != x 0x0fb10f == and if '?' else '.' end WT_MUTEX ARG_RDI rt-place-add
                            end
                        end
                    end
                end
            end
        end
    end
end

#rt-places-lib [* | names] -> [*]
# Those of the C library the program has mapped.
word rt-places-lib
    let names in
        maps-of not if 2drop ret end
        let a n in
            a n lines
            let l in
                l strlist_len for i in
                    l i strlist_get split_ws
                    let f in
                        f strlist_len 6 == if
                            f 5 strlist_get f 2 strlist_get
                            let pa pn oa on in
                                oa on "00000000" streq pa pn "/libc.so" index_of 0 >= pa pn "/libpthread" index_of 0 >= or and if
                                    f 0 strlist_get 45 split_char
                                    let r in
                                        "0x" r 0 strlist_get str_cat parse_int drop pa pn elf_open
                                        let base e in e if e base names rt-places-in e elf_free end end
                                        r strlist_free
                                    end
                                end
                            end
                        end
                        f strlist_free
                    end
                end
                l strlist_free
            end
            a n str_free
        end
    end
end

#rt-places-in [*, elf, base | names] -> [*]
word rt-places-in
    let e base names in
        e elf_dynamic
        e elf_sym_count for i in
            e i elf_sym_value
            let v in
                v if e i elf_sym_name names rt-one-of let how in
                    how if base v + how e i elf_sym_name rt-what e i elf_sym_name rt-c-arg rt-place-add end
                end end
            end
        end
    end
end

#rt-places-off [*] -> [*]
# The recording is over.
word rt-places-off
    g_rt_known @ not if ret end
    0 g_rt_known! 0 g_rt_on! g_rt_words @ da_free wt-forget
    BP_PLACE bps-drop drop
end

#rt-places-on? [*] -> [* | flag]
# Their int3s are to be in the program: in the past they are not needed.
word rt-places-on? g_rc_past @ g_rc_saved @ or rt-alone? or not end

#rt-anew [*] -> [*]
# An event, or a copy: the times are counted from here.
word rt-anew
    g_rt_known @ g_rc_past @ not and g_rc_saved @ not and if
        rip g_rt_on!
        bp-count for i in i bp-num BP_PLACE == if g_bps @ i 4 * 3 + 0 da_set_at end end
    end
end

#rt-came [*] -> [*]
# The thread went on to rip: counted, when that is a place.
word rt-came
    rip rt-place-at
    let i in i 0 >= if g_bps @ i bp-hide 1 + i 4 * 3 + swap da_set_at rip g_rt_on! end end
end

#rt-at-place? [*] -> [* | flag]
# The thread stands at a place where the seed was asked, or is not to be.
word rt-at-place? g_rt_known @ if rip g_rt_on @ == rip rt-place-at 0 >= and else 0 end end

#rt-user-bp? [*] -> [* | flag]
# The thread is at the user's breakpoint: go is to stop.
word rt-user-bp? rip bp-at 0 >= rip g_rc_here @ == and end

#rt-place [*] -> [* | why]
# The thread that runs came to the int3 of a place: another one goes on, when
# the seed says so.
word rt-place
    R_RIP rip 1 - rc-reg! rc-regs!
    rt-came rip rec-at rip g_rc_here!
    rt-place-rate
    rt-alone? if drop -1 ret end
    rt-chosen
    let o in
        o not if -1 ret end
        rt-now rt-keep
        rt-now let t:Rt in t.held@ 1 > g_rt_nested @ and rip rt-how '+' == and if t rt-hold end end
        o g_rt_cur @ SW_PLACE rip rt-place-at bp-hide 8 shl bor rip rt-to-at
        dup -1 == if rc-copy-now? if 0 rc-copy end end
    end
end

#rt-place-rate [*] -> [* | once]
# Another thread goes on once in so many times at this place: threads that wait
# for each other's lock got there because one was held up with one lock taken
# and before the next.  (It is, until the others wait: Rt.last.)
word rt-place-rate
    g_rt_rate @ rip rt-now
    let rate a t:Rt in
        a rt-how
        let how in
            how '+' == if
                t.held@ g_rt_nested @ and if 2 rate! end
                t.held@ 1 + t.held!
                a rt-lock let m what in m if m what a wt-took end end
            elif how '-' == if t.held@ 1 - 0 max t.held! a rt-lock drop let m in m if m wt-gave end end end
        end
        a rt-word let k in
            k 3 + g_rt_words @ swap da_get ARG_C == if g_rt_words @ k 2 + da_get t.did! R_RDI reg t.arg! R_RSI reg t.arg2! end
        end
        rate
    end
end

#rt-word [* | address] -> [* | k]
# Where the place is in g_rt_words.
word rt-word
    let a in g_rt_words @ da_len WORD_CELLS / for i in g_rt_words @ i WORD_CELLS * da_get a == if i WORD_CELLS * ret end end 0 end
end

#rt-how [* | address] -> [* | sign]
word rt-how rt-word 1 + g_rt_words @ swap da_get end

#rt-lock [* | address] -> [*, lock | what]
# The argument of the word whose place this is, the thread being there (0: it is
# not known).
word rt-lock
    rt-word
    let k in
        g_rt_words @ k 3 + da_get
        let arg in arg ARG_NONE == if 0 elif arg ARG_TOP == if R_R12 reg peek else R_RDI reg end end
        g_rt_words @ k 2 + da_get
    end
end

#rt-tries [*] -> [* | lock]
# The thread is about to take the lock if it is free, and it is (else 0).
word rt-tries
    rip rt-how '?' != if 0 ret end
    rip rt-lock drop let m in m if m 4 mem-load drop if 0 else m end else 0 end end
end

#rt-pass [*] -> [* | status]
# The instruction of the place run, without the int3 (-1), or what the thread
# has to say first.
word rt-pass
    rip g_rc_here @ != rec-ways @ da_len and if rip rec-at end
    rip dup rt-place-at 4 * 2 + g_bps @ swap da_get
    over peek rt-tries
    let a b with3 m in
        b 0 >= if a with3 -256 band b bor poke end
        begin
            PT_SINGLESTEP 0 rc-resume rc-raw
            let s in
                s 255 band 127 != if s ret end
                get-regs
                s 0x57f != if b 0 >= if a with3 poke end s ret end
            end
            rip a != if break end
        again
        b 0 >= if a with3 poke end
        m if m WT_MUTEX a wt-took end
        0 g_rt_on! 0 g_rc_exit! -1
    end
end

#rt-waits? [* | nr] -> [* | flag]
# The system call may wait for something.
word rt-waits?
    match
        [0] => 1 [1] => 1 [7] => 1 [19] => 1 [20] => 1 [23] => 1 [34] => 1 [35] => 1
        [42] => 1 [43] => 1 [44] => 1 [45] => 1 [46] => 1 [47] => 1 [61] => 1 [72] => 1 [73] => 1
        [128] => 1 [130] => 1 [202] => 1 [230] => 1 [232] => 1 [247] => 1 [270] => 1 [271] => 1
        [281] => 1 [288] => 1 [299] => 1 [441] => 1
        [_] => 0
    end
end

# A place a waiting call writes: the argument that is its address (R_..., -1: none, a
# pointer to it stands in another one), the address, where the room for it is (0:
# there was none, the kernel writes to its place), its bytes, and how many of them
# go to their place at the end.
const MOVES 40
const MOVE_CELLS 5
const MV_NONE 0                 # only read by the kernel
const MV_ALL 1                  # all, when the call went well
const MV_ALWAYS 2               # in any case
const MV_BROKEN 3               # all, when a signal ended it
const MV_BYTES 4                # as many as the call's result (what is left of it after the places before)
const MV_EVENTS 5               # so many times 12 bytes
const MV_MESSAGE 6              # recvmmsg: a message's struct mmsghdr, whose length the places after it have

#rt-move-at [*, rt | i] -> [* | m]
word rt-move-at let t:Rt i in t.moves.addr i MOVE_CELLS 8 * * + end end

#rt-away [*, rt, reg, address, at, n | how] -> [*]
# One more place.
word rt-away
    let t:Rt r a at n how in
        t.moved@ MOVES >= if ret end
        t t.moved@ rt-move-at
        let m in m r ! m 8 + a ! m 16 + at ! m 24 + n ! m 32 + how ! end
        t.moved@ 1 + t.moved!
    end
end

#rt-room [*, rt | n] -> [* | at]
# Room for n bytes more (0: there is none).
word rt-room
    let t:Rt n in
        t.slot@
        let at in
            t.moved@ for i in t i rt-move-at let m in m 16 + @ if m 16 + @ m 24 + @ + 15 + -16 band at max at! end end end
            t.moved@ MOVES >= at n + t.slot@ RT_SLOT + > or if 0 else at end
        end
    end
end

#rt-moves-to [*, rt, reg, address, n | how] -> [* | at]
# What the kernel writes at the address goes to the thread's room (0: not).
# There is what the place has now, but where the kernel does not read it.
word rt-moves-to
    let t:Rt r a n how in
        a 0 == n 0 <= or if 0 ret end
        t n rt-room
        let at in
            at how MV_BYTES != and how MV_EVENTS != and if
                n alloc
                let b in
                    310 a b n rc-mem-move n == if 311 at b n rc-mem-move n == else 0 end
                    b n free
                    not if 0 at! end
                end
            end
            t r a at n how rt-away
            at if r 0 >= if r at rc-reg! end end
            at
        end
    end
end

#rt-move [*, rt, reg, n | how] -> [*]
# The same for the place an argument is the address of.
word rt-move let t:Rt r n how in t r r reg n how rt-moves-to drop end end

#rt-ptr [*, rt, cell, n | how] -> [*]
# The same for the place that an address in the room is of.
word rt-ptr
    let t:Rt c n how in
        c 8 mem-load drop
        let a in
            t -1 a n how rt-moves-to
            let at in at if c at poke end end
        end
    end
end

#rt-iov [*, rt, iov | n] -> [*]
# For a list of buffers in the room.
word rt-iov
    let t:Rt v n in
        n 1024 min for i in t v i 16 * + dup 8 + 8 mem-load drop MV_BYTES rt-ptr end
    end
end

#rt-msg [*, rt, at | address] -> [*]
# For a struct msghdr whose copy is in the room: what the kernel says in it, the
# sender's address, the control data and the buffers.
word rt-msg
    let t:Rt h a in
        t -1 a 8 + h 8 + 4 MV_ALL rt-away
        t -1 a 40 + h 40 + 12 MV_ALL rt-away
        t h h 8 + 4 mem-load drop MV_ALL rt-ptr
        t h 32 + h 40 + 8 mem-load drop MV_ALL rt-ptr
        h 24 + 8 mem-load drop 1024 min
        let n in
            t h 16 + n 16 * MV_NONE rt-ptr
            # (its own buffers only when the list is in the room)
            h 16 + 8 mem-load drop
            let v in v t.slot@ >= v t.slot@ RT_SLOT + < and if t v n rt-iov end end
        end
    end
end

#rt-moves [* | rt] -> [*]
# While the call waits other threads run: what the kernel writes meanwhile
# goes to a room of l2db's, and to its place when the thread goes on.  (g_regs
# is set in the process.)
word rt-moves
    let t:Rt in
        0 t.moved!
        t.slot@ not if ret end
        R_ORIG reg R_RDX reg
        let nr n in
            nr
            match
                [0] => t R_RSI n MV_BYTES rt-move
                [19] => t R_RSI R_RSI reg n 0 max 1024 min 16 * MV_NONE rt-moves-to let v in v if t v n rt-iov end end
                [45] =>
                    t R_RSI n MV_BYTES rt-move
                    R_R8 reg if t R_R8 R_R9 reg 4 mem-load drop MV_ALL rt-move t R_R9 4 MV_ALL rt-move end
                [43] => t R_RSI n 4 mem-load drop MV_ALL rt-move t R_RDX 4 MV_ALL rt-move
                [288] => t R_RSI n 4 mem-load drop MV_ALL rt-move t R_RDX 4 MV_ALL rt-move
                [47] => R_RSI reg let a in t R_RSI a 56 MV_NONE rt-moves-to let h in h if t h a rt-msg end end end
                [299] =>
                    t R_R8 16 MV_ALWAYS rt-move
                    R_RSI reg let a in
                        n 0 max 1024 min
                        let k in
                            t R_RSI a k 64 * MV_NONE rt-moves-to
                            let h in
                                h if k for i in
                                    t -1 a i 64 * + 56 + h i 64 * + 56 + 4 MV_MESSAGE rt-away
                                    t h i 64 * + a i 64 * + rt-msg
                                end end
                            end
                        end
                    end
                [7] => t R_RDI R_RSI reg 8 * MV_ALL rt-move
                [271] => t R_RDI R_RSI reg 8 * MV_ALL rt-move t R_RDX 16 MV_ALWAYS rt-move
                [23] => t rt-sets t R_R8 16 MV_ALWAYS rt-move
                [270] => t rt-sets t R_R8 16 MV_ALWAYS rt-move
                [35] => t R_RSI 16 MV_BROKEN rt-move
                [230] => t R_R10 16 MV_BROKEN rt-move
                [61] => t R_RSI 4 MV_ALL rt-move t R_R10 144 MV_ALL rt-move
                [247] => t R_RDX 128 MV_ALWAYS rt-move t R_R8 144 MV_ALL rt-move
                [128] => t R_RSI 128 MV_ALL rt-move
                [232] => t R_RSI n 12 * MV_EVENTS rt-move
                [281] => t R_RSI n 12 * MV_EVENTS rt-move
                [441] => t R_RSI n 12 * MV_EVENTS rt-move
                [_] =>
            end
        end
        t.moved@ if rc-regs! end
    end
end

#rt-sets [* | rt] -> [*]
# select's three sets of descriptors.
word rt-sets
    let t:Rt in
        R_RDI reg 0 max 63 + 6 shr 8 *
        let n in t R_RSI n MV_ALL rt-move t R_RDX n MV_ALL rt-move t R_R10 n MV_ALL rt-move end
    end
end

#rt-moved [* | rt] -> [*]
# The call is over (or is to be made again): its arguments as they were, and
# what the kernel wrote in its place.
word rt-moved
    let t:Rt in
        t.moved@ not if ret end
        R_RAX reg dup dup 0 >= 0
        let r left well msgs in
            t.moved@ for i in
                t i rt-move-at
                let m in
                    m 24 + @
                    m 32 + @
                    match
                        [MV_ALL] => well if else drop 0 end
                        [MV_ALWAYS] =>
                        [MV_BROKEN] => r -4 != if drop 0 end
                        [MV_BYTES] => left 0 max min dup left swap - left! 
                        [MV_EVENTS] => r 12 * min
                        [MV_MESSAGE] =>
                            r msgs > well! msgs 1 + msgs!
                            well if m 16 + @ 4 mem-load drop else 0 end left!
                            well not if drop 0 end
                        [_] => drop 0
                    end
                    let n in
                        m @ 0 >= if m @ m 8 + @ rc-reg! end
                        n 0 > m 16 + @ 0 != and if
                            n alloc
                            let b in
                                310 m 16 + @ b n rc-mem-move drop
                                311 m 8 + @ b n rc-mem-move n != if R_RAX -14 rc-reg! end
                                b n free
                            end
                        end
                    end
                end
            end
            0 t.moved!
            rc-regs!
        end
    end
end

#rt-call [*, class, nr | sum] -> [* | why]
# The thread that runs, stopped where it enters a system call that may wait,
# goes into it; when it does wait another one goes on.
word rt-call
    rt-now
    let class nr sum t:Rt in
        # (as it is before the call: that is where it stands meanwhile)
        t.regs@ g_regs @ 216 memcpy 2drop
        t.regs@ R_RIP + -2 +! t.regs@ R_RAX + nr ! t.regs@ R_ORIG + -1 !
        t rt-xs-get
        class t.class! nr t.nr! sum t.sum!
        t rt-moves
        rc-ask-again PT_SYSCALL 0 rc-resume RT_CALL t.st!
        monotonic_ns g_rt_order @ if RT_SETTLE else RT_QUICK end +
        let until in
            begin
                g_rt_order @ if g_pid @ rt-state 'S' == else 0 end
                rc-quick
                let waits s in
                    s -1 != if RT_READY t.st! s class nr sum rt-done ret end
                    waits if break end
                end
                monotonic_ns until > if break end
            again
        end
        begin
            g_rt_order @ if rt-settle else rt-poll end
            t.st@ RT_DONE == if RT_READY t.st! monotonic_ns g_rt_since! t.pend@ class nr sum rt-done ret end
            rt-other
            let o in
                o if monotonic_ns t.since! o t.num@ SW_WAITS nr 8 shl bor rt-to ret end
            end
            rt-dead? if t rt-break else rt-wait end
        again
    end
end

#rt-done [*, status, class, nr | sum] -> [* | why]
# The thread that runs came back from its system call.
word rt-done
    let s class nr sum in
        s 255 band 127 != if s stop-of ret end
        get-regs rt-now rt-moved
        class C_CUT == if W_ENTER 0 rec-way end
        class nr sum rc-sys-done
        # (it was made to come out: the call is as if not made yet)
        g_rt_dead @ if
            0 g_rt_dead!
            dup -1 == g_rc_exit @ 0 == and if drop rt-dead-say end
        end
    end
end

#rt-raw [*] -> [* | status]
# rc-raw, for the thread that runs: when it calculates for long and another
# one can go on, it is held (-2: another one is to go on; the thread stands).
word rt-raw
    rt-alone? if rc-raw ret end
    0 thr-at g_rt_order @ if rt-cpu else 0 end
    let h:Thr cpu in
        begin
            20 for rc-quick dup -1 != if ret end drop end
            1 h.run! 5 wait-look 0 h.run!
            rc-quick dup -1 != if ret end drop
            g_rt_order @ if rt-cpu cpu - RT_SEEDED_LONG > else monotonic_ns g_rt_since @ - RT_LONG > end if
                rt-poll rt-other if rt-halt dup if ret end drop end
            end
        again
    end
end

#rt-cpu [*] -> [* | ns]
# How long the thread that runs did so on a CPU.
word rt-cpu
    g_pid @ bnot 3 shl 6 bor g_rc_buf @ 64 + syscall.clock_gettime drop
    g_rc_buf @ 64 + dup @ 1000000000 * swap 8 + @ +
end

#rt-halt [*] -> [* | status]
# The thread that runs held where it is: -2, or 0 when it came to something
# the recording knows meanwhile, which it is made to come to again.
word rt-halt
    rc-halt -2 0
    let found late in
        begin
            rc-raw
            let s in
                s 255 band 127 != if s ret end
                get-regs
                s 0x137f == if
                    # (that was the user's: this one is still to come)
                    g_ctl_stop @ if g_rc_halt @ g_rc_stale! late late-send s ret end
                    late late-send found ret
                end
                s 8 shr 255 band
                let sig in
                    sig 0x85 == if rc-cancel 0 found!
                    elif s 0x57f == if R_RIP rip 1 - rc-reg! rc-regs! 0 found!
                    elif sig sync-signal? if 0 found!
                    else late sig late-add late! end
                end
                PT_SYSCALL 0 rc-resume
            end
        again
    end
end

#rt-slice [*] -> [* | why]
# The thread that runs stands somewhere in a calculation: another one goes on.
word rt-slice
    rc-anew
    rt-other
    let o in
        o not if -1 ret end
        rt-now let t:Rt in t rt-keep monotonic_ns t.since! g_rt_low @ 1 - dup g_rt_low! t.rank! end
        o g_rt_cur @ SW_AFTER rt-to
    end
end

#rt-until [* | num] -> [* | why]
# The others run until the thread does again (-1), or something stops them.
word rt-until
    g_rt_want! 0 g_rt_came! 0 g_rc_stepping! bps-insert
    rc-live-run
    1 g_rc_stepping! 0 g_rt_want!
    g_pid @ if bps-remove end
    rt-stopped
end

#rt-stopped [* | why] -> [* | why]
# A stop while the others ran: a breakpoint of theirs is no step.
word rt-stopped
    g_rt_came @ if drop -1 as Stop ret end
    dup Stop.trap != if ret end drop
    rip 1 - bp-at
    let b in b 0 >= if R_RIP rip 1 - reg! b bp-hide g_hide! end end
    Stop.other
end

#rt-kill-one [* | sig] -> [*]
# The signal for the thread that runs (to a process of one thread: to it).
word rt-kill-one
    let sig in
        g_rt @ g_rc_past @ g_rc_saved @ or not and if g_rt_lead @ g_pid @ sig syscall.tgkill drop
        else g_pid @ sig kill ignore end
    end
end

#rt-over [*] -> [*]
# The recording is given up, the program is there: its threads as l2db has
# them without one.
word rt-over
    g_rt @ not if ret end
    g_rt_cur @ g_sig @
    let cur sig in
        g_rt @ da_len for i in
            g_rt @ i da_get
            let t:Rt in
                t.tid@ rc-pid!
                t.st@ RT_CALL == if
                    PT_INTERRUPT t.tid@ 0 0 pt drop
                    t.tid@ wait-for nip t.pend! RT_DONE t.st!
                end
                get-regs
                t.st@ RT_DONE == if
                    t rt-moved
                    R_RAX reg let r in r -512 <= r -516 >= and R_ORIG reg 0 >= and if rc-rewind end end
                end
                PR_SET_TSC PR_TSC_ENABLE rc-prctl
                PT_SETOPTIONS t.tid@ 0 PT_OPTIONS PT_O_EXITKILL bor pt drop
            end
        end
        g_rt_lead @ g_pid!
        g_thr_n @
        let n in
            thrs-clear
            g_rt @ da_len for i in
                g_rt @ i da_get
                let t:Rt in
                    t.tid@ thr-new
                    let h:Thr in
                        t.num@ h.num!
                        t.num@ cur == if t.tid@ g_tid! sig h.sig! end
                    end
                end
            end
            n g_thr_n!
        end
        rt-forget
        g_tid @ g_said! get-regs
    end
end

#rt-forget [*] -> [*]
word rt-forget
    rt-places-off g_rt @ rts-free 0 g_rt! g_rt_slots @ if g_rt_slots @ da_free 0 g_rt_slots! end 0 g_rt_viewed! 0 g_rt_want!
end

# ---------------------------------------------------------------------------
#  record order
# ---------------------------------------------------------------------------

#rt-order-set [*, addr | len] -> [* | ok]
# SEED or SEED:N, for the recording that is to start; after it "show": what the
# program writes is not hidden.
word rt-order-set
    trim
    let a n in
        a n " show" ends_with? dup if n 5 - n! end
        a n ':' index_of_byte
        let show c in
            a c 0 < if n else c end parse_int
            let seed ok in
                ok not c 0 < show and or if 0 ret end
                0
                c 0 >= if drop a c + 1 + n c - 1 - trim parse_int not over 1 < or if drop 0 ret end end
                let many in
                    g_rc @ if 1 ret end
                    1 g_rt_order! seed g_rt_seed! many g_rt_tries!
                    many not show or g_ctl @ or g_dap @ or if out-back else out-hide end
                    1
                end
            end
        end
    end
end

global g_rt_only                # l2db --order: nothing but the tries, no prompt
global g_rt_result              # its exit status (see usage)

#rt-order-build? [*] -> [* | flag]
# The program was built with --check-threads=order.
word rt-order-build? g_elf @ "w__tc_turn" elf_sym_find nip end

#rt-try-end [*, why, first | many] -> [*]
# A run that did not end well: where it stands, then all of it in one line.
word rt-try-end
    1 g_rt_result! 0 g_rt_tries!
    let why first many in
        why Stop.ended != g_rt_only @ not g_rt_code @ 0 <= or and if report-bp rip show-place end
        "seed " put g_rt_seed @ say-int " of " put
        first 1 == if many say-int else first say-int " to " put first many + 1 - say-int end ": " put
        0
        g_wt_sum @ if
            "deadlock" put g_wt_sum @ strbuf_str let a n in n if ": " put a n put end end
            3 g_rt_result!
        elif g_rt_code @ 0 > if "exit code " put g_rt_code @ say-int drop 1
        elif why Stop.ended == if
            g_end_sig @ if "ended by " put g_end_sig @ signal_name put else "exit code " put g_end_code @ say-int end drop 1
        elif g_rc_over @ if "it cannot be recorded to its end" put 2 g_rt_result!
        elif g_sig @ if g_sig @ signal_name put drop 1
        elif g_hit @ if "breakpoint " put g_hit @ say-int
        else "stopped" put 2 g_rt_result! end
        g_rt_only @ not if " (run takes it again)" put end
        "" say
        g_rt_only @ if
            "(to go back in it: l2 db --check-threads=order " put rt-main-file put ", then record order " put g_rt_seed @ say-int " and run)" say
        end
        # (what two threads do with nothing between them, --check-threads tells: l2 db
        # --order does that itself)
        g_rt_only @ not and rt-order-build? and if
            "(l2 run --check-threads " put rt-main-file put " tells of loads and stores that nothing orders)" say
        end
    end
end

#rt-main-file [*] -> [*, addr | len]
# The file main is in.
word rt-main-file
    g_elf @ "w_main" elf_sym_find not if drop "FILE.sl" ret end
    0 frame-line if file-shown else drop "FILE.sl" end
end

#rt-try [*] -> [*]
# The program run with one seed after the other, until it does not end with
# exit code 0.
word rt-try
    g_rt_seed @ g_rt_tries @ 0 g_rt_result!
    let first many in
        many for i in
            first i + g_rt_seed!
            g_hidden @ if out-hide end
            # (each run reads the same input, when that is a file)
            g_rt_only @ if 0 0 0 syscall.lseek drop end
            2 g_rt_result!
            start not if ret end
            g_rc @ not if "it is not recorded: no order was tried" say ret end
            g_wt_sum @ if g_wt_sum @ strbuf_free 0 g_wt_sum! end
            1 g_rt_trying! go 0 g_rt_trying!
            let why in
                why Stop.signal == g_rc_over @ and g_rt_code @ 0 == and
                if
                    i 0 == g_rt @ not and if
                        "the program ended with exit code 0 and had one thread only: there is no order to try" say
                        break
                    end
                    0 g_rt_result!
                    continue
                end
                why first many rt-try-end ret
            end
        end
        g_hidden @ if out-hide end
        g_rt @ if many say-int " orders tried, " put first say-int " to " put g_rt_seed @ say-int ": each ended with exit code 0" say
            # (threads.sl's words are there, but not threadorder.sl's)
            rt-order-build? not g_elf @ "w__thread_spawn_flags" elf_sym_find nip and if
                "(built with --check-threads=order, threads change at each load and store too)" say
            end
        end
        first g_rt_seed!
        kill-it
    end
end
# ---------------------------------------------------------------------------
#  The past
# ---------------------------------------------------------------------------

#rp-rt-set [*, set | cur] -> [*]
# The threads of the process in the past (a copy of the set).
word rp-rt-set let s n in g_rp_rt @ rts-free s rts-clone g_rp_rt! n g_rp_cur! end end

#rp-due? [*] -> [* | flag]
# Another thread goes on here.
word rp-due?
    g_rp_ev @ g_rc_ev0 @ - EV_CELLS *
    let e in
        e 0 < e g_rc_evs @ da_len >= or if 0 ret end
        g_rc_evs @ e da_get EV_SWITCH != if 0 ret end
        g_rc_evs @ e 3 + da_get
        let how in
            how 255 band SW_PLACE == if g_rp_came @ how 8 shr >= else how 255 band SW_WAITS != end
        end
    end
end

#rp-place-at [*] -> [* | address]
# The next event is a switch at that place (0: it is not).
word rp-place-at
    g_rp_rt @ not if 0 ret end
    g_rp_ev @ g_rc_ev0 @ - EV_CELLS *
    let e in
        e 0 < e g_rc_evs @ da_len >= or if 0 ret end
        g_rc_evs @ e da_get EV_SWITCH == if g_rc_evs @ e 2 + da_get 16 shr else 0 end
    end
end

#rp-came [*] -> [*]
# The process went on to rip: counted, when the next switch is there.
word rp-came g_rp_rt @ if rp-place-at dup if rip == if 1 g_rp_came+! end else drop end end end

#rp-turn [*] -> [* | what]
# The switch that is the next event: the registers of the other thread.
word rp-turn
    g_rp_ev @ g_rc_ev0 @ - EV_CELLS *
    let e in
        g_rc_evs @ e 1 + da_get g_rc_evs @ e 2 + da_get 65535 band g_rc_evs @ e 3 + da_get 255 band
        let from to how in
            from g_rp_cur @ != if "another thread" rp-off-way ret end
            g_rp_rt @ to rts-find
            let t:Rt in
                t not if "a thread that is not there" rp-off-way ret end
                how SW_GONE == if g_rp_rt @ from rts-drop
                else g_rp_rt @ from rts-find dup if rt-keep else drop end end
                g_regs @ t.regs@ 216 memcpy 2drop
                R_ORIG -1 rc-reg! rc-regs! t rt-xs-set
                to g_rp_cur!
            end
        end
        1 g_rp_ev+! 1 g_rp_emu! 0 g_rp_rep! 0 g_rp_taken! 0 g_rp_came!
        W_EVENT 0 rp-note
        0 rp-arrive
        Rp.event
    end
end

#rp-new-thread [* | at] -> [*]
# clone in the past: the thread it made (see rt-new-add).
word rp-new-thread
    let p in
        p @ rt-new
        let t:Rt in
            p 8 + @ t.ctid! p 16 + @ t.tid! t.regs@ p 24 + 216 memcpy 2drop
            t rt-xs-get
            # (the first of the process: until now it had one)
            g_rp_rt @ not if
                4 da_new g_rp_rt!
                1 g_rp_cur! 1 rt-new let m:Rt in g_rt_lead @ m.tid! g_rp_rt @ m da_push g_rp_rt! end
            end
            g_rp_rt @ t da_push g_rp_rt!
        end
    end
end

#rp-until [* | num] -> [* | why]
# The others go on in the past until the thread does (-1), or something stops
# them.
word rp-until
    g_rt_want! 0 g_rt_came! bps-insert
    rc-past-run
    0 g_rt_want!
    g_pid @ if bps-remove end
    dup Stop.present == if ret end
    rt-stopped
end

#rt-came? [*] -> [* | flag]
# The thread that is waited for goes on in the past.
word rt-came?
    g_rt_want @ if g_rp_cur @ g_rt_want @ == else 0 end dup if 1 g_rt_came! end
end

#it-out [*, ev | num] -> [* | found]
# The place looked for goes back to where the thread was when another one went
# on, the last time before system call number ev.
word it-out
    let ev num in
        while ev g_rc_ev0 @ > do
            ev 1 - ev!
            ev g_rc_ev0 @ - EV_CELLS *
            let e in
                g_rc_evs @ e da_get EV_SWITCH == g_rc_evs @ e 1 + da_get num == and if
                    g_rc_evs @ e 3 + da_get 255 band 0
                    let how c in
                        ck-count for i in g_rc_cks @ i da_get Ck.ev@ ev <= if g_rc_cks @ i da_get c! end end
                        c not if 0 ret end
                        4 da_new c Ck.ev@ ev < if W_EVENT ev 1 way-add end how SW_WAITS == if W_ENTER 0 1 way-add elif how SW_PLACE == if W_PLACE 0 1 way-add end
                        let w in c w 0 it-set w da_free end
                    end
                    1 ret
                end
            end
        end
        0
    end
end

# ---------------------------------------------------------------------------
#  Shown
# ---------------------------------------------------------------------------

#rt-set [*] -> [*, set | cur]
# The threads there are now, or were then.
word rt-set
    g_rc @ not if 0 0 ret end
    g_rc_past @ if g_rp_rt @ g_rp_cur @ else g_rt @ g_rt_cur @ end
end

#rt-tops [* | rt] -> [*]
# The tops of the stacks of the thread whose registers g_regs has (see
# look-at).
word rt-tops
    let t:Rt in
        t.num@ 1 == if g_main_dtop @ g_dtop! g_main_rtop @ g_rtop! g_main_rsp @ g_base_rsp! ret end
        t.tid@ thread-tops
    end
end

#rt-view [*] -> [*]
# The thread that runs is the one looked at.
word rt-view
    rt-set
    let s n in
        s not if
            g_rt_viewed @ if
                g_main_dtop @ g_dtop! g_main_rtop @ g_rtop! g_main_rsp @ g_base_rsp! 0 g_rt_viewed!
                0 thr-at let h:Thr in 1 h.num! end
            end
            ret
        end
        # (the tops of a thread that has just started may not have been known)
        n g_rt_viewed @ == g_rtop @ 0 != and if ret end
        n g_rt_viewed!
        0 thr-at let h:Thr in n h.num! end
        s n rts-find dup if rt-tops else drop end
    end
end

#rt-threads [*] -> [* | said]
# threads, of a program recorded.
word rt-threads
    g_wt_look @ wt-look-off
    let look in
        rt-set drop
        let s in
            s not if 0 ret end
            &rt-thread-say wt-each
            look if s look rts-find wt-look-at end
        end
    end
    1
end

#rt-thread-say [* | rt] -> [*]
# The thread's line, its registers in g_regs.
word rt-thread-say
    let t:Rt in
        rt-set nip t.num@ == if "* " else "  " end put
        t.num@ say-int "  " put t.tid@ as int say-int "  " put
        rip g_hide @ frame-put wt-from "" say
    end
end
