# fuzzy - texts that hold what was typed, the best first
#
#   names "strct" fuzzy_order foreach let i:int in names i strlist_get puts end end
#
#   "src main" fuzzy_new let f in
#       f "src/web/main.sl" fuzzy_score puti cr     # above 0: it matches, how well
#       f "README.md" fuzzy_score puti cr           # -1: it does not
#       f fuzzy_free
#   end
#
# A text matches when it has the letters of what was typed in their order, with any others
# between them; capitals count as small letters (ASCII).  Words with a blank between them have to match
# each, in any order.  A match is the better the more letters stand side by side, and when they
# begin a part of the name: after / _ - . or a blank, or a capital after a small letter.  Of all
# ways to find the letters in the text the best one counts.
#
# A Fuzzy is what was typed, made ready: one for each thread.

import stdlib.sl
import hma.sl
import dyn_arr.sl
import strs.sl
import lang/short_circuit.sl

const __FZ_MOST 4096        # bytes of a text that are looked at

struct Fuzzy
    field text ptr              # what was typed, in small letters
    field text_len int
    field letters ptr           # of each byte where it is last in text, from 1, 0: nowhere (256 of 32 bits)
    field rows ptr              # of each letter of text a __FZ_ROW
end

# A letter's row: [+0] the best score with the letters of its word up to it found and it
# the last one found, [+8] where that was, [+16] the best such score so far, [+24] the
# same letter's place before it in text, from 1, 0 for none.
const __FZ_ROW 32

# What was typed, made ready; free it with fuzzy_free.
[*, query:ptr | query_len:int] -> [* | own f:Fuzzy]
word fuzzy_new
    str_copy to_lower! let q qn in
        Fuzzy.size halloc let f:Fuzzy in
            q f.text! qn f.text_len!
            1024 halloc dup 1024 memzero f.letters!
            qn 1 + __FZ_ROW * halloc f.rows!
            qn for i in
                f.letters@ q i + u8@ 4 * + let last in
                    last u32@ f.rows@ i __FZ_ROW * + 24 + swap !
                    last i 1 + u32!
                end
            end
            # (a capital is its small letter)
            26 for i in f.letters@ 'A' i + 4 * + dup 128 + u32@ u32! end
            f
        end
    end
end
must-use

[* | own f:Fuzzy] -> [*]
word fuzzy_free
    let f:Fuzzy in f.text@ hfree f.letters@ hfree f.rows@ hfree f hfree end
end

[* | byte:int] -> [* | byte:int]
word __fz_small dup is? ['A'..'Z'] if 32 + end end

# What a letter found at i adds.
[*, text:ptr, i:int | name_at:int] -> [* | score:int]
word __fz_gain
    let a i name in
        i 0 == if 1 else
            a i + 1 - u8@ let before in
                before is? ['/' | '_' | '-' | '.' | ' ']
                before is? ['a'..'z'] a i + u8@ is? ['A'..'Z'] and or
            end
        end
        if 30 else 10 end
        i name >= if 5 + end
    end
end

# Where the last part of a path begins.
[*, text:ptr | text_len:int] -> [* | at:int]
inline word __fz_name '/' last_index_of_byte 1 + end

# Where the term's first letter is, when all its letters are in the text in their order;
# else -1.
[*, text:ptr:rsi, text_len:int:rcx, term:ptr:rdi | term_len:int:rdx] -> [* | at:int:rax]
:asm __fz_in? {
    mov r10, rsi
    add rcx, rsi
    add rdx, rdi
    mov rax, -1                    ; where the first one is
.letter:
    ; the letter in r8d, and as a capital in r9d
    movzx r8d, byte [rdi]
    mov r9d, r8d
    lea r11d, [r8 - 97]
    cmp r11d, 26
    jae .look
    sub r9d, 32
.look:
    cmp rsi, rcx
    jae .none
    movzx r11d, byte [rsi]
    inc rsi
    cmp r11d, r8d
    je .found
    cmp r11d, r9d
    jne .look
.found:
    test rax, rax
    jns .next
    lea rax, [rsi - 1]
    sub rax, r10
.next:
    inc rdi
    cmp rdi, rdx
    jb .letter
    jmp .done
.none:
    mov rax, -1
.done:
}
;

