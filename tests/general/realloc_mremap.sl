import ../../stdlib/stdlib.sl

# realloc keeps the first bytes, zeroes the new ones, in place or moved, for growth, shrinking and
# a block of 0 bytes; the 64 MiB block is resized without copying it (a copy of 64 MiB in
# memcpy, twice, is what the old one did).

word main
    4096 alloc dup 11 ! dup 4088 + 22 !
    4096 8192 realloc
    dup @ puti 32 putc dup 4088 + @ puti 32 putc dup 8184 + @ puti cr     # 11 22 0
    8192 100 realloc
    dup @ puti cr                                                         # 11
    100 4096 realloc dup @ puti 32 putc dup 4088 + @ puti cr              # 11 0
    4096 free
    0 0 4096 realloc dup 4088 + @ puti 32 putc 4096 free 0 puti cr        # 0 0
    67108864 alloc dup 5 ! dup 67108856 + 6 !
    67108864 134217728 realloc dup @ puti 32 putc dup 67108856 + @ puti 32 putc dup 134217720 + @ puti cr  # 5 6 0
    134217728 free
    0
end
