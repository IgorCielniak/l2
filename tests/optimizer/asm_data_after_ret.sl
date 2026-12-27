# Data in an :asm body after a jump or a ret, its label on the same line or
# in a section of its own, is not code that is never reached.

import stdlib.sl
[* | i:int:rax] -> [* | any:rax]
:asm nth {
    lea rcx, [rel .t]
    mov rax, [rcx + rax*8]
    jmp .out
.t: dq 10, 20, 30
.out:
}
;
:asm two {
    mov rax, [rel twov]
    sub r12, 8
    mov [r12], rax
    ret
section .data
twov: dq 22
section .text
}
;
word main 1 nth puti cr two puti cr 0 end
