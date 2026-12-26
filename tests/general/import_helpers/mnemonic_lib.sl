# Words named as instructions of the processor, and :asm words that have the
# instructions (import_mnemonics.sl).
word cmp - end
word add 1 + end
word sete drop end
const LIM 7
inline :asm same? [*, a:int:rdi | b:int:rsi] -> [* | f:int:rax] {
    cmp rdi, rsi    ; cmp
    sete al
    movzx eax, al
} ;
:asm low [*, a:int:rdi | b:int:rsi] -> [* | f:int:rax] {
    lock add dword [rsp - 64], 0
.x: cmp rdi, rsi
    mov rax, rdi
    cmovg rax, rsi
} ;
#three [*] -> [* | r:int]
:asm three {
    push 5
    pop rax
    sub r12, 8
    mov [r12], rax
    ret
}
;
word use
    3 3 same? puti
    5 2
    cmp puti 1
    add puti
    4 9 low puti three puti
end
