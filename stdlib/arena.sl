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
#   ar arena-scope-in ... end           # the same with an arena that is there, and stays
#   q( ... ) arena_quot                 # the same for a quotation
#   8 ar arena_memory da_new_in         # a list (dyn_arr.sl) in the arena
#
# arena_alloc only moves a pointer, so it is much cheaper than halloc, and
# nothing is freed one by one: arena_reset and arena_free drop every
# allocation at once.  When a chunk is full the arena maps a new one, twice
# as large as the last up to 4 MiB (an allocation larger than that gets a
# chunk of its own); the chunks are mmap'ed and unmapped by reset and free,
# except that the program keeps one of up to 1 MiB for the next arena, so
# that arenas made and freed over and over cost no system call.  Memory from
# arena_alloc is not cleared (arena_zalloc clears it).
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
#   [ar + 24]  size of new chunks at least
# The first allocation starts at first chunk + 48.
#
# `arena-scope BODY end`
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
import lang/quot.sl
import lang/gvars.sl
import lang/short_circuit.sl
import core/control.sl

# 1: a mapped chunk is kept for the next arena.  Not for the checkers and the
# heap profile, which are to see every one.
ifdef __L2_CHECK_MEMORY
const __ARENA_KEEPS 0
elsedef
ifdef __L2_CHECK_THREADS
const __ARENA_KEEPS 0
elsedef
ifdef __L2_HEAP_PROFILE
const __ARENA_KEEPS 0
elsedef
ifdef __L2_LEAK_CHECK
const __ARENA_KEEPS 0
elsedef
const __ARENA_KEEPS 1
endif
endif
endif
endif

# The mapped chunk kept for the next arena, one for the whole program (0: none).
global __arena_spare

# What the cell held, the value now in it, in one step for all threads.
[*, addr:ptr:rdi | value:any:rax] -> [* | old:any:rax]
:asm __arena_swap { xchg [rdi], rax }
;

# The kept chunk, or a mapped one put in its place: the larger of the two stays.
[* | chunk:ptr] -> [*]
word __arena_keep
    dup 8 + @ 1048576 > if dup 8 + @ free ret end
    __arena_spare 0 __arena_swap
    dup if 2dup 8 + @ swap 8 + @ > if swap end dup 8 + @ free else drop end
    __arena_spare swap __arena_swap
    dup if dup 8 + @ free else drop end
end

# A chunk of size bytes at least (a multiple of 16), from the heap or mapped,
# its size recorded; 0 when there is no memory for it.
[*, heap:bool | size:int] -> [* | chunk:ptr]
word __arena_chunk
    swap if
        dup try_halloc dup 0 == if 2drop 0 ret end
        tuck 8 + swap 1 + !
    else
        __ARENA_KEEPS if
            # (a kept one that is too small gives way to a larger)
            __arena_spare 0 __arena_swap
            dup if dup 8 + @ 2 pick >= if nip ret end dup 8 + @ free else drop end
        end
        dup try_alloc dup 0 == if 2drop 0 ret end
        # (of an arena this large the kernel is asked for huge pages: a page at a time is most
        # of the time it takes to fill it)
        over 2097152 >= if dup 2 pick 14 syscall.madvise drop end    # MADV_HUGEPAGE
        tuck 8 + swap !
    end
end

# A chunk's size in bytes.
[* | chunk:ptr] -> [* | size:int]
word __arena_chunk_size 8 + @ -2 band end

# Gives a chunk back to the heap, or unmaps or keeps it.
[* | chunk:ptr] -> [*]
word __arena_chunk_free
    dup 8 + @ dup 1 band if drop hfree else __ARENA_KEEPS if drop __arena_keep else free end end
end

# An arena whose chunks are of chunk_size bytes at least; 0 when there is
# no memory for it.
[*, heap:bool | chunk_size:int] -> [* | arena:ptr]
word __arena_new
    let h cs in
        h if cs 64 max 15 + -16 band else cs 4096 max 4095 + -4096 band end
        cs!
        h cs __arena_chunk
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
        dup 32 + over dup __arena_chunk_size + !
        dup 40 + cs !
        16 +
    end
end

# An arena mapping chunks of chunk_size bytes (rounded up to whole 4096-byte
# pages); 0 when the first cannot be mapped.
[* | chunk_size:int] -> [* | own arena:ptr]
word arena_new 0 swap __arena_new end
must-use

# An arena taking chunks of chunk_size bytes (64 at least, rounded up to a
# multiple of 16) from the heap; 0 when the first cannot be had.
[* | chunk_size:int] -> [* | own arena:ptr]
word arena_new_heap 1 swap __arena_new end
must-use

