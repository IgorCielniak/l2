# text - a text buffer for an editor: a piece table with lines, marks,
# an undo tree and a stream of its changes
#
#   "notes.txt" tb_open drop                 # tb (and 0 or an error)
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
# every insertion adds to, so an edit keeps no copy of the text.  The pieces
# are a tree that knows the bytes and newlines under each of them, and the
# places of each string's newlines are kept (of the original as far as they
# were asked for): an edit, line -> position and position -> line cost
# O(log pieces + log lines).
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
# Buffer layout (208 bytes):
#   [tb +  0] the original text      [tb +  8] its length
#   [tb + 16] the append buffer (a strbuf)
#   [tb + 24] the pieces: their tree's root, 0 for an empty text
#   [tb + 32] the length             [tb + 40] the newlines
#   [tb + 48] the marks: the first block of them, or 0
#   [tb + 56] the undo node it is at
#   [tb + 64] the undo tree's root   [tb + 72] the open group's node, or 0
#   [tb + 80] the listeners (a dyn_arr of quotations)
#   [tb + 88] the path (a string), 0 for none   [tb + 96] its length
#   [tb + 104] the file's mtime (ns) when read or saved   [tb + 112] its size
#   [tb + 120] the undo node saved last (0: the root, when opened)
#   [tb + 128] where the original's newlines are, as far as known (a dyn_arr)
#   [tb + 136] 1 when the file's lines end in CR LF (tb_save writes them so)
#   [tb + 144] the length of the original text when it is a mapping of the
#              file (a large file is mapped, not read), else 0
#   [tb + 152] how many of the original's bytes were looked through for them
#   [tb + 160] where the append buffer's newlines are (a dyn_arr)
#   [tb + 168] the undo nodes in the order of their numbers, the root first
#              (a dyn_arr)
#   [tb + 176] the lines of the file (a FileLines of file_lines.sl) for a
#              text from tb_open_large, whose original text is its mapping; 0
#   [tb + 184] 1: the lines of such a text end in CR LF, and the CRs are in it
#   [tb + 192] the marks not in use: the first of them, or 0
#   [tb + 200] the piece a regex search was given last
# Piece (80 bytes), a node of a splay tree in the text's order: [+0] the pieces
#   before it that are under it (their root, 0: none), [+8] those after it,
#   [+16] its length, [+24] its newlines, [+32] the bytes and [+40] the
#   newlines of the pieces at [+0], [+48] the piece it is under, [+56] 0 the
#   original, 1 the append buffer, [+64] where it starts there, [+72] the
#   newlines before it there.  The length and newlines change only at the root.
# Marks are in blocks: [+0] the next block, [+8] how many of its marks were
#   given out, [+16] the marks.  A mark (16 bytes): [+0] position, [+8]
#   gravity; of one not in use the least number and the next such mark.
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

[*, src:int, start:int, len:int, nl:int | before:int] -> [* | piece:ptr]
word __tb_piece
    80 halloc
    let s st n nl nf p in
        p 0 ! p 8 + 0 ! p 16 + n ! p 24 + nl ! p 32 + 0 ! p 40 + 0 ! p 48 + 0 !
        p 56 + s ! p 64 + st ! p 72 + nf !
        p
    end
end

# The piece's text.
[*, tb:ptr | piece:ptr] -> [*, addr:ptr | len:int]
word __tb_ptext
    let tb p in
        p 56 + @ if tb 16 + @ strbuf_data else tb @ end
        p 64 + @ + p 16 + @
    end
end

# The piece put in the place of the one it is under, which goes under it.
[* | piece:ptr] -> [*]
word __tb_rotate
    dup 48 + @ dup 48 + @ let x p g in
        p @ x == if
            x 8 + @ dup p swap ! dup if 48 + p ! else drop end
            x 8 + p !
            # (no longer before p: x and what is before x)
            p 32 + x 32 + @ x 16 + @ + neg +!
            p 40 + x 40 + @ x 24 + @ + neg +!
        else
            x @ dup p 8 + swap ! dup if 48 + p ! else drop end
            x p !
            x 32 + p 32 + @ p 16 + @ + +!
            x 40 + p 40 + @ p 24 + @ + +!
        end
        p 48 + x ! x 48 + g !
        g if g g @ p == if 0 else 8 end + x ! end
    end
end

# The piece made its tree's root, those it was under on the way brought nearer.
[* | piece:ptr] -> [*]
word __tb_splay
    let x in
        while x 48 + @ do
            x 48 + @ dup 48 + @ let p g in
                g if
                    g @ p == p @ x == == if p else x end __tb_rotate
                end
                x __tb_rotate
            end
        end
    end
end

# The piece made the root of the text's tree.
[*, tb:ptr | piece:ptr] -> [*]
word __tb_root
    let tb p in p 48 + @ if p __tb_splay tb 24 + p ! end end
end

const __TB_DEEP 24              # steps to a piece after which it is made the root

