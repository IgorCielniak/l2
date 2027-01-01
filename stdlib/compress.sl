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
# gunzip_most is for data of strangers: a few bytes can stand for millions, and it
# stops when there are more than it was allowed.
# Each gives a new string (free it with str_free) and 1, or 0 0 0 for data
# that is cut short, malformed or fails its check.

import stdlib.sl
import hma.sl
import strbuf.sl
import blk.sl
import lang/quot.sl
import hash.sl
import arr.sl
import math.sl
import lang/short_circuit.sl

# A string buffer whose bytes are a block of the heap at any size: what is in it becomes a
# string without being copied (strbuf_detach copies a large one).
[* | capacity:int] -> [* | sb:ptr]
word __cz_new q( halloc ) q( drop hfree ) q( nip hrealloc ) allocator_new strbuf_new_in end

[* | sb:ptr] -> [*]
word __cz_free dup strbuf_allocator swap strbuf_free allocator_free end

# What is in it, as a string; the buffer is gone.
[* | sb:ptr] -> [*, own addr:ptr | len:int]
word __cz_text
    0 strbuf_append_char let sb in
        sb strbuf_data sb strbuf_len hrealloc sb strbuf_len 1 -
        sb strbuf_allocator sb hfree allocator_free
    end
end

# The decoder's state (cells): [0] the input, [8] its length, [16] the
# next byte, [24] bits read but not used, [32] how many, [40] the output
# (a strbuf), [48] nonzero after an error; then the literal/length code
# (counts at 64, symbols at 192), the distance code (counts at 2496,
# symbols at 2624), code lengths (2864) and offsets (5424).  Then two
# tables of 1024 numbers of 16 bits, the literal/length code's (5560) and the
# distance code's (7608): for the next 10 bits the symbol they start with
# times 16, plus its length, or 0 when it is longer (or none).  Last [9656],
# how many bytes the output may have, and [9664] another such state that keeps the
# fixed codes, the same in all data (its first cell says whether they are made yet),
# or 0: they are made for each block.

const __INF_SIZE 9672
const __INF_MOST 9656
const __INF_FIXED 9664
const __ANY_SIZE 0x3fffffffffffffff
const __INF_LTAB 5560
const __INF_DTAB 7608
const __INF_LCOUNT 64
const __INF_LSYM 192
const __INF_DCOUNT 2496
const __INF_DSYM 2624
const __INF_LENS 2864
const __INF_OFFS 5424

# The input's next byte put above the bits waiting.
[* | s:ptr] -> [*]
inline word __inf_more
    let s in
        s @ s 16 + @ + u8@ s 32 + @ shl s 24 + @ bor s 24 + swap !
        s 16 + 1 +!
        s 32 + 8 +!
    end
end

# The next n bits (n <= 32), the first one lowest; 0 and the error set
# when the input runs out.
[*, s:ptr | n:int] -> [* | value:int]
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

# Builds a canonical Huffman code from n code lengths: 0 for a complete
# code, more than 0 for an incomplete one, less for an over-subscribed one.
[*, s:ptr, counts:ptr, syms:ptr, lens:ptr | n:int] -> [* | left:int]
word __inf_build
    let s counts syms lens n in
        counts 128 memzero
        n for j in j lens swap cells + @ cells counts + 1 +! end
        counts @ n == if 0 ret end
        1
        1 16 range j in
            j swap 1 shl swap cells counts + @ -
            dup 0 < if ret end
        end
        s __INF_OFFS +
        let left offs in
            offs 8 + 0 !
            1 15 range j in
                j dup cells offs + @ over cells counts + @ +
                swap 1 + cells offs + swap !
            end
            n for j in
                j dup cells lens + @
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

# The low n bits of x in the opposite order.
[*, x:int | n:int] -> [* | y:int]
word __inf_turned
    0 let x n y in
        while n 0 > do
            y 2 * x 1 band bor y!
            x 1 shr x!
            -1 n+!
        end
        y
    end
end

# Fills the table of 1024 for a code: by the next ten bits of the input
# symbol * 16 + length, 0 for a code longer than ten bits.
[*, counts:ptr, syms:ptr | table:ptr] -> [*]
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
                    step at+!
                end
                8 syms+!
                1 code+!
                -1 count+!
            end
            1 len+!
        end
    end
end

# The symbol whose code the bits start with (n of them are there), and the
# code's length: length by length, as the codes of one are numbers in a row,
# their symbols after the counts.  -1 and 0 when there is none.
[*, counts:ptr, bits:int | n:int] -> [*, symbol:int | len:int]
word __inf_long
    0 0 0 1 0 let counts bits n code first index len count in
        while len n <= len 15 <= and do
            code bits 1 band bor code!
            bits 1 shr bits!
            counts len 8 * + @ count!
            code first - count < if
                counts 128 + index code + first - 8 * + @ len ret
            end
            count index+!
            first count + 2 * first!
            code 2 * code!
            1 len+!
        end
        -1 0
    end
