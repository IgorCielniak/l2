# l2db_record - going backwards in the debugger (a part of tools/l2db.sl).
#
# Recording: the program runs at its own speed; it is stopped only at its
# system calls, whose results and what the kernel wrote are kept (an Ev), and
# now and then a stopped copy of it is forked (a Ck).  Between two system
# calls it does the same each time it runs.
#
# A place in the past is a copy and the way from it: a list of ways (W_...)
# such as "7 instructions" or "the third time at this address", and how many
# instructions back from there.  To be there again a copy of the copy runs that
# way: its system calls are not done, they get what the first run got.  The
# rest of l2db then looks at that process (g_pid) as at any other.
#
# The copies that follow each other in the recording are g_rc_cks: from each to
# the next goes the next one's way.  After a system call that cannot be kept
# (its effect on the memory is not known), and where a signal's handler starts,
# a copy is made at once (cut): it is where the past goes on from.

import ../stdlib/mem.sl

const PT_SYSCALL 24
const PT_SYSEMU 31
const PT_SINGLEBLOCK 33
const PT_SETREGS_ 13
const PT_PEEKUSER 3
const PT_POKEUSER 6
const PT_GETSIGINFO 0x4202
const PT_SETSIGINFO 0x4203
const PT_O_SYSGOOD 1
const PT_SETOPTIONS 0x4200
const PT_O_CLONE 8
const PR_SET_TSC 26
const PR_TSC_ENABLE 1
const PR_TSC_SIGSEGV 2

const R_R11 48
const R_R10 56
const R_R9 64
const R_R8 72
const R_FLAGS 144
const FLAG_RF 0x10000
const FLAG_TF 0x100

const DR_AT 848                 # struct user's debug registers

# The ways: 3 cells each, the kind, an address or number, how often.
const W_STEPS 0                 # n instructions
const W_AT 1                    # the n-th time at the address
const W_EVENT 2                 # just after system call number a
const W_ENTER 3                 # where the next system call is to be done
const W_FAULT 4                 # where an instruction makes a fault
const W_WRITE 5                 # just after the n-th write to the address (8, 4, 2 or 1 bytes: the
                                # kind is W_WRITE + 256 * the bytes)
const W_PLACE 6                 # where the next event is a switch at a place (see rt-places)
const W_END 255                 # (no more)

# A copy
struct Ck
    field pid Pid
    field ev 8                  # the next system call's number
    field from 8                # the copy before (0: none), and
    field ways 8                # the way from it to this one,
    field back 8                # and back again
    field cut 8                 # 1: nothing leads here from the place before (see the top); 2: nor is
                                # it known what happened in between (rc-anew)
    field time 8                # when it was made
    field link 8                # the copy of g_rc_cks it is after (itself, when it is one)
    field li 8                  # how far it is on the way to the next one: which way,
    field lrem 8                # and how often still
    field thrs 8                # its threads (a dyn_arr of Rt; 0: it has one), and
    field cur 8                 # the one it is
    field wi 8                  # (a window's copy: as li and lrem, on the window's way)
    field wrem 8
    field came 8                # g_rp_came there
end

# A way being gone
struct Cursor
    field ways 8                # 0: none
    field i 8                   # (in ways)
    field rem 8
end

# A place shown, by its number
struct Place
    field ck 8
    field ways 8
    field back 8
    field addr 8
    field hide 8
end

# What a process in the past did
enum Rp
    step                        # an instruction
    at                          # it is at an address a way goes to
    bp                          # a breakpoint's int3 (rip is after it)
    write                       # the watched place was written
    event                       # a system call is done
    enter                       # it is at one
    fault                       # a fault (g_sig)
    slice                       # its time is over
    gone                        # it ended, or went another way than the first time
end

global g_rc                     # 1: a recording is there
global g_rc_past                # 1: g_pid is a process in the past
global g_rc_live                # the program itself
global g_rc_lsig                # g_sig of it, while in the past
global g_rc_info                # the last signal's siginfo
global g_rc_over                # 1: the recording ends when the program goes on
global g_rc_cks                 # the copies, oldest first (a dyn_arr)
global g_rc_sides               # other copies that places are counted from (a dyn_arr)
global g_rc_evs                 # the system calls: EV_CELLS cells each,
global g_rc_ev0                 # from number g_rc_ev0 on
global g_rc_bytes               # how much their data is
global g_rc_limit               # the memory a recording may take, in bytes
global g_rc_dropped             # it was said that the oldest part is dropped
global g_rc_much                # half of the limit is used: it is looked at more often
global g_rc_low                 # the machine has little memory left, and that it was said
global g_rc_lowsaid
global g_rc_gap                 # the time between two copies, in ns
global g_rc_look                # when the memory was looked at last
global g_rc_sys                 # the address of a syscall instruction
global g_rc_syss                # where it has the bytes of a syscall instruction (a dyn_arr)
global g_rc_text_at             # where the program's code was when it was read, how many bytes
global g_rc_text_n
global g_rc_text                # the program's code (0: not read)
global g_rc_exit                # rip after the last system call (0: it went on)
global g_rc_here                # the program was held at this breakpoint for a signal (0: no)
global g_rc_stepping            # 1: the program is made to do one instruction
global g_rc_halt                # 1: rc-halt was called, and the SIGSTOP did not come yet
global g_rc_stale               # 1: it is on its way, and says nothing any more
global g_rc_at0                 # the breakpoint where recording starts: g_bps has it with number -1

# Where the program is: the copy and the way from it (live: the program
# itself; now: the process looked at in the past)
global g_rc_lck
global g_rc_lways
global g_rc_nck
global g_rc_nways
global g_rc_nback
# The addresses go was at since it started (2 cells each: the address, how
# often), and how long the way was then
global g_rc_seen
global g_rc_seen0
global g_rc_prev                # the breakpoint it started at, whose count goes on (0: none), and that
global g_rc_prevn

# The process the user looks at, while others are made to look for a place (its
# pid, 0: none are, and what the g_rp_ words below are for it)
global g_rc_saved
global g_rc_sev
global g_rc_slink
global g_rc_si
global g_rc_srem
global g_rc_scame

global g_rp_ev                  # the process in the past: the next system call's number
global g_rp_link                # where it is on the way to the next copy
global g_rp_l                   # (a Cursor)
global g_rp_w                   # the way it is made to go (a Cursor)
global g_rp_dr1                 # its debug registers 1, 2 and 7
global g_rp_dr2                 # (or the place whose writes the way counts, and
global g_rp_dr2n                # how many bytes)
global g_rp_dr3                 # (a syscall instruction rp-block is not to run)
global g_rp_dr7
global g_rp_watch               # the place watched: its address, how many bytes (0: none)
global g_rp_watchn
global g_rp_watchx              # 1: it is the times the process comes there that count, not writes
global g_rp_emu                 # a system call was passed without being done, and nothing run since
global g_rp_taken               # the last step was a branch that was taken
global g_rp_hits                # what it wrote of the places watched (1: g_rp_watch, 4: the way's)
global g_rp_wrote               # the last instruction wrote it
global g_rp_rep                 # rip of the string instruction whose writes are counted (0: none)
global g_rp_reps                # and which (as g_rp_hits)
global g_rp_sig                 # the fault it made
global g_rc_r8                  # r8 as it was before a system call
global g_rc_away                # it was said that the program does not do the same again
global g_rp_cpu0                # how long it had run when it was made to go on
global g_cpu_was                # the CPUs l2db may use (0: it is not bound to one),
global g_cpu_one                # and the one it is on in a search (sets of bits)
global g_rp_stop                # a SIGSTOP is on its way to it

# The window: the instructions before a place (see "The window" below)
global g_rv_ck                  # the place (0: none)
global g_rv_ways
global g_rv_cks                 # copies on the way there (the first is a Ck of its own process), and
global g_rv_offs                # how long after the first they are, in ns
global g_rv_regs                # the registers of the last one made
global g_rv_chain               # copies near the place, after g_rv_from of those: 3 cells each, the
global g_rv_from                # copy, how many branches after the first it is, and how many steps
                                # before the place (when its steps are known)
global g_rv_i                   # the first one whose steps are known
global g_rv_rip                 # rip and rsp at the place, one step before it, ...
global g_rv_rsp
global g_rv_who                 # ... and (the next system call's number << 16) + the thread's number
global g_rv_new                 # the same of the steps being made, the first first

global g_rc_places              # the places shown (Place records)
global g_rc_buf                 # room for small things (256 bytes)
global g_rc_save                # the registers while a system call is made for the process
global g_rc_class               # how each system call is kept (a byte for each number, C_...)

const EV_CELLS 5                # nr (-1: rdtsc), rip after it, what it gave, the args' sum, the memory
                                # written (a strbuf, or 0)
const GAP_START 20000000
const MEM_LOW 400000000         # little memory is less than that
const KEEP 48                   # copies kept
const KEEP_GAPS 256             # with those a gap in the recording is before

# ---------------------------------------------------------------------------
#  Small things
# ---------------------------------------------------------------------------

#rc-pid! [* | pid] -> [*]
# The process that is looked at: the program itself, or one in the past.
word rc-pid!
    let p in
        p g_pid! p g_tid!
        thr-count if 0 thr-at let t:Thr in p t.tid! end end
    end
end

#stop-of [* | status] -> [* | why]
# What waitpid said of the program while it is recorded: the end and a signal
# are said (but for the quiet ones).
word stop-of
    let s in
        s 255 band 127 != if rc-gone s the-end Stop.ended ret end
        get-regs
        s 0xffff band 0x137f == g_ctl_stop @ and if
            0 g_ctl_stop!
            g_ctl_pause @ not if Stop.asked ret end
            0 g_ctl_pause! "pause" reason g_ctl @ not if "Interrupted" say end
            Stop.signal ret
        end
        s 8 shr 255 band
        let sig in
            sig 5 == if Stop.trap ret end
            sig g_sig!
            sig quiet-signal? if Stop.quiet ret end
            # (a fault's report made: the crash handler gives the signal again)
            rip 0 frame-name "__l2_crash" streq if Stop.quiet ret end
            "Program received " put sig signal_name say
            "signal" reason
            Stop.signal
        end
    end
end

global g_rc_waits               # how often rc-raw waited
global g_rc_req                 # how the process went on last (PT_SYSCALL, ...)

#rc-resume [*, request | sig] -> [*]
# The process goes on, given the signal (0: none).
word rc-resume let r sig in r g_rc_req! r g_pid @ 0 sig pt drop end end

#rc-heard [* | status] -> [* | status]
# What waitpid said, for the recording: the stop that ctl-ask-stop asks for is
# a SIGSTOP here.  One that nobody asked for (SIGCONT makes it, which
# timeout sends too) says nothing: the process goes on as it did, -1.
word rc-heard
    let s in
        s 0x137f == if 0 g_rc_halt! end
        s 16 shr PT_EV_STOP != if s ret end
        g_ctl_stop @ not if
            # (a SIGCONT takes a SIGSTOP away that has not come yet)
            g_rc_halt @ g_rc_stale @ not and if SIGSTOP rt-kill-one end
            g_rc_req @ 0 rc-resume -1 ret
        end
        g_rc_saved @ if 0 g_ctl_stop! end
        0x137f
    end
end

#rc-halt [*] -> [*]
# The process is to stop where it is (PT_INTERRUPT would come before what an
# instruction has to say, an int3).
word rc-halt 1 g_rc_halt! SIGSTOP rt-kill-one end

#rc-quick [*] -> [* | status]
# What g_pid has to say, -1 for nothing yet.
word rc-quick
    g_pid @ WAIT_ALL WNOHANG bor waitpid
    let p s in p 0 == if -1 elif p 0 < if 0 else s rc-heard end end
end

#rc-raw [*] -> [* | status]
# waitpid for g_pid.
word rc-raw
    g_pid @ not if 0 ret end
    # (a search makes many short runs: not looked at for commands)
    g_rc_saved @ if 100 for rc-quick dup -1 != if ret end drop end end
    0 thr-at
    let t:Thr in
        begin
            1 t.run!
            # (a program that always has something to say: the commands and Ctrl-C too)
            1 g_rc_waits+! g_rc_waits @ 63 band 0 == if 0 wait-look end
            wait-polled 0 t.run!
            let p s in
                p 0 < if 0 ret end
                # (another one: a copy that something killed)
                p g_pid @ == if s rc-heard dup -1 != if ret end drop else p s rt-stash end
            end
        again
    end
end

#rc-ask-again [*] -> [*]
# The stop that was asked for came while the process was on its way elsewhere, or
# was forgotten as it stopped for something else first (the kernel does that): it
# comes again as soon as it goes on.
word rc-ask-again g_ctl_stop @ if PT_INTERRUPT g_pid @ 0 0 pt drop end end

#rc-hold [*] -> [*]
# Signals wait, but for those an instruction makes, until rc-release: a program that
# gets one every 100 microseconds gets nowhere when each stops it.
word rc-hold
    PT_GETSIGMASK g_pid @ 8 g_rc_buf @ 128 + pt drop
    # (4, 5, 7, 8 and 11)
    g_rc_buf @ 128 + @ 0x4d8 bnot bor g_rc_buf @ 136 + swap !
    PT_SETSIGMASK g_pid @ 8 g_rc_buf @ 136 + pt drop
end

#rc-release [* | pid] -> [*]
# The process has the signals it had before rc-hold waiting, and no others.
word rc-release let p in PT_SETSIGMASK p 8 g_rc_buf @ 128 + pt drop end end

#late-add [*, mask | sig] -> [* | mask]
# Signals that came at a wrong time, a bit each.
word late-add 1 swap 1 - shl bor end
#late-send [* | mask] -> [*]
# ... sent again.
word late-send let m in m if 64 for i in m i shr 1 band if i 1 + rt-kill-one end end end end end

#look-stopped? [*] -> [* | flag]
# Ctrl-C or pause ends a search: the user is where they were.
word look-stopped?
    g_ctl_pause @ g_rc_saved @ and not if 0 ret end
    0 g_ctl_pause! 0 g_ctl_stop! g_ctl @ not if 1 g_rc_int! end
    1 g_rc_away! "(stopped)" say
    1
end

#int-ours? [*] -> [* | flag]
# Ctrl-C is for l2db: not when the program recorded gets it too.
word int-ours? g_attached @ g_rc_past @ or g_rc_saved @ or end

#rc-regs! [*] -> [*]
# g_regs set in the process.
word rc-regs! PT_SETREGS_ g_pid @ 0 g_regs @ pt drop end

#rc-reg! [*, offset | value] -> [*]
# ... in g_regs only.
word rc-reg! swap g_regs @ + swap ! end

#rc-dr [*, n:int | value:any] -> [*]
# Debug register n set.
word rc-dr let n v in PT_POKEUSER g_pid @ n 8 * DR_AT + v pt drop end end

#rc-dr@ [* | n] -> [* | value]
word rc-dr@ let n in g_cell @ 0 ! PT_PEEKUSER g_pid @ n 8 * DR_AT + g_cell @ pt drop g_cell @ @ end end

#rc-mem-move [*, nr, address, buf | len] -> [* | n]
# The process's memory read (nr 310) or written (311).
word rc-mem-move
    let nr a b n in
        g_rc_buf @
        let v in
            v b ! v 8 + n ! v 16 + a ! v 24 + n !
            nr 310 == if
                g_pid @ v 1 v 16 + 1 0 syscall.process_vm_readv
            else
                g_pid @ v 1 v 16 + 1 0 syscall.process_vm_writev
            end
        end
    end
end

#code-at [* | n] -> [*, x | ok]
# The n bytes at rip (of the program's code as it was when the recording
# started, else read there).
word code-at
    let n in
        rip g_text_lo @ >= rip n + g_text_hi @ <= and g_rc_text @ and if
            rip g_text_lo @ - g_rc_text @ + n 2 == if u16@ else u32@ end 1 ret
        end
        rip n mem-load
    end
end

#at-syscall? [*] -> [* | flag]
# The instruction at rip is syscall.
word at-syscall? 2 code-at if 0x050f == else drop 0 end end

#at-tsc? [*] -> [* | bytes]
# ... rdtsc (2) or rdtscp (3), or 0.
word at-tsc?
    2 code-at not if drop 0 ret end
    dup 0x310f == if drop 2 ret end
    0x010f == if rip 3 mem-load drop 0xf9010f == if 3 ret end end
    0
end

#at-rep? [*] -> [* | bytes]
# ... a string instruction that repeats: its length, or 0.
word at-rep?
    4 code-at not if drop 2 code-at not if drop 0 ret end end
    let c in
        c 255 band dup 0xf3 != swap 0xf2 != and if 0 ret end
        2 c 8 shr 255 band
        let n b in
            b 0xf0 band 0x40 == if c 16 shr 255 band b! 3 n! end
            b 0xa4 >= b 0xa7 <= and b 0xaa >= b 0xaf <= and or if n else 0 end
        end
    end
end

:asm rc-tsc [*] -> [* | x:rax] {
    rdtsc
    shl rdx, 32
    or rax, rdx
}
;

# ---------------------------------------------------------------------------
#  Ways
# ---------------------------------------------------------------------------

#way-add [*, ways, kind, a | n] -> [* | ways]
word way-add let k a n in k da_push a da_push n da_push end end

#way-kind [*, ways | i] -> [* | kind]
word way-kind 3 * da_get end
word way-a 3 * 1 + da_get end
word way-n 3 * 2 + da_get end

#way-count [* | ways] -> [* | n]
word way-count da_len 3 / end

#ways-same? [*, a | b] -> [* | flag]
word ways-same?
    let a b in
        a da_len b da_len != if 0 ret end
        a da_len for i in a i da_get b i da_get != if 0 ret end end
        1
    end
end

#ways-free [* | ways] -> [*]
word ways-free dup if da_free else drop end end

# The way of the place the user is at: now's in the past, else the program's.
word rec-ways g_rc_past @ if g_rc_nways else g_rc_lways end end

#rec-cut [* | cells] -> [*]
# The way made that short.
word rec-cut rec-ways @ swap ! end

#rec-steps [* | n] -> [*]
# n more instructions were run.
word rec-steps
    let n in
        g_rc_past @ g_rc_nback @ 0 > and if g_rc_nback @ n - g_rc_nback! ret end
        rec-ways
        let r in
            r @ da_len
            let k in
                k if r @ k 3 - da_get W_STEPS == else 0 end if
                    r @ k 1 - r @ k 1 - da_get n + da_set_at ret
                end
            end
            r r @ W_STEPS 0 n way-add !
        end
    end
end

