# l2db_trace - every call of a word while the program runs (a part of
# tools/l2db.sl): l2 trace, which is l2db --trace.
#
#   l2db --trace [OPTIONS] WORD... -- PROGRAM [ARGS]
#   l2db --trace [OPTIONS] --attach PID WORD...
#
# An int3 is at the start of each word traced, and at each place such a word
# returns to (put there when it is first called from there).  They stay in the
# program: the instruction under one is run from a copy (a slot, near the code,
# in memory mapped for it), which ends with a jump back.  So a call costs two
# stops, and the other threads run on meanwhile.
#
# A thread's calls that have not returned are kept (a TrCall each), with the
# native stack's address at their start.  A stop at a return place is the end of
# the call whose return address was just taken off.  A throw passes the words
# it leaves by: except.sl's __try_resume and __uncaught have an int3 too, which
# tell the error, and how far the native stack goes back.  A word jumped to at
# the end of another (a last call) starts with the return address of that one,
# whose own end is there then.
#
# What a word takes and leaves is what its effect comment says: from the text
# l2_trace_info in a program built with -p trace=WORD (l2 trace does so), else from
# the source its line table leads to.

import ../stdlib/hashmap.sl
import ../stdlib/errno.sl
import ../stdlib/time.sl
import ../stdlib/except.sl
import ../libs/l2effect.sl

# What an item of an effect is shown as
const TR_INT 0
const TR_HEX 1                  # an address
const TR_FLOAT 2
const TR_TEXT 3                 # two cells: a text's address and its length
const TR_TYPED 4                # a struct's or a variant's address, an enum's or a bits type's number
const TR_CODE 5                 # a word's address
const TR_LENGTH 6               # the length of the text before it (not shown)
const TR_ANY 7                  # no kind: a number
const TR_CHARS 8                # an address of a text with a 0 at its end

# An input or output of a word
struct TrItem
    field name ptr
    field name_len int
    field form int              # TR_...
    field type ptr              # elf_type's (TR_TYPED)
    field cells int
    field pair int              # a text whose length is the next item (2, 3: when the bytes there are one)
    field fd int                # its kind is a descriptor's or an error's: a negative number is an errno
end

# One way a word may go: what it takes and what it leaves
struct TrWay
    field ins ptr               # TrItems (a dyn_arr), the deepest first
    field outs ptr
    field nin int               # their cells
    field nout int
end

struct TrWord
    field name ptr
    field name_len int
    field ways ptr              # its ways (a dyn_arr of TrWay); empty: not known
    field calls int
    field thrown int            # how many ended by a throw,
    field bad int               # and how many left a negative number
    field ns int                # how long they took
    field least int
    field most int
    field late int              # --if needs its results,
    field skip int              # or has a name that is none of its own
end

# A place with an int3
struct TrPoint
    field addr int
    field enter ptr             # the word that starts here (0: none)
    field regs int              # (its register body, -O3's)
    field back int              # a word traced returns here
    field catch int             # 1: __try_resume starts here, 2: __uncaught
    field slot int              # where the instruction's copy is (0: it cannot be run elsewhere)
end

const TR_CELLS 16               # of the data stack kept with a call

# A call that has not returned
struct TrCall
    field word ptr
    field rsp int               # at its start: the return address is there
    field r12 int
    field ret int
    field stack int             # the data stack it is on (a task has its own)
    field regs int              # its values are in registers
    field t0 int                # when it started,
    field paused int            # and how long the thread was held, and how often, before
    field stops int
    field shown int             # its first line is written
    field deep int              # how many calls it is in that were shown
    field text ptr              # its name and inputs (a strbuf)
    field cells int 16
end

# A thread's calls
struct TrThread
    field tid Pid
    field calls ptr             # (a dyn_arr of TrCall)
    field paused int            # how long it was held for the calls, in ns
    field stops int
    field tls int               # its block (0: not looked for yet)
end

global g_tr                     # 1: words are traced
global g_tr_args                # the words asked for (a strlist), and whether each has code
global g_tr_found
global g_tr_words               # (a dyn_arr of TrWord)
global g_tr_points              # (a hash map: the address, its TrPoint)
global g_tr_threads             # (a dyn_arr of TrThread)
global g_tr_mem                 # the program's memory (a descriptor)
global g_tr_out                 # where the lines go (a descriptor), and those not written yet
global g_tr_sb
global g_tr_file                # it is a file (-o): written in larger parts
global g_tr_slots               # the room for slots: where the next goes, and its end
global g_tr_slots_end
global g_tr_map                 # the mapped memory (address, bytes)
global g_tr_cost                # how long a stop and going on take, in ns
global g_tr_if                  # --if: the expression (address, length), and whether it needs the results
global g_tr_ifn
global g_tr_late
global g_tr_first               # --first N (0: all)
global g_tr_failed              # --failed
global g_tr_summary             # --summary
global g_tr_untimed             # --no-times
global g_tr_shown               # the calls shown
global g_tr_over                # no more are to be
global g_tr_int                 # Ctrl-C was pressed (attached)
global g_tr_buf                 # room for what is read from the program (4096 bytes)
global g_tr_switches            # it has tasks or generators, with stacks of their own
global g_tr_ran                 # threads there were
global g_tr_call                # the call whose inputs have names in an expression (0: none),
global g_tr_items               # its items (TrItems, a dyn_arr: the inputs, or the results after them)
global g_tr_vals                # and their first cells (a dyn_arr)

# (local-named's numbers of a call's items start here)
const TR_LOCAL 0x40000000

# ---------------------------------------------------------------------------
#  The program's memory
# ---------------------------------------------------------------------------

#tr-read [*, address, buf | n] -> [* | ok]
word tr-read let a b n in g_tr_mem @ b n a syscall.pread64 n == end end

#tr-write [*, address, buf | n] -> [* | ok]
word tr-write let a b n in g_tr_mem @ b n a syscall.pwrite64 n == end end

#tr-cell [* | address] -> [* | x]
# The cell there (0: it cannot be read).
word tr-cell g_cell @ 0 ! g_cell @ 8 tr-read drop g_cell @ @ end

#tr-byte! [*, address | byte] -> [* | ok]
word tr-byte! g_cell @ swap ! g_cell @ 1 tr-write end

# ---------------------------------------------------------------------------
#  An instruction run elsewhere
# ---------------------------------------------------------------------------

# What tr-insn finds of the instruction at the address given to it
global g_in_len                 # its bytes
global g_in_op                  # where its opcode is, after prefixes
global g_in_two                 # 1: a two byte opcode (0f XX)
global g_in_rel                 # where its 32 bit distance from the next instruction is (0: none)
global g_in_mod                 # where its modrm byte is (0: none)

#tr-modrm? [*, op | two] -> [* | flag]
# The instruction has a modrm byte.
word tr-modrm?
    let op two in
        two if
            op 0x80 >= op 0x8f <= and op 0x30 >= op 0x37 <= and or op 0xc8 >= op 0xcf <= and or
            op 0x05 == or op 0x06 == or op 0x07 == or op 0x08 == or op 0x09 == or op 0x0b == or op 0x77 == or
            op 0xa0 >= op 0xa2 <= and or op 0xa8 >= op 0xaa <= and or not ret
        end
        op 0x40 < if op 7 band 4 < ret end
        op 0x63 == op 0x69 == or op 0x6b == or op 0x80 >= op 0x8f <= and or op 0xc0 == or op 0xc1 == or
        op 0xc6 == or op 0xc7 == or op 0xd0 >= op 0xd3 <= and or op 0xd8 >= op 0xdf <= and or
        op 0xf6 == or op 0xf7 == or op 0xfe == or op 0xff == or
    end
end

#tr-imm [*, op, two, reg, wide | small] -> [* | n]
# The bytes of its immediate (reg: the modrm's, wide: REX.W, small: a 66 prefix).
word tr-imm
    let op two reg wide small in
        small if 2 else 4 end
        let full in
            two if
                op 0x80 >= op 0x8f <= and if 4 ret end
                op 0x70 >= op 0x73 <= and op 0xa4 == or op 0xac == or op 0xba == or op 0xc2 == or
                op 0xc4 >= op 0xc6 <= and or if 1 else 0 end ret
            end
            op 0x40 < if op 7 band dup 4 == if drop 1 else 5 == if full else 0 end end ret end
            op 0x68 == op 0x69 == or op 0x81 == or op 0xa9 == or op 0xc7 == or if full ret end
            op 0x6a == op 0x6b == or op 0x70 >= op 0x7f <= and or op 0x80 == or op 0x82 == or op 0x83 == or
            op 0xa8 == or op 0xb0 >= op 0xb7 <= and or op 0xc0 == or op 0xc1 == or op 0xc6 == or op 0xcd == or
            op 0xe0 >= op 0xe7 <= and or op 0xeb == or if 1 ret end
            op 0xa0 >= op 0xa3 <= and if 8 ret end
            op 0xb8 >= op 0xbf <= and if wide if 8 else full end ret end
            op 0xc2 == if 2 ret end
            op 0xc8 == if 3 ret end
            op 0xe8 == op 0xe9 == or if 4 ret end
            op 0xf6 == reg 2 < and if 1 ret end
            op 0xf7 == reg 2 < and if full ret end
            0
        end
    end
end

