# file_lines.sl: the lines of a file of any size, also one larger than the
# memory.
#
#   "huge.log" fl_open                        # at once: nothing is read yet
#   let f err in                              # f 0 and an error: no such file, ...
#       err if "cannot open it" eputs 1 exit end
#       f f fl_len 1 - fl_line_of             # the last line's number: its block read
#       f over fl_start putu                  # where it starts
#       f 1000000 fl_true_start putu          # line 1000001: what is before it counted
#       f fl_close
#   end
#
# The file is mapped, so the kernel loads what is touched and drops it again
# when the memory is needed; what is kept of it is a sparse index, twelve
# bytes for a block of 256 KB, made as blocks are read: 5 MB for 100 GB.
#
# Line numbers.  To know a line's true number, all before it has to be read.
# So blocks read together form an island, and the blocks between two islands,
# which nobody has read, get numbers in advance, more than they can have lines
# (2^24 for a block).  A line's number is then in the right order and stays
# the same while lines are read on from it in either direction, but is the
# true one only where all before it was counted (fl_true).  When two islands
# meet, the numbers left over between them are of no line; fl_settle takes
# them out, and numbers after that place change.  Call it when no number is
# held (fl_unsettled? says whether there is anything to do).  Asked for one of
# those numbers before that, fl_need says how far away the line meant is: so
# many lines from the nearer island.
#
# Lines without end.  Where a stretch of 64 KB (counted from the file's start)
# has no newline at all, a line break is put at its end, one that is not in
# the file: no line is longer than 192 KB, and a file that is one line costs no
# more than another.  Such a break is before a UTF-8 character, not inside it.
# fl_true does not count them.
#
# A file that changes or is cut while it is open gives other bytes, never a
# fault, when map_guard.sl's handler is installed; fl_changed? tells it.  The
# index is of what was there when a block was read.

import stdlib.sl
import core/linux.sl
import dyn_arr.sl
import hma.sl
import fs.sl
import map_guard.sl
import lang/gvars.sl
import lang/short_circuit.sl
import lang/quot.sl

const FL_BLOCK 262144           # what is read and counted at once
const __FL_CELL 65536           # a stretch without a newline this long gets a break
const __FL_SUB 4096             # the newlines are counted up to each of these in a block
const __FL_NUMBERS 16777216     # the numbers a block not read gets
const __FL_NEAR 16              # this many blocks from an island: read up to it
const __FL_CACHE 64             # the blocks whose places are kept

struct FileLines
    field addr ptr              # the mapping and its length
    field len int
    field fd Fd
    field blocks int
    field cum ptr               # for each block: the breaks before it in its island (8 bytes),
    field soft ptr              # and how many of them are not in the file (4 bytes)
    field idxlen int
    field isl                   # the islands in order (a dyn_arr of FlIsland)
    field met int               # 1: islands met since the last fl_settle
    field cache ptr             # __FL_CACHE entries of __FL_ENTRY bytes
    field buf ptr               # a block, for counting without the mapping
    field sec int               # the file's change time, as opened
    field nsec int
    field drop int              # 1: what a long pass read is dropped from the system's cache
    field cut int               # 1: a read came upon the file's end too early
end

# Blocks b0 to b1 (not included), the line breaks before b0 and before b1,
# and how many of these are not in the file (from any start, in the first
# island from the file's).
struct FlIsland
    field b0 int
    field b1 int
    field v0 int
    field v1 int
    field s0 int
    field s1 int
end

# A cache entry: the block (plus 1; 0 none), the places of the breaks that are not in
# the file for its four cells (-1 none), then the breaks before each of its
# 64 parts and in all (4 bytes each).
const __FL_ENTRY 304

# Called about every 4 MB of a long pass with what is done and what there is
# at most: 1 to stop it.
global __fl_wait:ptr(done:int total:int -> stop:bool)

# The word (its address: &NAME, 0 for none) long passes call now and then,
# with the bytes done and the bytes there are at most: 1 stops them, and the
# word that ran gives what it has or -1.
[* | word:ptr(done:int total:int -> stop:bool)] -> [*]
word fl_on_wait __fl_wait! end

# Whether to stop, asked of fl_on_wait's word.
[*, done:int | total:int] -> [* | stop:bool]
word fl_wait
    __fl_wait@ 0 == if 2drop 0 ret end
    __fl_wait@ call
