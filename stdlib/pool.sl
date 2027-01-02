# pool - a pool of fixed-size objects with a free list
#
#   24 pool_new                     # objects of 24 bytes
#   dup pool_alloc                  # an object (its contents are undefined)
#   ...
#   over swap pool_release          # gives it back for the next pool_alloc
#   pool_free                       # gives every object's memory back at once
#
# pool_alloc and pool_release take O(1) time: a released object goes on a
# free list (its first cell links the list) and is handed out again
# first.  New objects are carved from chunks (blk.sl's blocks; alloc's in an
# arena-scope that takes alloc), made as needed and freed only by pool_free:
# the first holds about 32 objects (at least 4096 bytes), each later one is twice
# the size of the one before, up to 4 MiB (so a pool of n objects has O(log n)
# chunks, not n / 32).
# Objects are 8-byte aligned; their size is rounded up to a multiple of 8
# (at least 8).
#
# The pool's header lives in its first chunk.  Chunk layout:
#   [chunk + 0]   the previous chunk (0 for the first)
#   [chunk + 8]   chunk size in bytes, + 1 for one of blk.sl
# Pool header (at first chunk + 16):
#   [pool + 0]   free list: the first released object, or 0
#   [pool + 8]   object size
#   [pool + 16]  the newest chunk
#   [pool + 24]  next uncarved address in it
#   [pool + 32]  end of that chunk
#   [pool + 40]  objects handed out and not released
#   [pool + 48]  size of the next chunk
# The first object starts at first chunk + 72.

import stdlib.sl
import blk.sl

# The largest chunk made for a pool of small objects.
const __POOL_BIG 4194304

# A chunk of size bytes: blk.sl's, or alloc's in an arena-scope that takes it.
[*, size:int | prev:ptr] -> [* | chunk:ptr]
word __pool_chunk
    tls 32 + @ dup if 16 + @ 0 != end let size prev scope in
        scope if size alloc else size blk_alloc end
        dup prev !
        dup 8 + size scope not + !
    end
end

# A new pool of objects of object_size bytes (rounded up to a multiple of
# 8, at least 8), its first chunk made; free it with pool_free.
[* | object_size:int] -> [* | own pool:ptr]
word pool_new
    8 max 7 + -8 band
    dup 32 * 72 + 4096 max 4095 + -4096 band
    let osz cs in
        cs 0 __pool_chunk
        dup 16 + 0 !
        dup 24 + osz !
        dup 32 + over !
        dup 40 + over 72 + !
        dup 48 + over cs + !
        dup 56 + 0 !
        dup 64 + cs !
        16 +
    end
end
must-use

# Objects handed out and not released.
[* | pool:ptr] -> [* | n:int]
word pool_len 40 + @ end

# The size of each object (object_size rounded up to a multiple of 8).
[* | pool:ptr] -> [* | bytes:int]
word pool_object_size 8 + @ end

# Starts a new chunk to carve objects from; the one after it is twice as
# large (up to 4 MiB, or this one's size when that is larger).
[* | pool:ptr] -> [*]
word __pool_grow
    let p in
        p 48 + @ p 16 + @ __pool_chunk
        p 16 + over !
        p 24 + over 16 + !
        p 32 + swap p 48 + @ + !
        p 48 + @ dup __POOL_BIG < if 2 * __POOL_BIG min p 48 + swap ! else drop end
    end
end

# An object: a released one when there is one, else a new one.
[* | pool:ptr] -> [* | addr:ptr in pool]
word pool_alloc
    let p in
        p @ dup 0 != if
            p over @ !
        else
            drop
            p 24 + @ p 8 + @ + p 32 + @ u> if p __pool_grow end
            p 24 + @
            p 24 + over p 8 + @ + !
        end
        p 40 + dup @ 1 + !
ifdef __L2_HEAP_PROFILE
        p 8 + @ 4 _hp_count
endif
    end
end

# Gives an object from pool_alloc back to the pool.
[*, pool:ptr | addr:ptr] -> [*]
word pool_release
    let p a in
        a p @ !
        p a !
        p 40 + dup @ 1 - !
    end
end

# Frees the pool and all its objects.
[* | pool:ptr] -> [*]
word pool_free
    16 + @
    while dup 0 != do
        dup @ swap dup 8 + @ dup 1 band if 1 - blk_free else free end
    end
    drop
end

# Ends the program when size is more than the pool's objects.
[*, size:int | pool:ptr] -> [* | pool:ptr]
word __pool_fit
    swap over pool_object_size > if "pool allocator: block larger than the pool's objects" die end
end

[*, size:int | pool:ptr] -> [* | addr:ptr]
word __pool_alloc __pool_fit pool_alloc end

[*, ptr, size:int | pool:ptr] -> [*]
word __pool_free swap drop swap pool_release end

[*, ptr, old:int, new:int | pool:ptr] -> [* | ptr:ptr]
word __pool_realloc
    let p o n a in
        n a __pool_fit drop
        p
    end
end

# An allocator (blk.sl) of the pool's objects, for a container's `_new_in` word:
# every block is one object, so a block may be no larger than the pool's
# objects (a larger one ends the program) and a container made in it must not
# outgrow one.  Free the record with allocator_free (the pool stays).
[* | pool:ptr] -> [* | own A:ptr]
word pool_allocator
    let a in
        q( a | a __pool_alloc ) q( a | a __pool_free ) q( a | a __pool_realloc ) allocator_new
    end
end
