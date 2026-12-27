# compress - DEFLATE: raw, zlib and gzip, both ways
#
#   data len gunzip            # addr len ok: the bytes of a .gz file
#   if ... str_free else 2drop end
#   data len gzip              # addr len: a .gz file's bytes (str_free)
#
# deflate, zlib_compress and gzip compress (as a new string), about as small
# as gzip does; the same data gives the same bytes every time.
#
# inflate decodes raw DEFLATE data (RFC 1951), zlib_decompress the zlib
# format around it (RFC 1950, its Adler-32 checked), gunzip gzip's (RFC
# 1952: members one after another, each one's CRC-32 and size checked).
# Each gives a new string (free it with str_free) and 1, or 0 0 0 for data
# that is cut short, malformed or fails its check.

import stdlib.sl
import hma.sl
import strbuf.sl
import hash.sl
import arr.sl
import math.sl

# The decoder's state (cells): [0] the input, [8] its length, [16] the
# next byte, [24] bits read but not used, [32] how many, [40] the output
# (a strbuf), [48] nonzero after an error; then the literal/length code
# (counts at 64, symbols at 192), the distance code (counts at 2496,
# symbols at 2624), code lengths (2864) and offsets (5424).  Then two
# tables of 1024 numbers of 16 bits, the literal/length code's (5560) and the
# distance code's (7608): for the next 10 bits the symbol they start with
# times 16, plus its length, or 0 when it is longer (or none).

const __INF_SIZE 9656
const __INF_LTAB 5560
const __INF_DTAB 7608
const __INF_LCOUNT 64
const __INF_LSYM 192
const __INF_DCOUNT 2496
const __INF_DSYM 2624
const __INF_LENS 2864
const __INF_OFFS 5424

#__inf_more [* | s:ptr] -> [*]
# The input's next byte put above the bits waiting.
inline word __inf_more
    let s in
        s @ s 16 + @ + u8@ s 32 + @ shl s 24 + @ bor s 24 + swap !
        s 16 + 1 +!
        s 32 + 8 +!
    end
end

#__inf_bits [*, s:ptr | n:int] -> [* | value:int]
# The next n bits (n <= 32), the first one lowest; 0 and the error set
# when the input runs out.
word __inf_bits
    let s n in
        while s 32 + @ n < do
            s 16 + @ s 8 + @ >= if s 48 + 1 ! 0 ret end
            s __inf_more
        end
        s 32 + n neg +!
        s 24 + @ dup n shr s 24 + swap !
        1 n shl 1 - band
    end
end

#__inf_build [*, s:ptr, counts:ptr, syms:ptr, lens:ptr | n:int] -> [* | left:int]
# Builds a canonical Huffman code from n code lengths: 0 for a complete
# code, more than 0 for an incomplete one, less for an over-subscribed one.
word __inf_build
    let s counts syms lens n in
        counts 128 memzero
        n upto lens swap cells + @ cells counts + 1 +! end
        counts @ n == if 0 ret end
        1
        1 16 range
            swap 1 shl swap cells counts + @ -
            ?ret
        end
        s __INF_OFFS +
        let left offs in
            offs 8 + 0 !
            1 15 range
                dup cells offs + @ over cells counts + @ +
                swap 1 + cells offs + swap !
            end
            n upto
                dup cells lens + @
                dup if
                    cells offs +
                    dup @ swap 1 +!
                    cells syms + swap !
                else 2drop end
            end
            left
        end
    end
end

#__inf_turned [*, x:int | n:int] -> [* | y:int]
# The low n bits of x in the opposite order.
word __inf_turned
    0 let x n y in
        while n 0 > do
            y 2 * x 1 band bor y!
            x 1 shr x!
            n 1 - n!
        end
        y
    end
end

#__inf_table [*, counts:ptr, syms:ptr | table:ptr] -> [*]
# Fills the table of 1024 for a code: by the next ten bits of the input
# symbol * 16 + length, 0 for a code longer than ten bits.
word __inf_table
    dup 2048 memzero
    0 1 0 0 0 let counts syms table code len count at step in
        while len 10 <= do
            code 2 * code!
            counts len 8 * + @ count!
            while count 0 > do
                # the code's bits turned round, as the input has the first
                # one lowest; whatever follows them
                code len __inf_turned at!
                1 len shl step!
                while at 1024 < do
                    table at 2 * + syms @ 16 * len + u16!
                    at step + at!
                end
                syms 8 + syms!
                code 1 + code!
                count 1 - count!
            end
            len 1 + len!
        end
    end
end

