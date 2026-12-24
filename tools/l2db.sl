# l2db - a debugger for L2 programs (x86-64 Linux, through ptrace)
#
#   l2db PROGRAM [ARGS...]        (l2 db FILE.sl builds with --debug and runs it)
#
# Commands (each one's short form in brackets; an empty line repeats step,
# next, stepi, finish or continue):
#   break WORD | FILE:LINE | LINE [b]   a breakpoint (LINE: in the file stopped in,
#                                       or the one main is in; a macro's name or line:
#                                       at each of its expansions)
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
#   kill [k]                            end the program
#   quit [q]                            end the program and l2db
#   help [h]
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
import str.sl
import strbuf.sl
import dyn_arr.sl
import arr.sl
import fs.sl
import process.sl
import linedit.sl
import ../libs/elf.sl
import enum.sl

const PT_TRACEME 0
const PT_PEEKDATA 2
const PT_POKEDATA 5
const PT_CONT 7
const PT_KILL 8
const PT_SINGLESTEP 9
const PT_GETREGS 12
const PT_SETREGS 13
const PT_SETOPTIONS 0x4200
const PT_O_EXITKILL 0x100000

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
const R_RIP 128
const R_RSP 152

# Why the program stopped
enum Stop
    ended       # it exited or a signal ended it (g_pid is 0)
    trap        # a breakpoint or a step
    signal      # another signal (g_sig, given to it when it goes on)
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
global g_pid                    # the program, or 0
global g_sig                    # the signal it gets when it goes on
global g_regs                   # its registers at the stop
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

# ---------------------------------------------------------------------------
#  Output
# ---------------------------------------------------------------------------

#say [*, addr | len] -> [*]
word say puts end

#say-int [* | n] -> [*]
word say-int int>str write_buf end

#say-hex [* | n] -> [*]
word say-hex "0x" write_buf int>hex write_buf end

# ---------------------------------------------------------------------------
#  The process
# ---------------------------------------------------------------------------

#pt [*, request, pid, addr | data] -> [* | result]
word pt syscall.ptrace end

#peek [* | addr] -> [* | cell]
# The cell at the address in the program (0 when it cannot be read).
word peek
    g_cell @ 0 !
    PT_PEEKDATA g_pid @ rot g_cell @ pt drop g_cell @ @
end

#poke [*, addr | cell] -> [*]
word poke let a v in PT_POKEDATA g_pid @ a v pt drop end end

#reg [* | offset] -> [* | value]
word reg g_regs @ + @ end

#reg! [*, offset | value] -> [*]
# Sets the register in the program.
word reg!
    let o v in
        g_regs @ o + v !
        PT_SETREGS g_pid @ 0 g_regs @ pt drop
    end
end

#get-regs [*] -> [*]
word get-regs PT_GETREGS g_pid @ 0 g_regs @ pt drop end

#rip [*] -> [* | address]
word rip R_RIP reg end

#rsp [*] -> [* | address]
word rsp R_RSP reg end

#wait-stop [*] -> [* | why]
# Waits for the program to stop or end (ST_*); an end and a signal are
# said.
word wait-stop
    g_pid @ 0 waitpid nip
    let s in
        s wifexited if
            "[exited with code " write_buf s wexitstatus say-int "]" say
            0 g_pid! Stop.ended ret
        end
        s wifsignaled if
            "[ended by " write_buf s 127 band signal_name write_buf "]" say
            0 g_pid! Stop.ended ret
        end
        get-regs
        s 8 shr 255 band
        dup 5 == if drop Stop.trap ret end
        g_sig over !
        "Program received " write_buf signal_name say
        Stop.signal
    end
end

#running? [*] -> [* | flag]
# Says so when the program is not running.
word running?
    g_pid @ if 1 ret end
    "the program is not running (run starts it)" say 0
end

#kill-it [*] -> [*]
word kill-it
    g_pid @ not if ret end
    g_pid @ 9 kill ignore
    g_pid @ 0 waitpid ignore drop
    0 g_pid!
end

#start [*] -> [* | ok]
# Starts the program, stopped at its first instruction.
word start
    kill-it
    fork
    dup 0 == if
        drop PT_TRACEME 0 0 0 pt drop
        g_prog @ cmd_exec ignore
        "l2db: cannot run the program" eputs 127 exit
    end
    dup 0 < if drop "l2db: fork failed" say 0 ret end
    g_pid!
    0 g_sig!
    wait-stop Stop.trap != if 0 ret end
    PT_SETOPTIONS g_pid @ 0 PT_O_EXITKILL pt drop
    g_base_rsp rsp !
    1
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

