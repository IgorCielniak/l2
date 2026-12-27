# fuzz_state - the program's own cells, put back and compared (`l2 fuzz --same`)
#
# Two words do the same only when they also leave the same in the globals.  The
# program's cells (the data and bss of its files and of the modules they
# import, and a few of the thread's block) are kept as they are before the first run
# (_fs_keep).  After each side's run _fs_take notes the cells it changed and
# puts them back, so that every side starts from the same state; _fs_diff then
# compares what two sides noted.
#
# A cell is a number here: the ranges' cells of 8 bytes, one after the other.  Not
# in a range: what the allocator, the checks of --check-memory and the fuzzer
# keep (they are loaded before the program: see plugins/fuzz.sl).

import stdlib.sl
import gvars.sl
import str.sl
import strbuf.sl
import dyn_arr.sl
import values.sl
import fs.sl
ifdef __L2_CHECK_MEMORY
import memcheck.sl
endif

struct FsRange
    field at ptr            # where it is
    field was ptr           # what it had
    field cells i64
    field first i64         # its first cell's number
end

struct FsName
    field at ptr
    field size i64          # 0: not known, up to the next one
    field name ptr
    field len i64
end

const _FS_LISTS 4           # what the runs changed: the two sides', and those that make sure
const _FS_FOUND 64          # the most differences looked at together

# What is known of a cell (shared by the processes).
const _FS_NOISE 1           # it is not the same after two runs of one side
const _FS_WRITTEN 2
const _FS_MUCH 4            # it leads to more memory than is compared

const _FS_PAIRS 1024        # blocks compared for one cell
const _FS_CELLS 0x20000     # cells of blocks compared for one cell

global _fs_ranges           # FsRange each (dyn_arr.sl)
global _fs_names            # FsName each
global _fs_all              # how many cells there are
global _fs_marks            # shared: a byte for each cell
sized_global _fs_lists 32   # cell and value each
sized_global _fs_counts 32
global _fs_found            # the differences: cell, the two values
global _fs_fd               # the first descriptor a run may have opened
global _fs_pairs            # the blocks being compared: record and record
global _fs_npairs
global _fs_left             # how much more is compared
global _fs_maps             # the program's memory that it cannot write: start, end

# Where two values that are not the same differ: in the cell itself (_fs_in is 0),
# or in the blocks they lead to: the block's size, the byte, the values.
global _fs_in
global _fs_at
global _fs_a
global _fs_b

#_fs_scan [*, at:ptr, was:ptr, cells:int, first:int | to:ptr] -> [* | to:ptr]
# Notes the cells that are not as they were (number and value, at to), and puts them
# back: the end of the notes.
:asm _fs_scan [*, at:ptr:rdi, was:ptr:rsi, cells:int:rcx, first:int:r9 | to:ptr:rdx] -> [* | to:ptr:rdx] {
    xor r8d, r8d
.next:
    mov rax, rcx
    sub rax, r8
    cmp rax, 8
    jb .cells
    movdqu xmm0, [rdi + r8*8]
    movdqu xmm1, [rsi + r8*8]
    pcmpeqb xmm0, xmm1
    movdqu xmm2, [rdi + r8*8 + 16]
    movdqu xmm3, [rsi + r8*8 + 16]
    pcmpeqb xmm2, xmm3
    pand xmm0, xmm2
    movdqu xmm1, [rdi + r8*8 + 32]
    movdqu xmm3, [rsi + r8*8 + 32]
    pcmpeqb xmm1, xmm3
    pand xmm0, xmm1
    movdqu xmm2, [rdi + r8*8 + 48]
    movdqu xmm3, [rsi + r8*8 + 48]
    pcmpeqb xmm2, xmm3
    pand xmm0, xmm2
    pmovmskb eax, xmm0
    cmp eax, 0xffff
    jne .eight
    add r8, 8
    jmp .next
.eight:
    mov eax, 8
.cells:
    lea r10, [r8 + rax]
.cell:
    cmp r8, r10
    jae .more
    mov rax, [rdi + r8*8]
    mov r11, [rsi + r8*8]
    cmp rax, r11
    je .same
    mov [rdi + r8*8], r11
    lea r11, [r9 + r8]
    mov [rdx], r11
    mov [rdx + 8], rax
    add rdx, 16
.same:
    inc r8
    jmp .cell
.more:
    cmp r8, rcx
    jb .next
}
;

