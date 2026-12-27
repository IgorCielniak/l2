# lev_debug - debugging in lev's own windows (a part of tools/lev.sl): the
# breakpoints beside the text, the program's line, the locals' values at the
# lines' ends, a panel with the calls, the locals, the watched expressions,
# the breakpoints and the stacks.
#
# The program runs in a terminal window of its own, under
# `l2 db --control IN,OUT FILE` (tools/l2db.sl): lev writes l2db's commands to
# IN and reads a line of JSON for each from OUT, in its loop; nothing is read
# off the terminal.
#
# The program has the lines of the text it was built from.  Of each file
# lev keeps that text (a Dsrc), and a line goes from one to the other
# through their difference: the marks stay right while the text is edited.

import stdlib.sl
import json.sl
import diff.sl

# A breakpoint: its buffer, the mark at its line's start, its condition (a
# string; 0: none), l2db's number for it (0: none), and 1 when l2db has no
# code for the line.
struct Bp
    field buf 8
    field mark 8
    field cond 8
    field condn 8
    field num 8
    field nocode 8
end

# A file's text as the program was built from it, and the lines of the two
# texts that are the same: b2c and c2b, made again when a text changed (chg:
# g_changes then).  In c2b a new line has -1.
struct Dsrc
    field buf 8
    field seq 8                 # the change the buffer was at when it had this text (-1: not known)
    field text 8
    field textn 8
    field head 8                # how many lines both start with; for those after them, up
    field b2c 8                 # to the lines both end with, where each is now, and
    field c2b 8                 # which one each is of (-1: a new one), counted from there
    field chg 8
end

# What an answer is for (g_dbg_waits).
const DK_RUN 1                  # a command that runs the program
const DK_BREAK 2                # a breakpoint's place (arg: the Bp)
const DK_SAY 3                  # its text is shown
const DK_QUIET 4                # nothing
const DK_TEMP 5                 # the breakpoint that stops at the start: deleted at the stop
const DK_ATTACH 6               # attach PID: when it cannot be, the debugger goes

# What a line of the panel is (g_dbg_rows).
const DR_NONE 0
const DR_FRAME 1
const DR_WATCH 2
const DR_BREAK 3
const DR_THREAD 4
const DR_LOCAL 5

# What the program does (g_dbg_state).
const DS_OFF 0                  # no debugger
const DS_BUILD 1                # built, or about to start
const DS_RUN 2
const DS_STOP 3
const DS_END 4                  # it ended: it can be run again

global g_bps                    # the breakpoints (Bp records)
global g_dbg_state
global g_dbg_in                 # l2db's commands go here, its answers come from there
global g_dbg_out
global g_dbg_w                  # the loop's watcher of the answers
global g_dbg_buf                # what came of an answer's line (a strbuf)
global g_dbg_id                 # the last command's number
global g_dbg_waits              # the answers to come: 3 cells each, the number, DK_..., arg
global g_dbg_term               # the program's terminal's buffer
global g_dbg_file               # the file debugged and :debug's arguments (strings)
global g_dbg_filen
global g_dbg_args
global g_dbg_argsn
global g_dbg_built              # 1: the file is a program, not built (:debug!)
global g_dbg_pid                # the running program that is debugged (:debug --attach; 0: none)
global g_dbg_srcs               # the texts it was built from (Dsrc records)
global g_dbg_json               # the last answer with a state (a json node; 0: none)
global g_dbg_st                 # ... its state
global g_dbg_ser                # counts the states (what is made of one is made again)
global g_dbg_at                 # the program's line: the buffer (0: none known) and the line in
global g_dbg_atl                # ... the text built, from 0
global g_dbg_fault              # the signal it stopped at last (a string; 0: none)
global g_dbg_faultn
global g_dbg_slow               # the timer that tells the program goes on running (0: none)
global g_dbg_lines              # how many lines the texts had when the panel was made
global g_dbg_temp               # the number of the breakpoint at the start (0: none)
global g_dbg_watch              # the watched expressions (a strlist)
global g_dbg_panel              # the panel's buffer (0: not made yet)
global g_dbg_rows               # its lines: 2 cells each, DR_... and which
global g_dbg_auto               # 1: the panel opens at the next stop
global g_dbg_notes              # the values at the lines' ends: 3 cells each, the line, the text
global g_dbg_nser               # ... of the state, and the text's changes, they were made for
global g_dbg_nchg
global g_dbg_cond               # a condition as its line shows it (a strbuf)

#dbg-init [*] -> [*]
word dbg-init
    8 da_new g_bps! 8 da_new g_dbg_waits! 8 da_new g_dbg_srcs! 8 da_new g_dbg_rows! 8 da_new g_dbg_notes!
    strlist_new g_dbg_watch! 32 strbuf_new g_dbg_cond! 256 strbuf_new g_dbg_buf!
    "" g_dbg_filen! g_dbg_file! "" g_dbg_argsn! g_dbg_args!
    -1 g_dbg_in! -1 g_dbg_out! -1 g_dbg_nser!
end

# ---------------------------------------------------------------------------
#  Breakpoints
# ---------------------------------------------------------------------------

#bp-line [* | bp] -> [* | line]
# The line it is at now, from 0.
word bp-line let b:Bp in b.buf@ Buf.tb@ b.mark@ tb_mark_pos tb_line_of end end

#bp-at [*, buf | line] -> [* | bp]
# The line's breakpoint, or 0.
word bp-at
    let b l in
        g_bps @ da_len for i in
            g_bps @ i da_get
            let p:Bp in p.buf@ b == if p bp-line l == if p ret end end end
        end
        0
    end
end

#bps-in? [* | buf] -> [* | flag]
# Whether the buffer has a breakpoint.
word bps-in?
    let b in
        g_bps @ da_len for i in g_bps @ i da_get Bp.buf@ b == if 1 ret end end
        0
    end
end

#bp-set [*, buf, line, cond | cond_len] -> [* | bp]
# A breakpoint at the line (the one there gets the condition).
word bp-set
    let b:Buf l ca cn in
        b l bp-at
        dup 0 == if
            drop Bp.size halloc
            let p:Bp in
                p Bp.size 0 memset
                b p.buf!
                # (text put at its line's start goes above it)
                b.tb@ dup l tb_line_start 1 tb_mark_new p.mark!
                g_bps p push
                p
            end
        end
        let p:Bp in
            p.cond@ if p.cond@ p.condn@ str_free 0 p.cond! 0 p.condn! end
            cn if ca cn str_copy p.condn! p.cond! end
            p bp-send
            p
        end
    end
end

#bp-drop [* | bp] -> [*]
# The breakpoint taken away.
word bp-drop
    let p:Bp in
        p.num@ if p bp-unsend end
        # (an answer about it may be on its way)
        g_dbg_waits @ da_len 3 / for i in
            g_dbg_waits @ i 3 * 2 + da_get p == if g_dbg_waits @ i 3 * 2 + 0 da_set_at end
        end
        p.buf@ Buf.tb@ p.mark@ tb_mark_free
        p.cond@ if p.cond@ p.condn@ str_free end
        g_bps @ dup p da_find da_remove 2drop
        p hfree
    end
end

#bps-drop-buf [* | buf] -> [*]
# The buffer goes: its breakpoints too, and what else names it.
word bps-drop-buf
    let b in
        g_bps @ da_len for i in
            # (from the last: a removal moves only those seen)
            g_bps @ g_bps @ da_len 1 - i - 0 max dup g_bps @ da_len < if da_get dup Bp.buf@ b == if bp-drop else drop end else 2drop end
        end
        b g_dbg_at @ == if 0 g_dbg_at! end
        b g_dbg_term @ == if 0 g_dbg_term! dbg-close end
        b g_dbg_panel @ == if 0 g_dbg_panel! end
        g_dbg_srcs @ da_len for i in
            g_dbg_srcs @ i da_get dup Dsrc.buf@ b == if dsrc-free g_dbg_srcs @ i da_remove 2drop break else drop end
        end
    end
end

#bps-lines [* | buf] -> [* | list]
# The lines of the buffer's breakpoints, for bps-relist after its text is
# another (their marks let go).
word bps-lines
    let b:Buf in
        8 da_new
        g_bps @ da_len for i in
            g_bps @ i da_get
            let p:Bp in
                p.buf@ b == if p da_push p bp-line da_push b.tb@ p.mark@ tb_mark_free end
            end
        end
    end
end

#bps-relist [*, buf | list] -> [*]
# The breakpoints at the same lines of the new text.
word bps-relist
    let b:Buf ls in
        ls da_len 2 / for i in
            ls i 2 * da_get
            let p:Bp in
                b.tb@ dup ls i 2 * 1 + da_get b.tb@ tb_line_count 1 - min tb_line_start 1 tb_mark_new p.mark!
            end
        end
        ls da_free
    end
end

#bp-place [* | bp] -> [*, addr, len | found]
# FILE:LINE for l2db, of the text the program was built from (a new
# string); found 0: that has not the line.
word bp-place
    let p:Bp in
        p.buf@ p bp-line dbg-built-line
        let l in
            l 0 < if 0 0 0 ret end
            p.buf@ buf-abs
            let pa pn in
                64 strbuf_new pa pn strbuf_append 58 strbuf_append_char l 1 + strbuf_append_int
                pa pn str_free strbuf_detach 1
            end
        end
    end
end

#bp-send [* | bp] -> [*]
# The debugger told of the breakpoint (its old number deleted).
word bp-send
    let p:Bp in
        dbg-live? not if ret end
        p.num@ if p bp-unsend end
        p bp-place not if
            2drop 1 p.nocode!
            "the program has not this line: the text changed since it was built (:debug builds it again)" say ret
        end
        let pa pn in
            64 strbuf_new "break " strbuf_append pa pn strbuf_append
            p.cond@ if " if " strbuf_append p.cond@ p.condn@ strbuf_append end
            strbuf_detach
            let ca cn in ca cn DK_BREAK p dbg-send ca cn str_free end
            pa pn str_free
        end
    end
