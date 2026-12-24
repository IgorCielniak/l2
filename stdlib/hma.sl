import stdlib.sl
import gvars.sl
ifdef __L2_CHECK_MEMORY
import memcheck.sl
endif

# hma - heap memory allocator

# Heap allocator (explicit free list) with split/coalesce + realloc.
#
# Block layout (all sizes in bytes, qword aligned):
#   [block + 0]  size|flag (qword)   flag=1 => allocated
#   [block + 8]  prev_free (qword)   only valid when free
#   [block + 16] next_free (qword)   only valid when free
#   [block + N-8] size|flag (qword)  footer
#
# Payload pointer returned to user = block + 8.
# Minimum free block size is 32 bytes (header+footer+prev+next).
#
# halloc and hrealloc initialize the heap when there is none (hfree then
# does nothing).
# Regions are automatically unmapped when completely freed (but the spare,
# below).
#
# The first region of up to 1 MiB (the default heap) is a static one in
# .bss, not a mapping: a heap emptied (shut down) and used again, as a
# loop allocating and freeing everything each round does, makes no system
# calls for it.  Released, it is only marked free.
#
# A mapped region emptied while the heap lives (by hfree or hrealloc) is
# kept, not unmapped: the spare, which the heap's next growth takes when it
# is large enough (a loop allocating and freeing a large block maps it
# once, while some other block stays allocated: a heap emptied shuts down,
# unmapping it).  Of two such regions the larger is kept; hshutdown unmaps
# it.
#
# Region layout (one mapping, whole pages):
#   [base + 0]   previous region in the list (0: the first)
#   [base + 8]   next region (0: the last)
#   [base + 16]  the region's size in bytes
#   [base + 24]  prologue: an allocated block of 16 bytes
#   [base + 40]  the blocks (the first one's payload 16-byte aligned)
#   [base + size - 16]  epilogue: an allocated block of 16 bytes
# The prologue and epilogue are the only blocks of 16 bytes, so a free block
# between the two is its whole region.

sized_global h_state 56

#__hma_reserve [*] -> [*]
# The static region: 1 MiB in .bss (16-byte aligned, as its first block's
# payload then is; payloads are 8-byte aligned).
word __hma_reserve
    "alignb 16" ct-output-append-bss
    "hma_static_region: resb 1048576" ct-output-append-bss
end
immediate compile-only
__hma_reserve

#_hma_static [*] -> [* | addr:ptr]
# The static region's address.
:asm _hma_static [*] -> [* | addr:ptr:rax] { lea rax, [rel hma_static_region] }
;

# ---- State accessors ----

#_h_init_flag@ [*] -> [* | flag:flag]
# 1 once the heap is initialized (hinit), 0 before that and after
# hshutdown.
word _h_init_flag@
    h_state @
end

#__h_init_flag! [* | flag:flag] -> [*]
# Sets the initialized flag; nothing else changes.
word __h_init_flag!
    h_state!
end

#__h_free_head@ [*] -> [* | block:ptr]
# The first block of the free list, or 0 when the list is empty.
word __h_free_head@
    h_state 8 + @
end

#__h_free_head! [* | block:ptr] -> [*]
# Sets the first block of the free list.
word __h_free_head!
    h_state 8 + swap !
end

#_h_regions@ [*] -> [* | region:ptr]
# The newest of the mapped regions (its base), or 0.
word _h_regions@
    h_state 16 + @
end

#__h_regions! [* | region:ptr] -> [*]
# Sets the first node of the region list.
word __h_regions!
    h_state 16 + swap !
end

#__h_grow_size@ [*] -> [* | bytes:int]
# The smallest region mapped when the heap grows (set by hinit).
word __h_grow_size@
    h_state 24 + @
end

#__h_grow_size! [* | bytes:int] -> [*]
# Sets the smallest region mapped when the heap grows.
word __h_grow_size!
    h_state 24 + swap !
end

#halloc_count [*] -> [* | count:int]
# The number of live halloc allocations; when hfree brings it to 0 the
# heap is shut down.
word halloc_count
ifdef __L2_CHECK_MEMORY
    _mc_on? if _mc_live else h_state 32 + @ end
