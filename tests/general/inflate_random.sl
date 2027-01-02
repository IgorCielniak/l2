# compress.sl: random data packed, then cut short or with a bit turned: the same results
# (as a hash) as from the decoder that takes one symbol after another.
import stdlib.sl
import str.sl
import compress.sl
import hash.sl

global g_seed
global g_hash

[* | n:int] -> [* | k:int]
word random g_seed @ 1103515245 * 12345 + 0x7fffffff band g_seed! g_seed @ 12 shr swap % end

[* | x:int] -> [*]
word note g_hash @ 31 * + 0xffffffffffffff band g_hash! end

# So many bytes: of few or many kinds, with pieces that come again.
[*, n:int | kinds:int] -> [* | own addr:ptr]
word some-bytes
    let n kinds in
        n 1 + halloc let d:ptr in
            n for i in
                i 40 > and-if 9 random 0 == end if
                    d i 40 random - 1 - + u8@
                else kinds random kinds random * kinds / 65 + 255 band end
                d i + swap u8!
            end
            d
        end
    end
end

[*, addr:ptr | len:int] -> [*]
word try
    zlib_decompress let o:ptr n ok in
        ok note n note
        ok if o n crc32 note o n str_free end
    end
end

[*] -> [* | int]
word main
    1 g_seed!
    _unzlib_new 30000 halloc let d:ptr room:ptr in
        300 for round in
            round 30 * 1 + random let n in
                n 1 200 random + some-bytes let b:ptr in
                    b n zlib_compress let z:str in
                        z try
                        room 30000 0 memset_bytes
                        d z room n _unzlib note note room n crc32 note
                        room 30000 0 memset_bytes
                        d z room n 2 / dup >r _unzlib_first note room r> crc32 note
                        6 for
                            z nip random z drop + let p:ptr in
                                p u8@ let was in
                                    p was 1 8 random shl bxor u8! z try
                                    p was u8!
                                end
                            end
                            z drop z nip random try
                        end
                        z str_free
                    end
                    b hfree
                end
            end
            round 100 % 99 == if g_hash @ puti cr end
        end
        room hfree d _unzlib_free
    end
    0
end
