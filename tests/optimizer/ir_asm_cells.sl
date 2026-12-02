import stdlib.sl

# :asm words that keep to their own cells in the SSA form (-O3): only
# their arguments are written to the stack, the values below them and the
# return stack's stay in registers, and a join after such a call on one way
# moves r12 on the other way, its values kept in registers.

#asm_sum [*, a | b] -> [* | s]
:asm asm_sum {
    mov rax, [r12]
    add r12, 8
    add [r12], rax
}
;

#asm_pair [* | a] -> [*, a | b]
:asm asm_pair {
    mov rax, [r12]
    lea rcx, [rax + 1]
    sub r12, 8
    mov [r12], rcx
}
;

# a word called (a loop, local labels, a return in the middle) that keeps
# to its cells and leaves r12 alone: only its arguments written, the
# return stack's values not
#find_byte [*, addr, n | b] -> [*, addr, idx | found]
:asm find_byte {
    mov rax, [r12]
    mov rcx, [r12 + 8]
    mov rdx, [r12 + 16]
    xor rsi, rsi
.loop:
    cmp rsi, rcx
    jge .none
    movzx rdi, byte [rdx + rsi]
    cmp rdi, rax
    je .found
    inc rsi
    jmp .loop
.none:
    mov [r12 + 8], rsi
    mov qword [r12], 0
    ret
.found:
    mov [r12 + 8], rsi
    mov qword [r12], 1
}
;

# one that moves r12 itself: the general way (everything written)
#rot_cells [*, a, b | c] -> [*, b, c | a]
:asm rot_cells {
    sub r12, 8
    mov rax, [r12 + 24]
    mov rcx, [r12 + 16]
    mov [r12 + 24], rcx
    mov rcx, [r12 + 8]
    mov [r12 + 16], rcx
    mov [r12 + 8], rax
    add r12, 8
.done:
}
;

#find_twice [*, s | n] -> [* | v]
word find_twice
    1000 >r 2dup 108 find_byte r> swap >r + nip
    >r 2dup 111 find_byte r> swap >r swap >r nip r> + r> r> * + nip nip
end noinline

#rotated [*, a, b | c] -> [* | v]
word rotated 7 >r rot_cells r> * - * end noinline

# :asm put in place that changes most registers, values living across it:
# they keep registers it changes (rbx and r14 taken), stored when made and
# read back after it
#clobber_most [* | a] -> [* | b]
:asm clobber_most {
    mov rcx, 1
    mov rsi, 2
    mov rdi, 3
    mov r8, 4
    mov r9, r10
    xor rdx, rdx
    xor rax, rax
    add [r12], rcx
}
;

#pressure [*, a, b | c] -> [* | v]
word pressure
    with a b c in
        a @ 1 + b @ 2 * c @ 3 - a @ b @ * b @ c @ + a @ c @ bxor
        a @ b @ + clobber_most
        + + + + + + c @ *
    end
end noinline

#below [*, x, y | z] -> [* | v]
word below
    >r 2dup asm_sum r@ asm_pair asm_sum * + r> + swap -
end noinline

# a call on one way only, the values around it kept
#one_way [*, x | y] -> [* | v]
word one_way
    over 0 > if 2dup asm_sum else 0 end + +
end noinline

word main
    3 4 5 below puti 32 putc -2 10 1 below puti cr
    5 6 one_way puti 32 putc -5 6 one_way puti cr
    "hello world" find_twice puti 32 putc "xyz" find_twice puti cr
    1 2 3 rotated puti cr
    1 2 3 pressure puti 32 putc -5 7 11 pressure puti cr
    0
end