#__inf_long [*, counts:ptr, bits:int | n:int] -> [*, symbol:int | len:int]
# The symbol whose code the bits start with (n of them are there), and the
# code's length: length by length, as the codes of one are numbers in a row,
# their symbols after the counts.  -1 and 0 when there is none.
word __inf_long
    0 0 0 1 0 let counts bits n code first index len count in
        while len n <= len 15 <= and do
            code bits 1 band bor code!
            bits 1 shr bits!
            counts len 8 * + @ count!
            code first - count < if
                counts 128 + index code + first - 8 * + @ len ret
            end
            index count + index!
            first count + 2 * first!
            code 2 * code!
            len 1 + len!
        end
        -1 0
    end
end

#__inf_decode [*, s:ptr | counts:ptr] -> [* | symbol:int]
# The next symbol of a code; -1 for a code that is not in it (or input that
# ran out).
word __inf_decode
    let s counts in
        while s 32 + @ 15 < if s 16 + @ s 8 + @ < else 0 end do
            s __inf_more
        end
        counts s 24 + @ s 32 + @ __inf_long
        s 32 + over neg +!
        s 24 + dup @ rot shr !
    end
end

#__inf_run [* | s:ptr] -> [* | r:int]
# Decodes a block's symbols with the codes in s: 1 at its end, 0 for an error,
# 2 when the output needs more room (at least 300 bytes).
# (bits holds the n bits read, the first one lowest, and maybe some of the
# input after them, which are read again; p and end_ are the input's place
# and end, out the output's, limit the last one a symbol may start at.)
word __inf_run
    dup 24 + @ over 32 + @
    2 pick @ 3 pick 16 + @ +
    3 pick @ 4 pick 8 + @ +
    4 pick 40 + @ dup @ over 8 + @ + swap dup @ swap 16 + @ + 300 -
    0 0 0 0 0
    let s bits n p end_ out limit sym k len from r in
        begin
            out limit > if 2 r! break end
            n 48 < if
                # (a symbol with its distance takes 48 bits)
                p 8 + end_ <= if
                    p @ n shl bits bor bits!
                    63 n - 3 shr k!
                    p k + p!
                    n k 8 * + n!
                else
                    while n 48 < p end_ < and do
                        p u8@ n shl bits bor bits!
                        p 1 + p!
                        n 8 + n!
                    end
                end
            end
            # a literal or a length
            s 5560 + bits 1023 band 2 * + u16@ sym!
            sym 15 band k!
            sym 4 shr sym!
            k 0 == if
                s 64 + bits n __inf_long k! sym!
                k 0 == if break end
            end
            n k - n!
            n 0 < if break end
            bits k shr bits!
            sym 256 < if
                out sym u8!
                out 1 + out!
                continue
            end
            sym 256 == if 1 r! break end
            sym 257 - sym!
            sym 28 > if break end
            sym 8 < if
                sym 3 + len!
            elif sym 28 == if
                258 len!
            else
                sym 4 - 2 shr k!
                sym 3 band 4 + k shl 3 + bits 1 k shl 1 - band + len!
                n k - n!
                bits k shr bits!
            end
            # its distance
            s 7608 + bits 1023 band 2 * + u16@ sym!
            sym 15 band k!
            sym 4 shr sym!
            k 0 == if
                s 2496 + bits n 0 max __inf_long k! sym!
                k 0 == if break end
            end
            n k - n!
            bits k shr bits!
            sym 29 > if break end
            sym 4 < if
                sym 1 + sym!
            else
                sym 2 - 1 shr k!
                sym 1 band 2 + k shl 1 + bits 1 k shl 1 - band + sym!
                n k - n!
                bits k shr bits!
            end
            out sym - from!
            n 0 < from s 40 + @ @ < or if break end
            len out + len!
            sym 8 >= if
                # 8 bytes at a time (up to 7 too many: there is room)
                begin
                    out from @ !
                    from 8 + from!
                    out 8 + out!
                    out len >= if break end
                again
                len out!
            else
                begin
                    out from u8@ u8!
                    from 1 + from!
                    out 1 + out!
                    out len >= if break end
                again
            end
        again
        # the whole bytes not used go back
        n 0 max n!
        s 16 + p n 3 shr - s @ - !
        n 7 band n!
        s 32 + n !
        s 24 + bits 1 n shl 1 - band !
        s 40 + @ dup 8 + swap @ out swap - !
        r
    end
end
wrapping