# The way from the root down to the piece with byte x (d 0) or newline x (d 8),
# both from 0, which there must be: the piece, the byte's or newline's number
# in it, how many of the other are before the piece, and the steps.
[*, root:ptr:rsi, x:int:rdx | d:int:rcx] -> [*, piece:ptr:rsi, rest:int:rdx, before:int:rdi | steps:int:r8]
:asm __tb_down {
    xor edi, edi
    xor r8d, r8d
    jmp .look
.before:
    mov rsi, [rsi]
.step:
    inc r8
.look:
    mov rax, [rsi + rcx + 32]
    cmp rdx, rax
    jl .before
    sub rdx, rax
    mov rax, rsi
    sub rax, rcx
    add rdi, [rax + 40]
    mov r9, [rsi + rcx + 16]
    cmp rdx, r9
    jl .done
    sub rdx, r9
    add rdi, [rax + 24]
    mov rsi, [rsi + 8]
    jmp .step
.done:
}
;

# The piece with byte or newline x of the text, as __tb_down.
[*, tb:ptr, x:int | d:int] -> [*, piece:ptr, rest:int | before:int]
word __tb_seek
    let tb x d in
        tb 24 + @ x d __tb_down
        __TB_DEEP > if let p rest before in tb p __tb_root p rest before end end
    end
end

# The first piece of the text, 0 for none.
[* | tb:ptr] -> [* | piece:ptr|0]
word __tb_first 24 + @ dup if while dup @ dup do nip end drop end end

# The piece after it, 0 for the last.
[*, tb:ptr | piece:ptr] -> [* | piece:ptr|0]
word __tb_next
    dup 8 + @ 0 let tb p q steps in
        q if
            while q @ do q @ q! 1 steps+! end
        else
            while p 48 + @ q! q and-if q 8 + @ p == end do q p! 1 steps+! end
        end
        q and-if steps __TB_DEEP > end if tb q __tb_root end
        q
    end
end

# Frees the piece and all under it.
[* | piece:ptr|0] -> [*]
word __tb_free_pieces
    let p in
        while p do
            p @ if
                p @ p 0 ! p!
            elif p 8 + @ if
                p 8 + @ p 8 + 0 ! p!
            else
                p 48 + @ p hfree p!
            end
        end
    end
end

# ---------------------------------------------------------------------------
#  Newlines
# ---------------------------------------------------------------------------

# The places of the newlines among the bytes, each with base added, put at out:
# the address after them.
[*, addr:ptr:rsi, len:int:rcx, base:int:rdx | out:ptr:rdi] -> [* | end:ptr:rdi]
:asm __tb_put_nl {
    mov eax, 0x0a0a0a0a
    movd xmm1, eax
    pshufd xmm1, xmm1, 0
    sub rcx, 16
    jl .tail
.block:
    movdqu xmm0, [rsi]
    pcmpeqb xmm0, xmm1
    pmovmskb eax, xmm0
    test eax, eax
    jz .next
.bit:
    bsf r8d, eax
    add r8, rdx
    mov [rdi], r8
    add rdi, 8
    lea r8d, [rax - 1]
    and eax, r8d
    jnz .bit
.next:
    add rsi, 16
    add rdx, 16
    sub rcx, 16
    jge .block
.tail:
    add rcx, 16
    jz .done
.byte:
    cmp byte [rsi], 10
    jne .not
    mov [rdi], rdx
    add rdi, 8
.not:
    inc rsi
    inc rdx
    dec rcx
    jnz .byte
.done:
}
;

# The first index from lo on whose element is x or more, hi when there is none.
[*, arr:List(int):rsi, lo:int:rax, hi:int:rcx | x:int:rdx] -> [* | i:int:rax]
:asm __tb_lower {
    mov rsi, [rsi + 16]
    sub rcx, rax                   ; how many are left
    jle .done
.half:
    cmp rcx, 1
    je .last
    mov rdi, rcx
    shr rdi, 1
    lea r8, [rax + rdi]
    cmp [rsi + r8*8 - 8], rdx
    cmovl rax, r8
    sub rcx, rdi
    jmp .half
.last:
    cmp [rsi + rax*8], rdx
    setl cl
    movzx ecx, cl
    add rax, rcx
.done:
}
;

# The newlines of n bytes put on the list, the first byte's place base.
[*, own nls:List(int), addr:ptr, n:int | base:int] -> [* | own nls:List(int)]
word __tb_add_nl
    let nls a n base in
        a n fl_newlines dup if
            nls da_len + let k in
                k nls da_cap > if nls k nls da_cap 2 * max da_reserve nls! end
                a n base nls da_data nls da_len cells + __tb_put_nl drop
                nls k !
            end
        else drop end
        nls
    end
end

# The original's newlines known through its byte n, and through its newline k
# (from 1; to its end when it has fewer, as when another program changed the
# file that is mapped).
[*, tb:ptr, n:int | k:int] -> [*]
word __tb_know
    let tb n k in
        while tb 152 + @ n < tb 128 + @ da_len k < or tb 152 + @ tb 8 + @ < and do
            tb 8 + @ tb 152 + @ - 65536 min let part in
                tb 128 + tb 128 + @ tb @ tb 152 + @ + part tb 152 + @ __tb_add_nl !
                tb 152 + part +!
            end
        end
    end
