import ../../stdlib/stdlib.sl

# getc: -1 at the end of the input, and on an error, with what it was.

word main
    open_pipe ignore let r w in
        w "A" write_all ignore
        w close ignore
        r 0 syscall.dup2 drop
        r close ignore
        getc as int puti " " write_buf puti cr       # 0 65
        getc as int puti " " write_buf puti cr       # 0 -1: the end
        0 close ignore
        getc as int puti " " write_buf puti cr       # -9: EBADF
    end
    0
end
