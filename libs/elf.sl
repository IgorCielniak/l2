# elf - an x86-64 ELF program read for a debugger or a profiler: its
# sections, its symbols and its DWARF line table (.debug_line, versions 2
# to 4, as l2c and l2s write it with --debug)
#
#   "a.out" elf_open                         # elf (0: not an ELF64 file)
#   dup ".text" elf_section                  # file offset, size, address, found
#   ... 2drop 2drop
#   dup elf_sym_count upto ... end           # elf_sym_name elf_sym_value ...
#   dup elf_lines                            # the line table (0: none)
#   dup elf_line_count upto ... end          # elf_line_row: address, file, line
#   elf_lines_free  elf_free
#
# The file is read whole; the names it gives are parts of it (valid until
# elf_free).

import stdlib.sl
import str.sl
import strbuf.sl
import dyn_arr.sl
import fs.sl
import encoding.sl

struct Elf
    field data 8                # the file's bytes
    field len 8
    field shoff 8               # the section headers
    field shnum 8
    field shstr 8               # the section names' table: its file offset
    field symoff 8              # .symtab: where, how many entries, and its names' table
    field symnum 8
    field stroff 8
end

#__elf_u64 [*, elf | off] -> [* | x]
word __elf_u64 swap Elf.data@ + @ end

#__elf_u32 [*, elf | off] -> [* | x]
word __elf_u32 swap Elf.data@ + u32@ end

#__elf_u16 [*, elf | off] -> [* | x]
word __elf_u16 swap Elf.data@ + u16@ end

#__elf_cstr [*, elf | off] -> [*, addr | len]
# The NUL-ended string at the offset (a part of the file).
word __elf_cstr
    with e o in
        e @ Elf.data@ o @ +
        0 while dup o @ + e @ Elf.len@ < if over over + c@ 0 != else 0 end do 1 + end
    end
end

#__elf_sh [*, elf | i] -> [* | off]
# Where section header i is in the file.
word __elf_sh with e i in e @ Elf.shoff@ i @ 64 * + end end

#elf_open [*, path | path_len] -> [* | elf]
# The program read, or 0 when it cannot be read or is no ELF64 x86-64 file.
word elf_open
    file_read not if 2drop 0 ret end
    with a n in
        n @ 64 < if a @ n @ str_free 0 ret end
        a @ u32@ 0x464c457f != a @ 4 + c@ 2 != or a @ 18 + u16@ 62 != or if a @ n @ str_free 0 ret end
        Elf.size alloc
        with e in
            e @ a @ Elf.data! e @ n @ Elf.len!
            e @ e @ 40 __elf_u64 Elf.shoff! e @ e @ 60 __elf_u16 Elf.shnum!
            e @ Elf.shoff@ e @ Elf.shnum@ 64 * + n @ > if e @ 0 Elf.shnum! end
            e @ Elf.shnum@ if e @ e @ e @ e @ 62 __elf_u16 __elf_sh 24 + __elf_u64 Elf.shstr! end
            # (.symtab, and the names its sh_link names)
            e @ Elf.shnum@ upto
                with i in
                    e @ i @ __elf_sh
                    with h in
                        e @ h @ 4 + __elf_u32 2 == if
                            e @ e @ h @ 24 + __elf_u64 Elf.symoff!
                            e @ e @ h @ 32 + __elf_u64 24 / Elf.symnum!
                            e @ e @ e @ e @ h @ 40 + __elf_u32 __elf_sh 24 + __elf_u64 Elf.stroff!
                        end
                    end
                end
            end
            e @
        end
    end
end

#elf_free [* | elf] -> [*]
word elf_free
    with e in e @ Elf.data@ e @ Elf.len@ str_free e @ Elf.size free end
end

#elf_section [*, elf, name | name_len] -> [*, offset, size, address | found]
# The section of that name: its file offset, size and address (0 0 0 0
# when there is none).
word elf_section
    with e na nn in
        e @ Elf.shnum@ upto
            e @ swap __elf_sh
            with h in
                e @ e @ Elf.shstr@ e @ h @ __elf_u32 + __elf_cstr na @ nn @ streq if
                    e @ h @ 24 + __elf_u64 e @ h @ 32 + __elf_u64 e @ h @ 16 + __elf_u64 1 ret
                end
            end
        end
        0 0 0 0
    end
end

#elf_data [* | elf] -> [* | addr]
# Where the file's bytes are (a section's offset from here).
word elf_data Elf.data@ end