# The best scores of the term (from and to: its place in what was typed) with its letters
# found at i or after it, where its first one is: put in its rows.
[*, f:ptr:rsi, text:ptr:rdi, i:int:rcx, text_len:int:rdx, name_at:int:r8, from:int:r9 | to:int:r10] -> [*]
:asm __fz_scores {
    push rbx
    push rbp
    mov r11, [rsi + 16]            ; the places of the letters
    mov rsi, [rsi + 24]            ; the rows
    push rdx
    push r8
    ; (r9 the term's first row, r10 the end of its last one)
    shl r9, 5
    shl r10, 5
    add r9, rsi
    add r10, rsi
    mov rax, r9
.clear:
    mov qword [rax + 8], -2
    mov qword [rax + 16], -1
    add rax, 32
    cmp rax, r10
    jb .clear
.byte:
    cmp rcx, [rsp + 8]
    jae .out
    movzx eax, byte [rdi + rcx]
    mov ebx, [r11 + rax*4]
    inc rcx
    test ebx, ebx
    jz .byte
    ; what a letter found here adds (r8): more at the start of a part of the name,
    ; after a mark or as a capital after a small letter, and more in the last part
    mov r8d, 30
    cmp rcx, 1
    je .part
    movzx edx, byte [rdi + rcx - 2]
    sub eax, 65
    lea ebp, [rdx - 97]
    cmp eax, 26
    jae .marks
    cmp ebp, 26
    jb .part
.marks:
    cmp edx, '_'
    je .part
    cmp edx, '/'
    ja .middle
    mov rax, 0xe00100000000
    bt rax, rdx
    jc .part
.middle:
    mov r8d, 10
.part:
    lea rax, [r8 + 5]
    cmp rcx, [rsp]
    cmovg r8, rax
    ; each place of the letter in the term, from the last one, so that the row before it is
    ; still the one of the byte before
.place:
    shl rbx, 5
    lea rbx, [rsi + rbx - 32]      ; its row
    cmp rbx, r10
    jae .before
    xor eax, eax
    cmp rbx, r9
    jb .byte
    je .score
    mov rax, [rbx - 16]            ; the best one so far of the letter before it
    lea rdx, [rcx - 2]
    cmp rdx, [rbx - 24]
    jne .any
    ; (that one stands right before it)
    mov rdx, [rbx - 32]
    add rdx, 25
    cmp rdx, rax
    cmovg rax, rdx
.any:
    test rax, rax
    js .before
.score:
    add rax, r8
    mov [rbx], rax
    lea rdx, [rcx - 1]
    mov [rbx + 8], rdx
    cmp rax, [rbx + 16]
    jle .before
    mov [rbx + 16], rax
.before:
    mov rbx, [rbx + 24]
    test rbx, rbx
    jnz .place
    jmp .byte
.out:
    add rsp, 16
    pop rbp
    pop rbx
}
;

# The best score of one term in the text, -1 when it is not there.
[*, f:Fuzzy, text:ptr, text_len:int, name_at:int, from:int | to:int] -> [* | score:int]
word __fz_term
    let f:Fuzzy a n name from to in
        a n f.text@ from + to from - __fz_in? let at in
            at 0 < if -1 ret end
            f a at n name from to __fz_scores
            f.rows@ to __FZ_ROW * + 16 - @
        end
    end
end

# The next term from i on: where it begins and ends (begin = end: no more).
[*, f:Fuzzy | i:int] -> [*, from:int | to:int]
word __fz_next
    let f:Fuzzy i in
        while i f.text_len@ < and-if f.text@ i + u8@ ' ' == end do 1 i+! end
        i
        while i f.text_len@ < and-if f.text@ i + u8@ ' ' != end do 1 i+! end
        i
    end
end

# How well the text matches: -1 when it does not, 0 when nothing was typed.
[*, f:Fuzzy, text:ptr | text_len:int] -> [* | score:int]
word fuzzy_score
    0 0 let f:Fuzzy a n at score in
        n __FZ_MOST min n!
        a n __fz_name let name in
            begin
                f at __fz_next let from to in
                    from to == if score ret end
                    f a n name from to __fz_term
                    dup 0 < if ret end
                    score + score! to at!
                end
            again
        end
    end
end

# The bytes of the text that the letters were found at, in order; one that two words have, twice (none when it does not match):
# what a list shows in bold.
[*, f:Fuzzy, text:ptr | text_len:int] -> [* | own at:List(int)]
word fuzzy_marks
    0 let f:Fuzzy a n at in
        n __FZ_MOST min n!
        8 da_new let marks in
            f a n fuzzy_score 0 <= if marks ret end
            a n __fz_name let name in
                begin
                    f at __fz_next let from to in
                        from to == if marks da_sort ret end
                        marks a n name f.text@ from + to from - __fz_trace marks!
                        to at!
                    end
                again
            end
        end
    end
end
must-use

# The places of one term that is there, put on the list: all scores are kept this time.
[*, own marks:List(int), text:ptr, text_len:int, name_at:int, term:ptr | term_len:int] -> [* | own marks:List(int)]
word __fz_trace
    let marks a n name t tn in
        # (all[i * tn + j]: letter j found at i; after them for each letter its best one yet)
        n 1 + tn * cells halloc dup n tn * cells + let all bests in
            tn for j in bests j -1 cell! end
            n for i in
                all i tn * cells + let row in
                    # (from the last letter: bests is still without this byte)
                    tn for k in
                        tn 1 - k - let j in
                            row j -1 cell!
                            a i + u8@ __fz_small t j + u8@ == if
                                j 0 == if 0 else
                                    bests j 1 - cell@
                                    i if row j 1 - tn - cell@ dup 0 >= if 25 + end max end
                                end
                                dup 0 >= if
                                    a i name __fz_gain +
                                    row j 2 pick cell!
                                    bests j cell@ max bests j rot cell!
                                else drop end
                            end
                        end
                    end
                end
            end
            # (back from the best end)
            -1 -1 let best end_ in
                n for i in all i tn * tn + 1 - cell@ dup best > if best! i end_! else drop end end
                tn for k in
                    marks end_ da_push marks!
                    tn 1 - k - let j in j 0 > if all tn end_ j __fz_before end_! drop end end
                end
            end
            all hfree
        end
        marks
    end
end

# The best of letter j - 1 before i: its score, with what standing side by side adds, and its place.
[*, all:ptr, tn:int, i:int | j:int] -> [*, score:int | at:int]
word __fz_before
    -1 -1 let all tn i j best at in
        i for k in
            all k tn * j + 1 - cell@
            dup 0 >= k 1 + i == and if 25 + end
            dup best >= over 0 >= and if best! k at! else drop end
        end
        best at
    end
end

# The numbers of the texts that match, the best first; of two alike the shorter one, then the
# one that comes first.  All of them in their order when nothing was typed.
[*, texts:List(str), query:ptr | query_len:int] -> [* | own order:List(int)]
word fuzzy_order
    fuzzy_new let texts f in
        texts strlist_len let count in
            f 0 __fz_next == if
                # (nothing was typed)
                f fuzzy_free
                count da_new let order in count for i in order i da_push order! end order end ret
            end
            count da_new count da_new let keys order in
                count for i in
                    texts i strlist_get let a n in
                        f a n fuzzy_score dup 0 >= if
                            # (one number to sort by: the score turned round, the length, the place)
                            0x7fffff swap - 0 max 12 shl __FZ_MOST 1 - n min bor
                            28 shl i bor
                            keys swap da_push keys!
                        else drop end
                    end
                end
                keys da_sort keys!
                keys da_len for i in order keys i da_get 0xfffffff band da_push order! end
                keys da_free f fuzzy_free
                order
            end
        end
    end
end
must-use
