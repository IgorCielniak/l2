# Native list helpers for L2 list literals.
#
# Layout at address `arr`:
#   [arr + 0]  len   (qword)
#   [arr + 8]  elements start (qword-aligned)
#
# This module targets fixed-layout lists (heap literals and BSS literals).
# Growable dynamic arrays live in stdlib/dyn_arr.sl.

import core/mem.sl
import lang/quot.sl
import blk.sl
import lang/short_circuit.sl
import lang/ct_store.sl

# What `[1 2 3]` leaves: a list of a fixed length, its elements of type a.
type Arr(a) ptr

# Copies n cells from src to dst.
[*, dst:ptr, src:ptr | n:int] -> [*]
word arr_copy_elements
    8 * memcpy 2drop
end

# The index of the first of the n cells at addr that is x, or -1.
[*, addr:ptr:rdi, n:int:rcx | x:any:rdx] -> [* | index:int:rax]
:asm _index_of_cell {
    ; rsi the place, rcx the cells left (less 4 in the loop), xmm3 x twice:
    ; four cells at a time, then one by one
    mov rsi, rdi
    movq xmm3, rdx
    punpcklqdq xmm3, xmm3
    sub rcx, 4
    jl .rest
.four:
    movdqu xmm0, [rsi]
    movdqu xmm1, [rsi + 16]
    pcmpeqd xmm0, xmm3             ; (by halves: SSE2 compares no cells)
    pcmpeqd xmm1, xmm3
    movdqa xmm2, xmm0
    shufps xmm0, xmm1, 0x88        ; the low halves of the four
    shufps xmm2, xmm1, 0xdd        ; the high ones
    andps xmm0, xmm2
    movmskps eax, xmm0
    test eax, eax
    jnz .in_four
    add rsi, 32
    sub rcx, 4
    jge .four
.rest:
    add rcx, 4
    jle .none
.one:
    cmp [rsi], rdx
    je .found
    add rsi, 8
    dec rcx
    jnz .one
.none:
    mov rax, -1
    jmp .done
.in_four:
    bsf eax, eax
    lea rsi, [rsi + rax*8]
.found:
    mov rax, rsi
    sub rax, rdi
    shr rax, 3
.done:
}
;

# Reverses the n cells at addr in place.
[*, addr:ptr:rdi | n:int:rcx] -> [*]
:asm _reverse_cells {
    ; rdi from the front and rsi from the back until they meet
    lea rsi, [rdi + rcx*8 - 8]
    jmp .check
.pair:
    mov rax, [rdi]
    mov rdx, [rsi]
    mov [rdi], rdx
    mov [rsi], rax
    add rdi, 8
    sub rsi, 8
.check:
    cmp rdi, rsi
    jb .pair
}
;

# The address of element i of the list arr; i is not checked.
[*, arr:Arr(a) | i:int] -> [* | ptr]
word arr_addr 8 * + 8 + end

# The number of elements in the list.
[* | arr:Arr(a)] -> [* | len:int]
word arr_len @ end

# The address of the list's first element.
[* | arr:Arr(a)] -> [* | ptr]
word arr_data 8 + end

# 1 when the list has no elements, else 0.
[* | arr:Arr(a)] -> [* | bool]
word arr_empty? @ 0 == end

# The first element; the list must not be empty.
[* | arr:Arr(a)] -> [* | a]
word arr_first 0 arr_get end

# The last element; the list must not be empty.
[* | arr:Arr(a)] -> [* | a]
word arr_last dup @ 1 - arr_get end

# Get element from built-in static array
[*, arr:Arr(a) | i:int] -> [* | a]
word arr_get
    arr_addr @
end

# Set element in built-in static array
[*, arr:Arr(a), i:int | a] -> [*]
word arr_set_at -rot arr_addr swap ! end

# Free built-in static array allocation produced by list literals.
[* | arr:Arr(any)] -> [*]
word arr_free
    dup @ 1 + 8 * free
end

# In-place ascending sort of qword elements (signed) at `addr`: quicksort (the median of three as
# pivot, the smaller part first so the native stack stays O(log n)), with insertion sort for parts of up
# to 16 elements and heapsort for parts past 2 log2 n levels (O(n log n) worst case).
[*, addr:ptr:rbx | len:int:rcx] -> [*]
:asm sort {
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
}
;

# In-place ascending sort of byte elements (unsigned) at `addr`: quicksort (the median of three as
# pivot, the smaller part first so the native stack stays O(log n)), with insertion sort for parts of up
# to 16 elements and heapsort for parts past 2 log2 n levels (O(n log n) worst case).
[*, addr:ptr:rbx | len:int:rcx] -> [*]
:asm sort8 {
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
}
;