#elf_entry [* | elf] -> [* | address]
word elf_entry 24 __elf_u64 end

#elf_sym_count [* | elf] -> [* | n]
# The symbols in .symtab (0 without one).
word elf_sym_count Elf.symnum@ end

#__elf_sym [*, elf | i] -> [* | off]
word __elf_sym with e i in e @ Elf.symoff@ i @ 24 * + end end

#elf_sym_name [*, elf | i] -> [*, addr | len]
word elf_sym_name
    with e i in e @ e @ Elf.stroff@ e @ e @ i @ __elf_sym __elf_u32 + __elf_cstr end
end

#elf_sym_value [*, elf | i] -> [* | address]
word elf_sym_value with e i in e @ e @ i @ __elf_sym 8 + __elf_u64 end end

#elf_sym_size [*, elf | i] -> [* | size]
word elf_sym_size with e i in e @ e @ i @ __elf_sym 16 + __elf_u64 end end

#elf_sym_code? [*, elf | i] -> [* | flag]
# The symbol is in a section of code (SHF_EXECINSTR), and no file or
# section symbol.
word elf_sym_code?
    with e i in
        e @ i @ __elf_sym
        with s in
            e @ Elf.data@ s @ + 4 + c@ 15 band 3 >= if 0 ret end
            e @ s @ 6 + __elf_u16
            with x in
                x @ 0 == x @ e @ Elf.shnum@ >= or if 0 ret end
                e @ e @ x @ __elf_sh 8 + __elf_u64 4 band 0 !=
            end
        end
    end
end

#elf_sym_find [*, elf, name | name_len] -> [*, address | found]
# The symbol of that name's value.
word elf_sym_find
    with e na nn in
        e @ elf_sym_count upto
            with i in
                e @ i @ elf_sym_name na @ nn @ streq if e @ i @ elf_sym_value 1 ret end
            end
        end
        0 0
    end
end

# ---------------------------------------------------------------------------
#  The line table
# ---------------------------------------------------------------------------

struct ElfLines
    field rows 8                # 4 cells a row: address, file (from 1), line, 1 at a sequence's end
    field files 8               # a strlist of the file names (parts of the file)
end

#elf_line_count [* | lines] -> [* | n]
word elf_line_count ElfLines.rows@ da_len 4 / end

#elf_line_row [*, lines | i] -> [*, address, file | line]
word elf_line_row
    with t i in
        t @ ElfLines.rows@ i @ 4 * da_get t @ ElfLines.rows@ i @ 4 * 1 + da_get t @ ElfLines.rows@ i @ 4 * 2 + da_get
    end
end

#elf_line_files [* | lines] -> [* | n]
# How many file names the table has.
word elf_line_files ElfLines.files@ strlist_len end

#elf_line_end? [*, lines | i] -> [* | flag]
# The row ends a sequence (its address is past the code it covers).
word elf_line_end? with t i in t @ ElfLines.rows@ i @ 4 * 3 + da_get end end

#elf_line_file [*, lines | file] -> [*, addr | len]
# A file's name (from 1, as the rows give them; "" for none).
word elf_line_file
    with t f in
        f @ 1 < f @ t @ ElfLines.files@ strlist_len > or if "" ret end
        t @ ElfLines.files@ f @ 1 - strlist_get
    end
end

#elf_lines_free [* | lines] -> [*]
word elf_lines_free
    with t in t @ ElfLines.rows@ da_free t @ ElfLines.files@ strlist_free t @ ElfLines.size free end
end

#__elf_row [*, lines, address, file, line | end] -> [*]
word __elf_row
    with t a f l x in
        t @ ElfLines.rows@ a @ da_push f @ da_push l @ da_push x @ da_push t @ swap ElfLines.rows!
    end
end

#__elf_uleb [* | p] -> [*, value | p]
# The ULEB128 at p, and where it ends.
word __elf_uleb dup 16 uleb_decode rot + end

#__elf_sleb [* | p] -> [*, value | p]
word __elf_sleb dup 16 sleb_decode rot + end

#__elf_skip_str [* | p] -> [* | p]
# Past the NUL-ended string at p.
word __elf_skip_str while dup c@ do 1 + end 1 + end

