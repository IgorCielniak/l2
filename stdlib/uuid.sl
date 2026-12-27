# uuid - random UUIDs (version 4) and their text form
#
#   uuid4 2dup puts str_free        # e.g. 0f8fad5b-d9cb-469f-a165-70867728950e
#
#   16 alloc  "0f8fad5b-d9cb-469f-a165-70867728950e" 2 pick uuid_parse ...
#
# A UUID is 16 bytes; its text is 36: 8-4-4-4-12 lowercase hex digits.

import stdlib.sl
import strbuf.sl

#uuid4_bytes [* | buf:ptr] -> [*]
# Writes a random UUID (version 4, variant 1) as 16 bytes at buf, from
# the kernel's random numbers.
word uuid4_bytes
    dup 16 0 syscall.getrandom drop
    dup 6 + dup u8@ 15 band 64 bor u8!
    8 + dup u8@ 63 band 128 bor u8!
end

#uuid_format [* | bytes:ptr] -> [*, own addr:ptr | len:int]
# The 16 bytes as UUID text, a new string (free it with str_free).
word uuid_format
    36 strbuf_new swap
    16 for
        16 r@ -
        dup 4 == over 6 == or over 8 == or over 10 == or if
            rot 45 strbuf_append_char -rot
        end
        over + u8@
        rot over 4 shr hex_char strbuf_append_char
        swap 15 band hex_char strbuf_append_char
        swap
    end
    drop strbuf_detach
end

#uuid4 [*] -> [*, own addr:ptr | len:int]
# A random UUID's text, a new string (free it with str_free).
word uuid4
    16 alloc dup uuid4_bytes dup uuid_format rot 16 free
end

#uuid_parse [*, addr:ptr, len:int | buf:ptr] -> [* | ok:flag]
# Reads UUID text (36 bytes, hex digits of either case, dashes after the
# 8th, 12th, 16th and 20th digits) into 16 bytes at buf: 1, or 0 for text
# of another form (buf then holds what was read before).
word uuid_parse
    let a n buf in
        n 36 != if 0 ret end
        0 0
        with i k in
            begin
                i @ 36 >= if 1 ret end
                i @ 8 == i @ 13 == or i @ 18 == or i @ 23 == or if
                    a i @ + u8@ 45 != if 0 ret end
                    i 1 +!
                    continue
                end
                a i @ + u8@ hex_digit_value a i @ + 1 + u8@ hex_digit_value
                2dup bor 0 < if 2drop 0 ret end
                swap 4 shl bor buf k @ + swap u8!
                i 2 +! k 1 +!
            again
        end
    end
end
