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
#   [bw + 32]  error: 0, or that of the first failed write
#   [bw + 40]  1 a block of the heap, 0 the static stdout writer
#
# Reader layout (48 bytes; the buffer is a separate allocation):
#   [br +  0]  fd
#   [br +  8]  buffer address
#   [br + 16]  offset of the next unread byte
#   [br + 24]  offset of the end of the buffered bytes
#   [br + 32]  capacity
#   [br + 40]  state: 0 open, 1 end of input, or an error

import stdlib.sl
import hma.sl
import lang/is.sl
import lang/foreach.sl

# What reads from a descriptor through a buffer.
type BufReader ptr

# ---------------------------------------------------------------------------
#  Writer
# ---------------------------------------------------------------------------

# The descriptor the writer writes to.
[* | bw:ptr] -> [* | fd:Fd]
word bw_fd @ end

# The number of bytes waiting in the buffer.
[* | bw:ptr] -> [* | n:int]
word bw_buffered 16 + @ end

# The first write's error.
[* | bw:ptr] -> [* | err:Err]
word bw_err 32 + @ end

# A writer on fd with a buffer of `capacity` bytes (at least 64).
[*, fd:Fd | capacity:int] -> [* | own bw:ptr]
word bw_new
    64 max
    let fd cap in
        cap 48 + halloc
        dup fd !
        dup 8 + over 48 + !
        dup 16 + 0 !
        dup 24 + cap !
        dup 32 + 0 !
        dup 40 + 1 !
    end
end
must-use

# The memory of bw_stdout's writer, in the thread's block (core.sl's
# tls): its 48-byte header, then its 4096-byte buffer.
[*] -> [* | addr:ptr]
word __bw_stdout_mem tls TLS_BW_STDOUT + end

# A writer on stdout whose 4096-byte buffer is the thread's own (each
# thread has one): nothing to free, but flush it (bw_flush or bw_free)
# before the program (or the thread) ends.
[*] -> [* | bw:ptr]
word bw_stdout
    __bw_stdout_mem
    dup 24 + @ 0 == if
        dup 1 !
        dup 8 + over 48 + !
        dup 24 + 4096 !
    end
end

# Writes len bytes straight to the writer's descriptor (all of them,
# retrying partial writes) and records a failure.
[*, bw:ptr, addr:ptr | len:int] -> [*]
word __bw_put
    let bw addr len in
        bw 32 + @ 0 == if
            bw @ addr len write_all
            dup if bw 32 + swap ! else drop end
        end
    end
end

# Writes out the buffered bytes.
[* | bw:ptr] -> [* | bw:ptr]
word bw_flush
    dup bw_buffered 0 > if
        dup dup 8 + @ over bw_buffered __bw_put
        dup 16 + 0 !
    end
end

# Flushes the writer, then frees it (the static stdout writer is only
# flushed).
[* | bw:ptr] -> [*]
word bw_free
    bw_flush
    dup 40 + @ if hfree else drop end
end

# Appends len bytes.  A piece that does not fit in the free room flushes
# the buffer first; one at least as large as the whole buffer is written
# directly.
[*, bw:ptr, addr:ptr | len:int] -> [* | bw:ptr]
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

# Appends one byte.
[*, bw:ptr | byte:int] -> [* | bw:ptr]
word bw_char
    over dup bw_buffered swap 24 + @ >= if swap bw_flush swap end
    over dup 8 + @ swap bw_buffered + swap u8!
    dup 16 + dup @ 1 + !
end

# Appends a newline.
[* | bw:ptr] -> [* | bw:ptr]
word bw_cr 10 bw_char end

# Appends the string and a newline.
[*, bw:ptr, addr:ptr | len:int] -> [* | bw:ptr]
word bw_line bw_write bw_cr end

# Appends the unsigned number n in base (2 to 16), lowercase digits.
[*, bw:ptr, n:int | base:int] -> [* | bw:ptr]
word __bw_digits
    let bw n base in
        # (room for any number: written without counting its digits first)
        bw 24 + @ bw bw_buffered - 64 >= if
            bw 8 + @ bw bw_buffered + n base 0 uint>buf bw 8 + @ - bw 16 + swap !
            bw ret
        end
        n base _digits_len
        let count in
            bw 24 + @ bw bw_buffered - count < if bw bw_flush drop end
            bw 8 + @ bw bw_buffered + n base 0 uint>buf drop
            bw 16 + bw bw_buffered count + !
        end
        bw
    end
end

# Appends n as an unsigned decimal number.
[*, bw:ptr | n:int] -> [* | bw:ptr]
word bw_uint 10 __bw_digits end

# Appends n as a signed decimal number.
[*, bw:ptr | n:int] -> [* | bw:ptr]
word bw_int
    dup 0 < if
        swap 45 bw_char swap neg
    end
    10 __bw_digits
end
wrapping

# Appends n as an unsigned hexadecimal number (lowercase, no prefix).
[*, bw:ptr | n:int] -> [* | bw:ptr]
word bw_hex 16 __bw_digits end

# ---------------------------------------------------------------------------
#  Reader
# ---------------------------------------------------------------------------

# The descriptor the reader reads from.
[* | br:BufReader] -> [* | fd:Fd]
word br_fd @ end

# The number of bytes read from the descriptor and not handed out yet.
[* | br:BufReader] -> [* | n:int]
word br_buffered dup 24 + @ swap 16 + @ - end

# The error of a read that failed.
[* | br:BufReader] -> [* | err:Err]
word br_err 40 + @ dup 0 > if drop 0 end end