elsedef
    h_state 32 + @
endif
end

#__h_alloc_count! [* | count:int] -> [*]
# Sets the live allocation count.
word __h_alloc_count!
    h_state 32 + swap !
end

#_h_static_used@ [*] -> [* | flag:flag]
# 1 while the static region is one of the heap's regions.
word _h_static_used@
    h_state 40 + @
end

#__h_static_used! [* | flag:flag] -> [*]
# Sets whether the static region is in use.
word __h_static_used!
    h_state 40 + swap !
end

#_h_spare@ [*] -> [* | region:ptr]
# The emptied mapped region kept for the heap's next growth, or 0.
word _h_spare@
    h_state 48 + @
end

#__h_spare! [* | region:ptr] -> [*]
# Sets the spare region.
word __h_spare!
    h_state 48 + swap !
end

# ---- Region accessors ----

# __h_region_prev@ [* | region] -> [* | prev]
word __h_region_prev@
    @
end

# _h_region_next@ [* | region] -> [* | next]
word _h_region_next@
    8 + @
end

# _h_region_size@ [* | region] -> [* | size]
word _h_region_size@
    16 + @
end

# ---- Helpers ----

# __h_align [* | size] -> [* | aligned]
word __h_align
    7 + 7 bnot band
end

# __h_page_align [* | size] -> [* | aligned]
word __h_page_align
    4095 + 4095 bnot band
end

# __h_mask_size [* | size_flags] -> [* | size]
word __h_mask_size
    1 bnot band
end

# __h_block_size [* | block] -> [* | size]
word __h_block_size
    @ __h_mask_size
end

# __h_block_alloc? [* | block] -> [* | flag]
word __h_block_alloc?
    @ 1 band
end

# __h_free_prev@ [* | block] -> [* | prev]
word __h_free_prev@
    8 + @
end

# __h_free_next@ [* | block] -> [* | next]
word __h_free_next@
    16 + @
end

# __h_free_prev! [*, block | prev] -> [*]
word __h_free_prev!
    swap 8 + swap !
end

# __h_free_next! [*, block | next] -> [*]
word __h_free_next!
    swap 16 + swap !
end

# __h_block_set [*, block, size | flag] -> [* | block]
# Writes header/footer with size|flag. Size includes header+footer.
word __h_block_set
    rot >r
    bor
    dup r@ swap !
    dup __h_mask_size r@ + 8 - swap !
    r>
end

# __h_req_block_size [* | size] -> [* | block_size]
# The block a payload of size bytes takes; 0 for a size of 0 or less, or
# one too large to have (over 2^62 bytes, which would overflow).
word __h_req_block_size
    dup 0 <= if drop 0 ret end
    dup 4611686018427387904 > if drop 0 ret end
    __h_align
    16 +
    dup 32 < if drop 32 end
end

# ---- Free list ----

# __h_free_list_insert [* | block] -> [*]
word __h_free_list_insert
    __h_free_head@ >r
    dup 0 __h_free_prev!
    dup r@ __h_free_next!
    r@ 0 != if
        dup r@ swap __h_free_prev!
    end
    rdrop
    __h_free_head!
end

# __h_free_list_remove [* | block] -> [*]
word __h_free_list_remove
    dup __h_free_prev@ >r
    dup __h_free_next@ >r
    drop

    1 rpick 0 == if
        r@ __h_free_head!
    else
        1 rpick r@ __h_free_next!
    end

    r@ 0 != if
        r@ 1 rpick __h_free_prev!
    end

    rdrop rdrop
end

# __h_insert_merging [* | block] -> [*]
# Puts a free block on the free list, merged with the block after it when
# that one is free too (as the rest of a block shrunk in place may be).
word __h_insert_merging
    dup dup __h_block_size + dup __h_block_alloc? 0 == if
        dup __h_free_list_remove
        __h_block_size over __h_block_size +
        0 __h_block_set
    else
        drop
    end
    __h_free_list_insert
end