#__inf_codes [* | s:ptr] -> [* | ok:flag]
# Decodes a block's symbols up to its end, with the codes built in s.
word __inf_codes
    let s in
        s __INF_LCOUNT + s __INF_LSYM + s __INF_LTAB + __inf_table
        s __INF_DCOUNT + s __INF_DSYM + s __INF_DTAB + __inf_table
        begin
            s __inf_run
            dup 2 != if ret end
            drop
            s 40 + @ 600 strbuf_reserve drop
        again
    end
end

#__inf_fixed [* | s:ptr] -> [* | ok:flag]
# A block with the fixed codes.
word __inf_fixed
    let s in
        s __INF_LENS +
        let lens in
            288 upto
                dup 144 < if 8
                elif dup 256 < if 9
                elif dup 280 < if 7
                else 8 end
                swap cells lens + swap !
            end
            s s __INF_LCOUNT + s __INF_LSYM + lens 288 __inf_build drop
            30 upto cells lens + 5 ! end
            s s __INF_DCOUNT + s __INF_DSYM + lens 30 __inf_build drop
        end
        s __inf_codes
    end
end

#__inf_order [* | i:int] -> [* | n:int]
# Which code length the i-th code-length code gives: 16 17 18 0 8 7 9 6
# 10 5 11 4 12 3 13 2 14 1 15.
word __inf_order
    dup 3 < if 16 + ret end
    dup 3 == if drop 0 ret end
    4 - dup 1 band if 1 - 1 shr 7 swap - else 1 shr 8 + end
end

#__inf_check [*, left:int, counts:ptr | n:int] -> [* | ok:flag]
# Whether a code built for a block may be used: a complete one, or an
# incomplete one of a single code.
word __inf_check
    let left counts n in
        left 0 == if 1 ret end
        left 0 < if 0 ret end
        counts @ counts 8 + @ + n ==
    end
end

#__inf_dynamic [* | s:ptr] -> [* | ok:flag]
# A block with codes of its own.
word __inf_dynamic
    let s in
        s 5 __inf_bits 257 + s 5 __inf_bits 1 + s 4 __inf_bits 4 +
        s __INF_LENS +
        let nlen ndist ncode lens in
            nlen 286 > ndist 30 > or if 0 ret end
            19 upto
                dup ncode < if s 3 __inf_bits else 0 end
                swap __inf_order cells lens + swap !
            end
            s s __INF_LCOUNT + s __INF_LSYM + lens 19 __inf_build if 0 ret end
            0
            with index in
                while index @ nlen ndist + < do
                    s 48 + @ if 0 ret end
                    s s __INF_LCOUNT + __inf_decode
                    dup 0 < if drop 0 ret end
                    dup 16 < if
                        index @ cells lens + swap ! index 1 +!
                    else
                        dup 16 == if
                            drop index @ 0 == if 0 ret end
                            index @ 1 - cells lens + @ s 2 __inf_bits 3 +
                        elif 17 == if
                            0 s 3 __inf_bits 3 +
                        else
                            0 s 7 __inf_bits 11 +
                        end
                        let len rep in
                            index @ rep + nlen ndist + > if 0 ret end
                            rep upto drop lens index @ cells + len ! index 1 +! end
                        end
                    end
                end
            end
            lens 256 cells + @ 0 == if 0 ret end
            s s __INF_LCOUNT + s __INF_LSYM + lens nlen __inf_build
            s __INF_LCOUNT + nlen __inf_check not if 0 ret end
            s s __INF_DCOUNT + s __INF_DSYM + lens nlen cells + ndist __inf_build
            s __INF_DCOUNT + ndist __inf_check not if 0 ret end
            s __inf_codes
        end
    end
end

#__inf_stored [* | s:ptr] -> [* | ok:flag]
# A block stored as it is.
word __inf_stored
    let s in
        s 24 + 0 ! s 32 + 0 !
        s 16 + @ 4 + s 8 + @ > if 0 ret end
        s @ s 16 + @ +
        let p in
            p u16@ p 2 + u16@ 65535 bxor != if 0 ret end
            p u16@
            let n in
                s 16 + @ 4 + n + s 8 + @ > if 0 ret end
                s 40 + @ p 4 + n strbuf_append drop
                s 16 + n 4 + +!
            end
            1
        end
    end
end

#__inflate [*, addr:ptr | len:int] -> [*, out_addr:ptr, out_len:int, used:int | ok:flag]
# Raw DEFLATE data decoded: the output (a new string; 0 0 when not ok)
# and how many input bytes it took (the last one whole).
word __inflate
    let a n in
        __INF_SIZE halloc dup __INF_SIZE memzero
        let s in
            s a ! s 8 + n !
            n 3 * 64 + strbuf_new s 40 + swap !
            begin
                s 1 __inf_bits s 2 __inf_bits
                let last type in
                    type 0 == if s __inf_stored
                    elif type 1 == if s __inf_fixed
                    elif type 2 == if s __inf_dynamic
                    else 0 end
                    s 48 + @ not and
                    not if
                        s 40 + @ strbuf_free s hfree 0 0 0 0 ret
                    end
                    last if break end
                end
            again
            s 40 + @ strbuf_detach s 16 + @ 1
            s hfree
        end
    end