#tr-insn [* | p] -> [* | ok]
# The instruction at p taken apart.  0: one this does not know (the vector
# extensions' prefixes).
word tr-insn
    dup 0 0
    let p start small wide in
        0 g_in_two! 0 g_in_rel! 0 g_in_mod!
        begin
            p u8@ let b in
                b 0x66 == if 1 small!
                elif b 0xf2 == b 0xf3 == or b 0x2e == or b 0x3e == or b 0x64 == or b 0x65 == or b 0xf0 == or if
                else break end
            end
            p 1 + p!
        again
        p u8@ 0xf0 band 0x40 == if p u8@ 8 band wide! p 1 + p! end
        p g_in_op!
        p u8@ let op in
            op 0x62 == op 0xc4 == or op 0xc5 == or if 0 ret end
            0
            let more in
                op 0x0f == if
                    1 g_in_two! p 1 + p! p u8@ op!
                    op 0x38 == op 0x3a == or if
                        # (three bytes: all have a modrm)
                        op 0x3a == if 1 more! end
                        p 1 + p! 0x10 op!
                    end
                end
                p 1 + p!
                0
                let r_no in
                    op g_in_two @ tr-modrm? if
                        p g_in_mod!
                        p u8@ let m in
                            p 1 + p!
                            m 3 shr 7 band r_no!
                            m 6 shr m 7 band let mod rm in
                                mod 3 != if
                                    mod 0 == rm 5 == and if p g_in_rel! p 4 + p!
                                    else
                                        rm 4 == if
                                            p u8@ 7 band 5 == mod 0 == and if p 4 + p! end
                                            p 1 + p!
                                        end
                                        mod 1 == if p 1 + p! elif mod 2 == if p 4 + p! end
                                    end
                                end
                            end
                        end
                    end
                    p op g_in_two @ r_no wide small tr-imm + more + start - g_in_len!
                end
            end
        end
        1
    end
end

#tr-near? [* | x] -> [* | flag]
# A distance that 32 bits hold.
word tr-near? let x in x -0x80000000 >= x 0x7fffffff <= and end end

#tr-call-by? [*, op | two] -> [* | flag]
# The instruction is a call by a register or from memory.
word tr-call-by?
    0 == swap 0xff == and if g_in_mod @ u8@ 3 shr 7 band dup 2 == swap 3 == or else 0 end
end

# A slot: at most 32 bytes of code, then a cell it may read.
const TR_SLOT 48

#tr-slot [*, address | code] -> [* | slot]
# The instruction of the program at the address (its bytes are at code) copied
# to the next slot, so that running it there and what follows is as running it
# where it was: the slot's address, or 0.
word tr-slot
    g_tr_slots @ g_tr_buf @ 2048 +
    let a code s b in
        s TR_SLOT + g_tr_slots_end @ > if 0 ret end
        code tr-insn not if 0 ret end
        b TR_SLOT 0xcc memset_bytes
        a g_in_len @ + g_in_op @ u8@ g_in_two @
        let next op two in
            0
            let n in
                two 0 == op 0xe8 == and if
                    # (a call: the return address is the one it has there)
                    b 0x35ff u16! b 2 + 26 u32! b 6 + 0xe9 u8!
                    b 7 + next g_in_op @ 1 + i32@ + s 11 + - u32!
                    b 32 + next !
                    11 n!
                elif two 0 == op 0xe9 == op 0xeb == or and if
                    b 0xe9 u8!
                    b 1 + next op 0xe9 == if g_in_op @ 1 + i32@ else g_in_op @ 1 + i8@ end + s 5 + - u32!
                    5 n!
                elif two 0 == op 0x70 >= and op 0x7f <= and two op 0x80 >= and op 0x8f <= and or if
                    # (a branch: taken from here, or on to the jump back)
                    b 0x0f u8! b 1 + op 15 band 0x80 bor u8!
                    b 2 + next two if g_in_op @ 2 + i32@ else g_in_op @ 1 + i8@ end + s 6 + - u32!
                    6 n!
                elif two 0 == op 0xe0 >= and op 0xe3 <= and if 0 ret
                elif op two tr-call-by? if
                    # (a call by a register or from memory: the return address, then a jump)
                    g_in_mod @ u8@ let m in
                        m 0xc0 band 0xc0 != m 7 band 4 == and m 3 shr 7 band 3 == or if 0 ret end
                        b 0x35ff u16! b 2 + 26 u32!
                        b 6 + code g_in_len @ memcpy 2drop
                        b 6 + g_in_mod @ code - + m 16 + u8!
                        b 32 + next !
                        g_in_rel @ if
                            next g_in_rel @ i32@ + s 6 + g_in_len @ + - let d in
                                d tr-near? not if 0 ret end
                                b 6 + g_in_rel @ code - + d u32!
                            end
                        end
                        6 g_in_len @ + n!
                    end
                else
                    b code g_in_len @ memcpy 2drop
                    g_in_rel @ if
                        next g_in_rel @ i32@ + s g_in_len @ + - let d in
                            d tr-near? not if 0 ret end
                            b g_in_rel @ code - + d u32!
                        end
                    end
                    g_in_len @ n!
                end
                # (and back)
                next s n 5 + + - let d in
                    d tr-near? not if 0 ret end
                    b n + 0xe9 u8! b n 1 + + d u32!
                end
            end
        end
        s b TR_SLOT tr-write not if 0 ret end
        s TR_SLOT + g_tr_slots!
        s
    end
end

# ---------------------------------------------------------------------------
#  Made to run in the program
# ---------------------------------------------------------------------------

global g_tr_save                # its registers meanwhile

#tr-goes [*] -> [* | ok]
# The thread looked at runs until an int3 (0: it ended); signals that come
# wait, and are sent again.
word tr-goes
    begin
        PT_CONT g_tid @ 0 0 pt drop
        g_tid @ wait-for nip
        let s in
            s 255 band 127 != if 0 ret end
            s 0x57f == if 1 ret end
            s 16 shr 0 == if g_tr_later @ s 8 shr 255 band da_push g_tr_later! end
        end
    again
end

global g_tr_later               # those signals (a dyn_arr)

#tr-syscall [*, nr, a, b, c, d, e | f] -> [* | result]
# A system call made in the program: the thread looked at is stopped, and all
# others.
word tr-syscall
    g_text_lo @ dup tr-cell
    let nr a b c d e f at was in
        g_tr_save @ g_regs @ 216 memcpy 2drop
        g_cell @ was -0x1000000 band 0xcc050f bor ! at g_cell @ 8 tr-write drop
        g_regs @ R_RAX + nr ! g_regs @ R_ORIG + -1 ! g_regs @ R_RIP + at !
        g_regs @ R_RDI + a ! g_regs @ R_RSI + b ! g_regs @ R_RDX + c !
        g_regs @ R_R10 + d ! g_regs @ R_R8 + e ! g_regs @ R_R9 + f !
        PT_SETREGS g_tid @ 0 g_regs @ pt drop
        tr-goes if get-regs R_RAX reg else -3 end
        g_cell @ was ! at g_cell @ 8 tr-write drop
        g_regs @ g_tr_save @ 216 memcpy 2drop
        PT_SETREGS g_tid @ 0 g_regs @ pt drop
    end
end

#tr-map [* | bytes] -> [* | address]
# Memory mapped in the program near its code: where, or 0.
word tr-map
    let bytes in
        64 for i in
            g_text_lo @ -4096 band 0x200000 i 1 + * - let want in
                # (nothing is below the code of a small program: above it)
                want 0x10000 < if g_text_hi @ -4096 band 0x8000000 i 1 + * + want! end
                # (mmap: read and run; private, anonymous, not where something is)
                9 want bytes 5 0x100022 -1 0 tr-syscall let got in
                    got want == if got ret end
                    # (a kernel that does not know the last: given back)
                    got 0 > if 11 got bytes 0 0 0 0 tr-syscall drop end
                end
            end
        end
        0
    end
end

#tr-measure [*] -> [*]
# How long it takes to stop at an int3 and to go on (the median): the time of
# a call is without it.
word tr-measure
    g_tr_slots @ 64 da_new
    let s times in
        g_tr_buf @ 64 0xcc memset_bytes
        s g_tr_buf @ 64 tr-write not if times da_free ret end
        g_tr_save @ g_regs @ 216 memcpy 2drop
        g_regs @ R_ORIG + -1 ! g_regs @ R_RIP + s !
        PT_SETREGS g_tid @ 0 g_regs @ pt drop
        64 for i in
            monotonic_ns
            tr-goes not if drop times da_free ret end
            monotonic_ns swap - let ns in times ns da_push times! end
        end
        times da_sort 32 da_get g_tr_cost! times da_free
        g_regs @ g_tr_save @ 216 memcpy 2drop
        PT_SETREGS g_tid @ 0 g_regs @ pt drop
    end
end

# ---------------------------------------------------------------------------
#  The places
# ---------------------------------------------------------------------------

#tr-point [* | address] -> [* | point]
# The place there, or 0.
word tr-point g_tr_points @ swap hm_get not if 2drop 0 else nip end end

#tr-point-new [* | address] -> [* | point]
# The place there, made when there is none (0: the memory cannot be written).
word tr-point-new
    dup tr-point dup if nip ret end drop
    let a in
        a g_tr_buf @ 16 tr-read not if g_tr_buf @ 16 0 memset_bytes a g_tr_buf @ 1 tr-read not if 0 ret end end
        TrPoint.size halloc
        let p:TrPoint in
            p TrPoint.size 0 memset_bytes
            a p.addr!
            g_tr_points @ a p hm_set drop
            # (in g_bps too, with its byte: what takes breakpoints out takes it out)
            a -1 0 bp-add
            g_bps @ g_tr_buf @ u8@ bp-count 1 - 4 * 2 + swap da_set_at
            a g_tr_buf @ tr-slot p.slot!
            a 204 tr-byte! drop
            p
        end
    end