# Clone built-in static array (len header + payload)
[* | arr:Arr(a)] -> [* | own arr_copy:Arr(a)]
word arr_clone
    dup @ 1 +
    dup 8 * alloc
    dup >r
    rot rot
    arr_copy_elements
    r>
end
must-use

# A sorted copy of len qword elements (len * 8 bytes, at least 8: free it
# with `len 8 * free`).
[*, addr:ptr | len:int] -> [* | own sorted_addr:ptr]
word sorted
    let src n in
        n 8 * 8 max alloc
        dup src n arr_copy_elements
        dup n sort
    end
end

# A sorted copy of len bytes (at least 1: free it with `len free`).
[*, addr:ptr | len:int] -> [* | own sorted_addr:ptr]
word sorted8
    let src n in
        n 1 max alloc
        dup src n memcpy sort8
    end
end

# Sort built-in static array in-place in ascending order.
[* | arr:Arr(a)] -> [* | arr:Arr(a)]
word arr_sort
    dup >r
    dup 8 +
    swap @
    sort
    r>
end

# A sorted copy of arr (ascending, signed); arr is unchanged.  Free the
# copy with arr_free.
[* | arr:Arr(a)] -> [* | own arr_sorted:Arr(a)]
word arr_sorted
    arr_clone
    arr_sort
end

# 1 when an element of the list at addr equals x, else 0.
[*, addr:Arr(a) | x:a] -> [* | bool]
word arr_contains?
    arr_find 0 >=
end

# The index of the first element equal to x, or -1.
[*, addr:Arr(a) | x:a] -> [* | index:int]
word arr_find
    swap dup 8 + swap @ rot _index_of_cell
end

# The tokens up to the `end` closing the block (nested blocks included, those of
# words that register as block openers too).
[*] -> [* | body:any]
word __fw-collect-body
    ct-parser-collect-block not if
        "unterminated 'foreach' or 'range' block (missing 'end')" ct-parser-error
    end
end
compile-only

# The new token keeps the template token's origin.
[*, out:a, template:any | lexeme:any] -> [* | out:a]
word __fw-append-lex-at
    token-with-lexeme
    list-append
end
compile-only

# Appends the space-separated words of text to out as tokens, each with the
# template token's origin.
[*, out:a, tpl:any | text:any] -> [* | out:a]
word __fw-append-words
    " " string-split
    let out_ tpl words in
        0 while dup words list-length < do
            out_ tpl 2 pick words swap list-get __fw-append-lex-at out_!
            1 +
        end
        drop out_
    end
end
compile-only

# `NAME in` after the block's word: its name's token, both read (nil when
# the block has no name: nothing read).
[*] -> [* | name:any]
word __fw-named
    0 ct-parser-peek dup nil? if exit end
    1 ct-parser-peek dup nil? if drop drop nil exit end
    token-lexeme "in" string-equal? not if drop nil exit end
    dup token-lexeme identifier? not if drop nil exit end
    ct-parser-consume drop ct-parser-consume drop
end
compile-only

# The loop over what has a length, read by len_word, and elements by their
# index, which get_word ([*, list | i]) pushes; name: the index's token, or nil.
[*, len_word:any, get_word:any, tpl:any, name:any | body:any] -> [*]
word __fe-counted
    let lenw getw tpl name body in
        list-new tpl
        name nil? if
            "0 let __fe_a __fe_i in while __fe_i __fe_a " lenw string-append
            " < do __fe_a __fe_i " string-append getw string-append
            " __fe_i 1 + __fe_i!" string-append
            __fw-append-words
            body list-extend
            tpl "end end" __fw-append-words
        else
            "let __fe_a in __fe_a " lenw string-append " for" string-append
            __fw-append-words
            name list-append
            tpl "in __fe_a " name token-lexeme string-append " " string-append
            getw string-append __fw-append-words
            body list-extend
            tpl "end end" __fw-append-words
        end
        ct-parser-inject
    end
end
compile-only

# The loop over an Arr: its data and its length are read once.
[*, tpl:any | body:any] -> [*]
word __fe-cells
    let tpl body in
        list-new tpl
        "dup 8 + swap @ 0 swap let __fe_d __fe_i __fe_n in while __fe_i __fe_n < do __fe_d __fe_i 8 * + @ 1 __fe_i+!"
        __fw-append-words
        body list-extend
        tpl "end end" __fw-append-words
        ct-parser-inject
    end
end
compile-only

# The loop over what gives one value after the other: pull_word ([* | it]) leaves
# the next and 1, or only 0.
[*, pull_word:any, tpl:any | body:any] -> [*]
word __fe-pulled
    let pull tpl body in
        list-new tpl "let __fe_g in while __fe_g " pull string-append " do" string-append __fw-append-words
        body list-extend
        tpl "end end" __fw-append-words
        ct-parser-inject
    end
