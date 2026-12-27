import stdlib/mem.sl

:asm brk {
    mov rdi, [r12]
    add r12, 8
    mov rax, 12
    syscall
    sub r12, 8
    mov [r12], rax
} ;

# Moving the program break up by a page: brk returns the new break, 4096
# above the old one.
word main
    brk_current dup as int puti cr
    dup 4096 + brk swap - puti cr
    0
end
