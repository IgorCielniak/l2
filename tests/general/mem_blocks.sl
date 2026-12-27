import stdlib.sl
import gvars.sl
import arr.sl
import float.sl

# The block memory words against plain byte loops: every length up to 70
# and some around the sizes where they change their way, at several
# alignments and overlaps.  The area is one page with nothing mapped before
# or after it, so that a read or a write past a block at its end or its
# start is a crash.

const AREA 4096

global seed
global area
global want       # what the area should hold
global bad

#rnd [* | n:int] -> [* | x:int]
word rnd
    seed @ 6364136223846793005 * 1442695040888963407 + dup seed!
    33 shr swap %
end
wrapping

#fail [*, n:int, name:ptr | len:int] -> [*]
word fail
    write_buf " " write_buf puti cr
    bad 1 +!
end

#mix [*] -> [*]
# New bytes in the area (few different ones), and the same in want.
word mix
    AREA 8 / upto let i in
        1 60 shl rnd 0x0101010101010101 band
        dup area @ i cells + swap ! want @ i cells + swap !
    end end
end

#check [*, n:int, name:ptr | len:int] -> [*]
# The area is what want says, to the byte.
word check
    let n a len in
        AREA 8 / upto let i in
            area @ i cells + @ want @ i cells + @ != if n a len fail ret end
        end end
    end
end

#copy [*, dst:int, src:int | n:int] -> [*]
# memmove, and memcpy when the two do not overlap, from one offset to another.
word copy
    let d s n in
        n 0 max upto let i in
            d s > if n 1 - i - else i end
            let j in want @ d + j + want @ s + j + u8@ u8! end
        end end
        area @ d + area @ s + n memmove
        n "memmove" check
        d s - abs n >= if
            mix
            n 0 max upto let i in want @ d + i + want @ s + i + u8@ u8! end end
            area @ d + area @ s + n memcpy n != swap area @ d + != or if n "memcpy's result" fail end
            n "memcpy" check
        end
    end
end

#copies [* | n:int] -> [*]
word copies
    let n in
        mix
        0 AREA n - n copy                     # from the end of the page to its start
        AREA n - 0 n copy                     # and back
        n AREA < if
            AREA n - 1 - rnd let at in
                at at 1 + n copy  at 1 + at n copy
                at 9 rnd - 0 max at n copy
                at at 9 rnd - 0 max n copy
            end
        end
        n 64 > n 40 + AREA < and if
            0 40 n copy 40 0 n copy
        end
    end
end

#fills [* | n:int] -> [*]
word fills
    let n in
        3 upto let k in
            k 0 == if 0 elif k 1 == if AREA n - else AREA n - 1 + rnd end
            let at in
                n upto want @ at + + 0x15 u8! end
                area @ at + n 0x715 memset_bytes
                n "memset_bytes" check
            end
        end end
    end
end

#sign [* | n:int] -> [* | s:int]
word sign dup 0 > swap 0 < - end

#compares [* | n:int] -> [*]
# Two blocks of n bytes, one at the end of the page: the same, then with
# one byte different.
word compares
    let n in
        n 0 > n 2 * AREA <= and not if ret end
        AREA 2 / n - 1 + rnd area @ + area @ AREA + n -
        let p q in
            q p n memmove
            p q n memcmp p q n memeq 1 != or if n "memcmp of the same" fail end
            4 upto let k in
                k 0 == if 0 elif k 1 == if n 1 - else n rnd end
                let i in
                    q i + u8@ let was in
                        q i + 200 u8!
                        # a later difference does not count
                        n 1 - i > if q n + 1 - 0 u8! end
                        p q n memcmp was 200 - != if n "memcmp" fail end
                        q p n memcmp 200 was - != if n "memcmp" fail end
                        p q n memeq if n "memeq" fail end
                        p q i memcmp p q i memeq 1 != or if n "memcmp before it" fail end
                        q p n memmove
                    end
                end
            end end
        end
    end
end

#find [*, a:ptr, n:int | byte:int] -> [* | index:int]
word find
    let a n b in
        n 0 max upto let i in a i + u8@ b == if i ret end end end
        -1
    end
end

#find-last [*, a:ptr, n:int | byte:int] -> [* | index:int]
word find-last
    let a n b in
        n 0 max upto let i in a n + 1 - i - u8@ b == if n 1 - i - ret end end end
        -1
    end
end

#searches [* | n:int] -> [*]
# A byte outside the string is there too, just before and after it.
word searches
    let n in
        6 upto let k in
            area @ AREA 1 memset_bytes
            k 0 == if 0
            elif k 1 == if AREA n -
            else AREA n - 1 + rnd end
            area @ + let a in
                a area @ > if a 1 - 7 u8! end
                a n + area @ AREA + < if a n + 7 u8! end
                k 1 > n 0 > and if a n rnd + 7 u8! a n rnd + 7 u8! end
                a n 7 index_of_byte a n 7 find != if n "index_of_byte" fail end
                a n 7 last_index_of_byte a n 7 find-last != if n "last_index_of_byte" fail end
                a n 1 index_of_byte a n 1 find != if n "index_of_byte" fail end
                a n 1 last_index_of_byte a n 1 find-last != if n "last_index_of_byte" fail end
                a n 263 index_of_byte -1 != a n 263 last_index_of_byte -1 != or if n "no byte" fail end
            end
        end end
        # strlen, the 0 the last byte there is
        n AREA < if
            area @ AREA 200 memset_bytes
            area @ AREA + 1 - 0 u8!
            area @ AREA + 1 - n - strlen n != if n "strlen" fail end
            # and with a 0 before the string
            n 1 + AREA < if
                area @ AREA + 2 - n - 0 u8!
                area @ AREA + 1 - n - strlen n != if n "strlen" fail end
            end
        end
    end
end

#all [* | n:int] -> [*]
word all dup copies dup fills dup compares searches end

#floats [* | x:float] -> [* | y:float]
# A double held over the words (they use xmm registers).
word floats
    1.5 f* let x in
        x 2.0 f+
        area @ 40 + area @ 100 memmove
        area @ 200 1 index_of_byte int>float f+
        area @ dup 90 + 90 memeq int>float x f+ f+
        area @ 500 7 memset_bytes
        x f+
    end
end

word main
    AREA alloc want!                      # (before: it would take a page let go)
    # three pages, and the first and the last let go
    AREA 3 * alloc
    dup AREA munmap drop
    dup AREA 2 * + AREA munmap drop
    AREA + area!
    12345 seed!
    71 upto all end
    [ 95 96 97 127 128 129 143 144 145 191 192 193 255 256 767 768 769 1023 1024 1025 1040 2048 ]
    dup foreach all end
    arr_free
    # a length below 0 is none
    mix 8 100 -5 copy
    area @ -3 1 memset_bytes -3 "memset_bytes" check
    area @ area @ 8 + -1 memcmp area @ area @ 8 + -1 memeq 1 != or if -1 "memcmp" fail end
    area @ -1 1 index_of_byte -1 != area @ -1 1 last_index_of_byte -1 != or if -1 "index_of_byte" fail end
    area @ AREA 1 memset_bytes
    2.0 floats 12.0 f== not if 0 "a double over them" fail end      # 3 + 2, 0, 1 + 3, 3
    bad @ 0 == if "ok" puts end
    area @ AREA munmap drop
    want @ AREA free
    0
end
