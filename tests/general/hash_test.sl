import stdlib.sl
import hash.sl

# FNV-1a 64, CRC-32, SHA-256, SHA-1 and SipHash-2-4 against known vectors, the
# streaming forms against the one-shot ones, and the byte-order helpers.

#show_sha [*, addr | len] -> [*]
# Prints the SHA-256 of a string in hex.
word show_sha
    64 alloc with out in
        out @ sha256_hex puts
        out @ 64 free
    end
end

#show_sha1 [*, addr | len] -> [*]
# Prints the SHA-1 of a string in hex.
word show_sha1
    40 alloc with out in
        out @ sha1_hex puts
        out @ 40 free
    end
end

#sha_chunks [*, addr, len | chunk] -> [*]
# Hashes a string fed in pieces of `chunk` bytes and prints the digest.
word sha_chunks
    SHA256_CTX_SIZE alloc 96 alloc
    with p n chunk ctx out in
        ctx @ sha256_init drop
        while n @ 0 > do
            chunk @ n @ min with k in
                ctx @ p @ k @ sha256_update drop
                p p @ k @ + !
                n n @ k @ - !
            end
        end
        ctx @ out @ sha256_final
        out @ 32 out @ 32 + hex_encode puts
        ctx @ SHA256_CTX_SIZE free out @ 96 free
    end
end

#show_sip [* | n] -> [*]
# SipHash-2-4 of the bytes 0 .. n-1 with the key 00 01 .. 0f.
word show_sip
    64 alloc with n buf in
        0 while dup n @ < do buf @ over + over c! 1 + end drop
        0x0706050403020100 0x0f0e0d0c0b0a0908 buf @ n @ siphash24 putu cr
        buf @ 64 free
    end
end

word main
    "" fnv1a64 putu cr
    "a" fnv1a64 putu cr
    "foobar" fnv1a64 putu cr
    "hello world" fnv1a64 putu cr
    FNV1A64_INIT "hello " fnv1a64_update "world" fnv1a64_update putu cr

    "" crc32 putu cr
    "a" crc32 putu cr
    "123456789" crc32 putu cr
    "The quick brown fox jumps over the lazy dog" crc32 putu cr
    0 "1234" crc32_update "56789" crc32_update putu cr

    "" show_sha
    "abc" show_sha
    "abcdbcdecdefdefgefghfghighijhijkijkljklmklmnlmnomnopnopq" show_sha

    # a million 'a's, fed 1000 at a time
    1000 alloc with a in
        a @ 1000 'a' memset_bytes
        SHA256_CTX_SIZE alloc sha256_init
        1000 for a @ 1000 sha256_update end
        32 alloc with ctx d in
            ctx @ d @ sha256_final
            d @ 32 64 alloc hex_encode 2dup puts drop 64 free
            ctx @ SHA256_CTX_SIZE free d @ 32 free
        end
        a @ 1000 free
    end

    # 1000 bytes (i*7+3) mod 256 in uneven pieces: the same digest each time
    1000 alloc with d in
        0 while dup 1000 < do d @ over + over 7 * 3 + c! 1 + end drop
        d @ 1000 1000 sha_chunks
        d @ 1000 1 sha_chunks
        d @ 1000 63 sha_chunks
        d @ 1000 65 sha_chunks
        d @ 1000 free
    end

    # lengths around the padding boundaries
    128 alloc with x in
        x @ 128 'x' memset_bytes
        x @ 55 show_sha x @ 56 show_sha x @ 63 show_sha x @ 64 show_sha
        x @ 65 show_sha x @ 119 show_sha x @ 120 show_sha
        x @ 128 free
    end

    "" show_sha1
    "abc" show_sha1
    "abcdbcdecdefdefgefghfghighijhijkijkljklmklmnlmnomnopnopq" show_sha1
    128 alloc with x in
        x @ 128 'x' memset_bytes
        x @ 55 show_sha1 x @ 56 show_sha1 x @ 64 show_sha1 x @ 119 show_sha1
        x @ 128 free
    end
    1000 alloc with a in
        a @ 1000 'a' memset_bytes
        SHA1_CTX_SIZE alloc sha1_init
        1000 for a @ 1000 sha1_update end
        20 alloc with ctx d in
            ctx @ d @ sha1_final
            d @ 20 40 alloc hex_encode 2dup puts drop 40 free
            ctx @ SHA1_CTX_SIZE free d @ 20 free
        end
        a @ 1000 free
    end

    0 show_sip 1 show_sip 7 show_sip 8 show_sip 9 show_sip 15 show_sip 16 show_sip 63 show_sip

    16 alloc with b in
        b @ 0x01020304 be32!
        b @ c@ puti cr b @ 3 + c@ puti cr
        b @ be32@ puti cr
        b @ 8 + 0x0102030405060708 be64!
        b @ 8 + c@ puti cr b @ 15 + c@ puti cr
        b @ 8 + be64@ 0x0102030405060708 == puti cr
        b @ 0xdeadbeef be32! b @ be32@ putu cr
        b @ 16 free
    end
    0
end