end

#tr-byte-of [* | address] -> [* | byte]
# The program's own byte under the int3 there.
word tr-byte-of
    let a in
        bp-count for i in i bp-addr a == if g_bps @ i 4 * 2 + da_get ret end end
        0
    end
end

#tr-by-hand [*, tid | point] -> [*]
# The instruction is run where it is, the int3 out meanwhile (another thread that
# comes there just then is not seen).
word tr-by-hand
    let id p:TrPoint in
        p.addr@ p.addr@ tr-byte-of tr-byte! drop
        PT_SINGLESTEP id 0 0 pt drop
        id wait-for nip
        let s in
            p.addr@ 204 tr-byte! drop
            # (what else it says is for the loop)
            s 0x57f != if id thr-find dup if s Thr.pend! else drop end end
        end
    end
end

# ---------------------------------------------------------------------------
#  What a word takes and leaves
# ---------------------------------------------------------------------------

global g_tr_info                # the text at l2_trace_info (its lines, a strlist; 0: none)

#tr-info-read [*] -> [*]
word tr-info-read
    g_elf @ "l2_trace_info" elf_sym_find not if drop ret end
    g_bias @ -
    let at in
        # (its place in the file: that of the section it is in)
        g_elf @ ".data" elf_section let off size addr found in
            found at addr >= and at addr size + < and not if ret end
            g_elf @ elf_data off + at addr - +
        end
        dup 0 while over over + u8@ do 1 + end nip
        lines g_tr_info!
    end
end

#tr-info [*, sort, name | name_len] -> [* | fields]
# The fields of the line of the sort ('w' or 'k') for the name (a strlist), or 0.
word tr-info
    let sort a n in
        g_tr_info @ not if 0 ret end
        g_tr_info @ strlist_len for i in
            g_tr_info @ i strlist_get let la ln in
                ln 2 > if la u8@ sort == else 0 end if
                    la ln 9 split_char let f in
                        f strlist_len 4 > if f 1 strlist_get a n streq if f ret end end
                        f strlist_free
                    end
                end
            end
        end
        0
    end
end

#tr-defines? [*, line, line_len, name | name_len] -> [* | flag]
# The line of source defines the word.
word tr-defines?
    let la ln a n in
        la ln a n index_of 0 < if 0 ret end
        la ln split_ws let f in
            0
            f strlist_len 1 - for i in
                f i strlist_get let wa wn in
                    wa u8@ '#' == if break end
                    wa wn "word" streq wa wn ":asm" streq or if f i 1 + strlist_get a n streq if drop 1 break end end
                end
            end
            f strlist_free
        end
    end
end

#tr-plain-name [*, name | name_len] -> [*, name | name_len]
# A private word's name without its file's (FILE.sl:NAME).
word tr-plain-name
    let a n in
        a n ".sl:" index_of let k in
            k 0 > k 4 + n < and if a k + 4 + n k - 4 - else a n end
        end
    end
end

#tr-source-effect [*, address, name | name_len] -> [*, effect | len]
# The effect in the comment above the word whose code starts at the address
# ("": there is none).
word tr-source-effect
    tr-plain-name
    let at a n in
        at line-of let f l in
            l 0 == if "" ret end
            f 1 source-line nip nip not if "" ret end
            g_files @ f 1 - da_get let sl in
                # (its first line of code: the definition's own, or one under it)
                l sl strlist_len min l!
                while l 0 > if sl l 1 - strlist_get a n tr-defines? not else 0 end do l 1 - l! end
                l 0 == if "" ret end
                sl l 1 - strlist_get
                let da dn in
                    # (an :asm word's own)
                    da dn " ->" index_of 0 > da dn "[*" index_of 0 > and if
                        da dn "[*" index_of let k in da k + dn k - end
                        2dup "{" index_of dup 0 > if nip else drop end ret
                    end
                end
                # (one above it)
                256 strbuf_new
                let sb in
                    l for i in sb sl i strlist_get strbuf_append 10 strbuf_append_char sb! end
                    sb strbuf_str dup 1 - 0 max _ll_effect_above
                    let s e has in
                        has if sb strbuf_data s + e s - ll_effect_form sb strbuf_free ret end
                    end
                    sb strbuf_free
                end
                "#" a n str_cat " [" str_cat
                let ha hn in
                    begin
                        l 1 - l!
                        l 1 < if "" ret end
                        sl l 1 - strlist_get trim let la ln in
                            ln 0 == if "" ret end
                            la u8@ '#' != if "" ret end
                            la ln ha hn starts_with? if la hn 1 - + ln hn 1 - - ret end
                        end
                    again
                end
            end
        end
    end
end

#tr-type-named [*, name | name_len] -> [* | type]
# The program's struct, variant, enum or bits type of the name (a type of a file
# imported under another name is NAME.TYPE), or 0.
word tr-type-named
    let a n in
        g_inl @ a n elf_type_named dup if ret end drop
        g_inl @ "." a n str_cat elf_type_ending
    end
end

#tr-kind-source [*, name | name_len] -> [*, base | base_len]
# The base of a kind that a source of the program declares ("": none does).
word tr-kind-source
    let a n in
        g_lines @ not if "" ret end
        g_files @ da_len for f in
            f 1 + 1 source-line nip nip if
                g_files @ f da_get let sl in
                    sl strlist_len for i in
                        sl i strlist_get let la ln in
                            la ln "kind " starts_with? if
                                la 5 + ln 5 - trim let ka kn in
                                    ka kn a n starts_with? kn n > and if
                                        ka n + u8@ 32 == if ka n + kn n - trim ret end
                                    end
                                end
                            end
                        end
                    end
                end
            end
        end
        ""
    end
end

#tr-kind [*, item:TrItem, kind | kind_len] -> [*]
# What the item is by its kind.
word tr-kind
    let it:TrItem a n in
        1 it.cells! TR_INT it.form!
        20 for i in
            n 0 == if TR_ANY it.form! ret end
            a n "any" streq if TR_ANY it.form! ret end
            a n "int" streq a n "byte" streq or a n "flag" streq or if ret end
            a n "ptr" streq if TR_HEX it.form! ret end
            a n "float" streq if TR_FLOAT it.form! ret end
            a n "str" streq if TR_TEXT it.form! 2 it.cells! ret end
            a n "char*" streq if TR_CHARS it.form! ret end
            a n "WordAddr" streq if TR_CODE it.form! ret end
            a n "Fd" streq if 1 it.fd! ret end
            a n tr-type-named dup if it.type! TR_TYPED it.form! ret end drop
            'k' a n tr-info let f in
                defer f if f strlist_free end end
                f if
                    # (NAME FORM BASE CELLS PARTS)
                    f 5 strlist_get let pa pn in
                        f 4 strlist_get parse_int drop 1 max it.cells!
                        f 2 strlist_get let fa fn in
                            fa fn "tuple" streq if
                                pa pn "ptr,int" streq if TR_TEXT else TR_ANY end it.form! ret
                            end
                            fa fn "pointer" streq if TR_HEX it.form! ret end
                            fa fn "enum" streq fa fn "bits" streq or if ret end
                        end
                        f 3 strlist_get 2dup a n streq if 2drop pa pn end n! a!
                    end
                else
                    a n tr-kind-source let ba bn in
                        bn 0 == if
                            # (a type the debug information does not have: an address, or a number)
                            a n tr-struct-named? if TR_HEX else TR_ANY end it.form! ret
                        end
                        ba u8@ '(' == if
                            ba 1 + bn 1 - 2dup ")" index_of dup 0 < if drop else nip end split_ws let ps in
                                ps strlist_len 1 max it.cells!
                                ps strlist_len 2 == if ps 0 strlist_get "ptr" streq ps 1 strlist_get "int" streq and else 0 end
                                if TR_TEXT else TR_ANY end it.form!
                                ps strlist_free
                            end
                            ret
                        end
                        ba bn split_ws let ws in ws 0 strlist_get n! a! ws strlist_free end
                    end
                end
            end
        end
    end
end

#tr-struct-named? [*, name | name_len] -> [* | flag]
# A source of the program has a struct, a cstruct or a variant of the name.
word tr-struct-named?
    let a n in
        g_lines @ not if 0 ret end
        g_files @ da_len for f in
            f 1 + 1 source-line nip nip if
                g_files @ f da_get let sl in
                    sl strlist_len for i in
                        sl i strlist_get let la ln in
                            la ln "struct " index_of 0 >= la ln "variant " starts_with? or if
                                la ln split_ws let ws in
                                    ws strlist_len 1 > if
                                        "struct cstruct cunion variant" ws 0 strlist_get word-index 0 >=
                                        ws 1 strlist_get a n streq and if ws strlist_free 1 ret end
                                    end
                                    ws strlist_free
                                end
                            end
                        end
                    end
                end
            end
        end
        0
    end
end