end

# The next symbol of a code; -1 for a code that is not in it (or input that
# ran out).
[*, s:ptr | counts:ptr] -> [* | symbol:int]
word __inf_decode
    let s counts in
        while s 32 + @ 15 < and-if s 16 + @ s 8 + @ < end do
            s __inf_more
        end
        counts s 24 + @ s 32 + @ __inf_long
        s 32 + over neg +!
        s 24 + dup @ rot shr !
    end
end

# Decodes a block's symbols with the codes in h (s, or a state that only keeps codes):
# 1 at its end, 0 for an error, 2 when the output needs more room (at least 300 bytes).
# (bits holds the n bits read, the first one lowest, and maybe some of the
# input after them, which are read again; p and end_ are the input's place
# and end, out the output's, limit the last one a symbol may start at.)
[*, s:ptr | h:ptr] -> [* | r:int]
word __inf_run
    swap dup 24 + @ over 32 + @
    2 pick @ 3 pick 16 + @ +
    3 pick @ 4 pick 8 + @ +
    4 pick 40 + @ dup @ over 8 + @ + swap dup @ swap 16 + @ + 300 -
    0 0 0 0 0
    let h s bits n p end_ out limit sym k len from r in
        begin
            out limit > if 2 r! break end
            n 48 < if
                # (a symbol with its distance takes 48 bits)
                p 8 + end_ <= if
                    p @ n shl bits bor bits!
                    63 n - 3 shr k!
                    k p+!
                    k 8 * n+!
                else
                    while n 48 < p end_ < and do
                        p u8@ n shl bits bor bits!
                        1 p+!
                        8 n+!
                    end
                end
            end
            # a literal or a length
            h 5560 + bits 1023 band 2 * + u16@ sym!
            sym 15 band k!
            sym 4 shr sym!
            k 0 == if
                h 64 + bits n __inf_long k! sym!
                k 0 == if break end
            end
            n k - n!
            n 0 < if break end
            bits k shr bits!
            sym 256 < if
                out sym u8!
                1 out+!
                continue
            end
            sym 256 == if 1 r! break end
            -257 sym+!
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
            h 7608 + bits 1023 band 2 * + u16@ sym!
            sym 15 band k!
            sym 4 shr sym!
            k 0 == if
                h 2496 + bits n 0 max __inf_long k! sym!
                k 0 == if break end
            end
            n k - n!
            bits k shr bits!
            sym 29 > if break end
            sym 4 < if
                1 sym+!
            else
                sym 2 - 1 shr k!
                sym 1 band 2 + k shl 1 + bits 1 k shl 1 - band + sym!
                n k - n!
                bits k shr bits!
            end
            out sym - from!
            n 0 < from s 40 + @ @ < or if break end
            out len+!
            sym 8 >= if
                # 8 bytes at a time (up to 7 too many: there is room)
                begin
                    out from @ !
                    8 from+!
                    8 out+!
                    out len >= if break end
                again
                len out!
            else
                begin
                    out from u8@ u8!
                    1 from+!
                    1 out+!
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

# The two tables for the codes built in h.
[* | h:ptr] -> [*]
word __inf_tables
    let h in
        h __INF_LCOUNT + h __INF_LSYM + h __INF_LTAB + __inf_table
        h __INF_DCOUNT + h __INF_DSYM + h __INF_DTAB + __inf_table
    end
end

# Decodes a block's symbols up to its end, with the codes and tables in h.
[*, s:ptr | h:ptr] -> [* | ok:bool]
word __inf_codes
    let s h in
        begin
            s h __inf_run
            dup 2 != if ret end
            drop
            s 40 + @ strbuf_len s __INF_MOST + @ > if 0 ret end
            s 40 + @ 600 strbuf_reserve drop
        again
    end
end

# The fixed codes and their tables, made in h (s lends the room to do it).
[*, s:ptr | h:ptr] -> [*]
word __inf_make_fixed
    let s h in
        s __INF_LENS +
        let lens in
            288 for j in
                j dup 144 < if 8
                elif dup 256 < if 9
                elif dup 280 < if 7
                else 8 end
                swap cells lens + swap !
            end
            s h __INF_LCOUNT + h __INF_LSYM + lens 288 __inf_build drop
            30 for j in j cells lens + 5 ! end
            s h __INF_DCOUNT + h __INF_DSYM + lens 30 __inf_build drop
        end
        h __inf_tables
    end
