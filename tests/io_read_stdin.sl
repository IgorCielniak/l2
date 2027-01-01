import ../stdlib/stdlib.sl
import core/io.sl

# The value, or the error in its place.
[*, v:any | err:Err] -> [* | v:any]
inline word either dup if nip else drop end end

word main
    1024 alloc let buffer in
        buffer 1024 input either
        dup 0 == if
            drop
            "input eof" puts
            0
        else
            dup 0 > if
                buffer swap write_buf
                0
            else
                "input failed errno=" puts
                puti
                1
            end
        end
        buffer 1024 free
        exit
    end
end
