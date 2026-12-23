import ../../stdlib/stdlib.sl
import ../../stdlib/bufio.sl

# A large read straight from the descriptor keeps its error in the reader.

word main
    -7 64 br_new with br in
        br @ 4096 alloc 4096 br_read puti cr    # -9: EBADF
        br @ br_err puti cr                      # -9, kept
        br @ 4096 alloc 4096 br_read puti cr    # -9 again, not a fresh read
    end
    0
end
