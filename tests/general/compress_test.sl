# compress.sl: inflate, zlib_decompress and gunzip on stored, fixed and
# dynamic blocks, several gzip members, and broken data (cut, bad checks).
import stdlib.sl
import strbuf.sl
import encoding.sl
import hash.sl
import compress.sl

#t [*, name_addr, name_len, hex_addr, hex_len | xt] -> [*]
word t
    with xt in
        from_hex drop
        with ha hn in
            write_buf 58 putc 32 putc
            ha @ hn @ xt @ call
            dup puti 32 putc
            if 2dup crc32 putu 32 putc dup puti cr str_free else 2drop cr end
            ha @ hn @ str_free
        end
    end
end

word main
    "raw stored" "010e00f1ff68656c6c6f2c2073746f7265640a" &inflate t
    "raw fixed" "4b4c4a4e44425c00" &inflate t
    "raw dynamic" "0bc94855282ccd4cce56482aca2fcf5348cbaf50c82acd2d2856c82f4b2d5228014ae72456552aa4e4a7eb29848c2a1e553caa7854f1a8e251c5c34b716a5e0a1700" &inflate t
    "zlib" "789c0bc94855282ccd4cce56482aca2fcf5348cbaf50c82acd2d2856c82f4b2d5228014ae72456552aa4e4a7eb29848c2a1e553caa7854f1a8e251c5c34b716a5e0a1700a4b48778" &zlib_decompress t
    "zlib random" "78da012c01d3fe3c978b215eea9a79a094109b03e8d678428d3b31feb7788ad68c7965a3dc263ba226deed8563bd03abc61028c2f5970a4dc707d2dd447998b8ebe063b6c9eb6d65bacd9371f6ef22e05d1809227e3742f7ac6fc7a0da4d6b81d5629259889568953be756aeeaed07db47fd9babb229b2dc53f68ae792911ab6a736a2d4fc9244481f107bdaa3fd7b1658cc1169e526054b6dc46adf1e0b9a9dc20b60b796548de1ecfb47813cff094f01131b998908f232f8684a9c4327b00afade56505cf523e5dc606075de8562a4dd98ae8f1a9ef9f0cf81456ea2b8b73cef4d6ffa42854d8c5602c96afc945005609d96a1220fa2a055775aadea5a9bb447bc7d05960ff4ad05f65e40a0744c9799512d5d2f50c25ed898434cc9601ac5d006f891afbc214f8038a7cd443d532fad6fa6367a9982" &zlib_decompress t
    "gzip two members" "1f8b08000000000002ff4bcb2c2a2ee102002ab34ac7060000001f8b08000000000002ff2b4e4dcecf4be102007ec00f0607000000" &gunzip t
    "gzip empty" "1f8b08000000000002ff03000000000000000000" &gunzip t
    "zlib bad adler" "789c0bc94855282ccd4cce56482aca2fcf5348cbaf50c82acd2d2856c82f4b2d5228014ae72456552aa4e4a7eb29848c2a1e553caa7854f1a8e251c5c34b716a5e0a1700a4b48779" &zlib_decompress t
    "gzip bad crc" "1f8b08000000000002ff0bc94855282ccd4cce56482aca2fcf5348cbaf50c82acd2d2856c82f4b2d5228014ae72456552aa4e4a7eb29848c2a1e553caa7854f1a8e251c5c34b716a5e0a17005994a4a80c070000" &gunzip t
    "raw cut" "0bc94855282ccd4cce56482aca2fcf5348cbaf50c82acd2d2856c82f4b2d5228014ae72456552aa4e4a7eb29848c2a1e553caa7854f1a8e251c5c34b71" &inflate t
    "raw btype 3" "0700" &inflate t
    0
end
