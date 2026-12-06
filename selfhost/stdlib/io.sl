# L2 IO Primitives

import linux.sl

#read [*, fd, buf | len] -> [* | bytes_read] || [* | neg_errno]
# The read system call: bytes read (0 at the end of the input), or a negative errno.
word read
    syscall.read
end

#input [*, buf | len] -> [* | bytes_read] || [* | neg_errno]
# Reads up to len bytes of standard input into buf: bytes read, or a negative errno.
word input
    with buf len in
        FD_STDIN buf @ len @ read
    end
end

#read_file_size [*, path_addr | path_len] -> [* | size_or_neg_errno]
# path_addr must point to a NUL-terminated path; path_len is retained for API symmetry.
:asm read_file_size {
    mov rdi, [r12 + 8]
    add r12, 16
    mov rax, 2
    xor rsi, rsi
    xor rdx, rdx
    syscall
    test rax, rax
    js .open_error
    mov r8, rax
    mov rax, 8
    mov rdi, r8
    xor rsi, rsi
    mov rdx, 2
    syscall
    mov r10, rax
    mov rax, 3
    mov rdi, r8
    syscall
    mov rax, r10
    sub r12, 8
    mov [r12], rax
    ret
.open_error:
    sub r12, 8
    mov [r12], rax
    ret
}
;

#read_file [*, path_addr, path_len, buf_addr | buf_len] -> [* | bytes_read] || [* | neg_errno]
# path_addr must point to a NUL-terminated path.  Reads until the buffer is
# full or the file ends (one read() can return less, e.g. from a pipe); an
# error is returned only when nothing was read.
:asm read_file {
    mov r14, [r12]
    mov r15, [r12 + 8]
    mov rdi, [r12 + 24]
    add r12, 32
    mov rax, 2
    xor rsi, rsi
    xor rdx, rdx
    syscall
    test rax, rax
    js .return
    mov r8, rax
    xor r10, r10
.read_loop:
    test r14, r14
    jz .done
    xor eax, eax
    mov rdi, r8
    lea rsi, [r15 + r10]
    mov rdx, r14
    syscall
    cmp rax, -4
    je .read_loop
    test rax, rax
    jz .done
    js .read_error
    add r10, rax
    sub r14, rax
    jmp .read_loop
.read_error:
    test r10, r10
    jnz .done
    mov r10, rax
.done:
    mov rax, 3
    mov rdi, r8
    syscall
    mov rax, r10
.return:
    sub r12, 8
    mov [r12], rax
    ret
}
;

#write_file [*, path_addr, path_len, buf_addr | buf_len] -> [* | bytes_written] || [* | neg_errno]
# path_addr must point to a NUL-terminated path.  Writes the whole buffer,
# retrying partial writes; an error is returned only when nothing was
# written.
:asm write_file {
    mov r14, [r12]
    mov r15, [r12 + 8]
    mov rdi, [r12 + 24]
    add r12, 32
    mov rax, 2
    mov rsi, 577
    mov rdx, 438
    syscall
    test rax, rax
    js .return
    mov r8, rax
    xor r10, r10
.write_loop:
    test r14, r14
    jz .done
    mov eax, 1
    mov rdi, r8
    lea rsi, [r15 + r10]
    mov rdx, r14
    syscall
    cmp rax, -4
    je .write_loop
    test rax, rax
    jz .done
    js .write_error
    add r10, rax
    sub r14, rax
    jmp .write_loop
.write_error:
    test r10, r10
    jnz .done
    mov r10, rax
.done:
    mov rax, 3
    mov rdi, r8
    syscall
    mov rax, r10
.return:
    sub r12, 8
    mov [r12], rax
    ret
}
;

# One step of read_all / write_all: the new (total, go) pair for a
# syscall result n.  EINTR retries; 0 or an error ends the loop, and an
# error is kept only when nothing was transferred.
# io-transfer-step [*, total | n] -> [*, total' | go]
word io-transfer-step
    with total n in
        n @ 0 > if
            total @ n @ + 1
        else
            n @ -4 == if
                total @ 1
            else
                n @ 0 < total @ 0 == and if n @ else total @ end 0
            end
        end
    end
end

#read_all [*, fd, buf | len] -> [* | bytes_read] || [* | neg_errno]
# Reads until len bytes arrived or the input ended (one read() can return
# less, e.g. from a pipe or terminal).
word read_all
    with fd buf len in
        0 1
        while do
            with total in
                total @ len @ >= if
                    total @ 0
                else
                    total @ fd @ buf @ total @ + len @ total @ - syscall.read io-transfer-step
                end
            end
        end
    end
end

#write_all [*, fd, buf | len] -> [* | bytes_written] || [* | neg_errno]
# Writes all len bytes, retrying partial writes.
word write_all
    with fd buf len in
        0 1
        while do
            with total in
                total @ len @ >= if
                    total @ 0
                else
                    total @ fd @ buf @ total @ + len @ total @ - syscall.write io-transfer-step
                end
            end
        end
    end
end

#getc_buffer [*] -> [* | addr]
# The one-byte buffer getc reads into (the print buffer's first byte).
:asm getc_buffer {
    lea rax, [rel print_buf]
    sub r12, 8
    mov [r12], rax
    ret
}
;

#getc [*] -> [* | char] || [* | eof]
# The next byte of standard input, or -1 at the end of the input or on an error.
word getc
    getc_buffer 1 input
    dup 1 == if
        drop getc_buffer c@
    else
        drop -1
    end
end

#geti [*] -> [* | integer]
# Reads a decimal integer from standard input, an optional - first, up to the end of the line or input (other characters are skipped).
word geti
    1 >r
    getc
    dup 45 == if
        drop rdrop -1 >r getc
    end
    0 swap
    while dup 0 >= do
        dup 10 == if
            drop -1
        else
            dup 48 >= if
                dup 57 <= if
                    48 - swap 10 * +
                else
                    drop
                end
            else
                drop
            end
            getc
        end
    end
    drop
    r> *
