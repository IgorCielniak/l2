# crc32 of every length up to 700, at 16 places: the same as byte after byte (from 64
# bytes on it folds with pclmulqdq), and as a text in two parts.
import stdlib.sl
import hash.sl

[*] -> [* | int]
word main
    800 alloc 7 0 let buf x bad in
        800 for i in x 75 * 74 + 65537 % x! buf i + x 255 band u8! end
        700 for n in
            buf n 16 % + 0 let a crc in
                n for i in crc a i + 1 crc32_update crc! end
                a n crc32 crc != if 1 bad+! end
                n 3 / let k in 0 a k crc32_update a k + n k - crc32_update crc != if 1 bad+! end end
            end
        end
        bad puti " wrong\n" write_buf
        "123456789" crc32 puti cr
        buf 800 free
    end
    0
end