end

#dbg-say [*, ca:ptr | cn:int] -> [*]
# Sends the command, whose answer is not shown, and frees it.
word dbg-say let ca cn in ca cn DK_QUIET 0 dbg-send ca cn str_free end end

#bp-unsend [* | bp] -> [*]
word bp-unsend
    let p:Bp in
        "delete " p.num@ int>str str_cat
        dbg-say
        0 p.num!
    end
end

#bp-toggle [*, buf | line] -> [*]
# The line's breakpoint taken away, or one made there.
word bp-toggle
    let b l in
        b l2-file? not if "breakpoints are for L2 files" say-err ret end
        b l bp-at
        let p in p if p bp-drop else b l "" bp-set drop end end
        dbg-panel-make
    end
end

# ---------------------------------------------------------------------------
#  The text built and the text now
# ---------------------------------------------------------------------------

#dsrcs-free [*] -> [*]
word dsrcs-free g_dbg_srcs @ da_len for i in g_dbg_srcs @ i da_get dsrc-free end g_dbg_srcs @ da_clear drop end

#dsrc-new [*, buf, text | text_len] -> [* | src]
# A text (taken) the buffer's was or may be another of.
word dsrc-new
    Dsrc.size halloc
    let b a n s:Dsrc in
        s Dsrc.size 0 memset
        b s.buf! a s.text! n s.textn! -1 s.chg! -1 s.seq!
        s
    end
end

#dsrc-free [* | src] -> [*]
word dsrc-free
    let s:Dsrc in
        s.text@ s.textn@ str_free
        s.b2c@ if s.b2c@ da_free s.c2b@ da_free end
        s hfree
    end
end

#dsrc-of [* | buf] -> [* | src]
# The buffer's file's text as the program was built from it: what the file
# has when it is first asked for (at :debug, for the buffers open then).
word dsrc-of
    let b in
        g_dbg_srcs @ da_len for i in g_dbg_srcs @ i da_get dup Dsrc.buf@ b == if ret end drop end
        b dup buf-abs
        let pa pn in pa pn file_read not if 2drop "" str_copy end pa pn str_free end
        dsrc-new
        let s:Dsrc in
            b Buf.tb@ tb_modified? not if b buf-chgs s.seq! end
            g_dbg_srcs s push
            s
        end
    end
end

#same-start [*, a, b | n] -> [* | k]
# How many bytes the two texts (n at least) have the same from the start.
word same-start
    let a b n in
        0
        while dup 8 + n <= if a over + @ b 2 pick + @ == else 0 end do 8 + end
        while dup n < if a over + u8@ b 2 pick + u8@ == else 0 end do 1 + end
    end
end

#same-end [*, a_end, b_end | n] -> [* | k]
# How many bytes before the two ends (n at most) are the same.
word same-end
    let a b n in
        0
        while dup 8 + n <= if a over - 8 - @ b 2 pick - 8 - @ == else 0 end do 8 + end
        while dup n < if a over - 1 - u8@ b 2 pick - 1 - u8@ == else 0 end do 1 + end
    end
end

#dsrc-map [* | src] -> [* | same]
# The lines' maps made for the text as it is now (same 1: the texts are the
# same, there are none).  Only the lines between the first and the last
# that differ are compared: a letter typed into a long file costs little.
word dsrc-map
    let s:Dsrc in
        s.buf@ buf-chgs s.seq@ == if 1 ret end
        s.chg@ g_changes @ == s.b2c@ 0 != and if 0 ret end
        s.b2c@ if s.b2c@ da_free s.c2b@ da_free end
        g_changes @ s.chg!
        s.buf@ Buf.tb@ tb_text s.text@ s.textn@
        let ta tn sa sn in
            ta sa tn sn min same-start
            # (from a line's start; at both ends a whole number of lines)
            let p in
                while p 0 > if ta p + 1 - u8@ 10 != else 0 end do p 1 - p! end
                ta tn + sa sn + tn sn min p - same-end
                let q in
                    ta tn + q - q 10 index_of_byte dup 0 < if drop 0 q! else 1 + q swap - q! end
                    sa p 10 count_byte s.head!
                    sa p + sn p - q - lines ta p + tn p - q - lines
                    let la lb in
                        la lb diff_lines la strlist_len 1 + da_new lb strlist_len 1 + da_new
                        let ed b2c c2b in
                            0
                            let bi in
                                ed diff_len for i in
                                    ed i diff_kind
                                    let k in
                                        k DIFF_ADD == if c2b -1 da_push c2b! bi 1 + bi!
                                        elif k DIFF_DEL == if b2c bi da_push b2c!
                                        else b2c bi da_push b2c! c2b b2c da_len 1 - da_push c2b! bi 1 + bi! end
                                    end
                                end
                            end
                            b2c s.b2c! c2b s.c2b!
                            ed diff_free
                        end
                        la strlist_free lb strlist_free
                    end
                end
            end
            ta tn str_free
        end
        0
    end
end

#dsrc-now [*, src | line] -> [* | line]
# Where a line of the text built is now (one gone: the line after it).
word dsrc-now
    let s:Dsrc l in
        s dsrc-map if l ret end
        l s.head@ < if l ret end
        l s.head@ - s.b2c@ da_len >= if l s.b2c@ da_len - s.c2b@ da_len + ret end
        s.b2c@ l s.head@ - da_get s.head@ +
    end
end

#dsrc-built [*, src | line] -> [* | line]
# The line of the text built that the line is, or -1.
word dsrc-built
    let s:Dsrc l in
        s dsrc-map if l ret end
        l s.head@ < if l ret end
        l s.head@ - s.c2b@ da_len >= if l s.c2b@ da_len - s.b2c@ da_len + ret end
        s.c2b@ l s.head@ - da_get dup 0 >= if s.head@ + end
    end
end

#dbg-now-line [*, buf | line] -> [* | line]
# Where a line of the text built is now, a line the text has.
word dbg-now-line
    let b l in b dsrc-of l dsrc-now b Buf.tb@ tb_line_count 1 - min 0 max end
end

#dbg-built-line [*, buf | line] -> [* | line]
# The line of the text built that the line is, or -1.
word dbg-built-line
    let b l in g_dbg_built @ if l ret end b dsrc-of l dsrc-built end
end

#dsrc-changed? [* | src] -> [* | flag]
# Whether the buffer has another text than the program was built from.
word dsrc-changed?
    let s:Dsrc in
        s.buf@ buf-chgs s.seq@ == if 0 ret end
        s.buf@ Buf.tb@ tb_text
        let ta tn in ta tn s.text@ s.textn@ streq not ta tn str_free end
    end
end

#dbg-changed? [*] -> [* | flag]
# Whether an L2 file open has another text than the program was built from.
word dbg-changed?
    g_dbg_built @ if 0 ret end
    g_dbg_srcs @ da_len for i in g_dbg_srcs @ i da_get dsrc-changed? if 1 ret end end
    0
end

# ---------------------------------------------------------------------------
#  l2db
# ---------------------------------------------------------------------------

#dbg-live? [*] -> [* | flag]
word dbg-live? g_dbg_in @ 0 >= end

#dbg-send [*, addr, len, kind | arg] -> [*]
# A command to l2db, its answer for kind.
word dbg-send
    let a n kind arg in
        dbg-live? not if ret end
        1 g_dbg_id+!
        g_dbg_waits @ g_dbg_id @ da_push kind da_push arg da_push g_dbg_waits!
        64 strbuf_new g_dbg_id @ strbuf_append_int 32 strbuf_append_char a n strbuf_append 10 strbuf_append_char
        let sb in g_dbg_in @ sb strbuf_str write_all ignore sb strbuf_free end
    end
end

#dbg-run-cmd [*, addr | len] -> [*]
# A command that runs the program.
word dbg-run-cmd
    g_dbg_state @ DS_STOP != if 2drop "the program is not stopped" say-err ret end
    DK_RUN 0 dbg-send
    DS_RUN g_dbg_state!
    g_headless @ not if dbg-slow-end g_loop @ 200 0 q( drop 0 g_dbg_slow! dbg-running draw g_scr @ tui_render ) ev_timer g_dbg_slow! end
end

#dbg-past [*] -> [* | place]
# The place in the past the program is looked at (l2db's recording; 0: what is
# shown is where it is).
word dbg-past g_dbg_st @ if g_dbg_st @ "past" json-num else 0 end end

#dbg-recording? [*] -> [* | flag]
word dbg-recording? g_dbg_st @ if g_dbg_st @ "recording" json_get 0 != else 0 end end

#dbg-back [*, addr | len] -> [*]
# A command that goes back in the recording.
word dbg-back
    g_dbg_state @ DS_STOP == dbg-recording? not and if 2drop "nothing is recorded (S-F7 records from here on)" say-err ret end
    dbg-run-cmd
end

#dbg-record [*] -> [*]
# The program recorded from here on, or no more.
word dbg-record
    g_dbg_state @ DS_STOP != if "the program is not stopped" say-err ret end
    dbg-recording? if "record off" else "record" end DK_SAY 0 dbg-send
    "state" DK_QUIET 0 dbg-send
end

#dbg-last-write [*, expr | expr_len] -> [*]
# Back to the line that wrote it last.
word dbg-last-write
    let a n in
        n 0 == if "nothing here to look for" say-err ret end
        "last-write " a n str_cat
        let ca cn in ca cn dbg-back ca cn str_free end
    end
end

#trim-access [*, addr | len] -> [*, addr | len]
# Without the !, @, +! or :Type at its end.
word trim-access
    let a n in
        a n 58 index_of_byte dup 0 > if n! else drop end
        while n 1 > if "!@" a n 1 - + u8@ index_of_byte 0 >= else 0 end do n 1 - n! end
        n 1 > if a n 1 - + u8@ 43 == if n 1 - n! end end
        a n
    end
