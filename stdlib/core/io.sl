# L2 IO Primitives

import linux.sl

# The read system call: bytes read (0 at the end of the input), or a negative errno.
[*, fd:Fd, buf:ptr | len:int] -> [* | bytes_read:int|Errno]
word read
    syscall.read
end
must-use

# A new pipe: bytes written to write_fd are read from read_fd.  Both ends
# are closed on exec.  On failure both are the negative errno.
[*] -> [*, read_fd:Fd | write_fd:Fd]
word open_pipe
    0 let fds in
        &fds 524288 syscall.pipe2
        dup 0 < if dup ret end
        drop &fds u32@ as Fd &fds 4 + u32@ as Fd
    end
end
must-use

# Reads up to len bytes of standard input into buf: bytes read, or a negative errno.
[*, buf:ptr | len:int] -> [* | bytes_read:int|Errno]
word input
    let buf len in
        FD_STDIN buf len read
    end
end
must-use

# One step of read_all / write_all: the new (total, go) pair for a
# syscall result n.  EINTR retries; 0 or an error ends the loop, and an
# error is kept only when nothing was transferred.
[*, total:int | n:int] -> [*, total:int | go:bool]
word io-transfer-step
    let total n in
        n 0 > if
            total n + 1
        else
            n -4 == if
                total 1
            else
                n 0 < total 0 == and if n else total end 0
            end
        end
    end
end

# Reads until len bytes arrived or the input ended (one read() can return
# less, e.g. from a pipe or terminal).
[*, fd:Fd, buf:ptr | len:int] -> [* | bytes_read:int|Errno]
word read_all
    let fd buf len in
        0 1
        while do
            let total in
                total len >= if
                    total 0
                else
                    total fd buf total + len total - syscall.read io-transfer-step
                end
            end
        end
    end
end
must-use

# Writes all len bytes, retrying partial writes.
[*, fd:Fd, buf:ptr | len:int] -> [* | bytes_written:int|Errno]
word write_all
    let fd buf len in
        0 1
        while do
            let total in
                total len >= if
                    total 0
                else
                    total fd buf total + len total - syscall.write io-transfer-step
                end
            end
        end
    end
end
must-use

# Closes the descriptor: 0, or a negative errno.
[* | fd:Fd] -> [* | res:int]
word close syscall.close end
must-use

# Moves the descriptor's file offset (whence SEEK_SET, SEEK_CUR or
# SEEK_END, from linux.sl): the new offset from the start, or a negative
# errno.
[*, fd:Fd, offset:int | whence:int] -> [* | pos:int]
word seek syscall.lseek end
must-use

# The one-byte buffer getc reads into (a cell of the thread's block).
[*] -> [* | addr:ptr:rax]
:asm getc_buffer {
    lea rax, [rel __tls_main]
    cmp qword [rel l2_tls_on], 0
    je .tls1
    mov rax, [gs:8]
.tls1:
    add rax, 40
}
;

# The next byte of standard input; -1 at the end of the input, and -errno (below -1) on an
# error (a read interrupted by a signal is tried again).
[*] -> [* | char:int|Errno]
word getc
    while
        getc_buffer 1 input
        dup -4 ==
    do drop end
    dup 1 == if
        drop getc_buffer u8@
    elif dup 0 == if
        drop -1
    end
end
must-use

# Reads a decimal integer from standard input: spaces and tabs first are
# skipped, then an optional -, then the digits up to the end of the line or
# input (other characters are skipped).
[*] -> [* | integer:int]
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