end

# A block with the fixed codes.
[* | s:ptr] -> [* | ok:bool]
word __inf_fixed
    dup __INF_FIXED + @ let s h in
        h 0 == if s s __inf_make_fixed s s __inf_codes ret end
        h @ 0 == if s h __inf_make_fixed h 1 ! end
        s h __inf_codes
    end
end

# Which code length the i-th code-length code gives: 16 17 18 0 8 7 9 6
# 10 5 11 4 12 3 13 2 14 1 15.
[* | i:int] -> [* | n:int]
word __inf_order
    dup 3 < if 16 + ret end
    dup 3 == if drop 0 ret end
    4 - dup 1 band if 1 - 1 shr 7 swap - else 1 shr 8 + end
end

# Whether a code built for a block may be used: a complete one, or an
# incomplete one of a single code.
[*, left:int, counts:ptr | n:int] -> [* | ok:bool]
word __inf_check
    let left counts n in
        left 0 == if 1 ret end
        left 0 < if 0 ret end
        counts @ counts 8 + @ + n ==
    end
end

# A block with codes of its own.
[* | s:ptr] -> [* | ok:bool]
word __inf_dynamic
    let s in
        s 5 __inf_bits 257 + s 5 __inf_bits 1 + s 4 __inf_bits 4 +
        s __INF_LENS +
        let nlen ndist ncode lens in
            nlen 286 > ndist 30 > or if 0 ret end
            19 for j in
                j dup ncode < if s 3 __inf_bits else 0 end
                swap __inf_order cells lens + swap !
            end
            s s __INF_LCOUNT + s __INF_LSYM + lens 19 __inf_build if 0 ret end
            0
            let index in
                while index nlen ndist + < do
                    s 48 + @ if 0 ret end
                    s s __INF_LCOUNT + __inf_decode
                    dup 0 < if drop 0 ret end
                    dup 16 < if
                        index cells lens + swap ! 1 index+!
                    else
                        dup 16 == if
                            drop index 0 == if 0 ret end
                            index 1 - cells lens + @ s 2 __inf_bits 3 +
                        elif 17 == if
                            0 s 3 __inf_bits 3 +
                        else
                            0 s 7 __inf_bits 11 +
                        end
                        let len rep in
                            index rep + nlen ndist + > if 0 ret end
                            rep for lens index cells + len ! 1 index+! end
                        end
                    end
                end
            end
            lens 256 cells + @ 0 == if 0 ret end
            s s __INF_LCOUNT + s __INF_LSYM + lens nlen __inf_build
            s __INF_LCOUNT + nlen __inf_check not if 0 ret end
            s s __INF_DCOUNT + s __INF_DSYM + lens nlen cells + ndist __inf_build
            s __INF_DCOUNT + ndist __inf_check not if 0 ret end
            s __inf_tables
            s s __inf_codes
        end
    end
end

# A block stored as it is.  (When it has more bytes than the output may have, or than the
# input has, those there are are in the output: one is enough to tell that it is too long.)
[* | s:ptr] -> [* | ok:bool]
word __inf_stored
    let s in
        s 24 + 0 ! s 32 + 0 !
        s 16 + @ 4 + s 8 + @ > if 0 ret end
        s @ s 16 + @ +
        let p in
            p u16@ p 2 + u16@ 65535 bxor != if 0 ret end
            p u16@
            let n in
                s 16 + @ 4 + n + s 8 + @ > if s 8 + @ s 16 + @ - 4 - else n end
                s __INF_MOST + @ 1 + s 40 + @ strbuf_len - min 0 max
                s 40 + @ p 4 + 2 pick strbuf_append drop
                n != if 0 ret end
                s 16 + n 4 + +!
            end
            1
        end
    end
end

# Raw DEFLATE data decoded: the output (a new string; 0 0 when not ok)
# and how many input bytes it took (the last one whole).
[*, addr:ptr, len:int | most:int] -> [*, out_addr:ptr, out_len:int, used:int | ok:bool]
word __inflate
    let a n most in
        __INF_SIZE halloc dup __INF_SIZE memzero
        let s in
            s a ! s 8 + n ! s __INF_MOST + most !
            n 3 * 64 + __cz_new s 40 + swap !
            begin
                s 1 __inf_bits s 2 __inf_bits
                let last type in
                    type 0 == if s __inf_stored
                    elif type 1 == if s __inf_fixed
                    elif type 2 == if s __inf_dynamic
                    else 0 end
                    s 48 + @ not and
                    s 40 + @ strbuf_len most <= and
                    not if
                        s 40 + @ __cz_free s hfree 0 0 0 0 ret
                    end
                    last if break end
                end
            again
            s 40 + @ __cz_text s 16 + @ 1
            s hfree
        end
    end
