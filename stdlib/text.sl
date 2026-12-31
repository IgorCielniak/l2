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
# A file of any size (tb_open_large): it is mapped and its lines are counted
# where one looks (file_lines.sl), so opening costs nothing and the memory
# that is this process's own stays small; the changes are in memory as with
# any text, and tb_save writes the text in parts.  Its line numbers are for
# going from line to line: they are in order, but too large where not all
# before them was counted yet, and tb_settle, called when none is held, makes
# them smaller as more is known.  tb_true_line and tb_true_start have the
# true ones.  A line longer than 64 KB may be several (tb_soft?).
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
#   [tb + 176] the lines of the file (a FileLines of file_lines.sl) for a
#              text from tb_open_large, whose original text is its mapping; 0
#   [tb + 184] 1: the lines of such a text end in CR LF, and the CRs are in it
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
import lang/quot.sl
import regex.sl
import lang/gvars.sl
import time.sl
import lang/short_circuit.sl
import core/linux.sl
import map_guard.sl
import file_lines.sl

# ---------------------------------------------------------------------------
#  Pieces
# ---------------------------------------------------------------------------

[*, src:int, start:int, len:int | nl:any] -> [* | piece:ptr]
word __tb_piece
    32 halloc
    let s st n nl p in
        p s ! p 8 + st ! p 16 + n ! p 24 + nl !
        p
    end
end

# The piece's text.
[*, tb:ptr | piece:ptr] -> [*, addr:ptr | len:int]
word __tb_ptext
    let tb p in
        p @ if tb 16 + @ strbuf_data else tb @ end
        p 8 + @ + p 16 + @
    end
end

[* | tb:ptr] -> [* | n:int]
word __tb_npieces 24 + @ da_len end

[*, tb:ptr | i:int] -> [* | piece:any]
word __tb_pget swap 24 + @ swap da_get end

# The line breaks in the original text's bytes (with those that are not in
# the file, for a large one).
[*, tb:ptr, start:int | len:int] -> [* | n:int]
word __tb_orig_nl
    let tb st n in
        tb 176 + @ let f in
            f if f st n + fl_line_of f st fl_line_of - else tb @ st + n fl_newlines end
        end
    end
end

# The line breaks in the first k bytes of the piece.
[*, tb:ptr, piece:ptr | k:int] -> [* | n:int]
word __tb_pnl
    let tb p k in
        p @ if tb p __tb_ptext drop k fl_newlines else tb p 8 + @ k __tb_orig_nl end
    end
end

# Makes the piece index current: where each piece starts and the newlines
# before it, for the lookups by position and line (binary searches).
[* | tb:ptr] -> [*]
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
        let at nl in
            tb __tb_npieces for j in
                j tb swap __tb_pget
                let p in
                    tb 160 + @ at da_push tb 160 + swap !
                    tb 168 + @ nl da_push tb 168 + swap !
                    p 16 + @ at+!
                    p 24 + @ nl+!
                end
            end
        end
        tb 152 + 1 !
    end
end

# The piece pos is in (the last one starting at or before pos), and where
# it starts.  pos must be inside the text.
[*, tb:ptr | pos:int] -> [*, i:int | at:any]
word __tb_piece_at
    let tb pos in
        tb __tb_index
        0 tb __tb_npieces 1 -
        let lo hi in
            while lo hi < do
                lo hi + 1 + 2 /
                dup tb 160 + @ swap da_get pos <= if lo! else 1 - hi! end
            end
            lo dup tb 160 + @ swap da_get
        end
    end
end

