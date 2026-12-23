# l2db - a debugger for L2 programs (x86-64 Linux, through ptrace)
#
#   l2db PROGRAM [ARGS...]        (l2 db FILE.sl builds with --debug and runs it)
#
# Commands (each one's short form in brackets; an empty line repeats step,
# next, stepi, finish or continue):
#   break WORD | FILE:LINE | LINE [b]   a breakpoint (LINE: in the file stopped in,
#                                       or the one main is in)
#   delete [N] [d]                      remove breakpoint N, or all of them
#   info [i]                            the breakpoints
#   run [r]                             start the program (again)
#   continue [c]                        run to the next breakpoint
#   step [s]                            to the next source line, into words that have lines
#   next [n]                            to the next source line, over the words called
#   finish [f]                          until the word returns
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
# lines.

import stdlib.sl
import str.sl
import strbuf.sl
import dyn_arr.sl
import arr.sl
import fs.sl
import process.sl
import linedit.sl
import ../libs/elf.sl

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
const ST_ENDED 0                # it exited or a signal ended it (g_pid is 0)
const ST_TRAP 1                 # a breakpoint or a step
const ST_SIGNAL 2               # another signal (g_sig, given to it when it goes on)

global g_prog                   # the program and its arguments (a cmd)
global g_elf
global g_lines                  # its line table, or 0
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
# The breakpoints: 3 cells each, the address, the number (0: a temporary
# one) and the byte under the int3 (-1: not in).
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
word poke with a v in PT_POKEDATA g_pid @ a @ v @ pt drop end end

#reg [* | offset] -> [* | value]
word reg g_regs @ + @ end

#reg! [*, offset | value] -> [*]
# Sets the register in the program.
word reg!
    with o v in
        g_regs @ o @ + v @ !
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
    with s in
        s @ wifexited if
            "[exited with code " write_buf s @ wexitstatus say-int "]" say
            g_pid 0 ! ST_ENDED ret
        end
        s @ wifsignaled if
            "[ended by " write_buf s @ 127 band signal_name write_buf "]" say
            g_pid 0 ! ST_ENDED ret
        end
        get-regs
        s @ 8 shr 255 band
        dup 5 == if drop ST_TRAP ret end
        g_sig over !
        "Program received " write_buf signal_name say
        ST_SIGNAL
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
    g_pid @ 9 kill drop
    g_pid @ 0 waitpid 2drop
    g_pid 0 !
end

#start [*] -> [* | ok]
# Starts the program, stopped at its first instruction.
word start
    kill-it
    fork
    dup 0 == if
        drop PT_TRACEME 0 0 0 pt drop
        g_prog @ cmd_exec drop
        "l2db: cannot run the program" eputs 127 exit
    end
    dup 0 < if drop "l2db: fork failed" say 0 ret end
    g_pid swap !
    g_sig 0 !
    wait-stop ST_TRAP != if 0 ret end
    PT_SETOPTIONS g_pid @ 0 PT_O_EXITKILL pt drop
    g_base_rsp rsp !
    1
end

# ---------------------------------------------------------------------------
#  Breakpoints
# ---------------------------------------------------------------------------

#bp-count [*] -> [* | n]
word bp-count g_bps @ da_len 3 / end

#bp-addr [* | i] -> [* | address]
word bp-addr g_bps @ swap 3 * da_get end

#bp-num [* | i] -> [* | n]
word bp-num g_bps @ swap 3 * 1 + da_get end

#bp-at [* | address] -> [* | i]
# The breakpoint at the address (a numbered one before a temporary one), or -1.
word bp-at
    with a in
        -1
        bp-count upto
            with i in
                i @ bp-addr a @ == if
                    i @ bp-num if drop i @ ret end
                    dup 0 < if drop i @ end
                end
            end
        end
    end
end

#bp-add [*, address | number] -> [*]
word bp-add with a n in g_bps @ a @ da_push n @ da_push -1 da_push g_bps swap ! end end

