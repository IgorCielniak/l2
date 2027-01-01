import stdlib.sl
inline :asm m2 {
    mov qword [r12], 7
    ret
    mov qword [r12], 9
} ;
word main 0 m2 puti cr 0 end
