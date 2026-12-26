# compress - DEFLATE decompression: raw, zlib and gzip
#
#   data len gunzip            # addr len ok: the bytes of a .gz file
#   if ... str_free else 2drop end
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
        s @ s 16 + @ + c@ s 32 + @ shl s 24 + @ bor s 24 + swap !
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
                        p c@ n shl bits bor bits!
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
                out sym c!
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
                    out from c@ c!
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

#inflate [*, addr:ptr | len:int] -> [*, addr:ptr, len:int | ok:flag]
# Raw DEFLATE data decoded, as a new string (free it with str_free); 0 0 0
# for data that is cut short or malformed.
word inflate
    __inflate nip
end

#zlib_decompress [*, addr:ptr | len:int] -> [*, addr:ptr, len:int | ok:flag]
# zlib data (a two-byte header, DEFLATE data, the Adler-32 of the output)
# decoded, as inflate; data with a preset dictionary is refused.
word zlib_decompress
    let a n in
        n 6 < if 0 0 0 ret end
        a c@ a 1 + c@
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
        a c@ 31 != a 1 + c@ 139 != or a 2 + c@ 8 != or if 0 ret end
        a 3 + c@ 10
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

#gunzip [*, addr:ptr | len:int] -> [*, addr:ptr, len:int | ok:flag]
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
