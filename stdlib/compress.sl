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
# symbols at 2624), code lengths (2864) and offsets (5424).

const __INF_SIZE 5560
const __INF_LCOUNT 64
const __INF_LSYM 192
const __INF_DCOUNT 2496
const __INF_DSYM 2624
const __INF_LENS 2864
const __INF_OFFS 5424

#__inf_bits [*, s | n] -> [* | value]
# The next n bits (n <= 32), the first one lowest; 0 and the error set
# when the input runs out.
word __inf_bits
    with s n in
        while s @ 32 + @ n @ < do
            s @ 16 + @ s @ 8 + @ >= if s @ 48 + 1 ! 0 ret end
            s @ @ s @ 16 + @ + c@ s @ 32 + @ shl s @ 24 + @ bor s @ 24 + swap !
            s @ 16 + 1 +!
            s @ 32 + 8 +!
        end
        s @ 24 + @ dup 1 n @ shl 1 - band
        swap n @ shr s @ 24 + swap !
        s @ 32 + n @ neg +!
    end
end

#__inf_build [*, s, counts, syms, lens | n] -> [* | left]
# Builds a canonical Huffman code from n code lengths: 0 for a complete
# code, more than 0 for an incomplete one, less for an over-subscribed one.
word __inf_build
    with s counts syms lens n in
        counts @ 128 memzero
        n @ upto lens @ swap cells + @ cells counts @ + 1 +! end
        counts @ @ n @ == if 0 ret end
        1
        1 16 range
            swap 1 shl swap cells counts @ + @ -
            dup 0 < if ret end
        end
        s @ __INF_OFFS +
        with left offs in
            offs @ 8 + 0 !
            1 15 range
                dup cells offs @ + @ over cells counts @ + @ +
                swap 1 + cells offs @ + swap !
            end
            n @ upto
                dup cells lens @ + @
                dup if
                    cells offs @ +
                    dup @ swap 1 +!
                    cells syms @ + swap !
                else 2drop end
            end
            left @
        end
    end
end

#__inf_decode [*, s, counts | syms] -> [* | symbol]
# The next symbol of a code, read bit by bit; -1 for a code that is not
# in it (or input that ran out).
word __inf_decode
    with s counts syms in
        0 0 0
        with code first index in
            1 16 range
                with len in
                    code @ s @ 1 __inf_bits bor code swap !
                    len @ cells counts @ + @
                    with count in
                        code @ count @ - first @ < if
                            index @ code @ first @ - + cells syms @ + @ ret
                        end
                        index count @ +!
                        first @ count @ + 1 shl first swap !
                        code @ 1 shl code swap !
                    end
                end
            end
            -1
        end
    end
end

#__inf_copy [*, s, len | dist] -> [* | ok]
# Copies len bytes from dist bytes back in the output (they may overlap
# the bytes being written); 0 when dist reaches before its start.
word __inf_copy
    with s len dist in
        s @ 40 + @
        with sb in
            dist @ sb @ strbuf_len > if 0 ret end
            sb @ len @ strbuf_reserve drop
            sb @ strbuf_data sb @ strbuf_len +
            with d in
                dist @ len @ >= if
                    d @ d @ dist @ - len @ memcpy 2drop
                else
                    len @ upto
                        d @ + dup dist @ - c@ c!
                    end
                end
            end
            sb @ 8 + len @ +!
            1
        end
    end
end

#__inf_codes [*, s, lcounts, lsyms, dcounts | dsyms] -> [* | ok]
# Decodes a block's symbols up to its end.
word __inf_codes
    with s lc ls dc ds in
        begin
            s @ 48 + @ if 0 ret end
            s @ lc @ ls @ __inf_decode
            dup 0 < if drop 0 ret end
            dup 256 < if s @ 40 + @ swap strbuf_append_char drop continue end
            dup 256 == if drop 1 ret end
            257 - dup 28 > if drop 0 ret end
            dup 28 == if drop 258
            elif dup 8 < if 3 +
            else
                dup 4 - 2 shr
                with i e in
                    i @ 3 band 4 + e @ shl 3 + s @ e @ __inf_bits +
                end
            end
            s @ dc @ ds @ __inf_decode
            dup 0 < over 29 > or if 2drop 0 ret end
            dup 4 < if 1 +
            else
                dup 2 - 1 shr
                with i e in
                    i @ 1 band 2 + e @ shl 1 + s @ e @ __inf_bits +
                end
            end
            s @ -rot __inf_copy not if 0 ret end
        again
    end