#bp-remove [* | i] -> [*]
word bp-remove
    3 * with k in g_bps @ k @ da_remove drop k @ da_remove drop k @ da_remove 2drop end
end

#bps-insert [*] -> [*]
# The int3s in, at each breakpoint (one per address).
word bps-insert
    bp-count upto
        with i in
            g_bps @ i @ 3 * 2 + da_get 0 < if
                i @ bp-addr
                with a in
                    a @ peek
                    with v in
                        # (another breakpoint at the address is in already)
                        -1 i @ upto with j in j @ bp-addr a @ == g_bps @ j @ 3 * 2 + da_get 0 >= and if drop j @ end end end
                        0 < if
                            g_bps @ v @ 255 band i @ 3 * 2 + da_set
                            a @ v @ -256 band 204 bor poke
                        else
                            g_bps @ -2 i @ 3 * 2 + da_set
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
        with i in
            g_bps @ i @ 3 * 2 + da_get
            with b in
                b @ 0 >= if i @ bp-addr dup peek -256 band b @ bor poke end
            end
            g_bps @ -1 i @ 3 * 2 + da_set
            i @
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
    with a n in
        n @ 0 == if 0 ret end
        a @ n @ 46 index_of_byte 0 >= if 0 ret end
        a @ n @ "L_" starts_with? if 0 ret end
        a @ n @ "L2DS" starts_with? if 0 ret end
        a @ n @ "l2cb_" starts_with? not
    end
end

#sym-before? [*, i | j] -> [* | order]
# sort_by's order of two symbols (by address).
word sym-before? with i j in g_elf @ i @ elf_sym_value g_elf @ j @ elf_sym_value - end end

#load-symbols [*] -> [*]
word load-symbols
    256 da_new g_syms swap !
    g_elf @ elf_sym_count upto
        with i in
            g_elf @ i @ elf_sym_code? if
                g_elf @ i @ elf_sym_name keep-symbol? if g_syms @ i @ da_push g_syms swap ! end
            end
        end
    end
    g_syms @ da_data g_syms @ da_len q( sym-before? ) sort_by
    strlist_new g_names swap !
    g_syms @ da_len upto
        g_syms @ swap da_get g_elf @ swap elf_sym_name elf_word_name
        g_names @ -rot strlist_push g_names swap !
    end
end

#sym-find [* | address] -> [* | k]
# The last symbol (in g_syms) at or before the address, or -1.
word sym-find
    with a in
        0 g_syms @ da_len
        with lo hi in
            while lo @ hi @ < do
                lo @ hi @ + 2 /
                with m in
                    g_elf @ g_syms @ m @ da_get elf_sym_value a @ <= if lo m @ 1 + ! else hi m @ ! end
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
    with a in
        g_lines @ a @ elf_line_find
        with i in
            i @ 0 < if 0 ret end
            g_lines @ i @ elf_line_end? if 0 ret end
            g_lines @ i @ elf_line_row 2drop a @ ==
        end
    end
end

#file-name [* | file] -> [*, addr | len]
word file-name g_lines @ swap elf_line_file end

#file-shown [* | file] -> [*, addr | len]
# The file's name as said: from the working directory when it is in it.
word file-shown
    file-name
    with a n in
        n @ g_cwdn @ > if
            a @ n @ g_cwd @ g_cwdn @ starts_with? a @ g_cwdn @ + c@ 47 == and if
                a @ g_cwdn @ + 1 + n @ g_cwdn @ - 1 - ret
            end
        end
        a @ n @
    end
end

#source-line [*, file | line] -> [*, addr, len | ok]
# The text of a line of a source file (read once).
word source-line
    with f l in
        f @ 1 < f @ g_files @ da_len > or if 0 0 0 ret end
        g_files @ f @ 1 - da_get not if
            f @ file-name file_read not if 2drop 0 0 0 ret end
            lines g_files @ swap f @ 1 - da_set
        end
        g_files @ f @ 1 - da_get
        with sl in
            l @ 1 < l @ sl @ strlist_len > or if 0 0 0 ret end
            sl @ l @ 1 - strlist_get 1
        end
    end