# Writes len bytes at addr to standard output.
[*, addr:ptr:rsi | len:int:rdx] -> [*]
:asm write_buf (effects string-io) {
.wbagain:
    test rdx, rdx          ; nothing left (or a length of 0 or less)
    jle .wbend
    mov rax, 1             ; syscall: write
    mov rdi, 1
    syscall
    cmp rax, -4            ; EINTR: again
    je .wbagain
    cmp rax, -11           ; EAGAIN: wait until writable, then again
    je .wbwait
    test rax, rax          ; an error, or nothing written: stop
    jle .wbend
    add rsi, rax
    sub rdx, rax
    jmp .wbagain
.wbwait:
    push rsi
    push rdx
    sub rsp, 16
    mov rax, 17179869185
    mov [rsp], rax
    mov rax, 7             ; syscall: poll
    mov rdi, rsp
    mov esi, 1
    mov rdx, -1
    syscall
    add rsp, 16
    pop rdx
    pop rsi
    jmp .wbagain
.wbend:
}
;

# Writes len bytes at addr to standard error.
[*, addr:ptr:rsi | len:int:rdx] -> [*]
:asm ewrite_buf (effects string-io) {
.ewagain:
    test rdx, rdx          ; nothing left (or a length of 0 or less)
    jle .ewend
    mov rax, 1             ; syscall: write
    mov rdi, 2
    syscall
    cmp rax, -4            ; EINTR: again
    je .ewagain
    cmp rax, -11           ; EAGAIN: wait until writable, then again
    je .ewwait
    test rax, rax          ; an error, or nothing written: stop
    jle .ewend
    add rsi, rax
    sub rdx, rax
    jmp .ewagain
.ewwait:
    push rsi
    push rdx
    sub rsp, 16
    mov rax, 17179869186
    mov [rsp], rax
    mov rax, 7             ; syscall: poll
    mov rdi, rsp
    mov esi, 1
    mov rdx, -1
    syscall
    add rsp, 16
    pop rdx
    pop rsi
    jmp .ewagain
.ewend:
}
;

# Writes one byte to standard output.
[* | char:int:rax] -> [*]
:asm putc {
    sub rsp, 16
    mov [rsp], al
    mov rsi, rsp
    mov rdx, 1
.pcagain:
    test rdx, rdx          ; nothing left (or a length of 0 or less)
    jle .pcend
    mov rax, 1             ; syscall: write
    mov rdi, 1
    syscall
    cmp rax, -4            ; EINTR: again
    je .pcagain
    cmp rax, -11           ; EAGAIN: wait until writable, then again
    je .pcwait
    test rax, rax          ; an error, or nothing written: stop
    jle .pcend
    add rsi, rax
    sub rdx, rax
    jmp .pcagain
.pcwait:
    push rsi
    push rdx
    sub rsp, 16
    mov rax, 17179869185
    mov [rsp], rax
    mov rax, 7             ; syscall: poll
    mov rdi, rsp
    mov esi, 1
    mov rdx, -1
    syscall
    add rsp, 16
    pop rdx
    pop rsi
    jmp .pcagain
.pcend:
    add rsp, 16
}
;

# Writes a signed integer in decimal to standard output (no newline).
[* | n:int:rax] -> [*]
:asm puti {
    mov r9, rax
    mov r8, 0           ; sign flag
    cmp r9, 0
    jge .puti_pos
    neg r9
    mov r8, 1
.puti_pos:
    sub rsp, 32
    lea rsi, [rsp + 32]
    mov rcx, 0
    mov r10, 0xCCCCCCCCCCCCCCCD     ; (2^67 + 2) / 10: x / 10 is the high half of x * r10 >> 3
    cmp r9, 0
    jne .puti_digits
    dec rsi
    mov byte [rsi], '0'
    inc rcx
    jmp .puti_sign
.puti_digits:
.puti_loop:
    mov rax, r9
    mul r10
    shr rdx, 3          ; rdx = r9 / 10
    lea rax, [rdx + rdx*4]
    add rax, rax
    sub r9, rax        ; r9 = the last digit
    add r9b, '0'
    dec rsi
    mov [rsi], r9b
    inc rcx
    mov r9, rdx
    test r9, r9
    jne .puti_loop
.puti_sign:
    cmp r8, 0
    je .puti_done
    dec rsi
    mov byte [rsi], '-'
    inc rcx
.puti_done:
    mov rdx, rcx        ; length
.piagain:
    test rdx, rdx          ; nothing left (or a length of 0 or less)
    jle .piend
    mov rax, 1             ; syscall: write
    mov rdi, 1
    syscall
    cmp rax, -4            ; EINTR: again
    je .piagain
    cmp rax, -11           ; EAGAIN: wait until writable, then again
    je .piwait
    test rax, rax          ; an error, or nothing written: stop
    jle .piend
    add rsi, rax
    sub rdx, rax
    jmp .piagain
.piwait:
    push rsi
    push rdx
    sub rsp, 16
    mov rax, 17179869185
    mov [rsp], rax
    mov rax, 7             ; syscall: poll
    mov rdi, rsp
    mov esi, 1
    mov rdx, -1
    syscall
    add rsp, 16
    pop rdx
    pop rsi
    jmp .piagain
.piend:
    add rsp, 32
}
;

