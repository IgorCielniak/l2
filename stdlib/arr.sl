# Native list helpers for L2 list literals.
#
# Layout at address `arr`:
#   [arr + 0]  len   (qword)
#   [arr + 8]  elements start (qword-aligned)
#
# This module targets fixed-layout lists (heap literals and BSS literals).
# Growable dynamic arrays live in stdlib/dyn_arr.sl.

import mem.sl
import quot.sl

# Helper: copy n qwords from src to dst
#arr_copy_elements [*, dst, src | n] -> [*]
word arr_copy_elements
    while dup 0 > do
        over @ 3 pick swap !   # dst = *src
        swap 8 + swap          # src += 8
        rot 8 + -rot           # dst += 8
        1 -
    end
    drop 2drop
end

#arr_item_ptr [*, i | arr] -> [* | ptr]
# The address of element i of the list arr; i is not checked.
word arr_item_ptr
    swap 8 * swap 8 + +
end

#arr_len [* | arr] -> [* | len]
# The number of elements in the list.
word arr_len @ end

#arr_data [* | arr] -> [* | ptr]
# The address of the list's first element.
word arr_data 8 + end

#arr_empty? [* | arr] -> [* | bool]
# 1 when the list has no elements, else 0.
word arr_empty? @ 0 == end

#arr_first [* | arr] -> [* | x]
# The first element; the list must not be empty.
word arr_first 0 arr_get end

#arr_last [* | arr] -> [* | x]
# The last element; the list must not be empty.
word arr_last dup @ 1 - arr_get end

#arr_get [*, arr | i] -> [* | x]
# Get element from built-in static array
word arr_get
    swap arr_item_ptr @
end

#arr_set [*, arr, x | i] -> [*]
# Set element in built-in static array
word arr_set
    rot arr_item_ptr swap !
end

#arr_free [* | arr] -> [*]
# Free built-in static array allocation produced by list literals.
word arr_free
    dup @ 1 + 8 * free
end

