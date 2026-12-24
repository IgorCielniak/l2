import ../../stdlib/stdlib.sl
import ../../stdlib/bufio.sl

# A large read straight from the descriptor keeps its error in the reader.

word main
    -7 64 br_new 4096 alloc with br buf in
        br @ buf @ 4096 br_read puti cr          # -9: EBADF
        br @ br_err puti cr                      # -9, kept
        br @ buf @ 4096 br_read puti cr          # -9 again, not a fresh read
        buf @ 4096 free br @ br_free
    end
    0
end