end

#__inf_fixed [* | s] -> [* | ok]
# A block with the fixed codes.
word __inf_fixed
    with s in
        s @ __INF_LENS +
        with lens in
            288 upto
                dup 144 < if 8
                elif dup 256 < if 9
                elif dup 280 < if 7
                else 8 end
                swap cells lens @ + swap !
            end
            s @ s @ __INF_LCOUNT + s @ __INF_LSYM + lens @ 288 __inf_build drop
            30 upto cells lens @ + 5 ! end
            s @ s @ __INF_DCOUNT + s @ __INF_DSYM + lens @ 30 __inf_build drop
        end
        s @ s @ __INF_LCOUNT + s @ __INF_LSYM + s @ __INF_DCOUNT + s @ __INF_DSYM + __inf_codes
    end
end

#__inf_order [* | i] -> [* | n]
# Which code length the i-th code-length code gives: 16 17 18 0 8 7 9 6
# 10 5 11 4 12 3 13 2 14 1 15.
word __inf_order
    dup 3 < if 16 + ret end
    dup 3 == if drop 0 ret end
    4 - dup 1 band if 1 - 1 shr 7 swap - else 1 shr 8 + end
end

#__inf_check [*, left, counts | n] -> [* | ok]
# Whether a code built for a block may be used: a complete one, or an
# incomplete one of a single code.
word __inf_check
    with left counts n in
        left @ 0 == if 1 ret end
        left @ 0 < if 0 ret end
        counts @ @ counts @ 8 + @ + n @ ==
    end
end

#__inf_dynamic [* | s] -> [* | ok]
# A block with codes of its own.
word __inf_dynamic
    with s in
        s @ 5 __inf_bits 257 + s @ 5 __inf_bits 1 + s @ 4 __inf_bits 4 +
        s @ __INF_LENS +
        with nlen ndist ncode lens in
            nlen @ 286 > ndist @ 30 > or if 0 ret end
            19 upto
                dup ncode @ < if s @ 3 __inf_bits else 0 end
                swap __inf_order cells lens @ + swap !
            end
            s @ s @ __INF_LCOUNT + s @ __INF_LSYM + lens @ 19 __inf_build if 0 ret end
            0
            with index in
                while index @ nlen @ ndist @ + < do
                    s @ 48 + @ if 0 ret end
                    s @ s @ __INF_LCOUNT + s @ __INF_LSYM + __inf_decode
                    dup 0 < if drop 0 ret end
                    dup 16 < if
                        index @ cells lens @ + swap ! index 1 +!
                    else
                        dup 16 == if
                            drop index @ 0 == if 0 ret end
                            index @ 1 - cells lens @ + @ s @ 2 __inf_bits 3 +
                        elif 17 == if
                            0 s @ 3 __inf_bits 3 +
                        else
                            0 s @ 7 __inf_bits 11 +
                        end
                        with len rep in
                            index @ rep @ + nlen @ ndist @ + > if 0 ret end
                            rep @ upto drop lens @ index @ cells + len @ ! index 1 +! end
                        end
                    end
                end
            end
            lens @ 256 cells + @ 0 == if 0 ret end
            s @ s @ __INF_LCOUNT + s @ __INF_LSYM + lens @ nlen @ __inf_build
            s @ __INF_LCOUNT + nlen @ __inf_check not if 0 ret end
            s @ s @ __INF_DCOUNT + s @ __INF_DSYM + lens @ nlen @ cells + ndist @ __inf_build
            s @ __INF_DCOUNT + ndist @ __inf_check not if 0 ret end
            s @ s @ __INF_LCOUNT + s @ __INF_LSYM + s @ __INF_DCOUNT + s @ __INF_DSYM + __inf_codes
        end
    end
end

#__inf_stored [* | s] -> [* | ok]
# A block stored as it is.
word __inf_stored
    with s in
        s @ 24 + 0 ! s @ 32 + 0 !
        s @ 16 + @ 4 + s @ 8 + @ > if 0 ret end
        s @ @ s @ 16 + @ +
        with p in
            p @ u16@ p @ 2 + u16@ 65535 bxor != if 0 ret end
            p @ u16@
            with n in
                s @ 16 + @ 4 + n @ + s @ 8 + @ > if 0 ret end
                s @ 40 + @ p @ 4 + n @ strbuf_append drop
                s @ 16 + n @ 4 + +!
            end
            1
        end
    end