#tr-text-pair? [*, a:TrItem | b:TrItem] -> [* | pair]
# The items are an address and the length of what is there: 1 a text for sure
# (addr len, s s_len, s_addr s_len, addr2 len2), 2 one when its bytes are (ptr n,
# name name_n; it may be a list and its count), 3 the same for ptr len, where 0 is
# the empty text, 0 no.
word tr-text-pair?
    let x:TrItem y:TrItem in
        x.form@ TR_HEX == x.form@ TR_ANY == or y.form@ TR_INT == y.form@ TR_ANY == or and not if 0 ret end
        x.name@ x.name_len@ y.name@ y.name_len@
        let xa xn ya yn in
            xn 0 == yn 0 == or if 0 ret end
            xa xn ya yn text-names? not if 0 ret end
            ya yn "n" streq ya yn "_n" ends_with? or if 2 ret end
            ya yn "len" streq xa xn "addr" streq not and if 3 else 1 end
        end
    end
end

#tr-items [*, side | side_len] -> [*, items | cells]
# The items of one side of an effect, `*, a:K | b` (a dyn_arr of TrItem), and how
# many cells they are (-1: it does not say).
word tr-items
    8 da_new 0
    let a n items cells in
        a n "R:" index_of dup 0 > if n! else drop end
        a n "|" index_of 0 < if a n trim "*" streq if items 0 else items -1 end ret end
        a n "," " " replace let sa sn in
            sn for k in sa k + u8@ '|' == if sa k + 32 u8! end end
            sa sn split_ws let ws in
                ws strlist_len for i in
                    ws i strlist_get let wa wn in
                        wa wn "*" streq if continue end
                        wa wn "..." streq if continue end
                        TrItem.size halloc let it:TrItem in
                            it TrItem.size 0 memset_bytes
                            wa wn ":" index_of let c in
                                # (NAME:KIND, NAME:REGISTER of an :asm word, NAME:KIND:REGISTER)
                                c 0 < if wn c! end
                                wa c str_copy it.name_len! it.name!
                                # (a flag's value, as `[*, v | 1] || [* | 0]` has it)
                                wa c parse_int nip if 0 it.name_len! end
                                wa c + 1 + wn c - 1 - 0 max let ka kn in
                                    ka kn ":" index_of dup 0 >= if kn! else drop end
                                    ka kn tr-register? if 0 kn! end
                                    it ka kn tr-kind
                                end
                                "errno err error" it.name@ it.name_len@ word-index 0 >= if 1 it.fd! end
                            end
                            items it da_push items!
                            cells it.cells@ + cells!
                        end
                    end
                end
                ws strlist_free
            end
            sa sn str_free
        end
        items da_len 1 - 0 max for i in
            items i da_get items i 1 + da_get let x:TrItem y:TrItem in
                x y tr-text-pair? dup x.pair! 1 == if TR_TEXT x.form! 2 x.cells! TR_LENGTH y.form! 0 y.cells! end
            end
        end
        items cells
    end
end

#tr-register? [*, name | name_len] -> [* | flag]
word tr-register?
    let a n in
        "rax rbx rcx rdx rsi rdi r8 r9 r10 r11 r14 r15" a n word-index 0 >=
        n 3 > if a 3 "xmm" streq else 0 end or
    end
end

#tr-ways [*, effect | len] -> [* | ways]
# The ways of an effect comment, `[IN] -> [OUT] || [OUT2]` (a dyn_arr of TrWay;
# empty when it is not one).
word tr-ways
    2 da_new
    let a n ways in
        a n "||" split let parts in
            0 -1
            let ins nin in
                parts strlist_len for i in
                    parts i strlist_get let pa pn in
                        pa pn "->" index_of let k in
                            k 0 >= if
                                pa k tr-brackets tr-items nin! ins!
                                pa k 2 + + pn k - 2 - pn! pa!
                            end
                            ins 0 == if break end
                            TrWay.size halloc let w:TrWay in
                                ins w.ins! nin w.nin!
                                pa pn tr-brackets tr-items w.nout! w.outs!
                                ways w da_push ways!
                            end
                        end
                    end
                end
            end
            parts strlist_free
        end
        ways
    end
end

#tr-brackets [*, addr | len] -> [*, addr | len]
# What is between the first [ and the ] after it.
word tr-brackets
    let a n in
        a n "[" index_of let k in
            k 0 < if "" ret end
            a k + 1 + n k - 1 - n! a!
        end
        a n "]" index_of dup 0 < if drop a n else a swap end
    end
end

#tr-word-new [*, name, name_len | address] -> [* | word]
# The word to be traced, with what its effect comment says, or what the
# compiler found when it has none.
word tr-word-new
    let a n at in
        TrWord.size halloc let w:TrWord in
            w TrWord.size 0 memset_bytes
            a n str_copy w.name_len! w.name! 0x7fffffffffffffff w.least!
            'w' a n tr-info let f in
                f if f 4 strlist_get else "" end dup 0 == if 2drop at a n tr-source-effect end
                tr-ways w.ways!
                f if w.ways@ da_len 0 == else 0 end if
                    # (w NAME IN OUT: counts alone)
                    f 2 strlist_get parse_int f 3 strlist_get parse_int
                    let ni iok no ook in
                        iok ook and if
                            TrWay.size halloc let way:TrWay in
                                ni tr-unnamed way.ins! ni way.nin! no tr-unnamed way.outs! no way.nout!
                                w.ways@ way da_push w.ways!
                            end
                        end
                    end
                end
            end
            w
        end
    end
end

#tr-unnamed [* | n] -> [* | items]
# Items without a name or a kind.
word tr-unnamed
    dup da_new
    let n items in
        n for i in
            TrItem.size halloc let it:TrItem in
                it TrItem.size 0 memset_bytes "" it.name_len! it.name! TR_ANY it.form! 1 it.cells!
                items it da_push items!
            end
        end
        items
    end
end

# ---------------------------------------------------------------------------
#  Values
# ---------------------------------------------------------------------------

#tr-item-to [*, sb, it:TrItem | cells] -> [* | sb]
# The item's value, its first cell at cells.
word tr-item-to
    let sb it:TrItem c in
        c @ let x in
            it.form@ match
                [TR_HEX] => x if sb x hex-to else sb "0" strbuf_append end
                [TR_FLOAT] => sb g_tr_regs @ if "?" else x f>str_short end strbuf_append
                [TR_TEXT] => sb x c 8 + @ text-at-to
                [TR_TYPED] => sb x it.type@ typed-to
                [TR_CODE] => x word-at 2dup "??" streq if 2drop sb x hex-to else let wa wn in sb "&" strbuf_append wa wn strbuf_append end end
                [TR_CHARS] => sb x -1 g_show @ type_show_text not if "0" strbuf_append end
                [_] =>
                    sb x strbuf_append_int
                    x 0 < x -4096 > and it.fd@ and if " " strbuf_append x tr-errno strbuf_append end
            end
        end
    end
end

#tr-errno [* | x] -> [*, addr | len]
# A negative errno's name ("": it is none).
word tr-errno 0 swap - errno_name end

#tr-items-to [*, sb, items | cells] -> [* | sb]
# The items with their names: `n: 5, s: "abc"`.
word tr-items-to
    let sb items c in
        0 0 let some past in
            items da_len for i in
                items i da_get let it:TrItem in
                    # (a length told with its text)
                    past if 0 past! c 8 + c! continue end
                    it.form@ TR_LENGTH == if continue end
                    some if ", " sb -rot strbuf_append sb! end
                    1 some!
                    it.name_len@ if sb it.name@ it.name_len@ strbuf_append ": " strbuf_append sb! end
                    it.pair@ 1 > if c @ c 8 + @ text-there? it.pair@ 3 == c 8 + @ 0 == and or else 0 end past!
                    past if sb c @ c 8 + @ text-at-to else sb it c tr-item-to end sb!
                    c it.cells@ 8 * + c!
                end
            end
        end
        sb
    end
end

#tr-cells-in [*, from, n | buf] -> [* | ok]
# n cells of the data stack from its top at the address, the deepest first.
word tr-cells-in
    let from n buf in
        n 0 <= if 1 ret end
        from g_tr_buf @ n 8 * tr-read not if 0 ret end
        n for i in buf i 8 * + g_tr_buf @ n i - 1 - 8 * + @ ! end
        1
    end
end

#tr-reg-in [* | i] -> [* | x]
# Register argument i of a register body, from the top one on.
word tr-reg-in
    match [0] => R_RDI [1] => R_RSI [2] => R_RDX [3] => R_RCX [4] => R_R8 [_] => R_R9 end reg
end

#tr-reg-out [* | i] -> [* | x]
word tr-reg-out match [0] => R_RAX [1] => R_RDX [2] => R_RCX [_] => R_RSI end reg end

# ---------------------------------------------------------------------------
#  Lines
# ---------------------------------------------------------------------------

#tr-flush [*] -> [*]
word tr-flush g_tr_out @ g_tr_sb @ strbuf_str write_all ignore g_tr_sb @ strbuf_reset drop end

#tr-put [*, addr | len] -> [*]
word tr-put g_tr_sb @ rot rot strbuf_append g_tr_sb! end

#tr-line-end [*] -> [*]
word tr-line-end
    "\n" tr-put
    g_tr_file @ not g_tr_sb @ strbuf_len 60000 > or if tr-flush end
end