end

#write_buf [*, addr | len] -> [*]
# Writes len bytes at addr to standard output.
:asm write_buf (effects string-io) {
    mov rdx, [r12]        ; len
    mov rsi, [r12 + 8]    ; addr
    add r12, 16           ; pop len + addr
    mov rax, 1            ; syscall: write
    mov rdi, 1            ; fd = stdout
    syscall
    ret
}
;

#ewrite_buf [*, addr | len] -> [*]
# Writes len bytes at addr to standard error.
:asm ewrite_buf (effects string-io) {
    mov rdx, [r12]        ; len
    mov rsi, [r12 + 8]    ; addr
    add r12, 16           ; pop len + addr
    mov rax, 1            ; syscall: write
    mov rdi, 2            ; fd = stderr
    syscall
    ret
}
;

#putc [* | char] -> [*]
# Writes one byte to standard output.
:asm putc {
    mov rax, [r12]
    add r12, 8
    lea rsi, [rel print_buf]
    mov [rsi], al
    mov rax, 1
    mov rdi, 1
    mov rdx, 1
    syscall
    ret
}
;

#puti [* | int] -> [*]
# Writes a signed integer in decimal to standard output (no newline).
:asm puti {
    mov rax, [r12]      ; get int
    add r12, 8          ; pop
    mov rbx, rax
    mov r8, 0           ; sign flag
    cmp rbx, 0
    jge .puti_pos
    neg rbx
    mov r8, 1
.puti_pos:
    lea rsi, [rel print_buf_end]
    mov rcx, 0
    mov r10, 0xCCCCCCCCCCCCCCCD     ; (2^67 + 2) / 10: x / 10 is the high half of x * r10 >> 3
    cmp rbx, 0
    jne .puti_digits
    dec rsi
    mov byte [rsi], '0'
    inc rcx
    jmp .puti_sign
.puti_digits:
.puti_loop:
    mov rax, rbx
    mul r10
    shr rdx, 3          ; rdx = rbx / 10
    lea rax, [rdx + rdx*4]
    add rax, rax
    sub rbx, rax        ; rbx = the last digit
    add bl, '0'
    dec rsi
    mov [rsi], bl
    inc rcx
    mov rbx, rdx
    test rbx, rbx
    jne .puti_loop
.puti_sign:
    cmp r8, 0
    je .puti_done
    dec rsi
    mov byte [rsi], '-'
    inc rcx
.puti_done:
    mov rax, 1          ; syscall: write
    mov rdi, 1          ; fd: stdout
    mov rdx, rcx        ; length
    syscall
    ret
}
;

#putu [* | uint] -> [*]
# Writes an unsigned integer in decimal to standard output (no newline).
:asm putu {
    mov rbx, [r12]      ; get uint
    add r12, 8          ; pop
    lea rsi, [rel print_buf_end]
    mov rcx, 0
    mov r10, 0xCCCCCCCCCCCCCCCD     ; (2^67 + 2) / 10: x / 10 is the high half of x * r10 >> 3
    cmp rbx, 0
    jne .putu_digits
    dec rsi
    mov byte [rsi], '0'
    inc rcx
    jmp .putu_done
.putu_digits:
.putu_loop:
    mov rax, rbx
    mul r10
    shr rdx, 3          ; rdx = rbx / 10
    lea rax, [rdx + rdx*4]
    add rax, rax
    sub rbx, rax        ; rbx = the last digit
    add bl, '0'
    dec rsi
    mov [rsi], bl
    inc rcx
    mov rbx, rdx
    test rbx, rbx
    jne .putu_loop
.putu_done:
    mov rax, 1          ; syscall: write
    mov rdi, 1          ; fd: stdout
    mov rdx, rcx        ; length
    syscall
    ret
}
;

#u>str [* | uint] -> [*, addr | len]
# The decimal digits of an unsigned cell, in the print buffer: valid until
# the next puti, putu or u>str.
:asm u>str {
    mov rbx, [r12]      ; get uint
    lea rsi, [rel print_buf_end]
    mov rcx, 0
    mov r10, 0xCCCCCCCCCCCCCCCD     ; (2^67 + 2) / 10: x / 10 is the high half of x * r10 >> 3
    cmp rbx, 0
    jne .ustr_loop
    dec rsi
    mov byte [rsi], '0'
    inc rcx
    jmp .ustr_done
.ustr_loop:
    mov rax, rbx
    mul r10
    shr rdx, 3          ; rdx = rbx / 10
    lea rax, [rdx + rdx*4]
    add rax, rax
    sub rbx, rax        ; rbx = the last digit
    add bl, '0'
    dec rsi
    mov [rsi], bl
    inc rcx
    mov rbx, rdx
    test rbx, rbx
    jne .ustr_loop
.ustr_done:
    mov [r12], rsi      ; addr
    sub r12, 8
    mov [r12], rcx      ; len
}
;

#cr [*] -> [*]
# Writes a newline to standard output.
inline word cr 10 putc end

#puts [*, addr | len] -> [*]
# Writes len bytes at addr, then a newline, to standard output.
inline word puts write_buf cr end

#ecr [*] -> [*]
# A newline on stderr.
word ecr "\n" ewrite_buf end

#eputs [*, addr | len] -> [*]
# The string and a newline, both on stderr.
inline word eputs ewrite_buf ecr end

#die [*, addr | len] -> [*]
# Prints "error: " and the message to stderr, then exits with status 1.
word die
    "error: " ewrite_buf eputs
    1 exit
end
