import stdlib.sl

# An asm word whose comment disagrees with its r12 moves.
# pushes [*] -> [*]
:asm pushes {
    sub r12, 8
    mov qword [r12], 7
} ;

# Reads a cell its comment does not list.
# peek [* | a] -> [*, a | b]
:asm peek {
    mov rax, [r12 + 8]
    sub r12, 8
    mov [r12], rax
} ;

# Agrees.
# two [*] -> [*, a | b]
:asm two {
    sub r12, 16
    mov qword [r12], 1
    mov qword [r12 + 8], 2
} ;

word main 0 end