end

# The newlines in the bytes (16 at a time).
[*, addr:ptr:rsi | len:int:rcx] -> [* | n:int:rax]
:asm fl_newlines {
    xor eax, eax
    mov edx, 10
    movd xmm0, edx
    punpcklbw xmm0, xmm0
    punpcklwd xmm0, xmm0
    pshufd xmm0, xmm0, 0
.vec:
    cmp rcx, 16
    jb .tail
    movdqu xmm1, [rsi]
    pcmpeqb xmm1, xmm0
    pmovmskb edx, xmm1
    popcnt edx, edx
    add rax, rdx
    add rsi, 16
    sub rcx, 16
    jmp .vec
.tail:
    test rcx, rcx
    jz .done
    cmp byte [rsi], 10
    jne .next
    inc rax
.next:
    inc rsi
    dec rcx
    jmp .tail
.done:
}
;

# ---------------------------------------------------------------------------
#  Opening
# ---------------------------------------------------------------------------

[*, b0:int, b1:int, v0:int, v1:int, s0:int | s1:int] -> [* | isl:FlIsland]
word __fl_island
    FlIsland.size halloc
    let b0 b1 v0 v1 s0 s1 i:FlIsland in
        b0 i.b0! b1 i.b1! v0 i.v0! v1 i.v1! s0 i.s0! s1 i.s1! i
    end
end

# The file mapped, nothing of it read: its lines.  (The error is -EINVAL for a
# file that is not a plain one, or empty.)
[*, path:ptr | path_len:int] -> [*, own f:FileLines|0 | err:Err]
word fl_open
    # (a fifo is not opened: that would wait for a writer)
    2dup is_file? not if exists? if -22 else -2 end fail-ret end
    O_RDONLY O_CLOEXEC bor 0 open_file ?ret
    let fd in
        fd _fs_stat_buf syscall.fstat as Err dup if fd close ignore fail-ret end drop
        _fs_stat_buf 48 + @
        let n in
            n 0 <= if fd close ignore -22 fail-ret end
            0 n PROT_READ MAP_PRIVATE fd 0 mmap checked
            dup if fd close ignore fail-ret end drop
            let at in
                n FL_BLOCK 1 - + FL_BLOCK / dup 1 + 12 *
                let nb idx in
                    0 idx PROT_READ PROT_WRITE bor MAP_PRIVATE MAP_ANONYMOUS bor -1 0 mmap checked
                    dup if at n munmap ignore fd close ignore fail-ret end drop
                    FileLines.size halloc
                    let ix f:FileLines in
                        at f.addr! n f.len! fd f.fd! nb f.blocks!
                        ix f.cum! ix nb 1 + 8 * + f.soft! idx f.idxlen!
                        0 f.met! 0 f.cut!
                        4 da_new
                            0 0 0 0 0 0 __fl_island da_push
                            nb nb nb __FL_NUMBERS * dup 0 0 __fl_island da_push
                        f.isl!
                        __FL_CACHE __FL_ENTRY * dup halloc dup f.cache! swap memzero
                        0 f.buf!
                        _fs_stat_buf 88 + @ f.sec! _fs_stat_buf 96 + @ f.nsec!
                        n __fl_ram 2 / > f.drop!
                        at n map_watch drop
                        f 0
                    end
                end
            end
        end
    end
end

# The machine's memory in bytes.
[*] -> [* | n:int]
word __fl_ram
    112 alloc
    let si in
        si 112 memzero
        si syscall.sysinfo drop
        si 32 + @ si 104 + u32@ 1 max *
        si 112 free
    end
end

# Unmapped, closed and freed.
[* | own f:FileLines] -> [*]
word fl_close
    let f:FileLines in
        f.addr@ map_unwatch
        f.addr@ f.len@ munmap drop
        f.fd@ close ignore
        f.cum@ f.idxlen@ munmap drop
        f.isl@ da_len for i in f.isl@ i da_get hfree end
        f.isl@ da_free
        f.cache@ hfree
        f.buf@ if f.buf@ hfree end
        f hfree
    end
end

# Where the file's bytes are.
[* | f:FileLines] -> [* | addr:ptr]
word fl_addr FileLines.addr@ end

[* | f:FileLines] -> [* | len:int]
word fl_len FileLines.len@ end

