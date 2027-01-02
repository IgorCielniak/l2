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
import lang/short_circuit.sl

const DIFF_SAME 0
const DIFF_DEL 1
const DIFF_ADD 2

# The number of edits.
[* | edits:ptr] -> [* | n:int]
word diff_len da_len 2 / end

[*, edits:ptr | i:int] -> [* | kind:int]
word diff_kind 2 * da_get end

[*, edits:ptr | i:int] -> [* | line:int]
word diff_index 2 * 1 + da_get end

[* | own edits:ptr] -> [*]
word diff_free da_free end

# 1 when an edit removes or adds a line.
[* | edits:ptr] -> [* | bool]
word diff_changed?
    0 swap dup diff_len for j in
        j over swap diff_kind DIFF_SAME != rot or swap
    end
    drop
end

[*, edits:ptr, kind:int | line:int] -> [* | edits:ptr]
word __diff_push >r da_push r> da_push end

# Appends n edits of the kind, of the lines from line on; there is room for them.
[*, edits:ptr, kind:int, line:int | n:int] -> [* | edits:ptr]
word __diff_run
    let edits kind line n in
        edits da_data edits da_len cells + let p in
            n for i in p i 16 * + dup kind ! 8 + line i + ! end
        end
        edits n 2 * +!
        edits
    end
end

# Whether the strings at p and q (an address and a length each) are the same.
[*, p:ptr | q:ptr] -> [* | bool]
inline word __diff_eq?
    let p q in p 8 + @ q 8 + @ == and-if p @ q @ p 8 + @ memeq end end
end

# The edits turning the string list a into the string list b (free them
# with diff_free).
[*, a:ptr | b:ptr] -> [* | own edits:ptr]
word diff_lines
    over da_data over da_data 2swap strlist_len swap strlist_len swap 0 0
    let pa pb n m lo hi in
        # the common start, and of the rest the common end
        while lo n m min < and-if pa lo 16 * + pb lo 16 * + __diff_eq? end do 1 lo+! end
        while hi n m min lo - < and-if pa n hi - 1 - 16 * + pb m hi - 1 - 16 * + __diff_eq? end do 1 hi+! end
        n lo - hi - m lo - hi -
        let rn rm in
            # (room for the most edits there may be)
            lo hi + rn + rm + 2 * da_new
            DIFF_SAME 0 lo __diff_run
            rn 0 == rm 0 == or if
                DIFF_DEL lo rn __diff_run DIFF_ADD lo rm __diff_run
            else
                pa lo 16 * + pb lo 16 * + lo rn rm __diff_middle
            end
            DIFF_SAME n hi - hi __diff_run
        end
    end
end