#rec-way [*, kind | a] -> [*]
# The place is at a system call, or a fault.
word rec-way let k a in rec-ways let r in r r @ k a 1 way-add ! end end end

#rec-event [* | number] -> [*]
# The place is just after the system call: what was before says no more.
word rec-event
    let e in
        g_rc_past @ if 0 g_rc_nback! end
        0 rec-cut W_EVENT e rec-way
        g_rc_seen @ da_clear g_rc_seen! 0 g_rc_prev! rec-ways @ da_len g_rc_seen0!
        rt-anew
    end
end

#rec-go [*] -> [*]
# go starts: the breakpoints it comes to are counted from here.
word rec-go
    g_rc_past @ g_rc_nback @ 0 > and if side-here end
    g_rc_seen @ da_clear g_rc_seen! 0 g_rc_prev!
    rec-ways @
    let w in
        w da_len
        let k in
            k g_rc_seen0!
            # (at a breakpoint: its count goes on)
            k if w k 3 - da_get W_AT == else 0 end if
                w k 2 - da_get rip == if
                    k 3 - g_rc_seen0! rip g_rc_prev! w k 1 - da_get g_rc_prevn!
                end
            end
        end
    end
end

#rec-at [* | address] -> [*]
# go came to the breakpoint at the address.
word rec-at
    let a in
        -1
        let at in
            g_rc_seen @ da_len 2 / for i in g_rc_seen @ i 2 * da_get a == if i 2 * at! end end
            at 0 < if g_rc_seen @ da_len at! g_rc_seen @ a da_push 0 da_push g_rc_seen! end
            g_rc_seen @ at 1 + da_get 1 +
            let c in
                g_rc_seen @ at 1 + c da_set_at
                g_rc_seen0 @ rec-cut
                rec-ways
                let r in
                    a g_rc_prev @ == if g_rc_prevn @ c + c!
                    elif g_rc_prev @ if r r @ W_AT g_rc_prev @ g_rc_prevn @ way-add ! end
                    r r @ W_AT a c way-add !
                end
            end
        end
    end
end

# ---------------------------------------------------------------------------
#  System calls made for the process; its copies
# ---------------------------------------------------------------------------

#rc-options [* | options] -> [*]
word rc-options PT_O_EXITKILL bor PT_O_SYSGOOD bor let o in PT_SETOPTIONS g_pid @ 0 o pt drop end end

#rc-call-start [*, nr, a, b | c] -> [*]
# The registers for it (what they were is in g_rc_save).
word rc-call-start
    let nr a b c in
        g_rc_save @ g_regs @ 216 memcpy 2drop
        R_RAX nr rc-reg! R_ORIG -1 rc-reg! R_RIP g_rc_sys @ rc-reg!
        R_RDI a rc-reg! R_RSI b rc-reg! R_RDX c rc-reg! R_R10 0 rc-reg! R_R8 0 rc-reg! R_R9 0 rc-reg!
        rc-regs!
    end
end

#rip-peek [*] -> [* | rip]
word rip-peek g_cell @ 0 ! PT_PEEKUSER g_pid @ R_RIP g_cell @ pt drop g_cell @ @ end
#rax-peek [*] -> [* | rax]
word rax-peek g_cell @ 0 ! PT_PEEKUSER g_pid @ R_RAX g_cell @ pt drop g_cell @ @ end

#rc-call-run [*] -> [* | status]
# The system call done; a signal that comes meanwhile is sent again after it.
word rc-call-run
    # (no process: a copy could not be made)
    g_pid @ not if 0 ret end
    0
    let late in
        begin
            PT_SINGLESTEP 0 rc-resume
            g_pid @ wait-for
            let p s in
                p 0 < if 0 ret end
                s 255 band 127 != if s ret end
                # (nobody waits for a stop here: see rc-ask-again)
                s 16 shr PT_EV_STOP == if
                elif s 8 shr 255 band 5 != if late s 8 shr 255 band late-add late!
                # (after a system call not done the first stop is still at its end)
                # (a signal that comes while a copy is made: the kernel breaks off, and
                # makes it again once the signal is taken)
                elif s 0x57f == rip-peek g_rc_sys @ != and rax-peek dup -516 >= swap -512 <= and and if
                elif s 0x57f != rip-peek g_rc_sys @ != or if
                    late late-send rc-ask-again
                    s ret
                end
            end
        again
    end
end

#rc-call-end [*] -> [* | result]
word rc-call-end get-regs R_RAX reg g_regs @ g_rc_save @ 216 memcpy 2drop rc-regs! end

#rc-call [*, nr, a, b | c] -> [* | result]
word rc-call rc-call-start rc-call-run drop rc-call-end end

const PT_GET_RSEQ 0x420f        # the address, the size (4 bytes), the signature (4)

#rc-rseq-off [*] -> [*]
# The copy, stopped, has no rseq area any more (where the kernel writes the
# processor's number).  One process plays all threads in the past, and the area it has
# from the thread that was copied is written by that one's program, or is another
# thread's by then: a kernel that checks it kills the process when it is next
# interrupted.  The bytes stay as they were.
word rc-rseq-off
    272 alloc
    let q in
        q 16 0 memset_bytes
        PT_GET_RSEQ g_pid @ 24 q pt 0 > q @ 0 != and if
            q @ q 8 + u32@ 256 min q 12 + u32@
            let a n sig in
                310 a q 16 + n rc-mem-move n == if
                    # (rseq, to give it back)
                    334 a q 8 + u32@ 1 rc-call-start R_R10 sig rc-reg! rc-regs!
                    rc-call-run drop rc-call-end 0 == if 311 a q 16 + n rc-mem-move drop end
                end
            end
        end
        q 272 free
    end
end

#rc-fork [*] -> [* | pid]
# A stopped copy of the process (0: it could not be made), a child of l2db and not
# of the program.  It has no descriptors: a pipe the program waits on must end.
word rc-fork
    g_pid @
    let p in
        # (the copy has the mask too, until both are given the program's again)
        rc-hold
        PT_O_CLONE rc-options
        56 0x8000 0 0 rc-call-start
        rc-call-run
        let s in
            0
            let kid in
                s 16 shr PT_EV_CLONE == if
                    PT_GETEVENTMSG p 0 g_rc_buf @ pt drop g_rc_buf @ @ kid!
                    kid wait-for 2drop
                    rc-call-run drop
                end
                rc-call-end drop
                0 rc-options
                kid 0 == if p rc-release 0 ret end
                kid rc-pid!
                rc-regs!
                0 rc-options
                436 0 0xffffffff 0 rc-call drop
                109 0 0 0 rc-call drop
                g_rt @ g_rp_rt @ or if rc-rseq-off end
                kid rc-release p rc-release
                p rc-pid!
                kid
            end
        end
    end
end

#rc-kill [* | pid] -> [*]
word rc-kill let p in p if p 9 kill ignore p wait-for 2drop end end end

#ck-new [* | pid] -> [* | ck]
# A copy's record, for the place the process is at: its numbers are to be set.
word ck-new
    Ck.size alloc
    let pid c:Ck in
        pid c.pid! 0 c.ev! 0 c.from! 0 c.ways! 0 c.back! 0 c.cut! monotonic_ns c.time! c c.link! 0 c.li! 0 c.lrem!
        0 c.wi! 0 c.wrem! 0 c.thrs! 0 c.cur! 0 c.came!
        c
    end
end

#ck-free [* | ck] -> [*]
word ck-free let c:Ck in c.pid@ rc-kill c.thrs@ rts-free c.ways@ ways-free c Ck.size free end end

# ---------------------------------------------------------------------------
#  What a recording holds
# ---------------------------------------------------------------------------

#ck-count [*] -> [* | n]
word ck-count g_rc_cks @ da_len end

#ck-index [* | ck] -> [* | i]
# Where it is in g_rc_cks (-1: a side one).
word ck-index
    let c in ck-count for i in g_rc_cks @ i da_get c == if i ret end end -1 end
end

#ck-after [* | ck] -> [* | next]
# The copy after one of g_rc_cks (0: it is the last).
word ck-after ck-index 1 + dup ck-count < if g_rc_cks @ swap da_get else drop 0 end end

#kb-of [*, pid:Pid, name | name_len] -> [* | kb]
# A line of its /proc/PID/smaps_rollup.
word kb-of
    let p na nn in
        p "smaps_rollup" proc-file
            not if 2drop 0 ret end
            let a n in
                a n na nn index_of
                let k in
                    k 0 < if a n str_free 0 ret end
                    k nn + k!
                    while a k + u8@ 32 == do k 1 + k! end
                    0 while a k + u8@ dup 48 >= swap 57 <= and do 10 * a k + u8@ 48 - + k 1 + k! end
                    a n str_free
                end
            end
    end
end

#proc-file [*, pid:Pid, name | name_len] -> [*, addr, len | ok]
# Its /proc/PID/name, a new string.
word proc-file
    let p na nn in
        64 strbuf_new "/proc/" strbuf_append p as int strbuf_append_int "/" strbuf_append na nn strbuf_append
        let sb in sb strbuf_str file_read sb strbuf_free end
    end
end

#rc-held [*] -> [* | bytes]
# The memory the recording takes: the pages the copies have that the program
# has no more (each once), and the data of the system calls.
word rc-held
    g_rc_live @ dup "Pss_Anon:" kb-of swap "Anonymous:" kb-of -
    ck-count for i in g_rc_cks @ i da_get Ck.pid@ "Pss_Anon:" kb-of + end
    g_rc_sides @ da_len for i in g_rc_sides @ i da_get Ck.pid@ "Pss_Anon:" kb-of + end
    0 max 1024 * g_rc_bytes @ + g_rc_evs @ da_len 8 * +
end

#mem-left [*] -> [* | bytes]
# The machine's memory that is still to be had.
word mem-left
    "/proc/meminfo" file_read not if 2drop -1 1 shr ret end
    let a n in
        a n "MemAvailable:" index_of
        let k in
            k 0 < if a n str_free -1 1 shr ret end
            k 13 + k!
            while a k + u8@ 32 == do k 1 + k! end
            0 while a k + u8@ dup 48 >= swap 57 <= and do 10 * a k + u8@ 48 - + k 1 + k! end
            a n str_free 1024 *
        end
    end
end

#ways-before [*, ways | first] -> [* | ways]
# The way first and then the way (freed), a new one.
word ways-before
    let w f in f da_clone w da_len for i in w i da_get da_push end w da_free end
end

#ck-join [* | i] -> [*]
# Copy i (not the first or the last, not a cut) given up: what was counted from
# it is counted from the one before.
word ck-join
    let i in
        g_rc_cks @ i da_get g_rc_cks @ i 1 - da_get g_rc_cks @ i 1 + da_get
        let c:Ck p n:Ck in
            c.ways@
            let w in
                g_rc_sides @ da_len for k in
                    g_rc_sides @ k da_get
                    let s:Ck in
                        s.from@ c == if s.ways@ w ways-before s.ways! p s.from! end
                        s.link@ c == if p s.link! s.li@ w way-count + s.li! end
                    end
                end
                g_rc_places @ da_len for k in
                    g_rc_places @ k da_get
                    let s:Place in s.ck@ c == if s.ways@ w ways-before s.ways! p s.ck! end end
                end
                n.ways@ w ways-before n.ways! p n.from!
            end
            g_rc_cks @ i da_remove drop drop
            c ck-free
        end
    end
end

#side-drop [* | i] -> [*]
# A side copy given up, and what is counted from it.
word side-drop
    let i in g_rc_sides @ i da_remove let c in drop c places-drop c sides-drop c ck-free end end
end

#sides-drop [* | ck] -> [*]
word sides-drop
    let c in
        begin
            -1
            let at in
                g_rc_sides @ da_len for i in g_rc_sides @ i da_get let s:Ck in s.from@ c == s.link@ c == or if i at! end end end
                at 0 < if ret end
                at side-drop
            end
        again
    end
end

#places-drop [* | ck] -> [*]
# The places counted from the copy are no more (their numbers stay).
word places-drop
    let c in
        g_rc_places @ da_len for i in
            g_rc_places @ i da_get let p:Place in p.ck@ c == if p.ways@ ways-free 0 p.ways! 0 p.ck! end end
        end
    end
end

#ck-drop-first [*] -> [*]
# The oldest part of the recording given up.
word ck-drop-first
    g_rc_cks @ 0 da_remove
    let c in drop c places-drop c sides-drop c ck-free end
    g_rc_cks @ 0 da_get
    let c:Ck in
        0 c.from! c.ways@ ways-free 0 c.ways!
        c.ev@ g_rc_ev0 @ -
        let n in
            n for i in g_rc_evs @ i EV_CELLS * 4 + da_get let m in m if m strbuf_len g_rc_bytes @ swap - g_rc_bytes! m strbuf_free end end end
            g_rc_evs @
            let e in
                e da_data e da_data n EV_CELLS * 8 * + e da_len n EV_CELLS * - 8 * memmove
                e e da_len n EV_CELLS * - !
            end
            c.ev@ g_rc_ev0!
        end
    end
    g_rc_dropped @ not if 1 g_rc_dropped! "(the oldest part of the recording is dropped: record limit MB allows more)" say end
end

#ck-thin [* | oldest] -> [* | done]
# One copy less: the one whose going leaves the smallest gap for its age (the
# recording stays whole), or, when that is allowed, the oldest part.
word ck-thin
    let oldest in
        ck-count 3 < if oldest not if 0 ret end ck-count 2 < if 0 ret end ck-drop-first 1 ret end
        -1 0.0 monotonic_ns
        let best cost now in
            ck-count 2 - for i in
                i 1 +
                let k in
                    g_rc_cks @ k da_get let c:Ck in c.cut@ c.ways@ da_len 3000 > or not c.time@ end
                    let may t in
                        may if
                            g_rc_cks @ k 1 + da_get Ck.time@ g_rc_cks @ k 1 - da_get Ck.time@ - int>float
                            now t - 1 + int>float f/
                            let x in best 0 < x cost f< or if k best! x cost! end end
                        end
                    end
                end
            end
            best 0 < if oldest not if 0 ret end ck-drop-first else best ck-join end
            1
        end
    end
end

#rc-room [* | cut] -> [* | ok]
# Room for one more copy.  0: the machine has little memory left, so none is
# made (a cut, which the recording cannot do without, is while a quarter of that is left).
word rc-room
    let cut in
        # (those a gap is before can only go with the oldest part: some more of them)
        while ck-count KEEP >= do ck-count KEEP_GAPS >= ck-thin not if break end end
        monotonic_ns g_rc_look @ - g_rc_much @ if 40000000 else 200000000 end < if g_rc_low @ not cut or ret end
        # (a quarter is for what the copies come to hold as the program goes on:
        # each page it writes is one of the copy's own then)
        rc-held dup g_rc_limit @ 2 / > g_rc_much!
        while g_rc_limit @ 4 / 3 * > ck-count 1 > and do ck-count 8 / 1 max for 1 ck-thin drop end rc-held end
        monotonic_ns g_rc_look!
        mem-left
        let m in
            m MEM_LOW < g_rc_low!
            g_rc_low @ g_rc_lowsaid @ not and if
                1 g_rc_lowsaid! "(little memory is left: the recording makes no copies now, going back takes longer)" say
            end
            g_rc_low @ not cut m MEM_LOW 4 / > and or
        end
    end
end

# ---------------------------------------------------------------------------
#  Recording
# ---------------------------------------------------------------------------

# How a system call is kept
const C_CUT 0                   # not: a copy is made after it
const C_KEEP 1                  # its result and what it wrote
const C_AGAIN 2                 # it changes only the process: done again
const C_EXIT 3
const C_END 4                   # the recording ends there
const C_THREAD 5                # it makes a thread

import ./l2db_rthreads.sl

# read write open close stat fstat lstat poll lseek pread64 pwrite64 readv writev access
# dup dup2 pause nanosleep getitimer alarm setitimer getpid socket connect accept sendto recvfrom
# sendmsg shutdown bind listen getsockname getpeername kill uname fsync fdatasync truncate
# ftruncate getcwd chdir ... mkdirat
const KEPT "0 1 2 3 4 5 6 7 8 17 18 19 20 21 24 32 33 34 35 36 37 38 39 41 42 43 44 45 46 48 49 50 51 52 53 54 62 63
73 74 75 76 77 79 80 81 82 83 84 85 86 87 88 89 90 91 92 93 94 95 96 97 98 99 102 104 105 106 107 108 109 110
111 112 113 114 117 118 119 124 132 137 138 139 140 141 142 143 144 145 146 147 160 162 186 187 200 201 202
203 204 213 217 221 228 229 230 232 233 234 235 247 257 258 259 260 261 262 263 264 265 266 267 268 269 270 271
277 280 281 283 284 285 286 287 288 289 290 291 292 293 294 254 255 302 306 309 316 318 319 332 424 434 436 439 441 61 72 16"
# mprotect munmap brk rt_sigaction rt_sigprocmask rt_sigreturn mremap madvise sigaltstack
# arch_prctl set_tid_address set_robust_list rseq, mmap (see sys-kept)
const AGAIN "9 10 11 12 13 14 15 25 28 131 158 218 273 334"

#rc-class-init [*] -> [*]
word rc-class-init
    512 alloc g_rc_class!
    512 for i in g_rc_class @ i + C_CUT u8! end
    KEPT split_ws let l in l strlist_len for i in g_rc_class @ l i strlist_get parse_int drop + C_KEEP u8! end l strlist_free end
    AGAIN split_ws let l in l strlist_len for i in g_rc_class @ l i strlist_get parse_int drop + C_AGAIN u8! end l strlist_free end
    g_rc_class @ 60 + C_EXIT u8! g_rc_class @ 231 + C_EXIT u8!
    g_rc_class @ 59 + C_END u8! g_rc_class @ 322 + C_END u8! g_rc_class @ 425 + C_END u8!
end

#sys-kept [*] -> [* | class]
# How the system call the process is at (orig_rax) is kept.
word sys-kept
    R_ORIG reg R_RDI reg R_RSI reg R_RDX reg R_R10 reg
    let nr a b c d in
        nr TURN_CALL == if C_KEEP ret end
        nr 0 < nr 511 > or if C_CUT ret end
        # (other processes are cuts)
        nr 56 == nr 435 == or if thread-clone? if C_THREAD else C_CUT end ret end
        nr 9 == if
            # (memory shared with others that can be written: they write it too)
            d 1 band c 2 band and if C_END ret end
            d 0x20 band if C_AGAIN else C_CUT end ret
        end
        # (an address of the other end, a message: not looked into)
        nr 45 == nr 43 == nr 288 == or or if nr 45 == if R_R8 reg else b end if C_CUT else C_KEEP end ret end
        nr 286 == nr 38 == or if nr 286 == if d else c end if C_CUT else C_KEEP end ret end
        nr 72 == if b 5 == b 36 == or if C_CUT else C_KEEP end ret end
        nr 16 == if
            b 0x5401 == b 0x5413 == b 0x541b == or or b 0x5402 >= b 0x5404 <= and or b 0x5414 == or if C_KEEP else C_CUT end ret
        end
        nr 247 == nr 51 == nr 52 == or or if C_CUT ret end
        # (memory taken from copies: never)
        nr 28 == c 10 == and if C_KEEP ret end
        g_rc_class @ nr + u8@
    end
