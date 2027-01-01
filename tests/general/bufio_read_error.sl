import ../../stdlib/stdlib.sl
import ../../stdlib/bufio.sl

# A large read straight from the descriptor keeps its error in the reader.

# The value, or the error in its place.
[*, v:any | err:Err] -> [* | v:any]
inline word either dup if nip else drop end end

word main
    -7 64 br_new 4096 alloc let br buf in
        br buf 4096 br_read either puti cr          # -9: EBADF
        br br_err as int puti cr                      # -9, kept
        br buf 4096 br_read either puti cr          # -9 again, not a fresh read
        buf 4096 free br br_free
    end
    0
end