# __h_find_fit [* | size] -> [* | block_or_0]
word __h_find_fit
    >r
    __h_free_head@
    while dup 0 != do
        dup __h_block_size r@ >= if
            rdrop
            ret
        end
        __h_free_next@
    end
    rdrop
end

# ---- Regions ----

# __h_region_add [* | bytes] -> [*]
# Maps a region of bytes (whole pages, at least one; its one free block 56
# bytes smaller) and puts it first in the region list (nothing when the
# mapping fails).
word __h_region_add
    __h_page_align
    dup 4096 < if drop 4096 end
    dup 1048576 <= _h_static_used@ 0 == and if
        drop 1048576 _hma_static
        1 __h_static_used!
    else
        _h_spare@ dup 0 != if dup _h_region_size@ 2 pick >= else 0 end if
            nip dup _h_region_size@ swap 0 __h_spare!
        else
            drop
            dup try_alloc
            dup 0 < if drop drop ret end
        end
    end
    with size base in
        base @ 0 !
        base @ 8 + _h_regions@ !
        base @ 16 + size @ !
        _h_regions@ dup 0 != if base @ ! else drop end
        base @ __h_regions!
        base @ 24 + 16 1 __h_block_set drop
        base @ 40 + size @ 56 - 0 __h_block_set __h_free_list_insert
        base @ size @ + 16 - 16 1 __h_block_set drop
    end
end

# __h_region_release [* | region] -> [*]
# Unmaps the region (the static one is marked free instead).
word __h_region_release
    dup _hma_static == if
        drop 0 __h_static_used!
    else
        dup _h_region_size@ free
    end
end

# __h_region_retire [* | region] -> [*]
# An emptied region of the live heap: the spare (the larger of it and the
# spare before, the other one unmapped), or marked free when static.
word __h_region_retire
    dup _hma_static == if __h_region_release ret end
    _h_spare@ dup 0 == if drop __h_spare! ret end
    over _h_region_size@ over _h_region_size@ > if swap end
    __h_spare! __h_region_release
end

# __h_unmap_region [* | region] -> [*]
# Takes the region out of the list and retires it (__h_region_retire).
word __h_unmap_region
    dup __h_region_prev@ over _h_region_next@
    with r prev next in
        prev @ 0 == if next @ __h_regions! else prev @ 8 + next @ ! end
        next @ 0 != if next @ prev @ ! end
        r @ __h_region_retire
    end
end

# ---- Automatic Region Cleanup ----

# __h_should_unmap_region [*, block | block_size] -> [* | flag]
# Whether the free block is its region's only block (between its prologue
# and its epilogue): then the region is unmapped and the result 1.
word __h_should_unmap_region
    over + @ 17 == if
        dup 8 - @ 17 == if
            40 - __h_unmap_region
            1
            ret
        end
    end
    drop 0
end

# ---- Init / Shutdown ----

# A heap of its own: one in use before is let go of, its blocks left as
# they are (the static region too, then: it stays theirs, and this heap
# and the later ones map their regions).
#hinit [* | heap_bytes:int] -> [*]
word hinit
ifdef __L2_CHECK_MEMORY
    1 _mc_forget_kind
endif
    0 __h_free_head!
    0 __h_regions!
    0 __h_grow_size!
    0 __h_alloc_count!
    0 __h_init_flag!
    dup 0 <= if drop 1048576 end
    __h_page_align
    dup 4096 < if drop 4096 end
    dup __h_grow_size!
    __h_region_add
    1 __h_init_flag!
end

ifdef __L2_CHECK_MEMORY
# (--check-memory: hshutdown drops the records of the blocks first; the
# heap's own shutdown, when its last block is freed, is this)
#__hshutdown_heap [*] -> [*]
word __hshutdown_heap
elsedef
# Releases all allocator regions and resets allocator state.
#hshutdown [*] -> [*]
word hshutdown
endif
    _h_regions@
    while dup 0 != do
        dup _h_region_next@ swap
        __h_region_release
    end
    drop
    _h_spare@ dup 0 != if __h_region_release else drop end
    0 __h_spare!
    0 __h_regions!
    0 __h_free_head!
    0 __h_grow_size!
    0 __h_alloc_count!
    0 __h_init_flag!
