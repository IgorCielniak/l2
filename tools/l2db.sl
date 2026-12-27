# l2db - a debugger for L2 programs (x86-64 Linux, through ptrace)
#
#   l2db PROGRAM [ARGS...]        (l2 db FILE.sl builds with --debug and runs it)
#   l2db --ct COMPILER FILE.sl    its compile-time code (l2 db --ct; l2db_ct.sl)
#   l2db --attach PID             a program that runs already: stopped where it is
#   l2db --core FILE [PROGRAM]    a program that crashed, from its core file (l2db_core.sl)
#   l2db --trace WORD... -- PROGRAM [ARGS]
#                                 every call of a word, without a stop (l2 trace; l2db_trace.sl)
#   l2db --dap [L2]               for an editor: the Debug Adapter Protocol on stdin and stdout
#                                 (l2 db --dap; l2db_dap.sl)
#
# Every thread stops when one does, and all go on together; step, next and
# finish follow one thread.  A program attached to goes on when l2db ends,
# as if it had never been stopped; processes a program makes are not
# debugged.
#
# Commands (each one's short form in brackets; an empty line repeats step,
# next, stepi, finish or continue, forward or back):
#   break WORD | FILE:LINE | LINE [b]   a breakpoint (LINE: in the file stopped in,
#                                       or the one main is in; a macro's name or line:
#                                       at each of its expansions); `if EXPR` after it: only
#                                       when that is not 0
#   delete [N] [d]                      remove breakpoint N, or all of them
#   info [i]                            the breakpoints
#   run [r]                             start the program (again)
#   continue [c]                        run to the next breakpoint
#   step [s]                            to the next source line, into words that have lines
#                                       and macros
#   next [n]                            to the next source line, over the words called and
#                                       the macros
#   finish [f]                          until the word returns, or the macro's code ends
#   stepi [si]                          one instruction
#   where [bt]                          the words being run, innermost first
#   stack [.s]                          the data stack (its top last, as the REPL shows it)
#   rstack [.r]                         the return stack
#   regs                                the registers
#   x ADDR [N]                          N cells (8 bytes) from ADDR
#   list [LINE] [l]                     the source around the line
#   until LINE [u]                      run to the line
#   locals [lo]                         the locals the code sees (with, let, for NAME)
#   print EXPR [p]                      a value (see "Expressions" below)
#   watch EXPR [w], unwatch [N] [uw]    print it at each stop
#   frame N [fr]                        the caller N of where: locals and print are its own
#   threads [th], thread N [t]          the threads, each with its place; another one looked at
#   record [rec]                        record from here on, to go back in it (l2db_record.sl);
#                                       before run: each run from its start; record at WORD |
#                                       FILE:LINE: from the first time it comes there;
#                                       record limit MB: how much memory it may take;
#                                       record order SEED: who goes on of several threads is
#                                       random, SEED:N: N seeds tried until one fails
#                                       (SEED:N show: with what each run writes);
#                                       record off: give it up
#   rstep [rs], rnext [rn]              back to the line before, into the words called or
#                                       over them
#   rstepi [rsi]                        one instruction back
#   rfinish [rf]                        back to where the word was called
#   rcontinue [rc]                      back to the last breakpoint, or the recording's start
#   last-write EXPR [lw]                back to where the local, the global, the field or the
#                                       memory at an address was written last
#   goto N | start | end [g]            to place N of history, the recording's start, the present
#   history [hist]                      the places shown since the recording started
#   attach PID [at]                     a program that runs already
#   core FILE [PROGRAM]                 a program that crashed, from its core file (l2db_core.sl)
#   gcore [FILE]                        write a core file of the program as it is
#   detach [de]                         leave the program running
#   kill [k]                            end the program
#   quit [q]                            end the program and l2db; one attached to is left running
#   help [h]
#
# Expressions (print, watch, a breakpoint's if) are L2's words, on a copy of
# the program's data stack: a local's name (a let's, a for's value; a with's
# needs its @ as in the source, but alone is its value too), p.x@ on one that
# has a struct's address, a global's name (its address; alone its value),
# numbers, 'c', "text", @ c@ u8@ ... f64@, + - * / %, == != < > <= >=,
# and or not band bor bxor shl shr, f+ f- f* f/ f< f>, dup drop swap over nip
# rot, streq.  `print n 3 > s "x" streq and`.  Nothing is written.
#
# l2db --control IN,OUT [PROGRAM [ARGS...]] is for an editor: the commands come
# on the descriptor IN, a line "ID COMMAND" each (ID a number), and each has
# an answer on OUT, a line of JSON (the program has the terminal, l2db writes
# nothing there):
#   {"id": ID, "text": what the command says,
#    "breakpoint": {"n","word","file","line"}   for break, when it found code
#    "state": {...}                             the program is stopped
#    "end": {"code": N} or {"signal": "SIGSEGV"}   it ended }
# A command that runs the program is answered when it stops; {"running": PID}
# comes when it starts.  state: reason (breakpoint, step, finish, until,
# signal, pause, attach, thread, exec, record, back, start, written, present;
# none when the command did not run it),
# breakpoint, signal, recording (true, while it is recorded: record is the
# reason when the recording ends there), past (the place's number: the program
# is looked at as it was then),
# frame (the one looked at), frames [{word, file, line}], stack and rstack
# {count, top: the first 64 cells from the top}, locals [{name, value}],
# thread (its number) and threads [{n, word, file, line}] when there are more,
# watches [{expr, value} or {expr, error}].  While the program runs, pause and
# kill act at once, break, delete, watch and unwatch as soon as it can be
# stopped for them (it goes on then); others are refused.  OUT's or IN's
# end ends l2db and the program (one attached to goes on).  detach's answer
# has "detached": true.
#
# In a window of lev (LEV_TERM set: its :db) each stop is shown in lev's
# file window too, by an OSC 51 request.
#
# Lines come from the program's DWARF line table (--debug); without it the
# breakpoints on words, stepi, the stacks and where still work.  The data
# stack is read from memory: --debug keeps no cell in a register between
# lines.  A macro's code is shown as a function of its name called where the
# macro is used (l2s describes it so: libs/elf.sl's elf_inlines).  Where
# such code starts, the program is both at the call and in the macro: g_hide
# says how many of the macros starting there are not entered yet.

import stdlib.sl
import gvars.sl
import str.sl
import float.sl
import json.sl
import poll.sl
import signalfd.sl
import strbuf.sl
import dyn_arr.sl
import rand.sl
import arr.sl
import fs.sl
import process.sl
import linedit.sl
import ../libs/elf.sl
import enum.sl
import l2db_ct.sl
import typetable.sl

const PT_PEEKDATA 2
const PT_POKEDATA 5
const PT_CONT 7
const PT_SINGLESTEP 9
const PT_GETREGS 12
const PT_SETREGS 13
const PT_DETACH 17
const PT_GETEVENTMSG 0x4201
const PT_SEIZE 0x4206
const PT_GETSIGMASK 0x420a
const PT_SETSIGMASK 0x420b
const PT_INTERRUPT 0x4207
const PT_LISTEN 0x4208
const PT_PEEKSIGINFO 0x4209
const PT_OPTIONS 30             # TRACEFORK, TRACEVFORK, TRACECLONE, TRACEEXEC
const PT_O_EXITKILL 0x100000

# The events of a stop (its status >> 16)
const PT_EV_FORK 1
const PT_EV_VFORK 2
const PT_EV_CLONE 3
const PT_EV_EXEC 4
const PT_EV_STOP 128            # PT_INTERRUPT's, a new thread's first, SIGSTOP's

const WAIT_ALL 0x40000000       # __WALL: threads too

# user_regs_struct's offsets
const R_R13 16
const R_R12 24
const R_RBP 32
const R_RBX 40
const R_RAX 80
const R_RCX 88
const R_RDX 96
const R_RSI 104
const R_RDI 112
const R_ORIG 120                # the system call's number
const R_RIP 128
const R_RSP 152
const R_GS 176

# Why the program stopped
enum Stop
    ended       # it exited or a signal ended it (g_pid is 0)
    trap        # a breakpoint or a step
    signal      # another signal (g_sig, given to it when it goes on), or
                # --control's pause
    asked       # --control has commands that came while it ran
    quiet       # a signal that is only passed on
    present     # going forward in the past came to the present
    other       # another thread stopped while the one looked at did a step
end

global g_prog                   # the program and its arguments (a cmd)
global g_elf
global g_lines                  # its line table, or 0
global g_inl                    # the macros' expansions (elf_inlines)
global g_hide                   # how many of those the program is in are not shown (see the top)
global g_syms                   # its code symbols' indexes, by address (a dyn_arr)
global g_names                  # their names (a strlist, a word's as written)
global g_text_lo                # its code's addresses
global g_text_hi
global g_dtop                   # dstack_top, rstack_top
global g_rtop
global g_main_dtop              # the main thread's (g_dtop, g_rtop, g_base_rsp: of the one looked at)
global g_main_rtop
global g_main_rsp
global g_bias                   # how far the program is from where its file says (--pie)
global g_pid                    # the program, or 0
global g_tid                    # the thread looked at (stopped, but while a word waits)
global g_thrs                   # its threads (a dyn_arr of Thr), and the last one's number
global g_thr_n
global g_said                   # the thread last said to be looked at
global g_attached               # it was running before l2db (attach): it goes on after it
global g_left                   # the command left the program running (detach)
global g_sigs                   # room for a thread's signals
global g_kids                   # processes it made, stopped at their start (a dyn_arr)
global g_int3                   # the thread stopped at a breakpoint's int3
global g_free                   # the others run while a thread does a step (a system call)
global g_quick                  # the step is an instruction that does not wait
global g_resumed                # how it was made to go on last (PT_CONT, PT_SINGLESTEP; 0: not yet)
global g_sig                    # the signal it gets when it goes on
global g_regs                   # its registers at the stop, and room for another thread's
global g_regs2
global g_cell                   # PEEKDATA's cell
global g_base_rsp               # the native stack at its start
# The breakpoints: 4 cells each, the address, the number (0: a temporary
# one; a line of a macro has several of one number), the byte under the int3
# (-1: not in) and what g_hide is there.
global g_bps
global g_bpn                    # the last breakpoint's number
global g_files                  # each source file's lines (a dyn_arr of strlists, 0 until read)
global g_cur_file               # where list shows (a file of the line table, from 1)
global g_cur_line
global g_cwd                    # the working directory, and its length
global g_cwdn
global g_lev                    # run in a lev window (LEV_TERM): the stops shown in its file window
global g_conds                  # the breakpoints' conditions: 3 cells each, the breakpoint's number and
                                # the expression (address, length)
global g_frames                 # the frames where the program stopped: 4 cells each, the address, what
                                # g_hide is there, rbp and r13 (empty: not looked for yet)
global g_frame                  # the one looked at (0: the innermost)
global g_watches                # the expressions shown at each stop (a strlist)
global g_shown                  # a place was shown since the last command
# --control: commands on a descriptor, a line of JSON for each on another
global g_ctl                    # it is on
global g_in                     # the descriptors
global g_out
global g_text                   # what the command said (a strbuf)
global g_inbuf                  # the input read and not yet used (a strbuf)
global g_later                  # the commands that wait for the program to stop (a strlist)
global g_poll                   # a poller of the input and the signals' descriptors, and room for its events
global g_events
global g_sigfd                  # SIGCHLD's, and with attach SIGINT's
global g_intfd
global g_steps                  # instructions stepped (the input is looked at now and then)
global g_moves                  # another number each time the program went on
global g_ctl_stop               # the program was asked to stop,
global g_ctl_asks               # how often it was,
global g_ctl_pause              # to stop it (not only for the commands that wait)
global g_ran                    # the command ran the program
global g_why                    # why it stopped (address, length)
global g_whyn
global g_hit                    # the breakpoint it stopped at (0: none)
global g_new_bp                 # the breakpoint the command made (0: none)
global g_end_code               # how the program ended: its exit code, or the signal (0: none)
global g_end_sig

# ---------------------------------------------------------------------------
#  Output
# ---------------------------------------------------------------------------

#put [*, addr | len] -> [*]
# Text said: written, or with --control kept for the reply (g_text; l2 trace
# keeps it too, for when it cannot start).
word put g_hidden @ if out-show end g_ctl @ g_tr @ or if g_text @ rot rot strbuf_append g_text! else write_buf end end

# What a program writes while many orders are tried goes to a file in memory (fd 1
# and 2 are that): it is shown only of a run that did not end well, before the
# first word about it.
global g_hidden                    # that file (0: the program writes where l2db does)
global g_hidden_at                 # so many bytes of it were shown

#out-hide [*] -> [*]
word out-hide
    0 g_hidden_at!
    g_hidden @ if g_hidden @ 0 syscall.ftruncate drop ret end
    "l2db-output" drop 1 syscall.memfd_create
    let fd in
        fd 0 < if ret end
        # (F_SETFL, O_APPEND: all who write go on after one another)
        fd 4 1024 syscall.fcntl drop
        fd g_hidden!
    end
end

#out-show [*] -> [*]
# What the program wrote since the last time.
word out-show
    4096 alloc 10
    let b last in
        begin
            g_hidden @ b 4096 g_hidden_at @ syscall.pread64
            let n in
                n 0 <= if break end
                n g_hidden_at+!
                b n write_buf
                b n 1 - + u8@ last!
            end
        again
        last 10 != if "\n" write_buf end
        b 4096 free
    end
end

#out-back [*] -> [*]
# The program writes where l2db does again.
word out-back g_hidden @ if g_hidden @ close ignore 0 g_hidden! end end

#say [*, addr | len] -> [*]
# A line said.
word say put "\n" put end

#say-int [* | n:int] -> [*]
word say-int int>str put end

#say-hex [* | n] -> [*]
word say-hex "0x" put int>hex put end

# ---------------------------------------------------------------------------
#  The process
# ---------------------------------------------------------------------------

#pt [*, request:int, pid:Pid, addr:any | data:any] -> [* | result:int]
word pt g_core @ if core-pt else syscall.ptrace end end

#peek [* | addr:int] -> [* | cell]
# The cell at the address in the program (0 when it cannot be read).
word peek
    g_cell @ 0 !
    PT_PEEKDATA g_tid @ rot g_cell @ pt drop g_cell @ @
end

#poke [*, addr:int | cell:int] -> [*]
word poke let a v in PT_POKEDATA g_tid @ a v pt drop end end

#reg [* | offset] -> [* | value]
word reg g_regs @ + @ end

#reg! [*, offset | value] -> [*]
# Sets the register in the thread looked at.
word reg!
    let o v in
        g_regs @ o + v !
        PT_SETREGS g_tid @ 0 g_regs @ pt drop
    end
end

#get-regs [*] -> [*]
word get-regs PT_GETREGS g_tid @ 0 g_regs @ pt drop end

#rip [*] -> [* | address]
word rip R_RIP reg end

#rsp [*] -> [* | address]
word rsp R_RSP reg end

#quiet-signal? [* | sig] -> [* | flag]
# A signal that says nothing is wrong (SIGALRM, SIGCHLD, SIGURG, SIGVTALRM,
# SIGPROF, SIGWINCH, SIGIO): given to the program without a stop, as gdb does.
word quiet-signal?
    let s in s 14 == s 17 == or s 23 == or s 26 == or s 27 == or s 28 == or s 29 == or end
end

# ---------------------------------------------------------------------------
#  Its threads
# ---------------------------------------------------------------------------
# All of them are traced; one that stops stops the others, and the program
# goes on with all.  A step is the thread's alone, but for a system call,
# which may wait for another.

struct Thr
    field tid Pid
    field num int               # its number (thread N)
    field run int               # it runs (2: the main thread ended before the others)
    field sig int               # the signal it gets when it goes on
    field pend int              # what waitpid said of it, not handled yet (-1: nothing)
    field at int                # where it was stopped for the user (0: it went on)
    field held int              # a stop signal holds it (SIGSTOP, Ctrl-Z)
    field asked int             # the last stop asked for that it was told of (g_ctl_asks)
end

import ./l2db_record.sl
import ./l2db_waits.sl
import ./l2db_trace.sl
import ./l2db_core.sl
import ./l2db_dap.sl

#thr-count [*] -> [* | n]
word thr-count g_thrs @ da_len end

#thr-at [* | i] -> [* | thr]
word thr-at g_thrs @ swap da_get end

#thr-find [* | tid:Pid] -> [* | thr]
# The thread, or 0.
word thr-find
    let id in
        thr-count for i in i thr-at Thr.tid@ id == if i thr-at ret end end
        0
    end
end

#thr-new [* | tid:Pid] -> [* | thr]
# A thread (stopped) more.
word thr-new
    Thr.size halloc
    let id t:Thr in
        id t.tid! 1 g_thr_n+! g_thr_n @ t.num!
        0 t.run! 0 t.sig! -1 t.pend! 0 t.at! 0 t.held! 0 t.asked!
        g_thrs @ t da_push g_thrs!
        g_dap @ if "started" t.num@ dap-thread-event end
        t
    end
end

#thr-drop [* | thr] -> [*]
# It ended.
word thr-drop
    let t in
        thr-count for i in i thr-at t == if g_thrs @ i da_remove 2drop break end end
        g_dap @ if "exited" t Thr.num@ dap-thread-event end
        t hfree
    end
end