# The descriptor (for fstat, lseek; it stays the file's).
[* | f:FileLines] -> [* | fd:Fd]
word fl_fd FileLines.fd@ end

# 0 when the file is as it was opened, 1 when it was changed, 2 when it is
# shorter now, so that a part of the text is gone.
[* | f:FileLines] -> [* | how:int]
word fl_changed?
    let f:FileLines in
        f.cut@ f.addr@ map_cut? or if 2 ret end
        f.fd@ _fs_stat_buf syscall.fstat 0 < if 1 ret end
        _fs_stat_buf 48 + @ f.len@ < if 1 f.cut! 2 ret end
        _fs_stat_buf 88 + @ f.sec@ != _fs_stat_buf 96 + @ f.nsec@ != or
        _fs_stat_buf 48 + @ f.len@ != or
    end
end

# The bytes, which a long pass has read, taken out of this process's memory
# (reading them again maps them again), and out of the system's cache too when the
# file is larger than half of the machine's memory.
[*, f:FileLines, pos:int | len:int] -> [*]
word fl_let_go
    let f:FileLines pos n in
        pos 4095 + -4096 band pos n + -4096 band
        let a z in
            z a <= if ret end
            f.addr@ a + z a - 4 syscall.madvise drop
            f.drop@ if f.fd@ a z a - 4 syscall.fadvise64 drop end
        end
    end
end

# ---------------------------------------------------------------------------
#  Counting a block
# ---------------------------------------------------------------------------

# Where a cell without a newline (its bytes at a) gets its break: after the
# byte whose place in the cell this gives, the last one that ends a UTF-8 character.
[* | a:ptr] -> [* | at:int]
word __fl_break_at
    let a in
        1
        while dup 3 <= do
            let k in
                a __FL_CELL + k - u8@
                let c in
                    # (the first byte of a character with more bytes than are left)
                    c 192 >= if
                        c 240 >= if 4 elif c 224 >= if 3 else 2 end
                        k > if __FL_CELL k - 1 - else __FL_CELL 1 - end ret
                    end
                    c 128 < if __FL_CELL 1 - ret end
                end
                k 1 +
            end
        end
        drop __FL_CELL 1 -
    end
end

# The breaks of block b, whose bytes are at a: all, and those not in the file.
[*, f:FileLines, b:int | a:ptr] -> [*, all_:int | soft:int]
word __fl_count
    let f:FileLines b a in
        f.len@ b FL_BLOCK * - 0 0
        let left all_ sf in
            4 for c in
                left 0 <= if break end
                a c __FL_CELL * + left __FL_CELL min fl_newlines
                let n in
                    # (not at the end of the file)
                    n 0 == left __FL_CELL > and if 1 sf+! 1 all_+! end
                    n all_+!
                end
                __FL_CELL neg left+!
            end
            all_ sf
        end
    end
end

# Block b's entry in the cache, made when it is not there.
[*, f:FileLines | b:int] -> [* | entry:ptr]
word __fl_entry
    let f:FileLines b in
        f.cache@ b __FL_CACHE 1 - band __FL_ENTRY * +
        let e in
            e @ b 1 + == if e ret end
            e b 1 + !
            f.addr@ b FL_BLOCK * + f.len@ b FL_BLOCK * -
            let a left in
                0
                let at in
                    64 for i in
                        e 40 + i 4 * + at u32!
                        i __FL_SUB *
                        let o in
                            o left < if a o + left o - __FL_SUB min fl_newlines at+! end
                            # (a cell's end: its break when it has no newline)
                            i 15 band 15 == if
                                i 4 /
                                let c in
                                    e 8 + c 4 / 8 * +
                                    at e 40 + i 15 - 4 * + u32@ == left o __FL_SUB + > and if
                                        a o + 15 __FL_SUB * - __fl_break_at o + 15 __FL_SUB * - 1 at+!
                                    else -1 end
                                    !
                                end
                            end
                        end
                    end
                    e 296 + at u32!
                end
            end
            e
        end
    end
end

