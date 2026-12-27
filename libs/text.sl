# text - a text buffer for an editor: a piece table with lines, marks,
# an undo tree and a stream of its changes
#
#   "notes.txt" tb_open drop                 # tb (and 0 or a negative errno)
#   dup 0 "# " tb_insert                     # at the start
#   dup tb_line_count puti                   # lines
#   dup 3 tb_line 2dup puts str_free         # line 3 (from 0), without "\n"
#   dup 10 1 tb_mark_new                     # a mark at 10 that edits move
#   over tb_undo drop  over tb_redo drop     # back and forth
#   over tb_save drop                        # to the file, atomically
#   tb_free
#
# Positions are byte offsets, from 0 to tb_len; lines count from 0, each
# ended by "\n" but the last.  The text is pieces of two strings that
# never change: the original (the file as read) and an append buffer that
# every insertion adds to, so an edit costs O(pieces) and keeps no copy
# of the text.  Each piece knows its newlines, and where each line starts
# is kept as far as it was asked for (an edit forgets the lines after it):
# line -> position is O(1) and position -> line O(log lines) once known.
# Words that give text give a new string: free it with str_free.
#
# A mark is a position that moves with the text around it.  Its gravity
# decides an insertion right at it: 0 (left) stays before the new text, 1
# (right) moves after it.  A mark inside deleted text goes to where the
# deletion was.
#
# Undo: each change is a node of a tree whose root is the text as opened.
# tb_undo goes to the parent and tb_redo to the child last visited, so
# changes undone and then replaced by others are kept on another branch
# (tb_redo_branch picks another child).  Changes between tb_group_begin
# and tb_group_end make one node: one undo for a command's changes.
#
# Listeners (tb_listen) are called after every change to the text, also
# those undo and redo make, with [*, pos, deleted_len, ins_addr | ins_len]:
# what an LSP client or a compiler needs to follow the text.
#
# Buffer layout (176 bytes):
#   [tb +  0] the original text      [tb +  8] its length
#   [tb + 16] the append buffer (a strbuf)
#   [tb + 24] the pieces (a dyn_arr of piece records)
#   [tb + 32] the length             [tb + 40] the newlines
#   [tb + 48] the marks (a dyn_arr)  [tb + 56] the undo node it is at
#   [tb + 64] the undo tree's root   [tb + 72] the open group's node, or 0
#   [tb + 80] the listeners (a dyn_arr of quotations)
#   [tb + 88] the path (a string), 0 for none   [tb + 96] its length
#   [tb + 104] the file's mtime (ns) when read or saved   [tb + 112] its size
#   [tb + 120] the undo node saved last (0: the root, when opened)
#   [tb + 128] where the lines start, as far as known (a dyn_arr; 0 none)
#   [tb + 136] 1 when the file's lines end in CR LF (tb_save writes them so)
#   [tb + 144] the length of the original text when it is a mapping of the
#              file (a large file is mapped, not read), else 0
#   [tb + 152] 1 when the piece index is current (any change to the pieces
#              clears it; a lookup rebuilds it)
#   [tb + 160] the index: where each piece starts (a dyn_arr; 0 none yet)
#   [tb + 168] the index: the newlines before each piece (a dyn_arr)
# Piece (32 bytes): [+0] 0 the original, 1 the append buffer, [+8] start,
#   [+16] length, [+24] its newlines.
# Mark (16 bytes): [+0] position, [+8] gravity.
# Undo node (48 bytes): [+0] parent, [+8] children (a dyn_arr), [+16] the
#   edits (a dyn_arr), [+24] the child redo goes to, [+32] its number
#   (the changes' order, in every buffer: later changes larger), [+40]
#   when it was made (seconds since 1970).
# Edit (40 bytes): [+0] position, [+8] deleted text, [+16] its length,
#   [+24] inserted text, [+32] its length (both owned).

import stdlib.sl
import str.sl
import strbuf.sl
import dyn_arr.sl
import hma.sl
import fs.sl
import quot.sl
import regex.sl
import gvars.sl
import time.sl

# ---------------------------------------------------------------------------
#  Pieces
# ---------------------------------------------------------------------------

#__tb_piece [*, src, start, len | nl] -> [* | piece]
word __tb_piece
    32 halloc
    let s st n nl p in
        p s ! p 8 + st ! p 16 + n ! p 24 + nl !
        p
    end
end

#__tb_ptext [*, tb | piece] -> [*, addr | len]
# The piece's text.
word __tb_ptext
    let tb p in
        p @ if tb 16 + @ strbuf_data else tb @ end
        p 8 + @ + p 16 + @
    end
end

#__tb_npieces [* | tb] -> [* | n]
word __tb_npieces 24 + @ da_len end

#__tb_pget [*, tb | i] -> [* | piece]
word __tb_pget swap 24 + @ swap da_get end