end

# The line breaks in the original text's bytes (with those that are not in
# the file, for a large one).
[*, tb:ptr, start:int | len:int] -> [* | n:int]
word __tb_orig_nl
    let tb st n in
        tb 176 + @ let f in f st n + fl_line_of f st fl_line_of - end
    end
end

# The line breaks in the first k bytes of the piece.
[*, tb:ptr, piece:ptr | k:int] -> [* | n:int]
word __tb_pnl
    let tb p k in
        p 56 + @ if
            tb 160 + @
        else
            tb 176 + @ if tb p 64 + @ k __tb_orig_nl ret end
            tb p 64 + @ k + 0 __tb_know
            tb 128 + @
        end
        let nls in nls p 72 + @ dup p 24 + @ + nls da_len min p 64 + @ k + __tb_lower p 72 + @ - end
    end
end

# Where in its string newline i of the piece's string is (from 0, which it has);
# not for the original of a large text.
[*, tb:ptr, piece:ptr | i:int] -> [* | at:int]
word __tb_nl_at
    let tb p i in
        p 56 + @ if
            tb 160 + @
        else
            i tb 128 + @ da_len >= if
                tb 0 i 1 + __tb_know
                i tb 128 + @ da_len >= if tb 8 + @ 1 - ret end
            end
            tb 128 + @
        end
        i da_get
    end
end

# The piece, the tree's root, cut in two after its first k bytes, where it has
# more: the second part, which is the root then.
[*, tb:ptr, piece:ptr | k:int] -> [* | piece:ptr]
word __tb_split
    let tb p k in
        tb p k __tb_pnl
        let lnl in
            p 56 + @ p 64 + @ k + p 16 + @ k - p 24 + @ lnl - p 72 + @ lnl + __tb_piece
            let q in
                p 16 + k ! p 24 + lnl !
                p 8 + @ dup q 8 + swap ! dup if 48 + q ! else drop end
                p 8 + 0 !
                q p ! p 48 + q !
                q 32 + p 32 + @ k + ! q 40 + p 40 + @ lnl + !
                tb 24 + q !
                q
            end
        end
    end
end

# The piece that starts at pos made the root, split from the one pos is in (0
# for the end of the text).
[*, tb:ptr | pos:int] -> [* | piece:ptr|0]
word __tb_cut
    let tb pos in
        pos tb tb_len >= if 0 ret end
        tb pos 0 __tb_seek drop
        let p k in
            tb p __tb_root
            k if tb p k __tb_split else p end
        end
    end
end

# ---------------------------------------------------------------------------
#  Making and freeing
# ---------------------------------------------------------------------------

# A new undo node under parent (0: the root), with that number.
[*, tb:ptr, parent:ptr | number:int] -> [* | node:ptr]
word __tb_node
    48 halloc
    let tb parent number n in
        n parent !
        n 8 + 4 da_new !
        n 16 + 4 da_new !
        n 24 + 0 !
        n 32 + number !
        n 40 + realtime drop !
        tb 168 + dup @ n da_push !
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
    208 halloc
    let a n tb in
        tb 208 memzero
        tb a !
        tb 8 + n !
        tb 16 + 64 strbuf_new !
        a n fl_newlines
        let nl in
            n 0 > if tb 24 + 0 0 n nl 0 __tb_piece ! end
            tb 40 + nl !
        end
        tb 32 + n !
        tb 128 + 4 da_new !
        tb 160 + 4 da_new !
        tb 168 + 4 da_new !
        tb 0 0 __tb_node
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
        tb 88 + @ tb 96 + @ file_mtime_ns ignore tb 104 + swap !
        tb 88 + @ tb 96 + @ file_size ignore tb 112 + swap !
    end
end

# How many of the text's lines end with CR LF.
[*, a:ptr | n:int] -> [* | count:int]
word __tb_crlfs
    0 0 let a n count at in
        begin
            a at + n at - 10 index_of_byte dup 0 < if drop count ret end
            at + at!
            at and-if a at + 1 - u8@ 13 == end if 1 count+! end
            1 at+!
        again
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
            n nl - 1 + halloc dup 0
            let out to at in
                # (each line but its CR, then the last one, which has no LF)
                nl for
                    a at + n at - 10 index_of_byte let k in
                        to a at + k 1 - memcpy + 10 u8!
                        k to+! k 1 + at+!
                    end
                end
                to a at + n at - memcpy + 0 u8!
                a n str_free
                out n nl - 1
            end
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
        p pn file_size ignore
        dup __TB_MAP_MIN < if drop 0 0 ret end
        p pn O_RDONLY O_CLOEXEC bor 0 open_file if 2drop 0 0 ret end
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