end

# Such a message decoded: all of the data, whichever blocks it says are the last.  0: it is
# malformed, -1: it stands for more than most bytes.
[*, addr:ptr, len:int | most:int] -> [*, own addr:ptr, len:int | ok:int]
word _inflate_message
    __INF_SIZE halloc dup __INF_SIZE memzero let a n most s in
        s a ! s 8 + n ! s __INF_MOST + most !
        n 3 * 64 + __cz_new s 40 + swap !
        begin
            s 1 __inf_bits s 2 __inf_bits
            let last type in
                type 0 == if s __inf_stored
                elif type 1 == if s __inf_fixed
                elif type 2 == if s __inf_dynamic
                else 0 end
                s 48 + @ not and
                s 40 + @ strbuf_len let ok size in
                    ok not size most > or if
                        s 40 + @ __cz_free s hfree
                        0 0 size most > if -1 else 0 end ret
                    end
                end
                # (after a last one the next begins with a byte of its own)
                last if s 24 + 0 ! s 32 + 0 ! end
            end
            s 16 + @ n == s 32 + @ 0 == and if break end
        again
        s 40 + @ __cz_text 1
        s hfree
    end
end

# Raw DEFLATE data decoded, as a new string (free it with str_free); 0 0 0
# for data that is cut short or malformed.
[*, addr:ptr | len:int] -> [*, own addr:ptr, len:int | ok:bool]
word inflate
    __ANY_SIZE __inflate nip
end

# zlib data (a two-byte header, DEFLATE data, the Adler-32 of the output)
# decoded, as inflate; data with a preset dictionary is refused.
[*, addr:ptr | len:int] -> [*, own addr:ptr, len:int | ok:bool]
word zlib_decompress
    let a n in
        n 6 < if 0 0 0 ret end
        a u8@ a 1 + u8@
        let cmf flg in
            cmf 15 band 8 != cmf 4 shr 7 > or
            cmf 8 shl flg + 31 % 0 != or flg 32 band or if 0 0 0 ret end
        end
        a 2 + n 2 - __ANY_SIZE __inflate not if 2drop drop 0 0 0 ret end
        let oa on used in
            used 2 + 4 + n > if oa on str_free 0 0 0 ret end
            a used 2 + + be32@ oa on adler32 != if oa on str_free 0 0 0 ret end
            oa on 1
        end
    end
end

# A decoder of zlib data that is used again and again: where many small pieces are read, most
# of the time would go into making one.  _unzlib_free frees it.
const __UNZ_BUF 19344           # (two states, then the output as a strbuf has it)
const _UNZLIB_ROOM 608          # so many bytes more than the data the output has to have room for

[*] -> [* | own d:ptr]
word _unzlib_new
    __UNZ_BUF 32 + halloc let d in
        d __UNZ_BUF 32 + memzero
        d __INF_FIXED + d __INF_SIZE + !
        d 40 + d __UNZ_BUF + !
        d
    end
end

[* | own d:ptr] -> [*]
word _unzlib_free hfree end

# The decoder set to the data, its output to most bytes at out: 0 when that is no zlib data.
[*, d:ptr, addr:ptr, len:int, out:ptr | most:int] -> [* | ok:bool]
word __unz_start
    let d a n out most in
        n 2 < if 0 ret end
        a u8@ a 1 + u8@ let cmf flg in
            cmf 15 band 8 != cmf 4 shr 7 > or
            cmf 8 shl flg + 31 % 0 != or flg 32 band or if 0 ret end
        end
        d a 2 + ! d 8 + n 2 - ! d 16 + 0 ! d 24 + 0 ! d 32 + 0 ! d 48 + 0 !
        d __INF_MOST + most !
        d __UNZ_BUF + let b in b out ! b 8 + 0 ! b 16 + most _UNZLIB_ROOM + ! end
        1
    end
end

# The blocks decoded: whether all went well up to the last one's end.
[* | d:ptr] -> [* | ok:bool]
word __unz_blocks
    let d in
        begin
            d 1 __inf_bits d 2 __inf_bits let last type in
                type 0 == if d __inf_stored
                elif type 1 == if d __inf_fixed
                elif type 2 == if d __inf_dynamic
                else 0 end
                d 48 + @ not and
                d __UNZ_BUF + 8 + @ d __INF_MOST + @ <= and
                not if 0 ret end
                last if 1 ret end
            end
        again
    end
end