end
ifdef __L2_CHECK_MEMORY

#hshutdown [*] -> [*]
# Releases all allocator regions and resets allocator state.
word hshutdown 1 _mc_forget_kind __hshutdown_heap end
endif

# __h_ensure_init [*] -> [*]
word __h_ensure_init
    _h_init_flag@ 0 == if
        1048576 hinit
    end
end

# __h_grow [* | min_bytes] -> [*]
# A new region with a free block of at least min_bytes.
word __h_grow
    56 + __h_grow_size@ max
    __h_region_add
end

# ---- Public API ----

#__halloc [* | size:int] -> [* | ptr:ptr]
# halloc without the lock.
word __halloc
    __h_ensure_init
    __h_req_block_size
    dup 0 == if drop 0 ret end
    >r

    r@ __h_find_fit
    dup 0 == if
        drop r@ __h_grow
        r@ __h_find_fit
    end

    dup 0 == if
        rdrop
        ret                 # the 0 is the result
    end

    dup __h_free_list_remove
    dup __h_block_size r@ -
    dup 32 >= if
        over r@ +
        -rot swap >r
        0 __h_block_set
        __h_free_list_insert
        r>
        dup 8 + swap
        r@ 1 __h_block_set
        drop
    else
        drop
        dup __h_block_size
        over 8 +
        -rot
        1 __h_block_set
        drop
    end
ifdef __L2_CHECK_MEMORY
    h_state 32 + @ 1 + __h_alloc_count!
elsedef
    halloc_count 1 + __h_alloc_count!
endif
    rdrop
end

#__hfree [* | ptr:ptr] -> [*]
# hfree without the lock.
word __hfree
    _h_init_flag@ 0 == if drop ret end
    dup 0 == if drop ret end
    8 -
    dup __h_block_size >r

    # merge with previous block if free
    dup 8 - @ __h_mask_size
    over swap -
    dup __h_block_alloc? 0 == if
        dup __h_free_list_remove
        dup __h_block_size r@ +
        r> drop >r
        swap drop
    else
        drop
    end

    # merge with next block if free
    dup r@ +
    dup __h_block_alloc? 0 == if
        dup __h_free_list_remove
        dup __h_block_size r@ +
        r> drop >r
        drop
    else
        drop
    end

    r@ 0 __h_block_set
    dup r@ __h_should_unmap_region
    0 == if
        __h_free_list_insert
    else
        drop
    end

ifdef __L2_CHECK_MEMORY
    h_state 32 + @ dup 0 > if
        1 - dup __h_alloc_count!
        0 == if
            __hshutdown_heap
        end
elsedef
    halloc_count dup 0 > if
        1 - dup __h_alloc_count!
        0 == if
            hshutdown
        end
endif
    else
        drop
    end

    rdrop
end

#__hrealloc [*, ptr:ptr | new_size:int] -> [* | new_ptr:ptr]
# hrealloc without the lock.
word __hrealloc
    over 0 == if
        swap drop
        __halloc
        ret
    end
    dup 0 == if
        drop
        __hfree
        0
        ret
    end
    # a size below 0, or too large: no block (the old one stays)
    dup __h_req_block_size 0 == if 2drop 0 ret end

    dup __h_req_block_size >r
    over 8 -
    dup __h_block_size dup 16 - >r drop

    # shrink in place
    over r@ <= if
        swap drop
        dup __h_block_size 1 rpick -
        dup 32 >= if
            over 1 rpick +
            -rot swap >r
            0 __h_block_set
            __h_insert_merging
            r>
            1 rpick 1 __h_block_set drop
        else
            drop drop
        end
        rdrop rdrop
        ret
    end

    # try to expand in place
    dup __h_block_size over +
    dup __h_block_alloc? 0 == if
        over __h_block_size
        over __h_block_size
        +
        dup 1 rpick >= if
            1 pick __h_free_list_remove
            dup 1 rpick -
            dup 32 >= if
                3 pick 1 rpick +
                swap 0 __h_block_set
                __h_free_list_insert
                drop
                drop
                swap drop
                1 rpick 1 __h_block_set drop
            else
                drop
                swap drop
                rot drop
                1 __h_block_set drop
            end
            rdrop rdrop
            ret
        else
            drop
            drop
        end
    else
        drop
    end

    # fallback: allocate new, copy, free old
    over __halloc dup 0 == if
        drop drop drop      # ptr is left: it is replaced by the 0 result
        rdrop rdrop
        drop 0 ret
    end

    2 pick r@ min
    rot drop
    3 pick >r
    rot drop
    rot swap
    memcpy drop
    r> __hfree
    rdrop rdrop