end
compile-only

# A type as it is written, `List` or `List(str)`, read: its full name.
[*] -> [* | name:any]
word __fe-type
    ct-parser-consume token-lexeme
    0 ct-parser-peek token-lexeme "(" string-equal? if
        begin
            ct-parser-consume token-lexeme let w in
                w string-append
                w ")" string-equal? if break end
                0 ct-parser-peek token-lexeme ")" string-equal? w "(" string-equal? or not if " " string-append end
            end
        again
    end
    dup ct-kind-info dup nil? if drop "'" swap string-append "' is no type" string-append ct-parser-error end
    nip "name" map-get drop
end
compile-only

# `each-with TYPE LEN GET` says how foreach goes over a TYPE: LEN leaves how many
# elements it has, GET ([*, it | i]) the element i.  `each-with TYPE PULL`: PULL
# leaves the next value and 1, or 0 at the end.
[*] -> [*]
word each-with
    ct-parser-current token-line __fe-type let line type in
        list-new
        begin
            0 ct-parser-peek dup nil? if drop break end
            token-line line != if break end
            ct-parser-consume token-lexeme list-append
        again
        "foreach " type string-append swap ct-store-set
    end
end
immediate
compile-only

# How foreach goes over the type of that name, or over what it is made of: the
# words of its each-with (nil: it has none).
[* | type:any] -> [* | way:any]
word __fe-way
    begin
        let type in
            type nil? if nil exit end
            "foreach " type string-append ct-store-get if exit end drop
            type ct-kind-info dup nil? if exit end
            "base" map-get drop
            dup type string-equal? if drop nil exit end
        end
    again
end
compile-only

# `xs foreach ... end` runs the body once per element of xs, first to last,
# with the element on top of the stack; the body takes it and sees the
# caller's stack under it.  `xs foreach let p:Person in ... end end` names the
# element, `xs foreach i in ... end` the index.
#
# The type of xs says which words read it: a List's, a List(str)'s, those of
# a list `[1 2 3]`, of a Gen, or of another type with an each-with.  Where the
# type is not known `xs as List foreach` says it.
#
# xs and the index are let locals of the loop's own: `ret`, `break` and
# `continue` work as in any let block (nothing to drop), and r@ in the body
# reads that frame, not the counter of a `for` around the loop.  The length
# is read at each turn (but an Arr's), so the body may push to or pop from xs;
# with a named index it is read once.
[*] -> [*]
word foreach
    # (the token anchors the generated ones, taken before the body is read)
    0 ct-kind-top ct-parser-current
    let type tpl in
        type __fe-way let way in
            way nil? if
                type nil? or-if type "ptr" string-equal? end if "foreach does not know the type of what it goes over: say it, `xs as List foreach` or `let xs:List in`"
                else "foreach cannot go over a '" type string-append "': its library has no `each-with` for it (`xs as List foreach` when it is a list)" string-append end
                ct-parser-error
            end
            __fw-named __fw-collect-body let name body in
                way 0 list-get let first in
                    way list-length 1 == if
                        name nil? not if "this foreach has no index" ct-parser-error end
                        first tpl body __fe-pulled
                    elif name nil? and-if first "arr_len" string-equal? end if tpl body __fe-cells
                    else first way 1 list-get tpl name body __fe-counted end
                end
            end
        end
    end
end
immediate
compile-only

each-with Arr arr_len arr_get

# `lo hi range NAME in ... end` runs the body with NAME lo, lo+1, ... hi-1 (not
# at all when hi <= lo): a for loop of hi - lo turns, with hi kept on the
# return stack under its counter.
[*] -> [*]
word range
    ct-parser-current __fw-named
    dup nil? if "'range' needs a name for its index: `lo hi range NAME in ... end`" ct-parser-error end
    __fw-collect-body
    let tpl name body in
        list-new tpl "dup >r swap - __for_kept for" __fw-append-words
        name list-append
        tpl "in" __fw-append-words
        body list-extend
        tpl "end rdrop" __fw-append-words
        ct-parser-inject
    end
end
immediate
compile-only

# foreach and range open blocks that `end` closes: the compiler's scans ahead
# for an `end` (an else-if chain's, a let's) count them as such.
[*] -> [*]
word __fw-register
    "foreach" ct-parser-register-block-opener
    "range" ct-parser-register-block-opener
end
immediate
compile-only
__fw-register

# callback recieves one argument which is gonna
# be the addr of the element so to get the
# element value you need to do @ but this also
# allows you to modify the original list
# in place from within the callback: callback
[*, list_ptr:ptr | callback:(... item:ptr -> ...)] -> [*]
word map
    let p:ptr f:ptr in
        p @ for
            8 p+!
            p f qcall
        end
    end
end