end

#inflate [*, addr:ptr | len:int] -> [*, own addr:ptr, len:int | ok:flag]
# Raw DEFLATE data decoded, as a new string (free it with str_free); 0 0 0
# for data that is cut short or malformed.
word inflate
    __inflate nip
end

#zlib_decompress [*, addr:ptr | len:int] -> [*, own addr:ptr, len:int | ok:flag]
# zlib data (a two-byte header, DEFLATE data, the Adler-32 of the output)
# decoded, as inflate; data with a preset dictionary is refused.
word zlib_decompress
    let a n in
        n 6 < if 0 0 0 ret end
        a u8@ a 1 + u8@
        let cmf flg in
            cmf 15 band 8 != cmf 4 shr 7 > or
            cmf 8 shl flg + 31 % 0 != or flg 32 band or if 0 0 0 ret end
        end
        a 2 + n 2 - __inflate not if 2drop drop 0 0 0 ret end
        let oa on used in
            used 2 + 4 + n > if oa on str_free 0 0 0 ret end
            a used 2 + + be32@ oa on adler32 != if oa on str_free 0 0 0 ret end
            oa on 1
        end
    end
end

#__gz_member [*, sb:ptr, addr:ptr | len:int] -> [* | used:int]
# Decodes one gzip member onto sb: the bytes it took, or 0 when it is not
# a whole member or fails its checks.
word __gz_member
    let sb a n in
        n 18 < if 0 ret end
        a u8@ 31 != a 1 + u8@ 139 != or a 2 + u8@ 8 != or if 0 ret end
        a 3 + u8@ 10
        with flg i in
            flg @ 4 band if
                i @ 2 + n > if 0 ret end
                a i @ + u16@ 2 + i swap +!
            end
            flg @ 8 band if
                i @ n > if 0 ret end
                a i @ + n i @ - 0 index_of_byte dup 0 < if drop 0 ret end 1 + i swap +!
            end
            flg @ 16 band if
                i @ n > if 0 ret end
                a i @ + n i @ - 0 index_of_byte dup 0 < if drop 0 ret end 1 + i swap +!
            end
            flg @ 2 band if i 2 +! end
            i @ n > if 0 ret end
            a i @ + n i @ - __inflate not if 2drop drop 0 ret end
            let oa on used in
                i used +!
                i @ 8 + n > if oa on str_free 0 ret end
                a i @ + u32@ oa on crc32 !=
                a i @ + 4 + u32@ on 4294967295 band != or if oa on str_free 0 ret end
                sb oa on strbuf_append drop
                oa on str_free
                i @ 8 +
            end
        end
    end
end

#gunzip [*, addr:ptr | len:int] -> [*, own addr:ptr, len:int | ok:flag]
# gzip data (one member or more, one after another) decoded, as inflate.
word gunzip
    let a n in
        n 2 * 64 + strbuf_new 0
        with sb i in
            begin
                sb @ a i @ + n i @ - __gz_member
                dup 0 == if drop sb @ strbuf_free 0 0 0 ret end
                i swap +!
                i @ n >= if break end
            again
            sb @ strbuf_detach 1
        end
    end
end

# ---------------------------------------------------------------------------
#  Compression
# ---------------------------------------------------------------------------

# The encoder's state (cells): the output, the bits that are not a whole
# byte yet and how many, the block's symbols (__DEF_BLOCK cells at most: a
# byte, or a match as its length shifted by 16 and its distance), how many,
# and arrays of cells: how often each literal/length (286), distance (30)
# and code length symbol (19) comes, then their code lengths and codes.
const __DEF_SB 0
const __DEF_BITS 8
const __DEF_NBITS 16
const __DEF_SYMS 24
const __DEF_N 32
const __DEF_LFREQ 64            # (three of 288 cells: how often, the length, the code)
const __DEF_DFREQ 6976          # (three of 32)
const __DEF_CFREQ 7744          # (three of 32)
const __DEF_SORT 8512           # 288 cells: the symbols by how often they come
const __DEF_KEYS 10816          # 288 cells
const __DEF_NUMS 13120          # 40 cells: how many codes of each length
const __DEF_LENS 13440          # 320 cells: both codes' lengths, one after the other
const __DEF_RUNS 16000          # 320 cells: ... as code length symbols
const __DEF_SIZE 18560
const __DEF_BLOCK 32768

