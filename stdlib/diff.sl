# diff - the differences between two lists of lines
#
#   "a\nb\nc\n" lines  "a\nc\nd\n" lines
#   2dup diff_lines                       # a b edits
#   64 strbuf_new 3 pick 3 pick 3 pick 3 diff_write ...
#   #   a
#   # - b
#   #   c
#   # + d
#   diff_free strlist_free strlist_free
#
# diff_lines finds a shortest list of edits (lines kept, removed from a,
# added from b) turning a into b, by the longest common subsequence of the
# lines between their common start and end (when that middle part is
# larger than 4096 x 4096 lines and more than 1024 of its lines were
# changed, they are all removed and then all added: still right, not
# shortest).  The edits are a dynamic array of
# pairs: the kind (DIFF_SAME, DIFF_DEL, DIFF_ADD) and the line's index
# (in a for DIFF_SAME and DIFF_DEL, in b for DIFF_ADD).

import stdlib.sl
import strbuf.sl
import str.sl
import dyn_arr.sl
import arr.sl

const DIFF_SAME 0
const DIFF_DEL 1
const DIFF_ADD 2

#diff_len [* | edits:ptr] -> [* | n:int]
# The number of edits.
word diff_len da_len 2 / end

#diff_kind [*, edits:ptr | i:int] -> [* | kind:int]
word diff_kind 2 * da_get end

#diff_index [*, edits:ptr | i:int] -> [* | line:int]
word diff_index 2 * 1 + da_get end

#diff_free [* | edits:ptr] -> [*]
word diff_free da_free end

#diff_changed? [* | edits:ptr] -> [* | flag:flag]
# 1 when an edit removes or adds a line.
word diff_changed?
    0 swap dup diff_len for j in
        j over swap diff_kind DIFF_SAME != rot or swap
    end
    drop
end

#__diff_push [*, edits:ptr, kind:int | line:int] -> [* | edits:ptr]
word __diff_push >r da_push r> da_push end

#__diff_eq? [*, a:ptr, i:int, b:ptr | j:int] -> [* | flag:flag]
# Whether line i of a and line j of b are the same.
word __diff_eq? >r >r strlist_get r> r> strlist_get streq end

#diff_lines [*, a:ptr | b:ptr] -> [* | own edits:ptr]
# The edits turning the string list a into the string list b (free them
# with diff_free).
word diff_lines
    let a b in
        a strlist_len b strlist_len 0
        # the common start
        while dup 3 pick < over 3 pick < and if
            a over b 3 pick __diff_eq?
        else 0 end do 1 + end
        let n m lo in
            # the common end
            n m 0
            while dup lo + 3 pick < over lo + 3 pick < and if
                a 3 pick 2 pick - 1 - b 4 pick 4 pick - 1 - __diff_eq?
            else 0 end do 1 + end
            nip nip
            let hi in
                n hi - lo - m hi - lo -
                let rn rm in
                    16 da_new
                    lo for j in j DIFF_SAME swap __diff_push end
                    # (large: the time goes by how many lines differ, not by
                    # the size; the edits are the same)
                    rn rm * 65536 > if a b lo rn rm __diff_far else 0 end if
                        # (done)
                    elif rn 4096 > rm 4096 > or if
                        rn for j in j lo + DIFF_DEL swap __diff_push end
                        rm for j in j lo + DIFF_ADD swap __diff_push end
                    else
                        a b lo rn rm __diff_lcs
                    end
                    hi for j in j n hi - + DIFF_SAME swap __diff_push end
                end
            end
        end
    end
end

#__diff_id [*, sl:ptr, i:int, tab:ptr, mask:int | next:int] -> [* | id:int]
# The number of line i in the table tab of the lines seen (mask + 1 slots:
# a number from 1, 0 for none, and the line's list and index), next when it
# is new.
word __diff_id
    let sl i tab mask next in
        sl i strlist_get let line:str in
            line __diff_hash
            begin
                mask band
                dup 24 * tab + let slot in
                    slot @ 0 == if
                        drop
                        slot next ! slot 8 + sl ! slot 16 + i !
                        next ret
                    end
                    slot 8 + @ slot 16 + @ strlist_get line streq if drop slot @ ret end
                end
                1 +
            again
        end
    end
end

