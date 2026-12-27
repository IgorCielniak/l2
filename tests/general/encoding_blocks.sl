import stdlib.sl
import gvars.sl
import arr.sl
import str.sl
import strbuf.sl
import encoding.sl

# The encoders and decoders, which work on blocks of 12 or 16 bytes, against
# plain ones that take one byte a turn: every length up to 70, wrong bytes at
# every place, and the text ends where the mapped memory does, so that a read
# past it is a crash.

const AREA 4096

global seed
global area
global bad

#rnd [* | n:int] -> [* | x:int]
word rnd
    seed @ 6364136223846793005 * 1442695040888963407 + dup seed!
    33 shr swap %
end
wrapping

#same [*, a:ptr, n:int, ok:int, b:ptr, m:int, ok2:int, name:ptr | len:int] -> [*]
# The two results are the same (both strings freed).
word same
    let a n ok b m ok2 name:str in
        a n b m streq ok ok2 == and a n + u8@ 0 == and not if
            bad @ 9 < if name write_buf " " write_buf n puti cr end
            bad 1 +!
        end
        a n str_free b m str_free
    end
end

#last [*, addr:ptr | n:int] -> [*, addr:ptr | n:int]
# The bytes at the area's end.
word last
    let a n in area @ AREA + n - a n memcpy drop n end
end

#random [* | n:int] -> [*, addr:ptr | n:int]
# n random bytes at the area's end, often 0xfb to 0xff (62 and 63 in base64).
word random
    let n in
        n upto area @ AREA + n - + 3 rnd if 256 else 5 end dup rnd swap 5 == if 251 + end u8! end
        area @ AREA + n - n
    end
end

#hex-put [*, sb:ptr | v:int] -> [* | sb:ptr]
word hex-put
    dup 9 > if 87 + else 48 + end strbuf_append_char
end

word slow-hex
    let a n in 8 strbuf_new n upto a + u8@ let b in b 4 shr hex-put b 15 band hex-put end end strbuf_detach end
end

word slow-unhex
    let a n in
        8 strbuf_new 0
        while dup 2 * 1 + n < do
            a over 2 * + dup u8@ hex_digit_value swap 1 + u8@ hex_digit_value
            2dup bor 0 < if 2drop drop strbuf_detach 0 ret end
            swap 16 * + rot swap strbuf_append_char swap 1 +
        end
        drop strbuf_detach n 2 % 0 ==
    end
end

global DIGITS

word slow-b64
    let a n url in
        8 strbuf_new 0
        with sb i in
            while i @ n < do
                0 3 upto i @ + dup n < if a + u8@ else drop 0 end swap 8 shl bor end
                let v in
                    4 upto let k in
                        i @ k + n > if
                            url not if sb @ '=' strbuf_append_char drop end
                        else
                            sb @ DIGITS @ url 64 * + v 18 k 6 * - shr 63 band + u8@ strbuf_append_char drop
                        end
                    end end
                end
                i 3 +!
            end
            sb @ strbuf_detach
        end
    end
end

word digit
    let c in
        c 0 == if -1 ret end
        64 upto let i in DIGITS @ i + u8@ c == DIGITS @ i + 64 + u8@ c == or if i ret end end end
        -1
    end
end

word slow-unb64
    let a n in
        8 strbuf_new 0 0 0 1
        with sb acc bits i ok in
            while i @ n < do
                a i @ + u8@
                dup '=' == if
                    drop
                    while i @ n < if a i @ + u8@ '=' == else 0 end do i 1 +! end
                    i @ n < if ok 0 ! end
                    break
                end
                digit dup 0 < if drop ok 0 ! break end
                acc @ 64 * + 65535 band acc swap !
                bits 6 +!
                bits @ 8 >= if
                    bits -8 +!
                    sb @ acc @ bits @ shr 255 band strbuf_append_char drop
                end
                i 1 +!
            end
            bits @ 6 >= if ok 0 ! end
            sb @ strbuf_detach ok @
        end
    end
end

word slow-url
    let a n in
        8 strbuf_new
        n upto a + u8@ let b in
            b is_alnum? "-._~" b index_of_byte 0 >= or if
                b strbuf_append_char
            else
                '%' strbuf_append_char
                b 16 / "0123456789ABCDEF" drop + u8@ strbuf_append_char
                b 16 % "0123456789ABCDEF" drop + u8@ strbuf_append_char
            end
        end end
        strbuf_detach
    end
end

word slow-unurl
    let a n in
        8 strbuf_new 0 1
        with sb i ok in
            while i @ n < do
                a i @ + u8@
                dup '%' == if
                    drop
                    i @ 2 + n >= if ok 0 ! break end
                    a i @ + 1 + u8@ hex_digit_value a i @ + 2 + u8@ hex_digit_value
                    2dup bor 0 < if 2drop ok 0 ! break end
                    swap 16 * + sb @ swap strbuf_append_char drop
                    i 3 +!
                else
                    sb @ swap strbuf_append_char drop
                    i 1 +!
                end
            end
            sb @ strbuf_detach ok @
        end
    end
end

#decoders [*, addr:ptr | n:int] -> [*]
word decoders
    let a n in
        a n from_hex a n slow-unhex "from_hex" same
        a n base64_decode a n slow-unb64 "base64_decode" same
        a n url_decode a n slow-unurl "url_decode" same
    end
end

#broken [*, addr:ptr | n:int] -> [*]
# The text decoded as it is, and with one byte another.
word broken
    last let a n in
        a n decoders
        n if
            3 for
                n rnd a + let p in
                    p u8@
                    p 4 rnd match [0] => 256 rnd [1] => '=' [2] => '/' [_] => 128 256 rnd bor end u8!
                    a n decoders
                    p swap u8!
                end
            end
        end
    end
end

#length [* | n:int] -> [*]
word length
    let n in
        n random let a m in
            a m to_hex 1 a m slow-hex 1 "to_hex" same
            a m base64_encode 1 a m 0 slow-b64 1 "base64_encode" same
            a m base64url_encode 1 a m 1 slow-b64 1 "base64url_encode" same
            a m url_encode 1 a m slow-url 1 "url_encode" same
        end
        n random to_hex 2dup broken 2dup to_upper! broken str_free
        n random base64_encode 2dup broken str_free
        n random base64url_encode 2dup broken 2dup 1 - 0 max broken str_free
        n random url_encode 2dup broken 2dup 1 - 0 max broken 2dup 2 - 0 max broken str_free
        n random decoders
    end
end

word main
    AREA 3 * alloc
    dup AREA munmap drop
    dup AREA 2 * + AREA munmap drop
    AREA + area!
    77 seed!
    "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-_" drop DIGITS!
    8 for 71 upto length end end
    # each byte in a text of 16 of one digit
    256 upto let b in
        40 upto area @ AREA + 40 - + 'A' u8! end
        area @ AREA + 27 - b u8!
        area @ AREA + 40 - 40 decoders
        area @ AREA + 39 - 39 decoders
    end end
    bad @ 0 == if "ok" puts end
    area @ AREA munmap drop
    0
end
