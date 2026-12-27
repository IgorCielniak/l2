# arena - a bump allocator: many allocations, freed all at once
#
#   65536 arena_new                     # chunks of 64 KiB
#   1024 arena_new_heap                 # chunks of 1 KiB from hma.sl's heap
#   dup 100 arena_alloc ...             # 100 bytes (8-byte aligned)
#   dup "text" arena_strdup ...         # a NUL-terminated copy in the arena
#   dup arena_mark >r ...  dup r> arena_release     # undo the allocations since the mark
#   arena_reset                         # forget everything, keep the first chunk
#   arena_free                          # give all the memory back
#
#   arena-scope ... end                 # a block with an arena of its own
#   q( ... ) arena_quot                 # the same for a quotation
#
# arena_alloc only moves a pointer, so it is much cheaper than halloc, and
# nothing is freed one by one: arena_reset and arena_free drop every
# allocation at once.  When a chunk is full the arena maps a new one (an
# allocation larger than the chunk size gets a chunk of its own); the
# chunks are mmap'ed and unmapped by reset and free.  Memory from
# arena_alloc is not cleared after a reset (arena_zalloc clears it).
#
# arena_new_heap's arena takes its chunks from hma.sl's heap (halloc)
# instead: a small arena then costs no system call, but it is no more
# safe to use from several threads than the heap is.
#
# The arena's header lives in its first chunk.  Chunk layout:
#   [chunk + 0]   the previous chunk (0 for the first)
#   [chunk + 8]   chunk size in bytes, + 1 for a chunk from the heap
# Arena header (at first chunk + 16):
#   [ar + 0]   the chunk allocations come from
#   [ar + 8]   next free address in it
#   [ar + 16]  end of that chunk
#   [ar + 24]  size of new chunks
# The first allocation starts at first chunk + 48.
#
# `arena-scope BODY end` (a block of the language, which needs this file)
# runs BODY with an arena of its own: arena_current is it, and it is freed
# where the block is left (its end, ret, break, continue, or a throw that
# leaves it: see defer, which this is built on).  Scopes nest, the inner
# one current until it ends.  `1 arena_redirect` in one makes alloc,
# free and realloc (mem.sl) take the arena's memory until the scope ends,
# and in the scopes inside it: alloc's memory is the arena's (zeroed, 8-byte
# aligned), free of it does nothing, realloc of it copies.  Only for code
# whose alloc'd memory is not kept past the scope: map_alloc, map_free and
# map_realloc are not taken (blk.sl's large blocks, threads.sl's,
# async.sl's and gen.sl's stacks and records use them).  The scope's record
# is in its arena (thread block cell 32 the innermost; each async task has
# its own):
#   [rec + 0]   the scope around it (0 for none)
#   [rec + 8]   its arena
#   [rec + 16]  alloc's, free's and realloc's words when it takes them, else 0

import stdlib.sl
import hma.sl
import blk.sl
import quot.sl

#__arena_chunk [*, heap:flag | size:int] -> [* | chunk:ptr]
# A chunk of size bytes (a multiple of 16), from the heap or mapped, its
# size recorded; 0 when there is no memory for it.
word __arena_chunk
    swap if
        dup try_halloc dup 0 < if 2drop 0 ret end
        tuck 8 + swap 1 + !
    else
        dup try_alloc dup 0 < if 2drop 0 ret end
        tuck 8 + swap !
    end
end

#__arena_chunk_size [* | chunk:ptr] -> [* | size:int]
# A chunk's size in bytes.
word __arena_chunk_size 8 + @ -2 band end

#__arena_chunk_free [* | chunk:ptr] -> [*]
# Gives a chunk back to the heap or unmaps it.
word __arena_chunk_free
    dup 8 + @ dup 1 band if drop hfree else free end
end

#__arena_new [*, heap:flag | chunk_size:int] -> [* | arena:ptr]
# An arena whose chunks are of chunk_size bytes at least; 0 when there is
# no memory for it.
word __arena_new
    with h cs in
        h @ if cs @ 64 max 15 + -16 band else cs @ 4096 max 4095 + -4096 band end
        cs swap !
        h @ cs @ __arena_chunk
        dup 0 == if ret end
        dup 0 !
        dup 16 + over !
