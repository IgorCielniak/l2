import stdlib.sl

# Words an :asm body names by their labels, not after `call`: kept by the
# dead code elimination.
word twice 2 * end
word thrice 3 * end
:asm via-lea {
    lea rax, [rel w_twice]
    call rax
} ;
:asm via-table {
    mov rax, [rel thrice_ptr]
    call rax
    section .data
thrice_ptr: dq w_thrice
    section .text
} ;

word main
    5 via-lea puti cr
    5 via-table puti cr
    0
end
