import stdlib.sl
import arena.sl

# The bump allocator: alignment, growth into new chunks, an allocation
# larger than a chunk, string copies, cleared memory, aligned allocations,
# mark / release, reset and free (the leak check sees every chunk go).

[* | ar:ptr] -> [* | n:int]
word in-scope arena-scope-in arena_current 8 arena_alloc dup 7 ! @ ret end end

word main
    100 arena_new                               # rounded up to one page
    dup arena_chunks puti cr                    # 1
    dup 1 arena_alloc let a in
        dup 3 arena_alloc a - puti space      # 8: rounded up to 8 bytes
        dup 8 arena_alloc 7 band puti cr        # 0
    end
    # fill the first chunk: a second one starts
    0 while dup 110 < do swap dup 40 arena_alloc 40 'x' memset_bytes swap 1 + end drop
    dup arena_chunks puti cr                    # 2
    # larger than a chunk: a chunk of its own
    dup 10000 arena_alloc dup 10000 'y' memset_bytes 9999 + u8@ puti space
    dup arena_chunks puti cr                    # 121 3
    dup "hello" arena_strdup 2dup write_buf space + u8@ puti cr  # hello 0
    dup 64 arena_zalloc 0 swap 8 for dup @ rot + swap 8 + end drop puti cr   # 0
    dup 1 arena_alloc drop
    dup 24 64 arena_alloc_aligned 63 band puti space
    dup 8 4096 arena_alloc_aligned 4095 band puti cr     # 0 0 (the second needs a new chunk)
    # mark, allocate a lot, release
    dup arena_mark let m in
        0 while dup 300 < do swap dup 100 arena_alloc drop swap 1 + end drop
        dup arena_chunks puti space             # 4: each twice the last
        dup m arena_release
        dup arena_chunks puti space             # 3: as at the mark
        dup arena_mark m == puti cr           # 1
    end
    dup 8 arena_alloc 42 !
    arena_reset
    dup arena_chunks puti space                 # 1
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
    dup arena_chunks puti space                 # 1
    dup 64 arena_alloc 7 band puti space        # 0
    dup arena_mark let m in
        0 while dup 20 < do swap dup 24 arena_alloc 24 'z' memset_bytes swap 1 + end drop
        dup 5000 arena_alloc dup 5000 'w' memset_bytes 4999 + u8@ puti space   # 119
        dup arena_chunks puti space             # 4
        dup m arena_release
        dup arena_chunks puti space             # 1
    end
    dup 16 arena_alloc drop
    arena_reset
    dup arena_chunks puti cr                    # 1
    arena_free

    # the chunk a freed arena leaves for the next one: as large as asked for,
    # and cleared memory is cleared, whoever had it before
    0 200 for i in
        8192 arena_new let ar in
            ar i 997 * arena_zalloc let p in
                i if p u8@ + p i 997 * + 1 - u8@ + p i 997 * 255 memset_bytes end
            end
            ar arena_free
        end
    end
    puti cr                                     # 0

    # sizes below 0 or too large: 0, the arena as it was; lengths below 0
    # copy and set nothing
    4096 arena_new
    dup 16 arena_alloc drop
    dup arena_mark
    over -64 arena_alloc as int puti space             # 0
    over arena_mark == puti space               # 1
    dup 4611686018427387905 arena_alloc as int puti space # 0
    "abc" drop 0 as ptr -1 memcpy nip puti space       # -1
    "abc" drop dup -5 memmove
    "abc" drop -1 65 memset_bytes
    "abc" puts
    arena_free

    # arena-scope-in: the current one while its body runs, whatever way it is left, and
    # still there after it
    4096 arena_new_heap let ar in
        arena-scope
            arena_current let outer in
                ar in-scope puti space                   # 7
                arena_current outer == puti space        # 1
            end
        end
        ar arena-scope-in arena_current ar == puti space arena-scope arena_current ar != puti space end end   # 1 1
        arena_current as int puti space              # 0
        ar arena_chunks 0 > puti cr                  # 1
        ar arena_reset arena_free
    end
    0
end