#_fs_range [*, at:ptr | bytes:int] -> [*]
# Memory of the program that its words may write.
word _fs_range
    let at n in
        n 8 < if ret end
        _fs_ranges @ 0 == if 4 da_new _fs_ranges! end
        FsRange.size halloc as FsRange let r:FsRange in
            at r.at! n 8 / r.cells! _fs_all @ r.first!
            r.cells@ _fs_all+!
            _fs_ranges @ r da_push _fs_ranges!
        end
    end
end

#_fs_name [*, name:str, at:ptr | bytes:int] -> [*]
# The name of a cell or more (bytes 0: not known).
word _fs_name
    let a n at size in
        _fs_names @ 0 == if 64 da_new _fs_names! end
        FsName.size halloc as FsName let m:FsName in
            a m.name! n m.len! at m.at! size m.size!
            _fs_names @ m da_push _fs_names!
        end
    end
end

#fuzz_cells [*, data:ptr, data_end:ptr, bss:ptr | bss_end:ptr] -> [*]
# The program's cells, and those of the thread's block and of mem.sl that a word can
# read again.  (The other bytes of the block are scratch room: a text a word
# leaves there is compared as the word's result.)
word fuzz_cells
    let d de b be in d de d - _fs_range b be b - _fs_range end
    oom_handler 8 _fs_range "oom_handler" oom_handler 8 _fs_name
    tls let t in
        t 16 _fs_range "async.sl's scheduler" t 8 _fs_name "rand's state" t 8 + 8 _fs_name
        t 32 + 16 _fs_range "the arena scope" t 32 + 8 _fs_name "getc's byte" t 40 + 8 _fs_name
        t 56 + 8 _fs_range "the generator running" t 56 + 8 _fs_name
        t TLS_JSON_ERR + 48 _fs_range "json_error's place" t TLS_JSON_ERR + 48 _fs_name
        t TLS_REGEX + 48 + 16 _fs_range "regex's last error" t TLS_REGEX + 48 + 16 _fs_name
        t TLS_BW_STDOUT + 4144 _fs_range "bw_stdout's buffer" t TLS_BW_STDOUT + 4144 _fs_name
    end
end

#fuzz_cell [*, name:str, at:ptr | bytes:int] -> [*]
# A global of the program.
word fuzz_cell _fs_name end

#_fs_read_maps [*] -> [*]
# Where the program's literals and code are: what it cannot write.
word _fs_read_maps
    48 da_new let out in
        "/proc/self/maps" file_read ignore let a n in
            a n "\n" split let lines in
                lines strlist_len for i in
                    lines i strlist_get let l ln in
                        # (START-END rw-p ...)
                        l ln "-" index_of l ln " " index_of let d s in
                            d 0 > s d > and if
                                l s + 2 + u8@ '-' == if
                                    l d parse_hex ignore l d + 1 + s d - 1 - parse_hex ignore let lo hi in
                                        out lo da_push hi da_push out!
                                    end
                                end
                            end
                        end
                    end
                end
                lines strlist_free
            end
        end
        out _fs_maps!
    end
end

#_fs_keep [* | marks:ptr] -> [*]
# The state every run starts from is the one now.  marks: _fs_all bytes that are shared.
word _fs_keep
    _fs_marks!
    # (`rand` would take the time for its first number)
    0x5851f42d4c957f2d tls 8 + swap !
    _fs_ranges @ da_len for i in
        _fs_ranges @ i da_get as FsRange let r:FsRange in
            0 r.cells@ 8 * 3 34 -1 0 mmap r.was!
            r.was@ r.at@ r.cells@ 8 * memcpy 2drop
        end
    end
    _FS_LISTS for i in 0 _fs_all @ 16 * 16 + 3 34 -1 0 mmap _fs_lists i 8 * + swap ! end
    _FS_FOUND 24 * halloc _fs_found! _FS_PAIRS 16 * halloc _fs_pairs!
    _fs_read_maps
end