end

#out-add [*, mem:ptr, address | len] -> [* | mem:ptr]
# What the kernel wrote there kept: the address, the length, the bytes.
word out-add
    let m a n in
        a 0 == n 0 <= or if m ret end
        m not if n 32 + strbuf_new m! end
        m a 8 strbuf_append_le n 8 strbuf_append_le n strbuf_reserve m!
        310 a m strbuf_data m strbuf_len + n rc-mem-move n != if
            # (part of it is not there: as if nothing was)
            m dup strbuf_len 16 - strbuf_truncate ret
        end
        m 8 + n +!
        m
    end
end

#sys-outs [*, nr | result] -> [* | mem]
# What the system call wrote (a strbuf, or 0).
word sys-outs
    0 R_RDI reg R_RSI reg R_RDX reg R_R10 reg
    let nr r m a b c d in
        # (nanosleep's rest, when a signal ended it)
        nr 35 == if m b 16 out-add ret end
        nr 230 == if m d 16 out-add ret end
        nr 271 == if m a b 8 * out-add c 16 out-add ret end
        # (select's time that is left, always; its sets)
        nr 270 == if
            m R_R8 reg 16 out-add m!
            r 0 < if m ret end
            a 0 max 63 + 6 shr 8 *
            let n in m b n out-add c n out-add d n out-add end
            ret
        end
        r 0 < if m ret end
        nr
        match
            [0] => m b r out-add
            [17] => m b r out-add
            [45] => m b r c min out-add
            [19] =>
                c for i in
                    r 0 > if
                        b i 16 * + 8 mem-load drop b i 16 * + 8 + 8 mem-load drop
                        let at n in m at n r min out-add m! r n - r! end
                    end
                end
                m
            [4] => m b 144 out-add
            [5] => m b 144 out-add
            [6] => m b 144 out-add
            [262] => m c 144 out-add
            [332] => m R_R8 reg 256 out-add
            [7] => m a b 8 * out-add
            [36] => m b 32 out-add
            [228] => m b 16 out-add
            [229] => m b 16 out-add
            [96] => m a 16 out-add b 8 out-add
            [201] => m a 8 out-add
            [318] => m a r out-add
            [217] => m b r out-add
            [232] => m b r 12 * out-add
            [281] => m b r 12 * out-add
            [441] => m b r 12 * out-add
            [143] => m b 4 out-add
            [22] => m a 8 out-add
            [293] => m a 8 out-add
            [53] => m d 8 out-add
            [63] => m a 390 out-add
            [79] => m a r out-add
            [89] => m b r out-add
            [267] => m c r out-add
            [61] => m b 4 out-add d 144 out-add
            [98] => m b 144 out-add
            [97] => m b 16 out-add
            [302] => m d 16 out-add
            [204] => m c r out-add
            [99] => m a 112 out-add
            [137] => m b 120 out-add
            [138] => m b 120 out-add
            [118] => m a 4 out-add b 4 out-add c 4 out-add
            [287] => m b 32 out-add
            [309] => m a 4 out-add b 4 out-add
            [16] => b 0x5401 == if m c 36 out-add elif b 0x5413 == if m c 8 out-add elif b 0x541b == if m c 4 out-add else m end
            [_] => m
        end
    end
end

#sys-sum [*] -> [* | x]
# The arguments in one number, to see that they are the same again.
word sys-sum R_RDI reg R_RSI reg 3 * + R_RDX reg 5 * + end
wrapping

#ev-count [*] -> [* | n]
# How many system calls there were (the next one's number).
word ev-count g_rc_evs @ da_len EV_CELLS / g_rc_ev0 @ + end

#ev-keep [*, nr:int, result:int, sum:int | mem:ptr] -> [*]
# One more kept; the program is just after it.
word ev-keep
    let nr r sum m in
        g_rc_evs @ nr da_push rip da_push r da_push sum da_push m da_push g_rc_evs!
        m if m strbuf_len g_rc_bytes+! end
        ev-count rec-event
    end
end

#rc-clean-flags [*] -> [*]
# rcx and r11 after a system call as they always are, and no system call to be
# started again (the registers are set).
word rc-clean-flags
    R_RCX rip rc-reg! R_R11 R_FLAGS reg FLAG_TF FLAG_RF bor bnot band rc-reg! R_ORIG -1 rc-reg! rc-regs!
end

#rc-rewind [*] -> [*]
# The process, stopped in a system call that is not done, back at its
# instruction.
word rc-rewind R_RIP rip 2 - rc-reg! R_RAX R_ORIG reg rc-reg! R_ORIG -1 rc-reg! rc-regs! end

#rc-cancel [*] -> [*]
# ... stopped where it enters one: the same.
word rc-cancel
    R_ORIG reg
    let nr in
        R_ORIG -1 rc-reg! rc-regs!
        PT_SYSCALL 0 rc-resume rc-raw drop get-regs
        R_ORIG nr rc-reg! rc-rewind
    end
end

#rc-copy [* | cut] -> [*]
# A copy of the program where it is, the next one of the recording.
word rc-copy
    let cut in
        cut rc-room not if cut if "(too little memory: the recording ends here)" say 1 g_rc_over! end ret end
        g_bps @ da_len if bps-in? else 0 end
        let inside in
            inside if bps-remove end
            rc-fork
            let pid in
                inside if bps-insert end
                pid 0 == if cut if "(no copy of the program can be made: the recording ends here)" say 1 g_rc_over! end ret end
                pid ck-new
                let c:Ck in
                    ev-count c.ev! cut c.cut!
                    g_rt @ if g_rt @ rts-clone c.thrs! g_rt_cur @ c.cur! end
                    g_rc_lck @ if g_rc_lck @ c.from! g_rc_lways @ da_clone c.ways! else 4 da_new c.ways! end
                    g_rc_cks @ c da_push g_rc_cks!
                    c g_rc_lck!
                    g_rc_lways @ da_clear g_rc_lways!
                    g_rc_seen @ da_clear g_rc_seen! 0 g_rc_seen0! 0 g_rc_prev!
                    rt-anew
                end
            end
        end
    end
end

#bps-in? [*] -> [* | flag]
# The int3s are in the program now.
word bps-in? bp-count for i in g_bps @ i 4 * 2 + da_get 0 >= if 1 ret end end 0 end

#rc-copy-now? [*] -> [* | flag]
# It is time for one more copy.
word rc-copy-now? g_rc_lck @ let c:Ck in monotonic_ns c.time@ - g_rc_gap @ > end end

#rc-over-say [*, addr | len] -> [* | why]
# The program is held where the recording ends.
word rc-over-say 1 g_rc_over! say "record" reason 0 g_sig! Stop.signal end

#rc-prctl [*, option | value] -> [*]
word rc-prctl let o v in 157 o v 0 rc-call drop end end

#rc-may-tsc [*] -> [*]
# The program, stopped where it enters a system call that makes a process,
# may use rdtsc there: the new one is not l2db's, and would get a signal.
word rc-may-tsc
    rc-cancel
    PR_SET_TSC PR_TSC_ENABLE rc-prctl
    0
    let late in
        begin
            PT_SYSCALL 0 rc-resume
            rc-raw 8 shr 255 band
            let sig in
                sig 0x85 == sig 0 == or if break end
                late sig late-add late!
            end
        again
        late late-send
    end
    get-regs
end

#rc-syscall [*] -> [* | why]
# The program, stopped where it enters a system call, through it (-1: go
# on).
word rc-syscall
    get-regs
    g_rt @ if rt-before dup -2 != if ret end drop end
    sys-kept R_ORIG reg sys-sum
    let class nr sum in
        class C_THREAD == if nr sum rt-spawn ret end
        g_rt @ if
            nr 60 == if rt-alone? not if sum rt-exit ret end end
            nr rt-waits? if class nr sum rt-call ret end
        end
        class C_EXIT == class C_END == or if
            R_RDI reg
            let code in
                rc-cancel W_ENTER 0 rec-way
                class C_EXIT == if
                    code 255 band g_rt_code!
                    g_rt_trying @ code 255 band 0 == g_rt_only @ or and if 1 g_rc_over! Stop.signal ret end
                    "The program is about to end with exit code " put code 255 band say-int
                    ": continue lets it, the recording ends with it" rc-over-say
                elif nr 59 == nr 322 == or if "The program is about to run another one: the recording ends here" rc-over-say
                elif nr 9 == if "The program is about to share memory with others: the recording ends here" rc-over-say
                else "The program is about to use io_uring, whose results come without a system call: the recording ends here" rc-over-say end
                ret
            end
        end
        class C_CUT == if W_ENTER 0 rec-way end
        nr 56 == nr 57 == nr 58 == nr 435 == or or or bps-in?
        let forks inside in
            # (the new process is not to have the int3s)
            forks if rc-may-tsc inside if bps-remove end end
            rc-ask-again PT_SYSCALL 0 rc-resume
            rc-raw
            let s in
                s 255 band 127 != if s stop-of ret end
                get-regs
            end
            forks if PR_SET_TSC PR_TSC_SIGSEGV rc-prctl inside if bps-insert end end
        end
        class nr sum rc-sys-done
    end
end

#rc-sys-done [*, class, nr | sum] -> [* | why]
# The program came back from the system call (-1: go on).
word rc-sys-done
    let class nr sum in
        nr TURN_CALL == g_rt_order @ and if R_RAX rt-turns rc-reg! rc-regs! end
        R_RAX reg
        let r in
            # (a signal came: it is as if the call was not made yet; rc-signal goes on)
            r -512 <= r -516 >= and if
                class C_CUT == if rec-ways @ da_len 3 - rec-cut end
                # (not left to the kernel, which has a call of its own for some)
                g_rt @ if rc-rewind end
                -1 ret
            end
            nr 15 != if rc-clean-flags end
            rip g_rc_exit! nr g_rc_exitnr!
            class C_CUT == if 1 rc-copy
            else
                nr r sum class C_KEEP == if nr r sys-outs else 0 end ev-keep
                rc-copy-now? if 0 rc-copy end
            end
            rt-turn
        end
    end
end

#rc-tsc-live [* | bytes] -> [*]
# rdtsc done for the program (it is made to fault while a recording is there).
word rc-tsc-live
    let n in
        rc-tsc
        let t in
            R_RAX t 0xffffffff band rc-reg! R_RDX t 32 shr 0xffffffff band rc-reg!
            n 3 == if R_RCX 0 rc-reg! end
            R_RIP rip n + rc-reg! rc-regs!
            -1 t 0 0 ev-keep -1 g_rc_exitnr!
            rc-copy-now? if 0 rc-copy end
        end
    end
end

#sync-signal? [* | sig] -> [* | flag]
# A signal an instruction makes: SIGILL, SIGTRAP, SIGBUS, SIGFPE, SIGSEGV.
word sync-signal? let s in s 4 == s 5 == or s 7 == or s 8 == or s 11 == or end end

#sig-caught? [* | sig] -> [* | flag]
# The program has a handler for it.
word sig-caught? "SigCgt:" rot sig-in? end

#sig-in? [*, set, set_len | sig] -> [* | flag]
# The signal is in the set of that name in /proc/PID/status.
word sig-in?
    let na nn sig in
        g_pid @ "status" proc-file not if 2drop 0 ret end
        let a n in
            a n na nn index_of
            let k in
                0 k 8 + k!
                while a k + u8@ 32 > do
                    16 * a k + u8@ dup 58 < if 48 - else 87 - end + k 1 + k!
                end
                a n str_free
                sig 1 - shr 1 band
            end
        end
    end
end
wrapping

#rc-place-known [*] -> [* | ok]
# The program, stopped by a signal that came from outside, on to where the
# recording can find it again: the next system call.
# Signals that come meanwhile are sent again there.
word rc-place-known
    0 g_rc_late! 0 g_rc_held!
    rc-place-find
    g_pid @ if
        g_rc_held @ if g_pid @ rc-release end
        g_rc_late @ late-send rc-ask-again
    end
end

global g_rc_late                # those (late-add)
global g_rc_exitnr              # the system call g_rc_exit is the end of
global g_rc_crowd               # signals one after the other, nothing of the program between them
global g_rc_entered             # the program is where it enters a system call, for rc-signal to go on with
global g_rc_held                # rc-hold was called for it

#rc-place-find [*] -> [* | ok]
word rc-place-find
    R_RAX reg
    let r in
        r -512 <= r -516 >= and R_ORIG reg 0 >= and if rc-rewind W_ENTER 0 rec-way 1 ret end
    end
    g_rc_stepping @ if 1 ret end
    rip g_rc_exit @ == rec-ways @ da_len 3 <= and if
        # (back from a handler, and the next signal is there: the program would get nowhere when that
        # goes on)
        g_rc_exitnr @ 15 == if 1 g_rc_crowd+! else 0 g_rc_crowd! end
        g_rc_crowd @ 8 < if 1 ret end
    end
    # (at a place: rec-at was called for it)
    rt-at-place? if 1 ret end
    g_rc_crowd @ 0 g_rc_crowd!
    let crowd in
    # (a program with a timer that calculates only is not to wait each time)
    monotonic_ns g_rc_gapped @ 10 < if 100000000 else 10000000 end +
    let until in
        1 g_rc_held! rc-hold
        PT_SYSCALL 0 rc-resume
        begin
            rc-quick
            let s in
                s -1 != if
                    s 255 band 127 != if s stop-of drop 0 ret end
                    get-regs
                    s 8 shr 255 band
                    let sig in
                        sig 0x85 == if
                            # (the call is made first, or it never is)
                            crowd 8 >= if 1 g_rc_entered! 1 ret end
                            rc-cancel W_ENTER 0 rec-way 1 ret
                        end
                        # (a breakpoint: before it)
                        sig 5 == if R_RIP rip 1 - rc-reg! rc-regs! rip rec-at rip g_rc_here! rt-came 1 ret end
                        sig sync-signal? if W_FAULT 0 rec-way 1 ret end
                        sig SIGSTOP != if g_rc_late @ sig late-add g_rc_late! end
                        PT_SYSCALL 0 rc-resume
                    end
                end
            end
            monotonic_ns until > if
                rc-halt
                begin
                    rc-raw
                    let s in
                        s 255 band 127 != if s stop-of drop 0 ret end
                        s 8 shr 255 band SIGSTOP == if get-regs break end
                        get-regs
                        s 8 shr 255 band let sig in
                            sig 0x85 == if rc-cancel W_ENTER 0 rec-way g_rc_stale 1 ! 1 ret end
                            # (an int3: before it)
                            sig 5 == if R_RIP rip 1 - rc-reg! rc-regs! rip rec-at rip g_rc_here! rt-came g_rc_stale 1 ! 1 ret end
                            sig sync-signal? if W_FAULT 0 rec-way g_rc_stale 1 ! 1 ret end
                            g_rc_late @ sig late-add g_rc_late!
                        end
                        PT_SYSCALL 0 rc-resume
                    end
                again
                0 ret
            end
            20000 sleep_ns
        again
    end
    end
end

#rc-anew [*] -> [*]
# The place cannot be found again: the past goes on from a copy of the program
# here, and has a gap before it.
word rc-anew
    1 g_rc_gapped+!
    g_rc_gapped @ 1 == if
        "(the program was stopped in a long calculation: what it did between the last system call and here cannot be gone back into)" say
    end
    2 rc-copy
end

#rc-deliver [*] -> [* | why]
# The signal g_sig given to the program (-1: it goes on; its handler, when it
# has one, is where a copy is made).
word rc-deliver
    g_sig @
    let sig in
        0 g_sig!
        sig sig-caught? not if
            "SigIgn:" sig sig-in? if -1 ret end
            sig quiet-signal? sig 18 == or sig 19 >= sig 22 <= and or if -1 ret end
            begin
                PT_CONT sig rc-resume
                rc-raw dup 255 band 127 != if stop-of ret end drop
            again
        end
        begin
            PT_SETSIGINFO g_pid @ 0 g_rc_info @ pt drop
            PT_SINGLESTEP sig rc-resume
            rc-raw
            let s in
                s 255 band 127 != if s stop-of ret end
                get-regs
                s 8 shr 255 band 5 == if break end
            end
        again
        0 g_rc_exit!
        1 rc-copy
        -1
    end
end

#rc-signal [* | status] -> [* | why]
# The program was stopped by a signal (-1: it goes on).
word rc-signal
    let s in
        s 8 shr 255 band
        let sig in
            sig 11 == if at-tsc? dup if rc-tsc-live rt-turn ret end drop end
            sig SIGSTOP == if
                g_rc_stale @ g_ctl_stop @ not and if 0 g_rc_stale! -1 ret end
                0 g_rc_crowd!
                rc-place-known not if g_pid @ if rc-anew else Stop.ended ret end end
                s stop-of ret
            end
            # (Ctrl-C that ended a search: the program is not to get it)
            sig 2 == g_rc_int @ and if 0 g_rc_int! -1 ret end
            PT_GETSIGINFO g_pid @ 0 g_rc_info @ pt drop
            sig sync-signal? if W_FAULT 0 rec-way s stop-of
                dup Stop.quiet == if drop sig g_sig! -1 end ret
            end
            rc-place-known not if g_pid @ if rc-anew else Stop.ended ret end end
            g_rc_entered @ if 0 g_rc_entered! g_pid @ sig kill ignore rc-syscall ret end
            sig g_sig!
            sig quiet-signal? if rc-deliver ret end
            s stop-of dup Stop.quiet == if drop -1 end
        end
    end
end