#__def_bits [*, s:ptr, x:int | n:int] -> [*]
# Writes the n (0 to 32) low bits of x, the lowest first.
word __def_bits
    let s x n in
        s __DEF_BITS + @ x s __DEF_NBITS + @ shl bor s __DEF_NBITS + @ n +
        let b k in
            s @
            let sb in
                while k 8 >= do sb b 255 band strbuf_append_char sb! b 8 shr b! k 8 - k! end
                s sb !
            end
            s __DEF_BITS + b ! s __DEF_NBITS + k !
        end
    end
end

#__def_align [* | s:ptr] -> [*]
# Zero bits up to a whole byte.
word __def_align
    let s in s 0 8 s __DEF_NBITS + @ - 7 band __def_bits end
end

#__def_depths [*, keys:ptr | n:int] -> [*]
# The n counts (cells, in rising order) become the depths of their leaves
# in the tree with the shortest text (Moffat and Katajainen, in place).
word __def_depths
    let a n in
        n 0 == if ret end
        n 1 == if a 1 ! ret end
        a a @ a 8 + @ + !
        0 2
        let root leaf in
            n 2 - for i in
                i 1 +
                let next in
                    0
                    2 for j in
                        leaf n >= if 1
                        elif root next < if a root 8 * + @ a leaf 8 * + @ <
                        else 0 end
                        if a root 8 * + @ + a root 8 * + next ! root 1 + root!
                        else a leaf 8 * + @ + leaf 1 + leaf! end
                    end
                    a next 8 * + swap !
                end
            end
        end
        a n 2 - 8 * + 0 !
        n 2 - for i in
            a n 3 - i - 8 * +
            let p in p a p @ 8 * + @ 1 + ! end
        end
        1 0 0 n 2 - n 1 -
        let avail used depth root next in
            while avail 0 > do
                while root 0 >= if a root 8 * + @ depth == else 0 end do used 1 + used! root 1 - root! end
                while avail used > do a next 8 * + depth ! next 1 - next! avail 1 - avail! end
                used 2 * avail! depth 1 + depth! 0 used!
            end
        end
    end
end

#__def_shorten [*, nums:ptr, n:int | limit:int] -> [*]
# How many codes there are of each length (nums, from 1 to 32), of n in
# all, made to have none longer than the limit.
word __def_shorten
    let num n limit in
        n 1 <= if ret end
        32 limit - for i in num limit 8 * + num limit 1 + i + 8 * + @ +! num limit 1 + i + 8 * + 0 ! end
        0 limit for i in num i 1 + 8 * + @ limit 1 - i - shl + end
        let total in
            while total 1 limit shl > do
                num limit 8 * + -1 +!
                limit 1 - for i in
                    num limit 1 - i - 8 * +
                    let p in p @ if p -1 +! p 8 + 2 +! break end end
                end
                total 1 - total!
            end
        end
    end
end

#__def_turn [*, x:int | n:int] -> [* | y:int]
# The n low bits of x in the other order (a code is written from its top).
word __def_turn
    let x n in 0 n for 2 * x 1 band bor x 1 shr x! end end
end

#__def_code [*, s:ptr, freq:ptr, stride:int, n:int | limit:int] -> [*]
# The code for n symbols from how often they come: lengths (0 for one that
# does not) after the counts, the codes after them, stride cells each.
word __def_code
    let s f st n limit in
        s __DEF_SORT + s __DEF_KEYS + s __DEF_NUMS + f st 8 * + 0
        let sorted keys num lens m in
            num 320 memzero
            lens st 16 * memzero
            # (sorted by count: the counts above, the symbols below, 9 bits)
            n for i in f i 8 * + @ if sorted m 8 * + f i 8 * + @ 512 * i + ! m 1 + m! end end
            sorted m sort
            m for i in
                keys i 8 * + sorted i 8 * + @ 512 / !
                sorted i 8 * + sorted i 8 * + @ 511 band !
            end
            keys m __def_depths
            m for i in num keys i 8 * + @ 32 min 8 * + 1 +! end
            num m limit __def_shorten
            # (the most frequent symbols take the shortest)
            limit for i in
                num i 1 + 8 * + @ for
                    m 1 - m!
                    lens sorted m 8 * + @ 8 * + i 1 + !
                end
            end
            # (the codes: in the symbols' order for each length)
            keys 0 !
            0 limit 1 - for i in num i 1 + 8 * + @ + 2 * dup keys i 1 + 8 * + swap ! end drop
            n for i in
                lens i 8 * + @
                let l in
                    l if
                        keys l 1 - 8 * +
                        let p in lens st i + 8 * + p @ l __def_turn ! p 1 +! end
                    end
                end
            end
        end
    end
