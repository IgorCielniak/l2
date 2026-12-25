import stdlib.sl
import gvars.sl
import arr.sl
import str.sl
import strbuf.sl
import encoding.sl

# The string words that work on blocks of bytes, or in assembly, against
# plain loops of one byte a turn, over many short random strings of few
# different bytes; the text ends where the mapped memory does, so that a
# read past it is a crash.

const AREA 4096

global seed
global area
global bad
global LETTERS    # 15 bytes: letters and the bytes around them
global ESCAPED    # 11 bytes: some a string literal escapes

#rnd [* | n:int] -> [* | x:int]
word rnd
    seed @ 6364136223846793005 * 1442695040888963407 + dup seed!
    33 shr swap %
end
wrapping

#fail [*, n:int, name:ptr | len:int] -> [*]
word fail
    bad @ 20 < if write_buf " " write_buf puti cr else 2drop drop end
    bad 1 +!
end

#text [*, n:int, from:ptr | from_len:int] -> [* | addr:ptr]
# n random bytes of those in from, up to the end of the area.
word text
    let n f fl in
        area @ AREA + n - let a in
            n upto a + f fl rnd + c@ c! end
            a
        end
    end
end

# ---- Searching ----

#find [*, s:ptr, n:int, sub:ptr, m:int | start:int] -> [* | index:int]
word find
    let s n p m start in
        start 0 < start n > or if -1 ret end
        start
        while dup m + n <= do
            0
            while dup m < if s 2 pick + over + c@ p 2 pick + c@ == else 0 end do 1 + end
            m >= if ret end
            1 +
        end
        drop -1
    end
end

#find-last [*, s:ptr, n:int, sub:ptr | m:int] -> [* | index:int]
word find-last
    let s n p m in
        -1 0
        begin
            let last at in
                s n p m at find dup 0 < if drop last break end
                dup 1 +
            end
        again
    end
end

#searches [*, n:int | m:int] -> [*]
word searches
    let n m in
        area @ m upto let j in area @ j + "ab" drop 2 rnd + c@ c! end end drop
        n "aab" text let s in
            # (now and then the pattern is in the text)
            n m >= 3 rnd 0 == and if s n m - 1 + rnd + area @ m memmove end
            n 2 + rnd 1 - let start in
                s n area @ m start index_of_from s n area @ m start find != if n "index_of_from" fail end
            end
            s n area @ m last_index_of s n area @ m find-last != if n "last_index_of" fail end
            0 n upto s + c@ 'a' == + end
            s n 'a' count_byte != if n "count_byte" fail end
            s n 353 count_byte s n -1 count_byte bor if n "count_byte of no byte" fail end
        end
    end
end

# ---- Letters ----

#letters [* | n:int] -> [*]
word letters
    let n in
        n LETTERS @ 15 text let s in
            s n str_copy let t tn in
                t tn to_upper! 2drop
                n upto let i in t i + c@ s i + c@ char_upper != if n "to_upper!" fail end end end
                # and compare: the same but for the case, then one byte off
                s n t tn strcasecmp s n t tn streq_ci 1 != or if n "strcasecmp" fail end
                n if
                    n rnd let i in
                        t i + dup c@ 1 bxor c!
                        s i + c@ char_lower t i + c@ char_lower -
                        s n t tn strcasecmp != if n "strcasecmp" fail end
                    end
                    s n t tn 1 - strcasecmp t tn 1 - s n strcasecmp neg != if n "strcasecmp" fail end
                end
                s t n memmove
                t tn to_lower! 2drop
                n upto let i in t i + c@ s i + c@ char_lower != if n "to_lower!" fail end end end
                t tn str_free
            end
        end
    end
end

# ---- Escapes and fields ----

#fields [* | n:int] -> [*]
word fields
    let n in
        # one byte to escape, before or after the length
        n if
            n "ab " text let s in
                n rnd n rnd let at k in
                    s at + 5 c!
                    s k _plain_len at k min != if k "_plain_len" fail end
                end
            end
        end
        n ESCAPED @ 11 text let s in
            s n str_escape let e en in
                # no byte of it is one a literal cannot hold
                en upto e + c@ dup 32 < swap 127 == or if n "str_escape" fail end end
                e en str_unescape let u un ok in
                    u un s n streq ok and not if n "str_unescape" fail end
                    u un str_free
                end
                e en str_free
            end
            # the run a string takes as it is
            0 while dup n < if s over + c@ dup 32 >= over 34 != and swap 92 != and else 0 end do 1 + end
            dup s n _plain_len != if n "_plain_len" fail end
            n 1 + rnd let k in k min s k _plain_len != if k "_plain_len" fail end end
            # the fields: no white space in one, and all of the rest
            s n split_ws let l in
                0 l strlist_len upto l swap strlist_get
                    let f fn in
                        fn 0 == if n "split_ws" fail end
                        fn upto f + c@ is_space? if n "split_ws" fail end end
                        fn +
                    end
                end
                0 n upto s + c@ is_space? 0 == + end
                != if n "split_ws" fail end
                l strlist_free
            end
        end
    end
end

# ---- Numbers ----

#put-digits [*, buf:ptr, n, base:int | width:int] -> [* | end:ptr]
word put-digits
    let buf n base width in
        1 n while dup base u>= do base u/ swap 1 + swap end drop
        width 64 min max
        let count in
            n
            count for
                dup base u% dup 10 < if 48 + else 87 + end buf r@ 1 - + swap c!
                base u/
            end
            drop
            buf count +
        end
    end
end