# The breaks of block b before the place o in it.
[*, e:ptr, a:ptr | o:int] -> [* | n:int]
word __fl_before
    let e a o in
        o __FL_SUB /
        let i in
            i 64 >= if e 296 + u32@ ret end
            e 40 + i 4 * + u32@
            a i __FL_SUB * + o i __FL_SUB * - fl_newlines +
            # (a break not in the file, in this part and before o)
            e 8 + i 16 / 8 * + @
            let q in q i __FL_SUB * >= q o < and if 1 + end end
        end
    end
end

# ---------------------------------------------------------------------------
#  Islands
# ---------------------------------------------------------------------------

[*, f:FileLines | i:int] -> [* | isl:FlIsland]
word __fl_isl swap FileLines.isl@ swap da_get as FlIsland end

# The last island that starts at block b or before it.
[*, f:FileLines | b:int] -> [* | i:int]
word __fl_isl_at
    let f:FileLines b in
        0 f.isl@ da_len 1 -
        let lo hi in
            while lo hi < do
                lo hi + 1 + 2 /
                f over __fl_isl FlIsland.b0@ b <= if lo! else 1 - hi! end
            end
            lo
        end
    end
end

[*, f:FileLines, b:int | n:int] -> [*]
word __fl_cum! let f b n in f FileLines.cum@ b 8 * + n ! end end

[*, f:FileLines | b:int] -> [* | n:int]
word __fl_cum 8 * swap FileLines.cum@ + @ end

[*, f:FileLines, b:int | n:int] -> [*]
word __fl_sof! let f b n in f FileLines.soft@ b 4 * + n u32! end end

[*, f:FileLines | b:int] -> [* | n:int]
word __fl_sof 4 * swap FileLines.soft@ + i32@ end

# Whether island i ends where the next one starts.
[*, f:FileLines | i:int] -> [* | bool]
word __fl_meets?
    let f:FileLines i in
        i 1 + f.isl@ da_len >= if 0 ret end
        f i __fl_isl FlIsland.b1@ f i 1 + __fl_isl FlIsland.b0@ ==
    end
end

# Island i one block longer: the block after it, whose bytes are at a.
[*, f:FileLines, i:int | a:ptr] -> [*]
word __fl_down
    let f:FileLines i a in
        f i __fl_isl
        let s:FlIsland in
            f s.b1@ a __fl_count
            let n sf in
                s.b1@ s.b0@ == if f s.b1@ 0 __fl_cum! f s.b1@ 0 __fl_sof! else
                    f s.b1@ f s.b0@ __fl_cum s.v1@ + s.v0@ - __fl_cum!
                    f s.b1@ f s.b0@ __fl_sof s.s1@ + s.s0@ - __fl_sof!
                end
                n s.v1+! sf s.s1+! 1 s.b1+!
            end
        end
        f i __fl_meets? if 1 f.met! end
    end
end

# Island i one block longer at its start.
[*, f:FileLines | i:int] -> [*]
word __fl_up
    let f:FileLines i in
        f i __fl_isl
        let s:FlIsland in
            s.b0@ 1 -
            let b in
                f b f.addr@ b FL_BLOCK * + __fl_count
                let n sf in
                    s.b1@ s.b0@ == if f b 0 __fl_cum! f b 0 __fl_sof! else
                        f b f s.b0@ __fl_cum n - __fl_cum!
                        f b f s.b0@ __fl_sof sf - __fl_sof!
                    end
                    n neg s.v0+! sf neg s.s0+! b s.b0!
                end
            end
        end
        i 0 > if f i 1 - __fl_meets? if 1 f.met! end end
    end
end

# The island block b is in, the block read when it is in none: with the
# blocks up to an island close to it, else as one of its own.
[*, f:FileLines | b:int] -> [* | i:int]
word __fl_ensure
    let f:FileLines b in
        f b __fl_isl_at
        let i in
            f i __fl_isl f i 1 + __fl_isl
            let s:FlIsland t:FlIsland in
                b s.b1@ < if i ret end
                b s.b1@ - __FL_NEAR < if
                    while s.b1@ b <= do f i f.addr@ s.b1@ FL_BLOCK * + __fl_down end
                    i ret
                end
                t.b0@ b - __FL_NEAR <= if
                    while t.b0@ b > do f i 1 + __fl_up end
                    i 1 + ret
                end
                b s.b1@ - __FL_NUMBERS * s.v1@ +
                let v in
                    f f.isl@ i 1 + b b v v 0 0 __fl_island da_insert FileLines.isl!
                    f i 1 + f.addr@ b FL_BLOCK * + __fl_down
                end
                i 1 +
            end
        end
    end