ifdef __L2_CHECK_MEMORY
        # (--check-memory: the arena's cell 32 its newest block's record)
        dup 24 + over 56 + !
        dup 48 + 0 !
elsedef
        dup 24 + over 48 + !
endif
        dup 32 + over cs @ + !
        dup 40 + cs @ !
        16 +
    end
end

#arena_new [* | chunk_size:int] -> [* | own arena:ptr]
# An arena mapping chunks of chunk_size bytes (rounded up to whole 4096-byte
# pages); 0 when the first cannot be mapped.
word arena_new 0 swap __arena_new end
must-use

#arena_new_heap [* | chunk_size:int] -> [* | own arena:ptr]
# An arena taking chunks of chunk_size bytes (64 at least, rounded up to a
# multiple of 16) from the heap; 0 when the first cannot be had.
word arena_new_heap 1 swap __arena_new end
must-use

#__arena_grow [*, arena:ptr | size:int] -> [* | ok:flag]
# Starts a new chunk with room for size bytes (from where the arena's
# chunks come): 1, or 0 when there is no memory for it.
word __arena_grow
    let a n in
        a @ 8 + @ 1 band
        dup if 15 else 4095 end
        n 16 + a 24 + @ max + over if -16 else -4096 end band
        let h cs in
            h cs __arena_chunk
            dup 0 != if
                dup a @ !
                a over !
                a 8 + over 16 + !
                a 16 + swap cs + !
                1
            end
        end
    end
end

ifdef __L2_CHECK_MEMORY
# (--check-memory: arena_alloc's blocks are memcheck.sl's, their raw blocks
# __arena_bump's)

#__arena_bump [*, arena:ptr | size:int] -> [* | addr:ptr]
word __arena_bump
elsedef
#arena_alloc [*, arena:ptr | size:int] -> [* | addr:ptr]
# size bytes, 8-byte aligned; their contents are undefined.  0 for a size
# below 0 or over 2^62, or when there is no memory for a new chunk.
word arena_alloc
endif
    with a n in
        n @ 0 < n @ 4611686018427387904 > or if 0 ret end
        n @ 7 + -8 band n swap !
        a @ 8 + @ n @ + a @ 16 + @ u> if
            a @ n @ __arena_grow not if 0 ret end
        end
        a @ 8 + @
        a @ 8 + over n @ + !
ifdef __L2_HEAP_PROFILE
        n @ 3 _hp_count
endif
    end
end

ifdef __L2_CHECK_MEMORY
#arena_alloc [*, arena:ptr | size:int] -> [* | addr:ptr]
# size bytes, 8-byte aligned; their contents are undefined.  0 for a size
# below 0 or over 2^62, or when there is no memory for a new chunk.
word arena_alloc
    _mc_on? not if __arena_bump ret end
    let a n in
        n 0 < n 4611686018427387904 > or if 0 ret end
        n _mc_raw_size
        let rs in
            a rs __arena_bump
            dup 0 == if ret end
            a swap rs n "arena_alloc" _mc_arena_track
        end
    end
end noinline

#arena_alloc_aligned [*, arena:ptr, size:int | align:int] -> [* | addr:ptr]
# size bytes at an address that is a multiple of align (a power of two);
# 0 as for arena_alloc.
word arena_alloc_aligned
    _mc_on? not if __arena_bump_aligned ret end
    let a n al in
        n 0 < n 4611686018427387904 > or if 0 ret end
        # (the guard before the block: a multiple of align, 16 bytes at least)
        al 16 max
        let bf in
            bf n 7 + -8 band + 16 +
            let rs in
                a rs al __arena_bump_aligned
                dup 0 == if ret end
                rs bf n 4 0 a "arena_alloc_aligned" _mc_track
            end
        end
    end
end noinline