#sort [*, addr | len] -> [*]
# In-place ascending sort of qword elements (signed) at `addr`: quicksort (the median of three as
# pivot, the smaller part first so the native stack stays O(log n)), with insertion sort for parts of up
# to 16 elements and heapsort for parts past 2 log2 n levels (O(n log n) worst case).
:asm sort {
    mov rcx, [r12]          ; len
    mov rbx, [r12 + 8]      ; addr
    add r12, 16
    cmp rcx, 2
    jl .done
    xor r11, r11            ; parts saved on the native stack
    xor r14, r14            ; the depth of the part
    bsr r15, rcx
    add r15, r15            ; the depth limit: 2 log2 n
    xor r8, r8              ; lo
    lea r9, [rcx - 1]       ; hi
.part:
    mov rax, r9
    sub rax, r8
    cmp rax, 16
    jl .small
    cmp r14, r15            ; too deep: heapsort this part
    jg .heap
    mov rax, [rbx + r8*8]   ; the pivot: the median of the first, middle and last
    lea rdx, [r8 + r9]
    shr rdx, 1
    mov rdx, [rbx + rdx*8]
    mov r10, [rbx + r9*8]
    cmp rax, rdx
    jle .m1
    xchg rax, rdx
.m1:
    cmp rdx, r10
    jle .m2
    xchg rdx, r10
.m2:
    cmp rax, rdx
    jle .m3
    xchg rax, rdx
.m3:
    mov r10, rdx
    mov rsi, r8             ; i
    mov rdi, r9             ; j
.scan_i:
    mov rax, [rbx + rsi*8]
    cmp rax, r10
    jge .scan_j
    inc rsi
    jmp .scan_i
.scan_j:
    mov rax, [rbx + rdi*8]
    cmp rax, r10
    jle .check
    dec rdi
    jmp .scan_j
.check:
    cmp rsi, rdi
    jg .split
    mov rax, [rbx + rsi*8]
    mov rdx, [rbx + rdi*8]
    mov [rbx + rsi*8], rdx
    mov [rbx + rdi*8], rax
    inc rsi
    dec rdi
    cmp rsi, rdi
    jle .scan_i
.split:
    ; [lo, j] and [i, hi] are left: save the larger, go on with the smaller
    mov rax, rdi
    sub rax, r8
    mov rdx, r9
    sub rdx, rsi
    cmp rax, rdx
    jl .left_smaller
    inc r14
    push r8
    push rdi
    push r14
    inc r11
    mov r8, rsi
    jmp .part
.left_smaller:
    inc r14
    push rsi
    push r9
    push r14
    inc r11
    mov r9, rdi
    jmp .part
.small:
    lea rsi, [r8 + 1]       ; insertion sort of [lo, hi]
.ins_outer:
    cmp rsi, r9
    jg .next
    mov r10, [rbx + rsi*8]
    mov rdi, rsi
.ins_inner:
    cmp rdi, r8
    jle .ins_place
    mov rax, [rbx + rdi*8 - 8]
    cmp rax, r10
    jle .ins_place
    mov [rbx + rdi*8], rax
    dec rdi
    jmp .ins_inner
.ins_place:
    mov [rbx + rdi*8], r10
    inc rsi
    jmp .ins_outer
.next:
    test r11, r11
    jz .done
    pop r14
    pop r9
    pop r8
    dec r11
    jmp .part
.heap:
    ; heapsort of [lo, hi] (the depth limit was passed)
    push r14
    push r15
    lea rsi, [rbx + r8*8]
    mov rcx, r9
    sub rcx, r8
    inc rcx                 ; n
    mov rdi, rcx            ; the heap's size
    mov r10, rcx
    shr r10, 1
.hb_next:
    test r10, r10
    jz .hb_done
    dec r10
    mov rdx, r10
.hb_sift:
    lea rax, [rdx*2 + 1]
    cmp rax, rdi
    jge .hb_next
    lea r14, [rax + 1]
    cmp r14, rdi
    jge .hb_one
    mov r15, [rsi + rax*8]
    mov rcx, [rsi + r14*8]
    cmp r15, rcx
    jge .hb_one
    mov rax, r14
.hb_one:
    mov r14, [rsi + rdx*8]
    mov r15, [rsi + rax*8]
    cmp r14, r15
    jge .hb_next
    mov [rsi + rdx*8], r15
    mov [rsi + rax*8], r14
    mov rdx, rax
    jmp .hb_sift
.hb_done:
.he_next:
    cmp rdi, 1
    jle .he_done
    dec rdi
    mov r14, [rsi + rdi*8]
    xor edx, edx
    mov r15, [rsi + rdx*8]
    mov [rsi + rdx*8], r14
    mov [rsi + rdi*8], r15
.he_sift:
    lea rax, [rdx*2 + 1]
    cmp rax, rdi
    jge .he_next
    lea r14, [rax + 1]
    cmp r14, rdi
    jge .he_one
    mov r15, [rsi + rax*8]
    mov rcx, [rsi + r14*8]
    cmp r15, rcx
    jge .he_one
    mov rax, r14
.he_one:
    mov r14, [rsi + rdx*8]
    mov r15, [rsi + rax*8]
    cmp r14, r15
    jge .he_next
    mov [rsi + rdx*8], r15
    mov [rsi + rax*8], r14
    mov rdx, rax
    jmp .he_sift
.he_done:
    pop r15
    pop r14
    jmp .next
.done:
    ret
}
;

