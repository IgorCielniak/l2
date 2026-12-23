import ../../stdlib/stdlib.sl
import ../../stdlib/time.sl

# write_buf, puti and putc into a nonblocking pipe nobody reads for a while:
# the short writes and the EAGAIN are retried, nothing is lost.

word main
    open_pipe with r w in
        syscall.fork dup 0 == if
            drop
            w @ close drop
            400000 alloc
            100 sleep_ms
            r @ over 400000 read_all puti cr
            0 exit
        end
        drop
        r @ close drop
        w @ 1 syscall.dup2 drop
        1 4 2048 syscall.fcntl drop     # F_SETFL O_NONBLOCK
        300000 alloc
        with buf in
            buf @ 300000 97 memset_bytes
            buf @ 300000 write_buf
            12345678 puti
            10 putc
            1 close drop
            w @ close drop
            -1 0 0 0 syscall.wait4 drop
            buf @ 300000 free
        end
    end
    0
end
