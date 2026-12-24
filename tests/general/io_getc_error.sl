import ../../stdlib/stdlib.sl

# getc: -1 at the end of the input, -errno (not -1) on an error.

word main
    open_pipe let r w in
        w "A" write_all ignore
        w close ignore
        r 0 syscall.dup2 drop
        r close ignore
        getc puti cr       # 65
        getc puti cr       # -1: the end
        0 close ignore
        getc puti cr       # -9: EBADF
    end
    0
end