#__arena_after? [*, arena:ptr, rec:ptr, chunk:ptr | mark:ptr] -> [* | flag:flag]
# Whether the arena's block of rec was allocated after the mark (in the
# mark's chunk, at the mark or above it, or in a newer chunk).
word __arena_after?
    let a r mc m in
        r _mc_rec_chunk mc == if r _mc_rec_user m u>= ret end
        a @
        while dup dup mc != and do
            dup r _mc_rec_chunk == if drop 1 ret end
            @
        end
        drop 0
    end
end

#__arena_since [*, arena:ptr | mark:ptr] -> [*]
# The arena's blocks allocated since the mark checked and forgotten.
word __arena_since
    let a m in
        a @
        while dup if dup 16 + m u<= m 2 pick dup __arena_chunk_size + u<= and not else 0 end do @ end
        let mc in
            while a _mc_arena_newest dup if a swap mc m __arena_after? else drop 0 end do
                a "found when the arena was released" "arena_release" _mc_arena_forget
            end
        end
    end
end

#__arena_bump_aligned [*, arena:ptr, size:int | align:int] -> [* | addr:ptr]
word __arena_bump_aligned
elsedef
#arena_alloc_aligned [*, arena:ptr, size:int | align:int] -> [* | addr:ptr]
# size bytes at an address that is a multiple of align (a power of two);
# 0 as for arena_alloc.
word arena_alloc_aligned
endif
    let a n al in
        n 0 < n 4611686018427387904 > or if 0 ret end
        a 8 + @ al 1 - + al neg band
        dup n + a 16 + @ u> if
            drop
            a n al + __arena_grow not if 0 ret end
            a 8 + @ al 1 - + al neg band
        end
        a 8 + over n + 7 + -8 band !
ifdef __L2_HEAP_PROFILE
        n 3 _hp_count
endif
    end
end

#arena_zalloc [*, arena:ptr | size:int] -> [* | addr:ptr]
# size bytes, 8-byte aligned, cleared to 0 (0 as for arena_alloc).
word arena_zalloc
    dup >r arena_alloc dup if dup r> memzero else rdrop end
end

#arena_strdup [*, arena:ptr, addr:ptr | len:int] -> [*, addr:ptr | len:int]
# A NUL-terminated copy of the string in the arena (0 0 when there is no
# memory for it).
word arena_strdup
    let a p n in
        a n 1 + arena_alloc
        dup 0 == if 0 else
            dup p n memcpy + 0 u8!
            n
        end
    end
end

#arena_mark [* | arena:ptr] -> [* | mark:ptr]
# The arena's current position, for arena_release.
word arena_mark 8 + @ end

#arena_release [*, arena:ptr | mark:ptr] -> [*]
# Frees everything allocated since arena_mark gave mark (on this arena,
# after the last reset), unmapping the chunks started since.
word arena_release
    let a m in
ifdef __L2_CHECK_MEMORY
        a m __arena_since
endif
        begin
            # (a chunk's allocations start 16 bytes in: a mark at its very
            # start is the end of another)
            a @ 16 + m u<= m a 16 + @ u<= and if break end
            a @ dup @ swap __arena_chunk_free
            dup a swap !
            dup __arena_chunk_size + a 16 + swap !
        again
        a 8 + m !
    end
end

#arena_reset [* | arena:ptr] -> [* | arena:ptr]
# Frees every allocation, unmapping all chunks but the first.
word arena_reset
    let a in
ifdef __L2_CHECK_MEMORY
        while a _mc_arena_newest do a "found when the arena was reset" "arena_reset" _mc_arena_forget end
endif
        a @
        while dup a 16 - != do
            dup @ swap __arena_chunk_free
        end
        a swap !
ifdef __L2_CHECK_MEMORY
        a 8 + a 40 + !
elsedef
        a 8 + a 32 + !
endif
        a 16 + a 16 - dup __arena_chunk_size + !
        a
    end
end

#arena_free [* | arena:ptr] -> [*]
# Unmaps all of the arena's memory.
word arena_free
    arena_reset
    16 - __arena_chunk_free
end

#arena_chunks [* | arena:ptr] -> [* | n:int]
# The number of chunks the arena holds now.
word arena_chunks
    @ 0 swap
    while dup 0 != do @ swap 1 + swap end
    drop
end