#thrs-clear [*] -> [*]
word thrs-clear
    thr-count for i in i thr-at hfree end
    g_thrs @ da_clear g_thrs! 0 g_thr_n!
end

#proc-path [*, pid:Pid, name | name_len] -> [*, addr | len]
# "/proc/PID/NAME".
word proc-path let pid a n in "/proc/" pid as int int>str str_cat "/" str_cat a n str_cat end end

#task? [* | tid:Pid] -> [* | flag]
# A thread of the program has the id.
word task? as int int>str "task/" 2swap str_cat g_pid @ -rot proc-path exists? end

#thr-gone? [* | tid:Pid] -> [* | flag]
# The main thread ended (a zombie until the others have).
word thr-gone?
    as int int>str "task/" 2swap str_cat "/stat" str_cat g_pid @ -rot proc-path file_read not if 2drop 1 ret end
    let a n in
        # (PID (NAME) STATE: a name may have a parenthesis)
        a n ")" last_index_of
        let k in k 0 < if 1 else a k + 2 + u8@ 'Z' == end end
        a n str_free
    end
end

#in-call? [*] -> [* | flag]
# The thread looked at is at a system call, or was stopped in one that goes
# on: its next instruction may wait.
word in-call?
    rip peek 0xffff band 0x050f == if 1 ret end
    R_ORIG reg 0 >= R_RAX reg -516 >= and R_RAX reg -512 <= and
end

#thr-ask [* | thr] -> [*]
# The thread is told of the stop asked for (ctl-ask-stop), if it was not yet.
word thr-ask
    let t:Thr in
        t.asked@ g_ctl_asks @ == if ret end
        g_ctl_asks @ t.asked!
        PT_INTERRUPT t.tid@ 0 0 pt drop
    end
end

#thr-go [* | thr] -> [*]
# The thread goes on, as the program was made to last.
word thr-go
    let t:Thr in
        g_resumed @ PT_SINGLESTEP == if t.tid@ g_tid @ == else 0 end if PT_SINGLESTEP
        elif t.held@ if PT_LISTEN
        else PT_CONT end
        # (a stop asked for before it is said to run, by a signal: now, it stops as
        # soon as it goes on; one asked for later sees that it runs.  Once: a trap
        # that waits is to be told of first)
        1 t.run!
        g_ctl_stop @ if t thr-ask end
        t.tid@ 0 t.sig@ pt drop
        0 t.sig! 0 t.at!
    end
end

#resume [* | request] -> [*]
# The program goes on (PT_CONT: each thread with nothing left to say), or
# the thread looked at does an instruction; with the signals they stopped at.
word resume
    dup g_resumed! 0 g_sig!
    PT_SINGLESTEP == if
        g_tid @ thr-find dup if dup Thr.pend@ 0 < if thr-go else drop end else drop end
    else
        thr-count for i in
            i thr-at let t:Thr in t.run@ 0 == t.pend@ 0 < and if t thr-go end end
        end
    end
end

#look-at [* | thr] -> [*]
# The thread is the one looked at: its registers and the tops of its stacks.
word look-at
    let t:Thr in
        t.tid@ g_tid! get-regs
        g_main_dtop @ g_dtop! g_main_rtop @ g_rtop! g_main_rsp @ g_base_rsp!
        t.tid@ g_pid @ == if ret end
        t.tid@ thread-tops
    end
end

#thread-tops [* | tid] -> [*]
# The tops of the stacks of the thread whose registers g_regs has, not the main one.
word thread-tops
    let id in
        0 g_dtop! 0 g_rtop! rsp 0x100000 + g_base_rsp!
        # (its header, see threads.sl: itself, then the data stack's top; the
        # thread's own block is before it.  One C made has none at first)
        R_GS reg
        let gs in
            gs 0 == if ret end
            gs peek gs != if ret end
            gs 24 + peek g_dtop!
            gs 20480 -
            let b in
                # (the id is written by the thread that made it, maybe not yet)
                b 64 + peek dup id == swap 0 == b 48 + peek 0 != and or if
                    b 40 + peek g_dtop! b 48 + peek g_rtop! b 56 + peek g_base_rsp!
                end
            end
        end
    end
end

#thr-say [*] -> [*]
# "[thread N] ", when a stop is told of another thread than before.
word thr-say
    thr-id g_said @ != g_said @ 0 != and if "[thread " put g_tid @ thr-find Thr.num@ say-int "] " put end
    thr-id g_said!
end

#bp-back [* | tid] -> [* | flag]
# The thread, stopped by a trap, is at a breakpoint's int3: back at its
# address.
word bp-back
    let id in
        PT_GETREGS id 0 g_regs2 @ pt drop
        g_regs2 @ R_RIP + @ 1 -
        let a in
            bp-count for i in
                i bp-addr a == g_bps @ i 4 * 2 + da_get -1 != and if
                    g_regs2 @ R_RIP + a !
                    PT_SETREGS id 0 g_regs2 @ pt drop
                    1 ret
                end
            end
        end
        0
    end
end

global g_ticks                  # the ticks (100 ms) of a wait that l2db is to end in
global g_tickbuf                # the timer's, and what is asked of the kernel (64 bytes)

word on-wait-tick drop end
callback void on-wait-tick(int sig)

#wait-for [* | pid:Pid] -> [*, pid:Pid | status]
# waitpid of a thread or process (-1: any) that is about to say something.
# SIGINT, SIGTERM and SIGHUP are blocked while a program attached to has int3s
# in it, or for wait-polled: so a wait that does not end is looked at each 100 ms.
word wait-for
    let id in
        g_tr_buf @ if id wait-traced ret end
        g_intfd @ not if id WAIT_ALL waitpid ret end
        g_tickbuf @ 0 g_ticks!
        let b in
            begin
                b 0 ! b 8 + 100000 ! b 16 + 0 ! b 24 + 100000 !
                0 b 0 syscall.setitimer drop
                id b 32 + WAIT_ALL 0 syscall.wait4
                b 8 + 0 ! b 24 + 0 !
                0 b 0 syscall.setitimer drop
                dup -4 != if b 32 + u32@ 0 g_ticks! ret end drop
                wait-tick
            again
        end
    end
end

#wait-traced [* | pid] -> [*, pid | status]
# The same for --trace, which has a timer and handlers for these signals.
word wait-traced
    0 g_ticks!
    let id in
        begin
            id g_cell @ WAIT_ALL 0 syscall.wait4
            dup -4 != if g_cell @ u32@ 0 g_ticks! ret end drop
            g_tr_int @ if 1 g_ticks+! g_ticks @ 15 > if SIGTERM wait-ends end end
        again
    end
end

#no-restart [* | sig] -> [*]
# The signal's handler ends a wait (no SA_RESTART).
word no-restart
    let sig in
        g_tickbuf @ not if 64 alloc g_tickbuf! end
        sig 0 g_tickbuf @ 8 syscall.rt_sigaction drop
        g_tickbuf @ 8 + dup @ 0x10000000 bnot band !
        sig g_tickbuf @ 0 8 syscall.rt_sigaction drop
    end
end

#wait-tick [*] -> [*]
# A wait goes on for another 100 ms: too long when l2db is told to end (1 s, a Ctrl-C 3 s).
word wait-tick
    1 g_ticks+!
    g_tickbuf @ 40 + dup 0 ! 8 syscall.rt_sigpending drop
    g_tickbuf @ 40 + @
    let m in
        SIGTERM SIGHUP SIGINT let a b c in
            m a 1 - shr 1 band g_ticks @ 10 >= and if a wait-ends end
            m b 1 - shr 1 band g_ticks @ 10 >= and if b wait-ends end
            m c 1 - shr 1 band g_ticks @ 30 >= and if c wait-ends end
        end
    end
end

#wait-ends [* | sig] -> [*]
# l2db ends by the signal, in a wait nothing comes of.  The program it started
# ends with it, and so do its copies; one attached to goes on, without the int3s.
word wait-ends
    let sig in
        "l2db: the program does not answer\n" ewrite_buf
        g_attached @ if
            g_pid @ "mem" proc-path drop 1 0 syscall.open
            let fd in
                fd 0 >= if
                    bp-count for i in
                        g_bps @ i 4 * 2 + da_get let v in
                            v 0 >= if g_cell @ v ! fd g_cell @ 1 i bp-addr syscall.pwrite64 drop end
                        end
                    end
                end
            end
        end
        sig signal_default ignore sig sig_unblock ignore
        getpid sig kill ignore
        128 sig + exit
    end
end

#child-off [*, pid | own] -> [*]
# A process the program made goes its way (own: with a memory of its own,
# from which the breakpoints are taken).
word child-off
    let id own in
        # (it stops at its start: waited for, when that was not yet)
        0
        g_kids @ da_len for i in g_kids @ i da_get id == if g_kids @ i da_remove 2drop drop 1 break end end
        not if id wait-for 2drop end
        own if
            bp-count for i in
                g_bps @ i 4 * 2 + da_get
                let b in
                    b 0 >= if
                        g_cell @ 0 ! PT_PEEKDATA id i bp-addr g_cell @ pt drop
                        PT_POKEDATA id i bp-addr g_cell @ @ -256 band b bor pt drop
                    end
                end
            end
        end
        PT_DETACH id 0 0 pt drop
    end
end

#made-one [*, event | id] -> [*]
# What the thread that stopped made: a process goes its way, a thread is one of the program's.
word made-one
    let ev id in
        ev PT_EV_CLONE == if id task? if ret end end
        id ev PT_EV_FORK == child-off
    end
end

#thr-event [*, thr | status] -> [* | event]
# The ptrace event of the stop (0: none), what was made by one seen to.
word thr-event
    16 shr
    let t:Thr ev in
        ev PT_EV_FORK >= ev PT_EV_CLONE <= and if
            g_cell @ 0 ! PT_GETEVENTMSG t.tid@ 0 g_cell @ pt drop
            ev g_cell @ @ made-one
        end
        ev
    end
end

#hold-signal? [* | sig] -> [* | flag]
# SIGSTOP, SIGTSTP, SIGTTIN, SIGTTOU.
word hold-signal? let s in s 19 >= s 22 <= and end end

#call-again [* | tid] -> [*]
# A wait for descriptors or a semaphore ends with EINTR when its thread is
# only stopped: it is made again, so that the program knows nothing of it.
word call-again
    let id in
        PT_GETREGS id 0 g_regs2 @ pt drop
        g_regs2 @ R_RAX + @ -4 != if ret end
        g_regs2 @ R_ORIG + @
        let c in
            # (epoll_wait, epoll_pwait, epoll_pwait2, semop, semtimedop, io_getevents, rt_sigtimedwait)
            c 232 == c 281 == or c 441 == or c 65 == or c 220 == or c 208 == or c 128 == or not if ret end
            g_regs2 @ R_RAX + c ! g_regs2 @ R_ORIG + -1 !
            g_regs2 @ R_RIP + -2 +!
            PT_SETREGS id 0 g_regs2 @ pt drop
        end
    end
end

#trap-waits? [* | tid] -> [* | flag]
# The thread was stopped as it came to an int3 (or ended a step), whose
# SIGTRAP is still to come: it is to be taken first.
word trap-waits?
    let id in
        # (from the first of its signals on, 8 at most, 128 bytes each)
        g_sigs @ 0 ! g_sigs @ 8 + 8 32 shl !
        PT_PEEKSIGINFO id g_sigs @ g_sigs @ 16 + pt
        for i in g_sigs @ 16 + i 128 * + u32@ 5 == if 1 ret end end
        0
    end
end

#thr-wait [* | thr] -> [*]
# Waits until the thread, told to, has stopped.  What stopped it instead is
# kept for later, a breakpoint left to be come to again.
word thr-wait
    0 g_ticks!
    let t:Thr in
        0 0
        let st n in
            begin
                t.tid@ WAIT_ALL t.tid@ g_pid @ == if WNOHANG bor end waitpid
                let r s in
                    r 0 < if 2 t.run! ret end
                    r if s st! break end
                    # (the main thread may have ended: it says nothing until the others have)
                    t.tid@ thr-gone? if t.tid@ WAIT_ALL WNOHANG bor waitpid st! if break end 2 t.run! ret end
                    50 sleep_us
                    n 1 + n! n 2000 % 0 == g_tickbuf @ 0 != and if wait-tick end
                end
            again
            0 t.run!
            st 255 band 127 != if
                t.tid@ g_pid @ == if st t.pend! else t thr-drop end ret
            end
            t st thr-event
            let ev in
                ev PT_EV_EXEC == if st t.pend! ret end
                ev PT_EV_STOP == if
                    st 8 shr 255 band hold-signal? t.held!
                    t.tid@ trap-waits? if PT_CONT t.tid@ 0 0 pt drop t thr-wait ret end
                    t.tid@ call-again ret
                end
                ev if ret end
            end
            st 8 shr 255 band
            let s in
                s 5 == if
                    t.tid@ bp-back not g_resumed @ PT_SINGLESTEP == t.tid@ g_tid @ == and and if st t.pend! end
                elif s quiet-signal? if s t.sig!
                else st t.pend! end
            end
        end
    end
end

#thrs-stop [*] -> [*]
# Every thread stopped, and those made meanwhile known.
word thrs-stop
    thr-count for i in i thr-at let t:Thr in t.run@ 1 == if PT_INTERRUPT t.tid@ 0 0 pt drop end end end
    # (from the last: one that ended is dropped)
    thr-count
    while dup 0 > do
        1 -
        dup thr-at let t:Thr in t.run@ 1 == if t thr-wait end end
    end
    drop
    g_pid @ "task" proc-path listdir
    let d in
        d 0 < if ret end
        d dl_len for i in
            d i dl_name parse_int drop as Pid
            let id in
                id thr-find not if
                    id wait-for
                    let r s in r 0 > if s 255 band 127 == if id thr-new drop end end end
                end
            end
        end
        d dl_free
    end
end

#thrs-look [* | thr] -> [*]
# A thread stopped: so do the others, and it is the one looked at.
word thrs-look
    let t:Thr in
        # (a step was the thread's alone)
        g_resumed @ PT_SINGLESTEP != g_free @ or if thrs-stop end
        # (one is stopped: who asked for it need not wait)
        0 g_ctl_stop!
        t look-at
        rip t.at!
    end
end

#the-end [* | status] -> [*]
# The program ended: said, and kept.
word the-end
    let s in
        s wifexited if
            "[exited with code " put s wexitstatus say-int "]" say
            0 g_end_sig! s wexitstatus g_end_code!
        else
            "[ended by " put s 127 band signal_name put "]" say
            s 127 band g_end_sig!
        end
    end
    it-is-gone
end

#it-is-gone [*] -> [*]
# No program is there any more.
word it-is-gone
    core-forget 0 g_pid! 0 g_tid! 0 g_said! 0 g_attached! thrs-clear bps-forget
end

#thr-report [* | thr] -> [* | why]
# What waitpid said of the thread: why the program stopped, or -1 when it
# goes on.
word thr-report
    let t:Thr in
        t.pend@ -1 t.pend!
        let st in
            st 255 band 127 != if
                t.tid@ g_pid @ == if st the-end Stop.ended ret end
                # (stepped to its end: another one is looked at)
                g_resumed @ PT_SINGLESTEP == t.tid@ g_tid @ == and
                let stepped in
                    t thr-drop
                    stepped if
                        "[the thread ended]" say
                        thr-count for i in
                            i thr-at let o:Thr in o.run@ 2 != if o thrs-look "thread" reason Stop.other ret end end
                        end
                    end
                end
                -1 ret
            end
            t st thr-event
            let ev in
                ev PT_EV_EXEC == if
                    # (the other threads are gone, the memory is another program's)
                    thr-count for i in i thr-at let o:Thr in o t != if 2 o.run! end end end
                    bps-forget g_bps @ da_clear g_bps!
                    t thrs-look
                    "[the program became " put g_pid @ exe-of put " (exec): its words are not known, continue lets it run]" say
                    "exec" reason Stop.signal ret
                end
                ev PT_EV_STOP == if
                    st 8 shr 255 band hold-signal? t.held!
                    g_ctl_stop @ if t.tid@ trap-waits? not else 0 end if
                        0 g_ctl_stop!
                        g_ctl_pause @ if
                            0 g_ctl_pause!
                            # (in the thread looked at before, when it is still there)
                            g_tid @ thr-find dup 0 == if drop t end thrs-look
                            "pause" reason g_ctl @ not if "Interrupted" say end Stop.signal ret
                        end
                        t.tid@ call-again
                        g_tid @ thr-find dup 0 == if drop t end thrs-look
                        Stop.asked ret
                    end
                    t thr-go -1 ret
                end
                ev if t thr-go -1 ret end
            end
            st 8 shr 255 band
            let s in
                s 5 == if t.tid@ bp-back g_int3! t thrs-look Stop.trap ret end
                s quiet-signal? if s t.sig! t thr-go -1 ret end
                # (a fault's report made: the crash handler gives the signal again)
                PT_GETREGS t.tid@ 0 g_regs2 @ pt drop
                g_regs2 @ R_RIP + @ 0 frame-name "__l2_crash" streq if s t.sig! t thr-go -1 ret end
                t thrs-look s t.sig! s g_sig! thr-say
                "Program received " put s signal_name say
                "signal" reason
                Stop.signal
            end
        end
    end
end

