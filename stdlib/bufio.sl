# bufio - buffered writes to and reads from a file descriptor
#
# A writer collects small writes in a buffer and hands them to the kernel
# in one write() when the buffer is full or flushed, instead of one system
# call per piece.  It is opt-in: puts, puti and the other io.sl words keep
# writing directly, so flush a writer before mixing them on one descriptor.
#
#   1 4096 bw_new                       # a writer on stdout (fd 1)
#   "x = " bw_write 42 bw_int bw_cr     # each word leaves the writer
#   bw_free                             # flushes, then frees it
#
#   bw_stdout "hi" bw_line bw_flush drop    # stdout, with a static buffer
#
# A write error is kept (bw_err) and later writes are dropped.  bw_free
# flushes; a program that exits without flushing loses what is buffered.
#
# A reader fills its buffer with one read() and hands out bytes, lines and
# numbers from it:
#
#   0 4096 br_new                       # a reader on stdin (fd 0)
#   while dup br_line do puts end 2drop # each line, without its '\n'
#   br_free
#
# A line (or any text br_until returns) points into the reader's buffer and
# is valid until the next read from that reader.  The buffer grows to hold a
# line longer than it.  Neither br_free nor bw_free closes the descriptor.
#
# Writer layout (48 bytes, the buffer follows it in the same allocation):
#   [bw +  0]  fd
#   [bw +  8]  buffer address
#   [bw + 16]  bytes buffered
#   [bw + 24]  capacity
#   [bw + 32]  error: 0, or the negative errno of the first failed write
#   [bw + 40]  allocation size (0 for the static stdout writer)
#
# Reader layout (48 bytes; the buffer is a separate allocation):
#   [br +  0]  fd
#   [br +  8]  buffer address
#   [br + 16]  offset of the next unread byte
#   [br + 24]  offset of the end of the buffered bytes
#   [br + 32]  capacity
#   [br + 40]  state: 0 open, 1 end of input, or a negative errno

import stdlib.sl

# ---------------------------------------------------------------------------
#  Writer
# ---------------------------------------------------------------------------

#bw_fd [* | bw:ptr] -> [* | fd:Fd]
# The descriptor the writer writes to.
word bw_fd @ end

#bw_buffered [* | bw:ptr] -> [* | n:int]
# The number of bytes waiting in the buffer.
word bw_buffered 16 + @ end

#bw_err [* | bw:ptr] -> [* | err:int]
# 0, or the negative errno of the first write that failed.
word bw_err 32 + @ end

#bw_new [*, fd:Fd | capacity:int] -> [* | own bw:ptr]
# A writer on fd with a buffer of `capacity` bytes (at least 64).
word bw_new
    64 max
    let fd cap in
        cap 48 + alloc
        dup fd !
        dup 8 + over 48 + !
        dup 16 + 0 !
        dup 24 + cap !
        dup 32 + 0 !
        dup 40 + cap 48 + !
    end
end
must-use

#__bw_stdout_mem [*] -> [* | addr:ptr]
# The memory of bw_stdout's writer, in the thread's block (core.sl's
# tls): its 48-byte header, then its 4096-byte buffer.
word __bw_stdout_mem tls TLS_BW_STDOUT + end

#bw_stdout [*] -> [* | bw:ptr]
# A writer on stdout whose 4096-byte buffer is the thread's own (each
# thread has one): nothing to free, but flush it (bw_flush or bw_free)
# before the program (or the thread) ends.
word bw_stdout
    __bw_stdout_mem
    dup 24 + @ 0 == if
        dup 1 !
        dup 8 + over 48 + !
        dup 24 + 4096 !
    end
end

#__bw_put [*, bw:ptr, addr:ptr | len:int] -> [*]
# Writes len bytes straight to the writer's descriptor (all of them,
# retrying partial writes) and records a failure.
word __bw_put
    let bw addr len in
        bw 32 + @ 0 == if
            bw @ addr len write_all
            dup 0 < if bw 32 + swap ! else drop end
        end
    end
end

#bw_flush [* | bw:ptr] -> [* | bw:ptr]
# Writes out the buffered bytes.
word bw_flush
    dup bw_buffered 0 > if
        dup dup 8 + @ over bw_buffered __bw_put
        dup 16 + 0 !
    end
end

#bw_free [* | bw:ptr] -> [*]
# Flushes the writer, then frees it (the static stdout writer is only
# flushed).
word bw_free
    bw_flush
    dup 40 + @ dup 0 > if free else 2drop end
end

#bw_write [*, bw:ptr, addr:ptr | len:int] -> [* | bw:ptr]
# Appends len bytes.  A piece that does not fit in the free room flushes
# the buffer first; one at least as large as the whole buffer is written
# directly.
word bw_write
    let bw addr len in
        bw 24 + @ bw bw_buffered - len < if
            bw bw_flush drop
        end
        len bw 24 + @ >= if
            bw addr len __bw_put
        else
            bw 8 + @ bw bw_buffered + addr len memcpy 2drop
            bw 16 + bw bw_buffered len + !
        end
        bw
    end