#rc-live-run [*] -> [* | why]
# PT_CONT while recording (the int3s are in).
word rc-live-run
    g_rt @ if monotonic_ns g_rt_since! end
    begin
        g_sig @ if rc-deliver dup -1 != if ret end drop end
        rip bp-at 0 >= if bps-in? else 0 end if
            rip g_rc_here @ != if rip rec-at end
            0 g_rc_here! R_RIP rip 1 + reg! Stop.trap ret
        end
        PT_CONT g_resumed!
        rt-at-place? if rt-pass else -1 end
        let s in
            0 g_rc_here!
            s -1 == if rc-ask-again PT_SYSCALL 0 rc-resume g_rt @ if rt-raw else rc-raw end s! end
            s -2 == if rt-slice dup -1 != if ret end drop continue end
            s 255 band 127 != if s stop-of ret end
            get-regs
            s 8 shr 255 band 0x85 == if rc-syscall dup -1 != if ret end drop
            elif s 0x57f == rip 1 - rt-place-at 0 >= and if
                rt-place dup -1 != if ret end drop
                rt-user-bp? if 0 g_rc_exit! R_RIP rip 1 + reg! Stop.trap ret end
            elif s 0x57f == if
                rip 1 - bp-at 0 >= if rip 1 - rec-at else W_FAULT 0 rec-way end
                0 g_rc_exit! Stop.trap ret
            else s rc-signal dup -1 != if ret end drop end
        end
        g_pid @ not if Stop.ended ret end
        g_rc_over @ if Stop.signal ret end
        g_rt_came @ if Stop.trap ret end
    again
end

#rc-live-step [*] -> [* | why]
# PT_SINGLESTEP while recording.
word rc-live-step
    1 g_rc_stepping! defer 0 g_rc_stepping! end
    g_rt_cur @
    let num in
    begin
        # (into a handler: that is the step)
        g_sig @ if rc-deliver dup -1 != if ret end drop g_rc_exit @ 0 == if Stop.trap ret end end
        PT_SINGLESTEP g_resumed!
        at-tsc? dup if rc-tsc-live Stop.trap ret end drop
        at-syscall? rip
        let sys from in
            0 g_rc_exit!
            sys if PT_SYSCALL else PT_SINGLESTEP end 0 rc-resume
            rc-raw
            let s in
                s 255 band 127 != if s stop-of ret end
                get-regs
                s 8 shr 255 band 0x85 == if
                    rc-syscall dup -1 != if ret end drop
                    # (it waits, or has ended: the others go on until it does)
                    g_rt @ if g_rt_cur @ num != if num rt-until dup -1 != if ret end drop end end
                    g_rc_exit @ if Stop.trap ret end
                elif s 0x57f == sys not and if 1 rec-steps rip from != if 0 g_rt_on! rt-came end Stop.trap ret
                else -1 g_rc_exit! s rc-signal dup -1 != if ret end drop end
            end
        end
    again
    end
end

# ---------------------------------------------------------------------------
#  A process in the past
# ---------------------------------------------------------------------------

#cur-kind [* | cursor] -> [* | kind]
# The way it is on.
word cur-kind
    let c:Cursor in
        c.ways@ 0 == if W_END ret end
        c.i@ c.ways@ way-count >= if W_END else c.ways@ c.i@ way-kind end
    end
end

#cur-a [* | cursor] -> [* | a]
word cur-a let c:Cursor in c.ways@ c.i@ way-a end end

#cur-done? [* | cursor] -> [* | flag]
word cur-done? cur-kind W_END == end

#cur-ready [* | cursor] -> [*]
# Ways over the moment they start, passed.
word cur-ready
    let c:Cursor in
        begin
            c cur-kind
            let k in
                k W_END == if ret end
                k W_EVENT == if g_rp_ev @ c cur-a >=
                elif k W_ENTER == if at-syscall?
                elif k W_PLACE == if rp-due?
                else c.rem@ 0 <= end
                not if ret end
                c cur-next
            end
        again
    end
end

#cur-next [* | cursor] -> [*]
word cur-next
    let c:Cursor in
        c.i@ 1 + c.i!
        c.i@ c.ways@ way-count < if c.ways@ c.i@ way-n c.rem! end
    end
end

#cur-set [*, cursor | ways] -> [*]
word cur-set let c:Cursor w in w c.ways! -1 c.i! c cur-next end end

#cur-note [*, cursor, kind | a] -> [*]
# Something happened that the way may count.
word cur-note
    let c:Cursor k a in
        c cur-kind k != if ret end
        k W_AT == k 255 band W_WRITE == or if c cur-a a != if ret end end
        c.rem@ 1 - c.rem!
        c cur-ready
    end
end

#rp-note [*, kind | a] -> [*]
word rp-note let k a in g_rp_l @ k a cur-note g_rp_w @ k a cur-note end end

#rp-arrive [* | from] -> [*]
# The process came to rip from there: an address a way counts.
word rp-arrive
    let from in
        # (a string instruction goes on: it is there already)
        from rip == if at-rep? if ret end end
        W_AT rip rp-note
        g_rp_watchx @ if rip g_rp_watch @ == if 1 g_rp_wrote! end end
        # (the exec break point is not to see it again)
        rip g_rp_dr1 @ == rip g_rp_dr2 @ == g_rp_dr2n @ 0 == and or rip rp-place-at == or if R_FLAGS R_FLAGS reg FLAG_RF bor rc-reg! rc-regs! end
        g_rp_l @ cur-ready g_rp_w @ cur-ready
    end
end

#watch-bits [* | bytes] -> [* | bits]
# Debug register 7's for a watch of writes, that of register 0.
word watch-bits match [1] => 0x10000 [2] => 0x50000 [4] => 0xd0000 [_] => 0x90000 end end

#way-writes? [*] -> [* | bytes]
# The way walked counts writes to a place next: how many bytes it has (0: not that).
word way-writes? g_rp_w @ cur-kind let k in k 255 band W_WRITE == if k 256 / else 0 end end end

#rp-dr7 [*] -> [*]
# The debug registers as the ways and the watch want them.
word rp-dr7
    g_rp_l @ dup cur-kind W_AT == if cur-a else drop 0 end
    way-writes? dup if g_rp_w @ cur-a else g_rp_w @ dup cur-kind W_AT == if cur-a else drop 0 end end
    let a wn b in
        a b == wn 0 == and if 0 b! end
        a g_rp_dr1 @ != b g_rp_dr2 @ != or wn g_rp_dr2n @ != or g_rp_dr7 @ -1 == or if
            # (off first: an address is checked against what is on)
            7 0 rc-dr
            1 a rc-dr 2 b rc-dr
            g_rp_watchn @ if 0 g_rp_watch @ rc-dr end
            g_rp_watchn @ if 1 g_rp_watchx @ not if g_rp_watchn @ watch-bits + end else 0 end
            a if 4 + end
            wn if 16 + wn watch-bits 8 shl + elif b if 16 + end
            # (what is in debug register 3 stays on)
            dup g_rp_dr7! g_rp_dr3 @ if 64 + end 7 swap rc-dr
            a g_rp_dr1! b g_rp_dr2! wn g_rp_dr2n!
        end
        # (at one of them: its instruction is to run)
        a rip == b rip == wn 0 == and or g_rp_watchx @ g_rp_watch @ rip == and or if R_FLAGS R_FLAGS reg FLAG_RF bor rc-reg! rc-regs! end
    end
end

#rp-off-way [*, addr | len] -> [* | what]
# It does not do what it did.
word rp-off-way
    g_rc_away @ not if 1 g_rc_away! "(the program does not do the same again: " put put ")" say else 2drop end
    Rp.gone
end

#rp-cpu [*] -> [* | ns]
# The time the process has run so far, on a CPU (it is stopped).
word rp-cpu
    g_pid @ bnot 3 shl 2 bor g_rc_buf @ 64 + syscall.clock_gettime drop
    g_rc_buf @ 64 + dup @ 1000000000 * swap 8 + @ +
end

#rp-wait [* | time] -> [* | status]
# Waits for the process; when it has run that many ns (0: no matter) it is
# made to stop.  In a search it runs on the CPU l2db is on (cpu-one), so only while l2db
# sleeps: the sleeps are as exact as the kernel's timers, a busy machine or not.
word rp-wait
    let time in
        time 0 == if rc-raw ret end
        begin
            rc-quick let s in s -1 != if s ret end end
            time rp-cpu g_rp_cpu0 @ - -
            let left in
                left 0 <= if
                    g_rp_stop @ not if 1 g_rp_stop! rc-halt end
                    rc-raw ret
                end
                left 200 max 300000 min sleep_ns
            end
        again
    end
end

#cpu-one [*] -> [*]
# l2db stays on the CPU it is on, until cpu-any; so do the processes it makes (rp-from).
word cpu-one
    g_cpu_was @ if ret end
    128 alloc g_cpu_was!
    0 128 g_cpu_was @ syscall.sched_getaffinity
    let n in
        n 0 <= if g_cpu_was @ 128 free 0 g_cpu_was! ret end
        g_cpu_one @ not if 128 alloc g_cpu_one! end
        g_cpu_one @ 128 memzero
        g_cell @ 0 ! g_cell @ 0 0 syscall.getcpu drop
        g_cell @ @ 0xffffffff band
        let cpu in g_cpu_one @ cpu 8 / + 1 cpu 7 band shl u8! end
        0 128 g_cpu_one @ syscall.sched_setaffinity drop
    end
    # (a short turn: when l2db wakes up it need not wait for the process's to end)
    100000 cpu-turn
end

#cpu-turn [* | ns] -> [*]
# How long l2db runs at a time, at least, when others want the CPU (0: as the kernel likes).
word cpu-turn
    let ns in
        64 alloc
        let attr in
            0 attr 48 0 syscall.sched_getattr 0 == if attr 24 + ns ! 0 attr 0 syscall.sched_setattr drop end
            attr 64 free
        end
    end
end

#cpu-any [*] -> [*]
word cpu-any
    g_cpu_was @ not if ret end
    0 128 g_cpu_was @ syscall.sched_setaffinity drop
    g_cpu_was @ 128 free 0 g_cpu_was!
    0 cpu-turn
end

#rp-event [*] -> [* | what]
# The process is at a system call (not done): it gets what the program got.
word rp-event
    g_rp_ev @ g_rc_ev0 @ - EV_CELLS *
    let e in
        e 0 < e g_rc_evs @ da_len >= or if "a system call more" rp-off-way ret end
        g_rc_evs @ e da_get g_rc_evs @ e 1 + da_get g_rc_evs @ e 2 + da_get g_rc_evs @ e 3 + da_get g_rc_evs @ e 4 + da_get
        let nr at r sum mem in
            # (it waits there, and another thread goes on)
            nr EV_SWITCH == if sum 8 shr R_ORIG reg != if "another system call" rp-off-way else rc-rewind rp-turn end ret end
            nr R_ORIG reg != rip at != nr 15 != and or sys-sum sum != or if "another system call" rp-off-way ret end
            # (a thread's rseq: see rc-rseq-off)
            g_rc_class @ nr + u8@ C_AGAIN == nr 334 == g_rp_rt @ and not and if
                r rp-again
            else
                mem if
                    mem strbuf_data mem strbuf_len
                    let p n in
                        while n 0 > do
                            p @ p 8 + @
                            let a k in
                                a NEW_THREAD == if p 16 + rp-new-thread else 311 a p 16 + k rc-mem-move drop end
                                g_rp_watchn @ g_rp_watchx @ not and if a g_rp_watch @ g_rp_watchn @ + < a k + g_rp_watch @ > and if g_rp_hits @ 1 bor g_rp_hits! end end
                                way-writes? let m in
                                    m if a g_rp_w @ cur-a m + < a k + g_rp_w @ cur-a > and if g_rp_hits @ 4 bor g_rp_hits! end end
                                end
                                p k + 16 + p! n k - 16 - n!
                            end
                        end
                    end
                end
                R_RAX r rc-reg! rc-clean-flags
            end
            1 g_rp_ev+! 1 g_rp_emu! 0 g_rp_came!
            W_EVENT 0 rp-note
            Rp.event
        end
    end
end

#rp-again [* | result] -> [*]
# The system call the process is at, one that changes only itself, done.
word rp-again
    R_ORIG reg R_RDI reg R_RSI reg R_R10 reg R_RDX reg
    let r nr a b d c in
        rc-rewind
        # (at the address it was given)
        nr 9 == r 0 > and if R_RDI r rc-reg! R_R10 d 0x10 bor rc-reg! rc-regs! end
        nr 25 == r a != and r 0 > and if R_R10 3 rc-reg! R_R8 r rc-reg! rc-regs! end
        # (the first stop may be the end of the one that was not done)
        rip
        let from in
            begin
                PT_SYSCALL 0 rc-resume rc-raw 255 band 127 != if ret end
                get-regs
                rip from 2 + == if break end
            again
        end
        PT_SYSCALL 0 rc-resume rc-raw drop
        get-regs
        nr 15 == if R_ORIG -1 rc-reg! rc-regs! ret end
        nr 9 == nr 25 == or if R_RDI a rc-reg! R_R10 d rc-reg! nr 25 == if R_R8 g_rc_r8 @ rc-reg! end end
        R_RAX r rc-reg! rc-clean-flags
    end
end

#rp-tsc [* | bytes] -> [* | what]
# rdtsc's time from the recording.
word rp-tsc
    let n in
        g_rp_ev @ g_rc_ev0 @ - EV_CELLS *
        let e in
            e g_rc_evs @ da_len >= if "rdtsc once more" rp-off-way ret end
            g_rc_evs @ e da_get -1 != if "rdtsc" rp-off-way ret end
            g_rc_evs @ e 2 + da_get
            let t in
                R_RAX t 0xffffffff band rc-reg! R_RDX t 32 shr 0xffffffff band rc-reg!
                n 3 == if R_RCX 0 rc-reg! end
                R_RIP rip n + rc-reg! rc-regs!
            end
            1 g_rp_ev+! 0 g_rp_came!
            W_EVENT 0 rp-note
            Rp.event
        end
    end
end

#rp-written [*] -> [*]
# The places in g_rp_hits were written (each counted once for a string
# instruction, which is made to end).
word rp-written
    g_rp_hits @ 1 band if 1 g_rp_wrote! end
    g_rp_hits @ 4 band way-writes? and if g_rp_w @ dup cur-kind over cur-a cur-note end
    0 g_rp_hits!
end

#dr-hits [* | dr6] -> [* | bits]
# The places watched that debug register 6 says were written.
word dr-hits
    g_rp_watchn @ g_rp_watchx @ not and if 1 else 0 end way-writes? if 4 + end band
end

#rp-enter [*] -> [* | what]
# At a system call, which a way ends before: as it was there, the processor's
# marks of it in rcx and r11.
word rp-enter
    begin
        PT_SYSEMU 0 rc-resume
        rc-raw
        let s in
            s 255 band 127 != if "it ended" rp-off-way ret end
            get-regs
            s 8 shr 255 band 0x85 == if break end
        end
    again
    rc-rewind 0 g_rp_emu! W_ENTER 0 rp-note
    Rp.enter
end

#rp-step [*] -> [* | what]
# One instruction.
word rp-step
    0 g_rp_wrote! 0 g_rp_hits! 0 g_rp_taken!
    g_rp_rt @ if rp-due? if rp-turn ret end end
    # (what rp-block has in debug register 3)
    g_rp_dr3 @ if 0 g_rp_dr3! -1 g_rp_dr7! end
    rip
    let from in
        # (a way counts these as events, not as steps)
        at-tsc? dup if rp-tsc from rp-arrive ret end drop
        at-syscall? if
            g_rp_l @ cur-kind W_ENTER == g_rp_w @ cur-kind W_ENTER == or if rp-enter ret end
            R_R8 reg g_rc_r8!
            PT_SYSEMU 0 rc-resume
            rc-raw
            let s in
                s 255 band 127 != if "it ended" rp-off-way ret end
                get-regs
                s 8 shr 255 band 0x85 != if rp-step ret end
            end
            rp-event dup Rp.gone == if ret end
            g_rp_hits @ if rp-written end
            from rp-arrive
            ret
        end
        at-rep? 4 code-at
        let rep code known in
            rp-dr7
            begin
                PT_SINGLESTEP 0 rc-resume
                rc-raw
                let s in
                    s 255 band 127 != if "it ended" rp-off-way ret end
                    get-regs
                    s 8 shr 255 band
                    let sig in
                        # (after a system call not done the first stop is still at its end)
                        sig 5 == if g_rp_emu @ rip from == and rep not and if 0 g_rp_emu! continue end break end
                        sig SIGSTOP == if 0 g_rp_stop! end
                        sig sync-signal? if W_FAULT 0 rp-note sig g_rp_sig! Rp.fault ret end
                    end
                end
            again
            0 g_rp_emu!
            g_rp_watchn @ way-writes? or if
                6 rc-dr@ dr-hits
                let bits in
                    bits if
                        6 0 rc-dr
                        rep if
                            g_rp_rep @ from != if from g_rp_rep! 0 g_rp_reps! end
                            bits g_rp_reps @ bnot band bits g_rp_reps @ bor g_rp_reps! bits!
                        end
                        bits g_rp_hits! rp-written
                    end
                end
            end
            rip from != if 0 g_rp_rep! end
            from rip code known branch-taken? g_rp_taken!
            W_STEPS 0 rp-note
            rip from != if rp-came end
            from rp-arrive
            Rp.step
        end
    end
end

#branch-taken? [*, from, to, code:int | known] -> [* | flag]
# The instruction at from (its first 4 bytes: code) was a branch, and it was
# taken: what the processor's own branch steps stop after.
word branch-taken?
    let from to c known in
        known not if 0 ret end
        c 255 band
        let b in
            # (prefixes: notrack, bnd, rep of a ret, rex)
            while b 0x3e == b 0xf2 == or b 0xf3 == or b 0xf0 band 0x40 == or c 0 != and do c 8 shr c! from 1 + from! c 255 band b! end
            b 0xe8 >= b 0xeb <= and b 0xea != and b 0xc3 == or b 0xc2 == or if 1 ret end
            b 0xf0 band 0x70 == b 0xe0 >= b 0xe3 <= and or if to from 2 + != ret end
            b 0x0f == if c 12 shr 15 band 8 == if to from 6 + != ret end end
            b 0xff == if c 11 shr 7 band let k in k 2 == k 4 == or ret end end
            0
        end
    end
end

#near-syscall [* | rip] -> [*, address | ok]
# The first syscall instruction's bytes after rip in the program's code (0:
# none); ok 0: a second one follows closely, or it is not the program's code.
word near-syscall
    let a in
        a g_text_lo @ < a g_text_hi @ >= or g_rc_text @ not or if 0 0 ret end
        # (g_rc_syss: their addresses, sorted)
        0 g_rc_syss @ da_len
        let lo hi in
            while lo hi < do
                lo hi + 2 /
                let m in g_rc_syss @ m da_get a < if m 1 + lo! else m hi! end end
            end
            lo g_rc_syss @ da_len >= if 0 1 ret end
            g_rc_syss @ lo da_get
            lo 1 + g_rc_syss @ da_len < if g_rc_syss @ lo 1 + da_get over - 1024 > else 1 end
        end
    end
