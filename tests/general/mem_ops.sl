import stdlib.sl

# The block memory words: memcpy copies exactly len bytes, memmove handles
# overlapping regions in both directions, memcmp / memeq compare as unsigned
# bytes, memset_bytes / memzero fill.

#show [*, addr | len] -> [*]
word show write_buf cr end

word main
    64 alloc with buf in
        buf @ 16 'x' memset_bytes
        buf @ "ab" memcpy show            # ab
        buf @ 4 show                      # abxx: nothing past len is written
        buf @ 2 + "" memcpy 2drop
        buf @ 4 show                      # abxx: an empty copy writes nothing

        # memmove: the destination above the source (copied backwards) ...
        buf @ "0123456789" memcpy 2drop
        buf @ 2 + buf @ 6 memmove
        buf @ 10 show                     # 0101234589
        # ... and below it (copied forwards)
        buf @ "0123456789" memcpy 2drop
        buf @ buf @ 3 + 7 memmove
        buf @ 10 show                     # 3456789789
        buf @ 1 + buf @ 1 + 5 memmove     # the same region
        buf @ 10 show

        "abc" drop "abd" drop 3 memcmp puti cr        # -1
        "abd" drop "abc" drop 3 memcmp puti cr        # 1
        "abc" drop "abd" drop 2 memcmp puti cr        # 0
        "abc" drop "xyz" drop 0 memcmp puti cr        # 0
        buf @ 32 + 255 c! buf @ 33 + 1 c!
        buf @ 32 + buf @ 33 + 1 memcmp puti cr        # 254: bytes are unsigned
        "hello" drop "hello" drop 5 memeq puti cr     # 1
        "hello" drop "hellO" drop 5 memeq puti cr     # 0

        buf @ 8 memzero
        buf @ 8 + c@ puti cr              # 56 ('8' is untouched)
        0 0 8 for buf @ r@ 1 - + c@ + end puti cr     # 0
        buf @ 64 free
    end

    # a large fill and copy
    100000 alloc 100000 alloc with a b in
        a @ 100000 7 memset_bytes
        b @ a @ 100000 memcpy 2drop
        a @ b @ 100000 memeq puti cr                  # 1
        b @ 99999 + 8 c!
        a @ b @ 100000 memcmp puti cr                 # -1
        b @ 99999 + c@ puti cr                        # 8
        a @ 100000 free b @ 100000 free
    end
    0
end