#_fs_begin [*] -> [*]
# In the process of the runs: the descriptors from here on are a run's.
word _fs_begin 0 syscall.dup let fd in fd _fs_fd! fd syscall.close ignore end end

#_fs_take [* | list:int] -> [*]
# After a run: what it changed, noted in the list, and all as before.
word _fs_take
    let k in
        # (what bw_stdout's buffer has after its last byte is of no use)
        tls TLS_BW_STDOUT + let b in b 16 + @ let n in n 0 >= n 4096 < and if b 48 + n + 4096 n - memzero end end end
        _fs_lists k 8 * + @ let to in
            _fs_ranges @ da_len for i in
                _fs_ranges @ i da_get as FsRange let r:FsRange in r.at@ r.was@ r.cells@ r.first@ to _fs_scan to! end
            end
            _fs_counts k 8 * + to _fs_lists k 8 * + @ - 16 / !
        end
        # (one opened again has the same number)
        _fs_fd @ 2 > if _fs_fd @ 0x7fffffff 0 syscall.close_range ignore end
    end
end

#_fs_count [* | list:int] -> [* | n:int]
word _fs_count 8 * _fs_counts + @ end

#_fs_note [*, list:int | i:int] -> [*, cell:int | value:int]
word _fs_note let k i in _fs_lists k 8 * + @ i 16 * + dup @ swap 8 + @ end end

#_fs_range_of [* | cell:int] -> [* | r:FsRange]
word _fs_range_of
    let c in
        0 _fs_ranges @ da_len for i in
            drop _fs_ranges @ i da_get
            dup as FsRange let r:FsRange in c r.first@ r.cells@ + < if break end end
        end
        as FsRange
    end
end

#_fs_was [* | cell:int] -> [* | value:int]
word _fs_was let c in c _fs_range_of let r:FsRange in r.was@ c r.first@ - 8 * + @ end end end

#_fs_value [*, list:int | cell:int] -> [* | value:int]
# What the cell had after the list's run.
word _fs_value
    let k c in
        0 k _fs_count let lo hi in
            while lo hi < do
                lo hi + 2 / let m in k m _fs_note let c2 v in c2 c == if v ret end c2 c < if m 1 + lo! else m hi! end end end
            end
        end
        c _fs_was
    end
end

#_fs_mark [*, cell:int | mark:int] -> [*]
word _fs_mark let cell m in _fs_marks @ cell + dup u8@ m bor u8! end end

#_fs_marked? [*, cell:int | mark:int] -> [* | flag:flag]
word _fs_marked? let c m in _fs_marks @ c + u8@ m band 0 != end end

# ---------------------------------------------------------------------------
#  Whether two values are the same
# ---------------------------------------------------------------------------

#_fs_block [* | addr:ptr] -> [* | rec:ptr]
# The record of the block the address is in (0: none is known).
word _fs_block
ifdef __L2_CHECK_MEMORY
    _mc_block
elsedef
    drop 0
endif
end

#_fs_word [* | addr:ptr] -> [* | name:str]
# The word whose code is at the address ("": none).
word _fs_word
ifdef __L2_CHECK_MEMORY
    1 + _mc_name
elsedef
    drop ""
endif
end

#_fs_map [* | addr:ptr] -> [* | what:int]
# 1: a literal, 2: code, 0: something else.
word _fs_map
    let a in
        _fs_maps @ let m in
            m da_len 2 / for i in m i 2 * da_get a <= a m i 2 * 1 + da_get < and if a _fs_word nip if 2 else 1 end ret end end
        end
        0
    end
end

#_fs_like? [*, a:any | b:any] -> [* | flag:flag]
# The same value, or addresses of the same: a literal with the same bytes up to a 0, or the
# same place of two blocks, which are looked at later (_fs_pairs).
word _fs_like?
    let a b in
        a b == if 1 ret end
        a 4096 u< b 4096 u< or if 0 ret end
        a _fs_map 1 == b _fs_map 1 == and if
            4096 for i in
                a i + u8@ b i + u8@ let x y in x y != if 0 ret end x 0 == if 1 ret end end
            end
            0 ret
        end
        a _fs_block b _fs_block let r s in
            r 0 == s 0 == or if 0 ret end
            # (as far in, as big, both freed or both not)
            a r @ - b s @ - != r 8 + @ s 8 + @ != or r 40 + @ s 40 + @ != or if 0 ret end
            r 40 + @ 1 != if 1 ret end
            _fs_npairs @ for i in _fs_pairs @ i 16 * + dup @ r == swap 8 + @ s == and if 1 ret end end
            _fs_npairs @ _FS_PAIRS == if -1 _fs_left! 1 ret end
            _fs_pairs @ _fs_npairs @ 16 * + dup r ! 8 + s ! 1 _fs_npairs+!
            1
        end
    end
