import stdlib.sl

:asm _start {
    mov rdi, [rsp]
    lea rsi, [rsp+8]
    mov [rel sys_argc], rdi
    mov [rel sys_argv], rsi
    lea r12, [rel dstack_top]
    mov r15, r12
    lea r13, [rel rstack_top]
    ; print "hello world\n" before calling main, from the native stack
    sub rsp, 16
    mov byte [rsp], 'h'
    mov byte [rsp + 1], 'e'
    mov byte [rsp + 2], 'l'
    mov byte [rsp + 3], 'l'
    mov byte [rsp + 4], 'o'
    mov byte [rsp + 5], ' '
    mov byte [rsp + 6], 'w'
    mov byte [rsp + 7], 'o'
    mov byte [rsp + 8], 'r'
    mov byte [rsp + 9], 'l'
    mov byte [rsp + 10], 'd'
    mov byte [rsp + 11], 10
    mov rsi, rsp
    mov rdx, 12
    mov rax, 1
    mov rdi, 1
    syscall
    add rsp, 16
    call main
    mov rax, 0
    cmp r12, r15
    je .no_exit_value
    mov rax, [r12]
    add r12, 8
    .no_exit_value:
    mov rdi, rax
    mov rax, 60
    syscall
};

word main
    24 puti cr
end
 