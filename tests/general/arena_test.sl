import stdlib.sl
import arena.sl

# The bump allocator: alignment, growth into new chunks, an allocation
# larger than a chunk, string copies, cleared memory, aligned allocations,
# mark / release, reset and free (the leak check sees every chunk go).

#sp [*] -> [*]
word sp 32 putc end

word main
    100 arena_new                               # rounded up to one page
    dup arena_chunks puti cr                    # 1
    dup 1 arena_alloc with a in
        dup 3 arena_alloc a @ - puti sp         # 8: rounded up to 8 bytes
        dup 8 arena_alloc 7 band puti cr        # 0
    end
    # fill the first chunk: a second one starts
    0 while dup 110 < do swap dup 40 arena_alloc 40 'x' memset_bytes swap 1 + end drop
    dup arena_chunks puti cr                    # 2
    # larger than a chunk: a chunk of its own
    dup 10000 arena_alloc dup 10000 'y' memset_bytes 9999 + c@ puti sp
    dup arena_chunks puti cr                    # 121 3
    dup "hello" arena_strdup 2dup write_buf sp + c@ puti cr   # hello 0
    dup 64 arena_zalloc 0 swap 8 for dup @ rot + swap 8 + end drop puti cr   # 0
    dup 1 arena_alloc drop
    dup 24 64 arena_alloc_aligned 63 band puti sp
    dup 8 4096 arena_alloc_aligned 4095 band puti cr     # 0 0 (the second needs a new chunk)
    # mark, allocate a lot, release
    dup arena_mark with m in
        0 while dup 300 < do swap dup 100 arena_alloc drop swap 1 + end drop
        dup arena_chunks puti sp                # 11
        dup m @ arena_release
        dup arena_chunks puti sp                # 4: as at the mark
        dup arena_mark m @ == puti cr           # 1
    end
    dup 8 arena_alloc 42 !
    arena_reset
    dup arena_chunks puti sp                    # 1
    dup 8 arena_alloc over 32 + == puti cr      # 1: from the start again
    arena_free

    # many small strings in a 64 KiB arena
    65536 arena_new
    0 while dup 5000 < do swap dup "abcdefgh" arena_strdup 2drop swap 1 + end drop
    dup arena_chunks puti cr                    # 2
    arena_free

    # chunks from the heap: growth, a large allocation, mark / release,
    # reset (every block back to the heap: the leak check)
    100 arena_new_heap
    dup arena_chunks puti sp                    # 1
    dup 64 arena_alloc 7 band puti sp           # 0
    dup arena_mark with m in
        0 while dup 20 < do swap dup 24 arena_alloc 24 'z' memset_bytes swap 1 + end drop
        dup 5000 arena_alloc dup 5000 'w' memset_bytes 4999 + c@ puti sp    # 119
        dup arena_chunks puti sp                # 7
        dup m @ arena_release
        dup arena_chunks puti sp                # 1
    end
    dup 16 arena_alloc drop
    arena_reset
    dup arena_chunks puti cr                    # 1
    arena_free

    # sizes below 0 or too large: 0, the arena as it was; lengths below 0
    # copy and set nothing
    4096 arena_new
    dup 16 arena_alloc drop
    dup arena_mark
    over -64 arena_alloc puti sp                # 0
    over arena_mark == puti sp                  # 1
    dup 4611686018427387905 arena_alloc puti sp # 0
    "abc" drop 0 -1 memcpy nip puti sp          # -1
    "abc" drop dup -5 memmove
    "abc" drop -1 65 memset_bytes
    "abc" puts
    arena_free
    0
end
