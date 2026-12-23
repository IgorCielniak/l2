import stdlib.sl

# ct-definition-predeclare-all skips :asm bodies (nasm's `word [r12]` is no
# definition) and predeclares a later definition of a name defined already:
# compile-time code then runs the later one, with no redefinition warning.
word val 1 end

word a
    ct-definition-predeclare-all
    val 2 == static-assert
    later 7 == static-assert
end compile-only compile-time a

:asm lo16 {
    mov ax, word [r12]
    and rax, 0xffff
    mov [r12], rax
} ;

word later 7 end
word val 2 end

word main 65537 lo16 puti cr later puti cr val puti cr 0 end
