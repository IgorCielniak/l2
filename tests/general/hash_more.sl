import stdlib.sl
import hash.sl

# CRC-32C, xxHash64 and SHA-512 against known vectors, and SHA-512 in pieces.

#show_sha512 [*, addr | len] -> [*]
word show_sha512
    128 alloc with out in
        out @ sha512_hex puts
        out @ 128 free
    end
end

word main
    "" crc32c putu cr
    "123456789" crc32c putu cr
    "a" crc32c putu cr
    0 "1234" crc32c_update "56789" crc32c_update putu cr
    "" xxh64 putu cr
    "abc" xxh64 putu cr
    "Nobody inspects the spammish repetition" xxh64 putu cr
    "" show_sha512
    "abc" show_sha512
    "abcdefghbcdefghicdefghijdefghijkefghijklfghijklmghijklmnhijklmnoijklmnopjklmnopqklmnopqrlmnopqrsmnopqrstnopqrstu" show_sha512
    # one million 'a's in 1000-byte pieces
    SHA512_CTX_SIZE alloc 1000 alloc 64 alloc
    with ctx buf dg in
        buf @ 1000 97 memset drop
        ctx @ sha512_init drop
        1000 for ctx @ buf @ 1000 sha512_update drop end
        ctx @ dg @ sha512_final
        dg @ 64 128 alloc dup >r hex_encode puts
        r> 128 free
        dg @ 64 free buf @ 1000 free ctx @ SHA512_CTX_SIZE free
    end
    # every length 0..129 (the length as the seed), xored; and a seed
    256 alloc 0 0
    with buf acc i in
        200 for buf @ i @ + i @ 7 * 3 + 255 band c! i i @ 1 + ! end
        0 i swap !
        130 for
            i @ buf @ i @ xxh64_seed acc @ bxor acc swap !
            i i @ 1 + !
        end
        acc @ putu cr
        200 for buf @ 200 r@ - + 200 r@ - 255 band c! end
        12345 buf @ 200 xxh64_seed putu cr
        buf @ 256 free
    end
    0
end