# zlib data that starts at addr and ends somewhere in the len bytes, decoded to out, which
# has room for size + _UNZLIB_ROOM bytes: how many bytes it took.  Not ok when it does not
# stand for size bytes exactly, is malformed or fails its check.
[*, d:ptr, addr:ptr, len:int, out:ptr | size:int] -> [*, used:int | ok:bool]
word _unzlib
    let d a n out size in
        d a n out size __unz_start not if 0 0 ret end
        d __unz_blocks not if 0 0 ret end
        d __UNZ_BUF + 8 + @ size != if 0 0 ret end
        d 16 + @ 2 + let used in
            used 4 + n > if 0 0 ret end
            a used + be32@ out size adler32 != if 0 0 ret end
            used 4 + 1
        end
    end
end

# The first bytes of such data, at most size (out has room for _UNZLIB_ROOM more): how many
# there are.  The rest of it is not looked at, so it may be cut off.
[*, d:ptr, addr:ptr, len:int, out:ptr | size:int] -> [* | got:int]
word _unzlib_first
    let d a n out size in
        d a n out size __unz_start not if 0 ret end
        d __unz_blocks drop
        d __UNZ_BUF + 8 + @ size min
    end
end

# Decodes one gzip member: what is in it and the bytes it took; not ok when it is not
# a whole member, fails its checks or has more than most bytes in it.
[*, addr:ptr, len:int | most:int] -> [*, own out_addr:ptr, out_len:int, used:int | ok:bool]
word __gz_member
    let a n most in
        n 18 < if 0 0 0 0 ret end
        a u8@ 31 != a 1 + u8@ 139 != or a 2 + u8@ 8 != or if 0 0 0 0 ret end
        a 3 + u8@ 10
        let flg i in
            flg 4 band if
                i 2 + n > if 0 0 0 0 ret end
                a i + u16@ 2 + i+!
            end
            flg 8 band if
                i n > if 0 0 0 0 ret end
                a i + n i - 0 index_of_byte dup 0 < if drop 0 0 0 0 ret end 1 + i+!
            end
            flg 16 band if
                i n > if 0 0 0 0 ret end
                a i + n i - 0 index_of_byte dup 0 < if drop 0 0 0 0 ret end 1 + i+!
            end
            flg 2 band if 2 i+! end
            i n > if 0 0 0 0 ret end
            a i + n i - most __inflate not if 2drop drop 0 0 0 0 ret end
            let oa on used in
                used i+!
                i 8 + n > if oa on str_free 0 0 0 0 ret end
                a i + u32@ oa on crc32 !=
                a i + 4 + u32@ on 4294967295 band != or if oa on str_free 0 0 0 0 ret end
                oa on i 8 + 1
            end
        end
    end
end

# gzip data decoded, as gunzip, but data that stands for more than most bytes
# is refused like malformed data.
[*, addr:ptr, len:int | most:int] -> [*, own addr:ptr, len:int | ok:bool]
word gunzip_most
    let a n most in
        a n most __gz_member not if 2drop drop 0 0 0 ret end
        let oa on used in
            # (nearly always there is only one)
            used n == if oa on 1 ret end
            on 2 * __cz_new oa on strbuf_append used
            oa on str_free
            let sb i in
                while i n < do
                    a i + n i - most sb strbuf_len - __gz_member not if 2drop drop sb __cz_free 0 0 0 ret end
                    let more_a more_n took in
                        sb more_a more_n strbuf_append drop
                        more_a more_n str_free
                        took i+!
                    end
                end
                sb __cz_text 1
            end
        end
    end
end

# gzip data (one member or more, one after another) decoded, as inflate.
[*, addr:ptr | len:int] -> [*, own addr:ptr, len:int | ok:bool]
word gunzip __ANY_SIZE gunzip_most end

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

# Writes the n (0 to 32) low bits of x, the lowest first.
[*, s:ptr, x:int | n:int] -> [*]
word __def_bits
    let s x n in
        s __DEF_BITS + @ x s __DEF_NBITS + @ shl bor s __DEF_NBITS + @ n +
        let b k in
            k 32 >= if
                # (four whole bytes at once)
                s @ 4 strbuf_reserve let sb in
                    sb strbuf_data sb strbuf_len + b u32!
                    sb 8 + 4 +!
                    s sb !
                end
                b 32 shr b! -32 k+!
            end
            s __DEF_BITS + b ! s __DEF_NBITS + k !
        end
    end
end

# Zero bits up to a whole byte, and all of them in the output.
[* | s:ptr] -> [*]
word __def_align
    let s in
        s 0 8 s __DEF_NBITS + @ - 7 band __def_bits
        s __DEF_BITS + @ s __DEF_NBITS + @ let b k in
            while k 0 > do s s @ b 255 band strbuf_append_char ! b 8 shr b! -8 k+! end
        end
        s __DEF_BITS + 0 ! s __DEF_NBITS + 0 !
    end
