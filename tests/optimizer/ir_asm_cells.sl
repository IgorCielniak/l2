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
    0
end