#tr-ns-to [*, sb | ns] -> [* | sb]
# A time: 0.4 us, 12.3 ms, 2.50 s.
word tr-ns-to
    let sb t in
        t 1000000 < if sb t 50 + 100 / 1 strbuf_append_fixed " us" strbuf_append ret end
        t 1000000000 < if sb t 5000 + 10000 / 2 strbuf_append_fixed " ms" strbuf_append ret end
        sb t 5000000 + 10000000 / 2 strbuf_append_fixed " s" strbuf_append
    end
end

#tr-ns-put [* | ns] -> [*]
word tr-ns-put g_tr_sb @ swap tr-ns-to g_tr_sb! end

#tr-lead [*, thread:TrThread | deep] -> [*]
# A line's start: the thread, when there are more, and the space for its depth.
word tr-lead
    let t:TrThread deep in
        g_tr_ran @ 1 > if
            "[" tr-put t.tid@ thr-find let h:Thr in h if h.num@ else 0 end end int>str tr-put "] " tr-put
        end
        deep 40 min for i in "  " tr-put end
    end
end

#tr-show-start [*, thread:TrThread | call:TrCall] -> [*]
# The call's first line, when it is not written: something is told that
# happened in it.
word tr-show-start
    let t:TrThread c:TrCall in
        c.shown@ if ret end
        t c.deep@ tr-lead c.text@ strbuf_str tr-put tr-line-end
        1 c.shown!
    end
end

#tr-holds? [*] -> [* | flag]
# --if holds for the call (one that cannot be computed: it is said why, and
# the trace ends).
word tr-holds?
    g_tr_if @ g_tr_ifn @ eval-cell
    let x ok in
        ok if x 0 != ret end
        "l2 trace: --if " tr-put g_tr_if @ g_tr_ifn @ tr-put ": " tr-put g_why_not @ strbuf_str tr-put tr-line-end
        1 g_tr_over! 0
    end
end

#tr-named [*, items | vals] -> [*]
# From here on the items' names are locals of an expression.
word tr-named g_tr_vals! g_tr_items! end

#tr-ev-item [* | i] -> [*]
# The value of a name of the effect pushed, for an expression.
word tr-ev-item
    TR_LOCAL - let i in
        g_tr_vals @ i for k in g_tr_items @ k da_get let it:TrItem in it.cells@ 8 * + end end
        g_tr_items @ i da_get
        let c it:TrItem in
            it.form@ TR_LENGTH == if c 8 - @ ev-push ret end
            c @ ev-push
            it.form@ match
                [TR_TEXT] => it.pair@ not if c 8 + @ ev-push -2 g_ev_type! end
                [TR_FLOAT] => -1 g_ev_type!
                [_] =>
            end
        end
    end
end

#tr-ended [*, thread:TrThread, call:TrCall, bad, end | end_len] -> [*]
# A call is over, its end told: ` -> r: 5`, ` threw 7` (end); bad: it failed.
word tr-ended
    let t:TrThread c:TrCall bad a n in
        c.text@ 0 == g_tr_failed @ bad not and or g_tr_summary @ or if ret end
        t c.deep@ tr-lead
        c.shown@ if c.word@ let w:TrWord in w.name@ w.name_len@ end else c.text@ strbuf_str end tr-put
        a n tr-put tr-line-end
        g_tr_shown @ 1 + g_tr_shown!
    end
end

# ---------------------------------------------------------------------------
#  Calls
# ---------------------------------------------------------------------------

#tr-thread [* | tid] -> [* | thread]
# The thread's record, made when it has none.
word tr-thread
    let id in
        g_tr_threads @ da_len for i in
            g_tr_threads @ i da_get let t:TrThread in t.tid@ id == if t ret end end
        end
        TrThread.size halloc let t:TrThread in
            t TrThread.size 0 memset_bytes
            id t.tid! 8 da_new t.calls!
            g_tr_threads @ t da_push g_tr_threads!
            t
        end
    end
end

#tr-stack [* | thread:TrThread] -> [* | stack]
# Which data stack the thread is on: a task and a generator have their own,
# and a native stack too (0 in a program that has neither).
word tr-stack
    let t:TrThread in
        g_tr_switches @ not if 0 ret end
        t.tls@ 0 == if
            R_GS reg dup if 8 + tr-cell end
            dup 0 == if drop g_elf @ "__tls_main" elf_sym_find drop end
            t.tls!
        end
        t.tls@ TLS_DSTACK + tr-cell
    end
end

#tr-call-free [* | call:TrCall] -> [*]
word tr-call-free let c:TrCall in c.text@ if c.text@ strbuf_free end c hfree end end

#tr-top [*, thread:TrThread | stack] -> [* | i]
# The number of the thread's last call on the stack, or -1.
word tr-top
    let t:TrThread st in
        t.calls@ let cs in
            cs da_len let n in
                n for i in cs n i - 1 - da_get let c:TrCall in c.stack@ st == if n i - 1 - ret end end end
            end
        end
        -1
    end
end

#tr-drop [*, thread:TrThread | i] -> [*]
# Call i is over.
word tr-drop let t:TrThread i in t.calls@ i da_remove tr-call-free drop end end

#tr-time-to [*, sb, thread:TrThread | call:TrCall] -> [* | sb]
# How long the call took, counted for its word, and written after the text.
word tr-time-to
    let sb t:TrThread c:TrCall in
        g_tr_now @ c.t0@ - t.paused@ c.paused@ - - t.stops@ c.stops@ - 1 + g_tr_cost @ * - 0 max
        let ns in
            c.word@ let w:TrWord in
                w.calls@ 1 + w.calls!
                # (one in another of the word's is in its time)
                0 t.calls@ da_len for i in t.calls@ i da_get TrCall.word@ w == + end
                2 < if w.ns@ ns + w.ns! end
                w.least@ ns min w.least! w.most@ ns max w.most!
            end
            g_tr_untimed @ g_tr_summary @ or if sb ret end
            sb "    " strbuf_append ns tr-ns-to
        end
    end
end

global g_tr_now                 # when the thread stopped

#tr-ends [*, thread:TrThread, i, bad, text | text_len] -> [*]
# The thread's call i ended so: told, counted, dropped.
word tr-ends
    let t:TrThread i bad a n in
        t.calls@ i da_get let c:TrCall in
            64 strbuf_new a n strbuf_append t c tr-time-to let sb in
                t c bad sb strbuf_str tr-ended
                sb strbuf_free
            end
            t i tr-drop
        end
    end
end

#tr-left [*, thread:TrThread, stack | rsp] -> [*]
# The calls whose place on the native stack is given back, but not by a return
# (C's longjmp, a stack taken again): they are over.
word tr-left
    let t:TrThread st s in
        begin
            t st tr-top let i in
                i 0 < if ret end
                t.calls@ i da_get let c:TrCall in c.rsp@ s >= if ret end end
                t i 1 " was left" tr-ends
            end
        again
    end
end

#tr-error-to [*, sb | x] -> [* | sb]
# An error as throw has it: a record's message, or a code.
word tr-error-to
    let sb x in
        x 65535 > if x tr-cell 0x5252454c32 == else 0 end if
            sb x 16 + tr-cell x 24 + tr-cell text-at-to
            x 8 + tr-cell dup 1 != if swap " (" strbuf_append swap strbuf_append_int ")" strbuf_append else drop end ret
        end
        sb x strbuf_append_int
        x 0 < x -4096 > and if " " strbuf_append x tr-errno strbuf_append end
    end
end

#tr-caught [*, thread:TrThread, sort] -> [*]
# A throw comes to the try that takes it (sort 1), or none does (2): the calls
# it leaves are over.
word tr-caught
    let t:TrThread sort in
        t tr-stack R_R12 reg tr-cell
        let st rec in
            sort 1 == if rec 48 + tr-cell rec 112 + tr-cell else 0x7fffffffffffffff rec end
            let s err in
                begin
                    t st tr-top let i in
                        i 0 < if ret end
                        t.calls@ i da_get let c:TrCall in
                            c.rsp@ s >= if ret end
                            c.word@ let w:TrWord in w.thrown@ 1 + w.thrown! end
                        end
                        32 strbuf_new " threw " strbuf_append err tr-error-to
                        sort 2 == if ", which nothing catches" strbuf_append end
                        let sb in t i 1 sb strbuf_str tr-ends sb strbuf_free end
                    end
                again
            end
        end
    end
end

#tr-own-entry? [*, word:TrWord | address] -> [* | flag]
# The address is in the word's usual entry, which calls its register body: that
# call is told of already.
word tr-own-entry?
    let w:TrWord at in
        at g_text_lo @ < at g_text_hi @ >= or if 0 ret end
        at sym-find let k in
            k 0 < if 0 ret end
            g_names @ k strlist_get w.name@ w.name_len@ streq not if 0 ret end
            g_elf @ g_syms @ k da_get elf_sym_name "w_" starts_with?
        end
    end
end

