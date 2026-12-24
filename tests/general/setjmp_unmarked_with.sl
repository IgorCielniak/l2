# An :asm word that saves its return address and stacks (a setjmp, not
# marked returns-twice) called with a `with` local live across it: -O3
# keeps no value in a register across it (or leaves the word to -O2), so
# the second return sees the local as the code after the first left it.
import stdlib.sl

#my-set [* | buf] -> [* | flag]
# 0, and 1 when my-throw comes back to it.
:asm my-set {
    mov rcx, [r12]
    mov rax, [rsp]
    mov [rcx], rax
    lea rax, [rsp + 8]
    mov [rcx + 8], rax
    mov rax, r12
    add rax, 8
    mov [rcx + 16], rax
    mov [rcx + 24], r13
    mov [rcx + 32], rbp
    mov qword [r12], 0
} ;

#my-throw [* | buf] -> [*]
:asm my-throw {
    mov rcx, [r12]
    mov r12, [rcx + 16]
    mov r13, [rcx + 24]
    mov rbp, [rcx + 32]
    mov rsp, [rcx + 8]
    sub r12, 8
    mov qword [r12], 1
    jmp [rcx]
} ;

#visits [* | buf] -> [* | n]
word visits
    0
    with buf n in
        buf @ my-set
        n @ 1 + n swap !
        if n @ ret end
        n @ 10 + n swap !
        buf @ my-throw
        0
    end
end

word main
    64 alloc
    dup visits puti cr
    64 free
    0
end