# Starts a new chunk with room for size bytes (from where the arena's
# chunks come): 1, or 0 when there is no memory for it.
[*, arena:ptr | size:int] -> [* | ok:bool]
word __arena_grow
    let a n in
        a @ 8 + @ 1 band
        dup if 15 else 4095 end
        # (twice the last one's, so that there are few)
        a @ __arena_chunk_size 2 * 4194304 min a 24 + @ max
        n 16 + max + over if -16 else -4096 end band
        let h cs in
            h cs __arena_chunk
            dup 0 != if
                dup a @ !
                a over !
                a 8 + over 16 + !
                a 16 + swap dup __arena_chunk_size + !
                1
            end
        end
    end
end

ifdef __L2_CHECK_MEMORY
# (--check-memory: arena_alloc's blocks are memcheck.sl's, their raw blocks
# __arena_bump's)

[*, arena:ptr | size:int] -> [* | addr:ptr]
word __arena_bump
elsedef
# size bytes, 8-byte aligned; their contents are undefined.  0 for a size
# below 0 or over 2^62, or when there is no memory for a new chunk.
[*, arena:ptr | size:int] -> [* | addr:ptr in arena]
word arena_alloc
endif
    let a n in
        n 4611686018427387904 u> if 0 ret end
        n 7 + -8 band n!
        a 8 + @ n + a 16 + @ u> if
            a n __arena_grow not if 0 ret end
        end
        a 8 + @
        a 8 + over n + !
ifdef __L2_HEAP_PROFILE
        n 3 _hp_count
endif
    end
end

ifdef __L2_CHECK_MEMORY
# size bytes, 8-byte aligned; their contents are undefined.  0 for a size
# below 0 or over 2^62, or when there is no memory for a new chunk.
[*, arena:ptr | size:int] -> [* | addr:ptr in arena]
word arena_alloc
    _mc_on? not if __arena_bump ret end
    let a n in
        n 4611686018427387904 u> if 0 ret end
        n _mc_raw_size
        let rs in
            a rs __arena_bump
            dup 0 == if ret end
            a swap rs n "arena_alloc" _mc_arena_track
        end
    end
end noinline

# size bytes at an address that is a multiple of align (a power of two);
# 0 as for arena_alloc.
[*, arena:ptr, size:int | align:int] -> [* | addr:ptr in arena]
word arena_alloc_aligned
    _mc_on? not if __arena_bump_aligned ret end
    let a n al in
        n 4611686018427387904 u> if 0 ret end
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

# Whether the arena's block of rec was allocated after the mark (in the
# mark's chunk, at the mark or above it, or in a newer chunk).
[*, arena:ptr, rec:ptr, chunk:ptr | mark:ptr] -> [* | bool]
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

# The arena's blocks allocated since the mark checked and forgotten.
[*, arena:ptr | mark:ptr] -> [*]
word __arena_since
    let a m in
        a @
        while dup and-if dup 16 + m u<= m 2 pick dup __arena_chunk_size + u<= and not end do @ end
        let mc in
            while a _mc_arena_newest dup if a swap mc m __arena_after? else drop 0 end do
                a "found when the arena was released" "arena_release" _mc_arena_forget
            end
        end
    end
end

[*, arena:ptr, size:int | align:int] -> [* | addr:ptr]
word __arena_bump_aligned
elsedef
# size bytes at an address that is a multiple of align (a power of two);
# 0 as for arena_alloc.
[*, arena:ptr, size:int | align:int] -> [* | addr:ptr in arena]
word arena_alloc_aligned
endif
    let a n al in
        n 4611686018427387904 u> if 0 ret end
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

# size bytes, 8-byte aligned, cleared to 0 (0 as for arena_alloc).
[*, arena:ptr | size:int] -> [* | addr:ptr in arena]
word arena_zalloc
    dup >r arena_alloc dup if dup r> memzero else rdrop end
end

# A NUL-terminated copy of the string in the arena (0 0 when there is no
# memory for it).
[*, arena:ptr, addr:ptr | len:int] -> [*, addr:ptr in arena | len:int]
word arena_strdup
    let a p n in
        a n 1 + arena_alloc
        dup 0 == if 0 else
            dup p n memcpy + 0 u8!
            n
        end
    end
end

# The arena's current position, for arena_release.
[* | arena:ptr] -> [* | mark:ptr]
word arena_mark 8 + @ end

# Frees everything allocated since arena_mark gave mark (on this arena,
# after the last reset), unmapping the chunks started since.
[*, arena:ptr | mark:ptr] -> [*]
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

# Frees every allocation, unmapping all chunks but the first.
[* | arena:ptr] -> [* | arena:ptr]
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

# Unmaps all of the arena's memory.
[* | arena:ptr] -> [*]
word arena_free
    arena_reset
    16 - __arena_chunk_free
end

# The number of chunks the arena holds now.
[* | arena:ptr] -> [* | n:int]
word arena_chunks
    @ 0 swap
    while dup 0 != do @ swap 1 + swap end
    drop
end