end

# The n counts (cells, in rising order) become the depths of their leaves
# in the tree with the shortest text (Moffat and Katajainen, in place).
[*, keys:ptr | n:int] -> [*]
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
                        if a root 8 * + @ + a root 8 * + next ! 1 root+!
                        else a leaf 8 * + @ + 1 leaf+! end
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
                while root 0 >= and-if a root 8 * + @ depth == end do 1 used+! -1 root+! end
                while avail used > do a next 8 * + depth ! -1 next+! -1 avail+! end
                used 2 * avail! 1 depth+! 0 used!
            end
        end
    end
end

# How many codes there are of each length (nums, from 1 to 32), of n in
# all, made to have none longer than the limit.
[*, nums:ptr, n:int | limit:int] -> [*]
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
                -1 total+!
            end
        end
    end
end

# The n low bits of x in the other order (a code is written from its top).
[*, x:int | n:int] -> [* | y:int]
word __def_turn
    let x n in 0 n for 2 * x 1 band bor x 1 shr x! end end
end

# The code for n symbols from how often they come: lengths (0 for one that
# does not) after the counts, the codes after them, stride cells each.
[*, s:ptr, freq:ptr, stride:int, n:int | limit:int] -> [*]
word __def_code
    let s f st n limit in
        s __DEF_SORT + s __DEF_KEYS + s __DEF_NUMS + f st 8 * + 0
        let sorted keys num lens m in
            num 320 memzero
            lens st 16 * memzero
            # (sorted by count: the counts above, the symbols below, 9 bits)
            n for i in f i 8 * + @ if sorted m 8 * + f i 8 * + @ 512 * i + ! 1 m+! end end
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
                    -1 m+!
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

# A match's length (3 to 258) as its symbol and the bits after it.
[* | l:int] -> [*, symbol:int, extra:int | bits:int]
word __def_length
    3 -
    let l in
        l 255 == if 285 0 0 ret end
        l 8 < if 257 l + 0 0 ret end
        l ilog2 2 -
        let k in 265 k 1 - 4 * + l k shr 3 band + l 1 k shl 1 - band k end
    end
end

# A match's distance (1 to 32768), the same.
[* | d:int] -> [*, symbol:int, extra:int | bits:int]
word __def_distance
    1 -
    let d in
        d 4 < if d 0 0 ret end
        d ilog2 1 -
        let k in k 1 + 2 * d k shr 1 band + d 1 k shl 1 - band k end
    end
end

# The block's symbols and its end written; the codes stand after the
# lengths (288 and 32 cells on).
[*, s:ptr, llens:ptr | dlens:ptr] -> [*]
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

# One code length symbol more, with the number after it.
[*, s:ptr, n:int, symbol:int | extra:int] -> [* | n:int]
word __def_run
    let s n c e in
        s __DEF_RUNS + n 8 * + c e 256 * + !
        s __DEF_CFREQ + c 8 * + 1 +!
        n 1 +
    end
end

# The n code lengths (at __DEF_LENS) as code length symbols: 16 repeats the
# last 3 to 6 times, 17 and 18 are 3 to 10 and 11 to 138 zeros.
[*, s:ptr | n:int] -> [* | m:int]
word __def_runs
    0 0
    let s n i m in
        s __DEF_LENS +
        let l in
            while i n < do
                l i 8 * + @ 1
                let x k in
                    while i k + n < and-if l i k + 8 * + @ x == end do 1 k+! end
                    k i+!
                    x 0 == if
                        while k 11 >= do k 138 min let r in s m 18 r 11 - __def_run m! k r - k! end end
                        k 3 >= if s m 17 k 3 - __def_run m! 0 k! end
                    else
                        s m x 0 __def_run m! -1 k+!
                        while k 3 >= do k 6 min let r in s m 16 r 3 - __def_run m! k r - k! end end
                    end
                    k for s m x 0 __def_run m! end
                end
            end
        end
        m
    end
end

# How many bits the symbols take with these code lengths.
[*, freq:ptr, lens:ptr | n:int] -> [* | bits:int]
word __def_cost
    let f l n in 0 n for i in f i 8 * + @ l i 8 * + @ * + end end
end

# How many bits stand after the block's length and distance symbols.
[* | s:ptr] -> [* | bits:int]
word __def_extra
    let s in
        0
        20 for i in s __DEF_LFREQ + 265 i + 8 * + @ i 4 / 1 + * + end
        26 for i in s __DEF_DFREQ + 4 i + 8 * + @ i 2 / 1 + * + end
    end