#__elf_line_unit [*, lines, p | end] -> [*]
# A line number program (its unit's bytes from p, after its length, to
# end) run: its rows added.
word __elf_line_unit
    with t p e in
        p @ u16@ dup 2 < swap 4 > or if ret end
        p @ u16@
        with ver in
            p @ 6 + p @ 2 + u32@ +
            with prog in
                p @ 6 + c@ p @ 7 +
                ver @ 4 >= if 1 + end
                with mininst q in
                    q @ 1 + c@ dup 128 >= if 256 - end q @ 2 + c@ q @ 3 + c@
                    with lbase lrange obase in
                        q @ 4 +
                        # (the standard opcodes' lengths, then the directories)
                        obase @ 1 - +
                        while dup c@ do __elf_skip_str end 1 +
                        # (the files)
                        t @ ElfLines.files@ strlist_len
                        with fbase in
                            while dup c@ do
                                dup dup 0 while 2dup + c@ do 1 + end nip
                                t @ ElfLines.files@ -rot strlist_push t @ swap ElfLines.files!
                                __elf_skip_str __elf_uleb nip __elf_uleb nip __elf_uleb nip
                            end
                            drop
                            # (the program: a state machine whose rows are kept)
                            prog @ 0 1 1
                            with pc addr file line in
                                while pc @ e @ < do
                                    pc @ c@ pc pc @ 1 + !
                                    with op in
                                        op @ obase @ >= if
                                            op @ obase @ -
                                            with adj in
                                                addr addr @ adj @ lrange @ / mininst @ * + !
                                                line line @ lbase @ + adj @ lrange @ % + !
                                                t @ addr @ file @ fbase @ + line @ 0 __elf_row
                                            end
                                        else
                                            op @ 0 == if
                                                pc @ __elf_uleb
                                                with len at in
                                                    at @ c@
                                                    with sub in
                                                        sub @ 1 == if
                                                            t @ addr @ file @ fbase @ + line @ 1 __elf_row
                                                            addr 0 ! file 1 ! line 1 !
                                                        end
                                                        sub @ 2 == if addr at @ 1 + @ ! end
                                                    end
                                                    pc at @ len @ + !
                                                end
                                            else
                                                op @ 1 == if t @ addr @ file @ fbase @ + line @ 0 __elf_row end
                                                op @ 2 == if pc @ __elf_uleb pc swap ! mininst @ * addr @ + addr swap ! end
                                                op @ 3 == if pc @ __elf_sleb pc swap ! line @ + line swap ! end
                                                op @ 4 == if pc @ __elf_uleb pc swap ! file swap ! end
                                                op @ 5 == op @ 12 == or if pc @ __elf_uleb pc swap ! drop end
                                                op @ 8 == if addr addr @ 255 obase @ - lrange @ / mininst @ * + ! end
                                                op @ 9 == if addr addr @ pc @ u16@ + ! pc pc @ 2 + ! end
                                                # (an opcode this reader does not know: its arguments skipped)
                                                op @ 12 > if
                                                    q @ 4 + op @ 1 - + c@ for pc @ __elf_uleb pc swap ! drop end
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
        end
    end
end

#elf_lines [* | elf] -> [* | lines]
# The DWARF line table (each unit's rows, in order), or 0 without one.
word elf_lines
    with e in
        e @ ".debug_line" elf_section not if drop drop drop 0 ret end
        drop
        with off size in
            ElfLines.size alloc
            with t in
                t @ 64 da_new ElfLines.rows! t @ strlist_new ElfLines.files!
                e @ Elf.data@ off @ +
                with p in
                    p @ size @ +
                    with end_ in
                        while p @ 4 + end_ @ <= do
                            p @ u32@
                            with len in
                                len @ 0xfffffff0 >= if break end
                                t @ p @ 4 + p @ 4 + len @ + end_ @ min __elf_line_unit
                                p p @ 4 + len @ + !
                            end
                        end
                    end
                end
                t @
            end
        end
    end
end

#elf_line_find [*, lines | address] -> [* | i]
# The last row at or before the address (the rows in address order, as one
# unit's sequence is), or -1.
word elf_line_find
    with t a in
        0 t @ elf_line_count
        with lo hi in
            while lo @ hi @ < do
                lo @ hi @ + 2 /
                with m in
                    t @ ElfLines.rows@ m @ 4 * da_get a @ <= if lo m @ 1 + ! else hi m @ ! end
                end
            end
            lo @ 1 -
        end
    end
end

#elf_line_of [*, lines | address] -> [*, file | line]
# The source line the code at the address belongs to (0 0 for none: before
# the first row, or at or past a sequence's end).
word elf_line_of
    with t a in
        t @ a @ elf_line_find
        with i in
            i @ 0 < if 0 0 ret end
            t @ i @ elf_line_end? if 0 0 ret end
            t @ i @ elf_line_row rot drop
        end
    end
