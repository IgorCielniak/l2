# L2 IO Primitives

import linux.sl

#read [*, fd:Fd, buf:ptr | len:int] -> [* | bytes_read:int] || [* | neg_errno:int]
# The read system call: bytes read (0 at the end of the input), or a negative errno.
word read
    syscall.read
end
must-use

#open_pipe [*] -> [*, read_fd:Fd | write_fd:Fd]
# A new pipe: bytes written to write_fd are read from read_fd.  Both ends
# are closed on exec.  On failure both are the negative errno.
word open_pipe
    0 with fds in
        fds 524288 syscall.pipe2
        dup 0 < if dup ret end
        drop fds u32@ as Fd fds 4 + u32@ as Fd
    end
end
must-use

#input [*, buf:ptr | len:int] -> [* | bytes_read:int] || [* | neg_errno:int]
# Reads up to len bytes of standard input into buf: bytes read, or a negative errno.
word input
    with buf len in
        FD_STDIN buf @ len @ read
    end
end
must-use

# One step of read_all / write_all: the new (total, go) pair for a
# syscall result n.  EINTR retries; 0 or an error ends the loop, and an
# error is kept only when nothing was transferred.
#io-transfer-step [*, total:int | n:int] -> [*, total':int | go:flag]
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

#read_all [*, fd:Fd, buf:ptr | len:int] -> [* | bytes_read:int] || [* | neg_errno:int]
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
must-use

#write_all [*, fd:Fd, buf:ptr | len:int] -> [* | bytes_written:int] || [* | neg_errno:int]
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
must-use

#close [* | fd:Fd] -> [* | res:int]
# Closes the descriptor: 0, or a negative errno.
word close syscall.close end
must-use

#seek [*, fd:Fd, offset:int | whence:int] -> [* | pos:int]
# Moves the descriptor's file offset (whence SEEK_SET, SEEK_CUR or
# SEEK_END, from linux.sl): the new offset from the start, or a negative
# errno.
word seek syscall.lseek end
must-use

#getc_buffer [*] -> [* | addr:ptr]
# The one-byte buffer getc reads into (a cell of the thread's block).
:asm getc_buffer [*] -> [* | addr:ptr:rax] {
    lea rax, [rel __tls_main]
    cmp qword [rel l2_tls_on], 0
    je .tls1
    mov rax, [gs:8]
.tls1:
    add rax, 40
}
;

#getc [*] -> [* | char:int] || [* | eof:int] || [* | neg_errno:int]
# The next byte of standard input; -1 at the end of the input, and -errno (below -1) on an
# error (a read interrupted by a signal is tried again).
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

#geti [*] -> [* | integer:int]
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