end

# The lock the entry points take once threads run (core.sl's _tls_lock):
# one heap for every thread.
global __hma_lock

# (The entry points are a test and a jump: the locked calls are words of
# their own, so that a caller's code holds no copy of them.)

#__halloc_locked [* | size:int] -> [* | ptr:ptr]
word __halloc_locked __hma_lock _tls_lock __halloc __hma_lock _tls_unlock end noinline

#__hfree_locked [* | ptr:ptr] -> [*]
word __hfree_locked __hma_lock _tls_lock __hfree __hma_lock _tls_unlock end noinline

#__hrealloc_locked [*, ptr:ptr | new_size:int] -> [* | new_ptr:ptr]
word __hrealloc_locked __hma_lock _tls_lock __hrealloc __hma_lock _tls_unlock end noinline

#hlocked? [*] -> [* | flag:flag]
# Whether an allocation or a free is under way (its lock taken; before
# threads run it takes none): for a signal handler, which must not
# allocate then.
word hlocked? __hma_lock @ 0 != end

#hlock_reset [*] -> [*]
# The heap's lock let go of, whoever holds it: for a handler that leaves
# (a throw) an allocation or a free that faulted.
word hlock_reset 0 __hma_lock! end

#heap_abandon [*] -> [*]
# For a crash handler, when the heap may be damaged or its lock held by
# the code that faulted: a new heap in its place.  The blocks of the old
# one can still be read; do not free or resize them.
word heap_abandon
    hlock_reset
    0 __h_spare!
    1048576 hinit
end

ifdef __L2_CHECK_MEMORY
# (--check-memory: the blocks are memcheck.sl's, their raw blocks these;
# at compile time, where memcheck.sl is off, they are the plain ones)

#_mc_hma_get [* | rawsize:int] -> [* | raw:ptr]
word _mc_hma_get _threads_on? if __halloc_locked else __halloc end end

#_mc_hma_put [*, raw:ptr | rawsize:int] -> [*]
word _mc_hma_put drop _threads_on? if __hfree_locked else __hfree end end

#try_halloc [* | size:int] -> [* | ptr]
word try_halloc
    _mc_on? not if _mc_hma_get dup 0 == if drop -12 end ret end
    1 &_mc_hma_get &_mc_hma_put "try_halloc" _mc_alloc
    dup 0 == if drop -12 end
end noinline
must-use

#__halloc_failed [* | size:int] -> [* | ptr:ptr]
word __halloc_failed
    dup 0 <= if drop 0 ret end
    _oom_call
    dup try_halloc
    dup 0 < if drop "halloc" _oom_die else nip end
end

#halloc [* | size:int] -> [* | ptr:ptr]
word halloc
    _mc_on? not if dup try_halloc dup 0 < if drop __halloc_failed else nip end ret end
    dup 1 &_mc_hma_get &_mc_hma_put "halloc" _mc_alloc
    dup 0 == if drop __halloc_failed else nip end
end noinline
must-use

#hfree [* | ptr:ptr] -> [*]
word hfree _mc_on? not if 0 _mc_hma_put ret end 1 "hfree" _mc_free drop end noinline

#__hrealloc_any [*, ptr:ptr | new_size:int] -> [* | new_ptr:ptr]
word __hrealloc_any
    _mc_on? not if _threads_on? if __hrealloc_locked else __hrealloc end ret end
    dup 0 == if drop 1 "try_hrealloc" _mc_free drop 0 ret end
    1 &_mc_hma_get &_mc_hma_put "try_hrealloc" _mc_realloc drop