#bps-insert [*] -> [*]
# The int3s in, at each breakpoint (one per address).
word bps-insert
    bp-count upto
        let i in
            g_bps @ i 4 * 2 + da_get 0 < if
                i bp-addr
                let a in
                    a peek
                    let v in
                        # (another breakpoint at the address is in already)
                        -1 i upto let j in j bp-addr a == g_bps @ j 4 * 2 + da_get 0 >= and if drop j end end end
                        0 < if
                            g_bps @ v 255 band i 4 * 2 + da_set
                            a v -256 band 204 bor poke
                        else
                            g_bps @ -2 i 4 * 2 + da_set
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
            g_bps @ -1 i 4 * 2 + da_set
            i
        end
    end
    drop
end

# ---------------------------------------------------------------------------
#  Symbols and lines
# ---------------------------------------------------------------------------

#keep-symbol? [*, addr | len] -> [* | flag]
# A code symbol that names a word or a routine: not a local label, a
# branch's or a string's.
word keep-symbol?
    let a n in
        n 0 == if 0 ret end
        a n 46 index_of_byte 0 >= if 0 ret end
        a n "L_" starts_with? if 0 ret end
        a n "L2DS" starts_with? if 0 ret end
        a n "l2cb_" starts_with? not
    end
end

#sym-before? [*, i | j] -> [* | order]
# sort_by's order of two symbols (by address).
word sym-before? let i j in g_elf @ i elf_sym_value g_elf @ j elf_sym_value - end end

#load-symbols [*] -> [*]
word load-symbols
    256 da_new g_syms!
    g_elf @ elf_sym_count upto
        let i in
            g_elf @ i elf_sym_code? if
                g_elf @ i elf_sym_name keep-symbol? if g_syms @ i da_push g_syms! end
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
            a n g_cwd @ g_cwdn @ starts_with? a g_cwdn @ + c@ 47 == and if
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
            lines g_files @ swap f 1 - da_set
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
        l say-int "\t" write_buf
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
    dup g_hide @ frame-name write_buf
    g_hide @ frame-line
    let f l in
        l 0 == if "" say ret end
        " at " write_buf f file-shown write_buf ":" write_buf l say-int "" say
        f l show-line
        g_cur_file f ! g_cur_line l !
        g_lev @ if f l lev-show end
    end
end

# ---------------------------------------------------------------------------
#  Running
# ---------------------------------------------------------------------------

#step-insn [*] -> [* | why]
# One instruction.
word step-insn
    0 g_hide!
    PT_SINGLESTEP g_pid @ 0 g_sig @ pt drop 0 g_sig!
    wait-stop
end

#go [*] -> [* | why]
# Runs until a breakpoint, a signal or the end; at a breakpoint the
# program is back at its address.
word go
    0 g_hide!
    # (off a breakpoint's address: its instruction run first, without the int3)
    rip bp-at 0 >= if step-insn dup Stop.trap != if ret end drop end
    bps-insert
    PT_CONT g_pid @ 0 g_sig @ pt drop 0 g_sig!
    wait-stop
    g_pid @ if bps-remove end
    dup Stop.trap == if
        rip 1 - bp-at
        let b in b 0 >= if R_RIP rip 1 - reg! b bp-hide g_hide! end end
    end
end

#report-bp [*] -> [*]
# "Breakpoint N, " when the program is at a numbered breakpoint.
word report-bp
    rip bp-at
    dup 0 < if drop ret end
    bp-num dup 0 == if drop ret end
    "Breakpoint " write_buf say-int ", " write_buf
end

#run-until [*, address | rsp] -> [* | done]
# Runs to the address with the native stack at rsp or above (a word
# returning there); 0 when something else stopped it first (a breakpoint,
# a signal, the end: said).
word run-until
    let a s in
        a 0 0 bp-add
        0
        with done in
            begin
                go Stop.trap != if break end
                rip a == rsp s >= and if done 1 ! 0 g_hide! break end
                # (a numbered breakpoint stops it; the temporary one deeper down does not)
                rip bp-at dup 0 >= if bp-num 0 != else drop 0 end
                if break end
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
    let mode in
        g_lines @ not mode Mode.finish != and if
            "no line table (built without --debug): stepi goes an instruction" say ret
        end
        # (at the call of a macro: into it)
        mode Mode.step == g_hide @ 0 > and if -1 g_hide+! rip show-place ret end
        rip g_hide @ frame-line rip g_hide @ inl-nth
        g_lines @ if g_lines @ rip elf_line_find else -1 end
        dup 0 >= if g_lines @ swap elf_line_row 2drop else drop -1 end
        rsp
        let f0 l0 i0 a0 s0 in
            begin
                rip rsp
                let r1 s1 in
                    step-insn Stop.trap != if g_pid @ if rip show-place end ret end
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
                rip bp-at
                let b in
                    b 0 >= if b bp-num else 0 end if b bp-hide g_hide! report-bp rip show-place ret end
                end
            again
        end
    end
end

# ---------------------------------------------------------------------------
#  Commands
# ---------------------------------------------------------------------------