#tr-begins [*, thread:TrThread, word:TrWord | regs] -> [* | call]
# The thread is at the start of a word: the call, or 0 when it is none, or not
# one asked for.
word tr-begins
    R_RSP reg
    let t:TrThread w:TrWord regs s in
        t tr-stack
        let st in
            t st s tr-left
            t st tr-top let i in
                i 0 >= if
                    t.calls@ i da_get let c:TrCall in
                        c.rsp@ s == if
                            # (its own loop goes back to its start)
                            c.word@ w == if 0 ret end
                            32 strbuf_new " -> as " strbuf_append w.name@ w.name_len@ strbuf_append " does" strbuf_append
                            let sb in t i 0 sb strbuf_str tr-ends sb strbuf_free end
                        end
                    end
                end
            end
            g_tr_over @ w.skip@ or if 0 ret end
            regs if w s tr-cell tr-own-entry? if 0 ret end end
            g_tr_first @ if g_tr_began @ g_tr_first @ >= else 0 end if 0 ret end
            TrCall.size halloc
            let c:TrCall in
                c TrCall.size 0 memset_bytes
                w c.word! s c.rsp! st c.stack! R_R12 reg c.r12! regs c.regs! s tr-cell c.ret!
                w.ways@ da_len if
                    w.ways@ 0 da_get let way:TrWay in
                        regs if way.nin@ 0 max 6 min let n in n for k in c.cells.addr k 8 * + n k - 1 - tr-reg-in ! end end
                        else R_R12 reg way.nin@ 0 max TR_CELLS min c.cells.addr tr-cells-in drop end
                        g_tr_if @ w.late@ not and if
                            way.ins@ c.cells.addr tr-named
                            g_tr_if @ g_tr_ifn @ eval-cell and
                            0 0 tr-named
                            not if c hfree 0 ret end
                        end
                    end
                end
                g_tr_summary @ g_tr_failed @ not and not if
                    64 strbuf_new w.name@ w.name_len@ strbuf_append "(" strbuf_append
                    w.ways@ da_len if
                        regs g_tr_regs!
                        w.ways@ 0 da_get let way:TrWay in
                            way.nin@ 0 < way.nin@ TR_CELLS > or if "..." strbuf_append
                            else way.ins@ c.cells.addr tr-items-to end
                        end
                        0 g_tr_regs!
                    else "?" strbuf_append end
                    ")" strbuf_append c.text!
                end
                # (what it is called in is told first)
                t st tr-top let i in
                    i 0 >= if
                        t.calls@ i da_get let o:TrCall in
                            tr-held? not if t o tr-show-start end
                            tr-held? if 0 else o.deep@ 1 + end c.deep!
                        end
                    end
                end
                tr-held? not if g_tr_began @ 1 + g_tr_began! end
                t.calls@ c da_push t.calls!
                c.ret@ tr-point-new dup if let p:TrPoint in 1 p.back! end else drop end
                c
            end
        end
    end
end

global g_tr_began               # the calls that started (--first counts them)
global g_tr_regs                # the values shown are of registers (a double's is not known)

#tr-held? [*] -> [* | flag]
# A call is told of when it ends, if it is one asked for.
word tr-held? g_tr_failed @ g_tr_summary @ or g_tr_lates @ or end

global g_tr_lates               # --if needs a word's results

#tr-way-out [*, word:TrWord | delta] -> [* | way]
# The way that takes delta cells more than it leaves (0: none does).
word tr-way-out
    let w:TrWord d in
        w.ways@ da_len for i in
            w.ways@ i da_get let way:TrWay in way.nin@ way.nout@ - d == way.nout@ 0 >= and if way ret end end
        end
        0
    end
end

#tr-bad? [*, items | cells] -> [* | flag]
# One of the results is a negative number that may be an errno.
word tr-bad?
    let items c in
        items da_len for i in
            items i da_get let it:TrItem in
                it.form@ TR_INT == it.form@ TR_ANY == or if c @ dup 0 < swap -4096 > and if 1 ret end end
                c it.cells@ 8 * + c!
            end
        end
        0
    end
end

sized_global g_tr_results 384   # what a call left, then what it was given

#tr-returned [* | thread:TrThread] -> [*]
# The thread is where a word traced returns to: the call that did is over.
word tr-returned
    R_RSP reg
    let t:TrThread s in
        t tr-stack let st in
            t st s 8 - tr-left
            t st tr-top let i in
                i 0 < if ret end
                t.calls@ i da_get let c:TrCall in
                    # (the place is come to otherwise, or by another call)
                    c.rsp@ 8 + s != if ret end
                    c.word@ let w:TrWord in
                        c.regs@ if w.ways@ da_len if w.ways@ 0 da_get else 0 end
                        else w R_R12 reg c.r12@ - 8 / tr-way-out end
                        let way:TrWay in
                            0 32 strbuf_new
                            let bad sb in
                                way if
                                    c.regs@ if way.nout@ 0 max 4 min for k in g_tr_results k 8 * + k tr-reg-out ! end
                                    else R_R12 reg way.nout@ TR_CELLS min g_tr_results tr-cells-in drop end
                                    way.outs@ g_tr_results tr-bad? bad!
                                    c.regs@ g_tr_regs!
                                    way.outs@ da_len if
                                        sb " -> " strbuf_append way.outs@ g_tr_results tr-items-to sb!
                                    end
                                    0 g_tr_regs!
                                    w.late@ if
                                        g_tr_results way.nout@ 8 * + c.cells.addr way.nin@ TR_CELLS min 8 * memcpy 2drop
                                        way.outs@ da_clone way.ins@ dup da_data swap da_len da_extend let all in
                                            all g_tr_results tr-named
                                            g_tr_if @ g_tr_ifn @ eval-cell and
                                            0 0 tr-named
                                            all da_free
                                        end
                                        not if sb strbuf_free t i tr-drop ret end
                                    end
                                elif w.ways@ da_len if
                                    sb " -> not what its effect comment says: " strbuf_append
                                    c.r12@ R_R12 reg - 8 / let d in
                                        d abs strbuf_append_int d abs 1 == if " cell" else " cells" end strbuf_append
                                        d 0 < if " fewer than before" else " more than before" end strbuf_append sb!
                                    end
                                end
                                sb strbuf_len 0 == c.shown@ and if sb " returned" strbuf_append sb! end
                                bad if w.bad@ 1 + w.bad! end
                                t i bad sb strbuf_str tr-ends
                                sb strbuf_free
                            end
                        end
                    end
                end
            end
        end
    end
end

# ---------------------------------------------------------------------------
#  The loop
# ---------------------------------------------------------------------------

#tr-at-point [*, thr:Thr | point:TrPoint] -> [*]
# The thread stopped at the int3 of the place: what that means, and on.
word tr-at-point
    let h:Thr p:TrPoint in
        h.tid@ tr-thread let t:TrThread in
            g_regs @ R_RIP + p.addr@ !
            p.back@ if t tr-returned end
            p.catch@ if t p.catch@ tr-caught end
            p.enter@ if t p.enter@ p.regs@ tr-begins else 0 end
            let c:TrCall in
                g_tr_first @ if
                    tr-held? if g_tr_shown @ g_tr_first @ >= else g_tr_began @ g_tr_first @ >= tr-any-open? not and end
                    if 1 g_tr_over! end
                end
                g_tr_over @ if
                    # (it is taken off its place with the others)
                    PT_SETREGS h.tid@ 0 g_regs @ pt drop 0 h.run! ret
                end
                t.stops@ 1 + t.stops!
                monotonic_ns let now in
                    t.paused@ now g_tr_now @ - + t.paused!
                    c if now c.t0! t.paused@ c.paused! t.stops@ c.stops! end
                end
                p.slot@ if
                    PT_POKEUSER h.tid@ R_RIP p.slot@ pt drop
                    1 h.run! PT_CONT h.tid@ 0 0 pt drop
                else
                    PT_SETREGS h.tid@ 0 g_regs @ pt drop
                    h.tid@ p tr-by-hand
                    h.pend@ 0 < if 1 h.run! PT_CONT h.tid@ 0 0 pt drop end
                end
            end
        end
    end
end

#tr-any-open? [*] -> [* | flag]
# A call has not returned.
word tr-any-open?
    g_tr_threads @ da_len for i in g_tr_threads @ i da_get let t:TrThread in t.calls@ da_len if 1 ret end end end
    0
end

#tr-gone [* | thr:Thr] -> [*]
# The thread ended: its calls did not return.
word tr-gone
    let h:Thr in
        h.tid@ tr-thread let t:TrThread in
            t.calls@ da_len if
                t.calls@ da_last let c:TrCall in
                    # (the innermost tells it; what it was in is told already)
                    tr-held? not if t c 1 " did not return" tr-ended end
                end
            end
            while t.calls@ da_len do t t.calls@ da_len 1 - tr-drop end
        end
    end
end

#tr-status [*, tid | status] -> [*]
# What the thread that stopped or ended says, and on with it.
word tr-status
    let id st in
        id thr-find let h:Thr in
            h 0 == if
                st 255 band 127 == if
                    # (a new thread; or a process, told of by its maker)
                    id task? if id thr-new let n:Thr in 1 n.run! g_tr_ran @ 1 + g_tr_ran! PT_CONT id 0 0 pt drop end
                    else g_kids @ id da_push g_kids! end
                end
                ret
            end
            0 h.run!
            st 255 band 127 != if
                id g_pid @ == if
                    thr-count for i in i thr-at tr-gone end
                    st wifexited if 0 g_end_sig! st wexitstatus g_end_code!
                    else st 127 band g_end_sig! "[the program was ended by " tr-put st 127 band signal_name tr-put "]" tr-put tr-line-end end
                    it-is-gone
                else h tr-gone h thr-drop end
                ret
            end
            h st thr-event let ev in
                ev PT_EV_EXEC == if
                    h tr-gone
                    "[the program became " tr-put g_pid @ exe-of tr-put " (exec): its words are not known, it is not traced on]" tr-put tr-line-end
                    PT_DETACH id 0 0 pt drop
                    1 g_left! 1 g_tr_over! ret
                end
                ev PT_EV_STOP == if
                    st 8 shr 255 band hold-signal? h.held!
                    1 h.run! h.held@ if PT_LISTEN else PT_CONT end id 0 0 pt drop ret
                end
                ev if 1 h.run! PT_CONT id 0 0 pt drop ret end
            end
            st 8 shr 255 band let sig in
                sig 5 == if
                    id g_tid! get-regs
                    R_RIP reg 1 - tr-point dup if h swap tr-at-point ret end drop
                end
                1 h.run! PT_CONT id 0 sig pt drop
            end
        end
    end
