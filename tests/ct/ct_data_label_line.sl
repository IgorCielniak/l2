import stdlib.sl
# A data label on a line of its own labels the data after it (also for
# asm run at compile time).
word add-table
    "my_tbl:" ct-output-append-data
    "dd 4, 5, 6" ct-output-append-data
end
immediate compile-only
add-table
:asm tbl-second {
    lea rax, [rel my_tbl]
    mov eax, dword [rax + 4]
    sub r12, 8
    mov [r12], rax
} ;
word main tbl-second puti cr 0 end