end

#name-end? [* | byte] -> [* | flag]
# Whether an L2 name ends there.
word name-end? let c in c 32 <= "()[]{},;\"#" c index_of_byte 0 >= or end end

#dbg-write-here [*] -> [*]
# Back to the line that last wrote the name under the cursor, with its field
# (p.x of p.x@).
word dbg-write-here
    cline ltext cpos cline lstart -
    let ta tn from in
        from
        let to in
            while from 0 > if ta from 1 - + u8@ name-end? not else 0 end do from 1 - from! end
            while to tn < if ta to + u8@ name-end? not else 0 end do to 1 + to! end
            ta from + to from - trim-access dbg-last-write
        end
        ta tn str_free
    end
end

#dbg-slow-end [*] -> [*]
word dbg-slow-end g_dbg_slow @ if g_dbg_slow @ ev_cancel 0 g_dbg_slow! end end

#dbg-running [*] -> [*]
# The program did not stop at once: its line and its values are no more what
# is shown (a step that is done in a moment leaves them until the next).
word dbg-running
    g_dbg_state @ DS_RUN != if ret end
    0 g_dbg_at!
    g_dbg_json @ if g_dbg_json @ json_free 0 g_dbg_json! 0 g_dbg_st! end
    1 g_dbg_ser+!
    dbg-panel-make
end

#dbg-close [*] -> [*]
# The debugger let go (its input's end ends it, and the program).
word dbg-close
    g_dbg_w @ if g_dbg_w @ ev_cancel 0 g_dbg_w! end
    dbg-slow-end
    dbg-live? if g_dbg_in @ close ignore g_dbg_out @ close ignore -1 g_dbg_in! -1 g_dbg_out! end
    DS_OFF g_dbg_state! 0 g_dbg_at! 0 g_dbg_temp! 0 g_dbg_pid!
    g_dbg_waits @ da_clear drop g_dbg_buf @ strbuf_reset drop
    g_dbg_json @ if g_dbg_json @ json_free 0 g_dbg_json! 0 g_dbg_st! end
    1 g_dbg_ser+!
    g_bps @ da_len for i in g_bps @ i da_get let p:Bp in 0 p.num! 0 p.nocode! end end
    dsrcs-free
    cdb-close
    dbg-panel-make
end

#dbg-eof [*] -> [*]
# l2db ended (or never started: the build failed).
word dbg-eof
    g_dbg_state @
    let st in
        g_dbg_pid @ st DS_BUILD == and if dbg-close "l2db did not start (l2 db --attach PID says why)" say-err ret end
        g_dbg_file @ g_dbg_filen @ buf-find
        dbg-close
        st DS_BUILD == if
            "the build failed: see the program's window" say-err
            # (the errors beside the text)
            dup if check-buf else drop end
            "the build failed: see the program's window" say-err
        else drop "the debugger ended" say end
    end
end

#dbg-read [* | wait_ms] -> [* | n]
# What l2db wrote, read once and its whole lines taken: 0 when nothing came
# in time, -1 at its end.
word dbg-read
    g_dbg_out @ POLLIN rot wait_fd 0 <= if 0 ret end
    g_dbg_buf @ 65536 strbuf_reserve g_dbg_buf!
    g_dbg_out @ g_dbg_buf @ strbuf_data g_dbg_buf @ strbuf_len + 65536 syscall.read
    let n in
        n 0 <= if dbg-eof -1 ret end
        g_dbg_buf @ 8 + n +!
        begin
            g_dbg_buf @ strbuf_str 10 index_of_byte
            let k in
                k 0 < if break end
                g_dbg_buf @ strbuf_str drop k str_copy
                g_dbg_buf @ strbuf_str k 1 + - swap k 1 + + swap str_copy
                let la ln ra rn in
                    g_dbg_buf @ strbuf_reset ra rn strbuf_append g_dbg_buf! ra rn str_free
                    la ln json_parse dup if dbg-answer else drop end
                    la ln str_free
                end
            end
            dbg-live? not if break end
        again
        n
    end
end

#dbg-ready [* | events] -> [*]
# The loop's: something came.
word dbg-ready drop 0 dbg-read drop draw g_scr @ tui_render end

#dbg-pump [*] -> [*]
# Without a terminal: the answers waited for (as long as a build takes; a
# program that runs on or waits for input, 1.5 seconds).
word dbg-pump
    dbg-live? not if ret end
    begin
        g_dbg_waits @ da_len 0 == dbg-live? not or if break end
        g_dbg_state @ DS_BUILD == if 30000 else 1500 end dbg-read 0 == if dbg-running break end
    again
end

# ---------------------------------------------------------------------------
#  Its answers
# ---------------------------------------------------------------------------

#json-text [*, node, key | key_len] -> [*, addr | len]
word json-text json_get dup if json_str else 0 end end

#json-num [*, node, key | key_len] -> [* | n]
word json-num json_get dup if json_int end end

#dbg-answer [* | node] -> [*]
# A line of l2db's.
word dbg-answer
    let nd in
        nd "running" json_get if DS_RUN g_dbg_state! 0 g_dbg_at! nd json_free ret end
        nd "id" json-num
        let id in
            g_dbg_waits @ da_len 3 / for i in
                g_dbg_waits @ i 3 * da_get id == if
                    g_dbg_waits @ i 3 * 1 + da_get g_dbg_waits @ i 3 * 2 + da_get
                    3 for g_dbg_waits @ i 3 * da_remove 2drop end
                    nd -rot dbg-answer-to ret
                end
            end
        end
        nd json_free
    end
end

#dbg-answer-to [*, node, kind | arg] -> [*]
word dbg-answer-to
    let nd kind arg in
        nd "text" json-text
        let ta tn in
            kind DK_BREAK == arg 0 != and if
                arg nd "breakpoint" json_get
                let p:Bp b in
                    b if b "n" json-num p.num! 0 p.nocode! else 1 p.nocode! ta tn first-line say end
                end
                dbg-panel-make
            end
            kind DK_TEMP == if nd "breakpoint" json_get dup if "n" json-num g_dbg_temp! else drop ta tn first-line say-err end end
            kind DK_SAY == if
                ta tn rtrim 10 index_of_byte 0 >= if ta tn popup else ta tn rtrim say end
            end
            nd "detached" json_get if dbg-left nd json_free ret end
            nd "end" json_get
            let e in e if e kind dbg-ended nd json_free ret end end
            nd "state" json_get
            let s in
                s 0 == kind DK_ATTACH == and if
                    ta tn rtrim 10 index_of_byte 0 >= if ta tn popup end
                    ta tn first-line say-err
                    dbg-close nd json_free ret
                end
                s 0 == if
                    # (a command that did not run it after all)
                    kind DK_RUN == if g_dbg_state @ DS_RUN == if DS_STOP g_dbg_state! end tn if ta tn first-line say-err end end
                    nd json_free ret
                end
                g_dbg_json @ if g_dbg_json @ json_free end
                nd g_dbg_json! s g_dbg_st! 1 g_dbg_ser+!
                DS_STOP g_dbg_state!
                s ta tn dbg-stopped
            end
        end
    end
end

#dbg-left [*] -> [*]
# The program that ran before goes on without the debugger.
word dbg-left
    "detached from " g_dbg_pid @ int>str str_cat ": it runs on" str_cat
    dbg-close dbg-panel-close say-str
end

#first-line [*, addr | len] -> [*, addr | len]
word first-line 2dup 10 index_of_byte dup 0 >= if nip else drop end end

#dbg-ended [*, end | kind] -> [*]
# The program ended.
word dbg-ended
    let e kind in
        DS_END g_dbg_state! 0 g_dbg_at! 1 g_dbg_ser+!
        dbg-temp-off
        # (a kill that something else asked for says nothing)
        kind DK_QUIET != if
            e "signal" json-text
            let sa sn in
                64 strbuf_new g_dbg_ct @ if "the compile ended " else "the program ended " end strbuf_append
                sn if "by " strbuf_append sa sn strbuf_append else "with exit code " strbuf_append e "code" json-num strbuf_append_int end
                g_dbg_fault @ if "  (" strbuf_append g_dbg_fault @ g_dbg_faultn @ strbuf_append 41 strbuf_append_char end
                strbuf_detach
                sn e "code" json-num or if say-err-str else say-str end
            end
        end
        g_dbg_json @ if g_dbg_json @ json_free 0 g_dbg_json! 0 g_dbg_st! end
        dbg-panel-make
    end
end

#dbg-temp-off [*] -> [*]
# The breakpoint that stopped it at the start deleted.
word dbg-temp-off
    g_dbg_temp @ if
        "delete " g_dbg_temp @ int>str str_cat
        let a n in a n DK_QUIET 0 dbg-send a n str_free end
        0 g_dbg_temp!
    end
end

#frame-at [* | i] -> [* | frame]
# The state's frame i (0: none).
word frame-at
    let i in
        g_dbg_st @ 0 == if 0 ret end
        g_dbg_st @ "frames" json_get
        let fs in fs 0 == if 0 ret end i fs json_len < if fs i json_at else 0 end end
    end
end

#dbg-frame [*] -> [* | frame]
# The frame shown: the one looked at, or the first of its callers that has
# a line in a file (0: none).
word dbg-frame
    g_dbg_st @ 0 == if 0 ret end
    g_dbg_st @ "frame" json-num
    begin
        dup frame-at
        let i f in
            f 0 == if 0 ret end
            f "line" json-num if f ret end
            i 1 +
        end
    again
end

#own-frame [*] -> [* | i]
# The innermost frame in a file that is not the stdlib's (0: none).
word own-frame
    "stdlib/" root-file g_dbg_st @ "frames" json_get
    let ra rn fs in
        0
        fs json_len for i in
            fs i json_at "file" json-text
            let a n in n if a n ra rn starts_with? not if drop i break end end end
        end
        ra rn str_free
    end