#wait-child [*] -> [*, tid | status]
# waitpid for the program's threads.  An instruction that is no system call
# is waited for as it is.
word wait-child
    g_quick @ if g_tid @ wait-for ret end
    g_poll @ if wait-polled else -1 wait-for end
end

#wait-stop [*] -> [* | why]
# Waits for the program to stop or end; an end and a signal are said (but
# for the quiet ones, which do not stop it).
word wait-stop
    0 g_int3!
    begin
        0
        # (what another thread has to say waits while this one alone does a step)
        thr-count for i in
            i thr-at
            let t:Thr in
                t.pend@ 0 >= t.tid@ g_tid @ == g_resumed @ PT_SINGLESTEP != or g_free @ or and if drop t break end
            end
        end
        let t:Thr in
            t 0 == if
                wait-child
                let id st in
                    id 0 < if "[the program is gone]" say 0 g_end_sig! 0 g_end_code! it-is-gone Stop.ended ret end
                    id thr-find t!
                    t if 0 t.run! st t.pend!
                    elif st 255 band 127 == if
                        # (a thread the program made; or a process, told of by its maker)
                        id task? if id thr-new g_resumed @ PT_SINGLESTEP == g_free @ not and if drop else thr-go end
                        else g_kids @ id da_push g_kids! end
                    end
                end
            end
            t if t thr-report dup 0 >= if ret end drop end
        end
    again
end

#running? [*] -> [* | flag]
# Says so when the program is not running.
word running?
    g_pid @ if 1 ret end
    g_elf @ if "the program is not running (run starts it)" else "no program (attach PID debugs one that runs)" end say 0
end

#kill-it [*] -> [*]
word kill-it
    rc-gone
    g_pid @ not if ret end
    g_core @ if it-is-gone ret end
    g_pid @ 9 kill ignore
    begin
        -1 wait-for
        let id st in id 0 < id g_pid @ == st 255 band 127 != and or if break end end
    again
    it-is-gone
end

#leave-it [*] -> [*]
# The program is debugged no more: it goes on, as if it had never been
# stopped.
word leave-it
    rc-off
    g_pid @ not if ret end
    g_core @ if it-is-gone ret end
    thrs-stop bps-remove
    thr-count for i in
        i thr-at
        let t:Thr in
            # (a signal not given yet is given now)
            t.pend@ 0 >= if t.pend@ 16 shr 0 == if t.pend@ 8 shr 255 band dup 5 != if t.sig! else drop end end end
            t.run@ 2 != if PT_DETACH t.tid@ 0 t.sig@ pt drop end
        end
    end
    it-is-gone
end

#end-it [*] -> [*]
# l2db ends: so does the program it started, one attached to goes on.
word end-it g_attached @ if leave-it else kill-it end end

#exe-of [* | pid:Pid] -> [*, addr | len]
# The path of the file the process runs (" (deleted)" after it when it is
# no more there), "" when that cannot be known.
word exe-of
    "exe" proc-path 4096 halloc
    let a n b in
        n drop a b 4095 syscall.readlink
        let k in k 0 < if "" else b k end end
    end
end

#base-of [* | pid] -> [* | address]
# Where the process has the start of the file it runs.
word base-of
    let pid in
        pid exe-of pid "maps" proc-path file_read not if 2drop 2drop 0 ret end
        lines
        let xa xn ls in
            ls strlist_len for i in
                ls i strlist_get
                let a n in
                    a n xa xn ends_with? if a n '-' index_of_byte a swap parse_hex drop ret end
                end
            end
        end
        0
    end
end

#place-program [*] -> [*]
# The addresses known are the program's: one that is position independent
# (--pie) is where the kernel put it.
word place-program
    g_elf @ Elf.data@ 16 + u16@ 3 != if ret end
    g_pid @ base-of g_bias @ -
    dup if program-moved else drop end
end

#program-moved [* | by] -> [*]
# Every address known moved.
word program-moved
    let d in
        g_elf @ g_lines @ g_inl @ d elf_move
        d g_bias+! d g_text_lo+! d g_text_hi+! d g_main_dtop+! d g_main_rtop+!
        bp-count for i in g_bps @ i bp-addr d + i 4 * swap da_set_at end
    end
end

#forked [*] -> [*, w | pid]
# A process that is to be the program: it goes on once a byte is written to w
# (it is traced by then).  A pid below 0: none could be made, said.
word forked
    open_pipe fork
    let r w pid in
        pid 0 == if
            # (what --control blocks and ignores is l2db's own)
            g_ctl @ if SIGCHLD sig_unblock ignore SIGPIPE signal_default ignore end SIGINT signal_default ignore
            g_dap @ if dap-child end
            g_hidden @ if g_hidden @ 1 syscall.dup2 drop g_hidden @ 2 syscall.dup2 drop end
            w close ignore
            r g_cell @ 1 read 1 != if 127 exit end
            g_prog @ cmd_exec ignore
            "l2db: cannot run the program" eputs 127 exit
        end
        r close ignore
        g_dap @ if dap-parent end
        pid 0 < if "l2db: fork failed" say end
        w pid
    end
end

#start [*] -> [* | ok]
# Starts the program, stopped at its first instruction.
word start
    end-it
    g_dap_term @ if dap-terminal else forked end
    let w pid in
        pid 0 < if w close ignore 0 ret end
        pid g_pid! pid g_tid! pid g_said!
        PT_SEIZE pid 0 PT_OPTIONS PT_O_EXITKILL bor pt
        0 < if "l2db: the program cannot be traced" say w close ignore pid 0 waitpid ignore drop it-is-gone 0 ret end
        0 g_sig! 0 g_resumed! 0 g_ctl_stop! 0 g_ctl_pause! frames-old
        g_ctl @ if ctl-started end
        w "x" write_all ignore w close ignore
        begin
            pid wait-for nip
            let st in
                st 255 band 127 != if st the-end 0 ret end
                st 16 shr PT_EV_EXEC == if break end
                PT_CONT pid 0 st 16 shr if 0 else st 8 shr 255 band end pt drop
            end
        again
        pid thr-new
        place-program
        look-at
        rsp g_main_rsp! rsp g_base_rsp!
        g_rc_run @ if rc-start drop end
        1
    end
end

#l2-elf? [* | elf] -> [* | flag]
# An L2 program's: it has the stacks' symbols (elf freed).
word l2-elf? dup "dstack_top" elf_sym_find nip swap elf_free end

#unload [*] -> [*]
# Another program is to be debugged.
word unload g_bps @ da_clear g_bps! g_conds @ da_clear g_conds! 0 g_bias! 0 g_cur_file! end

#cannot-attach [*, pid | error] -> [*]
# Why the kernel does not let l2db trace the process.
word cannot-attach
    let pid e in
        "cannot attach to " put pid say-int ": " put
        e -3 == if "it ended" say ret end
        e -1 != if e strerror say ret end
        pid "status" proc-path file_read not if 2drop "" str_copy end
        let a n in
            a n "State:" status-field "Z" streq if "it ended (its parent has not taken note yet)" say ret end
            a n "TracerPid:" status-field parse_int drop as Pid
            let tr in tr if "it is debugged already, by process " put tr as int say-int " (" put tr exe-of put ")" say ret end end
            a n "Uid:" status-field parse_int drop syscall.geteuid
            let owner me in
                owner me != me 0 != and if "it belongs to another user (" put owner say-int "): run l2db as that user or as root" say ret end
            end
        end
        "/proc/sys/kernel/yama/ptrace_scope" file_read not if 2drop "0" end trim parse_int drop
        let scope in
            scope 1 == if
                "the kernel lets a program be debugged only by the one that started it
(kernel.yama.ptrace_scope is 1).  Start it under l2 db, or run l2db as root.  (This lets every
program read the others of its user, until the next boot, and weakens the whole machine:
    sudo sysctl kernel.yama.ptrace_scope=0)" say
            elif scope 2 == if "only root may (kernel.yama.ptrace_scope is 2): run l2db as root" say
            elif scope 3 == if "the kernel allows it to no one until the next boot (kernel.yama.ptrace_scope is 3)" say
            else "the kernel does not allow it (it may be a setuid program, or in a container without CAP_SYS_PTRACE)" say end
        end
    end
end

#status-field [*, text, text_len, name | name_len] -> [*, addr | len]
# The first value of a line of /proc/PID/status ("0": there is none).
word status-field
    let a n na nn in
        a n na nn index_of
        let k in
            k 0 < if "0" ret end
            a k + nn + n k - nn -
            let p pn in
                while pn if p u8@ 33 < else 0 end do p 1 + p! pn 1 - pn! end
                0
                while dup pn < if p over + u8@ 33 >= else 0 end do 1 + end
                p swap
            end
        end
    end
end

#thrs-seize [* | pid:Pid] -> [* | error]
# Every thread of the process traced, and stopped.
word thrs-seize
    let pid in
        PT_SEIZE pid 0 PT_OPTIONS pt dup 0 < if ret end drop
        pid g_pid! pid g_tid!
        pid thr-new let t:Thr in 1 t.run! end
        begin
            0
            pid "task" proc-path listdir
            let d in
                d 0 < if drop -3 ret end
                d dl_len for i in
                    d i dl_name parse_int drop as Pid
                    let id in
                        id thr-find not if
                            # (refused: made by a traced one, and so traced already)
                            PT_SEIZE id 0 PT_OPTIONS pt 0 == if id thr-new let t:Thr in 1 t.run! end drop 1 end
                        end
                    end
                end
                d dl_free
            end
            # (until no new one is found: those there are may make more)
            0 == if break end
        again
        thrs-stop
        0
    end
end

#start-stack [* | pid] -> [* | address]
# Where the process's native stack started.
word start-stack
    "stat" proc-path file_read not if 2drop 0 ret end
    let a n in
        a n ")" last_index_of 2 +
        let k in a k + n k - trim split_ws end
        # (the 28th field, the third after the name)
        let f in f strlist_len 25 > if f 25 strlist_get parse_int drop else 0 end end
    end
end

#said-changes [*] -> [*]
# Says so when the program's file is another now, or sources are newer
# than it.
word said-changes
    g_pid @ exe-of
    let xa xn in
        xa xn " (deleted)" ends_with? if
            xa xn 10 - 2dup exists? if put " was built again since the program started: it is debugged as it was" say
            else put " is there no more: the program is debugged as it was" say end
        end
    end
    g_pid @ "exe" proc-path file_mtime_ns said-sources
end

#said-sources [* | built] -> [*]
# Says so when a source is newer than the program.
word said-sources
    g_lines @ not if drop ret end
    let built in
        g_lines @ elf_line_files for i in
            g_lines @ i 1 + elf_line_file
            let a n in
                a n file_mtime_ns built > if
                    i 1 + file-shown put " was changed since the program was built: its lines may be others now" say ret
                end
            end
        end
    end
end

#cmd-attach [*, addr | len] -> [*]
# attach PID: a program that runs, stopped where it is.
word cmd-attach
    trim parse_int swap as Pid swap
    let pid ok in
        ok pid 0 > and not if "attach PID: the number of a process (pgrep NAME, l2 live)" say ret end
        g_pid @ if "a program is debugged already (detach or kill ends that)" say ret end
        pid "status" proc-path file_read not if 2drop "no process " put pid as int say-int "" say ret end
        "Tgid:" status-field parse_int drop as Pid
        let main_ in main_ pid != if pid as int say-int " is a thread of process " put main_ as int say-int ": attach " put main_ as int say-int "" say ret end end
        pid getpid == if "that is l2db itself" say ret end
        pid exe-of 2dup " (deleted)" ends_with? if 10 - end
        let xa xn in
            xn 0 == if pid -1 cannot-attach ret end
            pid "exe" proc-path elf_open dup if l2-elf? else drop 0 end not if
                "process " put pid as int say-int " runs " put xa xn put ", which is not an L2 program l2db knows: it has no symbols of one (or was built with --strip)" say ret
            end
            unload pid "exe" proc-path load not if ret end
            pid thrs-seize
            dup 0 < if thrs-clear 0 g_pid! 0 g_tid! pid swap cannot-attach ret end drop
            1 g_attached! signals-open 0 g_sig! 0 g_resumed! 0 g_ctl_stop! 0 g_ctl_pause!
            place-program frames-old
            pid start-stack g_main_rsp!
            said-changes
            # (the main thread, unless it ended)
            0
            let t:Thr in
                thr-count for i in i thr-at Thr.run@ 2 != if i thr-at t! break end end
                0 g_said! t look-at t.tid@ g_said!
            end
            1 g_ran! "attach" reason 0 g_hide!
            "Attached to " put pid as int say-int ", " put xa xn put
            thr-count 1 > if " (" put thr-count say-int " threads)" put end ", stopped in" say
            cmd-where
            # (list's place: the innermost line of the program)
            frame-count for i in
                i frame-addr i frame-hide frame-line
                let f l in l if f g_cur_file! l g_cur_line! f l show-line 1 g_shown! break end end
            end
        end
    end
end

#cmd-detach [*] -> [*]
word cmd-detach
    running? not if ret end
    g_core @ if it-is-gone "The core file is closed" say ret end
    g_pid @ leave-it
    "Detached from " put say-int ": it runs on" say
    1 g_left!
end

#cmd-threads [*] -> [*]
# The threads, each with where it is.
word cmd-threads
    rt-threads if ret end
    g_tid @ g_hide @
    let was hide in
        thr-count for i in
            i thr-at
            let t:Thr in
                t.tid@ was == if "* " else "  " end put
                t.num@ say-int "  " put t.tid@ as int say-int "  " put
                t.run@ 2 == if "(ended)" say
                else
                    t look-at
                    t.tid@ was == if hide else 0 end g_hide!
                    # (the innermost word that has a line, else the innermost)
                    rip g_hide @ frame-put wt-from "" say
                end
            end
        end
        was thr-find look-at hide g_hide!
    end
end

#cmd-thread [*, addr | len] -> [*]
# thread N: the one looked at from now on.
word cmd-thread
    trim dup 0 == if 2drop cmd-threads ret end
    parse_int not if drop "thread N (threads lists them)" say ret end
    g_rc @ if wt-look ret end
    let n in
        thr-count for i in
            i thr-at
            let t:Thr in
                t.num@ n == t.run@ 2 != and if
                    t look-at rip t.at! t.sig@ g_sig!
                    0 g_hide! frames-old rip show-place ret
                end
            end
        end
        "no thread " put n say-int " (threads lists them)" say
    end
end

# ---------------------------------------------------------------------------
#  Breakpoints
# ---------------------------------------------------------------------------

#bp-count [*] -> [* | n]
word bp-count g_bps @ da_len 4 / end

#bp-addr [* | i] -> [* | address]
word bp-addr g_bps @ swap 4 * da_get end

#bp-num [* | i] -> [* | n]
word bp-num g_bps @ swap 4 * 1 + da_get end

#bp-hide [* | i] -> [* | n]
word bp-hide g_bps @ swap 4 * 3 + da_get end

#bp-at [* | address] -> [* | i]
# The breakpoint at the address (a numbered one before a temporary one), or -1.
word bp-at
    let a in
        -1
        bp-count upto
            let i in
                i bp-addr a == if
                    i bp-num BP_PLACE == if continue end
                    i bp-num if drop i ret end
                    dup 0 < if drop i end
                end
            end
        end
    end
end

#bp-add [*, address, number | hide] -> [*]
word bp-add let a n h in g_bps @ a da_push n da_push -1 da_push h da_push g_bps! end end

#bp-remove [* | i] -> [*]
word bp-remove
    4 * let k in g_bps @ k da_remove drop k da_remove drop k da_remove drop k da_remove 2drop end
end

#cond-of [* | number] -> [*, addr | len]
# The breakpoint's condition ("": none).
word cond-of
    let n in
        g_conds @ da_len 3 / for i in
            g_conds @ i 3 * da_get n == if g_conds @ i 3 * 1 + da_get g_conds @ i 3 * 2 + da_get ret end
        end
        ""
    end
end

#cond-holds? [* | i] -> [* | flag]
# The program, at breakpoint i, is to stop.
word cond-holds? dup cond-true? if g_dap @ if dap-stops? else drop 1 end else drop 0 end end

#cond-true? [* | i] -> [* | flag]
# The breakpoint's condition is not 0 (one that cannot be computed stops the
# program too, and it is said why).
word cond-true?
    let i in
        i bp-num cond-of
        let a n in
            n 0 == if 1 ret end
            i bp-hide g_hide! frames-old
            a n eval-cell
            let v ok in
                ok if v 0 != ret end
                g_dap @ if dap-bad-condition 1 ret end
                "the condition of breakpoint " put i bp-num say-int ": " put g_why_not @ strbuf_str say
                1
            end
        end
    end
end

#bp-hit [* | address] -> [* | i]
# The numbered breakpoint at the address whose condition holds, or -1.
word bp-hit
    let a in
        bp-count for i in
            i bp-addr a == i bp-num 0 > and if i cond-holds? if i ret end end
        end
        -1
    end
end

#stops-at? [* | address] -> [* | flag]
# A temporary breakpoint is at the address, or a numbered one stops there.
word stops-at?
    let a in
        bp-count for i in
            i bp-addr a == i bp-num 0 == and if 1 ret end
        end
        a bp-hit 0 >=
    end
end