end

#_fs_same? [*, a:any, b:any | cell:int] -> [* | flag:flag]
# Whether a cell's two values are the same, with the memory they lead to.  One that leads
# to too much is, and is marked.
word _fs_same?
    let a b cell in
        0 _fs_npairs! _FS_CELLS _fs_left!
        a _fs_a! b _fs_b! 0 _fs_in! 0 _fs_at!
        a b _fs_like? not if 0 ret end
        0 let i in
            while i _fs_npairs @ < do
                _fs_pairs @ i 16 * + dup @ swap 8 + @ let r s in
                    r @ s @ r 8 + @ let p q n in
                        n 8 / _fs_left @ swap - _fs_left!
                        _fs_left @ 0 < if break end
                        n _fs_in!
                        n 8 / for k in
                            p k 8 * + @ q k 8 * + @ let x y in
                                x y != if x y _fs_like? not if x _fs_a! y _fs_b! k 8 * _fs_at! 0 ret end end
                            end
                        end
                        n 7 band for k in
                            n -8 band k + let o in
                                p o + u8@ q o + u8@ let x y in x y != if x _fs_a! y _fs_b! o _fs_at! 0 ret end end
                            end
                        end
                    end
                end
                i 1 + i!
            end
        end
        _fs_left @ 0 < if cell _FS_MUCH _fs_mark end
        1
    end
end

#_fs_diff [*, j:int | k:int] -> [* | n:int]
# How many cells (_FS_FOUND at most) are not the same after the runs of the two lists,
# in _fs_found; not those known to change by themselves.
word _fs_diff
    let j k in
        0 0 0 let x y n in
            begin
                x j _fs_count < y k _fs_count < let more1 more2 in
                    more1 more2 or not n _FS_FOUND == or if break end
                    more1 if j x _fs_note else 0x7fffffffffffffff 0 end
                    more2 if k y _fs_note else 0x7fffffffffffffff 0 end
                end
                let c1 v1 c2 v2 in
                    c1 c2 min let c in
                        c1 c == if x 1 + x! else c _fs_was v1! end
                        c2 c == if y 1 + y! else c _fs_was v2! end
                        c _FS_WRITTEN _fs_mark
                        c _FS_NOISE _fs_marked? if continue end
                        v1 v2 c _fs_same? if continue end
                        _fs_found @ n 24 * + let e in e c ! e 8 + v1 ! e 16 + v2 ! end
                        n 1 + n!
                    end
                end
            again
            n
        end
    end
end

#_fs_sure [* | n:int] -> [* | n:int]
# The differences that are there again after a second run of both sides (lists 2 and 3).
# A cell that the left side alone does not leave the same twice says nothing.
word _fs_sure
    0 let n kept in
        n for i in
            _fs_found @ i 24 * + let e in
                e @ e 8 + @ let c a in
                    2 c _fs_value 3 c _fs_value let a2 b2 in
                        a a2 c _fs_same? a2 b2 c _fs_same? not and if
                            _fs_found @ kept 24 * + let to in to c ! to 8 + a ! to 16 + e 16 + @ ! end
                            kept 1 + kept!
                        else
                            c _FS_NOISE _fs_mark
                        end
                    end
                end
            end
        end
        kept
    end
end

# ---------------------------------------------------------------------------
#  Telling
# ---------------------------------------------------------------------------