end

# ---------------------------------------------------------------------------
#  L2's labels
# ---------------------------------------------------------------------------

#__elf_hex2 [*, addr, len | at] -> [* | byte]
# The byte _XX (lowercase hex digits) at AT writes, or -1.
word __elf_hex2
    with a n at in
        at @ 3 + n @ > if -1 ret end
        a @ at @ + c@ 95 != if -1 ret end
        0 1
        with v k in
            while k @ 3 < do
                a @ at @ + k @ + c@
                with c in
                    c @ 48 >= c @ 57 <= and if
                        v v @ 16 * c @ 48 - + !
                    else
                        c @ 97 >= c @ 102 <= and not if -1 ret end
                        v v @ 16 * c @ 87 - + !
                    end
                end
                k k @ 1 + !
            end
            v @
        end
    end
end

#__elf_alnum? [* | byte] -> [* | flag]
word __elf_alnum?
    with b in
        b @ 48 >= b @ 57 <= and if 1 ret end
        b @ 65 >= b @ 90 <= and if 1 ret end
        b @ 97 >= b @ 122 <= and
    end
end

#__elf_need [* | byte] -> [* | n]
# The bytes of a UTF-8 character that starts with the byte (from 0xc2 on).
word __elf_need
    dup 224 < if drop 2 ret end
    240 < if 3 ret end
    4
end

#__elf_utf8? [*, seq | n] -> [* | flag]
# Whether the N bytes at SEQ are one well-formed UTF-8 character (of 2 to
# 4 bytes).
word __elf_utf8?
    with s n in
        s @ c@ __elf_need
        n @ != if 0 ret end
        s @ c@ 244 > if 0 ret end
        s @ c@ s @ 1 + c@
        with b0 b1 in
            b0 @ 224 == b1 @ 160 < and if 0 ret end
            b0 @ 237 == b1 @ 159 > and if 0 ret end
            b0 @ 240 == b1 @ 144 < and if 0 ret end
            b0 @ 244 == b1 @ 143 > and if 0 ret end
        end
        1
    end
end

#__elf_seq [*, addr, len, at, byte, seq | need] -> [*, got | follow]
# The bytes of a UTF-8 character _XX writes from AT on (BYTE the first),
# into SEQ: as many as are there (up to NEED, each from 0x80 to 0xbf), and
# where the text after them starts.
word __elf_seq
    with a n at b seq need in
        seq @ b @ c! 1 at @ 3 +
        with got follow in
            while got @ need @ < do
                a @ n @ follow @ __elf_hex2
                dup 128 < over 191 > or if drop got @ follow @ ret end
                seq @ got @ + swap c!
                got got @ 1 + ! follow follow @ 3 + !
            end
            got @ follow @
        end
    end
end

#elf_word_name [*, addr | len] -> [*, addr | len]
# The source name of a word label (w_NAME, the bytes of NAME's UTF-8 other
# than ASCII letters, digits and _ written _XX: one ASCII byte, or a whole
# character's), or the symbol itself; a register body wr_NAME (l2c -O3) is
# the word too.  A new string.
word elf_word_name
    2dup "wr_" starts_with? if
        3 - swap 3 + swap
    else
        2dup "w_" starts_with? not if str_copy ret end
        2 - swap 2 + swap
    end
    0 over 1 + strbuf_new 8 alloc
    with a n at sb seq in
        while at @ n @ < do
            a @ n @ at @ __elf_hex2 0
            with b done in
                b @ 0 >= b @ 128 < and b @ __elf_alnum? not and b @ 95 != and if
                    sb @ b @ strbuf_append_char sb swap !
                    at at @ 3 + !
                    done 1 !
                end
                done @ not b @ 194 >= and if
                    b @ __elf_need
                    with need in
                        a @ n @ at @ b @ seq @ need @ __elf_seq
                        with got follow in
                            got @ need @ == if
                                seq @ got @ __elf_utf8? if
                                    sb @ seq @ got @ strbuf_append sb swap !
                                    at follow @ !
                                    done 1 !
                                end
                            end
                        end
                    end
                end
                done @ not if
                    sb @ a @ at @ + c@ strbuf_append_char sb swap !
                    at at @ 1 + !
                end
            end
        end
        seq @ 8 free
        sb @ strbuf_detach
    end
end