# A buffer of the file, and an error.  When there is no file the buffer is
# empty, the error is -ENOENT and saving creates the file.  A file whose every line
# ends in CR LF is read without the CRs (tb_crlf?).  A large file whose
# lines do not end in CR LF is mapped, not read: opening costs no copy of
# it and the text is paged in as it is used.
[*, path_addr:ptr | path_len:int] -> [*, tb:ptr | err:Err]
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
                let a n err in
                    err if tb_new else a n __tb_crlf >r __tb_from dup r> tb_set_crlf end
                    err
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

# Frees the undo nodes.
[* | nodes:ptr] -> [*]
word __tb_free_nodes
    let nodes in
        nodes da_len for j in
            nodes j da_get let n in n 8 + @ da_free n __tb_free_edits n hfree end
        end
        nodes da_free
    end
end

# Frees the buffer, its undo tree, its listeners (with qfree) and its
# marks.
[* | own tb:ptr] -> [*]
word tb_free
    let tb in
        tb 24 + @ __tb_free_pieces
        tb 48 + @ while dup do dup @ swap hfree end drop
        tb 80 + @ dup da_len for j in j over swap da_get qfree end da_free
        tb 128 + @ da_free tb 160 + @ da_free
        tb 168 + @ __tb_free_nodes
        tb 176 + @ if tb 176 + @ fl_close
        elif tb 144 + @ if tb @ map_unwatch tb @ tb 144 + @ syscall.munmap drop
        else tb @ tb 8 + @ str_free end
        tb 16 + @ strbuf_free
        tb 88 + @ if tb 88 + @ tb 96 + @ str_free end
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
    0 let tb pos n out got in
        n 0 > pos tb tb_len < and if
            # (k: the bytes of the piece before pos, of the first one)
            tb pos 0 __tb_seek drop let p k in
                begin
                    p 16 + @ k - n got - min let take in
                        out got + tb p __tb_ptext drop k + take memcpy 2drop
                        take got+!
                    end
                    got n >= if break end
                    tb p __tb_next p! 0 k!
                    p not if break end
                again
            end
        end
        out got + 0 u8!
        got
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
        tb pos 0 __tb_seek drop
        let p k in tb p __tb_ptext drop k + u8@ end
    end
end

# Where the line starts (the end of the text for a line past the last).
[*, tb:ptr | line:int] -> [* | pos:any]
word tb_line_start
    let tb line in
        line 0 <= if 0 ret end
        tb 176 + @ if tb line __tb_big_start drop ret end
        line tb 40 + @ > if tb tb_len ret end
        # (after newline line - 1)
        tb line 1 - 8 __tb_seek
        let p j at in tb p p 72 + @ j + __tb_nl_at 1 + p 64 + @ - at + end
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
                tb v 1 - 8 __tb_seek swap 1 +
                let p at k in
                    p 56 + @ if at tb p __tb_ptext k __tb_nth_nl + v ret end
                    f p 64 + @ fl_line_of k +
                    let fv in
                        f fv fl_need
                        let skip in
                            skip 0 == if
                                f fv fl_start p 64 + @ - 0 max p 16 + @ min at + v ret
                            end
                            skip v+!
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

# The line pos is on.
[*, tb:ptr | pos:int] -> [* | line:any]
word tb_line_of
    let tb pos in
        pos tb tb_len >= if tb 40 + @ ret end
        pos 0 < if 0 ret end
        tb pos 0 __tb_seek
        let p k nl in tb p k __tb_pnl nl + end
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
        line 0 > line tb 40 + @ < and and-if tb 176 + @ 0 == end if
            tb line 1 - 8 __tb_seek drop
            let p j in
                j 1 + p 24 + @ < if
                    # (both its newlines in one piece: the text is between them)
                    p 72 + @ j + let i in
                        tb p i 1 + __tb_nl_at tb p i __tb_nl_at 1 + let e s in
                            p 56 + @ if tb 16 + @ strbuf_data else tb @ end s + e s - str_copy ret
                        end
                    end
                end
            end
        end
        tb line tb_line_start
        tb line tb_line_end over -
        tb -rot tb_slice
    end
end

# ---------------------------------------------------------------------------
#  Changing: the edits themselves
# ---------------------------------------------------------------------------

# Moves the marks of a block for del bytes at pos replaced by ins bytes: one
# after the replaced text moves with what follows; inside it, or at
# pos, it goes to the start of the new text (gravity 0) or its end (1).
[*, marks:ptr:rsi, n:int:rcx, pos:int:rdx, del:int:rdi | ins:int:rax] -> [*]
:asm __tb_move_marks {
    push rbx
    lea r8, [rdx + rdi]            ; the first place that moves with what follows
    cmp rdi, 1
    adc r8, 0
    lea r9, [rdx + rax]            ; where the new text ends
    sub rax, rdi                   ; how far what follows moves
    shl rcx, 4
    jz .done
    add rcx, rsi
.mark:
    mov r10, [rsi]
    lea r11, [r10 + rax]
    mov rbx, rdx
    cmp qword [rsi + 8], 0
    cmovne rbx, r9
    cmp r10, r8
    cmovge rbx, r11
    cmp r10, rdx
    cmovl rbx, r10
    mov [rsi], rbx
    add rsi, 16
    cmp rsi, rcx
    jb .mark
.done:
    pop rbx
}
;