end

#bw_char [*, bw:ptr | byte:byte] -> [* | bw:ptr]
# Appends one byte.
word bw_char
    over dup bw_buffered swap 24 + @ >= if swap bw_flush swap end
    over dup 8 + @ swap bw_buffered + swap u8!
    dup 16 + dup @ 1 + !
end

#bw_cr [* | bw:ptr] -> [* | bw:ptr]
# Appends a newline.
word bw_cr 10 bw_char end

#bw_line [*, bw:ptr, addr:ptr | len:int] -> [* | bw:ptr]
# Appends the string and a newline.
word bw_line bw_write bw_cr end

#__bw_digits [*, bw:ptr, n | base:int] -> [* | bw:ptr]
# Appends the unsigned number n in base (2 to 16), lowercase digits.
word __bw_digits
    let bw n base in
        n base _digits_len
        let count in
            bw 24 + @ bw bw_buffered - count < if bw bw_flush drop end
            bw 8 + @ bw bw_buffered + n base 0 uint>buf drop
            bw 16 + bw bw_buffered count + !
        end
        bw
    end
end

#bw_uint [*, bw:ptr | n] -> [* | bw:ptr]
# Appends n as an unsigned decimal number.
word bw_uint 10 __bw_digits end

#bw_int [*, bw:ptr | n] -> [* | bw:ptr]
# Appends n as a signed decimal number.
word bw_int
    dup 0 < if
        swap 45 bw_char swap neg
    end
    10 __bw_digits
end
wrapping

#bw_hex [*, bw:ptr | n] -> [* | bw:ptr]
# Appends n as an unsigned hexadecimal number (lowercase, no prefix).
word bw_hex 16 __bw_digits end

# ---------------------------------------------------------------------------
#  Reader
# ---------------------------------------------------------------------------

#br_fd [* | br:ptr] -> [* | fd:Fd]
# The descriptor the reader reads from.
word br_fd @ end

#br_buffered [* | br:ptr] -> [* | n:int]
# The number of bytes read from the descriptor and not handed out yet.
word br_buffered dup 24 + @ swap 16 + @ - end

#br_err [* | br:ptr] -> [* | err:int]
# 0, or the negative errno of a read that failed.
word br_err 40 + @ dup 0 > if drop 0 end end

#br_new [*, fd:Fd | capacity:int] -> [* | own br:ptr]
# A reader on fd with a buffer of `capacity` bytes (at least 16).
word br_new
    16 max
    let fd cap in
        48 alloc
        dup fd !
        dup 8 + cap alloc !
        dup 16 + 0 !
        dup 24 + 0 !
        dup 32 + cap !
        dup 40 + 0 !
    end
end
must-use

#br_free [* | br:ptr] -> [*]
# Frees the reader (the descriptor stays open).
word br_free
    dup 8 + @ over 32 + @ free
    48 free
end

#__br_fill [* | br:ptr] -> [* | n:int]
# Reads more input after the buffered bytes: first moves them to the start
# of the buffer, and doubles the buffer when they fill it.  The result is
# the number of bytes read, 0 at the end of input, or a negative errno; the
# end and errors are remembered and later fills return 0 at once.
word __br_fill
    let br in
        br 40 + @ 0 != if
            0
        else
            # move the unread bytes to the front
            br 16 + @ 0 > if
                br 8 + @ dup br 16 + @ + br br_buffered memmove
                br 24 + br br_buffered !
                br 16 + 0 !
            end
            # a full buffer grows
            br 24 + @ br 32 + @ == if
                br 32 + @ 2 * alloc
                dup br 8 + @ br 24 + @ memcpy 2drop
                br 8 + @ br 32 + @ free
                br 8 + swap !
                br 32 + dup @ 2 * !
            end
            -4
            while dup -4 == do
                drop
                br @ br 8 + @ br 24 + @ + br 32 + @ br 24 + @ - read
            end
            dup 0 > if
                br 24 + over br 24 + @ + !
            else
                dup 0 == if br 40 + 1 ! else br 40 + over ! end
            end
        end
    end
end

#br_getc [* | br:ptr] -> [* | byte:byte]
# The next byte, or -1 at the end of input (or after an error).
word br_getc
    dup br_buffered 0 == if
        dup __br_fill 0 <= if drop -1 ret end
    end
    dup 8 + @ over 16 + @ + u8@
    swap 16 + dup @ 1 + !
end

#br_peek [* | br:ptr] -> [* | byte:byte]
# The next byte without consuming it, or -1 at the end of input.
word br_peek
    dup br_buffered 0 == if
        dup __br_fill 0 <= if drop -1 ret end
    end
    dup 8 + @ swap 16 + @ + u8@
end