end

#show-line [*, file | line] -> [*]
# "LINE<tab>text".
word show-line
    with f l in
        l @ say-int "\t" write_buf
        f @ l @ source-line if say else 2drop "" say end
    end
end

#lev-show [*, file | line] -> [*]
# Asks the lev this runs in to show the place (an OSC 51 request), in its
# file window.
word lev-show
    with f l in
        256 strbuf_new "\e]51;show " strbuf_append f @ file-name strbuf_append 58 strbuf_append_char
        l @ strbuf_append_int 7 strbuf_append_char
        dup strbuf_str write_buf strbuf_free
    end
end

#show-place [* | address] -> [*]
# "WORD at FILE:LINE" and the line (list's place from then on).
word show-place
    dup word-at write_buf
    line-of
    with f l in
        l @ 0 == if "" say ret end
        " at " write_buf f @ file-shown write_buf ":" write_buf l @ say-int "" say
        f @ l @ show-line
        g_cur_file f @ ! g_cur_line l @ !
        g_lev @ if f @ l @ lev-show end
    end
end

# ---------------------------------------------------------------------------
#  Running
# ---------------------------------------------------------------------------

#step-insn [*] -> [* | why]
# One instruction.
word step-insn
    PT_SINGLESTEP g_pid @ 0 g_sig @ pt drop g_sig 0 !
    wait-stop
end

#go [*] -> [* | why]
# Runs until a breakpoint, a signal or the end; at a breakpoint the
# program is back at its address.
word go
    # (off a breakpoint's address: its instruction run first, without the int3)
    rip bp-at 0 >= if step-insn dup ST_TRAP != if ret end drop end
    bps-insert
    PT_CONT g_pid @ 0 g_sig @ pt drop g_sig 0 !
    wait-stop
    g_pid @ if bps-remove end
    dup ST_TRAP == if
        rip 1 - bp-at 0 >= if R_RIP rip 1 - reg! end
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
    with a s in
        a @ 0 bp-add
        0
        with done in
            begin
                go ST_TRAP != if break end
                rip a @ == rsp s @ >= and if done 1 ! break end
                # (a numbered breakpoint stops it; the temporary one deeper down does not)
                rip bp-at dup 0 >= if bp-num 0 != else drop 0 end
                if break end
            again
            bp-count upto
                with i in i @ bp-addr a @ == i @ bp-num 0 == and if i @ bp-remove break end end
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
    with r0 s0 in
        rsp s0 @ 8 - != if 0 ret end
        rsp peek
        with ra in
            ra @ r0 @ > ra @ r0 @ 16 + <= and rip ra @ != and
        end
    end
end

const MODE_STEP 0
const MODE_NEXT 1
const MODE_FINISH 2

#stepper [* | mode] -> [*]
# step, next or finish.
word stepper
    with mode in
        g_lines @ not mode @ MODE_FINISH != and if
            "no line table (built without --debug): stepi goes an instruction" say ret
        end
        rip line-of
        g_lines @ if g_lines @ rip elf_line_find else -1 end
        dup 0 >= if g_lines @ swap elf_line_row 2drop else drop -1 end
        rsp
        with f0 l0 a0 s0 in
            begin
                rip rsp
                with r1 s1 in
                    step-insn ST_TRAP != if g_pid @ if rip show-place end ret end
                    r1 @ s1 @ call-taken? if
                        mode @ MODE_STEP != rip line-of nip 0 == or if
                            rsp peek s1 @ run-until not if ret end
                        end
                    end
                end
                mode @ MODE_FINISH == if
                    rsp s0 @ > if "Run till exit" say rip show-place ret end
                else
                    rip row-start? if
                        rip line-of
                        with f l in
                            # (next keeps to the word's own file: the lines of words
                            # inlined from others are stepped through)
                            mode @ MODE_NEXT == f @ f0 @ != and rsp s0 @ <= and not if
                                f @ f0 @ != l @ l0 @ != or rip a0 @ == or if rip show-place ret end
                            end
                        end
                    end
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