# The block made new bytes: itself when it is big enough, else a new one with
# the old bytes (0 when there is no memory); the old one stays in the arena.
[*, ptr, old:int, new:int | arena:ptr] -> [* | ptr:ptr]
word __arena_realloc
    let p o n a in
        n o <= if p ret end
        a n arena_alloc
        dup 0 == if ret end
        dup p o memcpy 2drop
    end
end

# An allocator (blk.sl) of the arena's memory, for a container's `_new_in` word.
# A free gives nothing back (the arena's own reset or free does), a growth takes
# a new block, and when the arena has no memory the block is 0.  Free the
# record with allocator_free (the arena stays).
[* | arena:ptr] -> [* | own A:ptr]
word arena_allocator
    let a in
        q( a | a swap arena_alloc ) q( 2drop ) q( a | a __arena_realloc ) allocator_new
    end
end

[*, size:int | arena:ptr] -> [* | ptr:ptr]
word __arena_take swap arena_alloc end

# A quotation (quot.sl) of the word with the arena, at q.
[*, q:ptr, code:ptr(... -> ...) | arena:ptr] -> [*]
word __arena_quot_at let q code a in q code ! q 8 + 1 ! q 16 + 0 ! q 24 + a ! end end

# The same allocator with its record in the arena too: nothing of it is to be
# freed, and what was made with it goes with the arena.
#   8 arena arena_memory da_new_in      # a list; da_push works, da_free is not needed
[* | arena:ptr] -> [* | A:ptr]
word arena_memory
    dup 120 arena_alloc let a r in
        r r 24 + !  r 24 + &__arena_take a __arena_quot_at
        r 8 + r 56 + !  r 56 + &2drop a __arena_quot_at
        r 16 + r 88 + !  r 88 + &__arena_realloc a __arena_quot_at
        r
    end
end

# A new arena (chunks of 64 KiB) the thread's current one, until
# arena_scope_close; alloc taken by it when it is by the current one.
# arena-scope compiles these two; a program ends when there is no memory.
[*] -> [*]
word arena_scope_open
    65536 arena_new
    dup 0 == if 65536 "arena-scope" _oom_die end
    arena_scope_enter
end

# That arena the current one, until arena_scope_leave.
[* | arena:ptr] -> [*]
word arena_scope_enter
    dup 40 arena_alloc
    dup 0 == if 40 "arena-scope" _oom_die end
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

# The current arena freed, the one before it current again.
[*] -> [*]
word arena_scope_close
    tls 32 + @
    dup @ tls 32 + swap !
    8 + @ arena_free
end

# The arena before the current one is current again.
[*] -> [*]
word arena_scope_leave
    tls 32 + @ @ tls 32 + swap !
end

# `ar arena-scope-in ... end`: what arena-scope does, in an arena that is there
# already.  It is not freed at the end, and an arena_reset or arena_release of what the scope
# took has to wait until then.
block-word arena-scope-in leave arena_scope_leave   word arena_scope_enter ;

# `arena-scope ... end`: a block with an arena of its own, freed where it is left.
block-word arena-scope leave arena_scope_close   word arena_scope_open ;

# The innermost arena-scope's arena, 0 outside one.
[*] -> [* | arena:ptr]
word arena_current
    tls 32 + @ dup if 8 + @ end
end

# 1 when addr is in the memory of an arena-scope's arena (the current
# one's or one around it).
[* | addr:ptr] -> [* | bool]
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

# alloc in an arena-scope that takes it.
[* | size:int] -> [* | addr:ptr]
word __arena_scope_alloc
    arena_current over arena_zalloc
    dup 0 == if drop "alloc" _oom_die end
    nip
end

# free in an arena-scope that takes it: nothing for the arenas' memory.
[*, addr:ptr | size:int] -> [*]
word __arena_scope_free
    over arena_owns? if 2drop ret end
    map_free
end

# realloc in an arena-scope that takes it: a block of the arena with the
# old one's first bytes, when that is the arenas' or new (else map_realloc).
[*, addr:ptr, old:int | new:int] -> [* | addr:ptr]
word __arena_scope_realloc
    let p o n in
        p 0 > o 0 > and if p arena_owns? not if p o n map_realloc ret end end
        n __arena_scope_alloc
        p 0 > o 0 > and if dup p o n min memcpy 2drop end
    end
end

# alloc, free and realloc take the current arena's memory (flag 1) or not
# (0) until the arena-scope ends; outside one the program ends.
[* | bool] -> [*]
word arena_redirect
    tls 32 + @
    dup 0 == if "arena_redirect outside an arena-scope" die end
    swap if
        dup 16 + &__arena_scope_alloc ! dup 24 + &__arena_scope_free ! 32 + &__arena_scope_realloc !
    else
        dup 16 + 0 ! dup 24 + 0 ! 32 + 0 !
    end
end

# Calls q in an arena-scope (with except.sl imported before this file, a
# throw out of q ends it too).
[*, ... | q:Quot] -> [*, ...]
word arena_quot
    arena-scope qcall end
end

