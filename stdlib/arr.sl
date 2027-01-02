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
import lang/foreach.sl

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
ifdef __L2_CHECK_MEMORY
    2dup swap @ u< not if 2dup swap @ "arr_get" _mc_index end
endif
    arr_addr @
end

# Set element in built-in static array
[*, arr:Arr(a), i:int | a] -> [*]
word arr_set_at
ifdef __L2_CHECK_MEMORY
    2 pick 2 pick swap @ u< not if over 3 pick @ "arr_set_at" _mc_index end
endif
    -rot arr_addr swap !
end

# Free built-in static array allocation produced by list literals.
[* | own arr:Arr(any)] -> [*]
word arr_free
    dup @ 1 + 8 * free
end

# In-place ascending sort of qword elements (signed) at `addr`.  Cells in order but for the last few, or
# in the reverse order, are seen at once.  Else quicksort with no jump that depends on what is compared (the
# median of three as pivot, the smaller part first so the native stack stays O(log n)), with merges for
# parts of up to 32 elements and heapsort for parts past 2 log2 n levels (O(n log n) worst case).
[*, addr:ptr:rdi | len:int:rcx] -> [*]
:asm sort {
    cmp rcx, 2
    jl .done
    lea rsi, [rdi + rcx*8]  ; rdi the part's first cell, rsi its end
    lea rdx, [rdi + 8]
    mov rax, [rdi]
    cmp [rdx], rax
    jl .falls
.rises:                     ; the cells in order from the first on
    mov rax, [rdx]
    add rdx, 8
    cmp rdx, rsi
    je .done
    cmp [rdx], rax
    jge .rises
    jmp .rest
.falls:
    mov rax, [rdx]
    add rdx, 8
    cmp rdx, rsi
    je .reverse
    cmp [rdx], rax
    jl .falls
    lea rdx, [rdi + 8]
.rest:
    mov rax, rsi
    sub rax, rdx
    cmp rax, 64
    ja .parts
.insert:                    ; the few from rdx on, each put where it belongs before it
    mov rax, [rdx]
    mov r8, rdx
.ins_inner:
    mov r9, [r8 - 8]
    cmp r9, rax
    jle .ins_place
    mov [r8], r9
    sub r8, 8
    cmp r8, rdi
    jne .ins_inner
.ins_place:
    mov [r8], rax
    add rdx, 8
    cmp rdx, rsi
    jne .insert
    jmp .done
.reverse:
    sub rsi, 8
.rev_next:
    mov rax, [rdi]
    mov rdx, [rsi]
    mov [rdi], rdx
    mov [rsi], rax
    add rdi, 8
    sub rsi, 8
    cmp rdi, rsi
    jb .rev_next
    jmp .done

.parts:
    push rbp
    sub rsp, 560            ; room for 64 cells, and six to save
    mov rbp, rsp
    bsr rbx, rcx
    add rbx, rbx            ; the levels left: 2 log2 n
.part:
    mov rax, rsi
    sub rax, rdi
    cmp rax, 256
    jbe .small
    dec rbx
    js .heap                ; too deep: heapsort this part
    ; the pivot r8: the median of the first, middle and last
    shr rax, 4
    mov r8, [rdi]
    mov r9, [rdi + rax*8]
    mov r10, [rsi - 8]
    mov r11, r8
    cmp r9, r8
    cmovl r8, r9            ; the lesser of two
    cmovl r9, r11           ; the other
    cmp r10, r9
    cmovl r9, r10
    cmp r9, r8
    cmovg r8, r9
    ; every cell changes places with the one at rdx, which steps on when the
    ; cell was less than the pivot
    mov rdx, rdi
    mov rcx, rdi
.less:
    mov r9, [rcx]
    mov r10, [rdx]
    mov [rcx], r10
    mov [rdx], r9
    xor eax, eax
    cmp r9, r8
    setl al
    lea rdx, [rdx + rax*8]
    add rcx, 8
    cmp rcx, rsi
    jb .less
    cmp rdx, rdi
    jne .split
    ; none is less: those that are the pivot first, where they belong
    mov rcx, rdi
.same:
    mov r9, [rcx]
    mov r10, [rdx]
    mov [rcx], r10
    mov [rdx], r9
    xor eax, eax
    cmp r9, r8
    setle al
    lea rdx, [rdx + rax*8]
    add rcx, 8
    cmp rcx, rsi
    jb .same
    mov rdi, rdx
    jmp .part
.split:
    ; save the larger of [rdi, rdx) and [rdx, rsi), go on with the smaller
    lea rax, [rdi + rsi]
    sub rax, rdx
    cmp rax, rdx
    jb .right_smaller
    push rsi
    push rdx
    push rbx
    mov rsi, rdx
    jmp .part
.right_smaller:
    push rdx
    push rdi
    push rbx
    mov rdi, rdx
    jmp .part

.small:
    ; the cells, then the largest number up to 8, 16 or 32 of them, in the
    ; room; each four in order, then merged
    cmp rax, 8
    jbe .next
    mov [rbp + 512], rbx
    mov ecx, 64
    mov edx, 128
    cmp rax, 64
    cmova ecx, edx
    add edx, edx
    cmp rax, 128
    cmova ecx, edx          ; rcx their bytes
    mov rdx, 0x7fffffffffffffff
    lea r8, [rbp + rax]
    lea r9, [rbp + rcx]
.fill:
    sub r9, 8
    mov [r9], rdx
    cmp r9, r8
    ja .fill
    lea r8, [rdi + rax]
    lea r9, [rbp + rax]
    neg rax
.take:
    mov rdx, [r8 + rax]
    mov [r9 + rax], rdx
    add rax, 8
    jnz .take
    mov r10, rbp
    add rcx, rbp
.four:
    mov rax, [r10]
    mov rbx, [r10 + 8]
    mov rdx, [r10 + 16]
    mov r8, [r10 + 24]
    mov r9, rax
    cmp rbx, rax
    cmovl rax, rbx
    cmovl rbx, r9
    mov r9, rdx
    cmp r8, rdx
    cmovl rdx, r8
    cmovl r8, r9
    mov r9, rax
    cmp rdx, rax
    cmovl rax, rdx
    cmovl rdx, r9
    mov r9, rbx
    cmp r8, rbx
    cmovl rbx, r8
    cmovl r8, r9
    mov r9, rbx
    cmp rdx, rbx
    cmovl rbx, rdx
    cmovl rdx, r9
    mov [r10], rax
    mov [r10 + 8], rbx
    mov [r10 + 16], rdx
    mov [r10 + 24], r8
    add r10, 32
    cmp r10, rcx
    jb .four
    ; merges from one half of the room to the other: of each two runs of rbx
    ; bytes the least to the front and the greatest to the back, until these meet
    mov [rbp + 520], rdi
    mov [rbp + 528], rsi
    sub rcx, rbp
    mov [rbp + 536], rcx
    lea r15, [rbp + 256]    ; the front's place
    mov rdx, -256           ; from there to what is read
    mov ebx, 32
.round:
    mov [rbp + 544], rdx
    add rcx, r15
    mov [rbp + 552], rcx
.pair:
    mov r14, [rbp + 544]
    add r14, r15            ; the runs' first cells
    lea rsi, [r14 + rbx]
    lea r8, [rsi - 8]       ; and last ones
    lea r9, [r8 + rbx]
    lea rdi, [r15 + rbx*2 - 8]
.both:
    mov rax, [r14]
    mov rdx, [rsi]
    xor ecx, ecx
    cmp rdx, rax
    cmovl rax, rdx
    setl cl
    mov [r15], rax
    add r15, 8
    lea rsi, [rsi + rcx*8]
    xor ecx, 1
    lea r14, [r14 + rcx*8]
    mov r10, [r8]
    mov r11, [r9]
    xor ecx, ecx
    cmp r11, r10
    cmovl r11, r10
    setge cl
    mov [rdi], r11
    sub rdi, 8
    lea r8, [r8 + rcx*8 - 8]
    neg rcx
    lea r9, [r9 + rcx*8]
    cmp r15, rdi
    jb .both
    add r15, rbx
    cmp r15, [rbp + 552]
    jb .pair
    mov rcx, [rbp + 536]
    sub r15, rcx
    add ebx, ebx
    cmp rbx, rcx
    jae .back
    mov rdx, [rbp + 544]
    add r15, rdx
    neg rdx
    jmp .round
.back:
    mov rdi, [rbp + 520]
    mov rsi, [rbp + 528]
    mov rbx, [rbp + 512]
    sub r15, rdi
.put:
    mov rax, [rdi + r15]
    mov [rdi], rax
    add rdi, 8
    cmp rdi, rsi
    jb .put
.next:
    cmp rsp, rbp
    je .all
    pop rbx
    pop rdi
    pop rsi
    jmp .part

.heap:
    ; first each cell of the front half down to where it belongs, last to
    ; first; then the greatest to the end, and the last one down from the front
    mov rcx, rsi
    sub rcx, rdi
    shr rcx, 3              ; the heap's size
    mov r8, rcx
    shr r8, 1
.heap_next:
    test r8, r8
    jz .heap_take
    dec r8
    mov rdx, r8             ; the place of the cell rax
    mov rax, [rdi + rdx*8]
    jmp .down
.heap_take:
    dec rcx
    jle .next
    xor edx, edx
    mov rax, [rdi + rcx*8]
    mov r9, [rdi]
    mov [rdi + rcx*8], r9
.down:
    lea r10, [rdx*2 + 1]    ; its first child, or the second when that is greater
    cmp r10, rcx
    jge .down_put
    mov r9, [rdi + r10*8]
    lea r11, [r10 + 1]
    cmp r11, rcx
    jge .one
    cmp [rdi + r11*8], r9
    jle .one
    mov r9, [rdi + r11*8]
    mov r10, r11
.one:
    cmp r9, rax
    jle .down_put
    mov [rdi + rdx*8], r9
    mov rdx, r10
    jmp .down
.down_put:
    mov [rdi + rdx*8], rax
    jmp .heap_next
.all:
    add rsp, 560
    pop rbp
.done:
}
;

