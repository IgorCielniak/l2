import stdlib.sl

# A '}' inside quotes in an :asm body does not end the body.
:asm five {
    jmp .over
.text: db "}", 0
.over:
    sub r12, 8
    mov qword [r12], 5
} ;

word main five puti cr 0 end