#bps-forget [*] -> [*]
# The program is gone, and its int3s with it.
word bps-forget bp-count for i in g_bps @ i 4 * 2 + -1 da_set_at end end

#leave-signals [*, sig-word] -> [*]
# SIGINT, SIGTERM and SIGHUP blocked (or no more): with the int3s in a
# program that is to live on, l2db does not end before they are out.
word leave-signals
    let w in g_attached @ g_intfd @ and if SIGINT w call ignore SIGTERM w call ignore SIGHUP w call ignore end end
end

#bps-insert [*] -> [*]
# The int3s in, at each breakpoint (one per address).
word bps-insert
    &sig_block leave-signals
    bp-count upto
        let i in
            g_bps @ i 4 * 2 + da_get 0 < i bp-num BP_PLACE == if rt-places-on? else 1 end and if
                i bp-addr
                let a in
                    a peek
                    let v in
                        # (another breakpoint at the address is in already)
                        -1 i upto let j in j bp-addr a == g_bps @ j 4 * 2 + da_get 0 >= and if drop j end end end
                        0 < if
                            g_bps @ i 4 * 2 + v 255 band da_set_at
                            a v -256 band 204 bor poke
                        else
                            g_bps @ i 4 * 2 + -2 da_set_at
                        end
                    end
                end
            end
        end
    end
end

#bps-remove [*] -> [*]
# The int3s out again (the last one in first).
word bps-remove
    bp-count
    while dup 0 > do
        1 -
        let i in
            g_bps @ i 4 * 2 + da_get
            let b in
                b 0 >= if i bp-addr dup peek -256 band b bor poke end
            end
            g_bps @ i 4 * 2 + -1 da_set_at
            i
        end
    end
    drop
    &sig_unblock leave-signals
end

# ---------------------------------------------------------------------------
#  Symbols and lines
# ---------------------------------------------------------------------------

#sym-before? [*, i | j] -> [* | order]
# sort_by's order of two symbols (by address).
word sym-before? let i j in g_elf @ i elf_sym_value g_elf @ j elf_sym_value - end end

#load-symbols [*] -> [*]
word load-symbols
    256 da_new g_syms!
    g_elf @ elf_sym_count upto
        let i in
            g_elf @ i elf_sym_code? if
                g_elf @ i elf_sym_name elf_word_symbol? if g_syms @ i da_push g_syms! end
            end
        end
    end
    g_syms @ da_data g_syms @ da_len q( sym-before? ) sort_by
    strlist_new g_names!
    g_syms @ da_len upto
        g_syms @ swap da_get g_elf @ swap elf_sym_name elf_word_name
        g_names @ -rot strlist_push g_names!
    end
end

#sym-find [* | address] -> [* | k]
# The last symbol (in g_syms) at or before the address, or -1.
word sym-find
    let a in
        0 g_syms @ da_len
        with lo hi in
            while lo @ hi @ < do
                lo @ hi @ + 2 /
                let m in
                    g_elf @ g_syms @ m da_get elf_sym_value a <= if lo m 1 + ! else hi m ! end
                end
            end
            lo @ 1 -
        end
    end
end

#word-at [* | address] -> [*, addr | len]
# The word (or routine) the code at the address belongs to, or "??".
word word-at
    dup g_text_lo @ < over g_text_hi @ >= or if drop "??" ret end
    sym-find dup 0 < if drop "??" ret end
    g_names @ swap strlist_get
end

#line-of [* | address] -> [*, file | line]
word line-of g_lines @ not if drop 0 0 ret end g_lines @ swap elf_line_of end

#row-start? [* | address] -> [* | flag]
# A line's code starts at the address.
word row-start?
    g_lines @ not if drop 0 ret end
    let a in
        g_lines @ a elf_line_find
        let i in
            i 0 < if 0 ret end
            g_lines @ i elf_line_end? if 0 ret end
            g_lines @ i elf_line_row 2drop a ==
        end
    end
end

#inl-nth [*, address | n] -> [* | i]
# The n-th macro expansion the code at the address is in, from the innermost
# (0) out, or -1 (the word itself).
word inl-nth
    let a n in
        g_inl @ a elf_inline_at
        n for dup 0 < not if g_inl @ swap elf_inline_in end end
    end
end

#inl-starts [* | address] -> [* | n]
# How many expansions start at the address.
word inl-starts
    let a in
        0
        begin
            a over inl-nth
            let i in
                i 0 < if break end
                g_inl @ i elf_inline_range drop a != if break end
            end
            1 +
        again
    end
end

#inl-in? [*, address | i] -> [* | flag]
# The code at the address is in the expansion (-1: any is in the word).
word inl-in?
    let a i in
        g_inl @ a elf_inline_at
        while dup i != over 0 >= and do g_inl @ swap elf_inline_in end
        i ==
    end
end

#frame-name [*, address | hide] -> [*, addr | len]
# The word or macro the code at the address is of, without the first hide
# expansions.
word frame-name
    let a h in
        a h inl-nth
        let i in i 0 < if a word-at else g_inl @ i elf_inline_name end end
    end
end

#frame-line [*, address | hide] -> [*, file | line]
# The line it is at: the code's, or where the last macro left out is called.
word frame-line
    let a h in
        h 0 == if a line-of ret end
        g_inl @ a h 1 - inl-nth elf_inline_call
    end
end

#file-name [* | file] -> [*, addr | len]
word file-name g_lines @ swap elf_line_file end

#file-shown [* | file] -> [*, addr | len]
# The file's name as said: from the working directory when it is in it.
word file-shown
    file-name
    let a n in
        n g_cwdn @ > if
            a n g_cwd @ g_cwdn @ starts_with? a g_cwdn @ + u8@ 47 == and if
                a g_cwdn @ + 1 + n g_cwdn @ - 1 - ret
            end
        end
        a n
    end
end

#source-line [*, file | line] -> [*, addr, len | ok]
# The text of a line of a source file (read once).
word source-line
    let f l in
        f 1 < f g_files @ da_len > or if 0 0 0 ret end
        g_files @ f 1 - da_get not if
            f file-name file_read not if 2drop 0 0 0 ret end
            lines g_files @ f 1 - rot da_set_at
        end
        g_files @ f 1 - da_get
        let sl in
            l 1 < l sl strlist_len > or if 0 0 0 ret end
            sl l 1 - strlist_get 1
        end
    end
end

#show-line [*, file | line] -> [*]
# "LINE<tab>text".
word show-line
    let f l in
        l say-int "\t" put
        f l source-line if say else 2drop "" say end
    end
end

#lev-show [*, file | line] -> [*]
# Asks the lev this runs in to show the place (an OSC 51 request), in its
# file window.
word lev-show
    let f l in
        256 strbuf_new "\e]51;show " strbuf_append f file-name strbuf_append 58 strbuf_append_char
        l strbuf_append_int 7 strbuf_append_char
        dup strbuf_str write_buf strbuf_free
    end
end

#show-place [* | address] -> [*]
# "WORD at FILE:LINE" and the line (list's place from then on).
word show-place
    1 g_shown! past-mark thr-say
    dup g_hide @ frame-name put
    g_hide @ frame-line
    let f l in
        l 0 == if "" say ret end
        " at " put f file-shown put ":" put l say-int "" say
        f l show-line
        g_cur_file f ! g_cur_line l !
        g_lev @ if f l lev-show end
    end
end

# ---------------------------------------------------------------------------
#  Running
# ---------------------------------------------------------------------------

#step-insn [*] -> [* | why]
# One instruction, of the thread looked at.  Where it may wait the others
# go on meanwhile.
word step-insn
    0 g_hide! frames-old 1 g_moves+!
    rc-on? if rc-step-insn ret end
    g_tid @
    let id in
        begin
            g_ctl @ if 1 g_steps+! g_steps @ 1023 band 0 == if ctl-look end end
            paused? if Stop.signal ret end
            in-call? not g_quick!
            g_quick @ not thr-count 1 > and rip bp-at 0 < and g_free!
            g_free @ if
                PT_CONT g_resumed!
                thrs-past-bps bps-insert
                thr-count for i in
                    i thr-at let t:Thr in t.tid@ id != t.run@ 0 == and t.pend@ 0 < and if t thr-go end end
                end
            end
            PT_SINGLESTEP resume
            wait-stop
            0 g_quick!
            g_free @ if 0 g_free! g_pid @ if bps-remove end end
            let why in
                why Stop.asked == if ctl-later
                elif why Stop.trap == g_tid @ id != and if
                    rip stops-at? if frames-old id step-over-with Stop.other ret end
                    # (a breakpoint not for it: on with the step)
                    id thr-find dup 0 == if drop Stop.other ret end look-at
                else id step-over-with why ret end
            end
        again
    end
end

#step-over-with [* | tid] -> [*]
# The thread's step is not waited for any more: its end, when another one
# stopped first, is no news.
word step-over-with
    thr-find
    let t:Thr in t if t.pend@ 0x57f == t.tid@ g_tid @ != and if -1 t.pend! end end end
end

#thrs-past-bps [*] -> [*]
# Threads that stopped at a breakpoint before, and now go on, are to be
# off its address: that instruction run.
word thrs-past-bps
    thr-count for i in
        i thr-at
        let t:Thr in
            t.tid@ g_tid @ != t.at@ 0 != and t.run@ 0 == and t.pend@ 0 < and if
                PT_GETREGS t.tid@ 0 g_regs2 @ pt drop
                t.at@ g_regs2 @ R_RIP + @ == t.at@ bp-at 0 >= and if
                    PT_SINGLESTEP t.tid@ 0 0 pt drop
                    t.tid@ wait-for nip
                    let st in st 0xffff band 0x57f == st 16 shr 0 == and not if st t.pend! end end
                end
            end
        end
    end
end

#paused? [*] -> [* | flag]
# The program was asked to stop as it had just stopped for something else that is
# none of the user's (a step's end, a breakpoint not for it): it stays there.
word paused?
    g_ctl_pause @ not if 0 ret end
    0 g_ctl_pause! 0 g_ctl_stop! "pause" reason g_ctl @ not if "Interrupted" say end
    1
end

#go [*] -> [* | why]
# Runs until a breakpoint, a signal or the end; at a breakpoint the
# program is back at its address.
word go
    rc-on? if rc-go ret end
    begin
        0 g_hide! frames-old 1 g_moves+!
        g_ctl @ if ctl-later end
        paused? if Stop.signal ret end
        # (off a breakpoint's address: its instruction run first, without the int3)
        rip bp-at 0 >= if step-insn dup Stop.trap != if ret end drop end
        thrs-past-bps
        bps-insert
        PT_CONT resume
        wait-stop
        g_pid @ if bps-remove end
        dup Stop.asked == if drop continue end
        dup Stop.trap != g_int3 @ not or if ret end
        rip bp-at bp-hide g_hide!
        rip stops-at? if frames-old ret end
        drop
        rc-start-at? if rc-go ret end
    again
end

#report-bp [*] -> [*]
# "Breakpoint N, " when the program is at a numbered breakpoint.
word report-bp
    rip bp-hit
    dup 0 < if drop ret end
    thr-say
    dup bp-hide g_hide!
    past-mark 1 g_rc_marked!
    bp-num dup g_hit! "breakpoint" reason
    "Breakpoint " put say-int ", " put
end

#run-until [*, address | rsp] -> [* | done]
# Runs until the thread is at the address with the native stack at rsp or
# above (a word returning there); 0 when something else stopped it first (a
# breakpoint, a signal, the end: said).
word run-until
    thr-id
    let a s id in
        a 0 0 bp-add
        0
        with done in
            begin
                go Stop.trap != if break end
                rip a == rsp s >= and thr-id id == and if done 1 ! 0 g_hide! break end
                # (a numbered breakpoint stops it; the temporary one deeper down does not)
                rip bp-hit 0 >= if break end
            again
            bp-count upto
                let i in i bp-addr a == i bp-num 0 == and if i bp-remove break end end
            end
            done @ not g_pid @ and if report-bp rip show-place end
            done @
        end
    end
end

#call-taken? [*, rip | rsp] -> [* | flag]
# The instruction just run (at rip, the native stack at rsp before it)
# was a call.
word call-taken?
    let r0 s0 in
        rsp s0 8 - != if 0 ret end
        rsp peek
        let ra in
            ra r0 > ra r0 16 + <= and rip ra != and
        end
    end
end

enum Mode step next finish end

#arrived? [*, mode, frame, file | line] -> [* | flag]
# The program, at the start of a line's code, is at the place step or next
# (from the line of the file, in the frame: an expansion, or -1) goes to;
# g_hide is set.  The macros that start here are not entered, unless this is
# the line stepped from.
word arrived?
    let mode i0 f0 l0 in
        rip inl-starts
        let h in
            mode Mode.next == if
                # (in a macro the frame calls: not there yet, but where one
                # starts on another line)
                rip i0 inl-in? if
                    while h 0 > if rip h inl-nth i0 != else 0 end do h 1 - h! end
                    rip h inl-nth i0 != if 0 ret end
                    h g_hide! rip h frame-line
                    # (the lines of words inlined from other files are stepped through)
                    l0 != swap f0 == and ret
                end
                h g_hide! 1 ret
            end
            begin
                rip h inl-nth i0 != if break end
                rip h frame-line l0 != swap f0 != or if break end
                h 0 == if 0 ret end
                h 1 - h!
            again
            h g_hide! 1
        end
    end
end

#stepper [* | mode] -> [*]
# step, next or finish.
word stepper
    wt-look-off
    let mode in
        mode Mode.finish == if "finish" else "step" end reason
        g_lines @ not mode Mode.finish != and if
            "no line table (built without --debug): stepi goes an instruction" say ret
        end
        # (at the call of a macro: into it)
        mode Mode.step == g_hide @ 0 > and if -1 g_hide+! frames-old rip show-place ret end
        rip g_hide @ frame-line rip g_hide @ inl-nth
        g_lines @ if g_lines @ rip elf_line_find else -1 end
        dup 0 >= if g_lines @ swap elf_line_row 2drop else drop -1 end
        rsp
        let f0 l0 i0 a0 s0 in
            begin
                rip rsp
                let r1 s1 in
                    step-insn
                    dup Stop.trap != if
                        # (another thread is at a breakpoint)
                        Stop.other == if report-bp end
                        g_pid @ if rip show-place end ret
                    end
                    drop
                    r1 s1 call-taken? if
                        mode Mode.step != rip line-of nip 0 == or if
                            rsp peek s1 run-until not if ret end
                        end
                    end
                end
                mode Mode.finish == if
                    rsp s0 > i0 0 >= if rsp s0 >= rip i0 inl-in? not and or end if
                        "Run till exit" say rip inl-starts g_hide! rip show-place ret
                    end
                elif rip row-start? if
                    # (back where it was, a loop's next time, or returned to the caller)
                    rip a0 == rsp s0 > or if rip inl-starts g_hide! rip show-place ret end
                    mode i0 f0 l0 arrived? if rip show-place ret end
                end
                # (a breakpoint in a macro stepped over)
                rip bp-hit 0 >= if report-bp rip show-place ret end
            again
        end
    end
end

# ---------------------------------------------------------------------------
#  Commands
# ---------------------------------------------------------------------------

global g_places                 # where a breakpoint goes: 2 cells each, the address and its g_hide

# ---------------------------------------------------------------------------
#  Frames
# ---------------------------------------------------------------------------

#frames-old [*] -> [*]
# The program goes on: its frames are to be looked for again.
word frames-old g_frames @ da_clear g_frames! 0 g_frame! end

#frame-count [*] -> [* | n]
word frame-count g_frames @ da_len 4 / end

#frame-addr [* | i] -> [* | address]
word frame-addr g_frames @ swap 4 * da_get end

#frame-hide [* | i] -> [* | n]
word frame-hide g_frames @ swap 4 * 1 + da_get end

#frame-rbp [* | i] -> [* | x]
word frame-rbp g_frames @ swap 4 * 2 + da_get end

#frame-r13 [* | i] -> [* | x]
word frame-r13 g_frames @ swap 4 * 3 + da_get end

#frames-add [*, address, hide:int, rbp | r13] -> [*]
# The frames of the code at the address: the macros it is in, without the
# first hide, and the word.
word frames-add
    let a h bp rp in
        begin
            g_frames @ a da_push h da_push bp da_push rp da_push g_frames!
            a h inl-nth 0 < if ret end
            h 1 + h!
        again
    end
end

#caller-regs [*, address, rbp | r13] -> [*, rbp | r13]
# What the word the code at the address is of was called with: its first
# with or let frame has the rbp and ends where r13 was; with none, what its
# loops keep there is under it.
word caller-regs
    let a bp rp in
        g_inl @ a elf_block_at nip nip
        let n in
            n 0xffff band 0 == if bp rp n 16 shr 8 * + ret end
            n 0xffff band 1 - for bp peek bp! end
            bp peek bp 8 +
        end
    end
end

#frames-find [*] -> [*]
# The frames, found once at each stop: the code's, then those of each
# return address on the native stack (L2 words keep only those there) that is
# in the program's code.
word frames-find
    g_pid @ not frame-count or if ret end
    rip g_hide @ R_RBP reg R_R13 reg frames-add
    rip R_RBP reg R_R13 reg rsp
    let a bp rp p in
        while p g_base_rsp @ < frame-count 64 < and p rsp - 0x100000 < and do
            p peek
            let v in
                v g_text_lo @ >= v g_text_hi @ < and if
                    a bp rp caller-regs rp! bp!
                    v 1 - a!
                    a 0 bp rp frames-add
                end
            end
            p 8 + p!
        end
    end