# Moves the marks and calls the listeners.
[*, tb:ptr, pos:int, del:int, ins_addr:ptr | ins_len:int] -> [*]
word __tb_notify
    let tb pos del ia in_n in
        tb 48 + @
        while dup do
            dup 16 + over 8 + @ pos del in_n __tb_move_marks
            @
        end
        drop
        tb 80 + @
        let ls in
            ls da_len for j in
                j pos del ia in_n ls 5 pick da_get qcall drop
            end
        end
    end
end

# Two trees of pieces made one, the first one's text before the other's (either
# may be 0).  Pieces that meet and are one part of their string become one.
[*, tb:ptr, before:ptr|0 | after:ptr|0] -> [* | root:ptr|0]
word __tb_join
    let tb p q in
        p not if q ret end
        while p 8 + @ do p 8 + @ p! end
        p __tb_splay
        # (q has nothing before it)
        q and-if p 56 + @ q 56 + @ == p 64 + @ p 16 + @ + q 64 + @ == and p 56 + @ tb 176 + @ 0 == or and end if
            p 16 + q 16 + @ +!
            p 24 + q 24 + @ +!
            q 8 + @ q hfree q!
        end
        p 8 + q ! q if q 48 + p ! end
        p
    end
end

# The pieces before the root taken off it: their root, 0 for none.
[* | piece:ptr] -> [* | before:ptr|0]
word __tb_take_before
    let p in
        p @ dup if dup 48 + 0 ! end
        p 0 ! p 32 + 0 ! p 40 + 0 !
    end
end

# Deletes the bytes, all of them in the text (no undo record).
[*, tb:ptr, pos:int | len:int] -> [*]
word __tb_delete
    let tb pos n in
        n 0 <= if ret end
        # (the tree in three: what is before pos, the bytes, what is after them)
        tb pos __tb_cut
        dup 40 + @ over __tb_take_before
        let p nl before in
            pos n + tb tb_len < if tb n __tb_cut else 0 end
            let after in
                after if
                    tb 40 + after 40 + @ neg +!
                    after __tb_take_before
                else
                    tb 40 + nl !
                    p
                end
                __tb_free_pieces
                tb 24 + tb before after __tb_join !
            end
        end
        tb 32 + n neg +!
    end
end

# Inserts the bytes (no undo record).
[*, tb:ptr, pos:int, addr:ptr | len:int] -> [*]
word __tb_insert
    let tb pos a n in
        n 0 <= if ret end
        tb 16 + @ strbuf_len tb 160 + @ da_len
        let start nf in
            tb 160 + tb 160 + @ a n start __tb_add_nl !
            tb 16 + tb 16 + @ a n strbuf_append !
            tb 160 + @ da_len nf - 0 tb 24 + @
            # (p what is before pos, r what is after it)
            let nl p r in
                tb 32 + n +!
                tb 40 + nl +!
                pos 0 > if
                    tb pos 1 - 0 __tb_seek drop 1 + let k in
                        p!
                        tb p __tb_root
                        p 16 + @ k == and-if p 56 + @ 1 == p 64 + @ k + start == and end if
                            # (typing on: the piece ends where the append buffer did)
                            p 16 + n +!
                            p 24 + nl +!
                            ret
                        end
                        p 16 + @ k > if
                            tb p k __tb_split r!
                            r __tb_take_before drop
                        else
                            p 8 + @ r!
                            p 8 + 0 !
                        end
                    end
                end
                1 start n nl nf __tb_piece
                let q in
                    p if
                        q p ! p 48 + q !
                        q 32 + p 32 + @ p 16 + @ + ! q 40 + p 40 + @ p 24 + @ + !
                    end
                    q 8 + r ! r if r 48 + q ! end
                    tb 24 + q !
                end
            end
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

# The next change's number.
[*] -> [* | n:int]
word __tb_number __tb_counter dup 1 +! @ end

# Adds the edit (whose strings it takes) to the open group's node, or to
# a new node of its own.
[*, tb:ptr, pos:int, del_addr:ptr, del_len:int, ins_addr:ptr | ins_len:int] -> [*]
word __tb_record
    let tb pos da dn ia in_n in
        tb 72 + @ dup 0 == if
            drop tb tb 56 + @ __tb_number __tb_node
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
        tb 56 + @ dup 24 + @ swap tb swap __tb_number __tb_node
        dup 24 + rot !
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
                # (it was made last)
                tb 168 + @ da_pop 2drop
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
                # (n's place among the nodes is p's now)
                tb 168 + @ dup p 32 + @ __tb_node_index da_remove 2drop
                tb 168 + @ dup n 32 + @ __tb_node_index p da_set_at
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

