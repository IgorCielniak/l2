# strbuf_append_int, strbuf_append_digits and uint>buf: numbers of 1 to 20
# digits, the smallest, the largest and those around 0, in buffers with every
# room from none to more than a number needs; at run time and in compile-time
# code.
import stdlib.sl
import strbuf.sl

#digits [*, to:ptr | n:int] -> [* | len:int]
# The digits of the unsigned n, the simple way.
word digits
    let to n in
        1 n while dup 10 u>= do 10 u/ swap 1 + swap end drop
        let count in
            count for i in to count i - 1 - + n 10 u% 48 + u8! n 10 u/ n! end
            count
        end
    end
end

#in-room [*, want:ptr, len:int, room:int, n:int | signed:flag] -> [* | ok:flag]
# n appended to a buffer of 64 bytes with that room left, then a letter.
word in-room
    let want len room n signed in
        64 strbuf_new
        64 room - for 120 strbuf_append_char end
        n signed if strbuf_append_int else strbuf_append_digits end
        33 strbuf_append_char
        let sb in
            64 room - let at in
                sb strbuf_len at len + 1 + ==
                sb strbuf_data at + want len memeq and
                sb strbuf_data at + len + u8@ 33 == and
                sb strbuf_cap sb strbuf_len >= and
                at for i in sb strbuf_data i + u8@ 120 == and end
            end
            sb strbuf_free
        end
    end
end

#bad-rooms [*, n:int | signed:flag] -> [* | count:int]
# How many of the rooms 0 to 24 it is wrong in.
word bad-rooms
    let n signed in
        32 alloc let want in
            signed n 0 < and if want 45 u8! want 1 + n neg digits 1 + else want n digits end
            0 let len bad in
                25 for room in want len room n signed in-room not if bad 1 + bad! end end
                want 32 free
                bad
            end
        end
    end
end wrapping

#count-bad [*] -> [* | count:int]
word count-bad
    0 1 let bad low in
        # (from 10^k to 10^(k + 1) - 1, those of 20 digits up to 2^64 - 1)
        20 for k in
            k 19 == if -1 else low 10 * 1 - end let high in
                low 0 bad-rooms high 0 bad-rooms + bad + bad!
                k 19 < if
                    low 1 bad-rooms high 1 bad-rooms + low neg 1 bad-rooms + high neg 1 bad-rooms + bad + bad!
                end
            end
            low 10 * low!
        end
        0 1 bad-rooms 0 0 bad-rooms + bad + bad!
        0x7fffffffffffffff 1 bad-rooms 0x8000000000000000 1 bad-rooms + bad + bad!
        bad
    end
end wrapping

# At compile time only what is wrong is printed.
word at-compile-time count-bad let bad in bad if bad puti " wrong at compile time" puts end end end immediate compile-only
at-compile-time

word main
    count-bad puti cr
    16 strbuf_new 0x8000000000000000 strbuf_append_int 32 strbuf_append_char
    0x7fffffffffffffff strbuf_append_int 32 strbuf_append_char -1 strbuf_append_digits
    dup strbuf_str puts strbuf_free
    0
end