# Writes an unsigned integer in decimal to standard output (no newline).
[* | n:int:r9] -> [*]
:asm putu {
    sub rsp, 32
    lea rsi, [rsp + 32]
    mov rcx, 0
    mov r10, 0xCCCCCCCCCCCCCCCD     ; (2^67 + 2) / 10: x / 10 is the high half of x * r10 >> 3
    cmp r9, 0
    jne .putu_digits
    dec rsi
    mov byte [rsi], '0'
    inc rcx
    jmp .putu_done
.putu_digits:
.putu_loop:
    mov rax, r9
    mul r10
    shr rdx, 3          ; rdx = r9 / 10
    lea rax, [rdx + rdx*4]
    add rax, rax
    sub r9, rax        ; r9 = the last digit
    add r9b, '0'
    dec rsi
    mov [rsi], r9b
    inc rcx
    mov r9, rdx
    test r9, r9
    jne .putu_loop
.putu_done:
    mov rax, 1          ; syscall: write
    mov rdi, 1          ; fd: stdout
    mov rdx, rcx        ; length
    syscall
    add rsp, 32
}
;

# The decimal digits of an unsigned cell, in a buffer of the thread's:
# valid until its next uint>str.
[* | n:int:rdi] -> [*, tmp addr:ptr:rsi | len:int:rcx]
:asm uint>str {
    lea rsi, [rel __tls_main]
    cmp qword [rel l2_tls_on], 0
    je .tls2
    mov rsi, [gs:8]
.tls2:
    add rsi, 96         ; the end of its TLS_UINT_BUF
    mov rcx, 0
    mov r10, 0xCCCCCCCCCCCCCCCD     ; (2^67 + 2) / 10: x / 10 is the high half of x * r10 >> 3
    cmp rdi, 0
    jne .ustr_loop
    dec rsi
    mov byte [rsi], '0'
    inc rcx
    jmp .ustr_done
.ustr_loop:
    mov rax, rdi
    mul r10
    shr rdx, 3          ; rdx = rdi / 10
    lea rax, [rdx + rdx*4]
    add rax, rax
    sub rdi, rax        ; rdi = the last digit
    add dil, '0'
    dec rsi
    mov [rsi], dil
    inc rcx
    mov rdi, rdx
    test rdi, rdi
    jne .ustr_loop
.ustr_done:
}
;

# Writes a newline to standard output.
[*] -> [*]
inline word cr 10 putc end

# Writes len bytes at addr, then a newline, to standard output.
[*, addr:ptr | len:int] -> [*]
inline word puts write_buf cr end

# A newline on stderr.
[*] -> [*]
word ecr "\n" ewrite_buf end

# The string and a newline, both on stderr.
[*, addr:ptr | len:int] -> [*]
inline word eputs ewrite_buf ecr end

# Prints "error: " and the message to stderr, then exits with status 1.
[*, addr:ptr | len:int] -> [*]
word die
    "error: " ewrite_buf eputs
    1 exit
end
noreturn

# ---------------------------------------------------------------------------
#  More output, arguments and the environment
# ---------------------------------------------------------------------------

# Writes one space.
[*] -> [*]
word space 32 putc end