#br_read [*, br:ptr, buf:ptr | len:int] -> [* | n:int]
# Reads up to len bytes into buf: what is buffered, else one read.  The
# result is the number of bytes, 0 at the end of input, or a negative errno.
word br_read
    let br buf len in
        br br_buffered 0 == if
            len br 32 + @ >= br 40 + @ 0 == and if
                # a large read bypasses the buffer
                -4
                while dup -4 == do
                    drop br @ buf len read
                end
                dup 0 == if br 40 + 1 ! end
                dup 0 < if br 40 + over ! end     # kept: br_err, and the next reads
                ret
            end
            br __br_fill dup 0 <= if
                drop br 40 + @ dup 0 > if drop 0 end
                ret
            end
            drop
        end
        br br_buffered len min
        let n in
            buf br 8 + @ br 16 + @ + n memcpy 2drop
            br 16 + dup @ n + !
            n
        end
    end
end

#br_until [*, br:ptr | delim:int] -> [*, tmp addr:ptr, len:int | ok:flag]
# The text up to the next delim byte, which is consumed but not included.
# At the end of input the rest is returned (ok 1) if there is any, else
# ok is 0 (and addr len are 0 0).  The text stays valid until the next
# read from this reader.
word br_until
    0 with br delim scanned in
        begin
            br @ 8 + @ br @ 16 + @ + scanned @ +
            br @ br_buffered scanned @ -
            delim @ index_of_byte
            dup 0 >= if
                scanned @ +
                br @ 8 + @ br @ 16 + @ + swap
                br @ 16 + dup @ 2 pick + 1 + !
                1 ret
            end
            drop
            br @ br_buffered scanned swap !
            br @ __br_fill 0 <= if
                br @ br_buffered 0 == if 0 0 0 ret end
                br @ 8 + @ br @ 16 + @ + br @ br_buffered
                br @ 16 + br @ 24 + @ !
                1 ret
            end
        again
    end
end

#br_line [* | br:ptr] -> [*, tmp addr:ptr, len:int | ok:flag]
# The next line without its '\n'; see br_until.
word br_line 10 br_until end

#br_skip_space [* | br:ptr] -> [* | br:ptr]
# Consumes spaces, tabs, newlines and carriage returns.
word br_skip_space
    begin
        dup br_peek
        dup 32 == over 9 == or over 10 == or swap 13 == or
        not if ret end
        dup 16 + 1 +!
    again
end

#__br_int_at [*, p:ptr | end:ptr] -> [*, n:int | next:ptr]
# The integer at p after white space, as br_int reads it, and the address
# after its last digit; 0 0 when it has no digit, or does not end before
# end.
:asm __br_int_at [*, p:ptr:rsi | end_:ptr:rdi] -> [*, n:int:rax | next:ptr:rsi] {
    ; rax the number, edx the byte (rsi is after it), r8 -1 after a '-', else 0
    xor eax, eax
.space:
    cmp rsi, rdi
    jae .none
    movzx edx, byte [rsi]
    inc rsi
    cmp edx, 32
    je .space
    lea ecx, [rdx - 9]
    cmp ecx, 2                     ; a tab or a newline
    jb .space
    cmp edx, 13
    je .space
    xor r8d, r8d
    cmp edx, '-'
    jne .first
    dec r8
    cmp rsi, rdi
    jae .none
    movzx edx, byte [rsi]
    inc rsi
.first:
    sub edx, 48
    cmp edx, 10
    jae .none
.digit:
    lea rax, [rax + rax*4]
    lea rax, [rdx + rax*2]
    cmp rsi, rdi
    jae .none
    movzx edx, byte [rsi]
    inc rsi
    sub edx, 48
    cmp edx, 10
    jb .digit
    dec rsi
    xor rax, r8                    ; negated after a '-'
    sub rax, r8
    jmp .done
.none:
    xor eax, eax
    xor esi, esi
.done:
}
;

#br_int [* | br:ptr] -> [*, n:int | ok:flag]
# Skips white space, then reads a decimal integer with an optional '-'.
# ok is 0 (and n 0) when the input ends or no digit follows; the byte after
# the number is not consumed.  Numbers outside the 64-bit range wrap.
word br_int
    # (one that is all in the buffer, at once)
    dup 8 + @ over 16 + @ + over dup 8 + @ swap 24 + @ + __br_int_at
    dup if
        rot dup 8 + @ rot swap - swap 16 + swap ! 1 ret
    end
    2drop
    br_skip_space
    0 0 0 with br negative n digits in
        br @ br_peek 45 == if br @ br_getc drop negative 1 ! end
        begin
            br @ br_peek
            dup 48 < over 57 > or if drop break end
            48 - n @ 10 * + n swap !
            br @ br_getc drop
            digits digits @ 1 + !
        again
        digits @ 0 == if
            0 0
        else
            n @ negative @ if neg end 1
        end
    end
end
wrapping
