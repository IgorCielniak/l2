import stdlib.sl

# Labels written on the same line as an instruction or a comment in :asm
# bodies: such a body is not inlined (its labels would be defined twice),
# and the pass over the assembly takes them as labels, so the code after a
# jmp up to them stays.

# A label with an instruction after it, the target of a jmp.
:asm skip_to_label {
    mov rax, [r12]
    jmp .add
    mov rax, 1000
.add: add rax, 10
    mov [r12], rax
}
;

# A label with a comment after it, behind a conditional jump.
:asm clamp_low {
    mov rax, [r12]
    cmp rax, 0
    jge .keep
    xor eax, eax
    jmp .store
.keep: ; nonnegative values stay
    nop
.store: mov [r12], rax
}
;

word main
    1 skip_to_label puti cr
    2 skip_to_label puti cr
    -5 clamp_low puti cr
    7 clamp_low puti cr
    0
end