#sort8 [*, addr | len] -> [*]
# In-place ascending sort of byte elements (unsigned) at `addr`: quicksort (the median of three as
# pivot, the smaller part first so the native stack stays O(log n)), with insertion sort for parts of up
# to 16 elements and heapsort for parts past 2 log2 n levels (O(n log n) worst case).
:asm sort8 {
    mov rcx, [r12]          ; len
    mov rbx, [r12 + 8]      ; addr
    add r12, 16
    cmp rcx, 2
    jl .done
    xor r11, r11            ; parts saved on the native stack
    xor r14, r14            ; the depth of the part
    bsr r15, rcx
    add r15, r15            ; the depth limit: 2 log2 n
    xor r8, r8              ; lo
    lea r9, [rcx - 1]       ; hi
.part:
    mov rax, r9
    sub rax, r8
    cmp rax, 16
    jl .small
    cmp r14, r15            ; too deep: heapsort this part
    jg .heap
    movzx rax, byte [rbx + r8]   ; the pivot: the median of the first, middle and last
    lea rdx, [r8 + r9]
    shr rdx, 1
    movzx rdx, byte [rbx + rdx]
    movzx r10, byte [rbx + r9]
    cmp rax, rdx
    jle .m1
    xchg rax, rdx
.m1:
    cmp rdx, r10
    jle .m2
    xchg rdx, r10
.m2:
    cmp rax, rdx
    jle .m3
    xchg rax, rdx
.m3:
    mov r10, rdx
    mov rsi, r8             ; i
    mov rdi, r9             ; j
.scan_i:
    movzx rax, byte [rbx + rsi]
    cmp rax, r10
    jge .scan_j
    inc rsi
    jmp .scan_i
.scan_j:
    movzx rax, byte [rbx + rdi]
    cmp rax, r10
    jle .check
    dec rdi
    jmp .scan_j
.check:
    cmp rsi, rdi
    jg .split
    movzx rax, byte [rbx + rsi]
    movzx rdx, byte [rbx + rdi]
    mov byte [rbx + rsi], dl
    mov byte [rbx + rdi], al
    inc rsi
    dec rdi
    cmp rsi, rdi
    jle .scan_i
.split:
    ; [lo, j] and [i, hi] are left: save the larger, go on with the smaller
    mov rax, rdi
    sub rax, r8
    mov rdx, r9
    sub rdx, rsi
    cmp rax, rdx
    jl .left_smaller
    inc r14
    push r8
    push rdi
    push r14
    inc r11
    mov r8, rsi
    jmp .part
.left_smaller:
    inc r14
    push rsi
    push r9
    push r14
    inc r11
    mov r9, rdi
    jmp .part
.small:
    lea rsi, [r8 + 1]       ; insertion sort of [lo, hi]
.ins_outer:
    cmp rsi, r9
    jg .next
    movzx r10, byte [rbx + rsi]
    mov rdi, rsi
.ins_inner:
    cmp rdi, r8
    jle .ins_place
    movzx rax, byte [rbx + rdi - 1]
    cmp rax, r10
    jle .ins_place
    mov byte [rbx + rdi], al
    dec rdi
    jmp .ins_inner
.ins_place:
    mov byte [rbx + rdi], r10b
    inc rsi
    jmp .ins_outer
.next:
    test r11, r11
    jz .done
    pop r14
    pop r9
    pop r8
    dec r11
    jmp .part
.heap:
    ; heapsort of [lo, hi] (the depth limit was passed)
    push r14
    push r15
    lea rsi, [rbx + r8]
    mov rcx, r9
    sub rcx, r8
    inc rcx                 ; n
    mov rdi, rcx            ; the heap's size
    mov r10, rcx
    shr r10, 1
.hb_next:
    test r10, r10
    jz .hb_done
    dec r10
    mov rdx, r10
.hb_sift:
    lea rax, [rdx*2 + 1]
    cmp rax, rdi
    jge .hb_next
    lea r14, [rax + 1]
    cmp r14, rdi
    jge .hb_one
    movzx r15, byte [rsi + rax]
    movzx rcx, byte [rsi + r14]
    cmp r15, rcx
    jge .hb_one
    mov rax, r14
.hb_one:
    movzx r14, byte [rsi + rdx]
    movzx r15, byte [rsi + rax]
    cmp r14, r15
    jge .hb_next
    mov byte [rsi + rdx], r15b
    mov byte [rsi + rax], r14b
    mov rdx, rax
    jmp .hb_sift
.hb_done:
.he_next:
    cmp rdi, 1
    jle .he_done
    dec rdi
    movzx r14, byte [rsi + rdi]
    xor edx, edx
    movzx r15, byte [rsi + rdx]
    mov byte [rsi + rdx], r14b
    mov byte [rsi + rdi], r15b
.he_sift:
    lea rax, [rdx*2 + 1]
    cmp rax, rdi
    jge .he_next
    lea r14, [rax + 1]
    cmp r14, rdi
    jge .he_one
    movzx r15, byte [rsi + rax]
    movzx rcx, byte [rsi + r14]
    cmp r15, rcx
    jge .he_one
    mov rax, r14
.he_one:
    movzx r14, byte [rsi + rdx]
    movzx r15, byte [rsi + rax]
    cmp r14, r15
    jge .he_next
    mov byte [rsi + rdx], r15b
    mov byte [rsi + rax], r14b
    mov rdx, rax
    jmp .he_sift
.he_done:
    pop r15
    pop r14
    jmp .next
.done:
    ret
}
;