[*, addr:ptr:rsi | len:int:rcx] -> [* | hash:int:rax]
:asm __diff_hash {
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

# The rn lines at pa, then the rm lines at pb, each as a number from 1, the same
# for the same text: put at ids.  How many numbers there are.
[*, pa:ptr, rn:int, pb:ptr, rm:int | ids:ptr] -> [* | kinds:int]
word __diff_numbers
    3 pick 2 pick + let pa rn pb rm ids all in
        16 while dup all 2 * < do 2 * end
        # (tab: of each number the half of its line's hash and, below it, the number;
        # seen: a line with that number)
        dup cells blk_alloc0 all cells blk_alloc 0
        let slots tab seen kinds in
            all for i in
                i rn < if pa i 16 * + else pb i rn - 16 * + end
                dup @ over 8 + @ __diff_hash
                let line hash in
                    hash begin
                        slots 1 - band
                        dup cells tab + let slot in
                            slot @ 0 == if
                                seen kinds cells + line !
                                1 kinds+!
                                slot hash 32 shr 32 shl kinds bor !
                                drop kinds break
                            end
                            slot @ hash bxor 32 shr 0 == and-if seen slot u32@ 1 - cells + @ line __diff_eq? end if
                                drop slot u32@ break
                            end
                        end
                        1 +
                    again
                    ids i cells + swap !
                end
            end
            tab slots cells blk_free seen all cells blk_free
            kinds
        end
    end
end

# A row of __diff_lcs (w words) made from the one below it: v the steps of that
# one, a bit 0 where it goes up, and m the places with the row's line; the last
# place is the lowest bit.  out: where a line of b is added.
[*, v:ptr:rsi, m:ptr:rdi, out:ptr:rdx | w:int:rcx] -> [*]
:asm __diff_row {
    push rbx
    xor ebx, ebx                   ; the addition's carry
    xor r9d, r9d
.word:
    mov rax, [rsi + r9*8]
    mov r10, [rdi + r9*8]
    and r10, rax
    mov r11, rax
    sub r11, r10
    add rbx, -1
    mov r8, rax
    adc r8, r10
    setc bl
    movzx ebx, bl
    xor r10, rax
    xor r10, r8                    ; what was carried into each bit
    and r10, rax
    mov [rdx + r9*8], r10
    or r8, r11
    mov [rsi + r9*8], r8
    inc r9
    cmp r9, rcx
    jb .word
    pop rbx
}
;

# The edits by the longest common subsequence of the lines from each place on:
# t[i][j], of a's from i and b's from j.  Where two lines differ one of b is added
# when t[i][j + 1] is the larger, else one of a removed.  A row of t goes up by 0
# or 1 from each j to the one before, so 64 steps are one word, and the row
# above it is made by an addition; of each row only where a line is added is kept.
[*, edits:ptr, pa:ptr, pb:ptr, lo:int, rn:int | rm:int] -> [* | edits:ptr]
word __diff_lcs
    dup 63 + 64 / over 3 pick + cells blk_alloc let edits pa pb lo rn rm w ids in
        pa rn pb rm ids __diff_numbers 1 + cells dup rm 2 * cells + w 24 * +
        rn w * cells
        # (last: of each number the last place in b, from 1; before: of each place
        # the one before it with the same number; kept: the places of the lines that are in
        # more than w of them, w words each, which last has the address of then, below 0)
        over blk_alloc0 over blk_alloc0
        let before room size last out in
            last before + before!
            before rm cells + dup w cells + dup w cells + let m v kept in
                v w cells 255 memset_bytes
                rm for j in
                    last ids rn j + cell@ cells + let at in before j cells + at @ ! at j 1 + ! end
                end
                0 m let was mask in
                    rn for k in
                        rn 1 - k - dup ids swap cell@ cells last + dup @ let i at j in
                            j if
                                # (the places of the row's line; those of the row before, when
                                # it was the same)
                                j was != if
                                    j was!
                                    j 0 < if 0 j - mask! else
                                        m mask!
                                        m w cells memzero
                                        0 while j do
                                            rm j - let bit_ in m bit_ 6 shr cells + 1 bit_ 63 band shl over @ bor ! end
                                            before j 1 - cell@ j!
                                            1 +
                                        end
                                        w > if
                                            kept m w cells memcpy 2drop
                                            at 0 kept - !
                                            w cells kept+!
                                        end
                                    end
                                end
                                v mask out i w * cells + w __diff_row
                            end
                        end
                    end
                end
                0 0 let i j in
                    while i rn < j rm < and do
                        ids i cell@ ids rn j + cell@ == if
                            edits DIFF_SAME i lo + __diff_push edits! 1 i+! 1 j+!
                        else
                            rm 1 - j - let bit_ in out i w * bit_ 6 shr + cell@ bit_ 63 band shr 1 band end if
                                edits DIFF_ADD j lo + __diff_push edits! 1 j+!
                            else
                                edits DIFF_DEL i lo + __diff_push edits! 1 i+!
                            end
                        end
                    end
                    edits DIFF_DEL i lo + rn i - __diff_run DIFF_ADD j lo + rm j - __diff_run
                end
            end
            last room blk_free out size blk_free
        end
        ids rn rm + cells blk_free
    end
end

# Long texts: Myers' greedy search, from both texts' last lines back, for the
# least number of lines removed and added.  Row d of t, from cell d * d, has for
# each diagonal k (-d .. d, at k + d) how many of a's last lines d edits reach
# at most (and k less of b's).

# Row d made, where it goes on along equal lines: whether it reaches the first
# lines of both.
[*, pa:ptr, pb:ptr, rn:int, rm:int, t:ptr | d:int] -> [* | found:bool]
word __diff_reach
    0 over - let pa pb rn rm t d k in
        # (p and row: the rows d - 1 and d; k is at q in row, and k + 1 at q in p)
        t d 1 - dup * cells + t d dup * cells + let p row in
            while k d <= do
                k d + cells let q in
                    d 0 == if 0
                    elif k 0 d - == if p @
                    elif k d == if p q + 16 - @ 1 +
                    else p q + @ p q + 16 - @ 1 + max end
                    dup k - let x y in
                        while x rn < y rm < and and-if
                            pa rn 1 - x - 16 * + pb rm 1 - y - 16 * + __diff_eq?
                        end do 1 x+! 1 y+! end
                        row q + x !
                        x rn >= y rm >= and if 1 ret end
                    end
                end
                2 k+!
            end
        end
        0
    end
end

# The way from the first lines on, by the table of __diff_reach: a line removed
# where that is on a shortest way, else one added.
[*, edits:ptr, pa:ptr, pb:ptr, lo:int, rn:int, rm:int, t:ptr | d:int] -> [* | edits:ptr]
word __diff_far_walk
    0 0 let edits pa pb lo rn rm t d i j in
        while i rn < j rm < or do
            # (a run of equal lines)
            0 while dup i + rn < over j + rm < and and-if
                pa over i + 16 * + pb 2 pick j + 16 * + __diff_eq?
            end do 1 + end
            let k in edits DIFF_SAME i lo + k __diff_run edits! k i+! k j+! end
            i rn < j rm < or not if break end
            -1 d+!
            # (a's lines left once this one is removed, and the diagonal)
            rn i - 1 - dup rm j - -
            let x k in
                i rn < k d <= and k 0 d - >= and and-if t d dup * k + d + cells + @ x >= end if
                    edits DIFF_DEL i lo + __diff_push edits! 1 i+!
                else
                    edits DIFF_ADD j lo + __diff_push edits! 1 j+!
                end
            end
        end
        edits
    end
end

const __DIFF_MOST 1024          # edits that are looked for in long texts
const __DIFF_FAR_SIZE 8405000   # (MOST + 1) ^ 2 cells

# The edits of the lines between the common start (lo lines) and end: rn lines
# at pa, rm lines at pb, one at least of each.
[*, edits:ptr, pa:ptr, pb:ptr, lo:int, rn:int | rm:int] -> [* | edits:ptr]
word __diff_middle
    dup 4096 > 2 pick 4096 > or let edits pa pb lo rn rm long in
        # (the two ways find the same edits: of short texts, and where many lines
        # differ, the table is the faster one)
        rn rm * 65536 > if
            __DIFF_FAR_SIZE blk_alloc 0
            let t d in
                while d __DIFF_MOST <= long d dup * rn rm + 12 * < or and do
                    pa pb rn rm t d __diff_reach if
                        edits pa pb lo rn rm t d __diff_far_walk
                        t __DIFF_FAR_SIZE blk_free ret
                    end
                    1 d+!
                end
                t __DIFF_FAR_SIZE blk_free
            end
        end
        edits
        long if DIFF_DEL lo rn __diff_run DIFF_ADD lo rm __diff_run else pa pb lo rn rm __diff_lcs end
    end
end

# Appends "MARK line\n" (the mark one byte: space, - or +, then a space).
[*, sb:ptr, mark:int, sl:List(str) | i:int] -> [* | sb:ptr]
word __diff_line
    let sb mark sl i in
        sb mark strbuf_append_char 32 strbuf_append_char
        sl i strlist_get strbuf_append 10 strbuf_append_char
    end
end

# Appends edit i's line.
[*, sb:ptr, a:ptr, b:ptr, edits:ptr | i:int] -> [* | sb:ptr]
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

# Appends the edits as lines: "  " before a kept line, "- " before a
# removed one, "+ " before an added one; a run of kept lines longer than
# twice context keeps only context lines next to the changes, "...\n" in
# place of the rest (a negative context keeps them all).
[*, sb:ptr, a:ptr, b:ptr, edits:ptr | context:int] -> [* | sb:ptr]
word diff_write
    let sb a b edits ctx in
        # (a longer context is all of them, and twice it stays a number)
        edits diff_len ctx min ctx!
        edits diff_len 0
        let total i in
            while i total < do
                edits i diff_kind DIFF_SAME == ctx 0 >= and if
                    i dup
                    while dup total < and-if edits over diff_kind DIFF_SAME == end do 1 + end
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
                    1 i+!
                end
            end
        end
        sb
    end
end

# The line diff of two texts (diff_write with that context), as a new
# string (free it with str_free); "" when their lines are the same.
[*, a_addr:ptr, a_len:int, b_addr:ptr, b_len:int | context:int] -> [*, own addr:ptr | len:int]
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

# The text's lines, each with its newline (the last one without, when the
# text does not end with one), as parts of the text: what diff_unified
# writes.  Free the list with strlist_free.
[*, addr:ptr | len:int] -> [* | own sl:List(str)]
word diff_keep_lines
    let a n in
        strlist_new
        while n do
            a n 10 index_of_byte 1 +
            dup 0 == if drop n end
            let l in
                a l strlist_push
                l a+! n l - n!
            end
        end
    end
end

# A hunk's range as diff -u writes it: START+1 for one line, START,0 for
# none, else START+1,COUNT.
[*, sb:ptr, start:int | count:int] -> [* | sb:ptr]
word __diff_range
    let sb start n in
        n 1 == if sb start 1 + strbuf_append_int ret end
        n 0 == if sb start strbuf_append_int ",0" strbuf_append ret end
        sb start 1 + strbuf_append_int "," strbuf_append n strbuf_append_int
    end
end

# A line of a hunk after its mark, with "\ No newline at end of file" after
# a line without one.
[*, sb:ptr, mark:int, addr:ptr | len:int] -> [* | sb:ptr]
word __diff_kept
    let sb mark a n in
        sb mark strbuf_append_char a n strbuf_append
        n and-if a n + 1 - u8@ 10 == end not if "\n\\ No newline at end of file\n" strbuf_append end
    end
end

# The edits from up to to as a hunk, which starts at line la of a and lb
# of b.
[*, sb:ptr, a:ptr, b:ptr, edits:ptr, from:int, to:int, la:int | lb:int] -> [* | sb:ptr]
word __diff_hunk
    let sb a b edits from to la lb in
        0 0
        let na nb in
            to from - for i in
                edits from i + diff_kind
                dup DIFF_ADD != if 1 na+! end
                DIFF_DEL != if 1 nb+! end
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

# Appends the edits between two lists of lines (diff_keep_lines') as the
# hunks of a unified diff, as diff -u and patch know them: each change with
# context kept lines around it, those that touch in one hunk.  The lines
# that name the files ("--- A", "+++ B") are not written.
[*, sb:ptr, a:ptr, b:ptr, edits:ptr | context:int] -> [* | sb:ptr]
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
                    kind DIFF_ADD != if 1 la+! end
                    kind DIFF_DEL != if 1 lb+! end
                end
            end
            hs 0 >= if sb a b edits hs he ctx + total min ha hb __diff_hunk drop end
            sb
        end
    end
end
