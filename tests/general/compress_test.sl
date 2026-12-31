# compress.sl: inflate, zlib_decompress and gunzip on stored, fixed and
# dynamic blocks, several gzip members, and broken data (cut, bad checks);
# deflate, zlib_compress and gzip, what they write read back.
import stdlib.sl
import strbuf.sl
import encoding.sl
import hash.sl
import compress.sl
import mt.sl
import lang/quot.sl

[*, name_addr:ptr, name_len:int, hex_addr:ptr, hex_len:int | xt:ptr] -> [*]
word t
    let xt in
        from_hex drop
        let ha hn in
            write_buf 58 putc 32 putc
            ha hn xt call
            dup puti 32 putc
            if 2dup crc32 putu 32 putc dup puti cr str_free else 2drop cr end
            ha hn str_free
        end
    end
end

global g_mt

[* | n:int] -> [* | r:int]
word below g_mt @ swap mt_randbelow end

# The bytes compressed in the three formats are read back as they were;
# prints how many deflate made of them.
[*, name_addr:ptr, name_len:int, addr:ptr | len:int] -> [*]
word back
    let na nn a n in
        na nn write_buf 32 putc n puti 58 putc
        a n deflate let c cn in 32 putc cn puti c cn inflate a n same c cn str_free end
        a n zlib_compress let c cn in c cn zlib_decompress a n same c cn str_free end
        a n gzip let c cn in c cn gunzip a n same c cn str_free end
        cr
    end
end

[*, addr:ptr, len:int, ok:bool, addr2:ptr | len2:int] -> [*]
word same
    let a n ok b bn in
        ok if a n b bn streq if " ok" else " DIFFERENT" end write_buf a n str_free else " does not decode" write_buf end
    end
end

# back for len bytes that the word makes from their index.
[*, name_addr:ptr, name_len:int, len:int | xt:Quot] -> [*]
word filled
    let na nn n xt in
        n 1 + halloc
        let b in n for i in b i + i xt qcall u8! end na nn b n back b hfree end
    end
end

# Text whose parts come again 1000 bytes later: a message that may look so far back is short.
# Its last four bytes are always the same, and one after another is a message too.
[*] -> [*]
word messages
    20 1000 * alloc 64 strbuf_new let p sb in
        20000 for i in p i + i 1000 % dup * 7 / 255 band u8! end
        8 16 range bits in
            sb strbuf_reset p 20000 bits _deflate_message drop
            bits puti ": " write_buf sb strbuf_len puti
            sb strbuf_data sb strbuf_len + 4 - u32@ 0xffff0000 == if " " else " a wrong end " end write_buf
            sb strbuf_str 20000 _inflate_message let text:str ok in
                ok 1 == and-if text p 20000 streq end if "same" else "different" end write_buf " " write_buf
                text str_free
            end
            sb strbuf_str 19999 _inflate_message puti 2drop cr
        end
        # (one that says it is the last is none for this: what follows is read on)
        sb strbuf_reset "\x4b\x04\x00" strbuf_append "\x4b\x04\x00" strbuf_append "\x00\x00\x00\xff\xff" strbuf_append strbuf_str 100 _inflate_message puti " " write_buf 2dup puts str_free
        "\x4a\x4c\x4a\x06\x00" 100 _inflate_message puti cr 2drop
        "" 100 _inflate_message puti cr 2drop
        p 20000 free sb strbuf_free
    end
end