# Adds dx to the elements of the dyn_arr from index `from` on.
[*, arr:any:rsi, from:any:rcx | dx:any:rdx] -> [*]
:asm __tb_shift {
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

# A piece entering the index at i (the index kept current): starts at `at`,
# with nl newlines before it.
[*, tb:ptr, i:int, at:int | nl:any] -> [*]
word __tb_ix_add
    let tb i at nl in
        tb 152 + @ 0 == if ret end
        tb 160 + @ i at da_insert tb 160 + swap !
        tb 168 + @ i nl da_insert tb 168 + swap !
    end
end

# The pieces from index `from` on moved dn bytes and dl newlines (the index
# kept current).
[*, tb:ptr, from:int, dn:int | dl:any] -> [*]
word __tb_ix_shift
    let tb from dn dl in
        tb 152 + @ 0 == if ret end
        tb 160 + @ from dn __tb_shift
        tb 168 + @ from dl __tb_shift
    end
end

# The index of the piece starting at pos, splitting the piece pos is in
# (the number of pieces for the end of the text).
[*, tb:ptr | pos:int] -> [* | i:int]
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
                    tb p k __tb_pnl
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

[* | parent:ptr] -> [* | node:ptr]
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

# A buffer whose original text is the string (the buffer owns it).
[*, addr:ptr | len:int] -> [* | tb:ptr]
word __tb_from
    192 halloc
    let a n tb in
        tb 192 memzero
        tb a !
        tb 8 + n !
        tb 16 + 64 strbuf_new !
        tb 24 + 8 da_new !
        a n fl_newlines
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

# An empty buffer with no file.
[*] -> [* | own tb:ptr]
word tb_new "" str_copy __tb_from end

# A buffer holding a copy of the string, with no file.
[*, addr:ptr | len:int] -> [* | own tb:ptr]
word tb_from str_copy __tb_from end

# Notes the file's mtime and size.
[* | tb:ptr] -> [*]
word __tb_stat
    let tb in
        tb 88 + @ tb 96 + @ file_mtime_ns tb 104 + swap !
        tb 88 + @ tb 96 + @ file_size tb 112 + swap !
    end
end

# How many of the text's lines end with CR LF.
[*, a:ptr | n:int] -> [* | count:int]
word __tb_crlfs
    let a n in
        0 n for j in
            j dup a + u8@ 10 == if dup 0 > and-if a over + 1 - u8@ 13 == end if swap 1 + swap end end drop
        end
    end
end

# A file's text with every line ending in CR LF made one with LF (the old
# string freed), crlf 1; else as it is.
[*, addr:ptr | len:int] -> [*, addr:ptr, len:int | crlf:int]
word __tb_crlf
    let a n in
        a n 10 count_byte
        let nl in
            nl 0 == if a n 0 ret end
            # (every LF after a CR)
            a n __tb_crlfs
            nl != if a n 0 ret end
            n nl - strbuf_new
            n for i in
                a i + u8@ 13 == i 1 + n < and and-if a i + 1 + u8@ 10 == end
                not if a i + u8@ strbuf_append_char end
            end
            strbuf_detach a n str_free 1
        end
    end
end

# Whether the file's lines end in CR LF (read so; tb_save writes them so).
[* | tb:ptr] -> [* | bool]
word tb_crlf? 136 + @ end

# Whether tb_save ends the lines with CR LF.
[*, tb:ptr | bool] -> [*]
word tb_set_crlf swap 136 + swap ! end

const __TB_MAP_MIN 4194304     # files this large are mapped, not read

# A large file mapped read-only (private), or 0 0 when it is small, not a
# plain file, or cannot be mapped.
[*, path_addr:ptr | path_len:int] -> [*, addr:ptr | len:int]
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

# Whether every line of the text ends in CR LF (what __tb_crlf converts).
[*, addr:ptr | len:int] -> [* | bool]
word __tb_crlf_text?
    let a n in
        # (the first line ending says: none of the usual files is CR LF)
        a n 10 index_of_byte
        dup 1 < if drop 0 ret end
        a over + 1 - u8@ 13 != if drop 0 ret end
        drop
        a n fl_newlines
        let nl in
            a n __tb_crlfs
            nl ==
        end
    end
end

# A buffer of the file (an empty one when there is no file: res -2, and
# saving creates it), and 0 or a negative errno.  A file whose every line
# ends in CR LF is read without the CRs (tb_crlf?).  A large file whose
# lines do not end in CR LF is mapped, not read: opening costs no copy of
# it and the text is paged in as it is used.
[*, path_addr:ptr | path_len:int] -> [*, tb:ptr | res:int]
word tb_open
    let p pn in
        p pn __tb_map
        let ma mn in
            ma mn __tb_crlf_text? ma and if
                ma mn syscall.munmap drop
                0 ma!
            end
            ma if
                ma mn map_watch drop
                ma mn __tb_from dup 144 + mn ! 0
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

[* | node:ptr] -> [*]
word __tb_free_edits
    16 + @
    let es in
        es da_len for j in
            j es swap da_get
            let e in
                e 8 + @ e 16 + @ str_free
                e 24 + @ e 32 + @ str_free
                e hfree
            end
        end
        es da_free
    end
end

# Frees the tree (not recursively: a long chain of changes is as deep as
# it is long).
[* | node:any] -> [*]
word __tb_free_tree
    16 da_new swap da_push
    let todo in
        while todo da_len 0 > do
            todo todo da_len 1 - da_get
            todo todo da_len 1 - da_truncate drop
            let n in
                n 8 + @
                let cs in
                    cs da_len for j in j todo cs 2 pick da_get da_push todo! drop end
                    cs da_free
                end
                n __tb_free_edits
                n hfree
            end
        end
        todo da_free
    end
end

# Frees the buffer, its undo tree, its listeners (with qfree) and its
# marks.
[* | tb:ptr] -> [*]
word tb_free
    let tb in
        tb 24 + @ dup da_len for j in j over swap da_get hfree end da_free
        tb 48 + @ dup da_len for j in j over swap da_get hfree end da_free
        tb 80 + @ dup da_len for j in j over swap da_get qfree end da_free
        tb 160 + @ if tb 160 + @ da_free tb 168 + @ da_free end
        tb 64 + @ __tb_free_tree
        tb 176 + @ if tb 176 + @ fl_close
        elif tb 144 + @ if tb @ map_unwatch tb @ tb 144 + @ syscall.munmap drop
        else tb @ tb 8 + @ str_free end
        tb 16 + @ strbuf_free
        tb 88 + @ if tb 88 + @ tb 96 + @ str_free end
        tb 128 + @ if tb 128 + @ da_free end
        tb hfree
    end
end

# ---------------------------------------------------------------------------
#  Reading
# ---------------------------------------------------------------------------

# The length of the text in bytes.
[* | tb:ptr] -> [* | n:int]
word tb_len 32 + @ end

# The number of lines: the newlines plus one.
[* | tb:ptr] -> [* | n:int]
word tb_line_count 40 + @ 1 + end

# The len bytes from pos put at out, with a NUL after them (room for them
# there): how many they are.
[*, tb:ptr, pos:int, len:int | out:ptr] -> [* | len:int]
word _tb_slice_to
    let tb pos n out in
        0 0
        # (at: where the piece starts in the text; got: the bytes taken)
        let at got in
            tb __tb_npieces for j in
                j got n >= if drop else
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
                                        take got+!
                                    end
                                end
                            end
                            pl at+!
                        end
                    end
                end
            end
            out got + 0 u8!
            got
        end
    end
end

# The len bytes from pos, as a new string (fewer at the end of the text).
[*, tb:ptr, pos:int | len:int] -> [*, own addr:ptr | len:int]
word tb_slice
    let tb pos n in
        pos 0 max tb tb_len min pos!
        n tb tb_len pos - min 0 max n!
        n 1 + halloc
        let out in out tb pos n out _tb_slice_to end
    end
end

# The whole text, as a new string.
[* | tb:ptr] -> [*, own addr:ptr | len:int]
word tb_text 0 over tb_len tb_slice end

# The byte at pos, or -1 outside the text.
[*, tb:ptr | pos:int] -> [* | byte:int]
word tb_byte
    let tb pos in
        pos 0 < pos tb tb_len >= or if -1 ret end
        tb pos __tb_piece_at
        let i at in
            tb tb i __tb_pget __tb_ptext drop pos at - + u8@
        end
    end
end

# Where the lines start (a dyn_arr: line i at [i]), known through the line
# (through the last line, for a line past it).
[*, tb:ptr | line:int] -> [* | starts:any]
word __tb_lines_to
    let tb line in
        tb 128 + @ 0 == if tb 128 + 64 da_new 0 da_push ! end
        tb 128 + @ da_len line > if tb 128 + @ ret end
        # (on from the start of the last line known)
        tb 128 + @ dup da_len 1 - da_get 0
        let s at in
            tb __tb_npieces for j in
                j tb swap __tb_pget
                let p in
                    at p 16 + @ + s > if
                        tb p __tb_ptext
                        s at - 0 max
                        let a n o in
                            while o n < tb 128 + @ da_len line <= and do
                                a o + n o - 10 index_of_byte
                                dup 0 < if
                                    drop n o!
                                else
                                    o + 1 + dup o!
                                    at + tb 128 + @ swap da_push tb 128 + swap !
                                end
                            end
                        end
                        tb 128 + @ da_len line > if tb 128 + @ ret end
                    end
                    p 16 + @ at+!
                end
            end
        end
        tb 128 + @
    end
end

# The starts of the lines after pos forgotten (an edit at pos moves them).
[*, tb:ptr | pos:int] -> [*]
word __tb_cut_lines
    let tb pos in
        tb 128 + @ 0 == if ret end
        while tb 128 + @ da_len 1 > and-if tb 128 + @ dup da_len 1 - da_get pos > end do
            tb 128 + @ da_pop drop tb 128 + swap !
        end
    end
end

# Where the line starts (the end of the text for a line past the last).
[*, tb:ptr | line:int] -> [* | pos:any]
word tb_line_start
    let tb line in
        line 0 <= if 0 ret end
        tb 176 + @ if tb line __tb_big_start drop ret end
        tb line __tb_lines_to
        dup da_len line > if line da_get ret end
        drop tb tb_len
    end
end

# Where line v (0 < v) of a large text starts, and its number: another when v
# is of no line (file_lines.sl's fl_need).
[*, tb:ptr | v:int] -> [*, pos:int | v:int]
word __tb_big_start
    let tb v in
        tb 176 + @
        let f in
            # (once more for a number that was of no line)
            4 for
                v 0 <= if 0 0 ret end
                v tb 40 + @ > if tb tb_len v ret end
                tb __tb_index
                # (the last piece with fewer line breaks before it than v)
                0 tb __tb_npieces 1 -
                let lo hi in
                    while lo hi < do
                        lo hi + 1 + 2 /
                        dup tb 168 + @ swap da_get v < if lo! else 1 - hi! end
                    end
                    tb lo __tb_pget tb 160 + @ lo da_get v tb 168 + @ lo da_get -
                    let p at k in
                        p @ if at tb p __tb_ptext k __tb_nth_nl + v ret end
                        f p 8 + @ fl_line_of k +
                        let fv in
                            f fv fl_need
                            let skip in
                                skip 0 == if
                                    f fv fl_start p 8 + @ - 0 max p 16 + @ min at + v ret
                                end
                                skip v+!
                            end
                        end
                    end
                end
            end
            v 0 max tb 40 + @ min v!
            tb tb_len v
        end
    end
end

# The offset after the k-th newline (from 1) of the bytes.
[*, addr:ptr, len:int | k:int] -> [* | offset:int]
word __tb_nth_nl
    0 let a n k o in
        while k 0 > o n < and do
            a o + n o - 10 index_of_byte
            dup 0 < if drop n o! else o + 1 + o! -1 k+! end
        end
        o
    end
end

# Where the line of a large text ends: its newline (the CR before it), or the
# next one's start for a line that goes on there.
[*, tb:ptr | line:int] -> [* | pos:int]
word __tb_big_end
    let tb line in
        line 0 > if tb line __tb_big_start line! else 0 0 line! end
        tb line 1 + __tb_big_start drop
        let st e in
            # (no line after it)
            e st <= if tb tb_len ret end
            tb e 1 - tb_byte 10 != if e ret end
            tb 184 + @ if tb e 2 - tb_byte 13 == if e 2 - ret end end
            e 1 -
        end
    end
end

# The line pos is on, by the lines' starts (pos before the last one's).
[*, starts:ptr | pos:int] -> [* | line:int]
word __tb_line_in
    0 2 pick da_len 1 -
    let ls pos lo hi in
        # (ls[lo] <= pos < ls[hi])
        while hi lo - 1 > do
            lo hi + 2 /
            dup ls swap da_get pos <= if lo! else hi! end
        end
        lo
    end
end

# The line pos is on.
[*, tb:ptr | pos:int] -> [* | line:any]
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

# The line pos is on, counting the newlines before it.
[*, tb:ptr | pos:int] -> [* | line:any]
word __tb_line_of_scan
    let tb pos in
        pos tb tb_len >= if tb 40 + @ ret end
        pos 0 < if 0 ret end
        tb pos __tb_piece_at
        let i at in
            tb tb i __tb_pget pos at - __tb_pnl
            tb 168 + @ i da_get +
        end
    end
end

# Where the line's text ends (its newline, or the end of the text).
[*, tb:ptr | line:int] -> [* | pos:any]
word tb_line_end
    let tb line in
        tb 176 + @ if tb line __tb_big_end ret end
        line tb tb_line_count 1 - >= if tb tb_len ret end
        tb line 1 + tb_line_start 1 -
    end
end

# The line's text without its newline, as a new string.
[*, tb:ptr | line:int] -> [*, own addr:ptr | len:int]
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

# Where a mark goes when del bytes at pos are replaced by ins bytes:
# after the replaced text, it moves with what follows; inside it, or at
# pos, it goes to the start of the new text (gravity 0) or its end (1).
[*, mpos:int, pos:int, del:int, ins:int | gravity:any] -> [* | mpos:int]
word __tb_move
    let mp pos del ins g in
        mp pos < if mp ret end
        mp pos del + > del 0 > mp pos del + == and or if mp ins + del - ret end
        pos g if ins + end
    end
end

# Moves the marks and calls the listeners.
[*, tb:ptr, pos:int, del:int, ins_addr:ptr | ins_len:int] -> [*]
word __tb_notify
    let tb pos del ia in_n in
        tb 48 + @
        let ms in
            ms da_len for j in
                j ms swap da_get
                let m in
                    m m @ pos del in_n m 8 + @ __tb_move !
                end
            end
        end
        tb 80 + @
        let ls in
            ls da_len for j in
                j pos del ia in_n ls 5 pick da_get qcall drop
            end
        end
    end
end

# Deletes the bytes (no undo record).
[*, tb:ptr, pos:int | len:int] -> [*]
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

# Inserts the bytes (no undo record).
[*, tb:ptr, pos:int, addr:ptr | len:int] -> [*]
word __tb_insert
    let tb pos a n in
        n 0 <= if ret end
        tb pos __tb_cut_lines
        tb 16 + @ strbuf_len
        a n fl_newlines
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

# Replaces del_len bytes at pos with the text, and tells the marks and
# listeners.
[*, tb:ptr, pos:int, del_len:int, ins_addr:ptr | ins_len:int] -> [*]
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

# Adds the edit (whose strings it takes) to the open group's node, or to
# a new node of its own.
[*, tb:ptr, pos:int, del_addr:ptr, del_len:int, ins_addr:ptr | ins_len:int] -> [*]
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

# Replaces del_len bytes at pos with the string (an undoable change).
[*, tb:ptr, pos:int, del_len:int, addr:ptr | len:int] -> [*]
word tb_replace
    let tb pos dn a n in
        pos 0 max tb tb_len min pos!
        dn tb tb_len pos - min 0 max dn!
        dn 0 == n 0 == and if ret end
        tb pos dn tb_slice
        a n str_copy
        let da dl ia il in
            tb pos dn a n __tb_apply
            tb pos da dl ia il __tb_record
        end
    end
end

# Inserts the string at pos.
[*, tb:ptr, pos:int, addr:ptr | len:int] -> [*]
word tb_insert let tb pos a n in tb pos 0 a n tb_replace end end

# Deletes len bytes at pos.
[*, tb:ptr, pos:int | len:int] -> [*]
word tb_delete let tb pos n in tb pos n "" tb_replace end end

# Starts a group: the changes until tb_group_end are undone as one.
# Groups do not nest (a begin inside one does nothing).
[* | tb:ptr] -> [*]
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

# Ends the group (a group with no change leaves no node).
[* | tb:ptr] -> [*]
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

# Undoes the last change (or group): 1, or 0 at the tree's root.
[* | tb:ptr] -> [* | bool]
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

# Redoes the change last undone from here (the child last visited): 1, or
# 0 when there is none.
[* | tb:ptr] -> [* | bool]
word tb_redo
    let tb in
        tb tb_group_end
        tb 56 + @ 24 + @
        let n in
            n 0 == if 0 ret end
            n 16 + @
            let es in
                es da_len for j in
                    j es swap da_get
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

# Makes the last change and the one before it one change for undo, with
# the last one's number: 1, or 0 when they cannot be (no two changes,
# others made from the one before too, the text saved between them).
[* | tb:ptr] -> [* | bool]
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

# Makes child i of the change the buffer is at the one tb_redo goes to:
# 1, or 0 when there is no such child.
[*, tb:ptr | i:int] -> [* | bool]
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

# How many changes were made from the change the buffer is at (tb_redo
# takes one of them).
[* | tb:ptr] -> [* | n:int]
word tb_branches 56 + @ 8 + @ da_len end

# Every node of the undo tree, the root first (a dyn_arr to free); not a
# group open with no change yet (which ends as no node).
[* | tb:ptr] -> [* | nodes:ptr]
word __tb_nodes
    8 da_new
    let tb all_ in
        all_ tb 64 + @ da_push all_!
        0
        let i in
            while i all_ da_len < do
                all_ i da_get 8 + @
                let cs in
                    cs da_len for j in
                        j cs swap da_get
                        dup tb 72 + @ == and-if dup 16 + @ da_len 0 == end
                        if drop else all_ swap da_push all_! end
                    end
                end
                1 i+!
            end
        end
        all_
    end
end

# The node's children, not counting a group open with no change yet.
[*, tb:ptr | node:ptr] -> [* | n:int]
word __tb_kids
    let tb nd in
        nd 8 + @ da_len
        tb 72 + @ dup if dup @ nd == swap 16 + @ da_len 0 == and if 1 - end else drop end
    end
end

# The group ended, the node the text is at.
[* | tb:ptr] -> [* | node:any]
word tb_group_end_keep dup tb_group_end 56 + @ end

# The number of the change the text is at (0: the text as opened): the
# changes are numbered in the order they were made.
[* | tb:ptr] -> [* | n:int]
word tb_undo_seq tb_group_end_keep 32 + @ end

# When change n was made (seconds since 1970; the root: when the text was
# opened), -1 for no such change.
[*, tb:ptr | n:int] -> [* | seconds:any]
word tb_undo_time
    let tb k in
        tb __tb_nodes
        let all in
            -1 all da_len for j in j all swap da_get dup 32 + @ k == if 40 + @ nip else drop end end
            all da_free
        end
    end
end

# The number of the last change made at or before the time (seconds since
# 1970; 0: the text as opened), -1 when the text was opened after it.
[*, tb:ptr | seconds:int] -> [* | n:int]
word tb_undo_at_time
    let tb t in
        tb __tb_nodes
        let all in
            -1 all da_len for j in
                j all swap da_get
                let nd in nd 40 + @ t <= if nd 32 + @ max end end
            end
            all da_free
        end
    end
end

# Undoes and redoes changes until the text is as it was right after
# change n (0: as opened), on whichever branch: 1, or 0 when there is no
# such change.
[*, tb:ptr | n:int] -> [* | bool]
word tb_undo_goto
    let tb k in
        tb tb_group_end
        tb __tb_nodes
        let all in
            0 all da_len for j in j all swap da_get dup 32 + @ k == if nip else drop end end
            all da_free
        end
        let target in
            target 0 == if 0 ret end
            # (its path up to the root)
            8 da_new
            let path in
                target while dup do path over da_push path! @ end drop
                # (back until the text is at a node on the path)
                begin
                    tb 56 + @
                    let here in
                        0 path da_len for j in j path swap da_get here == or end
                        if break end
                    end
                    tb tb_undo drop
                again
                # (then down the path, each node's redo child the next)
                tb 56 + @
                let here in
                    0 path da_len for j in j dup path swap da_get here == if nip else drop end end
                    let at in
                        at for
                            path r@ 1 - da_get
                            let kid in kid @ 24 + kid ! end
                            tb tb_redo drop
                        end
                    end
                end
                path da_free
            end
            1
        end
    end
end

# To the change made just before the one the text is at (dir -1) or just
# after it (1), on whichever branch (vi's g- and g+): 1, or 0 when there
# is none.
[*, tb:ptr | dir:int] -> [* | bool]
word tb_undo_step
    let tb d in
        tb tb_undo_seq
        tb __tb_nodes
        let cur all in
            -1 all da_len for j in
                j all swap da_get 32 + @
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

# The undo tree's leaves (the last change of each branch), oldest first:
# a dyn_arr to free of their numbers, depths (the changes from the root)
# and times, three cells each.
[* | tb:ptr] -> [* | own leaves:ptr]
word tb_undo_leaves
    dup __tb_nodes
    8 da_new
    let tb all out_ in
        all da_len for j in
            j all swap da_get
            let nd in
                tb nd __tb_kids 0 == nd @ 0 != and if
                    0 nd while dup @ do @ swap 1 + swap end drop
                    let depth in
                        # (in the numbers' order)
                        out_ da_len 3 /
                        let at in
                            while at 0 > and-if out_ at 1 - 3 * da_get nd 32 + @ > end do -1 at+! end
                            out_ at 3 * nd 32 + @ da_insert out_!
                            out_ at 3 * 1 + depth da_insert out_!
                            out_ at 3 * 2 + nd 40 + @ da_insert out_!
                        end
                    end
                end
            end
        end
        all da_free
        out_
    end
end

# The undo node the text is at: the parent of a group open with no change
# yet (which ends as no node).
[* | tb:ptr] -> [* | node:any]
word __tb_here
    let tb in
        tb 56 + @
        dup tb 72 + @ == if dup 16 + @ da_len 0 == if @ end end
    end
end

# 1 when the text is not the one last saved (or opened).
[* | tb:ptr] -> [* | bool]
word tb_modified? dup __tb_here swap 120 + @ != end

# The text as it is now counts as the one saved (tb_modified? is 0) without
# writing it: for a text that is no file's.
[* | tb:ptr] -> [*]
word tb_mark_saved dup 120 + swap __tb_here ! end

# ---------------------------------------------------------------------------
#  Marks and listeners
# ---------------------------------------------------------------------------

# A mark at pos (gravity 0: left, 1: right).
[*, tb:ptr, pos:int | gravity:int] -> [* | mark:ptr]
word tb_mark_new
    16 halloc
    let tb pos g m in
        m pos 0 max tb tb_len min !
        m 8 + g !
        tb 48 + dup @ m da_push !
        m
    end
end

[* | mark:ptr] -> [* | pos:any]
word tb_mark_pos @ end

[*, mark:ptr | pos:int] -> [*]
word tb_mark_set ! end

# Removes the mark from the buffer and frees it.
[*, tb:ptr | mark:ptr] -> [*]
word tb_mark_free
    let tb m in
        tb 48 + @ dup m da_find
        dup 0 >= if da_swap_remove 2drop else 2drop end
        m hfree
    end
end

# Calls the quotation q
# after each change; the buffer frees it.
[*, tb:ptr | q:(pos:int deleted_len:int ins:str -> )] -> [*]
word tb_listen
    let tb q in tb 80 + dup @ q da_push ! end
end

# ---------------------------------------------------------------------------
#  Searching
# ---------------------------------------------------------------------------

# Appends the last keep bytes (at most) of the string to the buffer tail,
# then cuts tail to its last keep bytes (win is scratch space).
[*, tail:ptr, win:ptr, addr:ptr, len:int | keep:int] -> [*]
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

# The first position from `from` on where the string is, or -1.  The
# pieces are searched where they are, with no copy of the text: only the
# bytes around a join of two pieces are copied, to find a match across it.
[*, tb:ptr, from:int, addr:ptr | len:int] -> [* | pos:any]
word tb_find
    let tb from a n in
        n 0 == if from ret end
        from 0 max from!
        tb 176 + @ if tb from a n __tb_big_find ret end
        n 64 + strbuf_new n 64 + strbuf_new 0
        let tail win at in
            tb __tb_npieces for i in
                tb i __tb_pget
                let p in
                    p 16 + @
                    let pl in
                        at pl + from > if
                            tb p __tb_ptext drop
                            from at - 0 max
                            let pa sk in
                                pa sk + pl sk -
                                let ra rl in
                                    # (a match across the join with the text before)
                                    tail strbuf_len 0 > if
                                        win strbuf_reset drop
                                        win tail strbuf_str strbuf_append drop
                                        win ra rl n 1 - min strbuf_append drop
                                        win strbuf_str a n _bytes_search
                                        dup 0 >= if
                                            at sk + tail strbuf_len - + tail strbuf_free win strbuf_free
                                            ret
                                        end
                                        drop
                                    end
                                    ra rl a n _bytes_search
                                    dup 0 >= if
                                        at sk + + tail strbuf_free win strbuf_free
                                        ret
                                    end
                                    drop
                                    # (the last n - 1 bytes of the text so far)
                                    n 1 > if tail win ra rl n 1 - __tb_keep_tail end
                                end
                            end
                        end
                        pl at+!
                    end
                end
            end
            tail strbuf_free win strbuf_free
            -1
        end
    end
end

# The text of piece i (an address of 0 past the last).
[*, i:int | tb:ptr] -> [*, addr:ptr | len:int]
word __tb_chunk
    let i tb in
        i tb __tb_npieces < if tb tb i __tb_pget __tb_ptext else 0 0 end
    end
end

# The first match of the compiled regex (regex.sl) from `from` on: its
# start and end, or -1 -1.  The pieces are searched where they are (a match
# may span their borders), the text is not copied.  One piece (as after
# opening a file) is searched as contiguous text, the quicker way; so is
# a small or an every-position search, after a copy.
[*, tb:ptr, from:int | re:ptr] -> [*, start:int | end:int]
word tb_regex_find
    let tb from re in
        tb 176 + @ if tb from tb tb_len re tb_regex_find_to ret end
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

# The buffer's file ("" for none).
[* | tb:ptr] -> [*, addr:ptr | len:int]
word tb_path dup 88 + @ dup if swap 96 + @ else nip 0 end end

# Sets the file the buffer saves to.
[*, tb:ptr, addr:ptr | len:int] -> [*]
word tb_set_path
    let tb a n in
        tb 88 + @ if tb 88 + @ tb 96 + @ str_free end
        a n str_copy tb 96 + swap ! tb 88 + swap !
        tb 104 + 0 ! tb 112 + -1 !
    end
end

# Sets the path the buffer's file goes by (the same file seen from another
# directory): what was known of the file kept.
[*, tb:ptr, addr:ptr | len:int] -> [*]
word tb_move_path
    let tb a n in
        tb 104 + @ tb 112 + @
        let mt sz in tb a n tb_set_path tb 104 + mt ! tb 112 + sz ! end
    end
end

# 1 when the file's mtime or size is not what it was when read or saved
# last (something else wrote it).
[* | tb:ptr] -> [* | bool]
word tb_changed_on_disk?
    let tb in
        tb 88 + @ 0 == if 0 ret end
        tb 88 + @ tb 96 + @ file_mtime_ns tb 104 + @ !=
        tb 88 + @ tb 96 + @ file_size tb 112 + @ != or
    end
end

# The file that is written for a path: what a symbolic link leads to, so that the link stays.
[*, path:ptr | len:int] -> [*, own path:ptr | len:int]
word __tb_target
    2dup is_symlink? if
        2dup realpath 0 == if 2swap 2drop ret end 2drop
    end
    str_copy
end

# Writes the text to the buffer's file (the one a symbolic link leads to): to a new file beside it,
# renamed over it, keeping its mode and (where it may) its owner; a new file gets
# 0644.  0 or a negative errno (-22 with no path).
[* | tb:ptr] -> [* | res:int]
word tb_save
    let tb in
        tb 88 + @ 0 == if -22 ret end
        tb 176 + @ if tb __tb_big_save ret end
        tb 88 + @ tb 96 + @ __tb_target
        let p pn in
            defer p pn str_free end
            p pn file_mode
            # (the owner, from the struct stat file_mode filled)
            dup 0 >= if _fs_stat_buf dup 28 + u32@ swap 32 + u32@ else -1 -1 end
            tb tb_text
            tb tb_crlf? if
                let ca cn in
                    cn ca cn 10 count_byte + strbuf_new
                    cn for j in j ca swap + u8@ dup 10 == if swap 13 strbuf_append_char swap end strbuf_append_char end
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

# ---------------------------------------------------------------------------
#  Texts of any size
# ---------------------------------------------------------------------------

# A buffer of the file, which may be larger than the memory (see the top): 0
# and a negative errno when there is no such file, when it is empty or no
# plain file (-22), or cannot be mapped (tb_open reads it then).  Lines that
# end in CR LF keep the CR in the text, but not in what tb_line_end and tb_line
# give (tb_crlf? is 1 when the first ones are so).
[*, path_addr:ptr | path_len:int] -> [*, own tb:ptr|0 | res:int]
word tb_open_large
    let p pn in
        p pn fl_open
        let f:FileLines res in
            res 0 < if 0 res ret end
            0 0 __tb_from
            let tb in
                tb 176 + f !
                tb f __tb_whole
                # (whether the lines of the first 64 KB end in CR LF)
                f fl_addr f fl_len 65536 min
                let a n in
                    a n fl_newlines let nl in
                        nl 0 > and-if a n __tb_crlfs nl == end if tb 136 + 1 ! tb 184 + 1 ! end
                    end
                end
                tb 88 + p pn str_copy >r ! r> tb 96 + swap !
                tb __tb_stat
                tb 0
            end
        end
    end
end

# The text is the file as it is mapped, one piece.
[*, tb:ptr | f:FileLines] -> [*]
word __tb_whole
    let tb f in
        tb 24 + @ da_len for i in tb 24 + @ i da_get hfree end
        tb 24 + @ da_clear drop
        tb f fl_addr ! tb 8 + f fl_len ! tb 32 + f fl_len !
        tb 40 + f fl_last_line !
        tb 24 + dup @ 0 0 f fl_len f fl_last_line __tb_piece da_push !
        tb 152 + 0 !
    end
end

# Whether the text is one of tb_open_large.
[* | tb:ptr] -> [* | bool]
word tb_large? 176 + @ 0 != end

# The lines of the file (file_lines.sl), 0 for another text.
[* | tb:ptr] -> [* | f:FileLines|0]
word tb_file_lines 176 + @ as FileLines end

# Whether tb_settle would change line numbers.
[* | tb:ptr] -> [* | bool]
word tb_unsettled? 176 + @ dup if fl_unsettled? end end

# The line numbers of a large text made again for what was counted since (see
# the top): whether some changed.  No line number from before is right after it.
[* | tb:ptr] -> [* | changed:bool]
word tb_settle
    let tb in
        tb tb_unsettled? not if 0 ret end
        tb 176 + @ fl_settle drop
        0 tb __tb_npieces for i in
            tb i __tb_pget
            let p in
                p @ 0 == if p 24 + tb p 8 + @ p 16 + @ __tb_orig_nl ! end
                p 24 + @ +
            end
        end
        tb 40 + swap !
        tb 152 + 0 !
        1
    end
end

# Whether the line that starts at pos goes on from the one before: no
# newline ends that one (a line of a large text longer than 64 KB).
[*, tb:ptr | pos:int] -> [* | bool]
word tb_soft?
    let tb pos in
        tb 176 + @ 0 == pos 0 <= or if 0 ret end
        tb pos 1 - tb_byte 10 !=
    end
end

# The bytes of the file counted from its start on, and all there are.
[* | tb:ptr] -> [*, counted:int | all_:int]
word tb_counted
    let tb in
        tb 176 + @ dup if dup fl_counted swap fl_len else drop tb tb_len dup end
    end
end

# So many bytes more of a large text's file counted: whether there is more to
# count.  Its numbers stay (tb_settle).
[*, tb:ptr | bytes:int] -> [* | more:bool]
word tb_count_more swap 176 + @ dup if swap fl_count else nip end end

# The line pos is on (from 0), its true number: -1 when not all before it was
# counted yet.
[*, tb:ptr | pos:int] -> [* | line:int]
word tb_true_line
    let tb pos in
        tb 176 + @
        let f in
            f 0 == if tb pos tb_line_of ret end
            0 0
            let at n in
                tb __tb_npieces for i in
                    tb i __tb_pget
                    let p in
                        pos at - 0 max p 16 + @ min
                        let k in
                            p @ if tb p k __tb_pnl n+! elif k 0 > if
                                f p 8 + @ k + fl_true f p 8 + @ fl_true
                                let e s in
                                    e 0 < s 0 < or if -1 ret end
                                    e s - n+!
                                end
                            end
                            p 16 + @ at+!
                            at pos >= if n ret end
                        end
                    end
                end
                n
            end
        end
    end
end

# Where the line with the true number starts (from 0), what is before it
# counted when it was not: -1 when there are not so many lines, -2 when
# fl_on_wait's word stopped it.
[*, tb:ptr | line:int] -> [* | pos:int]
word tb_true_start
    let tb k in
        tb 176 + @
        let f in
            k 0 <= if 0 ret end
            f 0 == if k tb tb_line_count >= if -1 else tb k tb_line_start end ret end
            0
            let at in
                tb __tb_npieces for i in
                    tb i __tb_pget
                    let p in
                        p @ if
                            tb p p 16 + @ __tb_pnl
                            let n in
                                k n <= if tb p __tb_ptext k __tb_nth_nl at + ret end
                                n neg k+!
                            end
                        else
                            f p 8 + @ __tb_count_to not if -2 ret end
                            f p 8 + @ fl_true
                            let s in
                                f s k + fl_true_start
                                dup -2 == if ret end
                                dup 0 >= over p 8 + @ p 16 + @ + <= and if p 8 + @ - at + ret end
                                drop
                                f p 8 + @ p 16 + @ + fl_true s - neg k+!
                            end
                        end
                        p 16 + @ at+!
                    end
                end
                -1
            end
        end
    end
end

# The file counted up to pos: 0 when it was stopped.
[*, f:FileLines | pos:int] -> [* | ok:bool]
word __tb_count_to
    let f pos in
        while f pos fl_true 0 < do
            f 4194304 fl_count drop
            f fl_counted f fl_len fl_wait if 0 ret end
        end
        1
    end
end

# Whether a part of the text is gone: its file, which is mapped, was cut
# shorter by another program (map_guard.sl).
[* | tb:ptr] -> [* | bool]
word tb_cut?
    let tb in
        tb 176 + @ if tb 176 + @ fl_changed? 2 == ret end
        tb 144 + @ if tb @ map_cut? else 0 end
    end
end

# The parts of the text between the positions, where they are: addresses and
# lengths (a dyn_arr).
[*, tb:ptr, from:int | to:int] -> [* | parts:ptr]
word __tb_parts
    8 da_new
    let tb from to parts in
        from to < if
            tb from __tb_piece_at
            let i at in
                while at to < i tb __tb_npieces < and do
                    tb tb i __tb_pget __tb_ptext
                    let a n in
                        from at - 0 max to at - n min
                        let s e in
                            e s > if parts a s + da_push e s - da_push parts! end
                        end
                        n at+!
                    end
                    1 i+!
                end
            end
        end
        parts
    end
end

const __TB_AROUND 4096          # what a search sees before its start
const __TB_AHEAD 1048576        # ... and after the part it searches
const __TB_PART 16777216        # the largest part searched at once

# regex_search_from between two places of the text: where the match is, -1 -1
# for none.  cut 1: it goes up to the part's end, where the text goes on.
[*, tb:ptr, re:ptr, from:int, start:int | to:int] -> [*, s:int | e:int]
word __tb_match_in
    let tb re from start to in
        tb from to __tb_parts
        let parts in
            parts da_len 2 == if
                re parts 0 da_get parts 1 da_get start from - regex_search_from
            else
                re parts da_data parts da_len 2 / start from - regex_search_pieces
            end
            parts da_free
            if re 0 regex_group from + swap from + swap else -1 -1 end
        end
    end
end

# The first match of the regex from `from` on that starts before `to`: -1 -1
# for none, or when fl_on_wait's word stopped the search.  The text of a file
# of any size is searched in parts and what was searched is let go; a match is
# seen whole when it is no longer than 1 MB.
[*, tb:ptr, from:int, to:int | re:ptr] -> [*, start:int | end:int]
word tb_regex_find_to
    let tb from to re in
        from 0 max from! to tb tb_len min to!
        65536 from
        let part first in
            begin
                from part + __TB_AHEAD + tb tb_len min
                let end_ in
                    tb re from __TB_AROUND - 0 max from end_ __tb_match_in
                    let s e in
                        s 0 >= if
                            s to > if -1 -1 ret end
                            # (up to where the bytes looked at end: once more from there)
                            e end_ == end_ tb tb_len < and s from > and if s from! continue end
                            s e ret
                        end
                    end
                    end_ tb tb_len == from part + to > or if -1 -1 ret end
                    tb from part __tb_passed
                    part from+!
                end
                part 4 * __TB_PART min part!
                part 4194304 >= and-if from first - to first - fl_wait end if -1 -1 ret end
            again
        end
    end
end

# The bytes a long search has passed let go: they stay in the system's
# cache, but for a file of half the memory.
[*, tb:ptr, from:int | len:int] -> [*]
word __tb_passed
    let tb from n in
        tb 176 + @ 0 == n 1048576 < or if ret end
        tb from __tb_piece_at
        let i at in
            tb i __tb_pget
            let p in
                p @ if ret end
                tb 176 + @ p 8 + @ from at - + n p 16 + @ from at - - min fl_let_go
            end
        end
    end
end

# The last match of the regex that starts before limit, -1 -1 for none (or
# stopped, as tb_regex_find_to).  Each line's matches are taken from its start on.
[*, tb:ptr, limit:int | re:ptr] -> [*, start:int | end:int]
word tb_regex_find_back
    let tb limit re in
        limit tb tb_len 1 + min limit!
        # (the line limit is on: to its end)
        65536 limit tb limit tb tb_len min __tb_line_after -1 -1
        let part top end_ bs be in
            begin
                top 0 <= if -1 -1 ret end
                tb top part - __tb_line_near
                let from in
                    from
                    let at in
                        begin
                            at end_ > at limit >= or if break end
                            tb re from at end_ __tb_match_in
                            let s e in
                                s 0 < s limit >= or if break end
                                s bs! e be!
                                # (on from its end, or the next line's start when it goes past that)
                                tb s __tb_line_after let nl in e s 1 + max nl min at! end
                                # (at the text's end)
                                at s <= if break end
                            end
                        again
                    end
                    bs 0 >= if bs be ret end
                    tb from top from - __tb_passed
                    from top! from end_! from limit min limit!
                end
                part 4 * __TB_PART min part!
                part 4194304 >= and-if tb tb_len top - tb tb_len fl_wait end if -1 -1 ret end
            again
        end
    end
end

# The start of the line after the one pos is on, found by its newline alone
# (200 KB on at most; the text's end).
[*, tb:ptr | pos:int] -> [* | pos:int]
word __tb_line_after
    let tb pos in
        pos 200000 + tb tb_len min
        let end_ in
            tb pos end_ __tb_parts
            let parts in
                pos
                parts da_len 2 / for i in
                    parts i 2 * da_get parts i 2 * 1 + da_get
                    let a n in
                        a n 10 index_of_byte
                        dup 0 >= if + 1 + parts da_free ret end
                        drop n +
                    end
                end
                parts da_free
            end
        end
    end
end

# The start of the line pos is on, found by the newline before it alone
# (200 KB back at most, there the start of a character).
[*, tb:ptr | pos:int] -> [* | pos:int]
word __tb_line_near
    let tb pos in
        pos 0 <= if 0 ret end
        pos 200000 - 0 max
        let from in
            tb from pos from - tb_slice
            let a n in
                a n 10 last_index_of_byte
                a n str_free
                dup 0 >= if from + 1 + ret end drop
            end
            from while dup 0 > over from 4 - > and and-if tb over tb_byte 192 band 128 == end do 1 - end
        end
    end
end

# tb_find in a large text.
[*, tb:ptr, from:int, addr:ptr | len:int] -> [* | pos:int]
word __tb_big_find
    let tb from a n in
        65536 from
        let part first in
            begin
                from part + n 1 - + tb tb_len min
                let end_ in
                    tb from end_ __tb_parts
                    let parts in
                        parts da_len 2 == if
                            parts 0 da_get parts 1 da_get a n _bytes_search
                        elif parts da_len 0 == if -1 else
                            # (across changes: a copy of this part)
                            tb from end_ from - tb_slice let ta tn in ta tn a n _bytes_search ta tn str_free end
                        end
                        parts da_free
                    end
                    dup 0 >= if from + ret end drop
                    end_ tb tb_len == if -1 ret end
                    tb from part __tb_passed
                    part from+!
                end
                part 4 * __TB_PART min part!
                part 4194304 >= and-if from first - tb tb_len first - fl_wait end if -1 ret end
            again
        end
    end
end

# ---------------------------------------------------------------------------
#  Saving a text of any size
# ---------------------------------------------------------------------------

# The bytes to the descriptor in parts: 0 or a negative errno (-4 when
# fl_on_wait's word stopped it).  done: the bytes before these, all_: of all.
[*, fd:Fd, addr:ptr, len:int, done:int | all_:int] -> [* | res:int]
word __tb_write_part
    let fd a n done all_ in
        0 let o in
            while o n < do
                n o - 8388608 min
                let k in
                    fd a o + k write_all
                    dup k != if dup 0 >= if drop -5 end ret end drop
                    k o+!
                    # (what is written goes to the disk as it comes, not all at the end)
                    done o + 268435456 % 8388608 < done o + 268435456 > and if fd syscall.fdatasync drop end
                end
                n 8388608 > and-if done o + all_ fl_wait end if -4 ret end
            end
        end
        0
    end
end

# A piece of the file to the descriptor: what the file has as a hole becomes
# one.
[*, fd:Fd, f:FileLines, start:int, len:int, done:int | all_:int] -> [* | res:int]
word __tb_write_orig
    let fd f st n done all_ in
        st n +
        let end_ in
            st
            let at in
                while at end_ < do
                    # (SEEK_DATA 3, SEEK_HOLE 4; a file system without them: all is data)
                    f fl_fd at 3 syscall.lseek
                    dup -6 == if drop end_ elif dup 0 < if drop at end
                    end_ min at max
                    let data in
                        data at > if fd data at - 1 syscall.lseek dup 0 < if ret end drop end
                        data end_ >= if break end
                        f fl_fd data 4 syscall.lseek dup data <= if drop end_ end end_ min
                        let hole in
                            fd f fl_addr data + hole data - done data st - + all_ __tb_write_part ?ret drop
                            f data hole data - fl_let_go
                            hole at!
                        end
                    end
                end
            end
        end
        0
    end
end

# The text of a large buffer to the path, in parts: to a new file beside it,
# renamed over it when it is whole.  0 or a negative errno: -28 when the disk
# has no room for it (asked before), -116 when the file the text is from was
# changed or cut meanwhile, -4 when it was stopped.
[*, tb:ptr, path:ptr, path_len:int, mode:int, uid:int | gid:int] -> [* | res:int]
word __tb_big_write
    let tb p pn mode uid gid in
        tb 176 + @
        let f in
            p pn 47 index_of_byte 0 < if "./" p pn str_cat else p pn str_copy end
            2dup ".tmp-" str_cat 2swap str_free
            2dup temp_file >r 2swap str_free r>
            let t tn fd in
                fd 0 < if fd else
                    tb fd __tb_big_out
                    dup 0 == if drop fd tb tb_len syscall.ftruncate end
                    dup 0 == if drop fd syscall.fsync end
                    # (the text was what the file had all the time)
                    dup 0 == f fl_changed? 2 == and if drop -116 end
                    dup 0 == if
                        uid 0 >= if fd uid gid syscall.fchown drop end
                        drop fd mode syscall.fchmod
                    end
                    fd syscall.close drop
                    dup 0 == if drop t tn p pn rename end
                    dup 0 < if t tn unlink drop end
                end
                t tn str_free
            end
        end
    end
end

# The pieces to the descriptor of a new file.
[*, tb:ptr | fd:Fd] -> [* | res:int]
word __tb_big_out
    let tb fd in
        tb 176 + @
        let f in
            # (room: the bytes the file has on the disk, and what was put in)
            120 alloc
            let st in
                st 120 memzero
                fd st syscall.fstatfs drop
                st 8 + @ st 32 + @ *
                st 120 free
            end
            f fl_fd _fs_stat_buf syscall.fstat drop _fs_stat_buf 64 + @ 512 * f fl_len min
            tb __tb_npieces for i in tb i __tb_pget dup @ if 16 + @ + else drop end end
            < if -28 ret end
            0
            let done in
                tb __tb_npieces for i in
                    tb i __tb_pget
                    let q in
                        q @ if fd tb q __tb_ptext done tb tb_len __tb_write_part
                        else fd f q 8 + @ q 16 + @ done tb tb_len __tb_write_orig end
                        ?ret drop
                        q 16 + @ done+!
                    end
                end
            end
            0
        end
    end
end

# In a large text whose lines end in CR LF: a CR put before each newline that
# changes added without one, as a part of the last change.  tb_save and
# tb_save_copy do it; another text stays as it is.
[* | tb:ptr] -> [*]
word tb_add_crs
    let tb in
        tb 184 + @ not if ret end
        tb tb_group_end
        tb __tb_bare_lfs
        let at in
            at da_len if
                # (from the last: the places before it stay)
                tb tb_group_begin
                at da_len for tb at r@ 1 - da_get "\r" tb_insert end
                tb tb_group_end
                tb tb_undo_join drop
            end
            at da_free
        end
    end
end

# The newlines that changes left with no CR before them (a dyn_arr of places).
[* | tb:ptr] -> [* | places:ptr]
word __tb_bare_lfs
    8 da_new
    let tb out_ in
        tb __tb_index
        tb __tb_npieces for i in
            tb i __tb_pget tb 160 + @ i da_get
            let p at in
                p @ if
                    tb p __tb_ptext 0
                    let a n o in
                        begin
                            a o + n o - 10 index_of_byte dup 0 < if drop break end
                            o + o!
                            o if a o + 1 - u8@ else tb at 1 - tb_byte end 13 != if out_ at o + da_push out_! end
                            1 o+!
                        again
                    end
                # (the file's own newline whose CR was deleted)
                elif p 16 + @ 0 > at 0 > and and-if tb at tb_byte 10 == tb at 1 - tb_byte 13 != and end if
                    out_ at da_push out_!
                end
            end
        end
        out_
    end
end

# tb_save for a large text.  The new file is mapped then in place of the one
# before, whose room on the disk is free again.
[* | tb:ptr] -> [* | res:int]
word __tb_big_save
    let tb in
        tb tb_cut? if -116 ret end
        tb tb_add_crs
        tb tb_path __tb_target
        let p pn in
            defer p pn str_free end
            p pn file_mode
            dup 0 >= if 4095 band _fs_stat_buf 28 + u32@ _fs_stat_buf 32 + u32@ else drop 420 -1 -1 end
            let mode uid gid in tb p pn mode uid gid __tb_big_write ?ret drop end
            tb __tb_here
            let here in
                p pn fl_open
                let f res in
                    # (as good as never: the file just written cannot be read; the text goes on with the one before)
                    res 0 == if
                        tb 176 + @ fl_close
                        tb 176 + f !
                        tb f __tb_whole
                        tb 16 + @ strbuf_reset drop
                    end
                end
                tb __tb_stat
                tb 120 + here !
            end
            0
        end
    end
end

# The text written to another file, as tb_save writes its own (its mode kept, a
# new one 0644), the buffer as it is: 0 or a negative errno.
[*, tb:ptr, path_addr:ptr | path_len:int] -> [* | res:int]
word tb_save_copy
    __tb_target
    let tb p pn in
        defer p pn str_free end
        p pn file_mode dup 0 < if drop 420 else 4095 band end
        let mode in
            tb tb_large? if
                tb tb_cut? if -116 ret end
                tb tb_add_crs
                tb p pn mode -1 -1 __tb_big_write ret
            end
            tb tb_text
            let t tn in p pn t tn file_write_atomic t tn str_free end
            ?ret drop
            p pn mode chmod
        end
    end
end