end

#frame-text [*, sb | frame] -> [* | sb]
# WORD  FILE:LINE, the line as the file's buffer has it now.
word frame-text
    let sb f in
        sb f "word" json-text strbuf_append
        f "line" json-num
        let l in
            l if f "file" json-text buf-find dup if l 1 - dbg-now-line 1 + l! else drop end end
            l if "  " strbuf_append f "file" json-text rel-path strbuf_append 58 strbuf_append_char l strbuf_append_int end
        end
    end
end

#dbg-stopped [*, state, text | text_len] -> [*]
# The program stopped (or another frame is looked at): its line shown, what
# stopped it said.
word dbg-stopped
    let s ta tn in
        s "reason" json-text
        let ra rn in
            rn if dbg-temp-off end
            0 g_dbg_at!
            dbg-frame
            let f in
                cdb-show
                f if f dbg-show-line end
                rn if
                    g_dbg_fault @ if g_dbg_fault @ g_dbg_faultn @ str_free 0 g_dbg_fault! end
                    64 strbuf_new
                    ra rn "signal" streq if
                        s "signal" json-text strbuf_append " in " strbuf_append 0 frame-at dup if frame-text else drop end
                        # (a fault in code of no line: where that was called)
                        0 frame-at dup if "line" json-num 0 == f 0 != and if ", from " strbuf_append f frame-text end else drop end
                        dup strbuf_str str_copy g_dbg_faultn! g_dbg_fault!
                        strbuf_detach say-err-str
                    elif "written record start present" ra rn word-in? if
                        # (what l2db says of it: "m is written here", why a recording ends)
                        ta tn first-line strbuf_append
                        ra rn "written" streq ra rn "start" streq or if ": " strbuf_append 0 frame-at dup if frame-text else drop end end
                        strbuf_detach ra rn "record" streq if say-err-str else say-str end
                    else
                        dbg-past if "in the past: " strbuf_append end
                        ra rn "breakpoint" streq if "breakpoint: " strbuf_append elif ra rn "pause" streq if "paused: " strbuf_append
                        elif ra rn "attach" streq if "attached to " strbuf_append g_dbg_pid @ strbuf_append_int ": " strbuf_append end
                        ra rn "attach" streq if own-frame let k in k frame-at k if k dbg-frame-go end end else 0 frame-at end dup if frame-text else drop end
                        # (a condition that could not be computed)
                        ta tn "the condition of" starts_with? if
                            strbuf_reset ta tn first-line strbuf_append strbuf_detach say-err-str
                        else strbuf_detach say-str end
                    end
                end
            end
            g_dbg_auto @ rn 0 != and if 0 g_dbg_auto! dbg-panel-open end
        end
        dbg-panel-make
    end
end

#dbg-window [* | buf] -> [* | win]
# The window the program's line is shown in: the current one or another that
# shows its file, else one that shows a file.
word dbg-window
    # (:debug --ct's window of the line being read is not one)
    let b in
        cbuf b == g_win @ cdb-not-window? not and if g_win @ ret end
        g_wins @ da_len for i in g_wins @ i da_get dup Win.buf@ b == over cdb-not-window? not and if ret end drop end
        cbuf git-file? g_win @ cdb-not-window? not and if g_win @ ret end
        g_wins @ da_len for i in g_wins @ i da_get dup Win.buf@ git-file? over cdb-not-window? not and if ret end drop end
        g_win @
    end
end

#dbg-show-line [* | frame] -> [*]
# The frame's line: its file open, the cursor there, the current window kept
# (while text is typed or selected in it, only its mark: the cursor stays).
word dbg-show-line
    let f in
        f "file" json-text
        let pa pn in
            pa pn is_file? not if ret end
            pa pn buf-open
            let b in
                b g_dbg_at! f "line" json-num 1 - g_dbg_atl!
                b dbg-window
                let w in
                    w g_win @ == g_mode @ M_NORMAL != and if ret end
                    g_win @ w g_win!
                    b cbuf != if jump-push w b win-show end
                    b g_dbg_atl @ dbg-now-line
                    let l in
                        cline l != if l first-nonblank cpos! set-want end
                        cbuf l folds-open-at
                    end
                    scroll-to-cursor
                    g_win!
                end
            end
        end
    end
end

# ---------------------------------------------------------------------------
#  Beside the text
# ---------------------------------------------------------------------------

#dbg-signs? [* | buf] -> [* | flag]
# Whether the buffer's gutter has a column for breakpoints.
word dbg-signs? dup cdb-signs? over bps-in? or swap g_dbg_at @ == g_dbg_at @ 0 != and or end

#dbg-line? [*, buf | line] -> [* | flag]
# Whether the program is stopped at the line.
word dbg-line?
    let b l in
        g_dbg_at @ b == g_dbg_at @ 0 != and if b g_dbg_atl @ dbg-now-line l == else 0 end
    end
end

#dbg-sign [*, buf | line] -> [*, addr, len | color]
# The line's sign ("" for none): the program's line, the one a compile reads
# (:debug --ct), a breakpoint (one with a condition; one l2db has no code for).
word dbg-sign
    let b l in
        b l bp-at
        let p in
            b l dbg-line? if dbg-past if "◀" TUI_CYAN ret end "▶" p if TUI_RED else TUI_YELLOW end ret end
            b l cdb-line? if "▷" p if TUI_RED else TUI_YELLOW end ret end
            p 0 == if "" 0 ret end
            p Bp.nocode@ if "○" TUI_RED ret end
            p Bp.cond@ if "◆" TUI_RED ret end
            "●" TUI_RED
        end
    end
end

#note-name [*, addr | len] -> [*, addr | len]
# The name a word of the text reads or sets: b.at.x@, i!, b:Box without what
# follows the name.
word note-name
    let a n in
        0 while dup n < if a over + u8@ ".:!@+" rot index_of_byte 0 < else 0 end do 1 + end
        let k in a k end
    end
end

#line-names? [*, line, name | name_len] -> [* | flag]
# Whether the line names the local (its comment and strings aside).
word line-names?
    let l na nn in
        l ltext
        let a n in
            0
            let i in
                begin
                    while i n < if a i + u8@ 33 < else 0 end do i 1 + i! end
                    i n >= if break end
                    a i + u8@ 35 == if break end
                    i
                    let from in
                        a i + u8@ 34 == if
                            i 1 + i!
                            while i n < if a i + u8@ 34 != else 0 end do a i + u8@ 92 == if i 2 + i! else i 1 + i! end end
                            i 1 + i!
                        else
                            while i n < if a i + u8@ 32 > else 0 end do i 1 + i! end
                            a from + i from - note-name na nn streq if a n str_free 1 ret end
                        end
                    end
                again
            end
            a n str_free 0
        end
    end
end

#dbg-notes-make [*] -> [*]
# The values at the lines' ends of the current buffer, which has the
# program's line: each local at the nearest line at or above it, in the
# definition, that names it.
word dbg-notes-make
    g_dbg_notes @ da_len 3 / for i in g_dbg_notes @ i 3 * 1 + da_get g_dbg_notes @ i 3 * 2 + da_get str_free end
    g_dbg_notes @ da_clear drop
    g_dbg_ser @ g_dbg_nser! g_changes @ g_dbg_nchg!
    g_dbg_st @ 0 == if ret end
    g_dbg_st @ "locals" json_get cbuf g_dbg_atl @ dbg-now-line
    let ls cl in
        ls 0 == if ret end
        ls json_len for i in
            ls i json_at "name" json-text ls i json_at "value" json-text
            let na nn va vn in
                cl
                begin
                    dup na nn line-names? if
                        64 strbuf_new na nn strbuf_append " = " strbuf_append va vn vn 60 min utf8_truncate strbuf_append
                        vn 60 > if "…" strbuf_append end
                        strbuf_detach dbg-note-add break
                    end
                    # (up to the definition's first line)
                    dup 0 > if dup indented? else 0 end not if drop break end
                    1 -
                again
            end
        end
    end
end

#dbg-note-add [*, line, addr | len] -> [*]
# The text (a new string) at the line's end, after what is there.
word dbg-note-add
    let l a n in
        g_dbg_notes @ da_len 3 / for i in
            g_dbg_notes @ i 3 * da_get l == if
                g_dbg_notes @ i 3 * 1 + da_get g_dbg_notes @ i 3 * 2 + da_get
                let oa on in
                    64 strbuf_new oa on strbuf_append "  " strbuf_append a n strbuf_append oa on str_free a n str_free strbuf_detach
                    let xa xn in g_dbg_notes @ i 3 * 1 + xa da_set_at g_dbg_notes @ i 3 * 2 + xn da_set_at end
                end
                ret
            end
        end
        g_dbg_notes @ l da_push a da_push n da_push g_dbg_notes!
    end
end

#dbg-note [*, buf | line] -> [*, addr | len]
# What the line's end shows: a breakpoint's condition, the locals' values.
word dbg-note
    let b l in
        b g_dbg_at @ == g_dbg_at @ 0 != and if
            g_dbg_nser @ g_dbg_ser @ != g_dbg_nchg @ g_changes @ != or if dbg-notes-make end
            g_dbg_notes @ da_len 3 / for i in
                g_dbg_notes @ i 3 * da_get l == if g_dbg_notes @ i 3 * 1 + da_get g_dbg_notes @ i 3 * 2 + da_get ret end
            end
        end
        g_bps @ da_len if
            b l bp-at
            let p in p if p Bp.cond@ if g_dbg_cond @ strbuf_reset "if " strbuf_append p Bp.cond@ p Bp.condn@ strbuf_append strbuf_str ret end end end
        end
        ""
    end
end

# ---------------------------------------------------------------------------
#  The panel
# ---------------------------------------------------------------------------