end

#tr-on-int [* | sig] -> [*]
word tr-on-int drop 1 g_tr_int! end
callback void tr-on-int(int sig)

#tr-on-tick [* | sig] -> [*]
# (a wait for the program ends, no more)
word tr-on-tick drop end
callback void tr-on-tick(int sig)

#tr-waits? [* | tid:Pid] -> [* | flag]
# The thread sleeps in a system call.
word tr-waits?
    as int int>str "task/" 2swap str_cat "/stat" str_cat g_pid @ -rot proc-path file_read not if 2drop 0 ret end
    2dup ") S " contains? -rot str_free
end

#tr-tick [*] -> [*]
# Now and then: a call that takes long is told of before it ends, and the lines
# are written.  (With --no-times only one that waits, so that a busy machine
# changes nothing in them.)
word tr-tick
    tr-held? not if
        monotonic_ns let now in
            g_tr_threads @ da_len for i in
                g_tr_threads @ i da_get let t:TrThread in
                    t.calls@ da_len if
                        t.calls@ da_last let c:TrCall in now c.t0@ - 150000000 > g_tr_untimed @ not t.tid@ tr-waits? or and if t c tr-show-start end end
                    end
                end
            end
        end
    end
    tr-flush
end

#tr-handler [*, sig | handler] -> [*]
# The signal ends a wait (no SA_RESTART).
word tr-handler
    let sig h in
        sig h signal_handle ignore
        # (as signal_handle has it, without the flag)
        sig 0 g_tr_buf @ 8 syscall.rt_sigaction drop
        g_tr_buf @ 8 + dup @ 0x10000000 bnot band !
        sig g_tr_buf @ 0 8 syscall.rt_sigaction drop
    end
end

#tr-leave [*] -> [*]
# The program is traced no more: the int3s out, no thread in a slot, the
# memory for them given back; it goes on.
word tr-leave
    thrs-stop bps-remove
    thr-count for i in
        i thr-at let h:Thr in
            h.run@ 2 == if continue end
            h.tid@ g_tid! get-regs
            begin
                R_RIP reg let at in
                    at g_tr_map @ < at g_tr_map_end @ >= or if break end
                    at g_tr_map @ - dup TR_SLOT % let k in
                        k - g_tr_map @ + tr-slot-point let p:TrPoint in
                            p 0 == if break end
                            k 0 == if R_RIP p.addr@ reg! break end
                            # (in a system call, or after it)
                            k 2 == p.addr@ tr-cell 0xffff band 0x050f == and if R_RIP p.addr@ 2 + reg! break end
                        end
                    end
                    PT_SINGLESTEP h.tid@ 0 0 pt drop
                    h.tid@ wait-for nip let s in
                        s 0x57f != if s h.pend! break end
                    end
                    get-regs
                end
            again
        end
    end
    g_tr_map @ if
        thr-count for i in i thr-at let h:Thr in h.run@ 2 != h.pend@ 0 < and if
            h.tid@ g_tid! get-regs 11 g_tr_map @ g_tr_map_end @ g_tr_map @ - 0 0 0 0 tr-syscall drop break
        end end end
        0 g_tr_map!
    end
    leave-it
end

#tr-slot-point [* | slot] -> [* | point]
word tr-slot-point
    let s in
        bp-count for i in i bp-addr tr-point dup if dup TrPoint.slot@ s == if ret end end drop end
        0
    end
end

global g_tr_map_end

#tr-loop [*] -> [*]
word tr-loop
    begin
        g_tr_int @ g_tr_over @ or if g_left @ not if tr-leave end ret end
        g_pid @ not if ret end
        # (what a step by hand said instead)
        thr-count for i in i thr-at let h:Thr in h.pend@ 0 >= h.run@ 0 == and if h.tid@ h.pend@ -1 h.pend! tr-status end end end
        g_pid @ not if ret end
        -1 g_cell @ WAIT_ALL 0 syscall.wait4
        monotonic_ns g_tr_now!
        let id in
            id -4 == if tr-tick
            elif id 0 < if it-is-gone ret
            else id g_cell @ u32@ tr-status end
        end
    again
end

# ---------------------------------------------------------------------------
#  The command
# ---------------------------------------------------------------------------

#tr-say [*, addr | len] -> [*]
# A line of the tracer's own.
word tr-say "l2 trace: " tr-put tr-put tr-line-end end

#tr-word-late [* | word:TrWord] -> [* | ok]
# Whether --if can be computed for the word: from its inputs, or with its
# results (late) (0: a name in it is none of the word's).
word tr-word-late
    let w:TrWord in
        g_tr_if @ 0 == if 1 ret end
        w.ways@ da_len 0 == if 0 ret end
        g_tr_results 384 0 memset_bytes
        w.ways@ 0 da_get let way:TrWay in
            way.ins@ g_tr_results tr-named g_tr_if @ g_tr_ifn @ eval-cell 2drop tr-unknown? not if 0 0 tr-named 1 ret end
            way.outs@ da_clone way.ins@ dup da_data swap da_len da_extend g_tr_results tr-named
            g_tr_if @ g_tr_ifn @ eval-cell 2drop tr-unknown? 0 0 tr-named if 0 ret end
            1 w.late! 1 g_tr_lates! 1
        end
    end
end

#tr-unknown? [*] -> [* | flag]
# An expression had no value because of a name it has.
word tr-unknown? g_why_not @ strbuf_str let a n in a n "unknown word" starts_with? a n "no field" starts_with? or a n "no struct" starts_with? or end end

#tr-asked? [*, name | len] -> [* | flag]
# The word was asked for by its name, not by a pattern.
word tr-asked?
    let a n in g_tr_args @ a n strlist_index_of 0 >= g_tr_args @ a n tr-plain-name strlist_index_of 0 >= or end
end

#tr-find-words [*] -> [*]
# The words asked for, and where their code starts.
word tr-find-words
    g_syms @ da_len for k in
        g_elf @ g_syms @ k da_get elf_sym_name let sa sn in
            sa sn "w_" starts_with? sa sn "wr_" starts_with? or not if continue end
            g_names @ k strlist_get let a n in
                g_tr_args @ strlist_len for i in
                    g_tr_args @ i strlist_get let pa pn in
                        a n pa pn glob_match? a n tr-plain-name pa pn glob_match? or if
                            g_tr_found @ i 1 da_set_at
                            a n g_elf @ g_syms @ k da_get elf_sym_value sa sn "wr_" starts_with? tr-word-at
                            break
                        end
                    end
                end
            end
        end
    end
end

#tr-word-at [*, name, name_len, address:int | regs] -> [*]
# A word traced, its code (or its register body) at the address.
word tr-word-at
    let a n at regs in
        0
        g_tr_words @ da_len for i in g_tr_words @ i da_get let w:TrWord in w.name@ w.name_len@ a n streq if drop w end end end
        dup 0 == if drop a n at tr-word-new g_tr_words @ over da_push g_tr_words! end
        let w:TrWord in g_tr_places @ at da_push w da_push regs da_push g_tr_places! end
    end
end

global g_tr_places              # where they start: 3 cells each, the address, the word, and whether it
                                # is a register body

#tr-missing [*] -> [* | n]
# How many of the names asked for have no code; said why.
word tr-missing
    0
    g_tr_args @ strlist_len for i in
        g_tr_found @ i da_get if continue end
        1 +
        g_tr_args @ i strlist_get let a n in
            g_places @ da_clear g_places! a n find-macro
            128 strbuf_new "'" strbuf_append a n strbuf_append "' " strbuf_append
            g_places @ da_len if
                "is a macro: its code is in the words that use it (at " strbuf_append g_places @ da_len 2 / strbuf_append_int
                " places), it is not called" strbuf_append
            else
                'w' a n tr-info dup if dup strlist_free end if
                    "has no code of its own: it is a short :asm word, copied where it is used, or a call of it is worked out while compiling" strbuf_append
                elif g_tr_info @ if
                    "is no word the program uses" strbuf_append
                else
                    "is no word the program has code for: it does not use it, or its calls were put in place (an inline word, an optimized program).  A program built with -p trace=" strbuf_append
                    a n strbuf_append " keeps it" strbuf_append
                end
            end
            let sb in sb strbuf_str tr-say sb strbuf_free end
        end
    end
end

