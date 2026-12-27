import ../../stdlib/stdlib.sl

# The 128 bytes below the stack pointer belong to an :asm word that calls nothing:
# a buffer there is what the system call gets, also with --check-memory=full and in
# compile-time code, where a check or a trap is called before the system call.

#put-below [* | byte] -> [*]
# Writes the byte to standard output from just below the stack pointer.
:asm put-below [* | byte:rax] -> [*] {
    mov [rsp - 8], al
    lea rsi, [rsp - 8]
    mov eax, 1
    mov edi, 1
    mov edx, 1
    syscall
}
;

#sum-below [*] -> [* | sum]
# 16 cells, all of the 128 bytes, are as they were after a system call (getpid).
:asm sum-below [*] -> [* | sum:rax] {
    mov ecx, 16
.fill:
    mov rdx, rcx
    neg rdx
    mov [rsp + rdx * 8], rcx
    dec ecx
    jnz .fill
    mov eax, 39
    syscall
    xor eax, eax
    mov ecx, 16
.add:
    mov rdx, rcx
    neg rdx
    add rax, [rsp + rdx * 8]
    dec ecx
    jnz .add
}
;

#at-compile-time [*] -> [*]
# The program is not built when the cells are others.
word at-compile-time sum-below 136 != if "the bytes below the stack pointer changed" ct-parser-error end end
immediate compile-only
at-compile-time

word main
    'A' put-below '\n' put-below
    sum-below puti cr
    0
end
