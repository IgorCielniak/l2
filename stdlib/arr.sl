# Native list helpers for L2 list literals.
#
# Layout at address `arr`:
#   [arr + 0]  len   (qword)
#   [arr + 8]  elements start (qword-aligned)
#
# This module targets fixed-layout lists (heap literals and BSS literals).
# Growable dynamic arrays live in stdlib/dyn_arr.sl.

import mem.sl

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
# In-place ascending sort of qword elements (signed) at `addr`: quicksort (middle element as
# pivot, the smaller part first so the native stack stays O(log n)), with
# insertion sort for parts of up to 16 elements.
:asm sort {
    mov rcx, [r12]          ; len
    mov rbx, [r12 + 8]      ; addr
    add r12, 16
    cmp rcx, 2
    jl .done
    xor r11, r11            ; parts saved on the native stack
    xor r8, r8              ; lo
    lea r9, [rcx - 1]       ; hi
.part:
    mov rax, r9
    sub rax, r8
    cmp rax, 16
    jl .small
    lea rax, [r8 + r9]
    shr rax, 1
    mov r10, [rbx + rax*8]    ; pivot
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
    push r8
    push rdi
    inc r11
    mov r8, rsi
    jmp .part
.left_smaller:
    push rsi
    push r9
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
    pop r9
    pop r8
    dec r11
    jmp .part
.done:
    ret
}
;

#sort8 [*, addr | len] -> [*]
# In-place ascending sort of byte elements (unsigned) at `addr`: quicksort (middle element as
# pivot, the smaller part first so the native stack stays O(log n)), with
# insertion sort for parts of up to 16 elements.
:asm sort8 {
    mov rcx, [r12]          ; len
    mov rbx, [r12 + 8]      ; addr
    add r12, 16
    cmp rcx, 2
    jl .done
    xor r11, r11            ; parts saved on the native stack
    xor r8, r8              ; lo
    lea r9, [rcx - 1]       ; hi
.part:
    mov rax, r9
    sub rax, r8
    cmp rax, 16
    jl .small
    lea rax, [r8 + r9]
    shr rax, 1
    movzx r10, byte [rbx + rax]    ; pivot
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
    push r8
    push rdi
    inc r11
    mov r8, rsi
    jmp .part
.left_smaller:
    push rsi
    push r9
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
    pop r9
    pop r8
    dec r11
    jmp .part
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
# 1 for the words that open a block closed by `end` (`if` aside).
word __fw-opener-lex?
    dup "for" string-equal? if drop 1 exit end
    dup "while" string-equal? if drop 1 exit end
    dup "with" string-equal? if drop 1 exit end
    dup "match" string-equal? if drop 1 exit end
    dup "foreach" string-equal? if drop 1 exit end
    dup "foreachwith" string-equal? if drop 1 exit end
    drop 0
end
compile-only

#__fw-block-token [*, blocks | token] -> [* | closes]
# Follows the blocks open in a body as the compiler reads them: `if`,
# `for`, `while`, `with`, `match` and the foreach words end at `end`,
# `begin` at `again`, and an `if` on the line of an `else` goes on with
# that else's chain (it has no `end` of its own).  blocks holds -1 for a
# block that `end` closes, -3 for a `begin`, -2 for an `if`, or the line of
# the `else` an `if` reached.  closes is 1 for the `end` of the body itself.
word __fw-block-token
    dup token-line swap token-lexeme
    with blocks line lx in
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
            blocks @ list-length if blocks @ list-last line @ == else 0 end if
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
            "unterminated 'foreach' or 'foreachwith' block (missing 'end')" ct-parser-error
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

#foreach [*] -> [*]
# `arr foreach ... end` runs the body once per element of the list arr,
# first to last, with the element on top of the stack.  The body consumes
# it and keeps the two cells below (data address and index) as they are.
word foreach
    # Capture the 'foreach' token before the body is consumed; it anchors
    # the generated tokens.
    ct-parser-current
    __fw-collect-body
    with tpl body in
        list-new with out in
            out out @ tpl @ "dup" __fw-append-lex-at !
            out out @ tpl @ "@" __fw-append-lex-at !
            out out @ tpl @ "swap" __fw-append-lex-at !
            out out @ tpl @ "8" __fw-append-lex-at !
            out out @ tpl @ "+" __fw-append-lex-at !
            out out @ tpl @ "swap" __fw-append-lex-at !
            out out @ tpl @ "0" __fw-append-lex-at !
            out out @ tpl @ "swap" __fw-append-lex-at !
            out out @ tpl @ "for" __fw-append-lex-at !
            out out @ tpl @ "2dup" __fw-append-lex-at !
            out out @ tpl @ "8" __fw-append-lex-at !
            out out @ tpl @ "*" __fw-append-lex-at !
            out out @ tpl @ "+" __fw-append-lex-at !
            out out @ tpl @ "@" __fw-append-lex-at !
            out out @ body @ list-extend !
            out out @ tpl @ "1" __fw-append-lex-at !
            out out @ tpl @ "+" __fw-append-lex-at !
            out out @ tpl @ "end" __fw-append-lex-at !
            out out @ tpl @ "2drop" __fw-append-lex-at !
            out @ ct-parser-inject
        end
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
        2 pick call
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