end

# The breaks (their number in all) before block b of island i.
[*, f:FileLines, b:int | isl:FlIsland] -> [* | v:int]
word __fl_vblock
    let f b s:FlIsland in f b __fl_cum f s.b0@ __fl_cum - s.v0@ + end
end

# ---------------------------------------------------------------------------
#  Lines and places
# ---------------------------------------------------------------------------

# The number of the line the byte at pos is on (pos the length: the last
# line's): the line breaks before it.  See the top about what it counts.
[*, f:FileLines | pos:int] -> [* | line:int]
word fl_line_of
    let f:FileLines pos in
        pos 0 <= if 0 ret end
        pos f.len@ >= if f f.isl@ da_len 1 - __fl_isl FlIsland.v1@ ret end
        pos FL_BLOCK /
        let b in
            f b __fl_ensure
            let i in
                f b f i __fl_isl __fl_vblock
                f b __fl_entry f.addr@ b FL_BLOCK * + pos b FL_BLOCK * - __fl_before +
            end
        end
    end
end

# The number of the last line.
[* | f:FileLines] -> [* | line:int]
word fl_last_line let f:FileLines in f f.isl@ da_len 1 - __fl_isl FlIsland.v1@ end end

# The first island whose blocks have breaks up to number v or more.
[*, f:FileLines | v:int] -> [* | i:int]
word __fl_isl_v
    let f:FileLines v in
        0 f.isl@ da_len 1 -
        let lo hi in
            while lo hi < do
                lo hi + 2 /
                f over __fl_isl FlIsland.v1@ v >= if hi! else 1 + lo! end
            end
            lo
        end
    end
end

# Makes sure that the line with this number has been read, from the island
# nearer to it.  What it gives is to be added to the number: 0, but for one
# between islands that met (see the top).
[*, f:FileLines | line:int] -> [* | skip:int]
word fl_need
    let f:FileLines v0 in
        v0 0
        let v n in
            begin
                v 0 <= if 0 v0 - ret end
                v f fl_last_line min v!
                f v __fl_isl_v
                let i in
                    f i __fl_isl
                    let t:FlIsland in
                        v t.v0@ > if v v0 - ret end
                        # (i > 0: the first island starts at 0)
                        f i 1 - __fl_isl
                        let s:FlIsland in
                            v s.v1@ - t.v0@ v -
                            let down up in
                                s.b1@ t.b0@ == if
                                    # (they met: as many lines from the nearer one)
                                    down up <= if t.v0@ down + v! else s.v1@ up - v! end
                                else
                                    down up <= if f i 1 - f.addr@ s.b1@ FL_BLOCK * + __fl_down else f i __fl_up end
                                    1 n+!
                                    n 15 band 0 == and-if n FL_BLOCK * f.len@ fl_wait end if
                                        # (stopped: the last line known on that side)
                                        down up <= if s.v1@ else t.v0@ 1 + end v0 - ret
                                    end
                                end
                            end
                        end
                    end
                end
            again
        end
    end
end

# The place after break number v (0 < v), which is in island s.
[*, f:FileLines, s:FlIsland | v:int] -> [* | pos:int]
word __fl_after
    let f:FileLines s:FlIsland v in
        # (the last block with fewer breaks before it)
        s.b0@ s.b1@ 1 -
        let lo hi in
            while lo hi < do
                lo hi + 1 + 2 /
                f over s __fl_vblock v < if lo! else 1 - hi! end
            end
            f lo __fl_entry v f lo s __fl_vblock - f lo rot __fl_nth
        end
    end
end

# The place after the k-th break (from 1) of block b, whose entry is e; the
# block's end when it has fewer (the file changed).
[*, e:ptr, f:FileLines, b:int | k:int] -> [* | pos:int]
word __fl_nth
    let e f:FileLines b k in
        0 63
        let lo hi in
            while lo hi < do
                lo hi + 1 + 2 /
                e 40 + over 4 * + u32@ k < if lo! else 1 - hi! end
            end
            k e 40 + lo 4 * + u32@ -
            lo __FL_SUB * f.addr@ b FL_BLOCK * + f.len@ b FL_BLOCK * - FL_BLOCK min
            e 8 + lo 16 / 8 * + @
            let left o a n q in
                # (a cell with a break of its own has no other)
                q 0 >= if b FL_BLOCK * q + 1 + ret end
                while o n < do
                    a o + n o - 10 index_of_byte
                    dup 0 < if drop n o! else
                        o + 1 + o!
                        -1 left+!
                        left 0 <= if b FL_BLOCK * o + ret end
                    end
                end
                b FL_BLOCK * n +
            end
        end
    end
