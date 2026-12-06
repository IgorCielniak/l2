# Without the stdlib, the peephole's rewrites into words the program does
# not define (`1 +` to inc, `drop drop` to 2drop, `0 ==` to not, `16 *` to
# shl, ...) are not made: these words stay calls of the program's own.
:asm dup { mov rax, [r12]
 sub r12, 8
 mov [r12], rax } ;
:asm drop { add r12, 8 } ;
:asm swap { mov rax, [r12]
 mov rbx, [r12 + 8]
 mov [r12], rbx
 mov [r12 + 8], rax } ;
:asm over { mov rax, [r12 + 8]
 sub r12, 8
 mov [r12], rax } ;
:asm + { mov rax, [r12]
 add r12, 8
 add [r12], rax } ;
:asm - { mov rax, [r12]
 add r12, 8
 sub [r12], rax } ;
:asm * { mov rax, [r12]
 add r12, 8
 imul rax, [r12]
 mov [r12], rax } ;
:asm == { mov rax, [r12]
 add r12, 8
 cmp [r12], rax
 sete al
 movzx eax, al
 mov [r12], rax } ;
:asm putc { mov rax, [r12]
 mov [rsp - 8], al
 lea rsi, [rsp - 8]
 add r12, 8
 mov eax, 1
 mov edi, 1
 mov edx, 1
 syscall } ;

word main
    # 'A' (65), through each rewrite
    4 16 * 1 + 1 +
    1 2 drop drop
    3 4 over over drop drop drop drop
    dup 5 swap drop
    0 == 1 - -1 * +
    1 - -1 +
    putc 10 putc
    0
end