#__diff_hash [*, addr:ptr | len:int] -> [* | hash:int]
:asm __diff_hash [*, addr:ptr:rsi | len:int:rcx] -> [* | hash:int:rax] {
    ; rax the hash, rdx the factor: 8 bytes at a time, then one by one, each
    ; mixed in by a product, its high half brought down
    mov rax, 0x9e3779b97f4a7c15
    mov rdx, 0xff51afd7ed558ccd
    xor rax, rcx
    sub rcx, 8
    jl .rest
.word:
    xor rax, [rsi]
    imul rax, rdx
    mov rdi, rax
    shr rdi, 32
    xor rax, rdi
    add rsi, 8
    sub rcx, 8
    jge .word
.rest:
    add rcx, 8
    jz .done
.byte:
    movzx edi, byte [rsi]
    xor rax, rdi
    imul rax, rdx
    inc rsi
    dec rcx
    jnz .byte
.done:
    mov rdx, rax
    shr rdx, 32
    xor rax, rdx
}
;

#__diff_table [*, t:ptr, ia:ptr, rn:int, ib:ptr | rm:int] -> [*]
# Fills the table t of rn + 1 rows of rm + 1 numbers of 16 bits, whose last
# row and last number of each row are 0: t[i][j] is the length of the
# longest common subsequence of the lines numbered ia[i..] and ib[j..].
:asm __diff_table [*, t:ptr:rdi, ia:ptr:rsi, rn:int:r8, ib:ptr:r9 | rm:int:r10] -> [*] {
    ; from the last row but one up: rdi the row, r11 the size of one
    lea r11, [r10 + r10 + 2]
    mov rax, r11
    imul rax, r8
    add rdi, rax
.row:
    dec r8
    js .done
    sub rdi, r11
    test r10, r10
    jz .row
    mov rcx, r10
    xor eax, eax                   ; the number on the right
    push rbx
    push rdi
    push r8
    mov r8, [rsi + r8*8]           ; the row's line
    lea rbx, [rdi + r11]           ; the row below
.cell:
    movzx edx, word [rbx + rcx*2 - 2]
    cmp eax, edx
    cmovb eax, edx
    movzx edx, word [rbx + rcx*2]
    inc edx
    cmp r8, [r9 + rcx*8 - 8]
    cmove eax, edx
    mov [rdi + rcx*2 - 2], ax
    dec rcx
    jnz .cell
    pop r8
    pop rdi
    pop rbx
    jmp .row
.done:
}
;

#__diff_lcs [*, edits:ptr, a:ptr, b:ptr, lo:int, rn:int | rm:int] -> [* | edits:ptr]
# Appends the edits of lines lo .. lo + rn of a against lo .. lo + rm of
# b (4096 at most of each), by the table of the longest common runs of
# their ends.
word __diff_lcs
    let edits a b lo rn rm in
        rn 0 == if rm for j in j lo + edits DIFF_ADD rot __diff_push edits! end edits ret end
        rm 0 == if rn for j in j lo + edits DIFF_DEL rot __diff_push edits! end edits ret end
        # each line as a number, the same for the same text
        rn rm + cells alloc
        16 while dup rn rm + 2 * < do 2 * end
        dup 24 * alloc
        let ids slots tab in
            1
            rn for i in
                a lo i + tab slots 1 - 4 pick __diff_id
                ids i cells + over ! over == if 1 + end
            end
            rm for j in
                b lo j + tab slots 1 - 4 pick __diff_id
                ids rn j + cells + over ! over == if 1 + end
            end
            drop
            tab slots 24 * free
            rm 1 + 2 * dup rn 1 + * alloc
            let row t in
                t ids rn ids rn cells + rm __diff_table
                # walk it from the start
                0 0 let i j in
                    while i rn < j rm < or do
                        i rn < j rm < and if
                            ids i cell@ ids rn j + cell@ == if
                                0
                            else
                                # below, or on the right when that is more
                                t i 1 + row * + j 2 * + u16@ t i row * + j 1 + 2 * + u16@ >= if 1 else 2 end
                            end
                        else
                            i rn < if 1 else 2 end
                        end
                        match
                            [0] => edits DIFF_SAME i lo + __diff_push edits! i 1 + i! j 1 + j!
                            [1] => edits DIFF_DEL i lo + __diff_push edits! i 1 + i!
                            [_] => edits DIFF_ADD j lo + __diff_push edits! j 1 + j!
                        end
                    end
                end
                t row rn 1 + * free
            end
            ids rn rm + cells free
        end
        edits
    end
end

