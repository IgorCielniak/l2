import stdlib.sl
import gvars.sl
import arr.sl
import hash.sl

# The checksums that take blocks of bytes against plain ones of a byte a
# turn, the text ending where the mapped memory does; and one digest over
# the SHA digests of texts of every length up to 300.

const AREA 65536

global area
global bad

word slow-crc
    let crc a n in
        crc 0xffffffff bxor
        n for j in j a + u8@ bxor 8 for dup 1 band swap 1 shr swap if 0xedb88320 bxor end end end
        0xffffffff bxor
    end
end

word slow-adler
    let adler a n in
        adler 65535 band adler 16 shr
        n for j in j a + u8@ let b in swap b + 65521 % swap over + 65521 % end end
        16 shl bor
    end
end

#sums [*, n:int | start:int] -> [*]
word sums
    let n start in
        area @ AREA + n - let a in
            start a n crc32_update start a n slow-crc != if n puti " crc32" puts bad 1 +! end
            1 a n adler32_update 1 a n slow-adler != if n puti " adler32" puts bad 1 +! end
            0xfff0fff0 a n adler32_update 0xfff0fff0 a n slow-adler != if n puti " adler32 on" puts bad 1 +! end
        end
    end
end

global all
global one

#digests [*, size:int | fn:ptr] -> [*]
word digests
    let size fn in
        all @ 64 memzero
        301 for n in
            all @ 64 + area @ AREA + n - n memcpy 2drop
            all @ n 64 + one @ fn call
            all @ one @ size memcpy 2drop
        end
        all @ size one @ hex_encode puts
    end
end

word main
    AREA 4096 + alloc
    dup AREA + 4096 munmap drop
    area!
    512 alloc all! 512 alloc one!
    AREA for i in area @ i + i 167 * i 8 shr bxor i 11 shr + u8! end
    100 for j in j dup 0 sums 0x12345678 sums end
    [ 5536 5551 5552 5553 5567 5568 5569 11104 11105 20001 ] dup foreach 77 sums end arr_free
    32 &sha256 digests
    20 &sha1 digests
    64 &sha512 digests
    AREA for j in j area @ + 255 u8! end
    [ 5552 5553 60000 65536 ] dup foreach 0 sums end arr_free
    bad @ 0 == if "ok" puts end
    all @ 512 free one @ 512 free area @ AREA free
    0
end