end noinline

#try_hrealloc [*, ptr:ptr | new_size:int] -> [* | new_ptr]
word try_hrealloc __hrealloc_any end
must-use

#__hrealloc_failed [*, ptr:ptr | size:int] -> [* | new_ptr:ptr]
word __hrealloc_failed
    _oom_call
    dup >r
    __hrealloc_any
    dup 0 == if drop r> "hrealloc" _oom_die end
    rdrop
end

#hrealloc [*, ptr:ptr | new_size:int] -> [* | new_ptr:ptr]
word hrealloc
    _mc_on? not if
        dup 0 == if __hrealloc_any ret end
        2dup __hrealloc_any
        dup 0 == if drop __hrealloc_failed else nip nip end
        ret
    end
    dup 0 == if drop 1 "hrealloc" _mc_free drop 0 ret end
    2dup 1 &_mc_hma_get &_mc_hma_put "hrealloc" _mc_realloc
    not if nip nip ret end
    dup 0 == if drop __hrealloc_failed else nip nip end
end noinline
must-use

elsedef
#try_halloc [* | size:int] -> [* | ptr]
# A block of at least size bytes, or -12 (-ENOMEM) when none can be had; never ends the program.
# On success the allocation count goes up.  Safe from any number of threads.
word try_halloc
    _threads_on? if __halloc_locked else __halloc end
    dup 0 == if drop -12 end
end noinline
must-use

#__halloc_failed [* | size:int] -> [* | ptr:ptr]
word __halloc_failed
    dup 0 <= if drop 0 ret end     # no bytes asked: no block, as before
    _oom_call
    dup try_halloc
    dup 0 < if drop "halloc" _oom_die else nip end
end

#halloc [* | size:int] -> [* | ptr:ptr]
# A block of at least size bytes; on success the allocation count goes up.  When none can be
# had the out-of-memory handler (oom_handler) is called, if one is set, and the allocation is
# tried again; then the program ends with a message on standard error (try_halloc returns -12
# instead).  Safe from any number of threads.
word halloc
    dup try_halloc
    dup 0 < if drop __halloc_failed else nip end
end noinline
must-use

#hfree [* | ptr:ptr] -> [*]
# Frees a block from halloc or hrealloc (0: nothing); the count goes down,
# and at 0 the heap's regions are let go of (hshutdown).
word hfree
    _threads_on? if __hfree_locked else __hfree end
end noinline

#__hrealloc_any [*, ptr:ptr | new_size:int] -> [* | new_ptr:ptr]
word __hrealloc_any
    _threads_on? if __hrealloc_locked else __hrealloc end
end noinline

#try_hrealloc [*, ptr:ptr | new_size:int] -> [* | new_ptr]
# hrealloc that never ends the program: 0 when no block of the new size can be had (the old
# block stays allocated), and for a new_size of 0, which frees it.
word try_hrealloc __hrealloc_any end
must-use

#__hrealloc_failed [*, ptr:ptr | size:int] -> [* | new_ptr:ptr]
word __hrealloc_failed
    _oom_call
    dup >r
    __hrealloc_any
    dup 0 == if drop r> "hrealloc" _oom_die end
    rdrop
end

#hrealloc [*, ptr:ptr | new_size:int] -> [* | new_ptr:ptr]
# As C's realloc: a block of new_size bytes holding the old one's first bytes (0 for a new_size
# of 0, which frees it).  When none can be had the out-of-memory handler is called, if one is
# set, and it is tried again; then the program ends with a message on standard error.
word hrealloc
    dup 0 == if __hrealloc_any ret end
    2dup __hrealloc_any
    dup 0 == if drop __hrealloc_failed else nip nip end
end noinline
must-use
endif

# Debug helper: print free list blocks and sizes.
#halloc_dump [*] -> [*]
word halloc_dump
    "free list:" puts
    __h_free_head@
    while dup 0 != do
        "block addr: " write_buf dup puti cr
        "block size: " write_buf dup __h_block_size puti cr
        __h_free_next@
    end
    drop
end