#main-file [*] -> [* | file]
# The file main is in (0: none known).
word main-file
    g_elf @ "w_main" elf_sym_find not if drop 0 ret end
    line-of drop
end

global g_places                 # where a breakpoint goes: 2 cells each, the address and its g_hide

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
                na nn fn - 1 - + c@ 47 == or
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

#cmd-break [*, addr | len] -> [*]
word cmd-break
    2dup trim nip 0 == if 2drop "break WORD, break FILE:LINE or break LINE" say ret end
    trim 2dup spec-places
    let a n in
        g_places @ da_len 0 == if "no code for " write_buf a n say ret end
        1 g_bpn+!
        g_places @ da_len 2 / upto
            2 * let k in g_places @ k da_get g_bpn @ g_places @ k 1 + da_get bp-add end
        end
        g_places @ 0 da_get g_places @ 1 da_get
        let addr h in
            "Breakpoint " write_buf g_bpn @ say-int " at " write_buf addr say-hex ": " write_buf
            addr h frame-name write_buf
            addr h frame-line
            let f l in
                l if ", " write_buf f file-shown write_buf ":" write_buf l say-int end
            end
        end
        g_places @ da_len 2 / dup 1 > if " (" write_buf say-int " places)" write_buf else drop end
        "" say
    end
end

#cmd-delete [*, addr | len] -> [*]
word cmd-delete
    trim
    dup 0 == if 2drop g_bps @ da_clear g_bps! "all breakpoints deleted" say ret end
    parse_int not if drop "delete N (info lists them)" say ret end
    let n in
        0
        bp-count
        while dup 0 > do
            1 - dup bp-num n == if dup bp-remove nip 1 swap end
        end
        drop
        if ret end
        "no breakpoint " write_buf n say-int "" say
    end
end

#cmd-info [*] -> [*]
word cmd-info
    0
    bp-count upto
        let i in
            i bp-num if
                1 +
                i bp-num say-int "  " write_buf i bp-addr say-hex "  " write_buf
                i bp-addr i bp-hide frame-name write_buf
                i bp-addr i bp-hide frame-line
                let f l in
                    l if " at " write_buf f file-shown write_buf ":" write_buf l say-int end
                end
                "" say
            end
        end
    end
    0 == if "no breakpoints" say end
end

#show-cells [*, top | base] -> [*]
# A stack's cells from base (exclusive) down to top: "<n> deepest ... top".
word show-cells
    let t b in
        b t - 8 /
        let n in
            n 0 < if "<underflow: " write_buf n say-int " cells>" say ret end
            "<" write_buf n say-int ">" write_buf
            n 64 > if " ..." write_buf end
            n 64 min
            while dup 0 > do
                1 -
                " " write_buf
                dup 8 * t + peek say-int
            end
            drop
            "" say
        end
    end
end

#show-frame [*, address | hide] -> [*]
word show-frame
    let a h in
        a h frame-name write_buf
        a h frame-line
        let f l in
            l if " at " write_buf f file-shown write_buf ":" write_buf l say-int end
        end
        "" say
    end
end

#show-frames [*, n, address | hide] -> [* | n]
# The frames of the code at the address, from number n on: the macros it is
# in, without the first hide, and the word.
word show-frames
    let k a h in
        begin
            "#" write_buf k say-int "  " write_buf a h show-frame
            k 1 + k!
            a h inl-nth 0 < if break end
            h 1 + h!
        again
        k
    end
end

#cmd-where [*] -> [*]
# The program's place, then each return address on the native stack (L2
# words keep only those there) that is in its code.
word cmd-where
    0 rip g_hide @ show-frames rsp
    with k p in
        while p @ g_base_rsp @ < k @ 64 < and do
            p @ peek
            let v in
                v g_text_lo @ >= v g_text_hi @ < and if k @ v 1 - 0 show-frames k swap ! end
            end
            p p @ 8 + !
        end
    end
end

#reg-line [*, name, name_len | offset] -> [*]
word reg-line
    let na nn o in
        na nn write_buf "  " write_buf o reg dup say-hex "  " write_buf say-int "" say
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
                    a i 8 * + dup say-hex ": " write_buf peek dup say-hex "  " write_buf say-int "" say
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
                    l g_cur_line @ == g_pid @ and if "=> " else "   " end write_buf
                    g_cur_file @ l show-line
                end
            end
        end
    end
end

#help-text [*] -> [*, addr | len]
word help-text
    "break WORD | FILE:LINE | LINE (b)  a breakpoint (a macro's too)