#write_buf [*, addr:ptr | len:int] -> [*]
# Writes len bytes at addr to standard output.
:asm write_buf [*, addr:ptr:rsi | len:int:rdx] -> [*] (effects string-io) {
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

#ewrite_buf [*, addr:ptr | len:int] -> [*]
# Writes len bytes at addr to standard error.
:asm ewrite_buf [*, addr:ptr:rsi | len:int:rdx] -> [*] (effects string-io) {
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

#putc [* | char:int] -> [*]
# Writes one byte to standard output.
:asm putc [* | char:int:rax] -> [*] {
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

#puti [* | n:int] -> [*]
# Writes a signed integer in decimal to standard output (no newline).
:asm puti [* | n:int:rax] -> [*] {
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

#putu [* | n:int] -> [*]
# Writes an unsigned integer in decimal to standard output (no newline).
:asm putu [* | n:int:r9] -> [*] {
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

#uint>str [* | n:int] -> [*, tmp addr:ptr | len:int]
# The decimal digits of an unsigned cell, in a buffer of the thread's:
# valid until its next uint>str.
:asm uint>str [* | n:int:rdi] -> [*, addr:ptr:rsi | len:int:rcx] {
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

#cr [*] -> [*]
# Writes a newline to standard output.
inline word cr 10 putc end

#puts [*, addr:ptr | len:int] -> [*]
# Writes len bytes at addr, then a newline, to standard output.
inline word puts write_buf cr end

#ecr [*] -> [*]
# A newline on stderr.
word ecr "\n" ewrite_buf end

#eputs [*, addr:ptr | len:int] -> [*]
# The string and a newline, both on stderr.
inline word eputs ewrite_buf ecr end

#die [*, addr:ptr | len:int] -> [*]
# Prints "error: " and the message to stderr, then exits with status 1.
word die
    "error: " ewrite_buf eputs
    1 exit
end
noreturn

# ---------------------------------------------------------------------------
#  More output, arguments and the environment
# ---------------------------------------------------------------------------

#space [*] -> [*]
# Writes one space.
word space 32 putc end

#spaces [* | n:int] -> [*]
# Writes n spaces (none for n <= 0).
word spaces 0 max for 32 putc end end

#putiln [* | n] -> [*]
# Writes n in decimal and a newline.
word putiln puti cr end

#putuln [* | n:int] -> [*]
# Writes n as an unsigned number and a newline.
word putuln putu cr end

#put_cells [*, addr:ptr | n:int] -> [*]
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

#arg [* | n:int] -> [*, addr:ptr | len:int]
# Command-line argument n (0 is the program's name) as a string, or 0 0
# when there is none.
word arg
    dup 0 < over argc >= or if drop 0 0 ret end
    argv@ dup strlen
end

# An argument written with a / after its dashes is commented out: "--/help"
# is not --help, "-/v" is not -v. Programs ignore it (with the value it
# would take, "-/o FILE"), up to a "--".

#arg_commented? [*, addr:ptr | len:int] -> [* | flag:flag]
# The argument is commented out: "-/..." or "--/...".
word arg_commented?
    with a n in
        n @ 2 < if 0 ret end
        a @ u8@ '-' != if 0 ret end
        a @ 1 + u8@ '/' == if 1 ret end
        n @ 3 >= if a @ 1 + u8@ '-' == a @ 2 + u8@ '/' == and else 0 end
    end
end

#arg_comments_out? [*, addr:ptr, len:int, opt:ptr | optn:int] -> [* | flag:flag]
# The argument is the option opt commented out with no value in it:
# "--/jobs" of "--jobs" and "-/j" of "-j" (not "--/jobs=4", which takes
# its value with it). For a program to drop the value that follows too.
word arg_comments_out?
    with a n o on in
        a @ n @ arg_commented? not if 0 ret end
        a @ 1 + u8@ '/' == if 1 else 2 end
        with d in
            n @ on @ 1 + != if 0 ret end
            on @ d @ <= if 0 ret end
            a @ o @ d @ memeq not if 0 ret end
            o @ d @ + u8@ '-' == if 0 ret end
            a @ d @ + 1 + o @ d @ + on @ d @ - memeq
        end
    end
end

#active_argc [*] -> [* | n:int]
# The number of arguments not commented out (before a "--"; after it every
# one counts), the program's name included.
word active_argc
    0 0 0
    with i k past in
        while i @ argc < do
            i @ arg
            past @ if 2drop 1
            elif 2dup "--" streq if 2drop past 1 ! 1
            else arg_commented? not
            end
            if k k @ 1 + ! end
            i i @ 1 + !
        end
        k @
    end
end

#active_arg [* | n:int] -> [*, addr:ptr | len:int]
# The n-th argument not commented out (0: the program's name), or 0 0 when
# there is none: arg on the command line as written without its comments.
word active_arg
    0 0
    with n i past in
        n @ 0 < if 0 0 ret end
        while i @ argc < do
            i @ arg
            past @ if 0
            elif 2dup "--" streq if past 1 ! 0
            else 2dup arg_commented?
            end
            if
                2drop
            else
                n @ 0 == if ret end
                2drop n n @ 1 - !
            end
            i i @ 1 + !
        end
        0 0
    end
end

#env_lookup [*, env:ptr, name_addr:ptr | name_len:int] -> [*, addr:ptr, len:int | found:flag]
# The value of a variable in env, a NULL-terminated array of "NAME=value"
# C strings; found is 0 (and addr len 0 0) when it is not there.
word env_lookup
    with e na nl in
        begin
            e @ @ dup 0 == if drop 0 0 0 ret end
            with s in
                # "NAME=value": the name, then '=' (a byte at a time: the
                # variable may be shorter than the name)
                0
                while dup nl @ < if s @ over + u8@ na @ 2 pick + u8@ == else 0 end do 1 + end
                nl @ >= if
                    s @ nl @ + u8@ 61 == if
                        s @ nl @ + 1 + dup strlen 1 ret
                    end
                end
            end
            e e @ 8 + !
        again
    end
end

#getenv [*, name_addr:ptr | name_len:int] -> [*, addr:ptr, len:int | found:flag]
# The value of an environment variable of this program.
word getenv envp -rot env_lookup end