#arr_clone [* | arr] -> [* | arr_copy]
# Clone built-in static array (len header + payload)
word arr_clone
    dup @ 1 +
    dup 8 * alloc
    dup >r
    rot rot
    arr_copy_elements
    r>
end

#sorted [*, addr | len] -> [* | sorted_addr]
# A sorted copy of len qword elements (len * 8 bytes, at least 8: free it
# with `len 8 * free`).
word sorted
    with src n in
        n @ 8 * 8 max alloc
        dup src @ n @ arr_copy_elements
        dup n @ sort
    end
end

#sorted8 [*, addr | len] -> [* | sorted_addr]
# A sorted copy of len bytes (at least 1: free it with `len free`).
word sorted8
    with src n in
        n @ 1 max alloc
        dup src @ n @ memcpy sort8
    end
end

#arr_sort [* | arr] -> [* | arr]
# Sort built-in static array in-place in ascending order.
word arr_sort
    dup >r
    dup 8 +
    swap @
    sort
    r>
end

#arr_sorted [* | arr] -> [* | arr_sorted]
# A sorted copy of arr (ascending, signed); arr is unchanged.  Free the
# copy with arr_free.
word arr_sorted
    arr_clone
    arr_sort
end

#arr_contains? [*, addr | x] -> [* | bool]
# 1 when an element of the list at addr equals x, else 0.
word arr_contains?
    over @ >r >r 8 + r> r>
    for
        2dup swap @ == if 1 nip nip rdrop ret end
        swap 8 + swap
    end 0 nip nip
end

#arr_find [*, addr | x] -> [* | index]
# The index of the first element equal to x, or -1.
word arr_find
    over @ >r >r 8 + r> r>
    0 >r
    for
        2dup swap @ == if rswap r> nip nip rdrop ret end
        swap 8 + swap rswap r> 1 + >r rswap
    end rdrop -1 nip nip
end

#__fw-opener-lex? [* | lexeme] -> [* | flag]
# 1 for the words that open a block closed by `end` (`if` aside; except.sl's
# `try` too).
word __fw-opener-lex?
    dup "for" string-equal? if drop 1 exit end
    dup "try" string-equal? if drop 1 exit end
    dup "while" string-equal? if drop 1 exit end
    dup "with" string-equal? if drop 1 exit end
    dup "match" string-equal? if drop 1 exit end
    dup "foreach" string-equal? if drop 1 exit end
    dup "foreachwith" string-equal? if drop 1 exit end
    dup "upto" string-equal? if drop 1 exit end
    dup "range" string-equal? if drop 1 exit end
    dup "da_foreach" string-equal? if drop 1 exit end
    dup "strlist_foreach" string-equal? if drop 1 exit end
    drop 0
end
compile-only