end

# ---------------------------------------------------------------------------
#  Values
# ---------------------------------------------------------------------------

# Text of an expression ("...") has addresses from here on
const LITERALS 0x4000000000000000

global g_lits                   # that text (a strbuf)
global g_why_not                # why an expression has no value (a strbuf; empty: it has)
global g_ev                     # its stack (a dyn_arr), and how many of the program's cells are under it
global g_ev_base
global g_ev_type                # the type of the value on top (0: a number),
global g_ev_mem                 # which is at the address on top
global g_at                     # where the value on top was read (address, bytes; 0 bytes: nowhere)
global g_atn

#cannot [*, addr | len] -> [*]
# The expression has no value: why (the first reason stays).
word cannot
    g_why_not @ strbuf_len if 2drop else g_why_not @ rot rot strbuf_append g_why_not! end
end

#cell-at [* | address] -> [*, cell | ok]
# The cell there (ok 0: it cannot be read).
word cell-at
    let a in
        a LITERALS >= a LITERALS g_lits @ strbuf_len + <= and if
            a LITERALS - g_lits @ strbuf_len 8 - > if 0 0 ret end
            g_lits @ strbuf_data a LITERALS - + @ 1 ret
        end
        g_cell @ 0 !
        PT_PEEKDATA g_tid @ a g_cell @ pt 0 == g_cell @ @ swap
    end
end

#mem-load [*, address:int | size] -> [*, cell | ok]
# The size bytes there (8 at most), as a number without a sign.
word mem-load
    let a n in
        # (one at the end of a page: from the cell it ends in)
        a 4095 band 4088 > n 8 < and if a n + 8 - else a end
        let c in
            c cell-at not if 0 ret end
            a c - 8 * shr
            n 8 < if 1 n 8 * shl 1 - band end 1
        end
    end
end

#sign [*, x | size] -> [* | x]
# The number of that many bytes with its sign.
word sign
    let x n in
        n 8 >= if x ret end
        x 64 n 8 * - shl 64 n 8 * - sar
    end
end

#read-text [*, address | len] -> [*, addr | len]
# The program's bytes there (4096 at most, fewer when they cannot be read):
# a new string.
word read-text
    let a n in
        n 0 max 4096 min n!
        n strbuf_new
        n for i in
            a i + 1 mem-load not if drop break end
            strbuf_append_char
        end
        strbuf_detach
    end
end

#hex-to [*, sb | x] -> [* | sb]
word hex-to swap "0x" strbuf_append swap int>hex strbuf_append end

# How values are shown: structs three deep, ten of a list, a line's length.
global g_show                   # (a TypeShow)
global g_types                  # the types shown so far: each one's type and its table (3
                                # cells: the type, the table, and the record in it)
global g_added                  # while a table is made: its types, and where they are in it

#show-start [*] -> [*]
word show-start
    TypeShow.size alloc as TypeShow dup g_show!
    let h:TypeShow in &mem-load h.read! 3 h.depth! 10 h.items! 400 h.width! 1 h.text! end
    16 da_new g_types! 16 da_new g_added!
end

#members-of [* | first] -> [* | n]
# How many members there are from the first on.
word members-of
    ElfType.size alloc
    let at f in
        0
        begin g_inl @ f at elf_field at! at 0 == if break end 1 + again
        f ElfType.size free
    end
end

#shown-form [* | kind] -> [* | form]
# typetable.sl's form of a type of this kind (0: none).
word shown-form
    match
        [ELF_T_STRUCT] => TF_STRUCT [ELF_T_ENUM] => TF_ENUM [ELF_T_BITS] => TF_BITS [ELF_T_VARIANT] => TF_VARIANT
        [_] => 0
    end
end

#type-add [*, b:TypeBuilder, type | case] -> [* | t]
# The struct, enum, set of bits or variant in the table, with the types its
# members hold (case: it is a variant's case).
word type-add
    ElfType.size alloc ElfType.size alloc
    let b ty case t:ElfType f:ElfType in
        defer t ElfType.size free f ElfType.size free end
        g_added @ da_len 2 / for i in
            g_added @ i 2 * da_get ty == if g_added @ i 2 * 1 + da_get ret end
        end
        g_inl @ t ty elf_type drop
        b t.name@ t.name_len@ case if TF_CASE else t.kind@ shown-form end t.size@ 8 t.first@ members-of tt_add
        let r in
            g_added @ ty da_push r da_push g_added!
            t.first@ 0
            let at i in
                begin
                    g_inl @ f at elf_field at!
                    at 0 == if break end
                    t.kind@ ELF_T_STRUCT == if b r i f case field-add else
                        t.kind@ ELF_T_VARIANT == if f.of@ case-of else 0 end
                        let c in
                            b r i f.name@ f.name_len@ "" TM_NONE c if b c 1 type-add else 0 end -1 0 f.offset@ tt_member!
                        end
                    end
                    i 1 + i!
                again
            end
            r
        end
    end
end

#case-of [* | type] -> [* | type]
# The struct of a case; 0 when it has no fields.
word case-of
    ElfType.size alloc
    let ty t:ElfType in
        g_inl @ t ty elf_type drop
        t.first@ members-of if ty else 0 end
        t ElfType.size free
    end
end

#field-add [*, b, r, i, f:ElfType | case] -> [*]
# A struct's field in the table, the i-th of the type r.
word field-add
    ElfType.size alloc ElfType.size alloc
    let b r i f:ElfType case e:ElfType to_:ElfType in
        defer e ElfType.size free to_ ElfType.size free end
        g_inl @ e f.of@ elf_type drop
        # (what it, or an array's element, is: its type, name and what it holds)
        f.of@ -1 0 e.size@
        let ty n of bytes in
            e.kind@ ELF_T_ARRAY == if
                e.count@ n! e.of@ ty! g_inl @ e ty elf_type drop e.size@ bytes!
                e.name@ e.name_len@ "byte" streq if
                    b r i f.name@ f.name_len@ "" TM_BYTES 0 -1 n f.offset@ tt_member! ret
                end
            end
            "" let suffix sn in
                e.kind@ match
                    [ELF_T_STRUCT] => ty of! TM_STRUCT
                    [ELF_T_ENUM] => ty of! TM_TYPE
                    [ELF_T_BITS] => ty of! TM_TYPE
                    [ELF_T_FLOAT] => TM_FLOAT
                    [ELF_T_INT] => TM_INT
                    [ELF_T_PTR] =>
                        g_inl @ to_ e.of@ elf_type drop
                        to_.kind@ ELF_T_VARIANT == to_.kind@ ELF_T_STRUCT == case and or if e.of@ of! TM_TYPE
                        else to_.name@ if "*" sn! suffix! end TM_PTR end
                        to_.name@ to_.name_len@ e.name_len! e.name!
                    [_] => TM_UINT
                end
                let what in
                    of if b of 0 type-add of! end
                    e.name@ e.name_len@ suffix sn str_cat
                    let ka kn in
                        b r i f.name@ f.name_len@ ka kn what of n bytes f.offset@ tt_member!
                        ka kn str_free
                    end
                end
            end
        end
    end
end

#typed-to [*, sb:ptr, v:any | type:ptr] -> [* | sb]
# A struct's or a variant's address, an enum's or a set of bits' number, as
# typetable.sl writes it: Point(x: 1, y: 2), Color.red.
word typed-to
    let sb v ty in
        g_types @ da_len 3 / for i in
            g_types @ i 3 * da_get ty == if sb v g_types @ i 3 * 2 + da_get g_show @ type_show ret end
        end
        g_added @ da_clear g_added!
        tt_new
        let b in
            b ty 0 type-add drop
            b tt_done
            let table in g_types @ ty da_push table da_push table 0 tt_at da_push g_types! end
        end
        sb v g_types @ da_last g_show @ type_show
    end
end

#text-at-to [*, sb, address | len] -> [* | sb]
# The program's text there, quoted.
word text-at-to
    let sb a n in
        n 0 < n 0x7fffffff > or if sb "<" strbuf_append n strbuf_append_int " bytes at " strbuf_append a hex-to ">" strbuf_append ret end
        sb a n g_show @ type_show_text not if "<cannot read " strbuf_append a hex-to ">" strbuf_append end
    end
end

#text-names? [*, name, name_len, next | next_len] -> [* | flag]
# The names say that the first is a text's address and the one after it its
# length: ptr len, ptr n, name name_len, name name_n, name_addr name_len, addr2 len2.
word text-names?
    let xa xn ya yn in
        ya yn "len" streq ya yn "n" streq or if 1 ret end
        # (addr2 len2)
        xn 5 == yn 4 == and if
            xa 4 "addr" streq ya 3 "len" streq and xa 4 + u8@ ya 3 + u8@ == and if 1 ret end
        end
        ya yn "_len" strip_suffix dup not if drop "_n" strip_suffix end
        let ba bn found in
            found ba bn xa xn streq xa xn "_addr" strip_suffix drop ba bn streq or and
        end
    end
end

#text-there? [*, address | len] -> [* | flag]
# The bytes there are a text's: they can be read and printed (the first 128 looked at).
word text-there?
    let a n in
        n 1 < n 0x7fffffff > or if 0 ret end
        # (how many bytes of a character are still to come)
        0 let more in
            n 128 min for i in
                a i + 1 mem-load not if drop 0 ret end
                let c in
                    more if c 0xc0 band 0x80 != if 0 ret end more 1 - more!
                    elif c 128 < if c 32 < c 9 != and c 10 != and c 13 != and c 27 != and c 127 == or if 0 ret end
                    elif c 0xc2 < c 0xf4 > or if 0 ret
                    elif c 0xe0 < if 1 more!
                    elif c 0xf0 < if 2 more!
                    else 3 more! end
                end
            end
            more 0 == n 128 > or
        end
    end
end

#cell-to [*, sb, x | type] -> [* | sb]
# A value as text: a number, an address, a float, what the address of a
# struct or a variant has, an enum's name.
word cell-to
    let sb x ty in
        ElfType.size alloc
        let t:ElfType in
            defer t ElfType.size free end
            g_inl @ t ty elf_type not if sb x strbuf_append_int ret end
            t.kind@ match
                [ELF_T_FLOAT] => sb x f>str_short strbuf_append
                [ELF_T_ENUM] => sb x ty typed-to
                [ELF_T_BITS] => sb x ty typed-to
                [ELF_T_PTR] =>
                    t.of@
                    let of in
                        g_inl @ t of elf_type drop
                        t.kind@ ELF_T_VARIANT == t.kind@ ELF_T_STRUCT == or if sb x of typed-to
                        else
                            t.kind@ ELF_T_CHAR == x 0 != and if sb x -1 g_show @ type_show_text if ret end drop end
                            sb x hex-to
                        end
                    end
                [_] => sb x strbuf_append_int
            end
        end
    end
end

#field-to [*, sb, address | type] -> [* | sb]
# A value of the type at the address, as text.
word field-to
    let sb a ty in
        ElfType.size alloc ElfType.size alloc
        let t:ElfType f:ElfType in
            defer t ElfType.size free f ElfType.size free end
            g_inl @ t ty elf_type not if sb "?" strbuf_append ret end
            t.kind@ ELF_T_STRUCT == t.name@ t.name_len@ "str" streq and if
                a 8 mem-load a 8 + 8 mem-load
                let n k1 p k2 in k1 k2 and if sb p n text-at-to else sb "?" strbuf_append end end ret
            end
            t.kind@ ELF_T_STRUCT == if sb a ty typed-to ret end
            t.kind@ ELF_T_ARRAY == if
                t.count@ t.of@ g_inl @ f t.of@ elf_type drop f.size@
                let n of size in
                    f.name@ f.name_len@ "byte" streq if sb "<" strbuf_append n strbuf_append_int " bytes>" strbuf_append ret end
                    sb "[" strbuf_append
                    n 0 max g_show @ as TypeShow TypeShow.items@ min for i in
                        i if ", " strbuf_append end
                        a i size * + of field-to
                    end
                    n g_show @ as TypeShow TypeShow.items@ > if ", ..." strbuf_append end
                    "]" strbuf_append ret
                end
            end
            a t.size@ 1 max 8 min mem-load not if drop sb "<cannot read " strbuf_append a hex-to ">" strbuf_append ret end
            t.kind@ ELF_T_INT == if t.size@ sign end
            t.kind@ ELF_T_FLOAT == t.size@ 4 == and if g_cell @ swap over over u32! drop f32@ end
            let x in sb x ty cell-to end
        end
    end
end

# ---------------------------------------------------------------------------
#  Locals
# ---------------------------------------------------------------------------

#expr-value [*, addr, len, rbp | r13] -> [*, x | kind]
# A DWARF expression as l2s writes them, computed: kind 1 x is an address,
# 2 the value, 0 none.
word expr-value
    let p n bp rp in
        p n + 16 da_new 1
        let stop st kind in
            while p stop < do
                p u8@ p 1 + p!
                let op in
                    op 0x76 == op 0x7d == or if
                        p 16 sleb_decode p + p!
                        op 0x76 == if bp else rp end + st swap da_push st!
                    elif op 0x11 == if p 16 sleb_decode p + p! st swap da_push st!
                    elif op 0x06 == if st da_pop peek da_push st!
                    elif op 0x22 == op 0x1c == or if
                        st da_pop let b in da_pop b op 0x22 == if + else - end da_push st! end
                    elif op 0x9f == if 2 kind!
                    else st da_free 0 0 ret end
                end
            end
            st da_len if st da_last kind else 0 0 end
            st da_free
        end
    end
end

#frame-locals [*] -> [*, first | count]
# The locals that the frame looked at sees (elf_local's numbers).
word frame-locals
    frames-find
    g_frame @ frame-count >= if 0 0 ret end
    g_inl @ g_frame @ frame-addr elf_block_at drop
end

#local-place [* | i] -> [*, x | kind]
# A local's address (kind 1) or value (2; a loop's index), in the frame
# looked at; 0 when it is not known.
word local-place
    let i in
        g_inl @ i elf_local_expr g_frame @ frame-rbp g_frame @ frame-r13 expr-value
        let x k in
            # (an index is less than its count)
            k 2 == x 0 < x 0x10000000000 > or and if 0 0 else x k end
        end
    end
end

#local-cell [* | i] -> [*, x | ok]
# The cell a local has.
word local-cell
    local-place let x k in k 1 == if x 8 mem-load else x k end end
end

#local-text [*, sb | i] -> [*, sb | done]
# A local that has a text's address, the local beside it its length: the text.
word local-text
    let sb i in
        frame-locals let first c in
            2 for k in
                i k if 1 - else 1 + end let j in
                    j first < j first c + >= or if continue end
                    g_inl @ i elf_local_name g_inl @ j elf_local_name text-names? not if continue end
                    i local-cell j local-cell let a ka n kn in
                        ka kn and if a n text-there? else 0 end if sb a n text-at-to 1 ret end
                    end
                end
            end
        end
        sb 0
    end
end

#local-to [*, sb | i] -> [* | sb]
# A local's value as text.
word local-to
    let sb i in
        sb i local-text if ret end drop
        i local-place
        let x k in
            k 0 == if sb "?" strbuf_append ret end
            k 2 == if sb x strbuf_append_int ret end
            ElfType.size alloc
            let t:ElfType in
                defer t ElfType.size free end
                g_inl @ i elf_local_type
                let ty in
                    g_inl @ t ty elf_type drop
                    t.kind@ ELF_T_PTR == if
                        x 8 mem-load not if drop sb "?" strbuf_append ret end
                        let v in sb v ty cell-to end ret
                    end
                    sb x ty field-to
                end
            end
        end
    end
end

#cmd-locals [*] -> [*]
word cmd-locals
    frame-locals
    let first n in
        n 0 == if "no locals here" say ret end
        n for i in
            g_inl @ first i + elf_local_name put " = " put
            64 strbuf_new first i + local-to dup strbuf_str say strbuf_free
        end
    end
end

# ---------------------------------------------------------------------------
#  Expressions
# ---------------------------------------------------------------------------

#ev-push [* | x] -> [*]
word ev-push g_ev @ swap da_push g_ev! 0 g_ev_type! 0 g_ev_mem! 0 g_atn! end

#ev-pop [*] -> [* | x]
word ev-pop
    g_ev @ da_len 0 == if "the data stack has no more cells" cannot 0 ret end
    g_ev @ da_pop swap g_ev!
end

#ev-load [*, address, size | signed] -> [*]
# What is there pushed.
word ev-load
    let a n s in
        a n mem-load
        let x ok in
            ok not if "cannot read 0x" a int>hex str_cat 2dup cannot str_free end
            s if x n sign else x end ev-push
            a g_at! n g_atn!
        end
    end
end

const BINARIES "+ - * / % == != < > <= >= and or band bor bxor shl shr sar f+ f- f* f/ f< f>"
const SHUFFLES "dup drop swap over nip rot not neg 2dup 2drop"
const LOADS "@ c@ u8@ i8@ u16@ i16@ u32@ i32@ f64@ f32@"

#word-index [*, words, words_len, addr | len] -> [* | i]
# Where the word is in the list (-1: it is not).
word word-index
    let wa wn a n in
        wa wn split_ws
        let sl in sl a n strlist_index_of sl strlist_free end
    end