end

# The codes of a block with none of its own, in place of the block's.
[* | s:ptr] -> [*]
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

# The m code length symbols written, each with the number after it.
[*, s:ptr | m:int] -> [*]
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

# Writes the symbols collected, which are the len bytes at addr, as the
# kind of block that is the shortest.
[*, s:ptr, addr:ptr, len:int | last:bool] -> [*]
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
                while lf 288 ln + 1 - 8 * + @ 0 == do -1 ln+! end
                while dn 1 > and-if df 32 dn + 1 - 8 * + @ 0 == end do -1 dn+! end
                s __DEF_LENS + lf 288 8 * + ln 8 * memcpy 2drop
                s __DEF_LENS + ln 8 * + df 32 8 * + dn 8 * memcpy 2drop
                cf 256 memzero
                s ln dn + __def_runs
                s cf 32 19 7 __def_code
                19
                let m cn in
                    while cn 4 > and-if cf 32 cn 1 - __inf_order + 8 * + @ 0 == end do -1 cn+! end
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

# The bytes as they are, in blocks of at most 65535.
[*, s:ptr, addr:ptr, len:int | last:bool] -> [*]
word __def_stored
    let s a n last in
        begin
            n 65535 min
            let k in
                s n k == last and 3 __def_bits
                s __def_align
                s k 16 __def_bits s k 65535 bxor 16 __def_bits
                s __def_align
                s @ a k strbuf_append s swap !
                k a+! n k - n!
            end
            n 0 == if break end
        again
    end
end

const __DEF_CHAIN 48            # how many earlier places are tried
const __DEF_NICE 100            # a match this long is not searched for a longer one
const __DEF_LAZY 40             # ... is taken without a look at the next byte
const __DEF_GOOD 8              # with a match this long a quarter of the places is enough

# Where the places of the bytes already seen are kept, plus one each (0 is none), in 4
# bytes: the last one for three bytes, the last one for four, and for each place the one
# before it with the same four.  `shift` makes 32 bits an index of the first two, which are
# smaller for a short text.
struct __DefSeen
    field threes ptr
    field fours ptr
    field before ptr
    field shift i64
    field far i64               # how far back a match may be, 32767 at the most
end

# How many bytes (at most max) are the same at both.
[*, a:ptr, b:ptr | max:int] -> [* | n:int]
word __def_same
    let a b m in
        0
        let n in
            while n 8 + m <= do
                a n + @ b n + @ bxor let x in x if n x ctz 3 shr + ret end end
                8 n+!
            end
            while n m < and-if a n + u8@ b n + u8@ == end do 1 n+! end
            n
        end
    end
end

# The bytes at i can be found from now on: where the same three and four were before.
[*, w:__DefSeen, a:ptr | i:int] -> [*, three:int | four:int]
inline word __def_note
    let w:__DefSeen a i in
        a i + u32@ let x in
            w.threes@ x 16777215 band 506832829 * 4294967295 band w.shift@ shr 4 * +
            w.fours@ x 506832829 * 4294967295 band w.shift@ shr 4 * +
            let t f in
                t u32@ f u32@
                t i 1 + u32! f i 1 + u32!
                dup w.before@ i 32767 band 4 * + swap u32!
            end
        end
    end
end

# The longest match for the bytes at i among those before it, longer than least (0 0:
# none).  The bytes at i can be found from then on.
[*, w:__DefSeen, a:ptr, i:int, n:int | least:int] -> [*, len:int | dist:int]
word __def_find
    let w:__DefSeen a i n best in
        n i - 258 min let most in
            most 4 < if 0 0 ret end
            w a i __def_note
            best most >= if 2drop 0 0 ret end
            best __DEF_GOOD >= if __DEF_CHAIN 4 / else __DEF_CHAIN end
            0 a i + w.before@ i w.far@ - 0 max
            let three at tries dist here before oldest in
                # (three bytes from far away take more bits than they save)
                best 3 < and-if three oldest > end and-if i three - 4096 < end and-if a three + 1 - u32@ here u32@ bxor 16777215 band 0 == end if
                    3 best! i three - 1 + dist!
                end
                # (what a longer match has at its end)
                best 3 - 0 max let off in
                    here off + u32@ a off + 1 - let ends base in
                        while at oldest > do
                            base at + u32@ ends == if
                                a at + 1 - here most __def_same let l in
                                    l best > if
                                        l best! i at - 1 + dist!
                                        l __DEF_NICE >= l most == or if break end
                                        l 3 - off! here off + u32@ ends! a off + 1 - base!
                                    end
                                end
                            end
                            -1 tries+! tries 0 == if break end
                            before at 1 - 32767 band 4 * + u32@ at!
                        end
                    end
                end
                dist if best dist else 0 0 end
            end
        end
    end