#__fw-block-token [*, blocks | token] -> [* | closes]
# Follows the blocks open in a body as the compiler reads them: `if`,
# `for`, `while`, `with`, `match`, `try`, the foreach words, `upto` and
# `range` end at `end`,
# `begin` at `again`, and the `if` after an `elif` (blocks in its
# condition passed over), or on the line of an `else`, goes on with that
# chain (it has no `end` of its own).  blocks holds -1 for a block that
# `end` closes, -3 for a `begin`, -2 for an `if`, -4 for an `elif` before
# its `if`, or the line of the `else` an `if` reached.  closes is 1 for the
# `end` of the body itself.
word __fw-block-token
    dup token-line swap token-lexeme
    with blocks line lx in
        lx @ "elif" string-equal? if
            blocks @ list-length if
                blocks @ list-last -2 >= if
                    blocks @ list-pop 2drop drop blocks @ -4 list-append drop
                end
            end
            0 exit
        end
        0
        lx @ "end" string-equal? if
            blocks @ list-length 0 == if
                drop 1
            else
                blocks @ list-pop 2drop drop
            end
        else lx @ "again" string-equal? if
            blocks @ list-length if blocks @ list-pop 2drop drop end
        else lx @ "begin" string-equal? if
            blocks @ -3 list-append drop
        else lx @ "else" string-equal? if
            blocks @ list-length if
                blocks @ list-last -2 >= if
                    blocks @ list-pop 2drop drop blocks @ line @ list-append drop
                end
            end
        else lx @ "if" string-equal? if
            blocks @ list-length if blocks @ list-last dup line @ == swap -4 == or else 0 end if
                blocks @ list-pop 2drop drop
            end
            blocks @ -2 list-append drop
        else lx @ __fw-opener-lex? if
            blocks @ -1 list-append drop
        end
    end
end
compile-only

#__fw-collect-body [*] -> [* | body]
# The tokens up to the `end` closing the block (nested blocks included).
word __fw-collect-body
    list-new list-new
    with body blocks in
    begin
        ct-parser-eof? if
            "unterminated 'foreach', 'foreachwith', 'upto' or 'range' block (missing 'end')" ct-parser-error
        end
        ct-parser-consume
        blocks @ over __fw-block-token if
            drop
            body @ exit
        end
        body @ swap list-append body swap !
    again
    end
end
compile-only

# __fw-append-lex-at [*, out, template | lexeme] -> [* | out]
# The new token keeps the template token's origin.
word __fw-append-lex-at
    token-with-lexeme
    list-append
end
compile-only

#__fw-append-words [*, out, tpl | text] -> [* | out]
# Appends the space-separated words of text to out as tokens, each with the
# template token's origin.
word __fw-append-words
    " " string-split
    with out tpl words in
        0 while dup words @ list-length < do
            out @ tpl @ 2 pick words @ swap list-get __fw-append-lex-at out swap !
            1 +
        end
        drop out @
    end
end
compile-only

#foreach [*] -> [*]
# `arr foreach ... end` runs the body once per element of the list arr,
# first to last, with the element on top of the stack; the body takes it
# and sees the caller's stack under it.  The list's data, the index and
# the length live in a with frame of the loop's own: `ret`, `break` and
# `continue` work as in any with block (nothing to drop), and r@ in the
# body reads that frame, not the counter of a `for` around the loop.
word foreach
    # Capture the 'foreach' token before the body is consumed; it anchors
    # the generated tokens.
    ct-parser-current
    __fw-collect-body
    with tpl body in
        list-new tpl @
        "dup 8 + swap @ 0 swap with __fe_d __upto_i __upto_e in while __upto_i @ __upto_e @ < do __fe_d @ __upto_i @ 8 * + @ __upto_i 1 +!"
        __fw-append-words
        body @ list-extend
        tpl @ "end end" __fw-append-words
        ct-parser-inject
    end
end
immediate
compile-only

#foreachwith [*] -> [*]
# `arr foreachwith x ... end` runs the body once per element of the list
# arr, with the element bound to the local x (read it with `x @`).
word foreachwith
    ct-parser-eof? if
        "missing variable name after 'foreachwith'" ct-parser-error
    end
    ct-parser-consume
    dup token-lexeme dup identifier? 0 == if
        drop drop
        "invalid variable name in 'foreachwith'" ct-parser-error
    end
    drop
    >r

    __fw-collect-body
    r>
    with body name_tok in
        list-new with out in
            out out @ name_tok @ "foreach" __fw-append-lex-at !
            out out @ name_tok @ "with" __fw-append-lex-at !
            out out @ name_tok @ list-append !
            out out @ name_tok @ "in" __fw-append-lex-at !
            out out @ body @ list-extend !
            out out @ name_tok @ "end" __fw-append-lex-at !
            out out @ name_tok @ "end" __fw-append-lex-at !
            out @ ct-parser-inject
        end
    end