#dbg-panel? [* | buf] -> [* | flag]
word dbg-panel? dup 0 != swap g_dbg_panel @ == and end

#dbg-panel-window [*] -> [* | win]
word dbg-panel-window
    g_wins @ da_len for i in g_wins @ i da_get dup Win.buf@ dbg-panel? if ret end drop end
    0
end

#dbg-row [*, sb, kind | which] -> [* | sb]
# The panel's line ended: what it is.
word dbg-row g_dbg_rows @ rot da_push swap da_push g_dbg_rows! 10 strbuf_append_char end

#cells-text [*, sb, name, name_len, stack | max] -> [* | sb]
# A stack: its count, its cells from the top.
word cells-text
    let sb na nn st m in
        st 0 == if sb ret end
        st "count" json-num st "top" json_get
        let n top in
            sb 10 strbuf_append_char na nn strbuf_append "  " strbuf_append n strbuf_append_int
            # (two lines: the empty one, the heading)
            g_dbg_rows @ DR_NONE da_push 0 da_push g_dbg_rows!
            DR_NONE 0 dbg-row sb!
            top json_len m min for i in
                sb "  " strbuf_append top i json_at
                let c in
                    # (a compile's are texts)
                    c json_type JSON_STRING == if c json_str strbuf_append
                    else
                        c json_int strbuf_append_int
                        c json_int 65535 > c json_int -65535 < or if "  0x" strbuf_append c json_int int>hex strbuf_append end
                    end
                end
                DR_NONE 0 dbg-row sb!
            end
            n m > if sb "  ..." strbuf_append DR_NONE 0 dbg-row sb! end
            sb
        end
    end
end

#dbg-head [*, sb, addr | len] -> [* | sb]
# An empty line and a heading.
word dbg-head
    let sb a n in
        sb DR_NONE 0 dbg-row a n strbuf_append DR_NONE 0 dbg-row
    end
end

#dbg-panel-text [*] -> [*, addr | len]
# What the panel shows (a new string), g_dbg_rows made for it.
word dbg-panel-text
    g_dbg_rows @ da_clear drop
    512 strbuf_new
    g_dbg_state @
    match
        [DS_BUILD] => "building" [DS_RUN] => "running  (p pauses)" [DS_STOP] => "stopped" [DS_END] => "ended" [_] => "not running  (:debug)"
    end
    strbuf_append
    g_dbg_state @ DS_END == g_dbg_pid @ 0 == and if "  (r runs it again)" strbuf_append end
    DR_NONE 0 dbg-row
    g_dbg_pid @ if "attached to " strbuf_append g_dbg_pid @ strbuf_append_int "  (S-F5 leaves it)" strbuf_append DR_NONE 0 dbg-row end
    g_dbg_state @ DS_STOP == if
        "c continue  n next  s step  f finish" strbuf_append DR_NONE 0 dbg-row
        dbg-past if
            "IN THE PAST (place " strbuf_append dbg-past strbuf_append_int "), read only" strbuf_append DR_NONE 0 dbg-row
            "c n s f forward, to the present at most" strbuf_append DR_NONE 0 dbg-row
        end
        dbg-recording? if "recorded: C N S F back, W who wrote it" strbuf_append DR_NONE 0 dbg-row end
    end
    dbg-live? g_dbg_built @ not and if
        g_dbg_srcs @ da_len for i in
            g_dbg_srcs @ i da_get
            let s:Dsrc in
                s dsrc-changed? if s.buf@ buf-name rel-path strbuf_append " is not what was built" strbuf_append g_dbg_pid @ 0 == if " (r builds it again)" strbuf_append end DR_NONE 0 dbg-row end
            end
        end
    end
    let sb in
        g_dbg_st @
        let s in
            s if
                sb "CALLS" dbg-head sb!
                s "frames" json_get
                let fs in
                    fs json_len for i in
                        sb i s "frame" json-num == if "> " else "  " end strbuf_append fs i json_at frame-text DR_FRAME i dbg-row sb!
                    end
                end
                sb cdb-panel sb!
                s "threads" json_get
                let ts in
                    ts if
                        sb "THREADS" dbg-head sb!
                        ts json_len for i in
                            ts i json_at
                            let t in
                                sb t "n" json-num s "thread" json-num == if "> " else "  " end strbuf_append
                                t "n" json-num strbuf_append_int "  " strbuf_append t frame-text DR_THREAD t "n" json-num dbg-row sb!
                            end
                        end
                    end
                end
                s "locals" json_get
                let ls in
                    ls json_len if
                        sb "LOCALS" dbg-head sb!
                        ls json_len for i in
                            sb "  " strbuf_append ls i json_at "name" json-text strbuf_append " = " strbuf_append
                            ls i json_at "value" json-text strbuf_append DR_LOCAL i dbg-row sb!
                        end
                    end
                end
            end
            g_dbg_watch @ strlist_len if
                sb "WATCHED" dbg-head sb!
                s if s "watches" json_get else 0 end
                let vs in
                    g_dbg_watch @ strlist_len for i in
                        sb "  " strbuf_append g_dbg_watch @ i strlist_get strbuf_append sb!
                        vs if i vs json_len < else 0 end if
                            vs i json_at
                            let v in
                                v "error" json-text
                                let ea en in
                                    sb en if ": " strbuf_append ea en strbuf_append else " = " strbuf_append v "value" json-text strbuf_append end sb!
                                end
                            end
                        end
                        sb DR_WATCH i dbg-row sb!
                    end
                end
            end
            g_bps @ da_len if
                sb "BREAKPOINTS" dbg-head sb!
                g_bps @ da_len for i in
                    g_bps @ i da_get
                    let p:Bp in
                        sb "  " strbuf_append p.buf@ buf-name rel-path strbuf_append 58 strbuf_append_char p bp-line 1 + strbuf_append_int
                        p.cond@ if " if " strbuf_append p.cond@ p.condn@ strbuf_append end
                        p.nocode@ if "  (no code there)" strbuf_append end
                        DR_BREAK i dbg-row sb!
                    end
                end
            end
            s if
                sb "DATA STACK" s "stack" json_get 16 cells-text sb!
                sb "RETURN STACK" s "rstack" json_get 16 cells-text sb!
            end
        end
        sb strbuf_detach
    end
end

#dbg-panel-make [*] -> [*]
# The panel's text made again, its windows where they were.
word dbg-panel-make
    g_dbg_panel @ 0 == if ret end
    dbg-line-counts g_dbg_lines!
    all-wins
    let ws in
        8 da_new
        ws da_len for i in
            ws i da_get
            let w:Win in w.buf@ dbg-panel? if w da_push w.buf@ Buf.tb@ w.cur@ tb_mark_pos tb_line_of da_push w.top@ da_push end end
        end
        let keep in
            dbg-panel-text
            let ta tn in
                g_dbg_panel @ ta tn tb_from dup tb_mark_saved buf-retext
                ta tn str_free
            end
            g_dbg_panel @ Buf.tb@
            let tb in
                keep da_len 3 / for i in
                    keep i 3 * da_get
                    let w:Win in
                        w.cur@ tb keep i 3 * 1 + da_get tb tb_line_count 1 - min tb_line_start tb_mark_set
                        keep i 3 * 2 + da_get tb tb_line_count 1 - min w.top!
                    end
                end
            end
            keep da_free
        end
    end
end

#dbg-line-counts [*] -> [* | n]
word dbg-line-counts
    0 g_dbg_srcs @ da_len for i in g_dbg_srcs @ i da_get Dsrc.buf@ Buf.tb@ tb_line_count + end
    g_bps @ da_len for i in g_bps @ i da_get Bp.buf@ Buf.tb@ tb_line_count + end
end

#dbg-panel-sync [*] -> [*]
# Before a draw: the panel's line numbers made again when lines were put in
# or taken away.
word dbg-panel-sync
    g_dbg_panel @ 0 == if ret end
    dbg-panel-window if dbg-line-counts g_dbg_lines @ != if dbg-panel-make end end
end

#dbg-panel-open [*] -> [*]
# The panel in a window at the right; the current window stays.
word dbg-panel-open
    dbg-panel-window if ret end
    g_dbg_panel @ 0 == if
        "" tb_from dup tb_mark_saved buf-new
        let b:Buf in "[debug]" str_copy b.namen! b.name! b g_dbg_panel! end
        dbg-panel-make
    end
    g_scr @ tui_cols 100 >= dbg-term-window
    let wide tw in
        g_win @
        # (a narrow screen: beside the program's window, at the bottom)
        wide not tw 0 != and if tw g_win! end
        wide tw 0 != or if NK_COLS else NK_ROWS end
        let kind in
            kind win-room? not if g_win! ret end
            kind g_dbg_panel @ win-split
            wide if kind 0 win-to-edge kind g_scr @ tui_cols 3 / 36 max win-resize
            else NK_ROWS g_scr @ tui_rows 3 / 5 max win-resize end
        end
        g_win!
    end
end

#dbg-term-window [*] -> [* | win]
# The program's window, 0 for none.
word dbg-term-window
    g_wins @ da_len for i in g_wins @ i da_get dup Win.buf@ g_dbg_term @ == g_dbg_term @ 0 != and if ret end drop end
    0
end

#dbg-panel-close [*] -> [*]
word dbg-panel-close dbg-panel-window dup if win-close else drop end end