# A reader on fd with a buffer of `capacity` bytes (at least 16).
[*, fd:Fd | capacity:int] -> [* | own br:BufReader]
word br_new
    16 max
    let fd cap in
        48 halloc
        dup fd !
        dup 8 + cap halloc !
        dup 16 + 0 !
        dup 24 + 0 !
        dup 32 + cap !
        dup 40 + 0 !
    end
end
must-use

# Frees the reader (the descriptor stays open).
[* | own br:BufReader] -> [*]
word br_free
    dup 8 + @ hfree hfree
end

# Reads more input after the buffered bytes: first moves them to the start
# of the buffer, and doubles the buffer when they fill it.  The result is
# the number of bytes read, 0 at the end of input, or an error; the
# end and errors are remembered and later fills return 0 at once.
[* | br:BufReader] -> [* | n:int|Err]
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
                br 32 + dup @ 2 * !
                br 8 + br 8 + @ br 32 + @ hrealloc !
            end
            -4
            while dup -4 == do
                drop
                br @ br 8 + @ br 24 + @ + br 32 + @ br 24 + @ - syscall.read
            end
            dup 0 > if
                br 24 + over br 24 + @ + !
            else
                dup 0 == if br 40 + 1 ! else br 40 + over ! end
            end
        end
    end
end

# The next byte, or -1 at the end of input (or after an error).
[* | br:BufReader] -> [* | byte:int]
word br_getc
    dup br_buffered 0 == if
        dup __br_fill 0 <= if drop -1 ret end
    end
    dup 8 + @ over 16 + @ + u8@
    swap 16 + dup @ 1 + !
end

# The next byte without consuming it, or -1 at the end of input.
[* | br:BufReader] -> [* | byte:int]
word br_peek
    dup br_buffered 0 == if
        dup __br_fill 0 <= if drop -1 ret end
    end
    dup 8 + @ swap 16 + @ + u8@
end

# Reads up to len bytes into buf: what is buffered, else one read.  n is 0
# at the end of input.
[*, br:BufReader, buf:ptr | len:int] -> [*, n:int | err:Err]
word br_read
    let br buf len in
        br br_buffered 0 == if
            len br 32 + @ >= br 40 + @ 0 == and if
                # a large read bypasses the buffer
                -4
                while dup -4 == do
                    drop br @ buf len syscall.read
                end
                dup 0 == if br 40 + 1 ! end
                dup 0 < if br 40 + over ! end     # kept: br_err, and the next reads
                checked ret
            end
            br __br_fill 0 <= if 0 br br_err ret end
        end
        br br_buffered len min
        let n in
            buf br 8 + @ br 16 + @ + n memcpy 2drop
            br 16 + dup @ n + !
            n 0
        end
    end
end

# The text up to the next delim byte, which is consumed but not included.
# At the end of input the rest is returned (ok 1) if there is any, else
# ok is 0 (and addr len are 0 0).  The text stays valid until the next
# read from this reader.
[*, br:BufReader | delim:int] -> [*, tmp addr:ptr in br, len:int | ok:bool]
word br_until
    0 let br delim scanned in
        begin
            br 8 + @ br 16 + @ + scanned +
            br br_buffered scanned -
            delim index_of_byte
            dup 0 >= if
                scanned +
                br 8 + @ br 16 + @ + swap
                br 16 + dup @ 2 pick + 1 + !
                1 ret
            end
            drop
            br br_buffered scanned!
            br __br_fill 0 <= if
                br br_buffered 0 == if 0 0 0 ret end
                br 8 + @ br 16 + @ + br br_buffered
                br 16 + br 24 + @ !
                1 ret
            end
        again
    end
end

# The next line without its '\n'; see br_until.
[* | br:BufReader] -> [*, tmp addr:ptr in br, len:int | ok:bool]
word br_line 10 br_until end

# `br foreach let line:str in ... end end`: each line to the end of the input.
[* | br:BufReader] -> [*, tmp line:str | more:bool] || [* | more:bool]
word _br_next br_line dup 0 == if nip nip end end

each-with BufReader _br_next

# Consumes spaces, tabs, newlines and carriage returns.
[* | br:BufReader] -> [* | br:BufReader]
word br_skip_space
    begin
        dup br_peek
        is? [32 | 9 | 10 | 13]
        not if ret end
        dup 16 + 1 +!
    again
end

# The integer at p after white space, as br_int reads it, and the address
# after its last digit; 0 0 when it has no digit, or does not end before
# end.
[*, p:ptr:rsi | end_:ptr:rdi] -> [*, n:int:rax | next:ptr:rsi]
:asm __br_int_at {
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

# Skips white space, then reads a decimal integer with an optional '-'.
# ok is 0 (and n 0) when the input ends or no digit follows; the byte after
# the number is not consumed.  Numbers outside the 64-bit range wrap.
[* | br:BufReader] -> [*, n:int | ok:bool]
word br_int
    # (one that is all in the buffer, at once)
    dup 8 + @ over 16 + @ + over dup 8 + @ swap 24 + @ + __br_int_at
    dup if
        rot dup 8 + @ rot swap - swap 16 + swap ! 1 ret
    end
    2drop
    br_skip_space
    0 0 0 let br negative n digits in
        br br_peek 45 == if br br_getc drop 1 negative! end
        begin
            br br_peek
            dup 48 < over 57 > or if drop break end
            48 - n 10 * + n!
            br br_getc drop
            1 digits+!
        again
        digits 0 == if
            0 0
        else
            n negative if neg end 1
        end
    end
end
wrapping