# The undo nodes, one less when the last is a group open with no change yet
# (which ends as no node).
[* | tb:ptr] -> [*, nodes:List(ptr) | n:int]
word __tb_nodes
    let tb in
        tb 168 + @ dup da_len
        tb 72 + @ dup if 16 + @ da_len 0 == end if 1 - end
    end
end

# The place of the node with that number among them, or -1.
[*, nodes:List(ptr) | number:int] -> [* | i:int]
word __tb_node_index
    over da_len 0 let nodes k hi lo in
        while lo hi < do
            lo hi + 2 / dup nodes swap da_get 32 + @ k < if 1 + lo! else hi! end
        end
        lo nodes da_len < and-if nodes lo da_get 32 + @ k == end if lo else -1 end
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
        tb __tb_nodes swap dup k __tb_node_index
        let n nodes i in
            i 0 < i n >= or if -1 else nodes i da_get 40 + @ end
        end
    end
end

# The number of the last change made at or before the time (seconds since
# 1970; 0: the text as opened), -1 when the text was opened after it.
[*, tb:ptr | seconds:int] -> [* | n:int]
word tb_undo_at_time
    let t in
        __tb_nodes let nodes n in
            while n 0 > do
                -1 n+!
                nodes n da_get let nd in nd 40 + @ t <= if nd 32 + @ ret end end
            end
            -1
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
        tb 168 + @ dup k __tb_node_index dup 0 < if 2drop 0 ret end
        da_get tb 56 + @ over
        let target here at in
            # (the last change both come from: a change's number is larger than that of
            # the one it was made from)
            while here at != do
                here 32 + @ at 32 + @ > if here @ here! else at @ at! end
            end
            while tb 56 + @ here != do tb tb_undo drop end
            # (then from it down, each change's redo child the next on the way)
            0 target at!
            while at here != do
                at @ 24 + at !
                at @ at!
                1 +
            end
            for tb tb_redo drop end
        end
        1
    end
end

# To the change made just before the one the text is at (dir -1) or just
# after it (1), on whichever branch (vi's g- and g+): 1, or 0 when there
# is none.
[*, tb:ptr | dir:int] -> [* | bool]
word tb_undo_step
    let tb d in
        tb tb_undo_seq
        tb 168 + @ dup rot __tb_node_index d 0 < if 1 - else 1 + end
        let nodes i in
            i 0 < i nodes da_len >= or if 0 ret end
            tb nodes i da_get 32 + @ tb_undo_goto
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
    let tb nodes n out_ in
        # (the nodes are in the numbers' order)
        n for j in
            nodes j da_get
            let nd in
                tb nd __tb_kids 0 == nd @ 0 != and if
                    0 nd while dup @ do @ swap 1 + swap end drop
                    let depth in
                        out_ nd 32 + @ da_push depth da_push nd 40 + @ da_push out_!
                    end
                end
            end
        end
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

const __TB_MARKS 63             # in a block

# A mark at pos (gravity 0: left, 1: right).
[*, tb:ptr, pos:int | gravity:int] -> [* | mark:ptr]
word tb_mark_new
    let tb pos g in
        tb 192 + @ if
            # (one that was freed)
            tb 192 + @ tb 192 + over 8 + @ !
        else
            tb 48 + @ dup if 8 + @ __TB_MARKS == else drop 1 end if
                16 __TB_MARKS 16 * + halloc
                dup tb 48 + @ ! dup 8 + 0 !
                tb 48 + swap !
            end
            tb 48 + @ dup 8 + @ 16 * 16 + over + swap 8 + 1 +!
        end
        let m in
            m pos 0 max tb tb_len min !
            m 8 + g !
            m
        end
    end
end

[* | mark:ptr] -> [* | pos:any]
word tb_mark_pos @ end

[*, mark:ptr | pos:int] -> [*]
word tb_mark_set ! end

# Removes the mark from the buffer and frees it.
[*, tb:ptr | own mark:ptr] -> [*]
word tb_mark_free
    let tb m in
        m 1 63 shl !
        m 8 + tb 192 + @ !
        tb 192 + m !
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
        from tb tb_len >= if -1 ret end
        tb from 0 __tb_seek drop
        n 64 + strbuf_new n 64 + strbuf_new
        # (sk: where in the piece the search goes on)
        let p sk tail win in
            while p do
                tb p __tb_ptext sk - swap sk + swap
                let ra rl in
                    # (a match across the join with the text before)
                    tail strbuf_len 0 > if
                        win strbuf_reset drop
                        win tail strbuf_str strbuf_append drop
                        win ra rl n 1 - min strbuf_append drop
                        win strbuf_str a n _bytes_search
                        dup 0 >= if
                            from + tail strbuf_len - tail strbuf_free win strbuf_free
                            ret
                        end
                        drop
                    end
                    ra rl a n _bytes_search
                    dup 0 >= if
                        from + tail strbuf_free win strbuf_free
                        ret
                    end
                    drop
                    # (the last n - 1 bytes of the text so far)
                    n 1 > if tail win ra rl n 1 - __tb_keep_tail end
                    rl from+!
                end
                0 sk!
                tb p __tb_next p!
            end
            tail strbuf_free win strbuf_free
            -1
        end
    end