word main
    "raw stored" "010e00f1ff68656c6c6f2c2073746f7265640a" &inflate t
    "raw fixed" "4b4c4a4e44425c00" &inflate t
    "raw dynamic" "0bc94855282ccd4cce56482aca2fcf5348cbaf50c82acd2d2856c82f4b2d5228014ae72456552aa4e4a7eb29848c2a1e553caa7854f1a8e251c5c34b716a5e0a1700" &inflate t
    "zlib" "789c0bc94855282ccd4cce56482aca2fcf5348cbaf50c82acd2d2856c82f4b2d5228014ae72456552aa4e4a7eb29848c2a1e553caa7854f1a8e251c5c34b716a5e0a1700a4b48778" &zlib_decompress t
    "zlib random" "78da012c01d3fe3c978b215eea9a79a094109b03e8d678428d3b31feb7788ad68c7965a3dc263ba226deed8563bd03abc61028c2f5970a4dc707d2dd447998b8ebe063b6c9eb6d65bacd9371f6ef22e05d1809227e3742f7ac6fc7a0da4d6b81d5629259889568953be756aeeaed07db47fd9babb229b2dc53f68ae792911ab6a736a2d4fc9244481f107bdaa3fd7b1658cc1169e526054b6dc46adf1e0b9a9dc20b60b796548de1ecfb47813cff094f01131b998908f232f8684a9c4327b00afade56505cf523e5dc606075de8562a4dd98ae8f1a9ef9f0cf81456ea2b8b73cef4d6ffa42854d8c5602c96afc945005609d96a1220fa2a055775aadea5a9bb447bc7d05960ff4ad05f65e40a0744c9799512d5d2f50c25ed898434cc9601ac5d006f891afbc214f8038a7cd443d532fad6fa6367a9982" &zlib_decompress t
    # gunzip_most: exactly as many bytes as there are, one less, and stored ones
    "1f8b08000000000002ff4b4c1c05a360140c77000003da389ae8030000" from_hex drop let a:str in
        a 1000 gunzip_most puti space dup puti space str_free
        a 999 gunzip_most puti space 2drop
        a 0 gunzip_most puti space 2drop
        a str_free
    end
    "1f8b08000000000002ff4bcb2c2a2ee102002ab34ac7060000001f8b08000000000002ff2b4e4dcecf4be102007ec00f0607000000" from_hex drop let a:str in
        a 13 gunzip_most puti space str_free a 12 gunzip_most puti cr 2drop a str_free
    end
    "gzip two members" "1f8b08000000000002ff4bcb2c2a2ee102002ab34ac7060000001f8b08000000000002ff2b4e4dcecf4be102007ec00f0607000000" &gunzip t
    "gzip empty" "1f8b08000000000002ff03000000000000000000" &gunzip t
    "zlib bad adler" "789c0bc94855282ccd4cce56482aca2fcf5348cbaf50c82acd2d2856c82f4b2d5228014ae72456552aa4e4a7eb29848c2a1e553caa7854f1a8e251c5c34b716a5e0a1700a4b48779" &zlib_decompress t
    "gzip bad crc" "1f8b08000000000002ff0bc94855282ccd4cce56482aca2fcf5348cbaf50c82acd2d2856c82f4b2d5228014ae72456552aa4e4a7eb29848c2a1e553caa7854f1a8e251c5c34b716a5e0a17005994a4a80c070000" &gunzip t
    "raw cut" "0bc94855282ccd4cce56482aca2fcf5348cbaf50c82acd2d2856c82f4b2d5228014ae72456552aa4e4a7eb29848c2a1e553caa7854f1a8e251c5c34b71" &inflate t
    "raw btype 3" "0700" &inflate t
    "empty" "" back
    "one" "a" back
    "fixed" "abcabcabcabcabc" back
    "text" "to be or not to be, that is the question: whether to be the be-all or not to be the end-all of it, that is not the question to be asked" back
    "run" 100000 q( drop 7 ) filled
    "longest match and one" 259 q( drop 7 ) filled
    "every byte" 256 q( 0 + ) filled
    "far" 70000 q( dup 32768 % 251 % swap 32768 / + 255 band ) filled
    12345 mt_new g_mt!
    "random, stored in several blocks" 200000 q( drop 256 below ) filled
    "few values" 100000 q( drop 5 below dup * ) filled
    # (code lengths that would be longer than 15 bits)
    "skewed" 150000 q( drop 0 while 2 below 0 == over 40 < and do 1 + end ) filled
    messages
    g_mt @ mt_free
    0
end