#_fs_add_name [*, sb:ptr | cell:int] -> [* | sb:ptr]
# The global the cell is in: "hits", "table, byte 16".
word _fs_add_name
    let sb c in
        c _fs_range_of let r:FsRange in
            r.at@ c r.first@ - 8 * + r.at@ 0 let at low best in
                _fs_names @ da_len for i in
                    _fs_names @ i da_get as FsName let m:FsName in
                        m.at@ at <= m.at@ low >= and if m.at@ low! m best! end
                    end
                end
                best if best as FsName let m:FsName in
                    at m.at@ - let o in
                        m.size@ 0 > o m.size@ >= and if sb "a cell without a name after " strbuf_append m.name@ m.len@ strbuf_append ret end
                        sb m.name@ m.len@ strbuf_append
                        o if ", byte " strbuf_append o strbuf_append_int end
                    end
                end else
                    sb "a cell without a name" strbuf_append
                end
            end
        end
    end
end

#_fs_add_value [*, sb:ptr | v:any] -> [* | sb:ptr]
word _fs_add_value
    let sb v in
        v 4096 u< if sb v strbuf_append_int ret end
        v _fs_map let what in
            what 1 == if sb "the literal " strbuf_append v v strlen 60 min vals_quote ret end
            what 2 == if
                sb "the word " strbuf_append v _fs_word strbuf_append ret
            end
        end
        v _fs_block let r in
            r if
                sb "an address in a block of " strbuf_append r 8 + @ strbuf_append_int " bytes" strbuf_append
                r 40 + @ 1 != if ", freed" strbuf_append end
                ret
            end
        end
        # (memory from the kernel: how much there is nobody knows)
        v 0x7f0000000000 u>= v 0x800000000000 u< and if sb "an address" strbuf_append ret end
        sb v strbuf_append_int
    end
end

#_fs_tell [*, sb:ptr, n:int | right:flag] -> [* | sb:ptr]
# What the n differences are on one side, a line each: "global hits = 2".
word _fs_tell
    let sb n right in
        n 4 min for i in
            _fs_found @ i 24 * + let e in
                e 8 + @ e 16 + @ let a b in
                    sb "\nglobal " strbuf_append e @ _fs_add_name " = " strbuf_append right if b else a end _fs_add_value drop
                    a b e @ _fs_same? drop
                    _fs_in @ if
                        sb ", its byte " strbuf_append _fs_at @ strbuf_append_int " = " strbuf_append right if _fs_b @ else _fs_a @ end _fs_add_value drop
                    end
                end
            end
        end
        n 4 > if sb "\nand " strbuf_append n 4 - strbuf_append_int " more cells" strbuf_append drop end
        sb
    end
end

#_fs_names_with [*, sb:ptr, mark:int | not:int] -> [*, sb:ptr | n:int]
# The names of the globals with the mark and without the other one, eight at most, and how
# many there are.
word _fs_names_with
    let sb mark without in
        0 "" 0 let n last lastn held in
            _fs_all @ for c in
                c mark _fs_marked? c without _fs_marked? not and if
                    # (a big one once)
                    64 strbuf_new c _fs_add_name let name in name strbuf_str let a k in
                        a k ", byte " index_of let j in j 0 >= if j k! end end
                        a k last lastn streq not if
                            n 8 < if sb n if ", " strbuf_append end "`" strbuf_append a k strbuf_append "`" strbuf_append drop end
                            n 1 + n! a last! k lastn!
                            held if held strbuf_free end name held!
                        else name strbuf_free end
                    end end
                end
            end
            n 8 > if sb " and " strbuf_append n 8 - strbuf_append_int " more" strbuf_append drop end
            held if held strbuf_free end
            sb n
        end
    end
end

#_fs_summary [*] -> [*]
# Which globals were compared, and what was left out.
word _fs_summary
    256 strbuf_new _FS_WRITTEN _FS_NOISE _fs_names_with let sb n in
        n if "  globals written and compared: " else "  no global was written that can be compared" end write_buf sb strbuf_str puts
    end
    256 strbuf_new _FS_NOISE 0 _fs_names_with let sb n in
        n if "  left out: " write_buf sb strbuf_str write_buf " (not the same after two runs of the first word)" puts end
    end
    256 strbuf_new _FS_MUCH 0 _fs_names_with let sb n in
        n if "  compared in part: " write_buf sb strbuf_str write_buf " (they lead to too much memory)" puts end
    end
end