end
immediate
compile-only

#__fw-counted [*, tpl, body, w1 | w2] -> [*]
# Injects a counted loop over the body, its index and end in hidden
# locals: w1 w2 (each left out when ""), then
# `with __upto_i __upto_e in while __upto_i @ __upto_e @ < do
# __upto_i @ __upto_i 1 +! <body> end end`.
word __fw-counted
    with tpl body w1 w2 in
        list-new with out in
            w1 @ "" string-equal? not if out out @ tpl @ w1 @ __fw-append-lex-at ! end
            w2 @ "" string-equal? not if out out @ tpl @ w2 @ __fw-append-lex-at ! end
            out out @ tpl @ "with" __fw-append-lex-at !
            out out @ tpl @ "__upto_i" __fw-append-lex-at !
            out out @ tpl @ "__upto_e" __fw-append-lex-at !
            out out @ tpl @ "in" __fw-append-lex-at !
            out out @ tpl @ "while" __fw-append-lex-at !
            out out @ tpl @ "__upto_i" __fw-append-lex-at !
            out out @ tpl @ "@" __fw-append-lex-at !
            out out @ tpl @ "__upto_e" __fw-append-lex-at !
            out out @ tpl @ "@" __fw-append-lex-at !
            out out @ tpl @ "<" __fw-append-lex-at !
            out out @ tpl @ "do" __fw-append-lex-at !
            out out @ tpl @ "__upto_i" __fw-append-lex-at !
            out out @ tpl @ "@" __fw-append-lex-at !
            out out @ tpl @ "__upto_i" __fw-append-lex-at !
            out out @ tpl @ "1" __fw-append-lex-at !
            out out @ tpl @ "+!" __fw-append-lex-at !
            out out @ body @ list-extend !
            out out @ tpl @ "end" __fw-append-lex-at !
            out out @ tpl @ "end" __fw-append-lex-at !
            out @ ct-parser-inject
        end
    end
end
compile-only

#__fw-named [*] -> [* | name]
# `NAME in` after the block's word: its name's token, both read (nil when
# the block has no name: nothing read).
word __fw-named
    0 ct-parser-peek dup nil? if exit end
    1 ct-parser-peek dup nil? if drop drop nil exit end
    token-lexeme "in" string-equal? not if drop nil exit end
    dup token-lexeme identifier? not if drop nil exit end
    ct-parser-consume drop ct-parser-consume drop
end
compile-only

#__fw-named-for [*, tpl, name, body, before | after] -> [*]
# Injects `before for NAME in <body> end after` (before and after
# space-separated words, each left out when "").
word __fw-named-for
    with tpl name body w1 w2 in
        list-new with out in
            w1 @ "" string-equal? not if out out @ tpl @ w1 @ __fw-append-words ! end
            out out @ tpl @ "for" __fw-append-lex-at !
            out out @ name @ list-append !
            out out @ tpl @ "in" __fw-append-lex-at !
            out out @ body @ list-extend !
            out out @ tpl @ "end" __fw-append-lex-at !
            w2 @ "" string-equal? not if out out @ tpl @ w2 @ __fw-append-words ! end
            out @ ct-parser-inject
        end
    end
end
compile-only

