import ../../stdlib/stdlib.sl

# getc: -1 at the end of the input, -errno (not -1) on an error.

word main
    open_pipe with r w in
        w @ "A" write_all drop
        w @ close drop
        r @ 0 syscall.dup2 drop
        r @ close drop
        getc puti cr       # 65
        getc puti cr       # -1: the end
        0 close drop
        getc puti cr       # -9: EBADF
    end
    0
end
