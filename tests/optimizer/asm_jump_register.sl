import stdlib.sl

# An :asm body jumping to a register: a jump to a label whose code is that
# jump keeps its label (not the register: `jne rcx` is no instruction),
# and in the SSA form (-O3) a caller takes every register as changed by it
# (its values across the call kept as across a call of a word).

#far [* | x] -> [* | y]
:asm far {
    mov rax, [r12]
    lea rcx, [rel .on]
    test rax, rax
    jne .go
    mov rax, 5
    mov rbx, 55
    mov r14, 66
    mov rsi, 77
    mov rdi, 88
.go:
    jmp rcx
.on:
    add rax, 100
    mov [r12], rax
} ;

#mix [*, a, b | c] -> [* | v]
word mix
    with a b c in
        a @ 3 * b @ 5 * c @ 7 *
        c @ far a @ far +
        + + +
        a @ b @ c @ * * +
    end
end noinline

word main
    13 -4 0 mix puti 32 putc 255 9 1 mix puti 32 putc 0 far puti 32 putc 3 far puti cr
    0
end