#__diff_far [*, edits:ptr, a:ptr, b:ptr, lo:int, rn:int | rm:int] -> [*, edits:ptr | ok:flag]
# __diff_lcs's edits of two long texts with few differences: Myers' greedy
# search, from both ends' last lines back, for the least number of lines
# removed and added; 0 (nothing appended) when they are more than 1024.
word __diff_far
    1024 1 + dup * 8 * dup alloc
    let edits a b lo rn rm size t in
        # Row d of t, from cell d * d: for each diagonal k (-d .. d, at k +
        # d) how many of a's last lines d edits reach at most (and k less
        # of b's)
        0
        let d in
            begin
                0 d -
                let k in
                    while k d <= do
                        d 0 == if 0 else
                            t d 1 - dup * k + d 1 - + cells +
                            let p in
                                k 0 d - == if p 8 + @
                                elif k d == if p 8 - @ 1 +
                                elif p 8 - @ p 8 + @ < if p 8 + @
                                else p 8 - @ 1 + end
                            end
                        end
                        let x in
                            while
                                x rn < x k - rm < and if
                                    a lo rn + 1 - x - b lo rm + 1 - x k - - __diff_eq?
                                else 0 end
                            do x 1 + x! end
                            t d dup * k + d + cells + x !
                            x rn >= x k - rm >= and if
                                edits a b lo rn rm t d __diff_far_walk edits!
                                t size free edits 1 ret
                            end
                        end
                        k 2 + k!
                    end
                end
                d 1 + d!
                d 1024 > if t size free edits 0 ret end
            again
        end
    end
end

#__diff_far_walk [*, edits:ptr, a:ptr, b:ptr, lo:int, rn:int, rm:int, t:ptr | d:int] -> [* | edits:ptr]
# The way from the first lines on, by __diff_far's table: a line removed
# where that is on a shortest way, else one added.
word __diff_far_walk
    let edits a b lo rn rm t d in
        0 0
        let i j in
            while i rn < j rm < or do
                i rn < j rm < and if a lo i + b lo j + __diff_eq? else 0 end if
                    edits DIFF_SAME i lo + __diff_push edits! i 1 + i! j 1 + j!
                else
                    d 1 - d!
                    # (a's lines left once this one is removed, and the diagonal)
                    rn i - 1 - dup rm j - -
                    let x k in
                        i rn < k d <= and k 0 d - >= and if t d dup * k + d + cells + @ x >= else 0 end if
                            edits DIFF_DEL i lo + __diff_push edits! i 1 + i!
                        else
                            edits DIFF_ADD j lo + __diff_push edits! j 1 + j!
                        end
                    end
                end
            end
        end
        edits
    end
end

#__diff_line [*, sb:ptr, mark:int, sl:ptr | i:int] -> [* | sb:ptr]
# Appends "MARK line\n" (the mark one byte: space, - or +, then a space).
word __diff_line
    let sb mark sl i in
        sb mark strbuf_append_char 32 strbuf_append_char
        sl i strlist_get strbuf_append 10 strbuf_append_char
    end
end

#__diff_edit [*, sb:ptr, a:ptr, b:ptr, edits:ptr | i:int] -> [* | sb:ptr]
# Appends edit i's line.
word __diff_edit
    let sb a b edits i in
        edits i diff_kind edits i diff_index
        let k l in
            k DIFF_SAME == if sb 32 a l __diff_line ret end
            k DIFF_DEL == if sb 45 a l __diff_line ret end
            sb 43 b l __diff_line
        end
    end
end

#diff_write [*, sb:ptr, a:ptr, b:ptr, edits:ptr | context:int] -> [* | sb:ptr]
# Appends the edits as lines: "  " before a kept line, "- " before a
# removed one, "+ " before an added one; a run of kept lines longer than
# twice context keeps only context lines next to the changes, "...\n" in
# place of the rest (a negative context keeps them all).
word diff_write
    let sb a b edits ctx in
        # (a longer context is all of them, and twice it stays a number)
        edits diff_len ctx min ctx!
        edits diff_len 0
        let total i in
            while i total < do
                edits i diff_kind DIFF_SAME == ctx 0 >= and if
                    i dup
                    while dup total < if edits over diff_kind DIFF_SAME == else 0 end do 1 + end
                    let start stop in
                        stop start - ctx 2 * > if
                            start 0 != if
                                ctx for j in j start + sb a b edits 4 pick __diff_edit drop drop end
                            end
                            sb "...\n" strbuf_append drop
                            stop total != if
                                ctx for j in j stop ctx - + sb a b edits 4 pick __diff_edit drop drop end
                            end
                        else
                            stop start - for j in j start + sb a b edits 4 pick __diff_edit drop drop end
                        end
                        stop i!
                    end
                else
                    sb a b edits i __diff_edit drop
                    i 1 + i!
                end
            end
        end
        sb
    end
