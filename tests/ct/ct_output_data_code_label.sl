import stdlib.sl

# Compile-time data that names a label compile-time memory has none of (a
# word's code): read as 0 there, the program's own address at runtime.
word add-table "my_tbl: dd 1, 5" ct-output-append-data "my_ptr: dq w_main" ct-output-append-data end
immediate compile-only
add-table
:asm tbl-second { lea rax, [rel my_tbl]
 mov eax, dword [rax + 4]
 sub r12, 8
 mov [r12], rax } ;
word ctv tbl-second int>string ct-diagnostic-note end compile-only
compile-time ctv
word main tbl-second puti cr 0 end