# The index of x among the len ascending qword elements at addr, or -1 when
# it is not there.  With repeated values, any matching index may be returned.
[*, addr:ptr, len:int | x:int] -> [* | index:int]
word bsearch
    let addr len x in
        0 len 1 - -1
        let lo hi found in
            while lo hi <= do
                lo hi + 2 /
                dup 8 * addr + @
                dup x == if
                    drop found!
                    hi 1 + lo!
                else
                    x < if 1 + lo! else 1 - hi! end
                end
            end
            found
        end
    end
end

# bsearch over a sorted built-in array (see arr_sort).
[*, arr:Arr(a) | int] -> [* | index:int]
word arr_bsearch
    swap dup 8 + swap @ rot bsearch
end

# Insertion sort of the cells from first to end by the comparator
# f (stable).
[*, first:ptr, end:ptr | f:(a:any b:any -> order:int)] -> [*]
word __sort_ins
    let first end_ f in
        first 8 + let i in
            while i end_ < do
                i i @ let p x in
                    while p first > and-if p 8 - @ x f qcall 0 > end do
                        p p 8 - @ !
                        -8 p+!
                    end
                    p x !
                end
                8 i+!
            end
        end
    end
end

# Merges the sorted runs of cells from i to mid and from mid to end into
# those at k by f, the left run's cell first among
# equals.
[*, k:ptr, i:ptr, mid:ptr, end:ptr | f:(a:any b:any -> order:int)] -> [*]
word __sort_merge
    let k i mid end_ f in
        mid end_ < and-if mid @ mid 8 - @ f qcall 0 < end not if
            # (in order as they are)
            k i end_ i - memcpy 2drop ret
        end
        mid i @ mid @ let j a b in
            begin
                b a f qcall 0 < if
                    k b ! 8 k+!
                    8 j+!
                    j end_ == if break end
                    j @ b!
                else
                    k a ! 8 k+!
                    8 i+!
                    i mid == if break end
                    i @ a!
                end
            again
            # what is left of one of them
            k i mid i - memcpy 2drop
            k mid i - + j end_ j - memcpy 2drop
        end
    end
end

# Sorts the n cells at addr in place by the comparator cmp (negative when a goes first, 0 when either
# order will do, positive when b goes first; math.sl's cmp is one).  The
# sort is stable: cells that compare equal keep their order.
[*, addr:ptr, n:int | cmp:(a:any b:any -> order:int)] -> [*]
word sort_by
    let a n f in
        n 2 < if ret end
        n cells let size in
            0 while dup size < do
                a over + a 2 pick 128 + size min + f __sort_ins
                128 +
            end
            drop
            size 128 <= if ret end
            size blk_alloc dup a 128 let tmp dst src w in
                while w size < do
                    0 while dup size < do
                        let at in
                            dst at + src at + src at w + size min + src at w 2 * + size min + f __sort_merge
                            at w 2 * +
                        end
                    end
                    drop
                    src dst src! dst!
                    w 2 * w!
                end
                src a != if a src size memcpy 2drop end
                tmp size blk_free
            end
        end
    end
end

# The first index of the n ascending cells at addr whose cell is not less
# than x (signed): where x would be inserted before its equals; n when
# all are less.
[*, addr:ptr, n:int | x:int] -> [* | index:int]
word lower_bound
    let a n x in
        0 n
        while 2dup < do
            2dup + 2 / dup a swap cell@ x < if
                rot drop 1 + swap
            else
                nip
            end
        end
        drop
    end
end

# The first index of the n ascending cells at addr whose cell is greater
# than x (signed): where x would be inserted after its equals; n when none
# is.
[*, addr:ptr, n:int | x:int] -> [* | index:int]
word upper_bound
    let a n x in
        0 n
        while 2dup < do
            2dup + 2 / dup a swap cell@ x <= if
                rot drop 1 + swap
            else
                nip
            end
        end
        drop
    end
end

# Sorts the n records of size bytes at addr in place by the comparator
# cmp, which gets the addresses of two records
# (see sort_by; stable too).
[*, addr:ptr, n:int, size:int | cmp:(a:ptr b:ptr -> order:int)] -> [*]
word sort_records
    let a n size f in
        n 2 < if ret end
        n cells blk_alloc
        let ptrs in
            n for i in ptrs i dup size * a + cell! end
            ptrs n f sort_by
            n size * blk_alloc
            let tmp in
                n for i in
                    i size * tmp + ptrs i cell@ size memcpy 2drop
                end
                a tmp n size * memcpy 2drop
                tmp n size * blk_free
            end
            ptrs n cells blk_free
        end
    end
end

# Writes the list's elements as put_cells does.
[* | list:Arr(a)] -> [*]
word arr_put dup arr_data swap arr_len put_cells end