end

# Where the line with this number starts (fl_need asked first, and what it
# gave added to the number); the end of the file for one past the last.
[*, f:FileLines | line:int] -> [* | pos:int]
word fl_start
    let f:FileLines v in
        v 0 <= if 0 ret end
        f v __fl_isl_v
        let i in
            i f.isl@ da_len >= v f fl_last_line > or if f.len@ ret end
            f i __fl_isl
            let s:FlIsland in
                # (not read: fl_need was not asked)
                v s.v0@ <= if s.b0@ FL_BLOCK * f.len@ min ret end
                f s v __fl_after
            end
        end
    end
end

# ---------------------------------------------------------------------------
#  True numbers
# ---------------------------------------------------------------------------

# The breaks not in the file before pos in its block.
[*, e:ptr | o:int] -> [* | n:int]
word __fl_soft_before
    let e o in 0 4 for i in e 8 + i 8 * + @ let q in q 0 >= q o < and if 1 + end end end end
end

# The number of newlines before pos, or -1 when not everything before it was
# read yet.
[*, f:FileLines | pos:int] -> [* | line:int]
word fl_true
    let f:FileLines pos in
        pos FL_BLOCK / pos f.len@ >= if drop f.blocks@ end
        0 0
        let b i before in
            begin
                f i __fl_isl
                let s:FlIsland in
                    b s.b1@ < pos f.len@ >= s.b1@ b == and or if
                        s.b0@ s.b1@ == if before ret end
                        b s.b1@ == if before s.v1@ s.v0@ - + s.s1@ s.s0@ - - ret end
                        f b __fl_entry pos b FL_BLOCK * -
                        let e o in
                            before
                            f b __fl_cum f s.b0@ __fl_cum - +
                            f b __fl_sof f s.b0@ __fl_sof - -
                            e f.addr@ b FL_BLOCK * + o __fl_before +
                            e o __fl_soft_before -
                        end
                        ret
                    end
                    s.v1@ s.v0@ - s.s1@ s.s0@ - - before+!
                end
                f i __fl_meets? not if -1 ret end
                1 i+!
            again
        end
    end
end

# The bytes from the start on that are counted (all: the length).
[* | f:FileLines] -> [* | n:int]
word fl_counted
    let f:FileLines in
        0 while f over __fl_meets? do 1 + end
        f swap __fl_isl FlIsland.b1@ FL_BLOCK * f.len@ min
    end
end

# The block's bytes read into the buffer; what the file no longer has as
# zeros.
[*, f:FileLines | b:int] -> [* | addr:ptr]
word __fl_read
    let f:FileLines b in
        f.buf@ 0 == if FL_BLOCK halloc f.buf! end
        b FL_BLOCK * FL_BLOCK f.len@ b FL_BLOCK * - min 0
        let at n got_ in
            while got_ n < do
                f.fd@ f.buf@ got_ + n got_ - at got_ + syscall.pread64
                dup 0 <= if
                    drop 1 f.cut! f.buf@ got_ + n got_ - memzero n got_!
                else got_+! end
            end
            # (not to push out what other programs use, for a file of half the memory)
            f.drop@ b 63 band 63 == and if f.fd@ at FL_BLOCK 63 * - FL_BLOCK 64 * 4 syscall.fadvise64 drop end
        end
        f.buf@
    end
end

# The newlines of the next blocks not read counted, bytes at least (from
# the first one after the start): whether there is more to count.
[*, f:FileLines | bytes:int] -> [* | more:bool]
word fl_count
    let f:FileLines bytes in
        0
        let i in
            begin
                while f i __fl_meets? do 1 i+! end
                f i __fl_isl
                let s:FlIsland in
                    s.b1@ f.blocks@ >= if 0 ret end
                    bytes 0 <= if 1 ret end
                    f i f s.b1@ __fl_read __fl_down
                    FL_BLOCK neg bytes+!
                end
            again
        end
    end
