import stdlib.sl

const TCGETS 0x5401
const ENOTTY 25
const EBADF 9

#isatty [* | fd] -> [* | flag]
# 1 when fd refers to a terminal, otherwise 0 (also for a closed or invalid
# fd, as libc's isatty).
word isatty
    >r                           # save fd

    60 alloc                     # push addr
    r@ TCGETS 2 pick 3 16 syscall    # ioctl(fd, TCGETS, addr): addr result

    # Free buffer
    swap 60 free                 # free(addr, size)

    # TCGETS succeeds (returns 0) only on a terminal; any error
    # (-ENOTTY, -EBADF, ...) means "not a terminal".
    0 ==

    rdrop
end

#term_raw_on [*, orig | work] -> [*]
# Saves the terminal settings of stdin in `orig` (64 bytes) and switches it
# to raw input: no echo, no line buffering, reads return at once.  `work`
# (64 bytes) is scratch space.  term_raw_off restores `orig`.
:asm term_raw_on {
    ; stack: orig (NOS), work (TOS)
    mov r14, [r12]        ; work
    mov r15, [r12 + 8]    ; orig
    add r12, 16

    ; ioctl(0, TCGETS, orig)
    mov rax, 16
    mov rdi, 0
    mov rsi, 21505
    mov rdx, r15
    syscall

    ; copy 64 bytes orig -> work
    mov rcx, 8
    mov rsi, r15
    mov rdi, r14
.copy_loop:
    mov rbx, [rsi]
    mov [rdi], rbx
    add rsi, 8
    add rdi, 8
    loop .copy_loop

    ; clear ECHO | ICANON in c_lflag (offset 12)
    mov eax, [r14 + 12]
    and eax, 0xFFFFFFF5
    mov [r14 + 12], eax

    ; c_cc[VTIME]=0 (offset 17+5), c_cc[VMIN]=0 (offset 17+6)
    mov byte [r14 + 22], 0
    mov byte [r14 + 23], 0

    ; ioctl(0, TCSETS, work)
    mov rax, 16
    mov rdi, 0
    mov rsi, 21506
    mov rdx, r14
    syscall
}
;

#term_raw_off [* | orig] -> [*]
# Restores the stdin terminal settings term_raw_on saved in `orig`.
:asm term_raw_off {
    mov r14, [r12]
    add r12, 8

    mov rax, 16
    mov rdi, 0
    mov rsi, 21506
    mov rdx, r14
    syscall
}
;

#stdin_nonblock_on [* | old_flags_ptr] -> [*]
# Makes reads from stdin non-blocking; the previous file status flags are
# saved at old_flags_ptr (8 bytes) for stdin_nonblock_off.
:asm stdin_nonblock_on {
    mov r14, [r12]
    add r12, 8

    ; old_flags = fcntl(0, F_GETFL, 0)
    mov rax, 72
    mov rdi, 0
    mov rsi, 3
    xor rdx, rdx
    syscall
    mov [r14], rax

    ; fcntl(0, F_SETFL, old_flags | O_NONBLOCK)
    mov rbx, rax
    or rbx, 2048
    mov rax, 72
    mov rdi, 0
    mov rsi, 4
    mov rdx, rbx
    syscall
}
;

#stdin_nonblock_off [* | old_flags_ptr] -> [*]
# Restores the stdin file status flags stdin_nonblock_on saved.
:asm stdin_nonblock_off {
    mov r14, [r12]
    add r12, 8

    mov rax, 72
    mov rdi, 0
    mov rsi, 4
    mov rdx, [r14]
    syscall
}
;