end

#rp-block [*] -> [* | what]
# On to the next branch that is taken, or something that counts (g_rp_taken:
# a branch it was).  Steps where that cannot be: a way counts them, or a
# system call is near (it would be done).
word rp-block
    g_rp_l @ cur-kind W_STEPS == g_rp_w @ cur-kind W_STEPS == or if rp-step ret end
    g_rp_rt @ if rp-due? if 0 g_rp_wrote! 0 g_rp_hits! rp-turn ret end end
    at-syscall? at-tsc? or if rp-step ret end
    rip near-syscall
    let sys ok in
        ok not if rp-step ret end
        rp-dr7
        # (or a place where threads change is before it)
        rp-place-at let p in p rip > sys 0 == p sys < or and if p sys! end end
        # (debug register 3: stopped before it)
        sys g_rp_dr3 @ != if
            7 g_rp_dr7 @ rc-dr
            sys if 3 sys rc-dr 7 g_rp_dr7 @ 64 + rc-dr end
            sys g_rp_dr3!
        end
        0 g_rp_wrote! 0 g_rp_hits!
        rip
        let from in begin
            PT_SINGLEBLOCK 0 rc-resume
            rc-raw
            let s in
                s 255 band 127 != if "it ended" rp-off-way ret end
                get-regs
                s 8 shr 255 band
                let sig in
                    sig 5 == if g_rp_emu @ rip from == and if 0 g_rp_emu! continue end break end
                    sig SIGSTOP == if 0 g_rp_stop! end
                    # (rdtsc further on in the block)
                    sig 11 == at-tsc? 0 != and if 0 g_rp_taken! 0 g_rp_emu! at-tsc? rp-tsc 0 rp-arrive ret end
                    sig sync-signal? if 0 g_rp_taken! W_FAULT 0 rp-note sig g_rp_sig! Rp.fault ret end
                end
            end
        again end
        0 g_rp_emu!
        6 rc-dr@
        let d6 in
            # (its bit 14: a branch)
            d6 0x4000 band 14 shr g_rp_taken!
            d6 15 band if 6 0 rc-dr end
            d6 dr-hits dup g_rp_hits! if at-rep? dup if rp-rep-end else drop end rp-written end
        end
        rp-came 0 rp-arrive
        Rp.step
    end
end

#rp-rep-end [* | bytes] -> [*]
# The string instruction the process is in run to its end (it wrote the
# watched place).
word rp-rep-end
    rip +
    let to in
        # (what is watched stays so; debug register 3: the end)
        7 0 rc-dr 3 to rc-dr
        7 64 g_rp_watchn @ if 1 g_rp_watchn @ watch-bits + + end way-writes? let m in m if 16 + m watch-bits 8 shl + end end rc-dr
        -1 g_rp_dr7! 0 g_rp_dr3!
        begin
            PT_SYSEMU 0 rc-resume rc-raw
            let s in
                get-regs
                s 255 band 127 != if break end
                s 8 shr 255 band
                let sig in
                    sig 5 == if g_rp_hits @ 6 rc-dr@ dr-hits bor g_rp_hits! 6 0 rc-dr end
                    rip to == if break end
                    sig SIGSTOP == if 0 g_rp_stop! end
                    sig sync-signal? sig 5 != and if break end
                end
            end
        again
        7 0 rc-dr 6 0 rc-dr
    end
end

#rp-run [* | time] -> [* | what]
# Runs until something happens that counts, or that many ns are over (0: no
# matter).
word rp-run
    let time in
        g_rp_l @ cur-kind W_STEPS == g_rp_w @ cur-kind W_STEPS == or if rp-step ret end
        0 g_rp_wrote! 0 g_rp_hits!
        g_rp_rt @ if rp-due? if rp-turn ret end end
        rp-place-at
        let p in
            p g_rp_dr3 @ != if 0 g_rp_dr3! -1 g_rp_dr7! p if 3 p rc-dr p g_rp_dr3! end end
            rp-dr7
            p rip == if R_FLAGS R_FLAGS reg FLAG_RF bor rc-reg! rc-regs! end
        end
        R_R8 reg g_rc_r8!
        time if rp-cpu g_rp_cpu0! end
        0 g_rp_emu!
        rip
        let from in
            begin
                PT_SYSEMU 0 rc-resume
                time rp-wait
                let s in
                    s 255 band 127 != if "it ended" rp-off-way ret end
                    get-regs
                    s 8 shr 255 band
                    let sig in
                        sig 0x85 == if
                            g_rp_l @ cur-kind W_ENTER == g_rp_w @ cur-kind W_ENTER == or if
                                rc-rewind W_ENTER 0 rp-note Rp.enter ret
                            end
                            R_R8 reg g_rc_r8!
                            rp-event dup Rp.gone == if ret end
                            g_rp_hits @ if rp-written end
                            0 rp-arrive ret
                        end
                        sig 5 == if
                            6 rc-dr@
                            let d6 in
                                d6 15 band if 6 0 rc-dr end
                                d6 dr-hits dup g_rp_hits! if
                                    at-rep? dup if rp-rep-end else drop end
                                    rp-written rp-came 0 rp-arrive Rp.write ret
                                end
                                d6 14 band d6 1 band g_rp_watchx @ and or if rp-came 0 rp-arrive Rp.at ret end
                            end
                            rip 1 - bp-at 0 >= if Rp.bp ret end
                            W_FAULT 0 rp-note sig g_rp_sig! Rp.fault ret
                        end
                        sig SIGSTOP == if
                            0 g_rp_stop!
                            # (at an address that counts, not yet seen there: the flag tells)
                            R_FLAGS reg FLAG_RF band not if rp-came 0 rp-arrive end
                            look-stopped? if Rp.gone ret end
                            time g_ctl_stop @ or if Rp.slice ret end
                        elif sig 11 == at-tsc? 0 != and if at-tsc? rp-tsc 0 rp-arrive ret
                        elif sig sync-signal? if W_FAULT 0 rp-note sig g_rp_sig! Rp.fault ret end
                    end
                end
            again
        end
    end
end

#rp-from [* | ck] -> [*]
# g_pid is a new process at the copy.
word rp-from
    let c:Ck in
        c.pid@ rc-pid! get-regs
        rc-fork rc-pid!
        g_cpu_was @ if g_pid @ 128 g_cpu_one @ syscall.sched_setaffinity drop end
        c.ev@ g_rp_ev! 0 g_rp_watchn! 0 g_rp_watchx! 0 g_rp_stop! 0 g_rc_halt! 0 g_rp_emu! 0 g_rp_rep! 0 g_rp_dr1! 0 g_rp_dr2! 0 g_rp_dr2n! 0 g_rp_dr3! -1 g_rp_dr7! 0 g_sig!
        c.link@ g_rp_link! c.came@ g_rp_came! c.thrs@ c.cur@ rp-rt-set
        g_rp_w @ let w:Cursor in 0 w.ways! end
        c.link@ ck-after
        let n:Ck in n if n.ways@ else g_rc_lways @ end end g_rp_l @
        let w l:Cursor in
            c.link@ c == if l w cur-set else w l.ways! c.li@ l.i! c.lrem@ l.rem! end
        end
    end
end

#rp-copy [*] -> [* | ck]
# A copy of the process in the past where it is.
word rp-copy
    rc-fork ck-new
    0 g_rp_emu!
    let c:Ck in
        g_rp_ev @ c.ev! g_rp_came @ c.came! g_rp_link @ c.link! g_rp_rt @ rts-clone c.thrs! g_rp_cur @ c.cur!
        g_rp_l @ let l:Cursor in l.i@ c.li! l.rem@ c.lrem! end
        g_rp_w @ let l:Cursor in l.i@ c.wi! l.rem@ c.wrem! end
        c
    end
end

#rp-end [*] -> [*]
# The process is no longer needed.
word rp-end g_pid @ rc-kill end

#rp-walk [* | ways] -> [* | ok]
# The process made to go all the way.
word rp-walk
    g_rp_w @ swap cur-set
    begin
        g_rp_w @ cur-done? if 1 ret end
        0 rp-run
        dup Rp.gone == if drop 0 ret end
        Rp.fault == g_rp_w @ cur-done? not and if "a fault" rp-off-way drop 0 ret end
    again
end

# ---------------------------------------------------------------------------
#  The window: the instructions before a place
# ---------------------------------------------------------------------------

# Single steps are slow (some 50,000 a second), so few are made.  First the
# process runs to the place with copies made of it on the way, by time, and
# again from the last one with less time between them, until the last is some
# thousand instructions before the place (rv-near).  From there it goes from
# branch to branch, the copies counted by them (rv-chain).  The steps are then
# made from the last of those (rv-steps-of), and from the ones before when they
# are asked for: from each one up to where the next one was made.

const RV_GAP 1000               # the shortest time between two copies
const RV_BRANCHES 100           # the branches between two

#rv-forget [*] -> [*]
word rv-forget
    g_rv_cks @ da_len 1 - for i in g_rv_cks @ i 1 + da_get ck-free end
    g_rv_cks @ da_clear g_rv_cks! g_rv_offs @ da_clear g_rv_offs! 0 g_rv_ck!
    0 rv-unchain
    g_rv_ways @ da_clear g_rv_ways!
end

#rv-unchain [* | keep] -> [*]
# The chain's copies but the last so many are given up.
word rv-unchain
    let keep in
        while g_rv_chain @ da_len 3 / keep > do
            g_rv_chain @ 0 da_remove ck-free 0 da_remove drop 0 da_remove 2drop
        end
    end
end

#rv-start [*, ck | first] -> [*]
# g_pid is a new process at the copy of the window (first: the one the place is
# counted from), on its way to the place.
word rv-start
    let c:Ck first in
        c rp-from
        g_rp_w @
        let w:Cursor in
            first if w g_rv_ways @ cur-set else g_rv_ways @ w.ways! c.wi@ w.i! c.wrem@ w.rem! end
        end
    end
end

#rv-first? [* | ck] -> [* | flag]
word rv-first? g_rv_ck @ == end

#rv-lost? [* | what] -> [* | flag]
# The process does not come to the place.
word rv-lost? let w in w Rp.gone == w Rp.fault == g_rp_w @ cur-done? not and or look-stopped? or end end

#rv-add [*, i | offset] -> [*]
# A copy of the process where it is, the i-th of the window, that long after
# the first.
word rv-add
    let i off in
        g_rv_cks @ i rp-copy da_insert g_rv_cks!
        g_rv_offs @ i off da_insert g_rv_offs!
    end
end

#rv-drop [* | i] -> [*]
word rv-drop let i in g_rv_cks @ i da_remove ck-free drop g_rv_offs @ i da_remove 2drop end end

#rv-pass [*, i, gap, most | copies] -> [* | offset]
# From copy i on, a copy each gap ns, until the place or the time most (0:
# none) is there: how long after the first one that is, or -1.  More than so
# many copies: every other one goes, and the gap is twice as long.
word rv-pass
    let i gap most copies in
        g_rv_cks @ i da_get dup rv-first? rv-start
        g_rv_offs @ i da_get 0 i 1 + rp-cpu
        let off used at t in
            begin
                g_rp_w @ cur-done? if break end
                gap used - rp-run rv-lost? if rp-end -1 ret end
                g_rp_w @ cur-done? if break end
                rp-cpu t - used!
                used gap >= if
                    off used + off! 0 used!
                    most if off most >= if break end end
                    # (it may not have started at all)
                    g_rv_regs @ g_regs @ 216 memeq not if
                        at off rv-add at 1 + at!
                        g_rv_regs @ g_regs @ 216 memcpy 2drop
                    end
                    at i - copies > if
                        copies 2 / for k in i 1 + k + rv-drop at 1 - at! end
                        gap 2 * gap!
                    end
                    rp-cpu t!
                end
            again
            off rp-cpu t - +
            rp-end
        end
    end
end

#times-at [*, x | most] -> [* | n]
# How often the process comes to x until the way's end (-1: more often than most, or lost).
word times-at
    let x most in
        1 g_rp_watchx! x g_rp_watch! 1 g_rp_watchn! -1 g_rp_dr7!
        0
        let n in
            begin
                g_rp_w @ cur-done? if n ret end
                0 rp-run rv-lost? if -1 ret end
                g_rp_wrote @ if n 1 + n! end
                n most > if -1 ret end
            again
        end
    end
end

const NARROW 40000              # so many times at an address are counted
const NEAR_TIMES 100            # so many before the end is near

#rv-last [*] -> [*]
# g_pid is a new process at the window's last copy.
word rv-last g_rv_cks @ g_rv_cks @ da_len 1 - da_get dup rv-first? rv-start end

#rv-put [*] -> [*]
# A copy of the process, the window's last.
word rv-put g_rv_cks @ da_len g_rv_offs @ over 1 - da_get 1 + rv-add end

#rv-narrow [*] -> [* | ok]
# Times are not exact, so near the place it is counted: how often the process comes
# again to the address where the last copy is (in a loop, most often) says where the last
# rounds of that loop are.
word rv-narrow
    30 for
        rv-last
        rip
        let x in
            x NARROW times-at
            let n in
                g_rc_away @ if rp-end 0 ret end
                n 0 < if
                    # (more often: some of them)
                    rv-put rp-end
                elif n NEAR_TIMES 2 * > if
                    rp-end rv-last
                    x n NEAR_TIMES - run-times not if rp-end 0 ret end
                    rv-put rp-end
                else
                    # (no loop, or its end: some way on)
                    rp-end rv-last
                    2000 for
                        rp-block rv-lost? if rp-end 0 ret end
                        g_rp_w @ cur-done? if break end
                    end
                    g_rp_w @ cur-done? if rp-end 1 ret end
                    rv-put rp-end
                end
            end
        end
    end
    1
end

#run-times [*, x | n] -> [* | ok]
# The process on until it came to x n times.
word run-times
    let x n in
        1 g_rp_watchx! x g_rp_watch! 1 g_rp_watchn! -1 g_rp_dr7!
        while n 0 > do
            g_rp_w @ cur-done? if 0 ret end
            0 rp-run rv-lost? if 0 ret end
            g_rp_wrote @ if n 1 - n! end
        end
        1
    end
end

#rv-near [*] -> [* | ok]
# Copies on the way to the place, each pass from the last one with smaller
# times between them, until it is near.
word rv-near
    20000000
    let gap in
        0
        let idle in
        30 for
            g_rv_cks @ da_len
            let n in
                n 1 - gap 0 12 rv-pass
                let off in
                    off 0 < if 0 ret end
                    g_rv_cks @ da_len n ==
                    let none in
                        none if idle 1 + idle! else 0 idle! end
                        idle 2 > gap 4000 < and if break end
                        # (what is left is less than it seems: the first writes after a copy take long)
                        off g_rv_offs @ g_rv_offs @ da_len 1 - da_get - 12 / none if gap 4 / min end RV_GAP max gap!
                    end
                end
            end
        end
    end end
    rv-narrow
end

#rv-chain-add [*, chain, ck | branches] -> [* | chain]
word rv-chain-add let c k n in c k da_push n da_push -1 da_push end end

#rv-chain [* | i] -> [*, chain | branches]
# Copies from copy i of the window to the place, counted by the branches (the
# first is at 0); how many there are to the place, or -1.
word rv-chain
    g_rv_cks @ swap da_get
    let c in
        c c rv-first? rv-start
        8 da_new rp-copy 0 rv-chain-add 0 0 RV_BRANCHES
        let ch n last each in
            begin
                g_rp_w @ cur-done? if break end
                rp-block rv-lost? if rp-end ch -1 ret end
                g_rp_taken @ if
                    n 1 + n!
                    n last - each >= g_rp_w @ cur-done? not and if
                        ch rp-copy n rv-chain-add ch! n last!
                        # (too many: every other one goes)
                        ch da_len 3 / 64 > if
                            32 for k in
                                ch 3 k 3 * + da_remove ck-free 3 k 3 * + da_remove drop 3 k 3 * + da_remove drop ch!
                            end
                            each 2 * each!
                        end
                    end
                end
            again
            rp-end ch n
        end
    end
end

#rp-who [*] -> [* | who]
# The thread that runs, for g_rv_who.
word rp-who g_rp_ev @ 16 shl g_rp_rt @ if g_rp_cur @ bor else 1 bor end end

#rv-steps-of [* | i] -> [* | ok]
# The steps from copy i of the chain to the next one, or to the place.
word rv-steps-of
    let i in
        g_rv_chain @ da_len 3 / 1 - i == g_rv_new @ da_clear g_rv_new! 0
        let last n in
            last if -1 else g_rv_chain @ i 3 * 4 + da_get g_rv_chain @ i 3 * 1 + da_get - end
            let most in
                g_rv_chain @ i 3 * da_get 0 rv-start
                begin
                    last if g_rp_w @ cur-done? else n most >= end if break end
                    g_rv_new @ rip da_push rsp da_push rp-who da_push g_rv_new!
                    rp-step
                    let w in
                        w rv-lost? if rp-end 0 ret end
                        # (a fault is no step, nor is what comes at a system call not made)
                        w Rp.fault == w Rp.enter == or if g_rv_new @ da_pop drop da_pop drop da_pop drop g_rv_new! end
                    end
                    g_rp_taken @ if n 1 + n! end
                again
            end
            last if g_rv_rip @ rip da_push g_rv_rip! g_rv_rsp @ rsp da_push g_rv_rsp! g_rv_who @ rp-who da_push g_rv_who! end
            rp-end
            g_rv_new @ da_len 3 /
            let k in
                k for j in
                    g_rv_rip @ g_rv_new @ k 1 - j - 3 * da_get da_push g_rv_rip!
                    g_rv_rsp @ g_rv_new @ k 1 - j - 3 * 1 + da_get da_push g_rv_rsp!
                    g_rv_who @ g_rv_new @ k 1 - j - 3 * 2 + da_get da_push g_rv_who!
                end
            end
            g_rv_chain @ rv-steps i 3 * 2 + swap da_set_at
            i g_rv_i!
            1
        end
    end
end

#rv-reach [*] -> [* | ok]
# The copies, and the steps from the last one to the place.
word rv-reach
    rv-near not if 0 ret end
    g_rv_cks @ da_len 1 - dup g_rv_from! rv-chain
    let ch n in
        ch g_rv_chain @ da_free g_rv_chain!
        n 0 < if 0 ret end
        n g_rv_all!
        g_rv_rip @ da_clear g_rv_rip! g_rv_rsp @ da_clear g_rv_rsp! g_rv_who @ da_clear g_rv_who!
        g_rv_chain @ da_len 3 / 1 - rv-steps-of
    end