end

#__inflate [*, addr | len] -> [*, out_addr, out_len, used | ok]
# Raw DEFLATE data decoded: the output (a new string; 0 0 when not ok)
# and how many input bytes it took (the last one whole).
word __inflate
    with a n in
        __INF_SIZE halloc dup __INF_SIZE memzero
        with s in
            s @ a @ ! s @ 8 + n @ !
            n @ 3 * 64 + strbuf_new s @ 40 + swap !
            begin
                s @ 1 __inf_bits s @ 2 __inf_bits
                with last type in
                    type @ 0 == if s @ __inf_stored
                    elif type @ 1 == if s @ __inf_fixed
                    elif type @ 2 == if s @ __inf_dynamic
                    else 0 end
                    s @ 48 + @ not and
                    not if
                        s @ 40 + @ strbuf_free s @ hfree 0 0 0 0 ret
                    end
                    last @ if break end
                end
            again
            s @ 40 + @ strbuf_detach s @ 16 + @ 1
            s @ hfree
        end
    end
end

#inflate [*, addr | len] -> [*, addr, len | ok]
# Raw DEFLATE data decoded, as a new string (free it with str_free); 0 0 0
# for data that is cut short or malformed.
word inflate
    __inflate nip
end

#zlib_decompress [*, addr | len] -> [*, addr, len | ok]
# zlib data (a two-byte header, DEFLATE data, the Adler-32 of the output)
# decoded, as inflate; data with a preset dictionary is refused.
word zlib_decompress
    with a n in
        n @ 6 < if 0 0 0 ret end
        a @ c@ a @ 1 + c@
        with cmf flg in
            cmf @ 15 band 8 != cmf @ 4 shr 7 > or
            cmf @ 8 shl flg @ + 31 % 0 != or flg @ 32 band or if 0 0 0 ret end
        end
        a @ 2 + n @ 2 - __inflate not if 2drop drop 0 0 0 ret end
        with oa on used in
            used @ 2 + 4 + n @ > if oa @ on @ str_free 0 0 0 ret end
            a @ used @ 2 + + be32@ oa @ on @ adler32 != if oa @ on @ str_free 0 0 0 ret end
            oa @ on @ 1
        end
    end
end

#__gz_member [*, sb, addr | len] -> [* | used]
# Decodes one gzip member onto sb: the bytes it took, or 0 when it is not
# a whole member or fails its checks.
word __gz_member
    with sb a n in
        n @ 18 < if 0 ret end
        a @ c@ 31 != a @ 1 + c@ 139 != or a @ 2 + c@ 8 != or if 0 ret end
        a @ 3 + c@ 10
        with flg i in
            flg @ 4 band if
                i @ 2 + n @ > if 0 ret end
                a @ i @ + u16@ 2 + i swap +!
            end
            flg @ 8 band if
                i @ n @ > if 0 ret end
                a @ i @ + n @ i @ - 0 index_of_byte dup 0 < if drop 0 ret end 1 + i swap +!
            end
            flg @ 16 band if
                i @ n @ > if 0 ret end
                a @ i @ + n @ i @ - 0 index_of_byte dup 0 < if drop 0 ret end 1 + i swap +!
            end
            flg @ 2 band if i 2 +! end
            i @ n @ > if 0 ret end
            a @ i @ + n @ i @ - __inflate not if 2drop drop 0 ret end
            with oa on used in
                i used @ +!
                i @ 8 + n @ > if oa @ on @ str_free 0 ret end
                a @ i @ + u32@ oa @ on @ crc32 !=
                a @ i @ + 4 + u32@ on @ 4294967295 band != or if oa @ on @ str_free 0 ret end
                sb @ oa @ on @ strbuf_append drop
                oa @ on @ str_free
                i @ 8 +
            end
        end
    end
end

#gunzip [*, addr | len] -> [*, addr, len | ok]
# gzip data (one member or more, one after another) decoded, as inflate.
word gunzip
    with a n in
        n @ 2 * 64 + strbuf_new 0
        with sb i in
            begin
                sb @ a @ i @ + n @ i @ - __gz_member
                dup 0 == if drop sb @ strbuf_free 0 0 0 ret end
                i swap +!
                i @ n @ >= if break end
            again
            sb @ strbuf_detach 1
        end
    end
end