end

# One symbol more for the block.
[*, s:ptr | int] -> [*]
word __def_put
    let s x in
        s __DEF_SYMS + @ s __DEF_N + @ 8 * + x !
        s __DEF_N + 1 +!
        x 65536 < if s __DEF_LFREQ + x 8 * + 1 +! ret end
        s __DEF_LFREQ + x 16 shr __def_length 2drop 8 * + 1 +!
        s __DEF_DFREQ + x 65535 band 1 + __def_distance 2drop 8 * + 1 +!
    end
end

# The bytes as raw DEFLATE data at the end of sb, with matches that are at most so far away.
# last 0: more is to follow, what is there ends with an empty stored block.
[*, sb:ptr, addr:ptr, len:int, far:int | last:bool] -> [* | sb:ptr]
word __deflate_far
    __DEF_SIZE halloc __DEF_BLOCK 8 * halloc __DefSeen.size halloc as __DefSeen 0 0 0 0 0 0
    let sb a n far last s syms w:__DefSeen i from l d found alone in
        far w.far!
        n 1 bor ilog2 1 + 8 max 15 min let bits in
            32 bits - w.shift!
            4 bits shl let size in
                size halloc w.threes! w.threes@ size memzero
                size halloc w.fours! w.fours@ size memzero
            end
        end
        n 32768 min 4 * 8 + halloc w.before!
        s __DEF_SIZE memzero
        s sb ! s __DEF_SYMS + syms !
        while i n < do
            found if 0 found! else w a i n 2 __def_find d! l! end
            l if
                0 alone!
                1 let noted in
                    l __DEF_LAZY < if
                        # (a longer one at the next byte is better)
                        2 noted!
                        w a i 1 + n l __def_find let more far in
                            more if s a i + u8@ __def_put 1 i+! more l! far d! 1 found! end
                        end
                    end
                    found not if
                        s l 65536 * d 1 - + __def_put
                        i noted + i l + n 3 - min range k in w a k __def_note 2drop end
                        l i+!
                    end
                end
            else
                s a i + u8@ __def_put
                1 i+! 1 alone+!
                # (where nothing was found for long, not every place is searched)
                alone 9 shr 15 min n i - min s __DEF_N + @ __DEF_BLOCK 1 - swap - min 0 max for s a i + u8@ __def_put 1 i+! end
            end
            s __DEF_N + @ __DEF_BLOCK 1 - >= i n < and if s a from + i from - 0 __def_block i from! end
        end
        s a from + n from - last __def_block
        last not if s 0 as ptr 0 0 __def_stored end
        s __def_align
        s @
        s hfree syms hfree w.threes@ hfree w.fours@ hfree w.before@ hfree w hfree
    end
end

[*, sb:ptr, addr:ptr | len:int] -> [* | sb:ptr]
word __deflate_onto 32767 1 __deflate_far end

# A message as a WebSocket has it (web/websocket.sl): raw DEFLATE data that does not end, so
# its last four bytes are always 00 00 ff ff; matches are at most 2 to the `bits` bytes away.
[*, sb:ptr, addr:ptr, len:int | bits:int] -> [* | sb:ptr]
word _deflate_message 1 swap shl 32767 min 0 __deflate_far end

# The bytes as raw DEFLATE data, a new string (free it with str_free).
[*, addr:ptr | len:int] -> [*, own addr:ptr | len:int]
word deflate
    dup 2 / 64 + __cz_new -rot __deflate_onto __cz_text
end

# The bytes as zlib data (what zlib_decompress reads), a new string.
[*, addr:ptr | len:int] -> [*, own addr:ptr | len:int]
word zlib_compress
    let a n in
        n 2 / 64 + __cz_new 120 strbuf_append_char 156 strbuf_append_char
        a n __deflate_onto
        a n adler32
        let c in 4 for i in c 24 i 8 * - shr 255 band strbuf_append_char end end
        __cz_text
    end
end

# The bytes as a .gz file's (what gunzip reads), a new string: without a
# name or a time, so the same bytes give the same file.
[*, addr:ptr | len:int] -> [*, own addr:ptr | len:int]
word gzip
    let a n in
        n 2 / 64 + __cz_new 31 strbuf_append_char 139 strbuf_append_char 8 strbuf_append_char
        6 for 0 strbuf_append_char end 255 strbuf_append_char
        a n __deflate_onto
        a n crc32
        let c in 4 for i in c i 8 * shr 255 band strbuf_append_char end end
        4 for i in n i 8 * shr 255 band strbuf_append_char end
        __cz_text
    end
end
