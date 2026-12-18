# bufio.sl's words no other test calls: bw_fd and br_fd (the descriptors
# given to bw_new and br_new), br_buffered (bytes read ahead and not handed
# out yet, as a reader with a small buffer is consumed) and br_skip_space
# (spaces, tabs, newlines and carriage returns skipped, nothing else; at
# the end of input it stops).
import stdlib.sl
import io.sl
import bufio.sl

word main
    open_pipe
    with r w in
        w @ 64 bw_new
        dup bw_fd w @ == puti 32 putc
        "  \t\r\n 12 x\n\n  -3   \t" bw_write
        bw_free
        w @ close drop
        # a 16-byte buffer: the 20 bytes come in two reads
        r @ 16 br_new
        with br in
            br @ br_fd r @ == puti 32 putc
            br @ br_buffered puti cr
            br @ br_skip_space br_peek puti 32 putc
            br @ br_buffered puti cr
            br @ br_getc putc br @ br_getc putc 32 putc
            br @ br_buffered puti cr
            # the space before x skipped, then x stays
            br @ br_skip_space br_getc putc 32 putc
            br @ br_buffered puti cr
            # newlines and spaces, up to the last bytes of the first read
            br @ br_skip_space br_peek putc
            br @ br_getc drop br @ br_getc putc 32 putc
            br @ br_buffered puti cr
            # the second read has only white space: the end of input
            br @ br_skip_space br_peek puti 32 putc
            br @ br_buffered puti cr
            br @ br_free
        end
        r @ close drop
    end
    # a reader with nothing to skip leaves the byte
    open_pipe
    with r w in
        w @ "x " syscall.write drop w @ close drop
        r @ 16 br_new
        dup br_skip_space br_getc putc cr
        br_free
        r @ close drop
    end
    0
end
