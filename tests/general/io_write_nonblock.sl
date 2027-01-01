import ../../stdlib/stdlib.sl
import ../../stdlib/time.sl

# write_buf, puti and putc into a nonblocking pipe nobody reads for a while:
# the short writes and the EAGAIN are retried, nothing is lost.

# The value, or the error in its place.
[*, v:any | err:Err] -> [* | v:any]
inline word either dup if nip else drop end end

word main
    open_pipe ignore let r w in
        syscall.fork dup 0 == if
            drop
            w close ignore
            400000 alloc
            100 sleep_ms
            r over 400000 read_all either puti cr
            0 exit
        end
        drop
        r close ignore
        w 1 syscall.dup2 drop
        1 4 2048 syscall.fcntl drop     # F_SETFL O_NONBLOCK
        300000 alloc
        let buf in
            buf 300000 97 memset_bytes
            buf 300000 write_buf
            12345678 puti
            10 putc
            1 close ignore
            w close ignore
            -1 0 0 0 syscall.wait4 drop
            buf 300000 free
        end
    end
    0
end