#number [* | x] -> [*]
word number
    let x in
        area @ 1000 + let b in
            35 upto 2 + let base in
                80 rnd 10 - let w in
                    b 80 1 memset_bytes b 100 + 80 1 memset_bytes
                    b x base w uint>buf b -
                    b 100 + x base w put-digits b 100 + -
                    != b b 100 + 80 memeq not or if base "uint>buf" fail end
                end
                b x base 0 uint>buf b - b swap base parse_base
                not swap x != or if base "parse_base" fail end
            end end
            # in decimal
            b 100 + 45 c!
            x 0 < if b 101 + x neg 10 0 put-digits else b 100 + x 10 0 put-digits end b 100 + - let k in
                x int>str b 100 + k streq not if k "int>str" fail end
                16 strbuf_new "x" strbuf_append x strbuf_append_int "y" strbuf_append
                dup strbuf_str let s sn in
                    sn k 2 + != s 1 + b 100 + k memeq not or s k 1 + + c@ 'y' != or if k "strbuf_append_int" fail end
                end
                strbuf_free
                b 100 + k parse_int not swap x != or if k "parse_int" fail end
            end
        end
    end
end
wrapping

#numbers [*] -> [*]
word numbers
    0 number -1 number 1 63 shl number 1 63 shl 1 - number
    100 upto number end
    1
    19 for dup number dup 1 - number dup neg number 10 * end
    number
    1 64 for dup number dup neg 1 + number 2 * end drop
    # not numbers, or too large
    "18446744073709551616" 10 parse_base bor if 0 "parse_base past 64 bits" fail end
    "18446744073709551615" 10 parse_base not swap -1 != or if 0 "parse_base" fail end
    "99999999999999999999" 10 parse_base bor if 0 "parse_base past 64 bits" fail end
    "10000000000000000" 16 parse_base bor if 0 "parse_base past 64 bits" fail end
    "12a" 10 parse_base bor "" 10 parse_base bor bor "1 " 10 parse_base bor bor if 0 "parse_base" fail end
    "/" 36 parse_base bor ":" 36 parse_base bor bor "@" 36 parse_base bor bor "[" 36 parse_base bor bor
    "`" 36 parse_base bor bor "{" 36 parse_base bor bor "é" 36 parse_base bor bor if 0 "parse_base" fail end
    "z" 36 parse_base not swap 35 != or "Z" 36 parse_base not swap 35 != or or if 0 "parse_base" fail end
    "1" 1 parse_base bor "1" 37 parse_base bor bor "0" -1 parse_base bor bor if 0 "parse_base's base" fail end
end
wrapping

# ---- UTF-8 ----

#decode [*, s:ptr | n:int] -> [*, cp:int | size:int]
# utf8_decode written the plain way.
word decode
    let s n in
        n 0 == if -1 0 ret end
        s c@ dup 128 < if 1 ret end
        dup 224 band 192 == if
            31 band 2 128
        elif dup 240 band 224 == if
            15 band 3 2048
        elif dup 248 band 240 == if
            7 band 4 65536
        else
            drop 65533 1 ret
        end
        let cp size least in
            size n > if 65533 1 ret end
            cp
            size 1 - upto
                1 + s + c@
                dup 192 band 128 != if 2drop 65533 1 ret end
                63 band swap 6 shl bor
            end
            dup least < over 1114111 > or over 55296 >= 2 pick 57343 <= and or if drop 65533 1 ret end
            size
        end
    end
end

#same-decode [*, s:ptr | n:int] -> [*]
word same-decode
    let s n in
        s n utf8_decode s n decode
        rot != -rot != or if n "utf8_decode" fail end
    end
end

#utf8 [*] -> [*]
word utf8
    area @ AREA + 4 - let s in
        # every start byte, and the bytes after it around the limits
        256 upto let b0 in
            [ 0 0x7f 0x80 0x8f 0x90 0x9f 0xa0 0xbf 0xc0 0xff ] let l in
                l foreach let b1 in
                    s b0 c! s 1 + b1 c!
                    s 2 + 0x80 c! s 3 + 0xbf c!
                    5 upto s swap same-decode end
                    s 2 + 0xc0 c! s 4 same-decode
                    s 2 + 0xbf c! s 3 + 0x7f c! s 4 same-decode
                end end
                l arr_free
            end
        end end
    end
    40 upto let n in
        n "abcé€" text let s in
            0 0 while dup n < do s over + n 2 pick - utf8_decode nip + swap 1 + swap end drop
            s n utf8_count != if n "utf8_count" fail end
        end
        n 8 + "az09" text let s in
            s n 8 + utf8_valid? 1 != if n "utf8_valid?" fail end
            s n 8 + rnd + 0x80 c!
            s n 8 + utf8_valid? 0 != if n "utf8_valid?" fail end
        end
    end end
end

word main
    AREA 3 * alloc
    dup AREA munmap drop
    dup AREA 2 * + AREA munmap drop
    AREA + area!
    4321 seed!
    "@AZ[`az{\\x00\\x7f\\x80\\xc1\\xe1 M" str_unescape 2drop LETTERS!
    "a\"\\\\\n\\x01\\x1f\\x7f\\x80 b\t" str_unescape 2drop ESCAPED!
    100 upto let n in
        6 upto let m in 3 for n m searches end end end
        n 7 9 rnd + searches n 14 20 rnd + searches
        n letters n fields n fields
    end end
    numbers
    utf8
    # padding
    "ab" 40 '.' pad_left 2dup puts str_free
    "ab" 5 '.' pad_right 2dup puts str_free
    "abc" 2 '.' pad_left 2dup puts str_free
    # the digits of uint>str stay while int>str makes others
    12345 uint>str -678 int>str puts puts
    bad @ 0 == if "ok" puts end
    area @ AREA munmap drop
    LETTERS @ hfree ESCAPED @ hfree
    0
end