end

# The text of piece i (an address of 0 past the last): asked for from the first
# on, one after the other.
[*, i:int | tb:ptr] -> [*, addr:ptr | len:int]
word __tb_chunk
    let i tb in
        i if tb tb 200 + @ __tb_next else tb __tb_first end
        let p in
            tb 200 + p !
            p if tb p __tb_ptext else 0 0 end
        end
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
        tb 24 + @ and-if tb 24 + @ dup @ swap 8 + @ bor 0 == end if
            tb tb 24 + @ __tb_ptext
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
[* | tb:ptr] -> [*, addr:ptr in tb | len:int]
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
        tb 88 + @ tb 96 + @ file_mtime_ns ignore tb 104 + @ !=
        tb 88 + @ tb 96 + @ file_size ignore tb 112 + @ != or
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

# The string with a CR put before each newline (the old string freed).
[*, own addr:ptr | len:int] -> [*, own addr:ptr | len:int]
word __tb_with_crs
    let a n in
        n a n 10 count_byte + dup 1 + halloc dup 0
        let tn t to at in
            begin
                a at + n at - 10 index_of_byte let k in
                    k 0 < if break end
                    to a at + k memcpy + dup 13 u8! 1 + 10 u8!
                    k 2 + to+! k 1 + at+!
                end
            again
            to a at + n at - memcpy + 0 u8!
            a n str_free
            t tn
        end
    end
end

# Writes the text to the buffer's file (the one a symbolic link leads to): to a new file beside it,
# renamed over it, keeping its mode and (where it may) its owner; a new file gets
# 0644.  (-EINVAL with no path.)
[* | tb:ptr] -> [* | err:Err]
word tb_save
    let tb in
        tb 88 + @ 0 == if -22 ret end
        tb 176 + @ if tb __tb_big_save ret end
        tb 88 + @ tb 96 + @ __tb_target
        let p pn in
            defer p pn str_free end
            # (the owner, from the struct stat file_mode filled)
            p pn file_mode if drop -1 else end dup 0 >= if _fs_stat_buf dup 28 + u32@ swap 32 + u32@ else -1 -1 end
            tb tb_text
            tb tb_crlf? if __tb_with_crs end
            let mode uid gid t tn in
                p pn t tn file_write_atomic
                t tn str_free
                ?ret
                mode 0 >= if
                    p pn mode 4095 band chmod ignore
                    p pn 0 _fs_cpath if drop else uid gid syscall.chown drop end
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

# A buffer of the file, which may be larger than the memory (see the top): an
# error when there is no such file, when it is empty or no
# plain file (-22), or cannot be mapped (tb_open reads it then).  Lines that
# end in CR LF keep the CR in the text, but not in what tb_line_end and tb_line
# give (tb_crlf? is 1 when the first ones are so).
[*, path_addr:ptr | path_len:int] -> [*, own tb:ptr|0 | err:Err]
word tb_open_large
    let p pn in
        p pn fl_open ?ret
        let f:FileLines in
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
        tb 24 + @ __tb_free_pieces
        tb f fl_addr ! tb 8 + f fl_len ! tb 32 + f fl_len !
        tb 40 + f fl_last_line !
        tb 24 + 0 0 f fl_len f fl_last_line 0 __tb_piece !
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
        0 tb __tb_first let p in
            while p do
                # (made the root, so that what is counted for those above it stays right)
                tb p __tb_root
                p 56 + @ 0 == if p 24 + tb p 64 + @ p 16 + @ __tb_orig_nl ! end
                p 24 + @ +
                tb p __tb_next p!
            end
        end
        tb 40 + swap !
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
            0 0 tb __tb_first
            let at n p in
                while p do
                    pos at - 0 max p 16 + @ min
                    let k in
                        p 56 + @ if tb p k __tb_pnl n+! elif k 0 > if
                            f p 64 + @ k + fl_true f p 64 + @ fl_true
                            let e s in
                                e 0 < s 0 < or if -1 ret end
                                e s - n+!
                            end
                        end
                        p 16 + @ at+!
                        at pos >= if n ret end
                    end
                    tb p __tb_next p!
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
            0 tb __tb_first
            let at p in
                while p do
                    p 56 + @ if
                        p 24 + @
                        let n in
                            k n <= if tb p __tb_ptext k __tb_nth_nl at + ret end
                            n neg k+!
                        end
                    else
                        f p 64 + @ __tb_count_to not if -2 ret end
                        f p 64 + @ fl_true
                        let s in
                            f s k + fl_true_start
                            dup -2 == if ret end
                            dup 0 >= over p 64 + @ p 16 + @ + <= and if p 64 + @ - at + ret end
                            drop
                            f p 64 + @ p 16 + @ + fl_true s - neg k+!
                        end
                    end
                    p 16 + @ at+!
                    tb p __tb_next p!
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
            tb from 0 __tb_seek drop
            from over - let p k at in
                while p and-if at to < end do
                    tb p __tb_ptext
                    let a n in
                        to at - n min k - let m in
                            m 0 > if parts a k + da_push m da_push parts! end
                        end
                        n at+! 0 k!
                    end
                    tb p __tb_next p!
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
        tb from 0 __tb_seek drop
        let p k in
            p 56 + @ if ret end
            tb 176 + @ p 64 + @ k + n p 16 + @ k - min fl_let_go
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