#__tb_nl [*, addr | len] -> [* | n]
# The newlines in the bytes (16 at a time).
:asm __tb_nl [*, addr:rsi | len:rcx] -> [* | n:rax] {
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

#__tb_index [* | tb] -> [*]
# Makes the piece index current: where each piece starts and the newlines
# before it, for the lookups by position and line (binary searches).
word __tb_index
    let tb in
        tb 152 + @ if ret end
        tb 160 + @ 0 == if
            tb 160 + 64 da_new !
            tb 168 + 64 da_new !
        end
        tb 160 + @ da_clear drop
        tb 168 + @ da_clear drop
        0 0
        with at nl in
            tb __tb_npieces upto
                tb swap __tb_pget
                let p in
                    tb 160 + @ at @ da_push tb 160 + swap !
                    tb 168 + @ nl @ da_push tb 168 + swap !
                    at at @ p 16 + @ + !
                    nl nl @ p 24 + @ + !
                end
            end
        end
        tb 152 + 1 !
    end
end

#__tb_piece_at [*, tb | pos] -> [*, i | at]
# The piece pos is in (the last one starting at or before pos), and where
# it starts.  pos must be inside the text.
word __tb_piece_at
    let tb pos in
        tb __tb_index
        0 tb __tb_npieces 1 -
        with lo hi in
            while lo @ hi @ < do
                lo @ hi @ + 1 + 2 /
                dup tb 160 + @ swap da_get pos <= if lo swap ! else 1 - hi swap ! end
            end
            lo @ dup tb 160 + @ swap da_get
        end
    end
end

#__tb_shift [*, arr, from | dx] -> [*]
# Adds dx to the elements of the dyn_arr from index `from` on.
:asm __tb_shift [*, arr:rsi, from:rcx | dx:rdx] -> [*] {
    mov rdi, [rsi + 16]
    mov rax, [rsi]
    sub rax, rcx
    jbe .done
    lea rdi, [rdi + rcx * 8]
.loop:
    add [rdi], rdx
    add rdi, 8
    dec rax
    jnz .loop
.done:
}
;

#__tb_ix_add [*, tb, i, at | nl] -> [*]
# A piece entering the index at i (the index kept current): starts at `at`,
# with nl newlines before it.
word __tb_ix_add
    let tb i at nl in
        tb 152 + @ 0 == if ret end
        tb 160 + @ i at da_insert tb 160 + swap !
        tb 168 + @ i nl da_insert tb 168 + swap !
    end
end

#__tb_ix_shift [*, tb, from, dn | dl] -> [*]
# The pieces from index `from` on moved dn bytes and dl newlines (the index
# kept current).
word __tb_ix_shift
    let tb from dn dl in
        tb 152 + @ 0 == if ret end
        tb 160 + @ from dn __tb_shift
        tb 168 + @ from dl __tb_shift
    end
end

#__tb_split [*, tb | pos] -> [* | i]
# The index of the piece starting at pos, splitting the piece pos is in
# (the number of pieces for the end of the text).
word __tb_split
    let tb pos in
        pos tb tb_len >= if tb __tb_npieces ret end
        tb pos __tb_piece_at
        let i at in
            at pos == if i ret end
            tb i __tb_pget
            let p in
                # split p at pos - at
                pos at -
                let k in
                    tb p __tb_ptext drop k __tb_nl
                    let lnl in
                        p @ p 8 + @ k + p 16 + @ k - p 24 + @ lnl - __tb_piece
                        p 16 + k !
                        p 24 + lnl !
                        tb 24 + @ i 1 + rot da_insert tb 24 + swap !
                        tb i 1 + pos tb 168 + @ i da_get lnl + __tb_ix_add
                    end
                end
            end
            i 1 +
        end
    end
end

# ---------------------------------------------------------------------------
#  Making and freeing
# ---------------------------------------------------------------------------

#__tb_node [* | parent] -> [* | node]
word __tb_node
    48 halloc
    let parent n in
        n parent !
        n 8 + 4 da_new !
        n 16 + 4 da_new !
        n 24 + 0 !
        n 32 + 0 !
        n 40 + realtime drop !
        parent if
            parent 8 + dup @ n da_push !
            parent 24 + n !
        end
        n
    end
end

#__tb_from [*, addr | len] -> [* | tb]
# A buffer whose original text is the string (the buffer owns it).
word __tb_from
    176 halloc
    let a n tb in
        176 for tb 176 r@ - + 0 u8! end
        tb a !
        tb 8 + n !
        tb 16 + 64 strbuf_new !
        tb 24 + 8 da_new !
        a n __tb_nl
        let nl in
            n 0 > if
                tb 24 + dup @ 0 0 n nl __tb_piece da_push !
            end
            tb 40 + nl !
        end
        tb 32 + n !
        tb 48 + 4 da_new !
        0 __tb_node
        tb 56 + over ! tb 64 + over ! tb 120 + swap !
        tb 80 + 2 da_new !
        tb
    end
end

#tb_new [*] -> [* | tb]
# An empty buffer with no file.
word tb_new "" str_copy __tb_from end

#tb_from [*, addr | len] -> [* | tb]
# A buffer holding a copy of the string, with no file.
word tb_from str_copy __tb_from end

#__tb_stat [* | tb] -> [*]
# Notes the file's mtime and size.
word __tb_stat
    let tb in
        tb 88 + @ tb 96 + @ file_mtime_ns tb 104 + swap !
        tb 88 + @ tb 96 + @ file_size tb 112 + swap !
    end
end

#__tb_crlfs [*, a:ptr | n:int] -> [* | count:int]
# How many of the text's lines end with CR LF.
word __tb_crlfs
    let a n in
        0 n upto
            dup a + u8@ 10 == if dup 0 > if a over + 1 - u8@ 13 == else 0 end if swap 1 + swap end end drop
        end
    end
end

#__tb_crlf [*, addr | len] -> [*, addr, len | crlf]
# A file's text with every line ending in CR LF made one with LF (the old
# string freed), crlf 1; else as it is.
word __tb_crlf
    let a n in
        a n 10 count_byte
        let nl in
            nl 0 == if a n 0 ret end
            # (every LF after a CR)
            a n __tb_crlfs
            nl != if a n 0 ret end
            n nl - strbuf_new
            n upto
                let i in
                    a i + u8@ 13 == i 1 + n < and if a i + 1 + u8@ 10 == else 0 end
                    not if a i + u8@ strbuf_append_char end
                end
            end
            strbuf_detach a n str_free 1
        end
    end
end

#tb_crlf? [* | tb] -> [* | flag]
# Whether the file's lines end in CR LF (read so; tb_save writes them so).
word tb_crlf? 136 + @ end

#tb_set_crlf [*, tb | flag] -> [*]
# Whether tb_save ends the lines with CR LF.
word tb_set_crlf swap 136 + swap ! end

const __TB_MAP_MIN 4194304     # files this large are mapped, not read

#__tb_map [*, path_addr | path_len] -> [*, addr | len]
# A large file mapped read-only (private), or 0 0 when it is small, not a
# plain file, or cannot be mapped.
word __tb_map
    let p pn in
        p pn file_size
        dup __TB_MAP_MIN < if drop 0 0 ret end
        p pn O_RDONLY O_CLOEXEC bor 0 open_file
        dup 0 < if 2drop 0 0 ret end
        let size fd in
            0 size PROT_READ MAP_PRIVATE fd 0 syscall.mmap
            fd syscall.close drop
            dup 0 < if drop 0 0 ret end
            size
        end
    end
end

#__tb_crlf_text? [*, addr | len] -> [* | flag]
# Whether every line of the text ends in CR LF (what __tb_crlf converts).
word __tb_crlf_text?
    let a n in
        # (the first line ending says: none of the usual files is CR LF)
        a n 10 index_of_byte
        dup 1 < if drop 0 ret end
        a over + 1 - u8@ 13 != if drop 0 ret end
        drop
        a n __tb_nl
        let nl in
            a n __tb_crlfs
            nl ==
        end
    end
end

#tb_open [*, path_addr | path_len] -> [*, tb | res]
# A buffer of the file (an empty one when there is no file: res -2, and
# saving creates it), and 0 or a negative errno.  A file whose every line
# ends in CR LF is read without the CRs (tb_crlf?).  A large file whose
# lines do not end in CR LF is mapped, not read: opening costs no copy of
# it and the text is paged in as it is used.
word tb_open
    let p pn in
        p pn __tb_map
        with ma mn in
            ma @ mn @ __tb_crlf_text? ma @ and if
                ma @ mn @ syscall.munmap drop
                0 ma swap !
            end
            ma @ if
                ma @ mn @ __tb_from dup 144 + mn @ ! 0
            else
                p pn file_read
                let a n ok in
                    ok if a n __tb_crlf >r __tb_from dup r> tb_set_crlf 0 else
                        a if a n str_free end
                        tb_new n
                    end
                end
            end
        end
        over 88 + p pn str_copy >r ! r> 2 pick 96 + swap !
        over __tb_stat
    end
end

#__tb_free_edits [* | node] -> [*]
word __tb_free_edits
    16 + @
    let es in
        es da_len upto
            es swap da_get
            let e in
                e 8 + @ e 16 + @ str_free
                e 24 + @ e 32 + @ str_free
                e hfree
            end
        end
        es da_free
    end
end

#__tb_free_tree [* | node] -> [*]
# Frees the tree (not recursively: a long chain of changes is as deep as
# it is long).
word __tb_free_tree
    16 da_new swap da_push
    with todo in
        while todo @ da_len 0 > do
            todo @ todo @ da_len 1 - da_get
            todo @ todo @ da_len 1 - da_truncate drop
            let n in
                n 8 + @
                let cs in
                    cs da_len upto todo @ cs 2 pick da_get da_push todo swap ! drop end
                    cs da_free
                end
                n __tb_free_edits
                n hfree
            end
        end
        todo @ da_free
    end
end

#tb_free [* | tb] -> [*]
# Frees the buffer, its undo tree, its listeners (with qfree) and its
# marks.
word tb_free
    let tb in
        tb 24 + @ dup da_len upto over swap da_get hfree end da_free
        tb 48 + @ dup da_len upto over swap da_get hfree end da_free
        tb 80 + @ dup da_len upto over swap da_get qfree end da_free
        tb 160 + @ if tb 160 + @ da_free tb 168 + @ da_free end
        tb 64 + @ __tb_free_tree
        tb 144 + @ if tb @ tb 144 + @ syscall.munmap drop else tb @ tb 8 + @ str_free end
        tb 16 + @ strbuf_free
        tb 88 + @ if tb 88 + @ tb 96 + @ str_free end
        tb 128 + @ if tb 128 + @ da_free end
        tb hfree
    end
end

# ---------------------------------------------------------------------------
#  Reading
# ---------------------------------------------------------------------------

#tb_len [* | tb] -> [* | n]
# The length of the text in bytes.
word tb_len 32 + @ end

#tb_line_count [* | tb] -> [* | n]
# The number of lines: the newlines plus one.
word tb_line_count 40 + @ 1 + end

#_tb_slice_to [*, tb, pos, len | out] -> [* | len]
# The len bytes from pos put at out, with a NUL after them (room for them
# there): how many they are.
word _tb_slice_to
    let tb pos n out in
        0 0
        # (at: where the piece starts in the text; got: the bytes taken)
        let at got in
            tb __tb_npieces upto
                got n >= if drop else
                    tb swap __tb_pget
                    let p in
                        p 16 + @
                        let pl in
                            at pl + pos got + > if
                                pos got + at -
                                let skip in
                                    pl skip - n got - min
                                    let take in
                                        out got + tb p __tb_ptext drop skip + take memcpy 2drop
                                        got take + got!
                                    end
                                end
                            end
                            at pl + at!
                        end
                    end
                end
            end
            out got + 0 u8!
            got
        end
    end
end

#tb_slice [*, tb, pos | len] -> [*, addr | len]
# The len bytes from pos, as a new string (fewer at the end of the text).
word tb_slice
    let tb pos n in
        pos 0 max tb tb_len min pos!
        n tb tb_len pos - min 0 max n!
        n 1 + halloc
        let out in out tb pos n out _tb_slice_to end
    end
end

#tb_text [* | tb] -> [*, addr | len]
# The whole text, as a new string.
word tb_text 0 over tb_len tb_slice end

#tb_byte [*, tb | pos] -> [* | byte]
# The byte at pos, or -1 outside the text.
word tb_byte
    let tb pos in
        pos 0 < pos tb tb_len >= or if -1 ret end
        tb pos __tb_piece_at
        let i at in
            tb tb i __tb_pget __tb_ptext drop pos at - + u8@
        end
    end
end

#__tb_lines_to [*, tb | line] -> [* | starts]
# Where the lines start (a dyn_arr: line i at [i]), known through the line
# (through the last line, for a line past it).
word __tb_lines_to
    let tb line in
        tb 128 + @ 0 == if tb 128 + 64 da_new 0 da_push ! end
        tb 128 + @ da_len line > if tb 128 + @ ret end
        # (on from the start of the last line known)
        tb 128 + @ dup da_len 1 - da_get 0
        with s at in
            tb __tb_npieces upto
                tb swap __tb_pget
                let p in
                    at @ p 16 + @ + s @ > if
                        tb p __tb_ptext
                        s @ at @ - 0 max
                        with a n o in
                            while o @ n @ < tb 128 + @ da_len line <= and do
                                a @ o @ + n @ o @ - 10 index_of_byte
                                dup 0 < if
                                    drop n @ o swap !
                                else
                                    o @ + 1 + dup o swap !
                                    at @ + tb 128 + @ swap da_push tb 128 + swap !
                                end
                            end
                        end
                        tb 128 + @ da_len line > if tb 128 + @ ret end
                    end
                    at at @ p 16 + @ + !
                end
            end
        end
        tb 128 + @
    end
end

#__tb_cut_lines [*, tb | pos] -> [*]
# The starts of the lines after pos forgotten (an edit at pos moves them).
word __tb_cut_lines
    let tb pos in
        tb 128 + @ 0 == if ret end
        while tb 128 + @ da_len 1 > if tb 128 + @ dup da_len 1 - da_get pos > else 0 end do
            tb 128 + @ da_pop drop tb 128 + swap !
        end
    end
end

#tb_line_start [*, tb | line] -> [* | pos]
# Where the line starts (the end of the text for a line past the last).
word tb_line_start
    let tb line in
        line 0 <= if 0 ret end
        tb line __tb_lines_to
        dup da_len line > if line da_get ret end
        drop tb tb_len
    end
end

#__tb_line_in [*, starts | pos] -> [* | line]
# The line pos is on, by the lines' starts (pos before the last one's).
word __tb_line_in
    0 2 pick da_len 1 -
    with ls pos lo hi in
        # (ls[lo] <= pos < ls[hi])
        while hi @ lo @ - 1 > do
            lo @ hi @ + 2 /
            dup ls @ swap da_get pos @ <= if lo swap ! else hi swap ! end
        end
        lo @
    end
end

#tb_line_of [*, tb | pos] -> [* | line]
# The line pos is on.
word tb_line_of
    over 128 + @
    let tb pos ls in
        ls if
            ls da_len 1 > if
                ls dup da_len 1 - da_get pos > if ls pos __tb_line_in ret end
            end
        end
        tb pos __tb_line_of_scan
    end
end

#__tb_line_of_scan [*, tb | pos] -> [* | line]
# The line pos is on, counting the newlines before it.
word __tb_line_of_scan
    let tb pos in
        pos tb tb_len >= if tb 40 + @ ret end
        pos 0 < if 0 ret end
        tb pos __tb_piece_at
        let i at in
            tb tb i __tb_pget __tb_ptext drop pos at - __tb_nl
            tb 168 + @ i da_get +
        end
    end
end

#tb_line_end [*, tb | line] -> [* | pos]
# Where the line's text ends (its newline, or the end of the text).
word tb_line_end
    let tb line in
        line tb tb_line_count 1 - >= if tb tb_len ret end
        tb line 1 + tb_line_start 1 -
    end
end

#tb_line [*, tb | line] -> [*, addr | len]
# The line's text without its newline, as a new string.
word tb_line
    let tb line in
        tb line tb_line_start
        tb line tb_line_end over -
        tb -rot tb_slice
    end
end

# ---------------------------------------------------------------------------
#  Changing: the edits themselves
# ---------------------------------------------------------------------------

#__tb_move [*, mpos, pos, del, ins | gravity] -> [* | mpos]
# Where a mark goes when del bytes at pos are replaced by ins bytes:
# after the replaced text, it moves with what follows; inside it, or at
# pos, it goes to the start of the new text (gravity 0) or its end (1).
word __tb_move
    let mp pos del ins g in
        mp pos < if mp ret end
        mp pos del + > del 0 > mp pos del + == and or if mp ins + del - ret end
        pos g if ins + end
    end
end

#__tb_notify [*, tb, pos, del, ins_addr | ins_len] -> [*]
# Moves the marks and calls the listeners.
word __tb_notify
    let tb pos del ia in_n in
        tb 48 + @
        let ms in
            ms da_len upto
                ms swap da_get
                let m in
                    m m @ pos del in_n m 8 + @ __tb_move !
                end
            end
        end
        tb 80 + @
        let ls in
            ls da_len upto
                pos del ia in_n ls 5 pick da_get qcall drop
            end
        end
    end
end

#__tb_delete [*, tb, pos | len] -> [*]
# Deletes the bytes (no undo record).
word __tb_delete
    let tb pos n in
        n 0 <= if ret end
        tb pos __tb_cut_lines
        tb pos __tb_split
        tb pos n + __tb_split
        let i j in
            j i - for
                tb 24 + @ i da_remove
                let arr p in
                    tb 40 + dup @ p 24 + @ - !
                    tb 152 + @ if
                        tb 160 + @ i da_remove 2drop
                        tb 168 + @ i da_remove 2drop
                        tb i 0 p 16 + @ - 0 p 24 + @ - __tb_ix_shift
                    end
                    p hfree
                end
            end
        end
        tb 32 + dup @ n - !
    end
end

#__tb_insert [*, tb, pos, addr | len] -> [*]
# Inserts the bytes (no undo record).
word __tb_insert
    let tb pos a n in
        n 0 <= if ret end
        tb pos __tb_cut_lines
        tb 16 + @ strbuf_len
        a n __tb_nl
        let start nl in
            tb 16 + @ a n strbuf_append tb 16 + swap !
            tb pos __tb_split
            let i in
                # (typing on: the piece before ends where the append buffer did)
                i 0 > if
                    tb i 1 - __tb_pget
                    let p in
                        p @ 1 == p 8 + @ p 16 + @ + start == and if
                            tb i n nl __tb_ix_shift
                            p 16 + dup @ n + !
                            p 24 + dup @ nl + !
                            tb 32 + dup @ n + !
                            tb 40 + dup @ nl + !
                            ret
                        end
                    end
                end
                tb 152 + @ if
                    tb i pos i tb 168 + @ da_len < if tb 168 + @ i da_get else tb 40 + @ end __tb_ix_add
                    tb i 1 + n nl __tb_ix_shift
                end
                tb 24 + @ i 1 start n nl __tb_piece da_insert tb 24 + swap !
            end
            tb 32 + dup @ n + !
            tb 40 + dup @ nl + !
        end
    end
end

#__tb_apply [*, tb, pos, del_len, ins_addr | ins_len] -> [*]
# Replaces del_len bytes at pos with the text, and tells the marks and
# listeners.
word __tb_apply
    let tb pos dn ia in_n in
        tb pos dn __tb_delete
        tb pos ia in_n __tb_insert
        tb pos dn ia in_n __tb_notify
    end
end

# ---------------------------------------------------------------------------
#  Changing, with undo
# ---------------------------------------------------------------------------

global __tb_counter

#__tb_record [*, tb, pos, del_addr, del_len, ins_addr | ins_len] -> [*]
# Adds the edit (whose strings it takes) to the open group's node, or to
# a new node of its own.
word __tb_record
    let tb pos da dn ia in_n in
        tb 72 + @ dup 0 == if
            drop tb 56 + @ __tb_node
            __tb_counter dup @ 1 + ! __tb_counter @ over 32 + swap !
            tb 56 + over !
        end
        40 halloc
        let node e in
            e pos ! e 8 + da ! e 16 + dn ! e 24 + ia ! e 32 + in_n !
            node 16 + dup @ e da_push !
        end
    end
end

#tb_replace [*, tb, pos, del_len, addr | len] -> [*]
# Replaces del_len bytes at pos with the string (an undoable change).
word tb_replace
    with tb pos dn a n in
        pos @ 0 max tb @ tb_len min pos swap !
        dn @ tb @ tb_len pos @ - min 0 max dn swap !
        dn @ 0 == n @ 0 == and if ret end
        tb @ pos @ dn @ tb_slice
        a @ n @ str_copy
        let da dl ia il in
            tb @ pos @ dn @ a @ n @ __tb_apply
            tb @ pos @ da dl ia il __tb_record
        end
    end
end

#tb_insert [*, tb, pos, addr | len] -> [*]
# Inserts the string at pos.
word tb_insert let tb pos a n in tb pos 0 a n tb_replace end end

#tb_delete [*, tb, pos | len] -> [*]
# Deletes len bytes at pos.
word tb_delete let tb pos n in tb pos n "" tb_replace end end

#tb_group_begin [* | tb] -> [*]
# Starts a group: the changes until tb_group_end are undone as one.
# Groups do not nest (a begin inside one does nothing).
word tb_group_begin
    let tb in
        tb 72 + @ if ret end
        # (while it is open its redo child is the one its parent had, for a
        # group that ends with no change)
        tb 56 + @ dup 24 + @ swap __tb_node
        dup 24 + rot !
        __tb_counter dup @ 1 + ! __tb_counter @ over 32 + swap !
        dup tb 56 + swap ! tb 72 + swap !
    end
end

#tb_group_end [* | tb] -> [*]
# Ends the group (a group with no change leaves no node).
word tb_group_end
    let tb in
        tb 72 + @
        let g in
            g 0 == if ret end
            tb 72 + 0 !
            g 16 + @ da_len 0 == if
                # (the empty node: off its parent, which is current again)
                g @
                let parent in
                    parent 8 + @ da_pop 2drop
                    parent 24 + g 24 + @ !
                    tb 56 + parent !
                end
                g __tb_free_edits g 8 + @ da_free g hfree
            else
                g 24 + 0 !
            end
        end
    end
end

#tb_undo [* | tb] -> [* | flag]
# Undoes the last change (or group): 1, or 0 at the tree's root.
word tb_undo
    let tb in
        tb tb_group_end
        tb 56 + @
        let n in
            n @ 0 == if 0 ret end
            n 16 + @
            let es in
                es da_len for
                    es r@ 1 - da_get
                    let e in
                        tb e @ e 32 + @ e 8 + @ e 16 + @ __tb_apply
                    end
                end
            end
            n @ 24 + n !
            tb 56 + n @ !
            1
        end
    end
end

#tb_redo [* | tb] -> [* | flag]
# Redoes the change last undone from here (the child last visited): 1, or
# 0 when there is none.
word tb_redo
    let tb in
        tb tb_group_end
        tb 56 + @ 24 + @
        let n in
            n 0 == if 0 ret end
            n 16 + @
            let es in
                es da_len upto
                    es swap da_get
                    let e in
                        tb e @ e 16 + @ e 24 + @ e 32 + @ __tb_apply
                    end
                end
            end
            tb 56 + n !
            1
        end
    end
end

#tb_undo_join [* | tb] -> [* | flag]
# Makes the last change and the one before it one change for undo, with
# the last one's number: 1, or 0 when they cannot be (no two changes,
# others made from the one before too, the text saved between them).
word tb_undo_join
    let tb in
        tb tb_group_end
        tb 56 + @ let n in
            n @ let p in
                p 0 == if 0 ret end
                p @ 0 == p 8 + @ da_len 1 != or tb 120 + @ p == or if 0 ret end
                n 16 + @ da_len for i in p 16 + @ n 16 + @ i da_get da_push p 16 + swap ! end
                n 16 + @ da_clear drop
                n 8 + @ da_len for i in n 8 + @ i da_get p ! end
                p 8 + @ da_free p 8 + n 8 + @ !
                p 24 + n 24 + @ ! p 32 + n 32 + @ ! p 40 + n 40 + @ !
                tb 120 + @ n == if tb 120 + p ! end
                tb 56 + p !
                n 16 + @ da_free n hfree
            end
        end
        1
    end
end

#tb_redo_branch [*, tb | i] -> [* | flag]
# Makes child i of the change the buffer is at the one tb_redo goes to:
# 1, or 0 when there is no such child.
word tb_redo_branch
    let tb i in
        tb 56 + @ 8 + @
        let cs in
            i 0 < i cs da_len >= or if 0 ret end
            tb 56 + @ 24 + cs i da_get !
            1
        end
    end
end

#tb_branches [* | tb] -> [* | n]
# How many changes were made from the change the buffer is at (tb_redo
# takes one of them).
word tb_branches 56 + @ 8 + @ da_len end

#__tb_nodes [* | tb] -> [* | nodes]
# Every node of the undo tree, the root first (a dyn_arr to free); not a
# group open with no change yet (which ends as no node).
word __tb_nodes
    8 da_new
    with tb all in
        all @ tb @ 64 + @ da_push all swap !
        0
        with i in
            while i @ all @ da_len < do
                all @ i @ da_get 8 + @
                let cs in
                    cs da_len upto
                        cs swap da_get
                        dup tb @ 72 + @ == if dup 16 + @ da_len 0 == else 0 end
                        if drop else all @ swap da_push all swap ! end
                    end
                end
                i i @ 1 + !
            end
        end
        all @
    end
end

#__tb_kids [*, tb | node] -> [* | n]
# The node's children, not counting a group open with no change yet.
word __tb_kids
    let tb nd in
        nd 8 + @ da_len
        tb 72 + @ dup if dup @ nd == swap 16 + @ da_len 0 == and if 1 - end else drop end
    end
end

#tb_group_end_keep [* | tb] -> [* | node]
# The group ended, the node the text is at.
word tb_group_end_keep dup tb_group_end 56 + @ end

#tb_undo_seq [* | tb] -> [* | n]
# The number of the change the text is at (0: the text as opened): the
# changes are numbered in the order they were made.
word tb_undo_seq tb_group_end_keep 32 + @ end

#tb_undo_time [*, tb | n] -> [* | seconds]
# When change n was made (seconds since 1970; the root: when the text was
# opened), -1 for no such change.
word tb_undo_time
    let tb k in
        tb __tb_nodes
        let all in
            -1 all da_len upto all swap da_get dup 32 + @ k == if 40 + @ nip else drop end end
            all da_free
        end
    end
end

#tb_undo_at_time [*, tb | seconds:int] -> [* | n]
# The number of the last change made at or before the time (seconds since
# 1970; 0: the text as opened), -1 when the text was opened after it.
word tb_undo_at_time
    let tb t in
        tb __tb_nodes
        let all in
            -1 all da_len upto
                all swap da_get
                let nd in nd 40 + @ t <= if nd 32 + @ max end end
            end
            all da_free
        end
    end
end

#tb_undo_goto [*, tb | n] -> [* | flag]
# Undoes and redoes changes until the text is as it was right after
# change n (0: as opened), on whichever branch: 1, or 0 when there is no
# such change.
word tb_undo_goto
    let tb k in
        tb tb_group_end
        tb __tb_nodes
        let all in
            0 all da_len upto all swap da_get dup 32 + @ k == if nip else drop end end
            all da_free
        end
        let target in
            target 0 == if 0 ret end
            # (its path up to the root)
            8 da_new
            with path in
                target while dup do path @ over da_push path swap ! @ end drop
                # (back until the text is at a node on the path)
                begin
                    tb 56 + @
                    let here in
                        0 path @ da_len upto path @ swap da_get here == or end
                        if break end
                    end
                    tb tb_undo drop
                again
                # (then down the path, each node's redo child the next)
                tb 56 + @
                let here in
                    0 path @ da_len upto dup path @ swap da_get here == if nip else drop end end
                    let at in
                        at for
                            path @ r@ 1 - da_get
                            let kid in kid @ 24 + kid ! end
                            tb tb_redo drop
                        end
                    end
                end
                path @ da_free
            end
            1
        end
    end
end

#tb_undo_step [*, tb | dir] -> [* | flag]
# To the change made just before the one the text is at (dir -1) or just
# after it (1), on whichever branch (vi's g- and g+): 1, or 0 when there
# is none.
word tb_undo_step
    let tb d in
        tb tb_undo_seq
        tb __tb_nodes
        let cur all in
            -1 all da_len upto
                all swap da_get 32 + @
                let k in
                    d 0 < if
                        k cur < if dup 0 < if drop k else k max end end
                    else
                        k cur > if dup 0 < if drop k else k min end end
                    end
                end
            end
            all da_free
            dup 0 < if drop 0 ret end
            tb swap tb_undo_goto
        end
    end
end

#tb_undo_leaves [* | tb] -> [* | leaves]
# The undo tree's leaves (the last change of each branch), oldest first:
# a dyn_arr to free of their numbers, depths (the changes from the root)
# and times, three cells each.
word tb_undo_leaves
    dup __tb_nodes
    8 da_new
    with tb all out in
        all @ da_len upto
            all @ swap da_get
            let nd in
                tb @ nd __tb_kids 0 == nd @ 0 != and if
                    0 nd while dup @ do @ swap 1 + swap end drop
                    let depth in
                        # (in the numbers' order)
                        out @ da_len 3 /
                        with at in
                            while at @ 0 > if out @ at @ 1 - 3 * da_get nd 32 + @ > else 0 end do at at @ 1 - ! end
                            out out @ at @ 3 * nd 32 + @ da_insert !
                            out out @ at @ 3 * 1 + depth da_insert !
                            out out @ at @ 3 * 2 + nd 40 + @ da_insert !
                        end
                    end
                end
            end
        end
        all @ da_free
        out @
    end
end

#__tb_here [* | tb] -> [* | node]
# The undo node the text is at: the parent of a group open with no change
# yet (which ends as no node).
word __tb_here
    let tb in
        tb 56 + @
        dup tb 72 + @ == if dup 16 + @ da_len 0 == if @ end end
    end
end

#tb_modified? [* | tb] -> [* | flag]
# 1 when the text is not the one last saved (or opened).
word tb_modified? dup __tb_here swap 120 + @ != end

#tb_mark_saved [* | tb] -> [*]
# The text as it is now counts as the one saved (tb_modified? is 0) without
# writing it: for a text that is no file's.
word tb_mark_saved dup 120 + swap __tb_here ! end

# ---------------------------------------------------------------------------
#  Marks and listeners
# ---------------------------------------------------------------------------

#tb_mark_new [*, tb, pos | gravity] -> [* | mark]
# A mark at pos (gravity 0: left, 1: right).
word tb_mark_new
    16 halloc
    let tb pos g m in
        m pos 0 max tb tb_len min !
        m 8 + g !
        tb 48 + dup @ m da_push !
        m
    end
end

#tb_mark_pos [* | mark] -> [* | pos]
word tb_mark_pos @ end

#tb_mark_set [*, mark | pos] -> [*]
word tb_mark_set ! end

#tb_mark_free [*, tb | mark] -> [*]
# Removes the mark from the buffer and frees it.
word tb_mark_free
    let tb m in
        tb 48 + @ dup m da_find
        dup 0 >= if da_swap_remove 2drop else 2drop end
        m hfree
    end
end

#tb_listen [*, tb | q:Quot] -> [*]
# Calls the quotation q [*, pos:int, deleted_len:int, ins:str] -> [*]
# after each change; the buffer frees it.
word tb_listen
    let tb q in tb 80 + dup @ q da_push ! end
end

# ---------------------------------------------------------------------------
#  Searching
# ---------------------------------------------------------------------------

#__tb_search [*, a, n, b | bn] -> [* | at]
# Where the bn bytes at b first occur in the n bytes at a (index_of's
# answer, 16 start positions at a time: the first and the last byte of
# the needle are compared, the rest where both match), or -1.
:asm __tb_search {
    push rbx
    push rbp
    mov r9, [r12]
    mov rdx, [r12 + 8]
    mov r8, [r12 + 16]
    mov rsi, [r12 + 24]
    add r12, 24
    xor ecx, ecx
    test r9, r9
    jz .found
    cmp r8, r9
    jb .none
    movzx eax, byte [rdx]
    movd xmm0, eax
    punpcklbw xmm0, xmm0
    punpcklwd xmm0, xmm0
    pshufd xmm0, xmm0, 0
    movzx eax, byte [rdx + r9 - 1]
    movd xmm1, eax
    punpcklbw xmm1, xmm1
    punpcklwd xmm1, xmm1
    pshufd xmm1, xmm1, 0
    lea r10, [r9 - 1]
    mov r11, r8
    sub r11, r9
.vec:
    lea rax, [rcx + 15]
    cmp rax, r11
    ja .scalar
    movdqu xmm2, [rsi + rcx]
    pcmpeqb xmm2, xmm0
    lea rax, [rsi + rcx]
    movdqu xmm3, [rax + r10]
    pcmpeqb xmm3, xmm1
    pand xmm2, xmm3
    pmovmskb eax, xmm2
.bits:
    test eax, eax
    jz .nextvec
    bsf edi, eax
    push rax
    lea rbx, [rsi + rcx]
    add rbx, rdi
    xor ebp, ebp
.cmp:
    mov al, [rdx + rbp]
    cmp al, [rbx + rbp]
    jne .miss
    inc rbp
    cmp rbp, r9
    jb .cmp
    pop rax
    add rcx, rdi
    jmp .found
.miss:
    pop rax
    lea edi, [rax - 1]
    and eax, edi
    jmp .bits
.nextvec:
    add rcx, 16
    jmp .vec
.scalar:
    cmp rcx, r11
    ja .none
    lea rbx, [rsi + rcx]
    xor ebp, ebp
.scmp:
    mov al, [rdx + rbp]
    cmp al, [rbx + rbp]
    jne .snext
    inc rbp
    cmp rbp, r9
    jb .scmp
    jmp .found
.snext:
    inc rcx
    jmp .scalar
.none:
    mov rcx, -1
.found:
    pop rbp
    pop rbx
    mov [r12], rcx
}
;

#__tb_keep_tail [*, tail, win, addr, len | keep] -> [*]
# Appends the last keep bytes (at most) of the string to the buffer tail,
# then cuts tail to its last keep bytes (win is scratch space).
word __tb_keep_tail
    let tail win a n keep in
        n keep min
        let k in
            tail a n + k - k strbuf_append drop
        end
        tail strbuf_str
        let ta tl in
            tl keep > if
                win strbuf_reset drop
                win ta tl + keep - keep strbuf_append drop
                tail strbuf_reset drop
                tail win strbuf_str strbuf_append drop
            end
        end
    end
end

#tb_find [*, tb, from, addr | len] -> [* | pos]
# The first position from `from` on where the string is, or -1.  The
# pieces are searched where they are, with no copy of the text: only the
# bytes around a join of two pieces are copied, to find a match across it.
word tb_find
    with tb from a n in
        n @ 0 == if from @ ret end
        from @ 0 max from swap !
        n @ 64 + strbuf_new n @ 64 + strbuf_new 0
        with tail win at in
            tb @ __tb_npieces upto
                let i in
                    tb @ i __tb_pget
                    let p in
                        p 16 + @
                        let pl in
                            at @ pl + from @ > if
                                tb @ p __tb_ptext drop
                                from @ at @ - 0 max
                                let pa sk in
                                    pa sk + pl sk -
                                    let ra rl in
                                        # (a match across the join with the text before)
                                        tail @ strbuf_len 0 > if
                                            win @ strbuf_reset drop
                                            win @ tail @ strbuf_str strbuf_append drop
                                            win @ ra rl n @ 1 - min strbuf_append drop
                                            win @ strbuf_str a @ n @ __tb_search
                                            dup 0 >= if
                                                at @ sk + tail @ strbuf_len - + tail @ strbuf_free win @ strbuf_free
                                                ret
                                            end
                                            drop
                                        end
                                        ra rl a @ n @ __tb_search
                                        dup 0 >= if
                                            at @ sk + + tail @ strbuf_free win @ strbuf_free
                                            ret
                                        end
                                        drop
                                        # (the last n - 1 bytes of the text so far)
                                        n @ 1 > if tail @ win @ ra rl n @ 1 - __tb_keep_tail end
                                    end
                                end
                            end
                            at at @ pl + !
                        end
                    end
                end
            end
            tail @ strbuf_free win @ strbuf_free
            -1
        end
    end
end

#__tb_chunk [*, i | tb] -> [*, addr | len]
# The text of piece i (an address of 0 past the last).
word __tb_chunk
    let i tb in
        i tb __tb_npieces < if tb tb i __tb_pget __tb_ptext else 0 0 end
    end
end

#tb_regex_find [*, tb, from | re] -> [*, start | end]
# The first match of the compiled regex (regex.sl) from `from` on: its
# start and end, or -1 -1.  The pieces are searched where they are (a match
# may span their borders), the text is not copied.  One piece (as after
# opening a file) is searched as contiguous text, the quicker way; so is
# a small or an every-position search, after a copy.
word tb_regex_find
    let tb from re in
        tb __tb_npieces 1 == if
            tb tb 0 __tb_pget __tb_ptext
            let t tn in
                re t tn from regex_search_from
                if re 0 regex_group else -1 -1 end
            end
            ret
        end
        # (a pattern that tries every position runs slower over chunks than
        # over one copy, and so does any search of a small text: copy those)
        re regex_skips? not tb tb_len 262144 < or if
            tb tb_text
            let t tn in
                re t tn from regex_search_from
                if re 0 regex_group else -1 -1 end
                t tn str_free
            end
            ret
        end
        tb q( __tb_chunk ) curry
        let rd in
            re rd from regex_search_chunks
            if re 0 regex_group else -1 -1 end
            rd qfree
        end
    end
end

# ---------------------------------------------------------------------------
#  Saving
# ---------------------------------------------------------------------------

#tb_path [* | tb] -> [*, addr | len]
# The buffer's file ("" for none).
word tb_path dup 88 + @ dup if swap 96 + @ else nip 0 end end

#tb_set_path [*, tb, addr | len] -> [*]
# Sets the file the buffer saves to.
word tb_set_path
    let tb a n in
        tb 88 + @ if tb 88 + @ tb 96 + @ str_free end
        a n str_copy tb 96 + swap ! tb 88 + swap !
        tb 104 + 0 ! tb 112 + -1 !
    end
end

#tb_move_path [*, tb, addr | len] -> [*]
# Sets the path the buffer's file goes by (the same file seen from another
# directory): what was known of the file kept.
word tb_move_path
    let tb a n in
        tb 104 + @ tb 112 + @
        let mt sz in tb a n tb_set_path tb 104 + mt ! tb 112 + sz ! end
    end
end

#tb_changed_on_disk? [* | tb] -> [* | flag]
# 1 when the file's mtime or size is not what it was when read or saved
# last (something else wrote it).
word tb_changed_on_disk?
    let tb in
        tb 88 + @ 0 == if 0 ret end
        tb 88 + @ tb 96 + @ file_mtime_ns tb 104 + @ !=
        tb 88 + @ tb 96 + @ file_size tb 112 + @ != or
    end
end

#tb_save [* | tb] -> [* | res]
# Writes the text to the buffer's file: to a new file beside it, renamed
# over it, keeping its mode and (where it may) its owner; a new file gets
# 0644.  0 or a negative errno (-22 with no path).
word tb_save
    let tb in
        tb 88 + @ 0 == if -22 ret end
        tb 88 + @ tb 96 + @
        let p pn in
            p pn file_mode
            # (the owner, from the struct stat file_mode filled)
            dup 0 >= if _fs_stat_buf dup 28 + u32@ swap 32 + u32@ else -1 -1 end
            tb tb_text
            tb tb_crlf? if
                let ca cn in
                    cn ca cn 10 count_byte + strbuf_new
                    cn upto ca swap + u8@ dup 10 == if swap 13 strbuf_append_char swap end strbuf_append_char end
                    strbuf_detach ca cn str_free
                end
            end
            let mode uid gid t tn in
                p pn t tn file_write_atomic
                t tn str_free
                ?ret
                drop
                mode 0 >= if
                    p pn mode 4095 band chmod ignore
                    p pn 0 _fs_cpath dup 0 > if uid gid syscall.chown end drop
                else
                    p pn 420 chmod ignore
                end
                tb __tb_stat
                tb 120 + tb __tb_here !
                0
            end
        end
    end
end