end

#ev-binary [* | i] -> [*]
# The i-th of BINARIES.
word ev-binary
    ev-pop ev-pop swap
    let i a b in
        i 3 == i 4 == or b 0 == and if "a division by 0" cannot 0 ev-push ret end
        a b i
        match
            [0] => + [1] => - [2] => * [3] => / [4] => % [5] => == [6] => != [7] => < [8] => > [9] => <= [10] => >=
            [11] => and [12] => or [13] => band [14] => bor [15] => bxor [16] => shl [17] => shr [18] => sar
            [19] => f+ [20] => f- [21] => f* [22] => f/ [23] => f< [_] => f>
        end
        ev-push
        i 19 >= i 22 <= and if -1 g_ev_type! end
    end
end
wrapping

#ev-shuffle [* | i] -> [*]
# The i-th of SHUFFLES.
word ev-shuffle
    match
        [0] => ev-pop dup ev-push ev-push
        [1] => ev-pop drop
        [2] => ev-pop ev-pop swap ev-push ev-push
        [3] => ev-pop ev-pop dup ev-push swap ev-push ev-push
        [4] => ev-pop ev-pop drop ev-push
        [5] => ev-pop ev-pop ev-pop swap ev-push swap ev-push ev-push
        [6] => ev-pop not ev-push
        [7] => ev-pop 0 swap - ev-push
        [8] => ev-pop ev-pop let b a in a ev-push b ev-push a ev-push b ev-push end
        [_] => ev-pop ev-pop 2drop
    end
end

#ev-read [* | i] -> [*]
# The i-th of LOADS.
word ev-read
    let i in
        i 8 == if ev-pop 8 0 ev-load -1 g_ev_type! ret end
        i 9 == if ev-pop 4 0 ev-load ev-pop g_cell @ over u32! drop g_cell @ f32@ ev-push -1 g_ev_type! ret end
        i 0 == if ev-pop 8 0 ev-load ret end
        i 1 == if ev-pop 1 0 ev-load ret end
        ev-pop i 2 / 1 - 1 swap shl i 1 band ev-load
    end
end

#local-named [*, addr | len] -> [* | i]
# The local of that name that the frame sees, or -1.
word local-named
    let a n in
        g_tr_items @ if
            g_tr_items @ da_len for i in g_tr_items @ i da_get let it:TrItem in it.name@ it.name_len@ a n streq if TR_LOCAL i + ret end end end
            -1 ret
        end
        frame-locals
        let first c in
            c for i in g_inl @ first i + elf_local_name a n streq if first i + ret end end
        end
        -1
    end
end

#ev-local [*, i | alone] -> [*]
# A local's value; the address of a with's (alone: its value).
word ev-local
    let i alone in
        i TR_LOCAL >= if i tr-ev-item ret end
        i local-place
        let x k in
            k 0 == if "the value of " g_inl @ i elf_local_name str_cat " is not known here" str_cat cannot 0 ev-push ret end
            k 2 == if x ev-push ret end
            ElfType.size alloc
            let t:ElfType in
                defer t ElfType.size free end
                g_inl @ i elf_local_type
                let ty in
                    g_inl @ t ty elf_type drop
                    t.name@ t.name_len@ "cell" streq alone not and if x ev-push ret end
                    t.kind@ ELF_T_STRUCT == if x 8 + 8 0 ev-load x 8 0 ev-load ty g_ev_type! ret end
                    x 8 0 ev-load ty g_ev_type!
                end
            end
        end
    end
end

#ev-field [*, i, addr | len] -> [*]
# NAME.FIELD... on local i, a struct's address: the path after the name's
# dot, with an @ or @[] (the index under it) at its end or without: the
# field's value.
word ev-field
    let i a n in
        ElfType.size alloc ElfType.size alloc
        let t:ElfType f:ElfType in
            defer t ElfType.size free f ElfType.size free end
            i 1 ev-local ev-pop
            let at in
                i TR_LOCAL >= if
                    g_inl @ t g_tr_items @ i TR_LOCAL - da_get TrItem.type@ elf_type drop
                else
                    g_inl @ t g_inl @ i elf_local_type elf_type drop
                    g_inl @ t t.of@ elf_type drop
                end
                a n "@[]" strip_suffix
                let elem in
                    n! a!
                    a n "@" strip_suffix drop n! a!
                    a n 46 split_char
                    let path in
                        defer path strlist_free end
                        path strlist_len for k in
                            t.kind@ ELF_T_STRUCT != if "no struct has the field " path k strlist_get str_cat cannot 0 ev-push ret end
                            t.first@ 0
                            let next found in
                                while next found not and do
                                    g_inl @ f next elf_field next!
                                    next if f.name@ f.name_len@ path k strlist_get streq found! end
                                end
                                found not if "no field " path k strlist_get str_cat cannot 0 ev-push ret end
                            end
                            at f.offset@ + at!
                            f.of@
                            let of in g_inl @ t of elf_type drop of f.of! end
                        end
                    end
                    f.of@
                    let ty in
                        elem t.kind@ ELF_T_ARRAY == and if
                            t.of@ ty! g_inl @ t ty elf_type drop
                            ev-pop t.size@ * at + at!
                        end
                        t.kind@ ELF_T_STRUCT == t.kind@ ELF_T_ARRAY == or if
                            at ev-push ty g_ev_type! 1 g_ev_mem! at g_at! t.size@ g_atn! ret
                        end
                        at t.size@ t.kind@ ELF_T_INT == ev-load
                        t.kind@ ELF_T_FLOAT == if
                            t.size@ 4 == if ev-pop g_cell @ over u32! drop g_cell @ f32@ ev-push end
                            -1 g_ev_type!
                        else ty g_ev_type! end
                    end
                end
            end
        end
    end
end

#global-named [*, addr | len] -> [*, address | found]
# The program's global (NAME_global is its label).
word global-named
    "_global" str_cat
    let a n in
        defer a n str_free end
        g_elf @ a n elf_sym_find dup if ret end 2drop
        "w_" a n str_cat
        let wa wn in
            g_elf @ elf_sym_count for i in
                g_elf @ i elf_sym_name
                let sa sn in
                    sa sn "_global" ends_with? sa sn 95 index_of_byte sn 7 - < and if
                        "w_" sa sn str_cat 2dup elf_word_name
                        let ea en in
                            str_free ea en a n streq ea en str_free
                        end
                        if wa wn str_free g_elf @ i elf_sym_value 1 ret end
                    end
                end
            end
            wa wn str_free
        end
        0 0
    end
end

#ev-word [*, addr, len | alone] -> [*]
# A word of an expression (alone: nothing takes what it leaves).
word ev-word
    let a n alone in
        a n parse_int if ev-push ret end drop
        n 3 == if a u8@ 39 == a 2 + u8@ 39 == and else 0 end if a 1 + u8@ ev-push ret end
        a u8@ 34 == n 1 > and if
            g_lits @ strbuf_len LITERALS +
            let at in
                # (and zeros: cells are read from it)
                g_lits @ a 1 + n 2 - strbuf_append 8 strbuf_append_zeros g_lits!
                at ev-push n 2 - ev-push -2 g_ev_type!
            end
            ret
        end
        a n local-named dup 0 >= if alone ev-local ret end drop
        # (&NAME: the address of the local's cell)
        n 1 > if a u8@ '&' == else 0 end if
            a 1 + n 1 - local-named
            let i in
                i 0 >= i TR_LOCAL < and if
                    i local-place let x k in k 1 == if x ev-push ret end end
                    "no address here for " a n str_cat cannot 0 ev-push ret
                end
            end
        end
        a n 46 index_of_byte
        let d in
            d 0 > if
                a d local-named
                let i in i 0 >= if i a d + 1 + n d - 1 - ev-field ret end end
            end
        end
        BINARIES a n word-index dup 0 >= if ev-binary ret end drop
        SHUFFLES a n word-index dup 0 >= if ev-shuffle ret end drop
        LOADS a n word-index dup 0 >= if ev-read ret end drop
        a n "streq" streq if
            ev-pop ev-pop ev-pop ev-pop
            let bn b an_ a_ in
                an_ bn != if 0 ev-push ret end
                a_ an_ read-text b bn read-text
                let xa xn ya yn in
                    xa xn ya yn streq xn an_ 4096 min == and ev-push
                    xa xn str_free ya yn str_free
                end
            end
            ret
        end
        a n global-named if alone if 8 0 ev-load else ev-push end ret end drop
        a u8@ 48 >= a u8@ 57 <= and a u8@ 45 == or if a n str>float if ev-push -1 g_ev_type! ret end drop end
        "unknown word '" a n str_cat "' (print has some of L2's words: see help)" str_cat 2dup cannot str_free
    end
end

#expr-words [*, addr | len] -> [* | sl]
# Its words, a "text" one of them with its quotes.
word expr-words
    let a n in
        strlist_new 0
        let sl i in
            begin
                while i n < if a i + u8@ 33 < else 0 end do i 1 + i! end
                i n >= if break end
                i a i + u8@ 34 ==
                let from text in
                    i 1 + i!
                    text if
                        while i n < if a i + u8@ 34 != else 0 end do i 1 + i! end
                        i 1 + n min i!
                    else
                        while i n < if a i + u8@ 32 > else 0 end do i 1 + i! end
                    end
                    sl a from + i from - strlist_push sl!
                end
            again
            sl
        end
    end
end

#eval [*, addr | len] -> [* | ok]
# The expression run on a copy of the program's data stack (g_ev; its top
# 64 cells), in the frame looked at.  0: why not is in g_why_not.
word eval
    g_tr_items @ not if frames-find end
    g_why_not @ strbuf_reset drop g_lits @ strbuf_reset drop g_ev @ da_clear g_ev!
    # (l2 trace's: the names of a word's effect, nothing under them)
    R_R12 reg g_tr_items @ if dup else g_dtop @ end
    let t b in
        b t - 8 / 0 max 64 min
        let k in k for i in k i - 1 - 8 * t + peek ev-push end end
    end
    g_ev @ da_len g_ev_base!
    expr-words
    let sl in
        sl strlist_len for i in
            g_why_not @ strbuf_len 0 == if sl i strlist_get i 1 + sl strlist_len == ev-word end
        end
        sl strlist_len 0 == if "nothing to compute" cannot end
        sl strlist_free
    end
    g_why_not @ strbuf_len 0 ==
end

#eval-cell [*, addr | len] -> [*, x | ok]
# The cell the expression leaves on top.
word eval-cell
    eval not if 0 0 ret end
    g_ev @ da_len 0 == if "it leaves nothing" cannot 0 0 ret end
    g_ev @ da_last 1
end

#top-to [* | sb] -> [* | sb]
# The value on top of the expression's stack.
word top-to
    g_ev @ da_last g_ev_type @
    let sb x ty in
        ty -1 == if sb x f>str_short strbuf_append ret end
        g_ev_mem @ if sb x ty field-to ret end
        sb x ty cell-to
    end
end

#eval-to [*, sb, addr | len] -> [*, sb | ok]
# The expression's value as text: the cells it leaves over the program's (or
# the top one).
word eval-to
    # (a name alone that is a text's address: the text)
    2dup trim local-named dup 0 >= if
        let sb a n i in sb i local-text if 1 ret end a n end
    else drop end
    eval
    let sb ok in
        ok not if sb 0 ret end
        g_ev @ da_len g_ev_base @ -
        let n in
            n 0 <= if g_ev @ da_len if sb top-to 1 else sb "it leaves nothing" cannot 0 end ret end
            # (a str: its text)
            n 2 >= g_ev_type @ 0 != and if g_ev_type @ -2 == if 1 else
                ElfType.size alloc
                let t:ElfType in g_inl @ t g_ev_type @ elf_type drop t.kind@ ELF_T_STRUCT == g_ev_mem @ not and t ElfType.size free end
            end else 0 end
            let str in
                n str if 2 else 1 end - for i in
                    sb g_ev @ g_ev_base @ i + da_get strbuf_append_int " " strbuf_append sb!
                end
                str if sb g_ev @ dup da_len 2 - da_get g_ev @ da_last text-at-to 1 ret end
                sb top-to 1
            end
        end
    end
end

#print-expr [*, addr | len] -> [*]
# Its value, or why it has none, said.
word print-expr
    64 strbuf_new rot rot eval-to
    let sb ok in
        ok if sb strbuf_str say else g_why_not @ strbuf_str say end
        sb strbuf_free
    end
end

#cmd-print [*, addr | len] -> [*]
word cmd-print trim dup if print-expr else 2drop "print EXPR: a local's name, `p.x@`, `n 3 >` ..." say end end

#show-watches [*] -> [*]
word show-watches
    g_watches @ strlist_len for i in
        g_watches @ i strlist_get 2dup put " = " put print-expr
    end
end

#cmd-watch [*, addr | len] -> [*]
# One more expression shown at each stop (none given: they are shown now).
word cmd-watch
    trim
    dup 0 == if 2drop g_pid @ if show-watches end ret end
    str_copy
    let a n in
        g_watches @ a n strlist_push g_watches!
        g_ctl @ not if
            g_pid @ if a n put " = " put a n print-expr else "watch " put g_watches @ strlist_len say-int ": " put a n say end
        end
    end
end

#cmd-unwatch [*, addr | len] -> [*]
# Expression N (from 1) no longer shown, or none of them.
word cmd-unwatch
    trim
    dup 0 == if 2drop g_watches @ strlist_free strlist_new g_watches! ret end
    parse_int not if drop "unwatch N" say ret end
    let n in
        n 1 < n g_watches @ strlist_len > or if "no watch " put n say-int "" say ret end
        strlist_new
        g_watches @ strlist_len for i in
            i 1 + n != if g_watches @ i strlist_get strlist_push end
        end
        g_watches @ strlist_free g_watches!
    end
end

#cmd-frame [*, addr | len] -> [*]
# The frame N of where looked at.
word cmd-frame
    trim parse_int not if drop "frame N (where lists them)" say ret end
    frames-find
    let n in
        n 0 < n frame-count >= or if "no frame " put n say-int "" say ret end
        n g_frame!
        "#" put n say-int "  " put n frame-addr n frame-hide show-frame
        n frame-addr n frame-hide frame-line
        let f l in l if g_ctl @ not if f l show-line end g_cur_file f ! g_cur_line l ! end end
    end
end

#main-file [*] -> [* | file]
# The file main is in (0: none known).
word main-file
    g_elf @ "w_main" elf_sym_find not if drop 0 ret end
    line-of drop
end

#place-add [*, address | hide] -> [*]
word place-add let a h in g_places @ a da_push h da_push g_places! end end

#file-is? [*, file, name | name_len] -> [* | flag]
# The file's path ends with the name.
word file-is?
    let f fa fn in
        f file-name
        let na nn in
            na nn fa fn streq
            na nn fa fn ends_with? fn nn < and if
                na nn fn - 1 - + u8@ 47 == or
            end
        end
    end
end

#line-hide [*, address, file | line] -> [* | hide]
# How many of the expansions starting at the address are left out for it to
# be at that line.
word line-hide
    let a f l in
        a inl-starts 1 + upto
            let h in
                a h frame-line l == swap f == and if h ret end
            end
        end
        0
    end
end

#find-line [*, file_addr, file_len | line] -> [*]
# The places of a line of a file (its path ending with the name; the first
# line from LINE on that has code): its first code in words, and that of
# each expansion with the line.
word find-line
    let fa fn l in
        0x7fffffffffffffff
        let best in
            2 upto
                let round in
                    g_lines @ elf_line_count upto
                        let i in
                            g_lines @ i elf_line_end? not if
                                g_lines @ i elf_line_row
                                let ra rf rl in
                                    round 0 == if
                                        rl l >= rl best < and if rf fa fn file-is? if rl best! end end
                                    elif rl best == rf fa fn file-is? and if
                                        ra rf rl line-hide
                                        let h in ra h ra h inl-nth place-new? if ra h place-add end end
                                    end
                                end
                            end
                        end
                    end
                end
            end
        end
    end
end

#place-new? [*, address, hide | expansion] -> [* | flag]
# No place of the expansion (-1: of words) is there yet.
word place-new?
    let a h inl in
        g_places @ da_len 2 / upto
            2 *
            let k in
                g_places @ k da_get g_places @ k 1 + da_get inl-nth inl == if 0 ret end
            end
        end
        1
    end
end

#find-word [*, addr | len] -> [* | address]
# A word's code (its w_ label's, else a symbol of that name), or -1.
word find-word
    let a n in
        g_syms @ da_len upto
            let k in
                g_names @ k strlist_get a n streq if
                    g_elf @ g_syms @ k da_get elf_sym_name "wr_" starts_with? not if
                        g_elf @ g_syms @ k da_get elf_sym_value ret
                    end
                end
            end
        end
        -1
    end
end

#find-macro [*, addr | len] -> [*]
# The places of a macro: where each of its expansions starts.
word find-macro
    let a n in
        g_inl @ elf_inline_count upto
            let i in
                g_inl @ i elf_inline_name a n streq if
                    g_inl @ i elf_inline_range drop
                    let at in
                        0 while at over inl-nth dup i != swap 0 >= and do 1 + end
                        at swap place-add
                    end
                end
            end
        end
    end
end