end

#rv-steps [*] -> [* | n]
# How many steps before the place are known.
word rv-steps g_rv_rip @ da_len 1 - end

#rv-more [*] -> [* | ok]
# More of them (0: there are none).
word rv-more
    rv-steps 0 1
    let had tried far in
        begin
            g_rv_i @ 0 > if g_rv_i @ 1 - rv-steps-of ret end
            g_rv_from @
            let i in
                i 0 == if 0 ret end
                # (further back each time: copies may be close to each other)
                i far - 0 max far 2 * far!
                let at in
                    g_rv_offs @ at da_get g_rv_offs @ i da_get
                    let from to in
                        # (far before: copies between them first)
                        tried not to from - 6000 > and if
                            1 tried!
                            g_rv_cks @ da_len
                            let n in
                                at to from - 12 / RV_GAP max to 24 rv-pass 0 < if 0 ret end
                                g_rv_cks @ da_len n - let more in at more + at! g_rv_from @ more + g_rv_from! end
                            end
                        end
                    end
                    at rv-chain
                    let ch n in
                        n 0 < if ch chain-free 0 ret end
                        n rv-branches -
                        let before in
                            before 0 < if
                                # (it was not before it)
                                ch chain-free
                                at 0 > if at rv-drop g_rv_from @ 1 - g_rv_from! else 0 ret end
                            else
                                at g_rv_from!
                                ch before rv-join not if 0 ret end
                                # (the same place, or some steps after it without a branch between)
                                rv-steps had > if 1 ret end
                            end
                        end
                    end
                end
            end
        again
    end
end

#chain-free [* | chain] -> [*]
word chain-free let c in c da_len 3 / for i in c i 3 * da_get ck-free end c da_free end end

global g_rv_all                 # the branches from the chain's first copy to the place

#rv-branches [*] -> [* | n]
word rv-branches g_rv_all @ end

#rv-join [*, chain, branches:int] -> [* | ok]
# A chain from further back put before the one there is, whose first copy is
# that many branches after its first.
word rv-join
    let ch before in
        g_rv_chain @
        let old in
            old da_len 3 / 1 > if
                # (the old one's first is not at a branch: its steps are made again)
                old 4 da_get before +
                let to in
                    old 5 da_get 1 +
                    let keep in g_rv_rip @ keep ! g_rv_rsp @ keep ! g_rv_who @ keep ! end
                    # what is before the old one's second copy
                    8 da_new
                    let all in
                        ch da_len 3 / for k in
                            ch k 3 * da_get ch k 3 * 1 + da_get
                            let c n in
                                n to < if all c n rv-chain-add all! else c ck-free end
                            end
                        end
                        all da_len 3 /
                        let first in
                            old da_len 3 / 1 - for k in
                                all old k 1 + 3 * da_get da_push old k 1 + 3 * 1 + da_get before + da_push old k 1 + 3 * 2 + da_get da_push all!
                            end
                            old 0 da_get ck-free old da_free ch da_free
                            all g_rv_chain!
                            g_rv_all @ before + g_rv_all!
                            first 1 - rv-steps-of
                        end
                    end
                end
            else
                old chain-free
                ch g_rv_chain! g_rv_all @ before + g_rv_all!
                g_rv_rip @ da_clear g_rv_rip! g_rv_rsp @ da_clear g_rv_rsp! g_rv_who @ da_clear g_rv_who!
                g_rv_chain @ da_len 3 / 1 - rv-steps-of
            end
        end
    end
end

#rv-make [*, ck | ways] -> [* | ok]
# The window before the place that way from the copy.
word rv-make
    let c w in
        c g_rv_ck @ == if w g_rv_ways @ ways-same? if 1 ret end end
        rv-forget
        c g_rv_ck! g_rv_cks @ c da_push g_rv_cks! g_rv_offs @ 0 da_push g_rv_offs!
        w da_len for i in g_rv_ways @ w i da_get da_push g_rv_ways! end
        rv-reach
        dup not if rv-forget end
    end
end

# ---------------------------------------------------------------------------
#  Places
# ---------------------------------------------------------------------------

# The place looked for: the copy, the way (a list of its own), and how many
# steps back from there
global g_it_ck
global g_it_ways
global g_it_back

#it-set [*, ck, ways | back] -> [*]
# The place is that (the way is copied).
word it-set
    let c w b in
        w da_clone g_it_ways @ ways-free g_it_ways! c g_it_ck! b g_it_back!
    end
end

#it-now [*] -> [*]
# ... where the user is.
word it-now
    g_rc_past @ if g_rc_nck @ g_rc_nways @ g_rc_nback @ else g_rc_lck @ g_rc_lways @ 0 end it-set
end

#it-at [*] -> [* | ok]
# The steps from it on are known (0: it cannot be reached again).
word it-at
    g_it_ck @ g_it_ways @ rv-make not if 0 ret end
    while rv-steps g_it_back @ < do rv-more not if 0 ret end end
    1
end

#it-rip [*] -> [* | rip]
word it-rip g_rv_rip @ g_it_back @ da_get end

#it-rsp [*] -> [* | rsp]
word it-rsp g_rv_rsp @ g_it_back @ da_get end

#it-start-near [*] -> [* | steps]
# g_pid is a process at the last copy of the window before the place; how many
# steps it is to there.
word it-start-near
    0
    let at in
        g_rv_chain @ da_len 3 / for i in
            g_rv_chain @ i 3 * 2 + da_get g_it_back @ >= if i at! end
        end
        g_rv_chain @ at 3 * da_get 0 rv-start
        g_rv_chain @ at 3 * 2 + da_get g_it_back @ -
    end
end

#it-origin [*] -> [* | ok]
# The place where the copy the place is counted from was made.
word it-origin
    g_it_ck @
    let c:Ck in
        c.from@ 0 == if 0 ret end
        c.from@ c.ways@ c.back@ it-set 1
    end
end

#it-prev [*] -> [*, rip, rsp | ok]
# One instruction back, of the same thread.
word it-prev
    g_rt @ not if it-before ret end
    it-at not if 0 0 0 ret end
    g_rv_who @ g_it_back @ da_get 0xffff band
    let num in
        begin
            it-before
            let a s ok in
                ok not if 0 0 0 ret end
                g_rv_who @ g_it_back @ da_get
                let who in
                    who 0xffff band num == if a s 1 ret end
                    # (others ran before it: to where it stood, over all they did)
                    who 16 shr num it-out not if 0 0 0 ret end
                    it-at not if 0 0 0 ret end
                    it-rip it-rsp 1 ret
                end
            end
        again
    end
end

#it-before [*] -> [*, rip, rsp | ok]
# One instruction back, of whichever thread ran.
word it-before
    begin
        it-at not if 0 0 0 ret end
        rv-steps g_it_back @ > if 1 else rv-more end if
            g_it_back @ 1 + g_it_back! it-rip it-rsp 1 ret
        end
        # (before a cut is the place that led to it: a step for itself)
        g_it_ck @ Ck.cut@
        let cut in
            it-origin not if 0 0 0 ret end
            cut if it-at if it-rip it-rsp 1 else 0 0 0 end ret end
        end
    again
end

#rc-enter [*] -> [*]
# From the present to the past.
word rc-enter
    g_rc_past @ if g_rc_saved @ rc-kill else g_rc_ssig @ g_rc_lsig! 1 g_rc_past! end
    0 g_rc_saved! g_rc_srt @ rts-free 0 g_rc_srt!
end

global g_rc_ssig

#look-start [*] -> [*]
# Processes are to be made to look for a place: the one looked at is kept.
word look-start
    wt-look-off
    cpu-one
    g_pid @ g_rc_saved! g_sig @ g_rc_ssig!
    g_rp_rt @ g_rc_srt! g_rp_cur @ g_rc_scur! 0 g_rp_rt!
    g_rp_ev @ g_rc_sev! g_rp_came @ g_rc_scame! g_rp_link @ g_rc_slink! g_rp_l @ let l:Cursor in l.i@ g_rc_si! l.rem@ g_rc_srem! end
end

#look-end [*] -> [*]
# ... the one looked at again, when the user is still there.
word look-end
    cpu-any
    g_rc_saved @ not if ret end
    g_rc_saved @ rc-pid! 0 g_rc_saved! get-regs g_rc_ssig @ g_sig!
    g_rp_rt @ rts-free g_rc_srt @ g_rp_rt! g_rc_scur @ g_rp_cur! 0 g_rc_srt!
    g_rc_past @ if
        g_rc_sev @ g_rp_ev! g_rc_scame @ g_rp_came! g_rc_slink @ g_rp_link! 1 g_rp_emu! 0 g_rp_dr1! 0 g_rp_dr2! 0 g_rp_dr2n! 0 g_rp_dr3! -1 g_rp_dr7! 0 g_rp_watchn! 0 g_rp_watchx! 0 g_rp_rep!
        g_rp_link @ ck-after let n:Ck in n if n.ways@ else g_rc_lways @ end end
        g_rp_l @ let w l:Cursor in w l.ways! g_rc_si @ l.i! g_rc_srem @ l.rem! end
        g_rp_w @ let l:Cursor in 0 l.ways! end
    end
end

#rc-present [*] -> [*]
# Back to the program itself.
word rc-present
    g_rc_past @ not if ret end
    0 g_ctl_stop! rp-end 0 g_rc_past! g_rc_live @ rc-pid! get-regs g_rc_lsig @ g_sig! frames-old 0 g_hide! rt-view
end

#it-go [*] -> [* | ok]
# The process looked at is one at the place.
word it-go
    g_it_back @ 0 > if it-at else 1 end
    let ok in
        ok not if 0 ret end
        rc-enter
        g_it_back @ 0 > if
            it-start-near
            for rp-step Rp.gone == if rc-lost 0 ret end end
        else
            g_it_ck @ rp-from
            g_it_ways @ rp-walk not if rc-lost 0 ret end
        end
        g_rp_w @ let w:Cursor in 0 w.ways! end
        g_it_ck @ g_rc_nck! g_it_ways @ da_clone g_rc_nways @ ways-free g_rc_nways! g_it_back @ g_rc_nback!
        frames-old rip inl-starts g_hide! rt-view
        1
    end
end

#rc-lost [*] -> [*]
# A process in the past that went another way: the present again.
word rc-lost g_rc_past @ if rc-present end end

#side-here [*] -> [*]
# A copy where the process in the past is: what comes is counted from it.
word side-here
    rp-copy
    let c:Ck in
        g_rc_nck @ c.from! g_rc_nways @ da_clone c.ways! g_rc_nback @ c.back!
        g_rc_sides @ c da_push g_rc_sides!
        c g_rc_nck! g_rc_nways @ da_clear g_rc_nways! 0 g_rc_nback!
        g_rc_sides @ da_len 24 > if
            g_rc_sides @ da_len for i in g_rc_sides @ i da_get c side-of? not if i side-drop ret end end
        end
    end
end

#side-of? [*, side:Ck | ck] -> [* | flag]
# The copy is counted from that one.
word side-of?
    let s c in
        while c do c s == if 1 ret end c Ck.from@ c! end
        0
    end
end

# ---------------------------------------------------------------------------
#  Going forward in the past
# ---------------------------------------------------------------------------

#rp-ended? [*] -> [* | flag]
# The process is where the next copy was made, or the program is.
word rp-ended? g_rp_l @ cur-done? end

#rp-next [*] -> [* | cut]
# ... on from that copy (the present: g_rc_past is 0 then).
word rp-next
    g_rp_link @ ck-after
    let n:Ck in
        n 0 == if rc-present present-say 0 ret end
        rp-end
        n rp-from
        n g_rc_nck! g_rc_nways @ da_clear g_rc_nways! 0 g_rc_nback!
        g_rc_seen @ da_clear g_rc_seen! 0 g_rc_seen0! 0 g_rc_prev!
        n.cut@
    end
end

#rp-present? [*] -> [* | flag]
# The process has come to the present: it is the program itself again.
word rp-present?
    rp-ended? if g_rp_link @ ck-after 0 == else 0 end dup if rc-present present-say end
end

#present-say [*] -> [*]
word present-say
    "present" reason
    "The present: " put g_sig @ if "the program received " put g_sig @ signal_name put " here" say
    else "from here on the program runs for real" say end
end

#rp-fault-why [*] -> [* | why]
# A fault of then.
word rp-fault-why
    W_FAULT 0 rec-way
    "Program received " put g_rp_sig @ signal_name put " (then)" say "signal" reason
    Stop.signal
end

#rc-past-step [*] -> [* | why]
# PT_SINGLESTEP in the past.
word rc-past-step
    # (over what made the cut: that is a step)
    rp-ended? if rp-next if rp-present? if Stop.present else Stop.trap end ret end end
    g_rc_past @ not if Stop.present ret end
    g_rp_ev @ g_rp_rt @ if g_rp_cur @ else 0 end
    let e num in
        rp-step
        let w in
            w Rp.gone == if rc-lost Stop.present ret end
            w Rp.fault == if rp-present? if Stop.present else rp-fault-why end ret end
            g_rp_ev @ e != if g_rp_ev @ rec-event else 1 rec-steps end
            rp-present? if Stop.present ret end
            # (another one's turn: when it is this one's again it does its step)
            g_rp_rt @ if g_rp_cur @ num != if num rp-until dup -1 != if ret end drop rp-present? if Stop.present else rc-past-step end ret end end
            Stop.trap
        end
    end
end

#rc-past-run [*] -> [* | why]
# PT_CONT in the past (the int3s are in).
word rc-past-run
    g_rc_nways @ da_clone let w0 in w0 rc-past-go w0 da_free end
end

#rc-past-go [* | ways] -> [* | why]
# It, with the ways of the place it starts from.
word rc-past-go
    g_rc_nck @ g_rc_nback @
    let w0 c0 b0 in
    begin
        rp-ended? if
            bps-remove rp-next drop bps-insert
            g_rc_past @ not if Stop.present ret end
            rp-ended? if continue end
        end
        # (at a breakpoint already)
        rip bp-at 0 >= if
            rip rec-at R_RIP rip 1 + reg!
            rp-present? if Stop.present else Stop.trap end ret
        end
        g_rp_ev @
        let e in
            0 rp-run
            let w in
                w Rp.gone == if bps-remove rc-lost bps-insert Stop.present ret end
                w Rp.slice == g_ctl_stop @ and if
                    0 g_ctl_stop! g_ctl_pause @ not if Stop.asked ret end
                    0 g_ctl_pause! g_ctl @ not if 1 g_rc_int! end
                    # (this place has no number that finds it again)
                    bps-remove look-start c0 w0 b0 it-set it-go drop
                    "(stopped: this is where it was)" say "pause" reason bps-insert
                    Stop.signal ret
                end
                w Rp.bp == if rip 1 - rec-at Stop.trap ret end
                g_rp_ev @ e != if g_rp_ev @ rec-event elif w Rp.step == if 1 rec-steps end
                w Rp.fault == if
                    rp-present? if Stop.present ret end
                    rp-fault-why ret
                end
                rt-came? if Stop.trap ret end
            end
        end
    again
    end
end

# ---------------------------------------------------------------------------
#  Going back
# ---------------------------------------------------------------------------

const HOT 20000                 # so many writes are counted (each takes some 15 us), and then not
const HOT_MOST 5000             # so many are few enough to find one by its number
const HOT_EACH 2000             # a copy after each so many
const HOT_STOPS 1000            # so many times at a breakpoint
global g_it_all                 # all are

#writes-to [*, address | n] -> [*, hits, value | ok]
# How often the place looked for's way, from its copy, writes the n bytes, and
# what is there at its end (ok 2: very often, not counted).
word writes-to
    let a n in
        g_it_ck @ rp-from
        a g_rp_watch! n g_rp_watchn! 0 g_rp_wrote!
        g_rp_w @ g_it_ways @ cur-set
        0
        let hits in
            begin
                g_rp_w @ cur-done? if break end
                0 rp-run
                let w in
                    w Rp.gone == w Rp.fault == g_rp_w @ cur-done? not and or if rp-end 0 0 0 ret end
                end
                g_rp_wrote @ if hits 1 + hits! end
                g_it_all @ not hits HOT > and if rp-end 0 0 2 ret end
            again
            a n mem-load drop rp-end
            hits swap 1
        end
    end
end

#writes-after [*, address | n] -> [*, hits | ok]
# ... how many of them are after the place (it is some steps before the way's
# end).
word writes-after
    let a n in
        g_it_back @ 0 == if 0 1 ret end
        it-at not if 0 0 ret end
        it-start-near
        let before in
            a g_rp_watch! n g_rp_watchn! -1 g_rp_dr7!
            0
            let hits in
                before g_it_back @ + for k in
                    rp-step Rp.gone == if rp-end 0 0 ret end
                    g_rp_wrote @ k before >= and if hits 1 + hits! end
                end
                rp-end
                hits 1
            end
        end
    end
end

#cell-of [*, ck, address | n] -> [* | x]
# What is there in the copy.
word cell-of
    let c a n in
        g_pid @ let p in c Ck.pid@ rc-pid! a n mem-load drop p rc-pid! end
    end
end

#write-start [*] -> [* | ok]
# The place looked for, just after a write, goes back to before the instruction
# (a string instruction: before its first step).
word write-start
    it-prev not if 2drop 0 ret end
    drop
    let at in
        begin
            g_it_ck @ g_it_ways @ da_clone g_it_back @
            let c w b in
                it-prev nip swap at == and not if c w b it-set w da_free 1 ret end
                w da_free
            end
        again
    end
end

#end-value [*, address | n] -> [* | x]
# What is there where the way of the place looked for ends.
word end-value
    let a n in
        it-at not if 0 ret end
        g_rv_cks @ g_rv_cks @ da_len 1 - da_get dup rv-first? rv-start
        begin g_rp_w @ cur-done? if break end 0 rp-run rv-lost? if rp-end 0 ret end again
        a n mem-load drop rp-end
    end
end

# A place that is written, or a breakpoint come to, a million times is not
# counted from the copy on.  The last one is looked for from the end of the way: from
# the window's copies, the last one first, more of them made where there are
# too many between two.  The place found is then counted from what comes after it
# and is rare: a system call, an address the program was not at before, or the end of
# the way.

global g_hot_a                  # what is looked for: writes of the n bytes there (n 0:
global g_hot_n                  # breakpoints whose conditions hold)
global g_hot_ck                 # the copy whose way has very many of them
global g_hot_seen               # a byte for each of the program's code: it was run

