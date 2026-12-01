# arena - a bump allocator: many allocations, freed all at once
#
#   65536 arena_new                     # chunks of 64 KiB
#   dup 100 arena_alloc ...             # 100 bytes (8-byte aligned)
#   dup "text" arena_strdup ...         # a NUL-terminated copy in the arena
#   dup arena_mark >r ...  dup r> arena_release     # undo the allocations since the mark
#   arena_reset                         # forget everything, keep the first chunk
#   arena_free                          # give all the memory back
#
# arena_alloc only moves a pointer, so it is much cheaper than halloc, and
# nothing is freed one by one: arena_reset and arena_free drop every
# allocation at once.  When a chunk is full the arena maps a new one (an
# allocation larger than the chunk size gets a chunk of its own); the
# chunks are mmap'ed and unmapped by reset and free.  Memory from
# arena_alloc is not cleared after a reset (arena_zalloc clears it).
#
# The arena's header lives in its first chunk.  Chunk layout:
#   [chunk + 0]   the previous chunk (0 for the first)
#   [chunk + 8]   chunk size in bytes
# Arena header (at first chunk + 16):
#   [ar + 0]   the chunk allocations come from
#   [ar + 8]   next free address in it
#   [ar + 16]  end of that chunk
#   [ar + 24]  size of new chunks
# The first allocation starts at first chunk + 48.

import stdlib.sl

#arena_new [* | chunk_size] -> [* | arena]
# An arena mapping chunks of chunk_size bytes (rounded up to whole 4096-byte
# pages).
word arena_new
    4096 max 4095 + -4096 band
    with cs in
        cs @ alloc
        dup 0 !
        dup 8 + cs @ !
        dup 16 + over !
        dup 24 + over 48 + !
        dup 32 + over cs @ + !
        dup 40 + cs @ !
        16 +
    end
end

#__arena_grow [*, arena | size] -> [*]
# Starts a new chunk with room for size bytes.
word __arena_grow
    with a n in
        n @ 16 + a @ 24 + @ max 4095 + -4096 band with cs in
            cs @ alloc
            dup a @ @ !
            dup 8 + cs @ !
            a @ over !
            a @ 8 + over 16 + !
            a @ 16 + swap cs @ + !
        end
    end
end

#arena_alloc [*, arena | size] -> [* | addr]
# size bytes, 8-byte aligned; their contents are undefined.
word arena_alloc
    with a n in
        n @ 7 + -8 band n swap !
        a @ 8 + @ n @ + a @ 16 + @ u> if
            a @ n @ __arena_grow
        end
        a @ 8 + @
        a @ 8 + over n @ + !
    end
end

#arena_alloc_aligned [*, arena, size | align] -> [* | addr]
# size bytes at an address that is a multiple of align (a power of two).
word arena_alloc_aligned
    with a n al in
        a @ 8 + @ al @ 1 - + al @ neg band
        dup n @ + a @ 16 + @ u> if
            drop
            a @ n @ al @ + __arena_grow
            a @ 8 + @ al @ 1 - + al @ neg band
        end
        a @ 8 + over n @ + 7 + -8 band !
    end
end

#arena_zalloc [*, arena | size] -> [* | addr]
# size bytes, 8-byte aligned, cleared to 0.
word arena_zalloc
    dup >r arena_alloc dup r> memzero
end

#arena_strdup [*, arena, addr | len] -> [*, addr | len]
# A NUL-terminated copy of the string in the arena.
word arena_strdup
    with a p n in
        a @ n @ 1 + arena_alloc
        dup p @ n @ memcpy + 0 c!
        n @
    end
end

#arena_mark [* | arena] -> [* | mark]
# The arena's current position, for arena_release.
word arena_mark 8 + @ end

#arena_release [*, arena | mark] -> [*]
# Frees everything allocated since arena_mark gave mark (on this arena,
# after the last reset), unmapping the chunks started since.
word arena_release
    with a m in
        begin
            a @ @ m @ u<= m @ a @ 16 + @ u<= and if break end
            a @ @ dup @ swap dup 8 + @ free
            dup a @ swap !
            dup 8 + @ + a @ 16 + swap !
        again
        a @ 8 + m @ !
    end
end

#arena_reset [* | arena] -> [* | arena]
# Frees every allocation, unmapping all chunks but the first.
word arena_reset
    with a in
        a @ @
        while dup a @ 16 - != do
            dup @ swap dup 8 + @ free
        end
        a @ swap !
        a @ 8 + a @ 32 + !
        a @ 16 + a @ 16 - dup 8 + @ + !
        a @
    end
end

#arena_free [* | arena] -> [*]
# Unmaps all of the arena's memory.
word arena_free
    arena_reset
    16 - dup 8 + @ free
end

#arena_chunks [* | arena] -> [* | n]
# The number of chunks the arena holds now.
word arena_chunks
    @ 0 swap
    while dup 0 != do @ swap 1 + swap end
    drop
end