delete [N] (d)        remove one breakpoint, or all
info (i)              the breakpoints
run (r)               start the program (again)
continue (c)          run to the next breakpoint
step (s)              the next source line, into words that have lines and macros
next (n)              the next source line, over the words called and the macros
finish (f)            until the word returns, or the macro's code ends
stepi (si)            one instruction
where (bt)            the words being run
stack (.s)            the data stack, its top last
rstack (.r)           the return stack
regs                  the registers
x ADDR [N]            N cells from ADDR
list [LINE] (l)       the source around the line
kill (k)              end the program
quit (q)              end the program and l2db
An empty line repeats step, next, stepi, finish or continue."
end

#is? [*, addr, len, long | long_len, short, short_len] -> [* | flag]
word is?
    let a n la ln sa sn in
        a n la ln streq a n sa sn streq or
    end
end

#cmd-run [*] -> [*]
word cmd-run
    start not if ret end
    go
    dup Stop.ended == if drop ret end
    drop report-bp rip show-place
end

#cmd-go [*] -> [*]
word cmd-go
    running? not if ret end
    go
    dup Stop.ended == if drop ret end
    drop report-bp rip show-place
end

#cmd-stepi [*] -> [*]
word cmd-stepi
    running? not if ret end
    step-insn Stop.ended == if ret end
    rip say-hex " " write_buf rip show-place
end

#command [*, addr | len] -> [* | quit]
# Runs a command line; 1 for quit.
word command
    trim
    dup 0 == if 2drop 0 ret end
    let a n in
        a n " " index_of
        let sp in
            sp 0 < if a n a n + 0 else a sp a sp + 1 + n sp - 1 - end
        end
        let ca cn aa an in
            ca cn "break" "b" is? if aa an cmd-break 0 ret end
            ca cn "delete" "d" is? if aa an cmd-delete 0 ret end
            ca cn "info" "i" is? if cmd-info 0 ret end
            ca cn "run" "r" is? if cmd-run 0 ret end
            ca cn "continue" "c" is? if cmd-go 0 ret end
            ca cn "step" "s" is? if running? if Mode.step stepper end 0 ret end
            ca cn "next" "n" is? if running? if Mode.next stepper end 0 ret end
            ca cn "finish" "f" is? if running? if Mode.finish stepper end 0 ret end
            ca cn "stepi" "si" is? if cmd-stepi 0 ret end
            ca cn "where" "bt" is? if running? if cmd-where end 0 ret end
            ca cn "stack" ".s" is? if running? if R_R12 reg g_dtop @ show-cells end 0 ret end
            ca cn "rstack" ".r" is? if running? if R_R13 reg g_rtop @ show-cells end 0 ret end
            ca cn "regs" "regs" is? if running? if cmd-regs end 0 ret end
            ca cn "x" "x" is? if running? if aa an cmd-x end 0 ret end
            ca cn "list" "l" is? if aa an cmd-list 0 ret end
            ca cn "kill" "k" is? if kill-it 0 ret end
            ca cn "quit" "q" is? if 1 ret end
            ca cn "help" "h" is? if help-text say 0 ret end
            "unknown command '" write_buf ca cn write_buf "' (help lists them)" say
            0
        end
    end
end

#repeats? [*, addr | len] -> [* | flag]
# The command is one an empty line repeats.
word repeats?
    split_ws
    let f in
        f strlist_len 0 == if f strlist_free 0 ret end
        f 0 strlist_get
        let a n in
            a n "step" "s" is? a n "next" "n" is? or a n "stepi" "si" is? or
            a n "finish" "f" is? or a n "continue" "c" is? or
        end
        f strlist_free
    end
end

#usage [*] -> [*, addr | len]
word usage
    "usage: l2db PROGRAM [ARGS...]
A debugger for L2 programs (built with --debug for source lines); help at
its prompt lists the commands."
end

#load [*, addr | len] -> [* | ok]
# The program's symbols and lines.
word load
    2dup elf_open
    dup 0 == if drop "l2db: not an x86-64 ELF program: " write_buf say 0 ret end
    g_elf!
    2drop
    g_elf @ ".text" elf_section drop
    let off size addr in
        g_text_lo addr ! g_text_hi addr size + !
    end
    g_elf @ "dstack_top" elf_sym_find drop g_dtop!
    g_elf @ "rstack_top" elf_sym_find drop g_rtop!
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
    1 arg
    let a n in
        a n "--help" streq a n "-h" streq or if usage say 0 ret end
        a n load not if 1 ret end
        # (a program in this directory named without a /: not one of PATH's)
        a n "/" index_of 0 < if "./" a n str_cat else a n str_copy end
        2dup cmd_new -rot str_free
    end
    argc 2 - upto 2 + arg cmd_arg end
    g_prog!
    216 alloc g_regs! 8 alloc g_cell!
    getcwd g_cwdn! g_cwd!
    "LEV_TERM" getenv nip nip g_lev!
    64 da_new g_bps! 16 da_new g_places!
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
        again
        la @ ln @ str_free
        le @ le_free
    end
    kill-it
    0
end