#dbg-key [* | key] -> [* | done]
# A key in the panel, nothing half typed: Enter goes to the call or the
# breakpoint on the line, d takes a watched expression or a breakpoint away,
# w asks for one to watch; the rest run the program.
word dbg-key
    let k in
        cline 2 * dup g_dbg_rows @ da_len < if g_dbg_rows @ over da_get swap 1 + g_dbg_rows @ swap da_get else drop 0 0 end
        let kind i in
            k 87 == if
                kind DR_LOCAL == if g_dbg_st @ "locals" json_get i json_at "name" json-text dbg-last-write
                elif kind DR_WATCH == if g_dbg_watch @ i strlist_get trim-access dbg-last-write
                else "W: on a local or a watched expression" say-err end
                1 ret
            end
            k TUI_KEY_ENTER == if
                kind DR_FRAME == if i dbg-frame-go end
                kind DR_THREAD == if i dbg-thread-go end
                kind DR_BREAK == if i g_bps @ da_len < if g_bps @ i da_get bp-go end end
                1 ret
            end
            k 100 == if
                kind DR_WATCH == if i dbg-unwatch end
                kind DR_BREAK == if i g_bps @ da_len < if g_bps @ i da_get bp-drop dbg-panel-make end end
                1 ret
            end
        end
        k 99 == if "continue" dbg-run-cmd 1 ret end
        k 110 == if "next" dbg-run-cmd 1 ret end
        k 115 == if "step" dbg-run-cmd 1 ret end
        k 102 == if "finish" dbg-run-cmd 1 ret end
        k 67 == if "rcontinue" dbg-back 1 ret end
        k 78 == if "rnext" dbg-back 1 ret end
        k 83 == if "rstep" dbg-back 1 ret end
        k 70 == if "rfinish" dbg-back 1 ret end
        k 82 == if dbg-record 1 ret end
        k 112 == if dbg-pause 1 ret end
        k 114 == if dbg-restart 1 ret end
        k 119 == if c-cmdline g_cmd @ "dbg watch " tui_input_set 1 ret end
        k 113 == if dbg-panel-close 1 ret end
        0
    end
end

#bp-go [* | bp] -> [*]
# To the breakpoint's line.
word bp-go
    let p:Bp in
        p.buf@ dbg-window g_win!
        jump-push
        p.buf@ cbuf != if g_win @ p.buf@ win-show end
        p bp-line first-nonblank cpos! clamp-normal set-want
    end
end

# ---------------------------------------------------------------------------
#  Commands
# ---------------------------------------------------------------------------

#dbg-frame-go [* | i] -> [*]
# The caller i looked at: its line, its locals.
word dbg-frame-go
    g_dbg_state @ DS_STOP != if drop "the program is not stopped" say-err ret end
    int>str "frame " 2swap str_cat
    let a n in a n DK_QUIET 0 dbg-send a n str_free end
end

#dbg-thread-go [* | n] -> [*]
# The thread n looked at: its calls, its locals.
word dbg-thread-go
    g_dbg_state @ DS_STOP != if drop "the program is not stopped" say-err ret end
    int>str "thread " 2swap str_cat
    let a n in a n DK_QUIET 0 dbg-send a n str_free end
end

#dbg-watch [*, addr | len] -> [*]
word dbg-watch
    let a n in
        n 0 == if "watch: an expression" say-err ret end
        g_dbg_watch @ a n str_copy strlist_push g_dbg_watch!
        "watch " a n str_cat
        dbg-say
        dbg-panel-open dbg-panel-make
    end
end

#dbg-unwatch [* | i] -> [*]
# The i-th expression (from 0) no longer watched.
word dbg-unwatch
    let i in
        i 0 < i g_dbg_watch @ strlist_len >= or if "no such expression" say-err ret end
        g_dbg_watch @ i strlist_get str_free
        2 for g_dbg_watch @ i 2 * da_remove 2drop end
        "unwatch " i 1 + int>str str_cat
        dbg-say
        g_dbg_state @ DS_STOP == if "state" DK_QUIET 0 dbg-send end
        dbg-panel-make
    end
end

#dbg-pause [*] -> [*]
word dbg-pause
    g_dbg_state @ DS_RUN != if "the program is not running" say-err ret end
    "pause" DK_QUIET 0 dbg-send
end

#dbg-breaks-send [*] -> [*]
# Every breakpoint and watched expression told to a new debugger.
word dbg-breaks-send
    g_bps @ da_len for i in g_bps @ i da_get bp-send end
    g_dbg_watch @ strlist_len for i in
        "watch " g_dbg_watch @ i strlist_get str_cat
        dbg-say
    end
end

#dbg-go [*, temp | temp_len] -> [*]
# The program run from its start: to a breakpoint, to TEMP (FILE:LINE; "":
# main, when there is no breakpoint; of a compile, the first line it runs).
word dbg-go
    "run"
    let ta tn ra rn in
        tn 0 == g_bps @ da_len 0 == and if g_dbg_ct @ if "step" rn! ra! else "main" tn! ta! end end
        tn if
            "break " ta tn str_cat
            let ca cn in ca cn DK_TEMP 0 dbg-send ca cn str_free end
        end
        g_dbg_fault @ if g_dbg_fault @ g_dbg_faultn @ str_free 0 g_dbg_fault! end
        ra rn DK_RUN 0 dbg-send
        g_dbg_state @ DS_BUILD != if DS_RUN g_dbg_state! end
        0 g_dbg_at! dbg-panel-make
    end
end

#dbg-pipes [*] -> [*, cmd_in, ans_out, cmd_out | ans_in]
# The pipes to an l2db to be started and from it: its ends (open in what is
# started), then lev's (cmd_in -1: there are none).
word dbg-pipes
    open_pipe open_pipe
    let r1 w1 r2 w2 in
        r1 0 < r2 0 < or if "debug: no pipe" say-err -1 -1 -1 -1 ret end
        r1 F_SETFD 0 syscall.fcntl drop w2 F_SETFD 0 syscall.fcntl drop
        # (l2db writes to a pipe whose reader may be gone, and lev to one)
        g_lsp_pipe @ not if SIGPIPE lsp-sigpipe.cb signal_handle ignore 1 g_lsp_pipe! end
        r1 w2 w1 r2
    end
end

#dbg-listen [*, cmd_out | ans_in] -> [*]
# lev's ends of the pipes: the debugger is there.
word dbg-listen
    g_dbg_out! g_dbg_in! DS_BUILD g_dbg_state!
    g_headless @ not if g_loop @ g_dbg_out @ EPOLLIN &dbg-ready quot ev_on_fd g_dbg_w! end
end

#dbg-attach [* | pid] -> [*]
# The program that runs debugged: stopped where it is, and left running
# when the debugger goes.
word dbg-attach
    let pid in
        g_dbg_term @
        let old in
            dbg-close
            old if old dbg-term-close end
        end
        g_dbg_filen @ if g_dbg_file @ g_dbg_filen @ str_free "" g_dbg_filen! g_dbg_file! end
        1 g_dbg_built! 0 g_dbg_ct! 1 g_dbg_auto!
        dbg-pipes
        let r1 w2 w1 r2 in
            r1 0 < if ret end
            "l2" root-file r1 int>str "," str_cat w2 int>str str_cat
            let la ln ca cn in
                la ln cmd_new "db" cmd_arg "--control" cmd_arg ca cn cmd_arg "--attach" cmd_arg "" cmd_stdin cmd_group
                # (what a build of l2db says is not for the screen)
                O_WRONLY "/dev/null" rot 0 open_file
                let cmd null in
                    cmd -1 null null cmd_spawn_fds cmd cmd_free null close ignore
                    let kid in
                        la ln str_free ca cn str_free r1 close ignore w2 close ignore
                        kid 0 <= if w1 close ignore r2 close ignore "debug: l2 does not start" say-err ret end
                        g_headless @ not if g_loop @ kid q( drop ) ev_child drop end
                    end
                end
            end
            w1 r2 dbg-listen
        end
        pid g_dbg_pid!
        "attach " pid int>str str_cat let a n in a n DK_ATTACH 0 dbg-send a n str_free end
        dbg-breaks-send
        "debug: attaching" say
    end
end

#dbg-start [*, temp | temp_len] -> [*]
# The file (g_dbg_file) built with --debug and run under l2db in a window at
# the bottom, the one before gone.
word dbg-start
    let ta tn in
        g_dbg_term @
        let old in
            dbg-close
            old if old dbg-term-close end
        end
        1 g_dbg_auto!
        dbg-pipes
        let r1 w2 w1 r2 in
            r1 0 < if ret end
            r1 int>str "," str_cat w2 int>str str_cat
            let ca cn in
                g_dbg_built @ if "l2db" root-tool else "l2" root-file end
                let la ln in
                    la ln cmd_new g_dbg_built @ not if "db" cmd_arg end
                    g_dbg_ct @ if "--ct" cmd_arg end
                    "--control" cmd_arg ca cn cmd_arg g_dbg_file @ g_dbg_filen @ cmd_arg
                    g_dbg_args @ g_dbg_argsn @ split_ws let ws in ws strlist_len for i in ws i strlist_get cmd_arg end ws strlist_free end
                    la ln str_free ca cn str_free
                end
            end
            let cmd in
                g_win @ cbuf
                let w b in
                    "[debugged] " g_dbg_file @ g_dbg_filen @ path_base_of str_cat
                    let na nn in
                        g_term_wait @ 100 g_term_wait!
                        cmd na nn term-start g_term_wait!
                        na nn str_free
                    end
                    r1 close ignore w2 close ignore
                    cbuf term? not if w1 close ignore r2 close ignore ret end
                    cbuf g_dbg_term!
                    g_win @ w == if w b win-show else
                        NK_ROWS 0 win-to-edge NK_ROWS g_scr @ tui_rows 5 / 3 max win-resize
                        w g_win!
                    end
                end
            end
            w1 r2 dbg-listen
        end
        # (what the files have now is what is built)
        g_dbg_built @ not if g_bufs @ da_len for i in g_bufs @ i da_get dup git-file? if dup l2-file? if dsrc-of drop else drop end else drop end end end
        dbg-breaks-send
        ta tn dbg-go
        "debug: building" say
    end
end

#root-tool [*, name | name_len] -> [*, path | path_len]
# A tool of the tree (build/NAME), or the one on the PATH (a new string).
word root-tool
    let a n in
        "build/" a n str_cat 2dup root-file 2swap str_free
        2dup is_file? not if str_free a n str_copy end
    end