end

#diff_text [*, a_addr:ptr, a_len:int, b_addr:ptr, b_len:int | context:int] -> [*, own addr:ptr | len:int]
# The line diff of two texts (diff_write with that context), as a new
# string (free it with str_free); "" when their lines are the same.
word diff_text
    let aa an ba bn ctx in
        aa an lines ba bn lines
        let a b in
            a b diff_lines
            dup diff_changed? if
                64 strbuf_new a b 3 pick ctx diff_write strbuf_detach
            else
                0 strbuf_new strbuf_detach
            end
            rot diff_free
            a strlist_free b strlist_free
        end
    end
end

# ---------------------------------------------------------------------------
#  Unified diffs
# ---------------------------------------------------------------------------

#diff_keep_lines [*, addr:ptr | len:int] -> [* | own sl:ptr]
# The text's lines, each with its newline (the last one without, when the
# text does not end with one), as parts of the text: what diff_unified
# writes.  Free the list with strlist_free.
word diff_keep_lines
    let a n in
        strlist_new
        while n do
            a n 10 index_of_byte 1 +
            dup 0 == if drop n end
            let l in
                a l strlist_push
                a l + a! n l - n!
            end
        end
    end
end

#__diff_range [*, sb:ptr, start:int | count:int] -> [* | sb:ptr]
# A hunk's range as diff -u writes it: START+1 for one line, START,0 for
# none, else START+1,COUNT.
word __diff_range
    let sb start n in
        n 1 == if sb start 1 + strbuf_append_int ret end
        n 0 == if sb start strbuf_append_int ",0" strbuf_append ret end
        sb start 1 + strbuf_append_int "," strbuf_append n strbuf_append_int
    end
end

#__diff_kept [*, sb:ptr, mark:int, addr:ptr | len:int] -> [* | sb:ptr]
# A line of a hunk after its mark, with "\ No newline at end of file" after
# a line without one.
word __diff_kept
    let sb mark a n in
        sb mark strbuf_append_char a n strbuf_append
        n if a n + 1 - u8@ 10 == else 0 end not if "\n\\ No newline at end of file\n" strbuf_append end
    end
end

#__diff_hunk [*, sb:ptr, a:ptr, b:ptr, edits:ptr, from:int, to:int, la:int | lb:int] -> [* | sb:ptr]
# The edits from up to to as a hunk, which starts at line la of a and lb
# of b.
word __diff_hunk
    let sb a b edits from to la lb in
        0 0
        let na nb in
            to from - for i in
                edits from i + diff_kind
                dup DIFF_ADD != if na 1 + na! end
                DIFF_DEL != if nb 1 + nb! end
            end
            sb "@@ -" strbuf_append la na __diff_range " +" strbuf_append lb nb __diff_range " @@\n" strbuf_append drop
        end
        to from - for i in
            edits from i + diff_kind edits from i + diff_index
            let kind line in
                kind DIFF_SAME == if sb 32 a line strlist_get __diff_kept drop end
                kind DIFF_DEL == if sb '-' a line strlist_get __diff_kept drop end
                kind DIFF_ADD == if sb '+' b line strlist_get __diff_kept drop end
            end
        end
        sb
    end
end

#diff_unified [*, sb:ptr, a:ptr, b:ptr, edits:ptr | context:int] -> [* | sb:ptr]
# Appends the edits between two lists of lines (diff_keep_lines') as the
# hunks of a unified diff, as diff -u and patch know them: each change with
# context kept lines around it, those that touch in one hunk.  The lines
# that name the files ("--- A", "+++ B") are not written.
word diff_unified
    let sb a b edits ctx in
        # (a hunk from edit HS on, its last change before HE; -1: none)
        edits diff_len -1 0 0 0 0 0
        let total hs he la lb ha hb in
            total for i in
                edits i diff_kind
                let kind in
                    kind DIFF_SAME != if
                        hs 0 >= if
                            i he - ctx 2 * > if
                                sb a b edits hs he ctx + ha hb __diff_hunk drop
                                -1 hs!
                            end
                        end
                        hs 0 < if
                            # (the kept lines before it: as many of a as of b)
                            ctx i min
                            let k in i k - hs! la k - ha! lb k - hb! end
                        end
                        i 1 + he!
                    end
                    kind DIFF_ADD != if la 1 + la! end
                    kind DIFF_DEL != if lb 1 + lb! end
                end
            end
            hs 0 >= if sb a b edits hs he ctx + total min ha hb __diff_hunk drop end
            sb
        end
    end
end