#_fw-each-block [*, len_word | get_word] -> [*]
# Compile time: the loop of da_foreach and strlist_foreach over the list
# on the stack, its length read by len_word and its element pushed by
# get_word ([*, list | i]); `NAME in` after the block's word names the index.
word _fw-each-block
    ct-parser-current __fw-named __fw-collect-body
    with lenw getw tpl name body in
        list-new tpl @
        name @ nil? if
            "0 with __fe_a __upto_i in while __upto_i @ __fe_a @ " lenw @ string-append
            " < do __fe_a @ __upto_i @ " string-append getw @ string-append
            " __upto_i 1 +!" string-append
            __fw-append-words
            body @ list-extend
            tpl @ "end end" __fw-append-words
        else
            "with __fe_a in __fe_a @ " lenw @ string-append " for" string-append
            __fw-append-words
            name @ list-append
            tpl @ "in __fe_a @ " name @ token-lexeme string-append " " string-append
            getw @ string-append __fw-append-words
            body @ list-extend
            tpl @ "end end" __fw-append-words
        end
        ct-parser-inject
    end
end
compile-only

#upto [* | n] -> [*]
# `n upto ... end` runs the body n times (none when n <= 0) with the index
# 0, 1, ... n-1 pushed before each run; the body takes it.  The index and
# n live in a with frame of the loop's own: `ret`, `break` and `continue`
# work as in any with block, and r@ in the body reads that frame, not the
# counter of a `for` around the loop.
# `n upto NAME in ... end` names the index instead: the loop is
# `n for NAME in ... end`, NAME pushing the index where the body reads it
# (nothing pushed before each run).
word upto
    ct-parser-current __fw-named
    dup nil? if
        drop __fw-collect-body "0" "swap" __fw-counted exit
    end
    __fw-collect-body "" "" __fw-named-for
end
immediate
compile-only

#range [*, lo | hi] -> [*]
# `lo hi range ... end` runs the body with lo, lo+1, ... hi-1 pushed before
# each run (not at all when hi <= lo), as upto does.
# `lo hi range NAME in ... end` names the index instead (lo, lo+1, ...
# hi-1, NAME pushing it, nothing pushed before each run): a for loop of
# hi - lo turns, with hi kept on the return stack under its counter.
word range
    ct-parser-current __fw-named
    dup nil? if
        drop __fw-collect-body "" "" __fw-counted exit
    end
    __fw-collect-body "dup >r swap - __for_kept" "rdrop" __fw-named-for
end
immediate
compile-only

# foreach, foreachwith, upto and range open blocks that `end` closes: the
# compilers' scans ahead for an `end` (an else-if chain's, a with's) count
# them as such.
#__fw-register [*] -> [*]
word __fw-register
    "foreach" ct-parser-register-block-opener
    "foreachwith" ct-parser-register-block-opener
    "upto" ct-parser-register-block-opener
    "range" ct-parser-register-block-opener
end
immediate
compile-only
__fw-register

# map [*, list_ptr | callback] -> [*]
# callback recieves one argument which is gonna
# be the addr of the element so to get the
# element value you need to do @ but this also
# allows you to modify the original list
# in place from within the callback
word map
    swap dup @
    for
        8 + dup
        2 pick qcall
    end 2drop
end

#bsearch [*, addr, len | x] -> [* | index]
# The index of x among the len ascending qword elements at addr, or -1 when
# it is not there.  With repeated values, any matching index may be returned.
word bsearch
    with addr len x in
        0 len @ 1 - -1
        with lo hi found in
            while lo @ hi @ <= do
                lo @ hi @ + 2 /
                dup 8 * addr @ + @
                dup x @ == if
                    drop found swap !
                    lo hi @ 1 + !
                else
                    x @ < if 1 + lo swap ! else 1 - hi swap ! end
                end
            end
            found @
        end
    end
end

#arr_bsearch [*, arr | x] -> [* | index]
# bsearch over a sorted built-in array (see arr_sort).
word arr_bsearch
    swap dup 8 + swap @ rot bsearch
end

#__sort_ins [*, a, lo, hi | f] -> [*]
# Insertion sort of the cells a[lo..hi) by the comparator f (stable).
word __sort_ins
    with a lo hi f in
        lo @ 1 +
        while dup hi @ < do
            a @ over cell@ over
            with x j in
                while j @ lo @ > if a @ j @ 1 - cell@ x @ f @ qcall 0 > else 0 end do
                    a @ j @ a @ j @ 1 - cell@ cell!
                    j -1 +!
                end
                a @ j @ x @ cell!
            end
            1 +
        end
        drop
    end