end

#dbg-term-close [* | buf] -> [*]
# A program's window before closed, its buffer deleted.
word dbg-term-close
    let b in
        g_bufs @ b da_find 0 < if ret end
        g_wins @ da_len for i in
            g_wins @ da_len 1 - i - 0 max
            let k in k g_wins @ da_len < if g_wins @ k da_get dup Win.buf@ b == if win-close else drop end end end
        end
        b buf-delete
    end
end

#dbg-again [*, temp | temp_len] -> [*]
# The program run from the start again: built again when a text changed.
word dbg-again
    let ta tn in
        dbg-live? not dbg-changed? or if
            dbg-write if ta tn dbg-start end
        else ta tn dbg-go end
    end
end

#dbg-write [*] -> [* | ok]
# The L2 files with changes written, before a build.
word dbg-write
    g_dbg_built @ if 1 ret end
    0 1
    let n ok in
        g_bufs @ da_len for i in
            g_bufs @ i da_get
            let b in
                b git-file? if b l2-file? b Buf.tb@ tb_modified? and if
                    # (a file not of this program: left alone)
                    b dbg-file? if b buf-write not if 0 ok! else n 1 + n! end end
                end end
            end
        end
        ok
    end
end

#dbg-file? [* | buf] -> [* | flag]
# Whether the buffer is the file debugged, or one the program debugged has
# shown or was open with it.
word dbg-file?
    let b in
        b Buf.tb@ tb_path g_dbg_file @ g_dbg_filen @ streq if 1 ret end
        g_dbg_srcs @ da_len for i in g_dbg_srcs @ i da_get Dsrc.buf@ b == if 1 ret end end
        0
    end
end

#dbg-restart [*] -> [*]
word dbg-restart
    g_dbg_pid @ if "a program lev is attached to is not started again (:dbg stop leaves it)" say-err ret end
    g_dbg_filen @ 0 == if "nothing was debugged yet (:debug)" say-err ret end
    "" dbg-again
end

#dbg-stop [*] -> [*]
# The program and the debugger ended, the panel closed (a program attached
# to runs on).
word dbg-stop
    dbg-live? not if "no debugger running" say-err ret end
    g_dbg_pid @ g_dbg_state @ DS_END != and if dbg-left ret end
    dbg-close dbg-panel-close
    "debugging ended" say
end

#dbg-here [*] -> [*, addr, len | ok]
# The cursor's line as l2db names it (FILE:LINE of the text built, a new
# string).
word dbg-here
    cbuf l2-file? not if "not an L2 file" say-err 0 0 0 ret end
    dbg-live? dbg-changed? not and if cbuf cline dbg-built-line else cline end
    let l in
        l 0 < if "the program has not this line (:debug builds it again)" say-err 0 0 0 ret end
        cbuf buf-abs
        let pa pn in
            64 strbuf_new pa pn strbuf_append 58 strbuf_append_char l 1 + strbuf_append_int pa pn str_free strbuf_detach 1
        end
    end
end

#dbg-until [*] -> [*]
# Run to the cursor's line (from the start, when the program does not run).
word dbg-until
    dbg-here not if 2drop ret end
    let a n in
        g_dbg_state @ DS_STOP == if
            "until " a n str_cat let ca cn in ca cn dbg-run-cmd ca cn str_free end
        else
            dbg-live? not if dbg-file-here end
            g_dbg_state @ DS_RUN == if "the program is running (F6 pauses it)" say-err
            elif g_dbg_pid @ if dbg-restart
            else a n dbg-again end
        end
        a n str_free
    end
end

#dbg-file-here [*] -> [*]
# The current file is the one to debug, when none was.
word dbg-file-here
    g_dbg_filen @ 0 == if ctb tb_path path_abs g_dbg_filen! g_dbg_file! end
end

#dbg-continue [*] -> [*]
# F5: the program goes on, or starts.
word dbg-continue
    g_dbg_state @ DS_STOP == if "continue" dbg-run-cmd ret end
    g_dbg_state @ DS_RUN == g_dbg_state @ DS_BUILD == or if "the program is running (F6 pauses it)" say-err ret end
    g_dbg_state @ DS_END == if dbg-restart ret end
    "" ex-debug-with
end

#ex-debug-with [*, args | args_len] -> [*]
# The current file debugged with the arguments.
word ex-debug-with
    let a n in
        cbuf l2-file? not if "debug: not an L2 file" say-err ret end
        0 g_dbg_built! a n cdb-take n! a!
        dsrcs-free
        ctb tb_path path_abs g_dbg_filen! g_dbg_file!
        a n str_copy g_dbg_argsn! g_dbg_args!
        ctb tb_modified? if ex-write-plain not if ret end end
        "" dbg-start
    end
end

#ex-write-plain [*] -> [* | ok]
# The current buffer written, without what :w's argument would do.
word ex-write-plain cbuf buf-write dup if write-said "write" hooks-run end end

#ex-debug [*] -> [*]
# :debug [ARGS]: the L2 file built with --debug and run under the debugger,
# stopped at the first breakpoint, or in main; :debug! PROGRAM [ARGS]: a
# program built already; :debug --attach PID: one that runs; :debug --ct
# [OPTIONS]: the compile-time code of the file (lev_ctdebug.sl).
word ex-debug
    ex-arg "--attach" starts_with? if
        ex-arg 8 - swap 8 + swap trim parse_int
        let pid ok in ok pid 0 > and if pid dbg-attach else "debug --attach: the number of a process" say-err end end
        ret
    end
    g_bang @ not if ex-arg ex-debug-with ret end
    ex-arg dup 0 == if 2drop "debug!: a program" say-err ret end
    2dup 32 index_of_byte
    let a n k in
        k 0 < if n k! end
        a k is_file? not if "debug!: no program " a k str_cat say-err-str ret end
        a k path_abs g_dbg_filen! g_dbg_file!
        a k + n k - trim str_copy g_dbg_argsn! g_dbg_args!
        1 g_dbg_built! 0 g_dbg_ct!
        "" dbg-start
    end
end command "debug"

#ex-dbg [*] -> [*]
# :dbg CMD: the debugger's commands.
word ex-dbg
    ex-arg 2dup 32 index_of_byte
    let a n k in
        k 0 < if n k! end
        a k a k + n k - trim
        let wa wn ra rn in
            wn 0 == if dbg-panel-window if dbg-panel-close else dbg-panel-open end ret end
            "continue c" wa wn word-in? if dbg-continue ret end
            "until u" wa wn word-in? rn 0 == and if dbg-until ret end
            "restart run r" wa wn word-in? if dbg-restart ret end
            "stop quit kill" wa wn word-in? if dbg-stop ret end
            "detach de" wa wn word-in? g_dbg_pid @ 0 != and if dbg-stop ret end
            "pause" wa wn word-in? if dbg-pause ret end
            "watch w" wa wn word-in? if ra rn dbg-watch ret end
            "unwatch" wa wn word-in? if ra rn parse_int if 1 - dbg-unwatch else drop "unwatch: a number, from 1" say-err end ret end
            "frame" wa wn word-in? if ra rn parse_int if dbg-frame-go else drop "frame: a number, from 0" say-err end ret end
            "thread t" wa wn word-in? if ra rn parse_int if dbg-thread-go else drop "thread: a number of the panel's" say-err end ret end
            "step s next n finish f stepi si until u" wa wn word-in? if a n dbg-run-cmd ret end
            "rstep rs rnext rn rfinish rf rcontinue rc rstepi rsi goto g" wa wn word-in? if a n dbg-back ret end
            "last-write lw" wa wn word-in? if ra rn dbg-last-write ret end
            "record rec" wa wn word-in? rn 0 == and if dbg-recording? not if dbg-record else "it is recorded already (:dbg record off ends it)" say end ret end
            dbg-live? not if "no debugger running (:debug starts one)" say-err ret end
            a n DK_SAY 0 dbg-send
            # (the panel says whether it is recorded)
            "record rec" wa wn word-in? g_dbg_state @ DS_STOP == and if "state" DK_QUIET 0 dbg-send end
        end
    end
end command "dbg"

#ex-break [*] -> [*]
# :break: a breakpoint at the cursor's line; :break if EXPR: one that stops
# only when that is not 0.  (A debugger in a window, :db, is told too.)
word ex-break
    cbuf l2-file? not if "breakpoints are for L2 files" say-err ret end
    ex-arg
    let a n in
        n if a n "if " starts_with? not if "break: nothing after it, or if EXPR" say-err ret end a 3 + n 3 - trim n! a! end
        cbuf cline a n bp-set drop
        dbg-panel-make
        "[db]" running-term
        let t in
            t if
                64 strbuf_new "break " strbuf_append ctb tb_path strbuf_append 58 strbuf_append_char
                cline 1 + strbuf_append_int n if " if " strbuf_append a n strbuf_append end 10 strbuf_append_char
                let sb in t sb strbuf_str term-send sb strbuf_free end
                "breakpoint sent to the debugger" say
            end
        end
    end
end command "break"

#ex-nobreak [*] -> [*]
# :nobreak: the cursor's line's breakpoint taken away; :nobreak!: all.
word ex-nobreak
    g_bang @ if
        while g_bps @ da_len do g_bps @ da_last bp-drop end
    else
        cbuf cline bp-at
        let p in p if p bp-drop else "no breakpoint on this line" say-err end end
    end
    dbg-panel-make
end command "nobreak"