#find-line [*, file_addr, file_len | line] -> [* | address]
# The code of a line of a file (its path ending with the name; the first
# line from LINE on that has code), or -1.
word find-line
    with fa fn l in
        -1 0x7fffffffffffffff
        with best bestl in
            g_lines @ elf_line_count upto
                with i in
                    g_lines @ i @ elf_line_end? not if
                        g_lines @ i @ elf_line_row
                        with ra rf rl in
                            rl @ l @ >= rl @ bestl @ < and if
                                rf @ file-name
                                with na nn in
                                    na @ nn @ fa @ fn @ streq
                                    na @ nn @ fa @ fn @ ends_with? fn @ nn @ < and if
                                        na @ nn @ fn @ - 1 - + c@ 47 == or
                                    end
                                    if best ra @ ! bestl rl @ ! end
                                end
                            end
                        end
                    end
                end
            end
            best @
        end
    end
end

#find-word [*, addr | len] -> [* | address]
# A word's code (its w_ label's, else a symbol of that name), or -1.
word find-word
    with a n in
        g_syms @ da_len upto
            with k in
                g_names @ k @ strlist_get a @ n @ streq if
                    g_elf @ g_syms @ k @ da_get elf_sym_name "wr_" starts_with? not if
                        g_elf @ g_syms @ k @ da_get elf_sym_value ret
                    end
                end
            end
        end
        -1
    end
end

#spec-address [*, addr | len] -> [* | address]
# A breakpoint's place: WORD, FILE:LINE or LINE; -1 when there is none.
word spec-address
    with a n in
        a @ n @ parse_int if
            g_cur_file @ dup 0 == if drop main-file end
            dup 0 == if 2drop -1 ret end
            file-name rot find-line ret
        end
        drop
        a @ n @ ":" last_index_of
        with c in
            c @ 0 > if
                a @ c @ + 1 + n @ c @ - 1 - parse_int if
                    g_lines @ not if drop -1 ret end
                    a @ c @ rot find-line ret
                end
                drop
            end
        end
        a @ n @ find-word
    end
end

#cmd-break [*, addr | len] -> [*]
word cmd-break
    2dup trim nip 0 == if 2drop "break WORD, break FILE:LINE or break LINE" say ret end
    trim 2dup spec-address
    with a n addr in
        addr @ 0 < if "no code for " write_buf a @ n @ say ret end
        g_bpn g_bpn @ 1 + !
        addr @ g_bpn @ bp-add
        "Breakpoint " write_buf g_bpn @ say-int " at " write_buf addr @ say-hex ": " write_buf
        addr @ word-at write_buf
        addr @ line-of
        with f l in
            l @ if ", " write_buf f @ file-shown write_buf ":" write_buf l @ say-int end
        end
        "" say
    end
end

#cmd-delete [*, addr | len] -> [*]
word cmd-delete
    trim
    dup 0 == if 2drop g_bps @ da_clear g_bps swap ! "all breakpoints deleted" say ret end
    parse_int not if drop "delete N (info lists them)" say ret end
    with n in
        bp-count upto
            with i in
                i @ bp-num n @ == if i @ bp-remove ret end
            end
        end
        "no breakpoint " write_buf n @ say-int "" say
    end
end