# In-place ascending sort of byte elements (unsigned) at `addr`: how often each byte value is there is
# counted, and they are written in order (up to 16 elements: insertion sort; elements in order already
# are seen at once).
[*, addr:ptr:rdi | len:int:rcx] -> [*]
:asm sort8 {
    cmp rcx, 2
    jl .done
    lea rsi, [rdi + rcx]
    lea rdx, [rdi + 1]
    cmp rcx, 16
    ja .rises
.insert:
    movzx eax, byte [rdx]
    mov r8, rdx
.inner:
    movzx r9d, byte [r8 - 1]
    cmp r9d, eax
    jle .place
    mov [r8], r9b
    dec r8
    cmp r8, rdi
    jne .inner
.place:
    mov [r8], al
    inc rdx
    cmp rdx, rsi
    jb .insert
    jmp .done
.rises:
    movzx eax, byte [rdx - 1]
    cmp al, [rdx]
    ja .unsorted
    inc rdx
    cmp rdx, rsi
    jb .rises
    jmp .done
.unsorted:
    mov r8, rdi
    mov r10, 0x0101010101010101
    cmp rcx, 256
    jae .count
    ; counts of a byte each, and room for the sorted ones: they are written there eight
    ; at a time, so past their end too
    sub rsp, 528
    pxor xmm1, xmm1
    mov eax, 240
.clear:
    movdqu [rsp + rax], xmm1
    sub eax, 16
    jns .clear
.tally_few:
    movzx eax, byte [r8]
    inc byte [rsp + rax]
    inc r8
    cmp r8, rsi
    jb .tally_few
    lea r8, [rsp + 256]
    xor r11d, r11d          ; the first of sixteen values
.sixteen:
    movdqu xmm0, [rsp + r11]
    pcmpeqb xmm0, xmm1
    pmovmskb edx, xmm0
    xor edx, 0xffff         ; those that are there
    jz .next
.there:
    bsf eax, edx
    lea r9d, [rdx - 1]
    and edx, r9d
    add eax, r11d
    movzx ecx, byte [rsp + rax]
    imul rax, r10
.eight:
    mov [r8], rax
    cmp ecx, 8
    ja .more
    add r8, rcx
    test edx, edx
    jnz .there
.next:
    add r11d, 16
    cmp r11d, 256
    jb .sixteen
    ; back to where they were, the last sixteen first
    lea r8, [rsp + 256]
    mov rcx, rsi
    sub rcx, rdi
    movdqu xmm0, [r8 + rcx - 16]
    movdqu [rsi - 16], xmm0
.back:
    sub rcx, 16
    jle .few_done
    movdqu xmm0, [r8]
    movdqu [rdi], xmm0
    add r8, 16
    add rdi, 16
    jmp .back
.more:
    add r8, 8
    sub ecx, 8
    jmp .eight
.few_done:
    add rsp, 528
    jmp .done
.count:
    sub rsp, 2048           ; a count for each value
    xor eax, eax
    mov r9, rdi
    mov rdi, rsp
    mov ecx, 256
    rep stosq
    mov rdi, r9
.tally:
    movzx eax, byte [r8]
    inc qword [rsp + rax*8]
    inc r8
    cmp r8, rsi
    jb .tally
    xor eax, eax            ; the value
.value:
    mov rcx, [rsp + rax*8]
    test rcx, rcx
    jz .written
    ; a short run eight at a time, when what that writes too much is still in the array
    lea r9, [rdi + 72]
    cmp r9, rsi
    ja .run
    cmp rcx, 64
    ja .run
    mov r9, rax
    imul r9, r10
    lea rdx, [rdi + rcx]
.short:
    mov [rdi], r9
    add rdi, 8
    cmp rdi, rdx
    jb .short
    mov rdi, rdx
    jmp .written
.run:
    rep stosb
.written:
    inc eax
    cmp eax, 256
    jb .value
    add rsp, 2048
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

each-with Arr arr_len arr_get

# A list of texts, `["a" "b"]`: two cells each.
[* | xs:Arr(str)] -> [* | n:int]
inline word _arr_texts @ 2 / end

[*, xs:Arr(str) | i:int] -> [* | text:str]
inline word _arr_text 16 * + 8 + dup @ as ptr swap 8 + @ end

each-with Arr(str) _arr_texts _arr_text

# Calls callback for each element of the list, first to last, with the
# element's address: `@` reads the element, `!` changes it in the list.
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
[*, addr:ptr:rdi, len:int:rcx | x:int:rdx] -> [* | index:int:rax]
:asm bsearch {
    ; rsi the first index left, rcx the last one, rax the middle: no jump on
    ; which half is next
    xor esi, esi
    dec rcx
.next:
    cmp rsi, rcx
    jg .none
    lea rax, [rsi + rcx]
    shr rax, 1
    lea r8, [rax + 1]
    lea r9, [rax - 1]
    cmp [rdi + rax*8], rdx
    cmovl rsi, r8
    cmovg rcx, r9
    jne .next
    jmp .done
.none:
    mov rax, -1
.done:
}
;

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
[*, addr:ptr:rdi, n:int:rcx | x:int:rdx] -> [* | index:int:rax]
:asm lower_bound {
    ; rsi the first place left, rcx how many: no jump on which half is next;
    ; of many, the middles of both halves are fetched early
    mov rsi, rdi
    test rcx, rcx
    jle .done
    mov rax, rcx
    shr rax, 1
    jz .last
.next:
    sub rcx, rax
    lea r8, [rsi + rax*8]
    cmp rcx, 512
    jb .near
    lea r9, [rcx*4]
    prefetcht0 [rsi + r9]
    prefetcht0 [r8 + r9]
.near:
    cmp [r8 - 8], rdx
    cmovl rsi, r8
    mov rax, rcx
    shr rax, 1
    jnz .next
.last:
    lea r8, [rsi + 8]
    cmp [rsi], rdx
    cmovl rsi, r8
.done:
    mov rax, rsi
    sub rax, rdi
    shr rax, 3
}
;

# The first index of the n ascending cells at addr whose cell is greater
# than x (signed): where x would be inserted after its equals; n when none
# is.
[*, addr:ptr:rdi, n:int:rcx | x:int:rdx] -> [* | index:int:rax]
:asm upper_bound {
    ; rsi the first place left, rcx how many: no jump on which half is next;
    ; of many, the middles of both halves are fetched early
    mov rsi, rdi
    test rcx, rcx
    jle .done
    mov rax, rcx
    shr rax, 1
    jz .last
.next:
    sub rcx, rax
    lea r8, [rsi + rax*8]
    cmp rcx, 512
    jb .near
    lea r9, [rcx*4]
    prefetcht0 [rsi + r9]
    prefetcht0 [r8 + r9]
.near:
    cmp [r8 - 8], rdx
    cmovle rsi, r8
    mov rax, rcx
    shr rax, 1
    jnz .next
.last:
    lea r8, [rsi + 8]
    cmp [rsi], rdx
    cmovle rsi, r8
.done:
    mov rax, rsi
    sub rax, rdi
    shr rax, 3
}
;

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
