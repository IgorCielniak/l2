# uuid - random UUIDs (version 4) and their text form
#
#   uuid4 2dup puts str_free        # e.g. 0f8fad5b-d9cb-469f-a165-70867728950e
#
#   16 alloc  "0f8fad5b-d9cb-469f-a165-70867728950e" 2 pick uuid_parse ...
#
# A UUID is 16 bytes; its text is 36: 8-4-4-4-12 lowercase hex digits.

import stdlib.sl
import encoding.sl

# Writes a random UUID (version 4, variant 1) as 16 bytes at buf, from
# the kernel's random numbers.
[* | buf:ptr] -> [*]
word uuid4_bytes
    dup 16 0 syscall.getrandom drop
    dup 6 + dup u8@ 15 band 64 bor u8!
    8 + dup u8@ 63 band 128 bor u8!
end

# The 16 bytes as UUID text, a new string (free it with str_free).
[* | bytes:ptr] -> [*, own addr:ptr | len:int]
word uuid_format
    37 halloc let p in
        # the digits at the end, then each group to its place, the first first
        16 p 4 + hex_encode 2drop
        p p 4 + @ !
        p 8 + 45 u8! p 9 + p 12 + u32@ u32!
        p 13 + 45 u8! p 14 + p 16 + u32@ u32!
        p 18 + 45 u8! p 19 + p 20 + u32@ u32!
        p 23 + 45 u8! p 36 + 0 u8!
        p 36
    end
end

# A random UUID's text, a new string (free it with str_free).
[*] -> [*, own addr:ptr | len:int]
word uuid4
    16 blk_alloc dup uuid4_bytes dup uuid_format rot 16 blk_free
end

# Reads UUID text (36 bytes, hex digits of either case, dashes after the
# 8th, 12th, 16th and 20th digits) into 16 bytes at buf: 1, or 0 for text
# of another form (buf then holds what was read before).
[*, addr:ptr, len:int | buf:ptr] -> [* | ok:bool]
word uuid_parse
    let a n buf in
        n 36 != if 0 ret end
        a 8 buf hex_decode nip nip not if 0 ret end
        a 8 + u8@ 45 != if 0 ret end
        a 9 + 4 buf 4 + hex_decode nip nip not if 0 ret end
        a 13 + u8@ 45 != if 0 ret end
        a 14 + 4 buf 6 + hex_decode nip nip not if 0 ret end
        a 18 + u8@ 45 != if 0 ret end
        a 19 + 4 buf 8 + hex_decode nip nip not if 0 ret end
        a 23 + u8@ 45 != if 0 ret end
        a 24 + 12 buf 10 + hex_decode nip nip
    end
end