#cmd-info [*] -> [*]
word cmd-info
    0
    bp-count upto
        with i in
            i @ bp-num if
                1 +
                i @ bp-num say-int "  " write_buf i @ bp-addr say-hex "  " write_buf
                i @ bp-addr word-at write_buf
                i @ bp-addr line-of
                with f l in
                    l @ if " at " write_buf f @ file-shown write_buf ":" write_buf l @ say-int end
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
    with t b in
        b @ t @ - 8 /
        with n in
            n @ 0 < if "<underflow: " write_buf n @ say-int " cells>" say ret end
            "<" write_buf n @ say-int ">" write_buf
            n @ 64 > if " ..." write_buf end
            n @ 64 min
            while dup 0 > do
                1 -
                " " write_buf
                dup 8 * t @ + peek say-int
            end
            drop
            "" say
        end
    end
end

#show-frame [* | address] -> [*]
word show-frame
    dup word-at write_buf
    line-of
    with f l in
        l @ if " at " write_buf f @ file-shown write_buf ":" write_buf l @ say-int end
    end
    "" say
end

#cmd-where [*] -> [*]
# The program's place, then each return address on the native stack (L2
# words keep only those there) that is in its code.
word cmd-where
    "#0  " write_buf rip show-frame
    1 rsp
    with k p in
        while p @ g_base_rsp @ < k @ 64 < and do
            p @ peek
            with v in
                v @ g_text_lo @ >= v @ g_text_hi @ < and if
                    "#" write_buf k @ say-int "  " write_buf v @ 1 - show-frame
                    k k @ 1 + !
                end
            end
            p p @ 8 + !
        end
    end
end

#reg-line [*, name, name_len | offset] -> [*]
word reg-line
    with na nn o in
        na @ nn @ write_buf "  " write_buf o @ reg dup say-hex "  " write_buf say-int "" say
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
    with f in
        f @ strlist_len 1 < if f @ strlist_free "x ADDR [N]" say ret end
        f @ 0 strlist_get parse_int not if drop f @ strlist_free "x ADDR [N]: ADDR a number (0x... too)" say ret end
        4
        f @ strlist_len 1 > if drop f @ 1 strlist_get parse_int not if drop 4 end end
        f @ strlist_free
        with a n in
            n @ upto
                with i in
                    a @ i @ 8 * + dup say-hex ": " write_buf peek dup say-hex "  " write_buf say-int "" say
                end
            end
        end
    end
end

#cmd-list [*, addr | len] -> [*]
word cmd-list
    trim
    g_cur_file @ 0 == if g_cur_file main-file ! g_cur_line 1 ! end
    g_cur_file @ 0 == if 2drop "no source (built without --debug)" say ret end
    dup if parse_int if g_cur_line swap ! else drop end else 2drop end
    g_cur_line @ 5 - 1 max
    with from in
        11 upto
            with i in
                from @ i @ +
                with l in
                    g_cur_file @ l @ source-line not if 2drop ret end
                    2drop
                    l @ g_cur_line @ == g_pid @ and if "=> " else "   " end write_buf
                    g_cur_file @ l @ show-line
                end
            end
        end
    end
end

#help-text [*] -> [*, addr | len]
word help-text
    "break WORD | FILE:LINE | LINE (b)  a breakpoint
delete [N] (d)        remove one breakpoint, or all
info (i)              the breakpoints
run (r)               start the program (again)
continue (c)          run to the next breakpoint
step (s)              the next source line, into words that have lines
next (n)              the next source line, over the words called
finish (f)            until the word returns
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
    with a n la ln sa sn in
        a @ n @ la @ ln @ streq a @ n @ sa @ sn @ streq or
    end
end

#cmd-run [*] -> [*]
word cmd-run
    start not if ret end
    go
    dup ST_ENDED == if drop ret end
    drop report-bp rip show-place
end

#cmd-go [*] -> [*]
word cmd-go
    running? not if ret end
    go
    dup ST_ENDED == if drop ret end
    drop report-bp rip show-place
end

#cmd-stepi [*] -> [*]
word cmd-stepi
    running? not if ret end
    step-insn ST_ENDED == if ret end
    rip say-hex " " write_buf rip show-place
end