#spec-places [*, addr | len] -> [*]
# A breakpoint's places, in g_places: WORD, a macro's name, FILE:LINE or
# LINE.
word spec-places
    g_places @ da_clear g_places!
    let a n in
        a n parse_int if
            g_cur_file @ dup 0 == if drop main-file end
            dup 0 == if 2drop ret end
            file-name rot find-line ret
        end
        drop
        a n ":" last_index_of
        let c in
            c 0 > if
                a c + 1 + n c - 1 - parse_int if
                    g_lines @ not if drop ret end
                    a c rot find-line ret
                end
                drop
            end
        end
        a n find-word
        dup 0 < if drop a n find-macro else dup inl-starts place-add end
    end
end

#bps-make [*, cond | cond_len] -> [* | number]
# A breakpoint at the places in g_places ("": without a condition).
word bps-make
    let ca cn in
        1 g_bpn+!
        cn if g_conds @ g_bpn @ da_push ca cn str_copy let xa xn in xa da_push xn da_push end g_conds! end
        g_places @ da_len 2 / upto
            2 * let k in g_places @ k da_get g_bpn @ g_places @ k 1 + da_get bp-add end
        end
        g_bpn @
    end
end

#bps-drop [* | number] -> [* | dropped]
# The breakpoint of that number removed, wherever it is.
word bps-drop
    let n in
        0
        bp-count
        while dup 0 > do
            1 - dup bp-num n == if dup bp-remove nip 1 swap end
        end
        drop
    end
end

#cmd-break [*, addr | len] -> [*]
word cmd-break
    2dup trim nip 0 == if 2drop "break WORD, break FILE:LINE or break LINE, and if CONDITION" say ret end
    trim "" 2swap 2dup " if " index_of
    let ca cn a n at in
        at 0 > if a at + 4 + n at - 4 - trim cn! ca! at n! end
        a n trim 2dup spec-places
        ca cn
    end
    let a n ca cn in
        g_places @ da_len 0 == if "no code for " put a n say ret end
        ca cn bps-make g_new_bp!
        g_places @ 0 da_get g_places @ 1 da_get
        let addr h in
            "Breakpoint " put g_bpn @ say-int " at " put addr say-hex ": " put
            addr h frame-name put
            addr h frame-line
            let f l in
                l if ", " put f file-shown put ":" put l say-int end
            end
        end
        cn if " if " put ca cn put end
        g_places @ da_len 2 / dup 1 > if " (" put say-int " places)" put else drop end
        "" say
    end
end

#cmd-delete [*, addr | len] -> [*]
word cmd-delete
    trim
    dup 0 == if
        2drop
        bp-count let k in while k 0 > do k 1 - k! k bp-num BP_PLACE != if k bp-remove end end end
        "all breakpoints deleted" say ret
    end
    parse_int not if drop "delete N (info lists them)" say ret end
    let n in
        n bps-drop if ret end
        "no breakpoint " put n say-int "" say
    end
end

#cmd-info [*] -> [*]
word cmd-info
    0
    bp-count upto
        let i in
            i bp-num dup BP_PLACE != and if
                1 +
                i bp-num -1 == if "record" put else i bp-num say-int end "  " put i bp-addr say-hex "  " put
                i bp-addr i bp-hide frame-name put
                i bp-addr i bp-hide frame-line
                let f l in
                    l if " at " put f file-shown put ":" put l say-int end
                end
                i bp-num cond-of dup if " if " put put else 2drop end
                "" say
            end
        end
    end
    0 == if "no breakpoints" say end
    rc-say-state
end

#show-cells [*, top | base] -> [*]
# A stack's cells from base (exclusive) down to top: "<n> deepest ... top".
word show-cells
    let t b in
        b t - 8 /
        let n in
            n 0 < if "<underflow: " put n say-int " cells>" say ret end
            "<" put n say-int ">" put
            n 64 > if " ..." put end
            n 64 min
            while dup 0 > do
                1 -
                " " put
                dup 8 * t + peek say-int
            end
            drop
            "" say
        end
    end
end

#show-frame [*, address | hide] -> [*]
word show-frame frame-put "" say end

#frame-put [*, address | hide] -> [*]
# "WORD at FILE:LINE".
word frame-put
    let a h in
        a h frame-name put
        a h frame-line
        let f l in
            l if " at " put f file-shown put ":" put l say-int end
        end
    end
end

#cmd-where [*] -> [*]
# The program's place and the words that called it.
word cmd-where
    frames-find
    frame-count for i in "#" put i say-int "  " put i frame-addr i frame-hide show-frame end
end

#reg-line [*, name, name_len | offset] -> [*]
word reg-line
    let na nn o in
        na nn put "  " put o reg dup say-hex "  " put say-int "" say
    end
end

#cmd-regs [*] -> [*]
word cmd-regs
    "rip" R_RIP reg-line "rsp" R_RSP reg-line "r12" R_R12 reg-line "r13" R_R13 reg-line
    "rax" R_RAX reg-line "rbx" R_RBX reg-line "rcx" R_RCX reg-line "rdx" R_RDX reg-line
    "rsi" R_RSI reg-line "rdi" R_RDI reg-line "rbp" R_RBP reg-line
end

#cmd-x [*, addr | len] -> [*]
word cmd-x
    split_ws
    let f in
        f strlist_len 1 < if f strlist_free "x ADDR [N]" say ret end
        f 0 strlist_get parse_int not if drop f strlist_free "x ADDR [N]: ADDR a number (0x... too)" say ret end
        4
        f strlist_len 1 > if drop f 1 strlist_get parse_int not if drop 4 end end
        f strlist_free
        let a n in
            n upto
                let i in
                    a i 8 * + dup say-hex ": " put cell-at if dup say-hex "  " put say-int "" say else drop "cannot be read" say end
                end
            end
        end
    end
end

#cmd-list [*, addr | len] -> [*]
word cmd-list
    trim
    g_cur_file @ 0 == if g_cur_file main-file ! 1 g_cur_line! end
    g_cur_file @ 0 == if 2drop "no source (built without --debug)" say ret end
    dup if parse_int if g_cur_line! else drop end else 2drop end
    g_cur_line @ 5 - 1 max
    let from in
        11 upto
            let i in
                from i +
                let l in
                    g_cur_file @ l source-line not if 2drop ret end
                    2drop
                    l g_cur_line @ == g_pid @ and if "=> " else "   " end put
                    g_cur_file @ l show-line
                end
            end
        end
    end
end