#__arena_realloc [*, ptr:ptr, old:int, new:int | arena:ptr] -> [* | ptr':ptr]
# The block made new bytes: itself when it is big enough, else a new one with
# the old bytes (0 when there is no memory); the old one stays in the arena.
word __arena_realloc
    let p o n a in
        n o <= if p ret end
        a n arena_alloc
        dup 0 == if ret end
        dup p o memcpy 2drop
    end
end

#arena_allocator [* | arena:ptr] -> [* | own A:ptr]
# An allocator (blk.sl) of the arena's memory, for a container's `_new_in` word.
# A free gives nothing back (the arena's own reset or free does), a growth takes
# a new block, and when the arena has no memory the block is 0.  Free the
# record with allocator_free (the arena stays).
word arena_allocator
    with a in
        q( a | a @ swap arena_alloc ) q( 2drop ) q( a | a @ __arena_realloc ) allocator_new
    end
end

#arena_scope_open [*] -> [*]
# A new arena (chunks of 64 KiB) the thread's current one, until
# arena_scope_close; alloc taken by it when it is by the current one.
# arena-scope compiles these two; a program ends when there is no memory.
word arena_scope_open
    65536 arena_new
    dup 0 == if 65536 "arena-scope" _oom_die end
    dup 40 arena_alloc
    tls 32 + @
    let a r p in
        r p !
        r 8 + a !
        p if
            r 16 + p 16 + @ ! r 24 + p 24 + @ ! r 32 + p 32 + @ !
        else
            r 16 + 0 ! r 24 + 0 ! r 32 + 0 !
        end
        tls 32 + r !
    end
end

#arena_scope_close [*] -> [*]
# The current arena freed, the one before it current again.
word arena_scope_close
    tls 32 + @
    dup @ tls 32 + swap !
    8 + @ arena_free
end

#arena_current [*] -> [* | arena:ptr]
# The innermost arena-scope's arena, 0 outside one.
word arena_current
    tls 32 + @ dup if 8 + @ end
end

#arena_owns? [* | addr:ptr] -> [* | flag:flag]
# 1 when addr is in the memory of an arena-scope's arena (the current
# one's or one around it).
word arena_owns?
    let p in
        tls 32 + @
        while dup 0 != do
            dup 8 + @ @
            while dup 0 != do
                dup p u<= over dup __arena_chunk_size + p u> and if 2drop 1 ret end
                @
            end
            drop
            @
        end
        drop 0
    end
end

#__arena_scope_alloc [* | size:int] -> [* | addr:ptr]
# alloc in an arena-scope that takes it.
word __arena_scope_alloc
    arena_current over arena_zalloc
    dup 0 == if drop "alloc" _oom_die end
    nip
end

#__arena_scope_free [*, addr:ptr | size:int] -> [*]
# free in an arena-scope that takes it: nothing for the arenas' memory.
word __arena_scope_free
    over arena_owns? if 2drop ret end
    map_free
end

#__arena_scope_realloc [*, addr:ptr, old:int | new:int] -> [* | addr':ptr]
# realloc in an arena-scope that takes it: a block of the arena with the
# old one's first bytes, when that is the arenas' or new (else map_realloc).
word __arena_scope_realloc
    let p o n in
        p 0 > o 0 > and if p arena_owns? not if p o n map_realloc ret end end
        n __arena_scope_alloc
        p 0 > o 0 > and if dup p o n min memcpy 2drop end
    end
end

#arena_redirect [* | flag:flag] -> [*]
# alloc, free and realloc take the current arena's memory (flag 1) or not
# (0) until the arena-scope ends; outside one the program ends.
word arena_redirect
    tls 32 + @
    dup 0 == if "arena_redirect outside an arena-scope" die end
    swap if
        dup 16 + &__arena_scope_alloc ! dup 24 + &__arena_scope_free ! 32 + &__arena_scope_realloc !
    else
        dup 16 + 0 ! dup 24 + 0 ! 32 + 0 !
    end
end

#arena_quot [*, ... | q:Quot] -> [*, ...]
# Calls q in an arena-scope (with except.sl imported before this file, a
# throw out of q ends it too).
word arena_quot
    arena-scope qcall end
end