# The bytes to the descriptor in parts (the error is -EINTR when
# fl_on_wait's word stopped it).  done: the bytes before these, all_: of all.
[*, fd:Fd, addr:ptr, len:int, done:int | all_:int] -> [* | err:Err]
word __tb_write_part
    let fd a n done all_ in
        0 let o in
            while o n < do
                n o - 8388608 min
                let k in
                    fd a o + k write_all ?ret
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
[*, fd:Fd, f:FileLines, start:int, len:int, done:int | all_:int] -> [* | err:Err]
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
                        data at > if fd data at - 1 syscall.lseek checked ?ret drop end
                        data end_ >= if break end
                        f fl_fd data 4 syscall.lseek dup data <= if drop end_ end end_ min
                        let hole in
                            fd f fl_addr data + hole data - done data st - + all_ __tb_write_part ?ret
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
# renamed over it when it is whole.  The errors: -28 when the disk
# has no room for it (asked before), -116 when the file the text is from was
# changed or cut meanwhile, -4 when it was stopped.
[*, tb:ptr, path:ptr, path_len:int, mode:int, uid:int | gid:int] -> [* | err:Err]
word __tb_big_write
    let tb p pn mode uid gid in
        tb 176 + @
        let f in
            p pn 47 index_of_byte 0 < if "./" p pn str_cat else p pn str_copy end
            2dup ".tmp-" str_cat 2swap str_free
            2dup temp_file let bn bl t tn fd err in
                bn bl str_free
                err ?ret
                tb fd __tb_big_out
                dup 0 == if drop fd tb tb_len syscall.ftruncate as Err end
                dup 0 == if drop fd syscall.fsync as Err end
                # (the text was what the file had all the time)
                dup 0 == f fl_changed? 2 == and if drop -116 end
                dup 0 == if
                    uid 0 >= if fd uid gid syscall.fchown drop end
                    drop fd mode syscall.fchmod as Err
                end
                fd syscall.close drop
                dup 0 == if drop t tn p pn rename end
                dup if t tn unlink ignore end
                t tn str_free
            end
        end
    end
end

# The pieces to the descriptor of a new file.
[*, tb:ptr | fd:Fd] -> [* | err:Err]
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
            tb __tb_first while dup do dup 56 + @ if swap over 16 + @ + swap end tb swap __tb_next end drop
            < if -28 ret end
            0 tb __tb_first
            let done q in
                while q do
                    q 56 + @ if fd tb q __tb_ptext done tb tb_len __tb_write_part
                    else fd f q 64 + @ q 16 + @ done tb tb_len __tb_write_orig end
                    ?ret
                    q 16 + @ done+!
                    tb q __tb_next q!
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
    0 2 pick __tb_first let tb out_ at p in
        while p do
            p 56 + @ if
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
            p 16 + @ at+!
            tb p __tb_next p!
        end
        out_
    end
end

# tb_save for a large text.  The new file is mapped then in place of the one
# before, whose room on the disk is free again.
[* | tb:ptr] -> [* | err:Err]
word __tb_big_save
    let tb in
        tb tb_cut? if -116 ret end
        tb tb_add_crs
        tb tb_path __tb_target
        let p pn in
            defer p pn str_free end
            p pn file_mode 0 == if 4095 band _fs_stat_buf 28 + u32@ _fs_stat_buf 32 + u32@ else drop 420 -1 -1 end
            let mode uid gid in tb p pn mode uid gid __tb_big_write ?ret end
            tb __tb_here
            let here in
                p pn fl_open
                let f err in
                    # (as good as never: the file just written cannot be read; the text goes on with the one before)
                    err 0 == if
                        tb 176 + @ fl_close
                        tb 176 + f !
                        tb f __tb_whole
                        tb 16 + @ strbuf_reset drop
                        tb 160 + @ da_clear drop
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
# new one 0644), the buffer as it is.
[*, tb:ptr, path_addr:ptr | path_len:int] -> [* | err:Err]
word tb_save_copy
    __tb_target
    let tb p pn in
        defer p pn str_free end
        p pn file_mode if drop 420 else 4095 band end
        let mode in
            tb tb_large? if
                tb tb_cut? if -116 ret end
                tb tb_add_crs
                tb p pn mode -1 -1 __tb_big_write ret
            end
            tb tb_text
            let t tn in p pn t tn file_write_atomic t tn str_free end
            ?ret
            p pn mode chmod
        end
    end
end
