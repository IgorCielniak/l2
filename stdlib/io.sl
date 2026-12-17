# L2 IO Primitives

import linux.sl

#read [*, fd, buf | len] -> [* | bytes_read] || [* | neg_errno]
# The read system call: bytes read (0 at the end of the input), or a negative errno.
word read
    syscall.read
end

#open_pipe [*] -> [*, read_fd | write_fd]
# A new pipe: bytes written to write_fd are read from read_fd.  Both ends
# are closed on exec.  On failure both are the negative errno.
word open_pipe
    0 with fds in
        fds 524288 syscall.pipe2
        dup 0 < if dup ret end
        drop fds @ 4294967295 band fds @ 32 shr
    end
end

#input [*, buf | len] -> [* | bytes_read] || [* | neg_errno]
# Reads up to len bytes of standard input into buf: bytes read, or a negative errno.
word input
    with buf len in
        FD_STDIN buf @ len @ read
    end
end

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

#close [* | fd] -> [* | res]
# Closes the descriptor: 0, or a negative errno.
word close syscall.close end

#seek [*, fd, offset | whence] -> [* | pos]
# Moves the descriptor's file offset (whence SEEK_SET, SEEK_CUR or
# SEEK_END, from linux.sl): the new offset from the start, or a negative
# errno.
word seek syscall.lseek end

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
# Reads a decimal integer from standard input: spaces and tabs first are
# skipped, then an optional -, then the digits up to the end of the line or
# input (other characters are skipped).
word geti
    getc
    while dup 32 == over 9 == or do drop getc end
    1 swap
    dup 45 == if drop drop -1 getc end
    0 swap
    while dup 0 >= do
        dup 10 == if
            drop -1
        else
            dup 48 >= over 57 <= and if 48 - swap 10 * + else drop end
            getc
        end
    end
    drop *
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

#uint>str [* | uint] -> [*, addr | len]
# The decimal digits of an unsigned cell, in the print buffer: valid until
# the next puti, putu or uint>str.
:asm uint>str {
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

# ---------------------------------------------------------------------------
#  More output, arguments and the environment
# ---------------------------------------------------------------------------

#space [*] -> [*]
# Writes one space.
word space 32 putc end

#spaces [* | n] -> [*]
# Writes n spaces (none for n <= 0).
word spaces 0 max for 32 putc end end

#putiln [* | n] -> [*]
# Writes n in decimal and a newline.
word putiln puti cr end

#putuln [* | n] -> [*]
# Writes n as an unsigned number and a newline.
word putuln putu cr end

#put_cells [*, addr | n] -> [*]
# Writes the n cells at addr in decimal, a space between them, and a
# newline.
word put_cells
    with a n in
        n @ for
            a @ n @ r@ - cells + @ puti
            r@ 1 > if 32 putc end
        end
        cr
    end
end

#arg [* | n] -> [*, addr | len]
# Command-line argument n (0 is the program's name) as a string, or 0 0
# when there is none.
word arg
    dup 0 < over argc >= or if drop 0 0 ret end
    argv@ dup strlen
end

#env_lookup [*, env, name_addr | name_len] -> [*, addr, len | found]
# The value of a variable in env, a NULL-terminated array of "NAME=value"
# C strings; found is 0 (and addr len 0 0) when it is not there.
word env_lookup
    with e na nl in
        begin
            e @ @ dup 0 == if drop 0 0 0 ret end
            with s in
                # "NAME=value": the name, then '='
                s @ na @ nl @ memeq if
                    s @ nl @ + c@ 61 == if
                        s @ nl @ + 1 + dup strlen 1 ret
                    end
                end
            end
            e e @ 8 + !
        again
    end
end

#getenv [*, name_addr | name_len] -> [*, addr, len | found]
# The value of an environment variable of this program.
word getenv envp -rot env_lookup end