#command [*, addr | len] -> [* | quit]
# Runs a command line; 1 for quit.
word command
    trim
    dup 0 == if 2drop 0 ret end
    with a n in
        a @ n @ " " index_of
        with sp in
            sp @ 0 < if a @ n @ a @ n @ + 0 else a @ sp @ a @ sp @ + 1 + n @ sp @ - 1 - end
        end
        with ca cn aa an in
            ca @ cn @ "break" "b" is? if aa @ an @ cmd-break 0 ret end
            ca @ cn @ "delete" "d" is? if aa @ an @ cmd-delete 0 ret end
            ca @ cn @ "info" "i" is? if cmd-info 0 ret end
            ca @ cn @ "run" "r" is? if cmd-run 0 ret end
            ca @ cn @ "continue" "c" is? if cmd-go 0 ret end
            ca @ cn @ "step" "s" is? if running? if MODE_STEP stepper end 0 ret end
            ca @ cn @ "next" "n" is? if running? if MODE_NEXT stepper end 0 ret end
            ca @ cn @ "finish" "f" is? if running? if MODE_FINISH stepper end 0 ret end
            ca @ cn @ "stepi" "si" is? if cmd-stepi 0 ret end
            ca @ cn @ "where" "bt" is? if running? if cmd-where end 0 ret end
            ca @ cn @ "stack" ".s" is? if running? if R_R12 reg g_dtop @ show-cells end 0 ret end
            ca @ cn @ "rstack" ".r" is? if running? if R_R13 reg g_rtop @ show-cells end 0 ret end
            ca @ cn @ "regs" "regs" is? if running? if cmd-regs end 0 ret end
            ca @ cn @ "x" "x" is? if running? if aa @ an @ cmd-x end 0 ret end
            ca @ cn @ "list" "l" is? if aa @ an @ cmd-list 0 ret end
            ca @ cn @ "kill" "k" is? if kill-it 0 ret end
            ca @ cn @ "quit" "q" is? if 1 ret end
            ca @ cn @ "help" "h" is? if help-text say 0 ret end
            "unknown command '" write_buf ca @ cn @ write_buf "' (help lists them)" say
            0
        end
    end
end

#repeats? [*, addr | len] -> [* | flag]
# The command is one an empty line repeats.
word repeats?
    split_ws
    with f in
        f @ strlist_len 0 == if f @ strlist_free 0 ret end
        f @ 0 strlist_get
        with a n in
            a @ n @ "step" "s" is? a @ n @ "next" "n" is? or a @ n @ "stepi" "si" is? or
            a @ n @ "finish" "f" is? or a @ n @ "continue" "c" is? or
        end
        f @ strlist_free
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
    g_elf swap !
    2drop
    g_elf @ ".text" elf_section drop
    with off size addr in
        g_text_lo addr @ ! g_text_hi addr @ size @ + !
    end
    g_elf @ "dstack_top" elf_sym_find drop g_dtop swap !
    g_elf @ "rstack_top" elf_sym_find drop g_rtop swap !
    g_elf @ elf_lines g_lines swap !
    16 da_new
    g_lines @ if g_lines @ elf_line_files upto drop 0 da_push end end
    g_files swap !
    load-symbols
    g_lines @ not if "l2db: no line table (build with --debug for source lines)" say end
    1
end

word main
    argc 2 < if usage eputs 2 ret end
    1 arg
    with a n in
        a @ n @ "--help" streq a @ n @ "-h" streq or if usage say 0 ret end
        a @ n @ load not if 1 ret end
        # (a program in this directory named without a /: not one of PATH's)
        a @ n @ "/" index_of 0 < if "./" a @ n @ str_cat else a @ n @ str_copy end
        2dup cmd_new -rot str_free
    end
    argc 2 - upto 2 + arg cmd_arg end
    g_prog swap !
    216 alloc g_regs swap ! 8 alloc g_cell swap !
    getcwd g_cwdn swap ! g_cwd swap !
    "LEV_TERM" getenv nip nip g_lev swap !
    64 da_new g_bps swap !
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