end

#__def_length [* | l:int] -> [*, symbol:int, extra:int | bits:int]
# A match's length (3 to 258) as its symbol and the bits after it.
word __def_length
    3 -
    let l in
        l 255 == if 285 0 0 ret end
        l 8 < if 257 l + 0 0 ret end
        l ilog2 2 -
        let k in 265 k 1 - 4 * + l k shr 3 band + l 1 k shl 1 - band k end
    end
end

#__def_distance [* | d:int] -> [*, symbol:int, extra:int | bits:int]
# A match's distance (1 to 32768), the same.
word __def_distance
    1 -
    let d in
        d 4 < if d 0 0 ret end
        d ilog2 1 -
        let k in k 1 + 2 * d k shr 1 band + d 1 k shl 1 - band k end
    end
end

#__def_symbols [*, s:ptr, llens:ptr | dlens:ptr] -> [*]
# The block's symbols and its end written; the codes stand after the
# lengths (288 and 32 cells on).
word __def_symbols
    let s ll dl in
        s __DEF_SYMS + @
        let p in
            s __DEF_N + @ for i in
                p i 8 * + @
                let x in
                    x 65536 < if s ll x 288 + 8 * + @ ll x 8 * + @ __def_bits
                    else
                        x 16 shr __def_length
                        let c e k in s ll c 288 + 8 * + @ ll c 8 * + @ __def_bits s e k __def_bits end
                        x 65535 band 1 + __def_distance
                        let c e k in s dl c 32 + 8 * + @ dl c 8 * + @ __def_bits s e k __def_bits end
                    end
                end
            end
        end
        s ll 544 8 * + @ ll 256 8 * + @ __def_bits
    end
end

#__def_run [*, s:ptr, n:int, symbol:int | extra:int] -> [* | n:int]
# One code length symbol more, with the number after it.
word __def_run
    let s n c e in
        s __DEF_RUNS + n 8 * + c e 256 * + !
        s __DEF_CFREQ + c 8 * + 1 +!
        n 1 +
    end
end

#__def_runs [*, s:ptr | n:int] -> [* | m:int]
# The n code lengths (at __DEF_LENS) as code length symbols: 16 repeats the
# last 3 to 6 times, 17 and 18 are 3 to 10 and 11 to 138 zeros.
word __def_runs
    0 0
    let s n i m in
        s __DEF_LENS +
        let l in
            while i n < do
                l i 8 * + @ 1
                let x k in
                    while i k + n < if l i k + 8 * + @ x == else 0 end do k 1 + k! end
                    i k + i!
                    x 0 == if
                        while k 11 >= do k 138 min let r in s m 18 r 11 - __def_run m! k r - k! end end
                        k 3 >= if s m 17 k 3 - __def_run m! 0 k! end
                    else
                        s m x 0 __def_run m! k 1 - k!
                        while k 3 >= do k 6 min let r in s m 16 r 3 - __def_run m! k r - k! end end
                    end
                    k for s m x 0 __def_run m! end
                end
            end
        end
        m
    end
end

#__def_cost [*, freq:ptr, lens:ptr | n:int] -> [* | bits:int]
# How many bits the symbols take with these code lengths.
word __def_cost
    let f l n in 0 n for i in f i 8 * + @ l i 8 * + @ * + end end
end

#__def_extra [* | s:ptr] -> [* | bits:int]
# How many bits stand after the block's length and distance symbols.
word __def_extra
    let s in
        0
        20 for i in s __DEF_LFREQ + 265 i + 8 * + @ i 4 / 1 + * + end
        26 for i in s __DEF_DFREQ + 4 i + 8 * + @ i 2 / 1 + * + end
    end
end

#__def_fixed [* | s:ptr] -> [*]
# The codes of a block with none of its own, in place of the block's.
word __def_fixed
    let s in
        s __DEF_LFREQ + 288 8 * + s __DEF_DFREQ + 32 8 * +
        let l d in
            288 for i in
                i 144 < if 8 48 i + elif i 256 < if 9 400 i 144 - + elif i 280 < if 7 i 256 - else 8 192 i 280 - + end
                let k c in l i 8 * + k ! l i 288 + 8 * + c k __def_turn ! end
            end
            32 for i in d i 8 * + 5 ! d i 32 + 8 * + i 5 __def_turn ! end
        end
    end