#hot-watch [*] -> [*]
word hot-watch 0 g_rp_watchx! g_hot_a @ g_rp_watch! g_hot_n @ g_rp_watchn! -1 g_rp_dr7! end

#at-stop? [*] -> [* | flag]
# The process is at a breakpoint whose condition holds.
word at-stop? rip bp-num-at if g_hide @ let h in rip bp-hit 0 >= h g_hide! end else 0 end end

#step-off [*] -> [* | what]
# A step, all of a string instruction.
word step-off
    rip
    let from in
        begin rp-step dup rv-lost? rip from != or at-rep? 0 == or g_rp_w @ cur-done? or if ret end drop again
    end
end

#to-hit [*] -> [* | found]
# The process on to the next of what is looked for (0: the way's end, -1: lost).
word to-hit
    begin
        g_rp_w @ cur-done? if 0 ret end
        g_hot_n @ if
            0 rp-run rv-lost? if -1 ret end
            g_rp_wrote @ if 1 ret end
        else
            rip bp-at 0 >= if step-off
            else bps-insert 0 rp-run dup Rp.bp == if R_RIP rip 1 - reg! end bps-remove end
            rv-lost? if -1 ret end
            g_rp_w @ cur-done? if 0 ret end
            at-stop? if 1 ret end
        end
    again
end

#hits-from [*, i | most] -> [* | n]
# How many there are from copy i of the window to the way's end (at most so
# many; -1: lost).  most 0: all, and copies made on the way, of which the last two are
# put into the window after i.
word hits-from
    let i most in
        g_rv_cks @ i da_get dup rv-first? rv-start hot-watch
        0 0 0
        let n old new in
            begin
                to-hit
                let h in
                    h 0 < if rp-end old if old ck-free end new if new ck-free end -1 ret end
                    h 0 == if break end
                end
                n 1 + n!
                most if n most >= if break end
                elif n HOT_EACH % 0 == if
                    old if old ck-free end new old! rp-copy new!
                end
            again
            rp-end
            new if i 1 + new hot-put old if i 1 + old hot-put end end
            n
        end
    end
end

#hot-put [*, i | ck] -> [*]
word hot-put
    let i c in
        g_rv_cks @ i c da_insert g_rv_cks! g_rv_offs @ i g_rv_offs @ i 1 - da_get 1 + da_insert g_rv_offs!
        g_rv_from @ i >= if 1 g_rv_from+! end
    end
end

#hits-after [*] -> [* | n]
# How many are after the place looked for (it is some steps before the way's end).
word hits-after
    g_it_back @ 0 == if 0 ret end
    it-start-near
    let before in
        hot-watch 0
        let n in
            before g_it_back @ + for k in
                g_hot_n @ 0 == k before >= and if at-stop? if n 1 + n! end end
                rp-step Rp.gone == if rp-end -1 ret end
                g_hot_n @ g_rp_wrote @ and k before >= and if n 1 + n! end
            end
            rp-end n
        end
    end
end

#hot-near [* | after] -> [*, i | n]
# The last copy of the window with some between it and the place, and how many (i -1:
# not found); after: those not to count.
word hot-near
    0 g_rv_cks @ da_len 1 -
    let after tries i in
        begin
            i 0 < if -1 0 ret end
            i after HOT_MOST + 1 + hits-from after -
            let n in
                n after + 0 < if -1 0 ret end
                n 0 > n HOT_MOST <= and if i n ret end
                n 0 > if
                    # (too many: more copies between it and the next, by time, or
                    # else as they are counted)
                    g_rv_cks @ da_len
                    let len in
                        tries 8 < if
                            i 1 + len < if g_rv_offs @ i 1 + da_get g_rv_offs @ i da_get - RV_GAP max else 0 end
                            let time in
                                # (in vain: shorter, and then longer again, as it may have started late)
                                i time 12 / tries 3 band 2 * shr RV_GAP max time 24 rv-pass 0 < if -1 0 ret end
                            end
                        else i 0 hits-from 0 < if -1 0 ret end end
                        g_rv_cks @ da_len len -
                        let more in
                            more if 0 else tries 1 + end tries!
                            i more + 1 + i!
                        end
                    end
                end
            end
            i 1 - i!
        again
    end
end

#hot-mark [*] -> [*]
# The instruction the process is at was run.
word hot-mark rip g_text_lo @ - let o in o 0 >= o g_rc_text_n @ < and if g_hot_seen @ o + 1 u8! end end end

#hot-new? [*] -> [* | flag]
word hot-new? rip g_text_lo @ - let o in o 0 >= o g_rc_text_n @ < and if g_hot_seen @ o + u8@ 0 == else 0 end end end

#it-hot [*, address | n] -> [* | found]
# The place looked for goes back to the last one before it (after the instruction that writes); 0: it could not be done so.
word it-hot
    g_hot_n! g_hot_a!
    it-at not if -1 ret end
    g_rc_text @ not if 0 ret end
    hits-after
    let after in
        after 0 < if -1 ret end
        after hot-near
        let i n in
            i 0 < if g_rc_away @ if -1 else 0 end ret end
            g_rc_text_n @ alloc g_hot_seen!
            0
            # (a copy so near that its marks go past the place is of no use: one before it)
            5 for k in
                k i <= if
                    drop
                    g_hot_seen @ g_rc_text_n @ memzero
                    i 1 - k - 0 max hot-marks
                    0 4 for drop i n hot-place dup 2 != if break end end
                    dup 2 == if drop 0 end
                    dup if break end
                end
            end
            g_hot_seen @ g_rc_text_n @ free
        end
    end
end

#hot-marks [* | i] -> [*]
# What is run from copy i of the window, some of it.
word hot-marks
    g_rv_cks @ over da_get swap rv-first? rv-start -1 g_rp_dr7!
    3000 for
        g_rp_w @ cur-done? if break end
        hot-mark
        step-off rv-lost? if break end
    end
    rp-end
end

#hot-place [*, i | n] -> [* | found]
# The n-th from copy i of the window is the place (2: another try may do).
word hot-place
    let i n in
        g_rv_cks @ i da_get dup rv-first? rv-start hot-watch
        # what is run before it, some of it
        0
        let k in
            3000 for
                k n 1 - >= g_rp_w @ cur-done? or if break end
                hot-mark
                step-off rv-lost? if rp-end -1 ret end
                g_hot_n @ if g_rp_wrote @ else at-stop? end if k 1 + k! end
            end
            n k - for to-hit 1 != if rp-end 0 ret end end
        end
        g_hot_n @ 0 == if hot-mark end
        # on from it, to something rare
        0
        let steps in
            begin
                g_rp_w @ cur-done? if
                    # (the way's end)
                    rp-end g_it_ck @ g_it_ways @ da_clone let c w in c w steps it-set w da_free end 1 ret
                end
                steps 0 > hot-new? and if break end
                steps 20000 > if rp-end 0 ret end
                g_rp_ev @
                let ev in
                    rp-step rv-lost? if rp-end -1 ret end
                    steps 1 + steps!
                    g_rp_ev @ ev != if
                        4 da_new W_EVENT g_rp_ev @ 1 way-add
                        let w in g_it_ck @ w steps it-set w da_free end
                        rp-end 1 ret
                    end
                end
            again
            # an address not seen before: how often the way comes there, until here
            rip
            let x in
                x HOT times-at rp-end
                let late in
                    # (often: not that one)
                    g_hot_seen @ x g_text_lo @ - + 1 u8!
                    late 0 < if 2 ret end
                    g_it_ck @ 1 rv-start
                    x HOT times-at rp-end
                    let all in
                        all 0 < if 2 ret end
                        4 da_new W_AT x all late - way-add
                        let w in g_it_ck @ w steps it-set w da_free end
                        1
                    end
                end
            end
        end
    end
end

#it-write [*, address | n] -> [* | found]
# The place looked for goes back to the instruction that wrote the n bytes
# last before it.
word it-write
    0 g_it_gap!
    let a n in
        0 0
        let next known in
            begin
                g_it_ck @ g_hot_ck @ == g_hot_a @ a == and g_hot_n @ n == and if 0 0 2 else a n writes-to end
                dup 2 == if
                    drop 2drop
                    known if a n end-value dup next != if drop known 2 == g_it_gap! 1 ret end drop end
                    a n it-hot dup 0 < if drop 0 ret end
                    if g_it_ck @ g_hot_ck! write-start ret end
                    g_rc_away @ if 0 ret end
                    # (it cannot be done quickly)
                    1 g_it_all! a n writes-to 0 g_it_all!
                end
                not if 2drop 0 ret end
                let hits v in
                    # (a cut did it: the place before that)
                    known if v next != if known 2 == g_it_gap! 1 ret end end
                    a n writes-after not if drop 0 ret end
                    hits swap - hits!
                    hits 0 > if
                        4 da_new W_WRITE n 256 * + a hits way-add
                        let w in g_it_ck @ w 0 it-set w da_free end
                        write-start ret
                    end
                    g_it_ck @ Ck.cut@ known! known if g_it_ck @ a n cell-of next! end
                    it-origin not if 0 ret end
                end
            again
        end
    end
end

#it-stop [*] -> [* | found]
# The place looked for goes back to the last breakpoint before it whose
# condition holds.
word it-stop
    begin
        it-stops
        let list ok in
            ok 2 == if
                list da_free
                0 0 it-hot dup 0 < if drop 0 ret end
                if 1 ret end
                g_rc_away @ if 0 ret end
                1 g_it_all! it-stops 0 g_it_all! ok! list!
            end
            ok not if list da_free 0 ret end
            # (those after the place, when it is some steps before the way's end)
            0
            let late in
                g_it_back @ 0 > if
                    it-at not if list da_free 0 ret end
                    # (at the way's end itself nothing is counted)
                    g_it_back @ for k in g_rv_rip @ k 1 + da_get bp-num-at if late 1 + late! end end
                end
                list da_len 4 / 1 - g_it_total @ late -
                let k most in
                    while k 0 >= if list k 4 * da_get most > else 0 end do k 1 - k! end
                    k 0 >= if
                        list k 4 * 1 + da_get list k 4 * 2 + da_get list k 4 * 3 + da_get
                        let a c ev in
                            4 da_new ev 0 >= if W_EVENT ev 1 way-add end c if W_AT a c way-add end
                            let w in g_it_ck @ w 0 it-set w da_free end
                        end
                        list da_free 1 ret
                    end
                end
            end
            list da_free
        end
        g_it_ck @ Ck.cut@ 2 == if 1 g_it_gap! end
        it-origin not if 0 ret end
    again
end

global g_it_total               # how often the way came to a breakpoint

#bp-num-at [* | address] -> [* | flag]
# A numbered breakpoint is there.
word bp-num-at let a in bp-count for i in i bp-addr a == i bp-num 0 > and if 1 ret end end 0 end end

#it-stops [*] -> [*, list | ok]
# The breakpoints the way of the place looked for comes to, from its copy on,
# whose conditions hold: 4 cells each, the how manieth, the address, the how
# manieth time there, and the system call it is counted from (-1: the copy).  (The place itself is none of them.)
word it-stops
    16 da_new 16 da_new g_hide @
    let list seen hide in
        0 g_it_total!
        g_it_ck @ rp-from
        g_rp_w @ g_it_ways @ cur-set
        bps-insert
        # (where the copy was made: 0 times there since)
        1 -1
        let start ev in
            begin
                g_rp_w @ cur-done? if break end
                rip bp-num-at if
                    rip
                    let a in
                        start if 0 else
                            -1
                            let at in
                                seen da_len 2 / for i in seen i 2 * da_get a == if i 2 * at! end end
                                at 0 < if seen da_len at! seen a da_push 0 da_push seen! end
                                seen at 1 + da_get 1 + dup seen at 1 + rot da_set_at
                            end
                        end
                        let c in
                            g_it_total @ 1 + g_it_total!
                            g_it_all @ not g_it_total @ HOT_STOPS > and if bps-remove rp-end seen da_free hide g_hide! list 2 ret end
                            bps-remove
                            a bp-hit 0 >= if
                                list g_it_total @ da_push a da_push c da_push ev da_push list!
                                # (only the last ones count)
                                list da_len 4000000 > if
                                    list da_data list da_data 2000000 8 * + list da_len 2000000 - 8 * memmove
                                    list list da_len 2000000 - !
                                end
                            end
                            g_rp_ev @
                            let ev0 in
                                rp-step
                                g_rp_ev @ ev0 != if g_rp_ev @ ev! seen da_clear seen! end
                            end
                            let w in
                                w Rp.gone == w Rp.fault == g_rp_w @ cur-done? not and or if rp-end seen da_free hide g_hide! list 0 ret end
                            end
                            bps-insert
                        end
                    end
                else
                    rip bp-at 0 >= if bps-remove rp-step bps-insert else 0 rp-run end
                    let w in
                        w Rp.event == if g_rp_ev @ ev! seen da_clear seen! end
                        w Rp.bp == if R_RIP rip 1 - reg! end
                        w Rp.gone == w Rp.fault == g_rp_w @ cur-done? not and or if bps-remove rp-end seen da_free hide g_hide! list 0 ret end
                    end
                end
                0 start!
            again
        end
        bps-remove rp-end seen da_free hide g_hide!
        list 1
    end
end

#it-start [*] -> [*]
# The place looked for is where the recording starts.
word it-start 0 let w in 1 da_new w! g_rc_cks @ 0 da_get w 0 it-set w da_free end end

#it-line [*, rip, at | next] -> [*, file, line | hide]
# The line the code is at; next: without the macros the place `at` is not in.
word it-line
    let a at next in
        0
        let h in
            next if
                begin
                    a h inl-nth
                    let i in i 0 < if break end at i inl-in? if break end end
                    h 1 + h!
                again
            end
            a h frame-line h
        end
    end
end

#it-over [* | level] -> [*, rip, rsp | ok]
# it-prev, over the words called from the one whose native stack is at level.
word it-over
    let level in
        begin
            it-prev
            let a s ok in
                ok not if 0 0 0 ret end
                s level >= if a s 1 ret end
                # (the call is where the return address was written, when it is
                # not in the window)
                g_rv_rip @ da_len g_it_back @ - 1 - 0 <= if
                    level 8 - 8 it-write not if 0 0 0 ret end
                    it-at not if 0 0 0 ret end it-rip it-rsp
                    let a2 s2 in s2 level >= if a2 s2 1 ret end end
                end
            end
        again
    end
end

#it-line-back [* | next] -> [* | found]
# The place looked for goes back to the start of the line before (next:
# not into the words called and the macros).
word it-line-back
    let next in
        it-at not if 0 ret end
        it-rip it-rsp
        let at level in
            # back to where a line's code starts
            begin
                next if level it-over else it-prev end
                let a s ok in
                    ok not if 0 ret end
                    # (back in the caller: the words it calls are gone over too)
                    s level > if s level! end
                    a row-start? if a at next it-line drop nip else 0 end if
                        a s at next it-line-start 1 ret
                    end
                end
            again
        end
    end
end

#it-line-start [*, rip:int, rsp, at | next] -> [*]
# The place looked for, at the start of some of a line's code, goes back to
# the first of it.
word it-line-start
    let a s at next in
        a at next it-line drop g_it_ck @ g_it_ways @ da_clone g_it_back @
        let f l c w b in
            begin
                next if s it-over else it-prev end
                let a2 s2 ok in
                    ok s2 s == and a2 a < and not if break end
                    a2 at next it-line drop l == swap f == and not if break end
                    a2 a!
                    a row-start? if w da_free g_it_ck @ c! g_it_ways @ da_clone w! g_it_back @ b! end
                end
            again
            c w b it-set w da_free
        end
    end
end

# ---------------------------------------------------------------------------
#  Commands
# ---------------------------------------------------------------------------

#rc-any? [*] -> [* | flag]
# There is a recording (said when not).
word rc-any?
    g_rc @ if look-start 1 ret end
    "nothing is recorded: record starts it here, record at WORD where the program comes to WORD" say 0
end

global g_goto_hide              # the place of goto's g_hide (-1: the outermost)

#back-to [* | found] -> [*]
# The place looked for is where the user is now (not found: where the
# recording starts).
word back-to
    let found in
        g_rc_away @ if 0 g_rc_away! ret end
        found not if it-start end
        1 g_ran! "back" reason
        it-go not if ret end
        found not if "The start of the recording" say "start" reason end
        g_goto_hide @ 0 >= if g_goto_hide @ g_hide! end
        rip show-place
    end
end

#cmd-rstepi [*] -> [*]
word cmd-rstepi it-now it-prev let ok in 2drop ok end back-to end

#cmd-rstep [* | next] -> [*]
# (from a place with no line, as the program's end, there is no word to stay
# in: next would go back over all of main)
word cmd-rstep
    let next in
        g_lines @ not if "no line table (built without --debug): rstepi goes back an instruction" say ret end
        it-now next rip line-of nip 0 > and it-line-back back-to
    end
end

#it-caller [* | rsp] -> [* | found]
# The place looked for goes back to the call of the word it is in, whose
# native stack is at rsp (its cells are the same now).
word it-caller
    let p in
        while p g_base_rsp @ < do
            p peek
            let v in v g_text_lo @ >= v g_text_hi @ < and if p 8 it-write ret end end
            p 8 + p!
        end
    end
    0
end

#cmd-rfinish [*] -> [*]
# Back to where the word (or the macro) was called.
word cmd-rfinish
    it-now
    rip g_hide @ inl-nth
    let i in
        i 0 >= if
            rsp
            let level in
                begin
                    level it-over
                    let a s ok in ok not if 0 back-to ret end a i inl-in? not if 1 back-to ret end end
                again
            end
        end
    end
    rsp it-caller back-to
end

#cmd-rcontinue [*] -> [*]
word cmd-rcontinue
    0 g_it_gap!
    it-now it-stop
    let found in
        g_it_gap @ g_rc_away @ not and if "(over a calculation that cannot be gone back into: its breakpoints are not looked at)" say end
        g_rc_away @ found not or if found back-to ret end
        1 g_ran! it-go not if ret end
        report-bp rip show-place
    end
end

