import stdlib.sl

# Data lines with no label continue the label before them, as the assembler
# lays them out: also in the compile-time VM (--script, --ct-run-main, and
# asm run while compiling).
word mk
    "tbl:" ct-output-append-data
    "dq 11" ct-output-append-data
    "dq 22" ct-output-append-data
    "tbl2: dq 33" ct-output-append-data
    "dw 1, 2" ct-output-append-data
    "dd 44" ct-output-append-data
end
immediate compile-only

mk

:asm tbl-second { lea rax, [rel tbl]
    mov rax, [rax + 8]
    sub r12, 8
    mov [r12], rax } ;
:asm tbl2-last { lea rax, [rel tbl2]
    mov eax, dword [rax + 12]
    sub r12, 8
    mov [r12], rax } ;

word check tbl-second 22 == tbl2-last 44 == and static-assert end compile-only
compile-time check

word main
    tbl-second puti cr
    tbl2-last puti cr
    0
end