end

#__def_lengths [*, s:ptr | m:int] -> [*]
# The m code length symbols written, each with the number after it.
word __def_lengths
    let s m in
        s __DEF_CFREQ +
        let cf in
            m for i in
                s __DEF_RUNS + i 8 * + @ 255 band
                let c in
                    s cf c 64 + 8 * + @ cf c 32 + 8 * + @ __def_bits
                    c 16 >= if s s __DEF_RUNS + i 8 * + @ 8 shr c 16 == if 2 elif c 17 == if 3 else 7 end __def_bits end
                end
            end
        end
    end
end

#__def_block [*, s:ptr, addr:ptr, len:int | last:flag] -> [*]
# Writes the symbols collected, which are the len bytes at addr, as the
# kind of block that is the shortest.
word __def_block
    let s a n last in
        s __DEF_LFREQ + s __DEF_DFREQ + s __DEF_CFREQ +
        let lf df cf in
            lf 256 8 * + 1 !
            s lf 288 286 15 __def_code
            s df 32 30 15 __def_code
            # (how many lengths there are of each, without the zeros at the end)
            286 30
            let ln dn in
                while lf 288 ln + 1 - 8 * + @ 0 == do ln 1 - ln! end
                while dn 1 > if df 32 dn + 1 - 8 * + @ 0 == else 0 end do dn 1 - dn! end
                s __DEF_LENS + lf 288 8 * + ln 8 * memcpy 2drop
                s __DEF_LENS + ln 8 * + df 32 8 * + dn 8 * memcpy 2drop
                cf 256 memzero
                s ln dn + __def_runs
                s cf 32 19 7 __def_code
                19
                let m cn in
                    while cn 4 > if cf 32 cn 1 - __inf_order + 8 * + @ 0 == else 0 end do cn 1 - cn! end
                    s __def_extra
                    dup lf lf 288 8 * + 286 __def_cost + df df 32 8 * + 30 __def_cost +
                    cf cf 32 8 * + 19 __def_cost + 14 + cn 3 * +
                    cf 128 + @ 2 * + cf 136 + @ 3 * + cf 144 + @ 7 * +
                    let extra own in
                        # (with the fixed code: 8 bits, 9 from 144 on, 7 from 256 on, 8 from 280 on)
                        extra 7 +
                        286 for i in lf i 8 * + @ i 144 < if 8 elif i 256 < if 9 elif i 280 < if 7 else 8 end * + end
                        30 for i in df i 8 * + @ 5 * + end
                        n 65535 / 1 + 40 * n 8 * +
                        let fixed plain in
                            own fixed plain min <= if
                                s last 4 + 3 __def_bits
                                s ln 257 - 5 __def_bits s dn 1 - 5 __def_bits s cn 4 - 4 __def_bits
                                cn for i in s cf 32 i __inf_order + 8 * + @ 3 __def_bits end
                                s m __def_lengths
                                s lf 288 8 * + df 32 8 * + __def_symbols
                            elif fixed plain <= if
                                s last 2 + 3 __def_bits
                                s __def_fixed
                                s lf 288 8 * + df 32 8 * + __def_symbols
                            else s a n last __def_stored end
                        end
                    end
                end
            end
            lf 288 8 * memzero df 32 8 * memzero
            s __DEF_N + 0 !
        end
    end
end

#__def_stored [*, s:ptr, addr:ptr, len:int | last:flag] -> [*]
# The bytes as they are, in blocks of at most 65535.
word __def_stored
    let s a n last in
        begin
            n 65535 min
            let k in
                s n k == last and 3 __def_bits
                s __def_align
                s k 16 __def_bits s k 65535 bxor 16 __def_bits
                s @ a k strbuf_append s swap !
                a k + a! n k - n!
            end
            n 0 == if break end
        again
    end
end

const __DEF_CHAIN 128           # how many earlier places are tried
const __DEF_NICE 128            # a match this long is taken without a look at the next byte

#__def_hash [* | addr:ptr] -> [* | h:int]
# Of the three bytes there.
word __def_hash u32@ 16777215 band 2654435761 * 15 shr 32767 band end

#__def_same [*, a:ptr, b:ptr | max:int] -> [* | n:int]
# How many bytes (at most max) are the same at both.
word __def_same
    let a b m in
        0
        let n in
            while n 8 + m <= if a n + @ b n + @ == else 0 end do n 8 + n! end
            while n m < if a n + u8@ b n + u8@ == else 0 end do n 1 + n! end
            n
        end
    end
end