#cmd-last-write [*, addr | len] -> [*]
# Back to the instruction that wrote the value last.
word cmd-last-write
    trim
    dup 0 == if 2drop "last-write EXPR: a local, a global, p.x, an address" say ret end
    2dup eval-cell
    let a n x ok in
        ok not if g_why_not @ strbuf_str say ret end
        g_at @ g_atn @
        let at size in
            size 0 == if
                # (a number: an address)
                a n parse_int nip x 0x10000 >= and x at! 8 size!
                not if "'" put a n put "' has no place in the memory (a loop's index, or computed)" say ret end
            end
            # (a debug register watches 1, 2, 4 or 8 bytes at a multiple of that)
            size 8 > if 8 size! end
            size 3 == if 2 size! end size 4 > size 8 < and if 4 size! end
            at size % if 1 size! end
            it-now at size it-write g_it_gap @
            let found gap in
                g_rc_away @ if 0 g_rc_away! ret end
                found not if "not written since the recording started" say ret end
                1 g_ran! "written" reason
                it-go not if ret end
                # (a word without lines wrote it, a field's: where that is called)
                4 for
                    g_lines @ rip line-of nip 0 == and if it-now rsp it-caller if it-go not if ret end end end
                end
                a n put gap if " was written after this, in the calculation that cannot be gone back into" else " is written here" end say
                rip show-place
            end
        end
    end
end

#place-note [*] -> [*]
# The place shown gets a number.
word place-note
    g_rc @ not if ret end
    g_rc_past @ if g_rc_nck @ g_rc_nways @ g_rc_nback @ else g_rc_lck @ g_rc_lways @ 0 end
    let c w b in
        c not if ret end
        g_rc_places @ da_len
        let n in
            # (the same as one before: its number)
            n for i in
                g_rc_places @ i da_get
                let p:Place in
                    p.ck@ c == p.back@ b == and p.hide@ g_hide @ == and if p.ways@ w ways-same? if i 1 + g_rc_place! ret end end
                end
            end
            Place.size alloc
            let p:Place in
                c p.ck! w da_clone p.ways! b p.back! rip p.addr! g_hide @ p.hide!
                g_rc_places @ p da_push g_rc_places!
            end
            n 1 + g_rc_place!
        end
    end
end

global g_rc_int                 # Ctrl-C ended a search, or a run in the past
global g_rc_gapped              # how often rc-anew was made
global g_it_gap                 # it-write: it was written in a gap after the place found
global g_rc_marked              # past-mark was said already for the place that is to be shown
global g_rc_place               # the number of the place shown last

#past-mark [*] -> [*]
# "(past N) " before a place in the past.
word past-mark
    g_rc_marked @ if 0 g_rc_marked! ret end
    place-note
    g_rc_past @ if "(past " put g_rc_place @ say-int ") " put end
end

#cmd-history [*] -> [*]
# The places shown while recording, by number.
word cmd-history
    g_rc_places @ da_len for i in
        g_rc_places @ i da_get
        let p:Place in
            p.ck@ if
                i 1 + g_rc_place @ == if "=> " else "   " end put
                i 1 + say-int "  " put p.addr@ p.hide@ show-frame
            end
        end
    end
end

#cmd-goto [*, addr | len] -> [*]
# goto N, goto start, goto end.
word cmd-goto
    trim
    let a n in
        a n "start" streq if 0 back-to ret end
        a n "end" streq if
            look-end g_rc_past @ if rc-present 1 g_ran! present-say else "this is the end of the recording" say end
            rip inl-starts g_hide! rip show-place ret
        end
        a n parse_int not if drop "goto N (history lists the places), goto start, goto end" say ret end
        let k in
            k 1 < k g_rc_places @ da_len > or if 1 else g_rc_places @ k 1 - da_get Place.ck@ 0 == end if
                "no place " put k say-int " (history lists them)" say ret
            end
            g_rc_places @ k 1 - da_get
            # (in the macro or the inlined word it was shown in)
            let p:Place in p.ck@ p.ways@ p.back@ it-set p.hide@ g_goto_hide! 1 back-to -1 g_goto_hide! end
        end
    end
end

# ---------------------------------------------------------------------------
#  record
# ---------------------------------------------------------------------------

#rc-forget [*] -> [*]
# Everything kept is given up; the program is at the present.
word rc-forget
    rc-present 0 g_rc_gapped!
    rv-forget
    begin g_rc_sides @ da_len 0 == if break end g_rc_sides @ 0 da_remove ck-free drop again
    begin g_rc_cks @ da_len 0 == if break end g_rc_cks @ 0 da_remove ck-free drop again
    g_rc_places @ da_len for i in
        g_rc_places @ i da_get let p:Place in p.ways@ ways-free p Place.size free end
    end
    g_rc_places @ da_clear g_rc_places! 0 g_rc_place!
    g_rc_evs @ da_len EV_CELLS / for i in g_rc_evs @ i EV_CELLS * 3 + 1 + da_get let m in m if m strbuf_free end end end
    g_rc_evs @ da_clear g_rc_evs! 0 g_rc_ev0! 0 g_rc_bytes!
    0 g_rc_lck! g_rc_lways @ da_clear g_rc_lways! 0 g_rc_nck!
    g_rp_rt @ rts-free 0 g_rp_rt!
    g_rc_seen @ da_clear g_rc_seen! 0 g_rc_seen0! 0 g_rc_prev!
end

#rc-off [*] -> [*]
# The recording is given up; the program goes on as before.
word rc-off
    g_rc @ not if ret end
    rc-forget
    g_rt @ if g_pid @ if rt-over else rt-forget end
    elif g_pid @ if
        PR_SET_TSC PR_TSC_ENABLE rc-prctl
        PT_SETOPTIONS g_pid @ 0 PT_OPTIONS PT_O_EXITKILL bor pt drop
        # (a signal it has not got yet)
        g_sig @ 0 thr-at let sig t:Thr in sig t.sig! end
    end
    0 g_rc! 0 g_rc_over! 0 g_rc_live! 0 g_rt_viewed!
    g_said @ if g_tid @ g_said! end
end

#rc-kill-now [*] -> [*]
# The program itself is killed, when one in the past is looked at.
word rc-kill-now g_rc @ g_rc_past @ and if g_rc_live @ 9 kill ignore end end

#rc-on? [*] -> [* | flag]
# The program is recorded (or in the past).  A recording that ended is given
# up as the program goes on.
word rc-on?
    g_rc_over @ if g_rc_past @ not if rc-off end end
    g_rc @
end

#rc-step-insn [*] -> [* | why]
# step-insn, while recording.
word rc-step-insn wt-look-off rc-step-one g_pid @ if rt-view end end

#rc-step-one [*] -> [* | why]
word rc-step-one
    0 g_hide! frames-old 1 g_moves+!
    begin
        g_ctl @ if 1 g_steps+! g_steps @ 1023 band 0 == if ctl-look 0 g_ctl_stop! end end
        g_ctl_pause @ if 0 g_ctl_pause! 0 g_ctl_stop! "pause" reason Stop.signal ret end
        g_rc_past @ if rc-past-step else rc-live-step end
        dup Stop.asked != if ret end
        drop ctl-later
    again
end

#rc-go [*] -> [* | why]
# go, while recording.
word rc-go wt-look-off rc-go-on g_pid @ if rt-view end end

#rc-go-on [*] -> [* | why]
word rc-go-on
    rec-go
    begin
        0 g_hide! frames-old 1 g_moves+!
        g_ctl @ if ctl-later end
        g_ctl_pause @ if 0 g_ctl_pause! "pause" reason Stop.signal ret end
        # (off a breakpoint's address: its instruction run first, without the int3)
        rip bp-at 0 >= if rc-step-insn dup Stop.trap != if ret end drop end
        bps-insert
        g_rc_past @ if rc-past-run else rc-live-run end
        g_pid @ if bps-remove end
        dup Stop.asked == if drop continue end
        dup Stop.trap != if ret end
        rip 1 - bp-at
        let b in
            b 0 < if ret end
            R_RIP rip 1 - reg! b bp-hide g_hide!
        end
        rip stops-at? if frames-old ret end
        drop
    again
end

#rc-gone [*] -> [*]
# The program is gone (or is to go), and with it the recording.
word rc-gone
    g_rc @ not if ret end
    0 g_wt_look!
    g_rc_past @ if rp-end 0 g_rc_past! g_rc_live @ rc-pid! end
    g_rt @ if g_rt_lead @ else g_pid @ end let p in 0 rc-pid! rc-off p rc-pid! p g_said! end
end

#maps-of [*] -> [*, addr, len | ok]
# The process's /proc/PID/maps.
word maps-of g_pid @ "maps" proc-file end

#rc-look-maps [*] -> [* | ok]
# Finds a syscall instruction, and looks for memory shared with others; the
# clock's functions the kernel gives the program (vDSO) are made to do system
# calls.
word rc-look-maps
    maps-of not if 2drop "cannot read the program's maps" say 0 ret end
    let a n in
        a n lines
        let l in
            0 g_rc_sys!
            l strlist_len for i in
                l i strlist_get split_ws
                let f in
                    f strlist_len 2 >= if
                        f 0 strlist_get 45 split_char
                        let r in
                            "0x" r 0 strlist_get str_cat parse_int drop "0x" r 1 strlist_get str_cat parse_int drop
                            f 1 strlist_get
                            let lo hi pa pn in
                                pa 1 + u8@ 119 == pa 3 + u8@ 115 == and if
                                    "the program has memory it shares with others (what they write there cannot be known): it cannot be recorded" say
                                    r strlist_free f strlist_free l strlist_free a n str_free 0 ret
                                end
                                l i strlist_get "[vdso]" ends_with? if lo hi vdso-calls end
                                pa 2 + u8@ 120 == g_rc_sys @ 0 == and l i strlist_get "[" index_of 0 < and if lo hi sys-find end
                            end
                            r strlist_free
                        end
                    end
                    f strlist_free
                end
            end
            l strlist_free
        end
        a n str_free
    end
    g_rc_sys @ not if "no syscall instruction found in the program" say end
    g_rc_sys @ 0 !=
end

#sys-find [*, lo | hi] -> [*]
# g_rc_sys, when a syscall instruction is there.
word sys-find
    let lo hi in
        65536 alloc
        let b in
            begin
                lo hi >= if break end
                310 lo b hi lo - 65536 min rc-mem-move
                let n in
                    n 2 < if break end
                    n 1 - for i in
                        b i + u8@ 0x0f == b i + 1 + u8@ 5 == and if lo i + g_rc_sys! b 65536 free ret end
                    end
                    lo n + 1 - lo!
                    n 65536 < if break end
                end
            again
            b 65536 free
        end
    end
end

#vdso-calls [*, lo | hi] -> [*]
# The vDSO's functions written over: they read the clock without a system
# call.
word vdso-calls
    let lo hi in
        hi lo - 65536 min
        let size in
            size alloc
            let b in
                310 lo b size rc-mem-move size == if
                    # (its symbols: the dynamic section's DT_SYMTAB up to its DT_STRTAB)
                    b 32 + @ b 56 + u16@ 0 0
                    let ph pn syms strs in
                        pn for i in
                            b ph + i 56 * +
                            let h in
                                h u32@ 2 == if
                                    b h 8 + @ +
                                    let d in
                                        while d @ do
                                            d @ 6 == if d 8 + @ syms! end d @ 5 == if d 8 + @ strs! end
                                            d 16 + d!
                                        end
                                    end
                                end
                            end
                        end
                        syms 0 > strs syms > and strs size < and if
                            strs syms - 24 / for i in
                                b syms + i 24 * +
                                let y in
                                    b strs + y u32@ + dup strlen lo y 8 + @ + vdso-call
                                end
                            end
                        end
                    end
                end
                b size free
            end
        end
    end
end

#vdso-call [*, name, name_len | address] -> [*]
# One of them: mov eax, NR; syscall; ret.
word vdso-call
    let a n at in
        a n "__vdso_" starts_with? not if ret end
        a n "__vdso_getrandom" streq if
            # (the C library's own state asked for, r8 -1: there is none)
            at 0x3eb80874fff88349 poke at 8 + 0xc748c3050f000001 poke at 16 + 0x9090c3ffffffdac0 poke
            ret
        end
        "228 201 96 229 309" split_ws
        let l in
            "clock_gettime time gettimeofday clock_getres getcpu" a 7 + n 7 - word-index
            let k in
                k 0 >= if
                    l k strlist_get parse_int drop 8 shl 0xb8 bor 0xc3050f 40 shl bor at swap poke
                end
            end
            l strlist_free
        end
    end
end

#thread-count [*] -> [* | n]
word thread-count
    g_pid @ "status" proc-file not if 2drop 0 ret end
    let a n in
        a n "Threads:" index_of 8 +
        let k in
            while a k + u8@ 33 < do k 1 + k! end
            0 while a k + u8@ dup 48 >= swap 57 <= and do 10 * a k + u8@ 48 - + k 1 + k! end
            a n str_free
        end
    end
end

#rc-init [*] -> [*]
# The room for a recording (once).
word rc-init
    g_rc_cks @ if ret end
    16 da_new g_rc_cks! 8 da_new g_rc_sides! 1024 da_new g_rc_evs! 16 da_new g_rc_places!
    8 da_new g_rc_lways! 8 da_new g_rc_nways! 8 da_new g_rc_seen!
    16 da_new g_rv_cks! 16 da_new g_rv_offs! 8 da_new g_rv_ways! 4096 da_new g_rv_rip! 4096 da_new g_rv_rsp! 4096 da_new g_rv_who!
    4096 da_new g_rv_new! 8 da_new g_rv_chain!
    256 alloc g_rc_buf! 216 alloc g_rc_save! 216 alloc g_rv_regs! 128 alloc g_rc_info!
    Cursor.size alloc dup g_rp_l! let c:Cursor in 0 c.ways! 0 c.i! 0 c.rem! end
    Cursor.size alloc dup g_rp_w! let c:Cursor in 0 c.ways! 0 c.i! 0 c.rem! end
    g_rc_limit @ 0 == if 512 1048576 * g_rc_limit! end
    -1 g_goto_hide!
    GAP_START g_rc_gap!
    rc-class-init
    # (exact sleeps)
    29 1 0 0 0 syscall.prctl drop
end

#rc-start [*] -> [* | ok]
# Recording starts where the program is.
word rc-start
    rc-init
    g_attached @ if "a program attached to cannot be recorded: start it with l2db" say 0 ret end
    thread-count 1 > if "the program has more than one thread already: record it from before the second one starts" say 0 ret end
    R_RAX reg let r in r -512 <= r -516 >= and R_ORIG reg 0 >= and if rc-rewind end end
    rc-look-maps not if 0 ret end
    # (a program linked with --pie is somewhere else each time)
    g_rc_text @ g_rc_text_at @ g_text_lo @ != and if g_rc_syss @ da_free g_rc_text_n @ g_rc_text @ swap free 0 g_rc_text! end
    g_rc_text @ not if
        g_text_lo @ g_rc_text_at!
        g_text_hi @ g_text_lo @ -
        let n in
            n 8 + alloc g_rc_text! n 8 + g_rc_text_n!
            310 g_text_lo @ g_rc_text @ n rc-mem-move n != if g_rc_text @ n 8 + free 0 g_rc_text!
            else
                64 da_new
                n 1 - for i in g_rc_text @ i + u16@ 0x050f == if g_text_lo @ i + da_push end end
                g_rc_syss!
            end
        end
    end
    0 thr-at let t:Thr in 0 t.sig! -1 t.pend! end
    g_ctl @ not if signals-open end
    0 rc-options
    # (just after exec the kernel still sets rax to execve's result, 0: the first
    # call is a read, of no file)
    39 -1 0 0 rc-call drop
    PR_SET_TSC PR_TSC_SIGSEGV rc-prctl
    1 g_rc! g_said @ if 1 g_said! end 0 g_rc_past! g_pid @ g_rc_live! 0 g_rc_over! 0 g_rc_dropped! 0 g_rc_away! 0 g_rc_exit! 0 g_rc_look!
    0 g_rc_lowsaid! 0 g_rc_low!
    rt-order-start
    1 rc-copy
    ck-count 0 == if rc-off 0 ret end
    0 g_rc_over! 1
end

#rc-start-at? [*] -> [* | flag]
# go is at record at's place: the recording starts, and the program goes on.
word rc-start-at?
    0
    bp-count for i in i bp-addr rip == i bp-num -1 == and if drop 1 break end end
    dup if
        g_rc @ not if
            rc-start if "Recording from " put rip g_hide @ frame-name put "" say rec-go end
        end
    end
end

#record-bps-off [*] -> [* | were]
# The breakpoints a recording starts at (record at) deleted.
word record-bps-off
    0
    let were in
        begin
            bp-count 0
            let c found in
                c for i in i bp-num -1 == if i bp-remove 1 found! break end end
                found not if break end
                1 were!
            end
        again
        were
    end
end

#cmd-record [*, addr | len] -> [*]
word cmd-record
    trim
    let a n in
        a n "off" streq if
            record-bps-off g_rc @ or g_rc_run @ or if g_rc @ if rc-off end 0 g_rc_run! "the recording is given up" else "nothing is recorded" end say ret
        end
        a n "limit" starts_with? if
            a 5 + n 5 - trim parse_int not if drop "record limit MB (now " put g_rc_limit @ dup 0 == if drop 536870912 end 1048576 / say-int ")" say ret end
            16 max 1048576 * g_rc_limit! ret
        end
        a n "at " starts_with? if
            a 3 + n 3 - trim 2dup spec-places
            let sa sn in
                g_places @ da_len 0 == if "no code for " put sa sn say ret end
                record-bps-off drop
                g_places @ da_len 2 / for i in g_places @ i 2 * da_get -1 g_places @ i 2 * 1 + da_get bp-add end
                "Recording starts at " put g_places @ 0 da_get g_places @ 1 da_get show-frame
            end
            ret
        end
        n if
            a n "order " starts_with? if a 6 + n 6 - rt-order-set else 0 end
            not if "record, record at WORD | FILE:LINE, record order SEED[:HOW-MANY [show]], record limit MB, record off" say ret end
        elif g_rc @ not if 0 g_rt_order! 0 g_rt_tries! out-back end
        g_pid @ not if 1 g_rc_run! "Recording starts when the program does" say ret end
        g_rc @ if "it is recorded already" say ret end
        rc-start if "Recording from here" say place-note end
    end
end

global g_rc_run                 # 1: a recording starts with each run of the program

#rc-say-state [*] -> [*]
# info's line of the recording.
word rc-say-state
    g_rc @ not if ret end
    "recording: " put ev-count g_rc_ev0 @ - say-int " system calls, " put ck-count dup say-int 1 == if " copy, " else " copies, " end put
    g_pid @ let p in g_rc_live @ rc-pid! rc-held 1048576 / say-int p rc-pid! end
    " of " put g_rc_limit @ 1048576 / say-int " MB" put
    g_rt_order @ if ", order " put g_rt_seed @ say-int end
    g_rc_over @ if ", ended here" put end
    "" say
end