#ex-breaks [*] -> [*]
# :breaks: the breakpoints on the quickfix list.
word ex-breaks
    "breakpoints" qf-clear
    g_bps @ da_len for i in
        g_bps @ i da_get
        let p:Bp in
            p.buf@ Buf.tb@ tb_path p bp-line 1 + 1
            32 strbuf_new p.cond@ if "if " strbuf_append p.cond@ p.condn@ strbuf_append "  " strbuf_append end
            p.buf@ Buf.tb@ p bp-line tb_line
            let la ln in la ln trim strbuf_append la ln str_free end
            strbuf_detach
            let ta tn in ta tn qf-add ta tn str_free end
        end
    end
    g_bps @ da_len 0 == if qf-refresh "no breakpoints (F9 sets one)" say ret end
    qf-done
end command "breaks"

#ses-break [*, path, path_len, line, cond | cond_len] -> [*]
# A session's breakpoint (the line from 0).
word ses-break
    let pa pn l ca cn in
        pa pn buf-open
        let b:Buf in l 0 >= l b.tb@ tb_line_count < and if b l ca cn bp-set drop end end
    end
end

#ses-watch [*, addr | len] -> [*]
# A session's watched expression.
word ses-watch let a n in g_dbg_watch @ a n str_copy strlist_push g_dbg_watch! end end

#ses-breaks-text [*, sb | buf] -> [* | sb]
# The buffer's breakpoints as a session's script makes them.
word ses-breaks-text
    let sb b:Buf in
        g_bps @ da_len for i in
            g_bps @ i da_get
            let p:Bp in
                p.buf@ b == if
                    b.tb@ tb_path ses-path
                    let pa pn in
                        sb pa pn l2-string 32 strbuf_append_char p bp-line strbuf_append_int 32 strbuf_append_char
                        p.cond@ if p.cond@ p.condn@ else "" end l2-string " ses-break\n" strbuf_append sb!
                        pa pn str_free
                    end
                end
            end
        end
        sb
    end
end

#ses-watches-text [* | sb] -> [* | sb]
word ses-watches-text
    let sb in
        g_dbg_watch @ strlist_len for i in sb g_dbg_watch @ i strlist_get l2-string " ses-watch\n" strbuf_append sb! end
        sb
    end
end

#margin-click [* | row] -> [* | done]
# A click in the margin of the current window: the line's breakpoint set, or
# taken away (1; 0 for a window that has none).
word margin-click
    let r in
        cbuf l2-file? not if 0 ret end
        cbuf g_win @ Win.top@ disp-start
        r g_win @ Win.row@ - for cbuf swap disp-next end
        let l in l nlines < if cbuf l bp-toggle end end
        1
    end
end

#dbg-keys [*] -> [*]
# The keys (in define-keys).
word dbg-keys
    KM_NORMAL "<F9>" q( cbuf cline bp-toggle ) key-map
    KM_NORMAL "gb" q( cbuf cline bp-toggle ) key-map
    KM_NORMAL "<S-F9>" q( c-cmdline g_cmd @ "break if " tui_input_set ) key-map
    KM_NORMAL "gB" q( c-cmdline g_cmd @ "break if " tui_input_set ) key-map
    KM_NORMAL "<F5>" q( dbg-continue ) key-map
    KM_NORMAL "<S-F5>" q( dbg-stop ) key-map
    KM_NORMAL "<C-F5>" q( dbg-restart ) key-map
    KM_NORMAL "<F6>" q( dbg-pause ) key-map
    KM_NORMAL "<F8>" q( dbg-until ) key-map
    KM_NORMAL "<F10>" q( "next" dbg-run-cmd ) key-map
    KM_NORMAL "<F11>" q( "step" dbg-run-cmd ) key-map
    KM_NORMAL "<S-F11>" q( "finish" dbg-run-cmd ) key-map
    KM_NORMAL "<F12>" q( "finish" dbg-run-cmd ) key-map
    KM_NORMAL "<S-F7>" q( dbg-record ) key-map
    KM_NORMAL "<F7>" q( "rcontinue" dbg-back ) key-map
    KM_NORMAL "<C-F10>" q( "rnext" dbg-back ) key-map
    KM_NORMAL "<C-F11>" q( "rstep" dbg-back ) key-map
    KM_NORMAL "<C-F12>" q( "rfinish" dbg-back ) key-map
    KM_NORMAL "<S-F8>" q( dbg-write-here ) key-map
end

#dbg-key-docs [*] -> [*]
word dbg-key-docs
    KM_NORMAL "DEBUGGING (see |debugging|)" doc-key-head
    KM_NORMAL "<F9> gb" "a breakpoint on the line, or none" doc-key
    KM_NORMAL "<S-F9> gB" "one with a condition (:break if EXPR)" doc-key
    KM_NORMAL "<F5>" "the L2 file run under the debugger; stopped, it goes on" doc-key
    KM_NORMAL "<S-F5> <C-F5>" "the debugger ended; the program started again" doc-key
    KM_NORMAL "<F6>" "the running program stopped where it is" doc-key
    KM_NORMAL "<F8>" "run to the cursor's line" doc-key
    KM_NORMAL "<F10> <F11>" "to the next line: over the words called, into them" doc-key
    KM_NORMAL "<F12> <S-F11>" "until the word returns" doc-key
    KM_NORMAL "<S-F7>" "the program recorded from here on, to go back in; no more" doc-key
    KM_NORMAL "<F7>" "back to the last breakpoint, or the recording's start" doc-key
    KM_NORMAL "<C-F10> <C-F11> <C-F12>" "back: to the line before (over words, into them), to the call" doc-key
    KM_NORMAL "<S-F8>" "back to the line that last wrote the name under the cursor" doc-key
end

#dbg-cmd-docs [*] -> [*]
word dbg-cmd-docs
    "debug" ":debug [ARGS]" "the L2 file built with --debug and run with ARGS under the debugger, in a window of its own: it stops at the breakpoints, or in main when there are none.  :debug! PROGRAM [ARGS] runs a program built already, :debug --attach PID debugs one that runs, :debug --ct the macros, compile-time words and handlers the compiler runs for the file" doc-cmd
    "dbg" ":dbg [CMD]" "the debugger's panel opened or closed; or a command: continue, next, step, finish, until, pause, restart, stop, frame N, thread N, watch EXPR, unwatch N, print EXPR, record, rnext, rstep, rfinish, rcontinue, last-write EXPR, goto N and l2db's others" doc-cmd
    "break" ":break [if EXPR]" "a breakpoint at the cursor's line, stopping only when EXPR is not 0 (sent to a :db window too)" doc-cmd
    "nobreak" ":nobreak[!]" "the line's breakpoint taken away; with !, all of them" doc-cmd
    "breaks" ":breaks" "the breakpoints on the quickfix list" doc-cmd
end

#help-debugging [* | sb] -> [* | sb]
# The debugging topic's text.
word help-debugging
    "DEBUGGING

<F9> sets a breakpoint on the cursor's line (a click in the margin does
too), <F5> builds the L2 file with --debug and runs it.  Its output and its
input have a window at the bottom (i there types to it).  At a stop the
file is shown with the program's line, the locals' values are beside the
lines that name them, and a panel shows the calls, the locals, the watched
expressions, the breakpoints and the stacks.  Without a breakpoint the
program stops at main's first line.

IN THE MARGIN
" strbuf_append
    "●" "a breakpoint: it moves with the text, and :mksession keeps it" help-row
    "◆" "one with a condition (shown at the line's end)" help-row
    "○" "one at a line that has no code, or that the program built has not" help-row
    "▶" "the program's line" help-row
    "◀" "the line looked at in the past" help-row
    "▷" "the line a compile is reading (:debug --ct)" help-row
    "
KEYS
" strbuf_append
    KM_NORMAL "<F9> <S-F9> <F5> <S-F5> <F6> <F8> <F10> <F12> <S-F7> <F7> <C-F10> <S-F8>" help-keys-of
    "
IN THE PANEL
" strbuf_append
    "<CR>" "to the call or the thread on the line (its locals are shown then), to the breakpoint" help-row
    "c n s f" "continue, next, step, finish" help-row
    "C N S F" "the same back, in what is recorded" help-row
    "R W" "record from here on, or no more; back to who wrote the local or the watched expression on the line" help-row
    "p r" "pause; run it from the start again" help-row
    "w d" "an expression to watch; the one, or the breakpoint, on the line away" help-row
    "q" "the panel closed (:dbg opens it)" help-row
    "
Expressions (:dbg print, :dbg watch, a condition) are L2's words on the
program's data stack: locals, p.x@ on one with a struct's address, globals,
numbers, \"text\", loads, arithmetic and comparisons: :break if i 3 ==.
Nothing in the program changes.

Text changed while the program runs keeps the marks right; <F5> after its
end, and :dbg restart, build it again then (the files with changes are
written).  When the build fails, its window has the compiler's errors and
the lines their marks.  :debug --attach PID stops a program that runs
where it is; :dbg stop (<S-F5>) takes the breakpoints out and leaves it
running, and so does the end of lev.  :db is l2db itself in a window, with
its prompt.

GOING BACK
<S-F7> records the program from where it is stopped (it runs slower then).
After that, at a breakpoint, at the program's end or when it crashed,
<C-F10> and <C-F11> go back a line, <C-F12> to the call, <F7> to the
breakpoint before, and <S-F8> to the line that last wrote the name under
the cursor (p.x too).  In the past the margin has ◀, the panel says so and
everything shown is what it was then; nothing can be changed there.  The
usual keys go forward again, to the present at most: the next one there runs
the program on.  One thread is recorded: a second one, or another program
run in its place, ends it (docs/tools.md has all of it).

COMPILE-TIME CODE
:debug --ct steps through what the compiler runs for the file: macros,
compile-time words (template.sl's and enum.sl's too), event handlers and
rewrites, with the same keys and breakpoints; without one it stops at the
first line.  A window above the code shows the line being read (▷), and the
panel the token, what a text macro expands to and the text emitted.  An
error raised stops it there, before it is reported (:dbg errors off).
Expressions are compile-time words: :dbg print expr list-length.

COMMANDS
" strbuf_append
    "debug dbg break nobreak breaks db" help-cmds-of
end
