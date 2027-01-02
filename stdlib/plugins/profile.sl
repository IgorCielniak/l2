# profile - samples the program into l2prof.out: the plugin of --profile
#
#   l2s app.sl --profile -o app        (or -p profile)
#   ./app && build/l2prof app
#
# Each millisecond of the program's CPU time (a SIGPROF timer), l2prof.out
# gets the address the program runs at and those of the words it was called
# from, 64 at most, read through the frame table the compiler makes for it
# (ct-program-frame-table: the reference has its form).  tools/prof/main.sl
# has the form of the file.
#
# The start is put in the program with ct-program-at-start, so a plugin of
# one's own can sample something else the same way.

# l2prof.out made, its header and the places of the lines' code written
# (none but at -O3), then the timer started.
[*] -> [*]
:asm _begin {
__l2_install_profiler:
    lea rax, [rsp + 256]
    mov [rel __l2_prof_top], rax
    lea rdi, [rel __l2_prof_path]
    mov rsi, 577
    mov rdx, 420
    mov rax, 2
    syscall
    mov [rel __l2_prof_fd], rax
    sub rsp, 32
    ; (3: the code's lines before the samples)
    mov rax, 0x0200464f5250324c
    mov rcx, 0x0300464f5250324c
    cmp qword [rel __l2_prof_lines], 0
    cmovne rax, rcx
    mov [rsp], rax
    lea rax, [rel __l2_install_profiler]
    mov [rsp + 8], rax
    mov qword [rsp + 16], 64
    mov rdi, [rel __l2_prof_fd]
    mov rsi, rsp
    mov rdx, 24
    mov rax, 1
    syscall
    lea rsi, [rel __l2_prof_lines]
    mov rdx, [rsi]
    test rdx, rdx
    jz .nolines
    mov rdi, [rel __l2_prof_fd]
    shl rdx, 4
    add rdx, 8
    mov rax, 1
    syscall
.nolines:
    lea rax, [rel __l2_prof_handler]
    mov [rsp], rax
    mov rax, 0x14000004
    mov [rsp + 8], rax
    lea rax, [rel __l2_prof_restorer]
    mov [rsp + 16], rax
    mov qword [rsp + 24], 0
    mov rdi, 27
    mov rsi, rsp
    xor edx, edx
    mov r10, 8
    mov rax, 13
    syscall
    mov qword [rsp], 0
    mov qword [rsp + 8], 1000
    mov qword [rsp + 16], 0
    mov qword [rsp + 24], 1000
    mov rdi, 2
    mov rsi, rsp
    xor edx, edx
    mov rax, 38
    syscall
    add rsp, 32
    ret
__l2_prof_restorer:
    mov rax, 15
    syscall
__l2_prof_handler:
    sub rsp, 528
    mov r8, [rdx + 168]
    mov r9, [rdx + 160]
    mov [rsp + 8], r8
    mov ecx, 1
    mov r10, r8
    mov r11, [rel __l2_prof_top]
    lea rsi, [rel __l2_frames]
    mov r12, [rsi]
    add rsi, 8
    lea r13, [rel __l2_text_end]
    mov edi, 3
    cmp r9, r11
    jae .write
    mov rax, r11
    sub rax, r9
    cmp rax, 0x4000000
    jae .write
    mov edi, 1
    cmp r10, r13
    jae .write
    test r12, r12
    jz .write
    cmp r10, [rsi]
    jb .write
.frame:
    xor eax, eax
    mov rdx, r12
.search:
    mov rbx, rdx
    sub rbx, rax
    cmp rbx, 1
    jbe .found
    lea rbx, [rax + rdx]
    shr rbx, 1
    mov rbp, rbx
    shl rbp, 4
    cmp r10, [rsi + rbp]
    jb .below
    mov rax, rbx
    jmp .search
.below:
    mov rdx, rbx
    jmp .search
.found:
    shl rax, 4
    mov rax, [rsi + rax + 8]
    test rax, rax
    js .stop
    add r9, rax
    lea rax, [r9 + 8]
    mov edi, 3
    cmp rax, r11
    ja .write
    mov edi, 2
    cmp ecx, 64
    jae .write
    mov r8, [r9]
    mov r9, rax
    lea r10, [r8 - 1]
    xor edi, edi
    cmp r10, r13
    jae .write
    cmp r10, [rsi]
    jb .write
    mov [rsp + rcx*8 + 8], r8
    inc ecx
    mov edi, 1
    jmp .frame
.stop:
    cmp rax, -2
    jne .write
    xor edi, edi
.write:
    shl rdi, 32
    or rdi, rcx
    mov [rsp], rdi
    lea rdx, [rcx*8 + 8]
    mov rdi, [rel __l2_prof_fd]
    mov rsi, rsp
    mov rax, 1
    db 0x0f, 0x05               ; (syscall, as --check-memory=full does not look at it: r12 is no stack here)
    add rsp, 528
    ret
__l2_prof_path:
    db "l2prof.out", 0
section .bss
alignb 8
__l2_prof_fd: resq 1        ; the file's descriptor
__l2_prof_top: resq 1       ; the native stack at the start: the words' frames are below it
section .text
}
;

[*] -> [*]
word plugin-init
    ct-program-frame-table
    "_begin" ct-program-at-start
end
compile-only