#tr-start [*] -> [* | ok]
# The int3s in, for the first time (every thread is stopped).
word tr-start
    "/proc/" g_pid @ int>str str_cat "/mem" str_cat O_RDWR 0 open_file g_tr_mem!
    g_tr_mem @ 0 < if "the program's memory cannot be written" tr-say 0 ret end
    0x40000 tr-map g_tr_map! g_tr_map @ if
        g_tr_map @ g_tr_slots! g_tr_map @ 0x40000 + dup g_tr_slots_end! g_tr_map_end!
        tr-measure
    end
    # (moved since they were looked for, when the program is position independent)
    g_tr_places @ da_len 3 / for i in
        g_tr_places @ i 3 * da_get g_bias @ g_tr_bias @ - + tr-point-new let p:TrPoint in
            p if g_tr_places @ i 3 * 1 + da_get p.enter! g_tr_places @ i 3 * 2 + da_get p.regs! end
        end
    end
    g_syms @ da_len for k in
        g_names @ k strlist_get let a n in
            a n "except.sl:__try_resume" streq a n "except.sl:__uncaught" streq 2 * +
            g_elf @ g_syms @ k da_get elf_sym_name "w_" starts_with? and
            let sort in
                sort if g_elf @ g_syms @ k da_get elf_sym_value tr-point-new dup if let p:TrPoint in sort p.catch! end else drop end end
            end
            a n "async.sl:" starts_with? a n "gen.sl:" starts_with? or a n "gen_next" streq or a n "sched_run" streq or if 1 g_tr_switches! end
        end
    end
    1
end

#tr-totals [*] -> [*]
# --summary: a line for each word, the one that took longest first.
word tr-totals
    g_tr_words @ da_data g_tr_words @ da_len q( tr-longer? ) sort_by
    "     calls    failed         total          mean           min           max  word" tr-put tr-line-end
    g_tr_words @ da_len for i in
        g_tr_words @ i da_get let w:TrWord in
            w.calls@ int>str 10 tr-right w.thrown@ w.bad@ + int>str 10 tr-right
            g_tr_untimed @ w.calls@ 0 == or if 4 for k in "-" 14 tr-right end
            else
                w.ns@ tr-ns-right w.ns@ w.calls@ / tr-ns-right w.least@ tr-ns-right w.most@ tr-ns-right
            end
            "  " tr-put w.name@ w.name_len@ tr-put tr-line-end
        end
    end
end

#tr-longer? [*, a:TrWord | b:TrWord] -> [* | order]
word tr-longer? let a:TrWord b:TrWord in b.ns@ a.ns@ - dup 0 == g_tr_untimed @ or if drop b.calls@ a.calls@ - end end end

#tr-right [*, addr, len | width] -> [*]
word tr-right let a n w in w n - 0 max for i in " " tr-put end a n tr-put end end

#tr-ns-right [* | ns] -> [*]
word tr-ns-right 24 strbuf_new swap tr-ns-to let sb in sb strbuf_str 14 tr-right sb strbuf_free end end

#tr-usage [*] -> [*, addr | len]
word tr-usage
    "usage: l2 trace [OPTIONS] WORD... [-- [COMPILER OPTIONS] FILE [ARGS]]
       l2 trace [OPTIONS] WORD... --attach PID
Runs a program and shows each call of the words: what it was given, what it
gave back, how long it took.  Without a FILE the project's program.  A WORD may
have a * in it (\"str_*\").
  --if EXPR       only the calls where it is not 0: L2's words on the names of
                  the effect comment, `n 100 >`, or of the results, `r 0 <`
  --failed        only what throws or gives a negative number (an errno)
  --first N       only the first N; the program then runs on without a stop
  --summary       no lines: how many calls, how many failed, their times
  --no-times      without the times
  -o FILE         into the file, not to stderr
  --attach PID    a program that runs; Ctrl-C ends the trace and leaves it running"
end

#tr-options [* | from:int] -> [*, next | code]
# The options and words from argument `from` on, to a -- (next is what is after
# it); code: -1, or what to exit with.
word tr-options
    let i in
        "" let pa pn in
            while i argc < do
                i arg i 1 + argc < if i 1 + arg else "" end
                let a n va vn in
                    i 1 + i!
                    a n "--" streq if break end
                    a n "--help" streq a n "-h" streq or if tr-usage puts i 0 ret end
                    a n "--failed" streq if 1 g_tr_failed!
                    elif a n "--summary" streq if 1 g_tr_summary!
                    elif a n "--no-times" streq if 1 g_tr_untimed!
                    elif a n "--if" streq vn 0 > and if va g_tr_if! vn g_tr_ifn! i 1 + i!
                    elif a n "-o" streq vn 0 > and if
                        va vn O_WRONLY O_CREAT bor O_TRUNC bor 420 open_file dup 0 < if
                            drop "l2 trace: cannot write " ewrite_buf va vn eputs i 2 ret
                        end
                        g_tr_out! 1 g_tr_file! i 1 + i!
                    elif a n "--first" streq if
                        va vn parse_int over 0 > and not if drop "l2 trace: --first takes a number from 1 on" eputs i 2 ret end
                        g_tr_first! i 1 + i!
                    elif a n "--attach" streq vn 0 > and if va pa! vn pn! i 1 + i!
                    elif a n "-" starts_with? n 1 > and if
                        "l2 trace: no option " a n str_cat " (l2 trace --help)" str_cat eputs i 2 ret
                    else g_tr_args @ a n strlist_push g_tr_args! g_tr_found @ 0 da_push g_tr_found! end
                end
            end
            pa g_tr_pid! pn g_tr_pidn!
        end
        i -1
    end
end

global g_tr_pid                 # --attach's (text)
global g_tr_pidn

#tr-main [* | from] -> [* | code]
# l2db --trace: the arguments from the one after it on.
word tr-main
    2 g_tr_out! 4096 strbuf_new g_tr_sb! strlist_new g_tr_args! 8 da_new g_tr_found!
    8 da_new g_tr_words! 8 da_new g_tr_places! 8 da_new g_tr_threads! 64 hm_new g_tr_points!
    4096 alloc g_tr_buf! 216 alloc g_tr_save! 8 da_new g_tr_later! 1 g_tr_ran!
    tr-options
    let i code in
        code 0 >= if code ret end
        g_tr_args @ strlist_len 0 == g_tr_pidn @ 0 == i argc >= and or if tr-usage eputs 2 ret end
        1 g_tr!
        g_tr_pidn @ if g_tr_pid @ g_tr_pidn @ cmd-attach
        else i tr-program end
        # (what was said meanwhile: why not)
        g_elf @ 0 == g_tr_pidn @ g_pid @ not and or if g_text @ strbuf_str tr-put tr-flush 1 ret end
        g_text @ strbuf_reset g_text!
        g_bias @ g_tr_bias!
        tr-info-read tr-find-words
        tr-missing g_tr_args @ strlist_len == if tr-flush g_attached @ if leave-it end 2 ret end
        0 g_tr_words @ da_len for k in
            g_tr_words @ k da_get let w:TrWord in
                w tr-word-late if 1 + else 1 w.skip! g_why_not @ strbuf_str g_text @ strbuf_reset -rot strbuf_append g_text! end
                # (a word that a pattern found: its lines have a ? there)
                w.ways@ da_len 0 == w.name@ w.name_len@ tr-asked? and if w.name@ w.name_len@ " has no effect comment: what it is given and gives back is not known" str_cat tr-say end
            end
        end
        0 == if
            "--if " g_tr_if @ g_tr_ifn @ str_cat ": " str_cat g_text @ strbuf_str str_cat tr-say tr-flush g_attached @ if leave-it end 2 ret
        end
        g_attached @ not if start not if g_text @ strbuf_str tr-put tr-flush 1 ret end end
        g_pid @ g_tr_child!
        # (before an int3 is in the program: a Ctrl-C from here on takes them out again)
        g_attached @ if
            SIGINT sig_unblock ignore SIGTERM sig_unblock ignore SIGHUP sig_unblock ignore
            SIGINT tr-on-int.cb tr-handler SIGTERM tr-on-int.cb tr-handler SIGHUP tr-on-int.cb tr-handler
            thr-count g_tr_ran!
        end
        tr-start not if tr-flush g_attached @ if leave-it else end-it end 1 ret end
        SIGCHLD sig_unblock ignore
        SIGALRM tr-on-tick.cb tr-handler
        # (each 200 ms)
        g_tr_buf @ let b in b 0 ! b 8 + 200000 ! b 16 + 0 ! b 24 + 200000 ! 0 b 0 syscall.setitimer drop end
        PT_CONT g_resumed!
        g_attached @ let attached in
            thr-count for k in k thr-at let h:Thr in h.run@ 0 == h.pend@ 0 < and if h thr-go end end end
            tr-loop
            g_tr_summary @ if tr-totals end tr-flush
            attached if 0 ret end
        end
        # (untraced to its end)
        g_left @ g_tr_over @ or if tr-untraced end
        g_end_sig @ if g_end_sig @ 128 + else g_end_code @ end
    end
end

global g_tr_bias                # g_bias when the words were looked for

#tr-untraced [*] -> [*]
# The program that l2db started, let go, is waited for.
word tr-untraced
    g_tr_child @ 0 waitpid let id s in
        id 0 < if ret end
        s wifexited if 0 g_end_sig! s wexitstatus g_end_code! else s 127 band g_end_sig! end
    end
end

global g_tr_child

#tr-program [* | i] -> [*]
# The program and its arguments, from argument i on.
word tr-program
    let i in
        i arg let a n in
            a n load not if 0 g_elf! ret end
            a n "/" index_of 0 < if "./" a n str_cat else a n str_copy end 2dup cmd_new -rot str_free
        end
        argc i - 1 - for k in k i + 1 + arg cmd_arg end g_prog!
        SIGINT signal_ignore ignore
    end
end