#__def_find [*, a:ptr, i:int, n:int, head:ptr, prev:ptr | least:int] -> [*, len:int | dist:int]
# The longest match for the bytes at i among those before it, longer than
# least (0 0: none).
word __def_find
    let a i n head prev best in
        n i - 258 min
        let max in
            max 4 < best max >= or if 0 0 ret end
            0 head a i + __def_hash 8 * + @ __DEF_CHAIN
            let dist at tries in
                while at 0 > if i at - 32767 < tries 0 > and else 0 end do
                    at 1 -
                    let p in
                        a p + best + u8@ a i + best + u8@ == if
                            a p + a i + max __def_same
                            let l in l best > if l best! i p - dist! l max == if break end end end
                        end
                        prev p 32767 band 8 * + @ at!
                    end
                    tries 1 - tries!
                end
                # (three bytes from far away take more bits than they save)
                dist 0 == best 3 == dist 4096 > and or if 0 0 else best dist end
            end
        end
    end
end

#__def_note [*, a:ptr, i:int, n:int, head:ptr | prev:ptr] -> [*]
# The bytes at i are there to be found from now on.  (The places are kept
# plus one: 0 is none.)
word __def_note
    let a i n head prev in
        i 4 + n > if ret end
        head a i + __def_hash 8 * +
        let h in prev i 32767 band 8 * + h @ ! h i 1 + ! end
    end
end

#__def_put [*, s:ptr | x:int] -> [*]
# One symbol more for the block.
word __def_put
    let s x in
        s __DEF_SYMS + @ s __DEF_N + @ 8 * + x !
        s __DEF_N + 1 +!
        x 65536 < if s __DEF_LFREQ + x 8 * + 1 +! ret end
        s __DEF_LFREQ + x 16 shr __def_length 2drop 8 * + 1 +!
        s __DEF_DFREQ + x 65535 band 1 + __def_distance 2drop 8 * + 1 +!
    end
end

#__deflate_onto [*, sb:ptr, addr:ptr | len:int] -> [* | sb:ptr]
# The bytes as raw DEFLATE data at the end of sb.
word __deflate_onto
    __DEF_SIZE halloc __DEF_BLOCK 8 * halloc 262144 halloc 262144 halloc 0 0
    let sb a n s syms head prev i from in
        s __DEF_SIZE memzero head 262144 memzero prev 262144 memzero
        s sb ! s __DEF_SYMS + syms !
        while i n < do
            a i n head prev 2 __def_find
            let l d in
                a i n head prev __def_note
                l if
                    # (a longer one at the next byte is better)
                    l __DEF_NICE < i 1 + n < and if a i 1 + n head prev l __def_find drop if 0 l! end end
                end
                l if
                    s l 65536 * d 1 - + __def_put
                    l 1 - for k in a i k + 1 + n head prev __def_note end
                    i l + i!
                else
                    s a i + u8@ __def_put
                    i 1 + i!
                end
            end
            s __DEF_N + @ __DEF_BLOCK 1 - >= i n < and if s a from + i from - 0 __def_block i from! end
        end
        s a from + n from - 1 __def_block
        s __def_align
        s @
        s hfree syms hfree head hfree prev hfree
    end
end

#deflate [*, addr:ptr | len:int] -> [*, own addr:ptr | len:int]
# The bytes as raw DEFLATE data, a new string (free it with str_free).
word deflate
    dup 2 / 64 + strbuf_new -rot __deflate_onto strbuf_detach
end

#zlib_compress [*, addr:ptr | len:int] -> [*, own addr:ptr | len:int]
# The bytes as zlib data (what zlib_decompress reads), a new string.
word zlib_compress
    let a n in
        n 2 / 64 + strbuf_new 120 strbuf_append_char 156 strbuf_append_char
        a n __deflate_onto
        a n adler32
        let c in 4 for i in c 24 i 8 * - shr 255 band strbuf_append_char end end
        strbuf_detach
    end
end

#gzip [*, addr:ptr | len:int] -> [*, own addr:ptr | len:int]
# The bytes as a .gz file's (what gunzip reads), a new string: without a
# name or a time, so the same bytes give the same file.
word gzip
    let a n in
        n 2 / 64 + strbuf_new 31 strbuf_append_char 139 strbuf_append_char 8 strbuf_append_char
        6 for 0 strbuf_append_char end 255 strbuf_append_char
        a n __deflate_onto
        a n crc32
        let c in 4 for i in c i 8 * shr 255 band strbuf_append_char end end
        4 for i in n i 8 * shr 255 band strbuf_append_char end
        strbuf_detach
    end
end