#help-text [*] -> [*, addr | len]
word help-text
    "Running
  run (r)               start the program (again)
  break WORD | FILE:LINE | LINE (b)  a breakpoint (a macro's too); with
                        if EXPR (see print) one that stops when it is not 0
  delete [N] (d)        remove one breakpoint, or all
  info (i)              the breakpoints
  continue (c)          run to the next breakpoint
  until LINE (u)        run to the line (a breakpoint's place for one stop)
  step (s)              the next source line, into words that have lines and macros
  next (n)              the next source line, over the words called and the macros
  finish (f)            until the word returns, or the macro's code ends
  stepi (si)            one instruction
  attach PID (at)       debug a program that runs already
  core FILE [PROGRAM]   look at a program that crashed, from its core file
  gcore [FILE]          write a core file of the program as it is now
  detach (de)           leave the program running
  kill (k)              end the program
  quit (q)              end the program and l2db
Looking
  list [LINE] (l)       the source around the line
  where (bt)            the words being run
  frame N (fr)          the caller N of where: locals and print are its own
  locals (lo)           the locals the code sees
  print EXPR (p)        a value: L2's words on the locals, the globals and the
                        data stack (`s`  `p.x@`  `n 3 >`  `dup 5 ==`)
  watch EXPR (w)        print it at each stop; unwatch [N] (uw) takes it back
  stack (.s)            the data stack, its top last
  rstack (.r)           the return stack
  regs                  the registers
  x ADDR [N]            N cells from ADDR
  threads (th)          the threads, each with its place
  thread N (t)          thread N is the one looked at
Going back
  record (rec)          record from here on (before run: each run from its start);
                        record at WORD | FILE:LINE, record limit MB, record off;
                        record order SEED: random switches between threads,
                        order SEED:N: the first of N seeds that fails
  rstep (rs)            back to the line before
  rnext (rn)            the same, over the words called
  rstepi (rsi)          one instruction back
  rfinish (rf)          back to where the word was called
  rcontinue (rc)        back to the last breakpoint, or the recording's start
  last-write EXPR (lw)  back to where a local, a global, p.x, @ of an address was written
  history (hist)        the places shown since the recording started
  goto N (g)            to place N of history, start, or end (the present)
An empty line repeats step, next, stepi, finish or continue, forward or back."
end

#is-cmd? [*, addr, len, long | long_len, short, short_len] -> [* | flag]
word is-cmd?
    let a n la ln sa sn in
        a n la ln streq a n sa sn streq or
    end
end

#cmd-run [*] -> [*]
word cmd-run
    g_prog @ not if "run starts the program l2db was given: none was" say ret end
    g_attached @ if "the program was attached to (detach leaves it running, kill ends it)" say ret end
    1 g_ran!
    g_rc_run @ g_rt_tries @ and if rt-try ret end
    start not if ret end
    go
    dup Stop.ended == if drop ret end
    drop report-bp rip show-place
end

#cmd-go [*] -> [*]
word cmd-go
    running? not if ret end
    1 g_ran!
    go
    dup Stop.ended == if drop ret end
    drop report-bp rip show-place
end

#cmd-stepi [*] -> [*]
word cmd-stepi
    running? not if ret end
    1 g_ran! "step" reason
    step-insn Stop.ended == if ret end
    rip say-hex " " put rip show-place
end

#command [*, addr | len] -> [* | quit]
# Runs a command line; 1 for quit.
word command
    trim
    dup 0 == if 2drop 0 ret end
    0 g_ctl_pause! g_ctl @ not if 0 g_ctl_stop! end
    let a n in
        a n " " index_of
        let sp in
            sp 0 < if a n a n + 0 else a sp a sp + 1 + n sp - 1 - end
        end
        let ca cn aa an in
            # (no program yet: only what needs none)
            g_elf @ not if
                "attach at core quit q help h run r watch w unwatch uw info i kill k" ca cn word-index 0 < if running? drop 0 ret end
            end
            ca cn core-refuses? if 0 ret end
            g_wt_look @ if WT_VIEWS ca cn word-index 0 < if wt-look-off end end
            ca cn "break" "b" is-cmd? if aa an cmd-break 0 ret end
            ca cn "delete" "d" is-cmd? if aa an cmd-delete 0 ret end
            ca cn "info" "i" is-cmd? if cmd-info 0 ret end
            ca cn "run" "r" is-cmd? if cmd-run 0 ret end
            ca cn "continue" "c" is-cmd? if cmd-go 0 ret end
            ca cn "step" "s" is-cmd? if running? if 1 g_ran! Mode.step stepper end 0 ret end
            ca cn "next" "n" is-cmd? if running? if 1 g_ran! Mode.next stepper end 0 ret end
            ca cn "finish" "f" is-cmd? if running? if 1 g_ran! Mode.finish stepper end 0 ret end
            ca cn "stepi" "si" is-cmd? if cmd-stepi 0 ret end
            ca cn "where" "bt" is-cmd? if running? if cmd-where end 0 ret end
            ca cn "stack" ".s" is-cmd? if running? if R_R12 reg g_dtop @ show-cells end 0 ret end
            ca cn "rstack" ".r" is-cmd? if running? if R_R13 reg g_rtop @ show-cells end 0 ret end
            ca cn "regs" "regs" is-cmd? if running? if cmd-regs end 0 ret end
            ca cn "x" "x" is-cmd? if running? if aa an cmd-x end 0 ret end
            ca cn "list" "l" is-cmd? if aa an cmd-list 0 ret end
            ca cn "until" "u" is-cmd? if running? if aa an cmd-until end 0 ret end
            ca cn "frame" "fr" is-cmd? if running? if aa an cmd-frame end 0 ret end
            ca cn "locals" "lo" is-cmd? if running? if cmd-locals end 0 ret end
            ca cn "print" "p" is-cmd? if running? if aa an cmd-print end 0 ret end
            ca cn "watch" "w" is-cmd? if aa an cmd-watch 0 ret end
            ca cn "unwatch" "uw" is-cmd? if aa an cmd-unwatch 0 ret end
            ca cn "threads" "th" is-cmd? if running? if cmd-threads end 0 ret end
            ca cn "thread" "t" is-cmd? if running? if aa an cmd-thread end 0 ret end
            ca cn "attach" "at" is-cmd? if aa an cmd-attach 0 ret end
            ca cn "core" "core" is-cmd? if aa an cmd-core 0 ret end
            ca cn "gcore" "gcore" is-cmd? if running? if aa an cmd-gcore end 0 ret end
            ca cn "detach" "de" is-cmd? if cmd-detach 0 ret end
            ca cn "record" "rec" is-cmd? if aa an cmd-record 0 ret end
            ca cn "history" "hist" is-cmd? if rc-any? if cmd-history look-end end 0 ret end
            ca cn "rstep" "rs" is-cmd? if rc-any? if 0 cmd-rstep look-end end 0 ret end
            ca cn "rnext" "rn" is-cmd? if rc-any? if 1 cmd-rstep look-end end 0 ret end
            ca cn "rstepi" "rsi" is-cmd? if rc-any? if cmd-rstepi look-end end 0 ret end
            ca cn "rfinish" "rf" is-cmd? if rc-any? if cmd-rfinish look-end end 0 ret end
            ca cn "rcontinue" "rc" is-cmd? if rc-any? if cmd-rcontinue look-end end 0 ret end
            ca cn "last-write" "lw" is-cmd? if rc-any? if aa an cmd-last-write look-end end 0 ret end
            ca cn "goto" "g" is-cmd? if rc-any? if aa an cmd-goto look-end end 0 ret end
            ca cn "kill" "k" is-cmd? if kill-it 0 ret end
            ca cn "quit" "q" is-cmd? if 1 ret end
            ca cn "help" "h" is-cmd? if help-text say 0 ret end
            "unknown command '" put ca cn put "' (help lists them)" say
            0
        end
    end
end

# ---------------------------------------------------------------------------
#  Commands from an editor (--control)
# ---------------------------------------------------------------------------

#reason [*, addr | len] -> [*]
# Why the program stopped, for state.
word reason g_whyn! g_why! end

#ctl-open [*, addr | len] -> [* | ok]
# The descriptors "IN,OUT": --control is on.
word ctl-open
    let a n in
        a n 44 index_of_byte
        let c in
            c 0 <= if 0 ret end
            a c parse_int not if drop 0 ret end g_in!
            a c + 1 + n c - 1 - parse_int not if drop 0 ret end g_out!
        end
    end
    ctl-start 1
end

#ctl-start [*] -> [*]
# The commands come on g_in, the answers go to g_out.
word ctl-start
    256 strbuf_new g_inbuf! strlist_new g_later!
    # (the program does not get them)
    g_in @ F_SETFD FD_CLOEXEC syscall.fcntl drop g_out @ F_SETFD FD_CLOEXEC syscall.fcntl drop
    # (Ctrl-C in the terminal is for the program)
    SIGINT signal_ignore ignore SIGPIPE signal_ignore ignore
    SIGCHLD signalfd_new g_sigfd! poller_new g_poll! POLL_EVENT_SIZE 4 * alloc g_events!
    g_poll @ g_in @ POLLIN 0 poller_add ignore
    g_poll @ g_sigfd @ POLLIN 1 poller_add ignore
    1 g_ctl!
end

#ctl-gone [*] -> [*]
# The editor is gone: the program and l2db end (one attached to goes on).
word ctl-gone c-gone end-it 0 exit end

#ctl-send [* | node] -> [*]
# A line of JSON written.
word ctl-send
    256 strbuf_new over json_emit 10 strbuf_append_char
    let node sb in
        node json_free
        g_out @ sb strbuf_str write_all sb strbuf_len sb strbuf_free
        != if ctl-gone end
    end
end

#ctl-started [*] -> [*]
word ctl-started g_dap @ if dap-started ret end json_new_object "running" g_pid @ json_new_int json_set ctl-send end

#place-json [*, address | hide] -> [* | node]
# {word, file, line} (no file and line where there is no line).
word place-json
    let a h in
        json_new_object "word" a h frame-name json_new_str json_set
        a h frame-line
        let f l in
            l if "file" f file-name json_new_str json_set "line" l json_new_int json_set end
        end
    end
end

#cells-json [*, top | base] -> [* | node]
# A stack's cells: how many, and the first 64 from the top.
word cells-json
    let t b in
        # (a signal handler's stack may be another)
        b t - 8 / 0 max
        let n in
            json_new_object "count" n json_new_int json_set
            "top" json_new_array n 0 max 64 min for i in i 8 * t + peek json_new_int json_push end json_set
        end
    end
end

#text-json [* | sb] -> [* | node]
# Its text (sb freed).
word text-json dup strbuf_str json_new_str swap strbuf_free end

#locals-json [*] -> [* | node]
word locals-json
    json_new_array frame-locals
    for i in
        let first in
            json_new_object
            "name" g_inl @ first i + elf_local_name json_new_str json_set
            "value" 64 strbuf_new first i + local-to text-json json_set
            json_push first
        end
    end
    drop
end

#watches-json [*] -> [* | node]
word watches-json
    json_new_array
    g_watches @ strlist_len for i in
        json_new_object "expr" g_watches @ i strlist_get json_new_str json_set
        64 strbuf_new g_watches @ i strlist_get eval-to
        let sb ok in
            ok if "value" sb text-json json_set
            else sb strbuf_free "error" g_why_not @ strbuf_str json_new_str json_set end
        end
        json_push
    end
end

#threads-json [*] -> [* | node]
word threads-json
    g_tid @ g_hide @
    let was hide in
        json_new_array
        thr-count for i in
            i thr-at
            let t:Thr in
                t.run@ 2 != if
                    t look-at
                    t.tid@ was == if hide else 0 end rip swap place-json "n" t.num@ json_new_int json_set json_push
                end
            end
        end
        was thr-find look-at
    end
end

#state-json [*] -> [* | node]
# The program where it is stopped.
word state-json
    frames-find
    json_new_object
    g_ran @ if
        "reason" g_why @ g_whyn @ json_new_str json_set
        g_hit @ if "breakpoint" g_hit @ json_new_int json_set end
        g_sig @ if "signal" g_sig @ signal_name json_new_str json_set end
    end
    g_rc @ if
        "recording" 1 json_new_bool json_set
        g_rc_past @ if "past" g_rc_place @ json_new_int json_set end
    end
    "frame" g_frame @ json_new_int json_set
    "frames" json_new_array frame-count for i in i frame-addr i frame-hide place-json json_push end json_set
    "stack" R_R12 reg g_dtop @ cells-json json_set
    "rstack" R_R13 reg g_rtop @ cells-json json_set
    "locals" locals-json json_set
    "watches" watches-json json_set
    thr-count 1 > if "thread" g_tid @ thr-find Thr.num@ json_new_int json_set "threads" threads-json json_set end
end

#ctl-answer [*, id, looks | later] -> [*]
# The answer to a command: what it said and what it made; with the state when
# it ran the program or looks at it (not when it came while it ran).
word ctl-answer
    let id looks later in
        json_new_object "id" id json_new_int json_set
        g_text @ strbuf_len if "text" g_text @ strbuf_str json_new_str json_set end
        g_new_bp @ if
            bp-count for i in
                i bp-num g_new_bp @ == if
                    i bp-addr i bp-hide place-json "n" g_new_bp @ json_new_int json_set
                    "breakpoint" rot json_set
                    break
                end
            end
        end
        g_left @ if 0 g_left! "detached" 1 json_new_bool json_set end
        later not if
            g_ran @ g_pid @ not and if
                "end" json_new_object
                g_end_sig @ if "signal" g_end_sig @ signal_name json_new_str json_set
                else "code" g_end_code @ json_new_int json_set end
                json_set
            end
            g_ran @ looks or g_pid @ and if "state" state-json json_set end
        end
        ctl-send
    end
end

#ctl-run [*, addr, len | later] -> [* | quit]
# A line "ID COMMAND" run and answered (later: one that waited, in a command
# that runs the program, whose answer is still to come).
word ctl-run
    g_text @ g_ran @ g_why @ g_whyn @ g_hit @ g_new_bp @
    let a n later text ran why whyn hit new in
        256 strbuf_new g_text! 0 g_ran! 0 g_hit! 0 g_new_bp! "" reason
        a n 32 index_of_byte dup 0 < if drop n end
        let c in
            a c parse_int drop
            a c + n c - trim
            let id ca cn in
                ca cn split_ws dup strlist_len if dup 0 strlist_get str_copy else "" str_copy end rot strlist_free
                let wa wn in
                    ca cn "pause" streq if "the program is not running" say 0 else ca cn command end
                    id "state frame fr thread t watch w unwatch uw locals lo" wa wn word-index 0 >= later ctl-answer
                    wa wn str_free
                end
            end
        end
        g_text @ strbuf_free
        text g_text! later if new g_new_bp! ran g_ran! why g_why! whyn g_whyn! hit g_hit! end
    end
end

#ctl-line [*] -> [*, addr, len | found]
# The next whole line of the input read, a new string.
word ctl-line
    g_inbuf @ strbuf_str 10 index_of_byte
    let k in
        k 0 < if 0 0 0 ret end
        g_inbuf @ strbuf_str drop k str_copy
        g_inbuf @ strbuf_str k 1 + - swap k 1 + + swap str_copy
        let ra rn in
            g_inbuf @ strbuf_reset ra rn strbuf_append g_inbuf! ra rn str_free
        end
        1
    end
end

#ctl-read [*] -> [*]
# More input (the program ends with it).
word ctl-read
    g_inbuf @ 4096 strbuf_reserve g_inbuf!
    g_in @ g_inbuf @ strbuf_data g_inbuf @ strbuf_len + 4096 syscall.read
    dup 0 <= if drop ctl-gone end
    g_inbuf @ 8 + swap +!
end

#ctl-ask-stop [*] -> [*]
# The program is to stop, wherever it is.
word ctl-ask-stop
    g_ctl_stop @ if ret end
    1 g_ctl_asks+! 1 g_ctl_stop!
    thr-count for i in i thr-at let t:Thr in t.run@ 1 == if t thr-ask end end end
end

#ctl-note [*, line, addr | len] -> [*]
# A command that came while the program runs answered (nothing more is to
# come for it): its words, and a text or none.
word ctl-note
    let f a n in
        json_new_object "id" f 0 strlist_get parse_int drop json_new_int json_set
        n if "text" a n json_new_str json_set end
        ctl-send
    end
end

#ctl-while [*] -> [*]
# The commands that came while the program runs.
word ctl-while
    g_dap @ if dap-while ret end
    begin
        ctl-line not if 2drop ret end
        let a n in
            a n split_ws
            let f in
                f strlist_len 1 > if f 1 strlist_get else "" end
                let ca cn in
                    ca cn "pause" streq if 1 g_ctl_pause! ctl-ask-stop f "" ctl-note
                    elif "kill k" ca cn word-index 0 >= if rc-kill-now g_pid @ 9 kill ignore f "" ctl-note
                    elif "quit q" ca cn word-index 0 >= if ctl-gone
                    elif "break b delete d watch w unwatch uw info i" ca cn word-index 0 >= if
                        g_later @ a n str_copy strlist_push g_later! ctl-ask-stop
                    elif f strlist_len if f "the program is running\n" ctl-note end
                end
                f strlist_free
            end
            a n str_free
        end
    again
end

#ctl-look [*] -> [*]
# The input looked at, not waited for.
word ctl-look g_dap @ if dap-while end g_in @ POLLIN 0 wait_fd 0 > if ctl-read ctl-while end end

#ctl-later [*] -> [*]
# The commands that waited for the program to stop.
word ctl-later
    g_dap @ if dap-later ret end
    begin
        g_later @ strlist_len 0 == if ret end
        g_later @ 0 strlist_get str_copy
        strlist_new g_later @ strlist_len 1 - for i in g_later @ i 1 + strlist_get strlist_push end
        g_later @ strlist_free g_later!
        let a n in a n 1 ctl-run drop a n str_free end
    again
end

#wait-polled [*] -> [*, tid | status]
# waitpid for the program's threads, the commands that come meanwhile
# taken, and Ctrl-C.
word wait-polled
    g_ctl @ if ctl-while end
    begin
        -1 WNOHANG WAIT_ALL bor waitpid
        let id status in id if id status ret end end
        -1 wait-look
    again
end

#wait-look [* | timeout] -> [*]
# What comes meanwhile, waited for as long (ms, -1: until there is something).
word wait-look
    let t in g_poll @ g_events @ 4 t poller_wait end
    for i in
        g_events @ i poll_event nip match
            [0] => ctl-read ctl-while
            [1] => begin g_sigfd @ signalfd_read 0 <= if break end again
            [4] => 0 dap-output
            [5] => 1 dap-output
            [_] => polled-signal
        end
    end
end

global g_endfds                 # SIGTERM and SIGHUP are looked at by wait-polled
global g_asked_at               # when the program was asked to stop for a signal (0: it was not)

global g_sigbuf                 # room for one (signalfd_siginfo, 128 bytes)

#on-interrupt [*, sig, info | context] -> [*]
# SIGINT where nothing blocks it: from the terminal it is the program's, which gets it
# too; one that kill sent to l2db stops the program that runs.  Between two of its
# steps none does: it is kept for thr-go (and forgotten when the next command comes).
word on-interrupt
    drop nip
    8 + i32@ 0 > if ret end
    1 g_ctl_pause! ctl-ask-stop
end
callback void on-interrupt(int sig, void *info, void *context)

#interrupts-open [*] -> [*]
word interrupts-open
    SIGINT on-interrupt.cb signal_handle ignore
    g_sigbuf @ not if 128 alloc g_sigbuf! end
    # (with what is known of the signal: SA_SIGINFO)
    SIGINT 0 g_sigbuf @ 8 syscall.rt_sigaction drop
    g_sigbuf @ 8 + dup @ 4 bor !
    SIGINT g_sigbuf @ 0 8 syscall.rt_sigaction drop
end

#polled-signal [*] -> [*]
# SIGINT is taken, and stops the program; so do SIGTERM and SIGHUP, which end
# l2db once the int3s are out.  A program that does not stop is not waited for: l2db
# ends for a second Ctrl-C.
word polled-signal
    0 0
    let sig sent in
        g_sigbuf @ not if 128 alloc g_sigbuf! end
        begin
            g_intfd @ g_sigbuf @ 128 syscall.read 128 != if break end
            SIGINT sig!
            # (from kill, not from the terminal, which the program is told by too)
            g_sigbuf @ 8 + i32@ 0 <= if 1 sent! end
        again
        sig sent not and int-ours? not and if ret end
        g_ctl_stop @ not if monotonic_ns g_asked_at! 1 g_ctl_pause! ctl-ask-stop ret end
        g_asked_at @ 0 == if monotonic_ns g_asked_at! end
        monotonic_ns g_asked_at @ - 1000000000 > if sig if sig else SIGTERM end wait-ends end
        # (theirs stays readable)
        1000 sleep_us
        # (it stopped, or has something else to say)
        g_sigbuf @ 0 !
        0 0 g_sigbuf @ WAIT_ALL WNOHANG bor 0x1000006 bor 0 syscall.waitid drop
        g_sigbuf @ i32@ if ret end
    end
end

#signals-open [*] -> [*]
# SIGINT stops the program; for one attached to so do SIGTERM and SIGHUP,
# before they end l2db.
word signals-open
    g_poll @ 0 == if
        SIGCHLD signalfd_new g_sigfd! poller_new g_poll! POLL_EVENT_SIZE 4 * alloc g_events!
        g_poll @ g_sigfd @ POLLIN 1 poller_add ignore
        SIGINT signal_default ignore
    end
    g_tickbuf @ not if SIGALRM on-wait-tick.cb signal_handle ignore SIGALRM no-restart end
    g_intfd @ not if SIGINT signalfd_new g_intfd! g_poll @ g_intfd @ POLLIN 2 poller_add ignore end
    g_attached @ g_endfds @ not and if
        1 g_endfds!
        g_poll @ SIGTERM signalfd_new POLLIN 3 poller_add ignore
        g_poll @ SIGHUP signalfd_new POLLIN 3 poller_add ignore
    end
    g_attached @ if &sig_unblock leave-signals else SIGINT sig_block ignore end
end

#ctl-loop [*] -> [*]
# The commands taken one after the other, until quit.
word ctl-loop
    begin
        ctl-later
        ctl-line if
            let a n in a n 0 ctl-run a n str_free end
            if ret end
        else
            2drop ctl-read
        end
    again
end

#cmd-until [*, addr | len] -> [*]
# Runs to a line (or another breakpoint, a signal, the end).
word cmd-until
    trim 2dup spec-places
    let a n in
        g_places @ da_len 0 == if "no code for " put a n say ret end
    end
    1 g_ran! "until" reason
    g_places @ da_len 2 / for i in g_places @ i 2 * da_get 0 g_places @ i 2 * 1 + da_get bp-add end
    go
    0 bps-drop drop
    Stop.ended == if ret end
    report-bp rip show-place
end

#repeats? [*, addr | len] -> [* | flag]
# The command is one an empty line repeats.
word repeats?
    split_ws
    let f in
        f strlist_len 0 == if f strlist_free 0 ret end
        f 0 strlist_get
        let a n in
            a n "step" "s" is-cmd? a n "next" "n" is-cmd? or a n "stepi" "si" is-cmd? or
            a n "finish" "f" is-cmd? or a n "continue" "c" is-cmd? or
            "rstep rs rnext rn rstepi rsi rfinish rf rcontinue rc" a n word-index 0 >= or
        end
        f strlist_free
    end
end

#usage [*] -> [*, addr | len]
word usage
    "usage: l2db [--control IN,OUT] PROGRAM [ARGS...]
       l2db --order SEED:N PROGRAM [ARGS...]
       l2db --ct [--control IN,OUT] COMPILER [OPTIONS] FILE.sl
       l2db --attach PID
       l2db --core FILE [PROGRAM]
       l2db --dap [L2]
       l2db --trace [OPTIONS] WORD... [--attach PID | -- PROGRAM [ARGS]]
A debugger for L2 programs (built with --debug for source lines); help at
its prompt lists the commands.  --ct: the compile-time code the compiler
runs for FILE.sl (l2 db --ct FILE.sl).  --order: the program run in N orders
of its threads, from SEED on, until one does not end with exit code 0 (l2 db
--order SEED:N FILE.sl builds it for that and runs it).  The exit status: 0
when all ended well, 1 when one did not, 3 when that was a deadlock, 2 when no
order could be tried."
end

#load [*, addr | len] -> [* | ok]
# The program's symbols and lines.
word load
    2dup elf_open
    dup 0 == if drop "l2db: not an x86-64 ELF program: " put say 0 ret end
    g_elf!
    2drop
    g_elf @ ".text" elf_section drop
    let off size addr in
        g_text_lo addr ! g_text_hi addr size + !
    end
    g_elf @ "dstack_top" elf_sym_find drop g_main_dtop!
    g_elf @ "rstack_top" elf_sym_find drop g_main_rtop!
    g_elf @ elf_lines g_lines!
    g_elf @ g_lines @ elf_inlines g_inl!
    16 da_new
    g_lines @ if g_lines @ elf_line_files upto drop 0 da_push end end
    g_files!
    load-symbols
    g_lines @ not if "l2db: no line table (build with --debug for source lines)" say end
    1
end

word main
    argc 2 < if usage eputs 2 ret end
    1 arg "--ct" streq if 2 c-main ret end
    1 arg "--dap-run" streq if dap-run-here ret end
    16 da_new g_conds! 64 da_new g_frames! strlist_new g_watches! 256 strbuf_new g_text! 64 strbuf_new g_why_not!
    64 strbuf_new g_lits! 64 da_new g_ev! show-start
    # (first: how many arguments are before the program)
    64 da_new g_bps! 16 da_new g_places! 16 da_new g_thrs! 16 da_new g_kids!
    216 alloc g_regs! 216 alloc g_regs2! 8 alloc g_cell! 1040 alloc g_sigs!
    getcwd g_cwdn! g_cwd!
    1 arg "--trace" streq if 2 tr-main ret end
    1 arg "--dap" streq if dap-main ret end
    1
    1 arg "--control" streq argc 2 > and if
        drop 2 arg ctl-open not if usage eputs 2 ret end
        3
    end
    1 arg "--order" streq if
        drop argc 4 < if usage eputs 2 ret end
        2 arg rt-order-set g_rt_tries @ 0 != and not if usage eputs 2 ret end
        1 g_rt_only! 3
    end
    let first in
    first argc >= if
        # (--control alone: attach comes)
        g_ctl @ not if usage eputs 2 ret end
    elif first arg "--attach" streq if
        first 1 + arg
        let a n in
            n 0 == g_ctl @ not and if usage eputs 2 ret end
            n if a n cmd-attach g_pid @ not if 1 ret end end
        end
    elif first arg "--core" streq if
        argc first 2 + < if core-help say 2 ret end
        first 1 + arg first 2 + argc < if first 2 + arg else "" end core-open not if g_ctl @ not if 1 ret end end
    else
    first arg
    let a n in
        a n "--help" streq a n "-h" streq or if usage say 0 ret end
        a n load not if 1 ret end
        # (a program in this directory named without a /: not one of PATH's)
        a n "/" index_of 0 < if "./" a n str_cat else a n str_copy end
        2dup cmd_new -rot str_free
    end
    argc first - 1 - upto first + 1 + arg cmd_arg end
    g_prog!
    interrupts-open
    end
    end
    g_rt_only @ if 1 g_rc_run! rt-try end-it g_rt_result @ ret end
    "LEV_TERM" getenv nip nip g_ctl @ not and g_lev!
    g_ctl @ if ctl-loop end-it 0 ret end
    le_new
    "" str_copy
    with le la ln in
        begin
            le @ "(l2db) " 7 le_read
            dup 0 < if 2drop "" say break end
            2dup trim nip 0 == la @ ln @ repeats? and if 2drop la @ ln @ else
                la @ ln @ str_free 2dup str_copy ln swap ! la swap !
            end
            command if break end
            g_shown @ g_pid @ and if show-watches end 0 g_shown!
        again
        la @ ln @ str_free
        le @ le_free
    end
    end-it
    0
end