end

# Where line number n (true, from 0) starts, what is before it counted when
# it was not: -1 when there are not so many lines, -2 when fl_on_wait's word
# stopped it.
[*, f:FileLines | n:int] -> [* | pos:int]
word fl_true_start
    let f:FileLines n in
        n 0 <= if 0 ret end
        0 0 0
        let i before k in
            begin
                f i __fl_isl
                let s:FlIsland in
                    s.v1@ s.v0@ - s.s1@ s.s0@ - -
                    let r in
                        n before r + <= if f s n before - __fl_true_after ret end
                        f i __fl_meets? if r before+! 1 i+! continue end
                    end
                    s.b1@ f.blocks@ >= if -1 ret end
                    f i f s.b1@ __fl_read __fl_down
                    1 k+!
                    k 15 band 0 == and-if s.b1@ FL_BLOCK * f.len@ fl_wait end if -2 ret end
                end
            again
        end
    end
end

# The place after newline number k (from 1) of the island.
[*, f:FileLines, s:FlIsland | k:int] -> [* | pos:int]
word __fl_true_after
    let f:FileLines s:FlIsland k in
        s.b0@ s.b1@ 1 -
        let lo hi in
            while lo hi < do
                lo hi + 1 + 2 /
                f over __fl_cum f s.b0@ __fl_cum - f 2 pick __fl_sof f s.b0@ __fl_sof - - k < if lo! else 1 - hi! end
            end
            k f lo __fl_cum f s.b0@ __fl_cum - f lo __fl_sof f s.b0@ __fl_sof - - -
            f.addr@ lo FL_BLOCK * + f.len@ lo FL_BLOCK * - FL_BLOCK min 0
            let left a n o in
                while o n < do
                    a o + n o - 10 index_of_byte
                    dup 0 < if drop n o! else
                        o + 1 + o!
                        -1 left+!
                        left 0 <= if lo FL_BLOCK * o + ret end
                    end
                end
                lo FL_BLOCK * n +
            end
        end
    end
end

# ---------------------------------------------------------------------------
#  Settling
# ---------------------------------------------------------------------------

# Whether fl_settle would change numbers.
[* | f:FileLines] -> [* | bool]
word fl_unsettled? FileLines.met@ end

# What the index has for the blocks from b0 to b1 changed by dv and ds.
[*, f:FileLines, b0:int, b1:int, dv:int | ds:int] -> [*]
word __fl_shift
    let f:FileLines b0 b1 dv ds in
        b1 b0 - for i in
            b0 i +
            let b in
                f b f b __fl_cum dv + __fl_cum!
                f b f b __fl_sof ds + __fl_sof!
            end
        end
    end
end

# Islands that met made one: the numbers of the lines after the first such
# place change.  Whether there was one.
[* | f:FileLines] -> [* | changed:bool]
word fl_settle
    let f:FileLines in
        f.met@ not if 0 ret end
        0 f.met!
        0 0
        let i less in
            while i f.isl@ da_len < do
                f i __fl_isl
                let t:FlIsland in
                    less neg t.v0+! less neg t.v1+!
                    i 0 > and-if f i 1 - __fl_meets? end if
                        f i 1 - __fl_isl
                        let s:FlIsland in
                            # (the numbers of no line between them)
                            t.v0@ s.v1@ - let d in d less+! d neg t.v0+! d neg t.v1+! end
                            t.b1@ t.b0@ > s.b1@ s.b0@ > and if
                                # (what the first would have for the block after it)
                                f s.b0@ __fl_cum s.v1@ + s.v0@ - f t.b0@ __fl_cum -
                                f s.b0@ __fl_sof s.s1@ + s.s0@ - f t.b0@ __fl_sof -
                                let dv ds in
                                    t.b1@ t.b0@ - s.b1@ s.b0@ - < if f t.b0@ t.b1@ dv ds __fl_shift
                                    else f s.b0@ s.b1@ dv neg ds neg __fl_shift end
                                end
                            end
                            t.b1@ s.b1! t.v1@ s.v1!
                            t.s1@ t.s0@ - s.s1+!
                        end
                        t hfree
                        f f.isl@ i da_remove drop FileLines.isl!
                    else 1 i+! end
                end
            end
        end
        1
    end
end
