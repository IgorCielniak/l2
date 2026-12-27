# format.sl: counts, lengths and places chosen so that what they are multiplied
# by, added to or taken from is over 64 bits and wraps to something small,
# always right before a page that cannot be read; run with --check-overflow
# too (nothing overflows).
import stdlib.sl
import strbuf.sl
import linux.sl
import format.sl

format Pair                     # 10 bytes, a fixed one with something to check
    field a u8
    field b i64
    field c u8 = 0
end

format Item
    field n u8
    field t text n
end

format Wrap
    field tag u8
    field m   u8
    field n   u64
    field k   i64
    match tag
        [0]  => field b0  u8 n
        [1]  => field b1  u16 n
        [2]  => field b2  u32 n
        [3]  => field b3  f64 n
        [4]  => field b4  Pair n
        [5]  => field b5  Item n
        [6]  => field b6  bytes n
        [7]  => field b7  text n
        [8]  => field b8  bytes ( n 4 * )
        [9]  => field b9  bytes ( n 8 - )
        [10] => field b10 bytes ( n m * )
        [11] => field b11 bytes ( n k * )
        [12] => field b12 bytes ( n k + )
        [13] => field b13 bytes ( n k - )
        [14] => field b14 bytes ( n 3 shl )
        [15] => field b15 bytes ( n m shl )
        [16] => field b16 bytes ( m n / )
        [17] => field b17 bytes ( n k / )
        [18] => field b18 bytes ( n k % )
        [19] => field b19 u32 ( n 2 * )
        [20] => field b20 Pair ( n 3 * )
        [21] => field b21 Item ( n 5 * 1 + )
        [22] => field b22 bytes rest within n
        [23] => field b23 Item within ( n 16 * )
        [24] => pad n field b24 u8
        [25] => pad ( n 4 * ) align 4096 field b25 u8
        [26] => field b26 bytes ( left n - )
        [27] => field b27 str32
        [_]  => field b28 u32 n align 4096 field b28e u32 n
    end
end

format Far
    field m u8
    field n u64
    field a bytes 1 at n
    field b Item at ( n 16 * )
    field c u32 m at ( n m + )
    field d Pair m at ( m n * )
end

# Fixed ones that end in short arrays.
format Tail
    field a u8
    field b u8 3
end
format Tails
    field a Tail
    field b Tail 2
    field c u16 1
end

global g_from
global g_to
global g_seen

#inside [* | f:FormatField] -> [* | in:flag]
word inside
    let f:FormatField in
        1 g_seen+!
        f.at@ as int g_from @ < f.at@ as int f.size@ + g_to @ > or f.size@ 0 < or if "outside: " write_buf f.name@ f.name_len@ puts end
        1
    end
end

global g_good
global g_bad

#tried [*, a:ptr, n:int, fields:ptr, parse:ptr, free:ptr | show:ptr] -> [*]
word tried
    let a n fields parse free show in
        a as int g_from! a as int n + g_to!
        a n &inside 0 fields call let ok in
            a n parse call let v in
                v 0 == ok == if "fields and parse differ" puts end
                v if
                    1 g_good+! 64 strbuf_new v show call strbuf_free v free call
                else
                    1 g_bad+! format_error 2drop
                    format_error_at let at in at 0 < at n > or if "an error at " write_buf at puti cr end end
                end
            end
        end
    end
end

const HOSTILE 263

#hostile [* | i:int] -> [* | n:int]
# Numbers near what wraps: 2^k, one less and one more, below 0, and 2^64
# shared by 2 to 17 (one element more is over it).
word hostile
    let i in
        i 192 < if 1 i 3 / shl i 3 % 1 - + ret end
        i 215 < if 192 i - ret end
        -1 i 215 - 3 / 2 + u/ i 215 - 3 % +
    end
end
wrapping

#put [*, a:ptr | n:int] -> [*]
word put let a n in n for i in a i + 1 i 3 % 0 == band u8! end end end

#wraps [* | page:ptr] -> [*]
# Every kind of size in Wrap, with those numbers and few bytes after them.
word wraps
    let page in
        29 for tag in
            HOSTILE for h in
                0 7 45 3 for let rest in
                    18 rest + let n in
                        page n - let a in
                            3 for j in
                                a n put
                                a tag u8!  a 1 + j 2 * 1 + u8!
                                a 2 + h hostile !
                                a 10 + h 7 * j + HOSTILE % hostile !
                                a n &Wrap.fields &Wrap.parse &Wrap.free &Wrap.show tried
                            end
                        end
                    end
                end end
            end
        end
    end
end

word fars
    let page in
        HOSTILE for h in
            4 for m in
                page 40 - let a in
                    a 40 put
                    a m u8!  a 1 + h hostile !
                    a 40 &Far.fields &Far.parse &Far.free &Far.show tried
                end
            end
        end
    end
end

#tails [* | page:ptr] -> [*]
# Fixed formats that end where the page does, whole and cut.
word tails
    let page in
        15 for n in
            page n - let a in
                a n put
                a as int g_from! page as int g_to!
                a n &inside 0 Tails.fields a n Tails.at 0 != != if "fields and at differ" puts end
                a n &inside 0 Tail.fields a n Tail.at 0 != != if "fields and at differ" puts end
            end
        end
    end
end

#said [*, tag:int, m:int, n:int | k:int] -> [*]
word said
    64 halloc let tag m n k a in
        a 40 put a tag u8! a 1 + m u8! a 2 + n ! a 10 + k !
        a 40 Wrap.parse let w in w if "read, " write_buf w Wrap.used puti cr w Wrap.free else format_error puts end end
        a hfree
    end
end

word main
    0 65536 4096 + 3 34 -1 0 mmap let map in
        map 65536 + 4096 0 syscall.mprotect drop
        map 65536 + let page in page wraps page fars page tails end
        map 65536 4096 + munmap drop
    end
    "read " write_buf g_good @ puti " refused " write_buf g_bad @ puti " fields " write_buf g_seen @ puti cr
    1 62 shl let big in
        2 0 big 0 said
        8 0 big 0 said
        8 0 5 0 said
        9 0 3 0 said
        10 4 big 0 said
        13 0 big big neg said
        16 9 0 0 said
        20 0 big 0 said
        24 0 -1 0 said
        25 0 big 0 said
    end
    0
end