# Writes n spaces (none for n <= 0).
[* | n:int] -> [*]
word spaces 0 max for 32 putc end end

# Writes n in decimal and a newline.
[* | n:int] -> [*]
word putiln puti cr end

# Writes n as an unsigned number and a newline.
[* | n:int] -> [*]
word putuln putu cr end

# Writes the n cells at addr in decimal, a space between them, and a
# newline.
[*, addr:ptr | n:int] -> [*]
word put_cells
    let a n in
        n for
            a n r@ - cells + @ puti
            r@ 1 > if 32 putc end
        end
        cr
    end
end

# Command-line argument n (0 is the program's name) as a string, or 0 0
# when there is none.
[* | n:int] -> [*, addr:ptr | len:int]
word arg
    dup 0 < over argc >= or if drop 0 0 ret end
    argv@ dup strlen
end

# An argument written with a / after its dashes is commented out: "--/help"
# is not --help, "-/v" is not -v. Programs ignore it (with the value it
# would take, "-/o FILE"), up to a "--".

# The argument is commented out: "-/..." or "--/...".
[*, addr:ptr | len:int] -> [* | bool]
word arg_commented?
    let a n in
        n 2 < if 0 ret end
        a u8@ '-' != if 0 ret end
        a 1 + u8@ '/' == if 1 ret end
        n 3 >= if a 1 + u8@ '-' == a 2 + u8@ '/' == and else 0 end
    end
end

# The argument is the option opt commented out with no value in it:
# "--/jobs" of "--jobs" and "-/j" of "-j" (not "--/jobs=4", which takes
# its value with it). For a program to drop the value that follows too.
[*, addr:ptr, len:int, opt:ptr | optn:int] -> [* | bool]
word arg_comments_out?
    let a n o on in
        a n arg_commented? not if 0 ret end
        a 1 + u8@ '/' == if 1 else 2 end
        let d in
            n on 1 + != if 0 ret end
            on d <= if 0 ret end
            a o d memeq not if 0 ret end
            o d + u8@ '-' == if 0 ret end
            a d + 1 + o d + on d - memeq
        end
    end
end

# The number of arguments not commented out (before a "--"; after it every
# one counts), the program's name included.
[*] -> [* | n:int]
word active_argc
    0 0 0
    let i k past in
        while i argc < do
            i arg
            past if 2drop 1
            elif 2dup "--" streq if 2drop 1 past! 1
            else arg_commented? not
            end
            if 1 k+! end
            1 i+!
        end
        k
    end
end

# The n-th argument not commented out (0: the program's name), or 0 0 when
# there is none: arg on the command line as written without its comments.
[* | n:int] -> [*, addr:ptr | len:int]
word active_arg
    0 0
    let n i past in
        n 0 < if 0 0 ret end
        while i argc < do
            i arg
            past if 0
            elif 2dup "--" streq if 1 past! 0
            else 2dup arg_commented?
            end
            if
                2drop
            else
                n 0 == if ret end
                2drop -1 n+!
            end
            1 i+!
        end
        0 0
    end
end

# The value of a variable in env, a NULL-terminated array of "NAME=value"
# C strings; found is 0 (and addr len 0 0) when it is not there.
[*, env:ptr, name_addr:ptr | name_len:int] -> [*, addr:ptr, len:int | found:bool]
word env_lookup
    let e na nl in
        begin
            e @ dup 0 == if drop 0 0 0 ret end
            let s in
                # "NAME=value": the name, then '=' (a byte at a time: the
                # variable may be shorter than the name)
                0
                while dup nl < if s over + u8@ na 2 pick + u8@ == else 0 end do 1 + end
                nl >= if
                    s nl + u8@ 61 == if
                        s nl + 1 + dup strlen 1 ret
                    end
                end
            end
            8 e+!
        again
    end
end

# The value of an environment variable of this program.
[*, name_addr:ptr | name_len:int] -> [*, addr:ptr, len:int | found:bool]
word getenv envp -rot env_lookup end