end

#__sort_merge [*, src, dst, lo, mid, hi | f] -> [*]
# Merges the sorted runs src[lo..mid) and src[mid..hi) into dst[lo..hi),
# the left run's cell first among equals.
word __sort_merge
    with src dst lo mid hi f in
        lo @ mid @ lo @
        with i j k in
            while i @ mid @ < j @ hi @ < and do
                src @ j @ cell@ src @ i @ cell@ f @ qcall 0 < if
                    dst @ k @ src @ j @ cell@ cell! j 1 +!
                else
                    dst @ k @ src @ i @ cell@ cell! i 1 +!
                end
                k 1 +!
            end
            dst @ k @ cells + src @ i @ cells + mid @ i @ - cells memcpy 2drop
            k mid @ i @ - +!
            dst @ k @ cells + src @ j @ cells + hi @ j @ - cells memcpy 2drop
        end
    end
end

#sort_by [*, addr, n | cmp] -> [*]
# Sorts the n cells at addr in place by the comparator cmp
# [*, a | b] -> [* | order] (negative when a goes first, 0 when either
# order will do, positive when b goes first; math.sl's cmp is one).  The
# sort is stable: cells that compare equal keep their order.
word sort_by
    with a n f in
        n @ 2 < if ret end
        0 while dup n @ < do
            a @ over dup 16 + n @ min f @ __sort_ins
            16 +
        end
        drop
        n @ 16 <= if ret end
        n @ cells alloc a @ 16
        with tmp src w in
            tmp @
            with dst in
                while w @ n @ < do
                    0 while dup n @ < do
                        src @ dst @ 2 pick
                        3 pick w @ + n @ min
                        4 pick w @ 2 * + n @ min
                        f @ __sort_merge
                        w @ 2 * +
                    end
                    drop
                    src @ dst @ src swap ! dst swap !
                    w w @ 2 * !
                end
                src @ a @ != if a @ src @ n @ cells memcpy 2drop end
            end
            tmp @ n @ cells free
        end
    end
end

#lower_bound [*, addr, n | x] -> [* | index]
# The first index of the n ascending cells at addr whose cell is not less
# than x (signed): where x would be inserted before its equals; n when
# all are less.
word lower_bound
    with a n x in
        0 n @
        while 2dup < do
            2dup + 2 / dup a @ swap cell@ x @ < if
                rot drop 1 + swap
            else
                nip
            end
        end
        drop
    end
end

#upper_bound [*, addr, n | x] -> [* | index]
# The first index of the n ascending cells at addr whose cell is greater
# than x (signed): where x would be inserted after its equals; n when none
# is.
word upper_bound
    with a n x in
        0 n @
        while 2dup < do
            2dup + 2 / dup a @ swap cell@ x @ <= if
                rot drop 1 + swap
            else
                nip
            end
        end
        drop
    end
end

#sort_records [*, addr, n, size | cmp] -> [*]
# Sorts the n records of size bytes at addr in place by the comparator
# cmp [*, a | b] -> [* | order], which gets the addresses of two records
# (see sort_by; stable too).
word sort_records
    with a n size f in
        n @ 2 < if ret end
        n @ cells alloc
        with ptrs in
            n @ upto ptrs @ swap dup size @ * a @ + cell! end
            ptrs @ n @ f @ sort_by
            n @ size @ * alloc
            with tmp in
                n @ upto
                    dup size @ * tmp @ + ptrs @ rot cell@ size @ memcpy 2drop
                end
                a @ tmp @ n @ size @ * memcpy 2drop
                tmp @ n @ size @ * free
            end
            ptrs @ n @ cells free
        end
    end
end

#arr_put [* | list] -> [*]
# Writes the list's elements as put_cells does.
word arr_put dup arr_data swap arr_len put_cells end
