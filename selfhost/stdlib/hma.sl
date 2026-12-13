import stdlib.sl
import gvars.sl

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

#__hma_static [*] -> [* | addr]
# The static region's address.
:asm __hma_static {
    lea rax, [rel hma_static_region]
    sub r12, 8
    mov [r12], rax
}
;

# ---- State accessors ----

#h_init_flag@ [*] -> [* | flag]
# 1 once the heap is initialized (hinit), 0 before that and after
# hshutdown.
word h_init_flag@
    h_state @
end

#h_init_flag! [* | flag] -> [*]
# Sets the initialized flag; nothing else changes.
word h_init_flag!
    h_state swap !
end

#h_free_head@ [*] -> [* | block]
# The first block of the free list, or 0 when the list is empty.
word h_free_head@
    h_state 8 + @
end

#h_free_head! [* | block] -> [*]
# Sets the first block of the free list.
word h_free_head!
    h_state 8 + swap !
end

#h_regions@ [*] -> [* | region]
# The newest of the mapped regions (its base), or 0.
word h_regions@
    h_state 16 + @
end

#h_regions! [* | region] -> [*]
# Sets the first node of the region list.
word h_regions!
    h_state 16 + swap !
end

#h_grow_size@ [*] -> [* | bytes]
# The smallest region mapped when the heap grows (set by hinit).
word h_grow_size@
    h_state 24 + @
end

#h_grow_size! [* | bytes] -> [*]
# Sets the smallest region mapped when the heap grows.
word h_grow_size!
    h_state 24 + swap !
end

#h_alloc_count@ [*] -> [* | count]
# The number of live halloc allocations; when hfree brings it to 0 the
# heap is shut down.
word h_alloc_count@
    h_state 32 + @
end

#h_alloc_count! [* | count] -> [*]
# Sets the live allocation count.
word h_alloc_count!
    h_state 32 + swap !
end

#h_static_used@ [*] -> [* | flag]
# 1 while the static region is one of the heap's regions.
word h_static_used@
    h_state 40 + @
end

#h_static_used! [* | flag] -> [*]
# Sets whether the static region is in use.
word h_static_used!
    h_state 40 + swap !
end

#h_spare@ [*] -> [* | region]
# The emptied mapped region kept for the heap's next growth, or 0.
word h_spare@
    h_state 48 + @
end

#h_spare! [* | region] -> [*]
# Sets the spare region.
word h_spare!
    h_state 48 + swap !
end

# ---- Region accessors ----

# h_region_prev@ [* | region] -> [* | prev]
word h_region_prev@
    @
end

# h_region_next@ [* | region] -> [* | next]
word h_region_next@
    8 + @
end

# h_region_size@ [* | region] -> [* | size]
word h_region_size@
    16 + @
end

# ---- Helpers ----

# h_align [* | size] -> [* | aligned]
word h_align
    7 + 7 bnot band
end

# h_page_align [* | size] -> [* | aligned]
word h_page_align
    4095 + 4095 bnot band
end

# h_mask_size [* | size_flags] -> [* | size]
word h_mask_size
    1 bnot band
end

# h_block_size [* | block] -> [* | size]
word h_block_size
    @ h_mask_size
end

# h_block_alloc? [* | block] -> [* | flag]
word h_block_alloc?
    @ 1 band
end

# h_free_prev@ [* | block] -> [* | prev]
word h_free_prev@
    8 + @
end

# h_free_next@ [* | block] -> [* | next]
word h_free_next@
    16 + @
end

# h_free_prev! [*, block | prev] -> [*]
word h_free_prev!
    swap 8 + swap !
end

# h_free_next! [*, block | next] -> [*]
word h_free_next!
    swap 16 + swap !
end

# h_block_set [*, block, size | flag] -> [* | block]
# Writes header/footer with size|flag. Size includes header+footer.
word h_block_set
    rot >r
    bor
    dup r@ swap !
    dup h_mask_size r@ + 8 - swap !
    r>
end

# h_req_block_size [* | size] -> [* | block_size]
# The block a payload of size bytes takes; 0 for a size of 0 or less, or
# one too large to have (over 2^62 bytes, which would overflow).
word h_req_block_size
    dup 0 <= if drop 0 ret end
    dup 4611686018427387904 > if drop 0 ret end
    h_align
    16 +
    dup 32 < if drop 32 end
end

# ---- Free list ----

# h_free_list_insert [* | block] -> [*]
word h_free_list_insert
    h_free_head@ >r
    dup 0 h_free_prev!
    dup r@ h_free_next!
    r@ 0 != if
        dup r@ swap h_free_prev!
    end
    rdrop
    h_free_head!
end

# h_free_list_remove [* | block] -> [*]
word h_free_list_remove
    dup h_free_prev@ >r
    dup h_free_next@ >r
    drop

    1 rpick 0 == if
        r@ h_free_head!
    else
        1 rpick r@ h_free_next!
    end

    r@ 0 != if
        r@ 1 rpick h_free_prev!
    end

    rdrop rdrop
end

# h_insert_merging [* | block] -> [*]
# Puts a free block on the free list, merged with the block after it when
# that one is free too (as the rest of a block shrunk in place may be).
word h_insert_merging
    dup dup h_block_size + dup h_block_alloc? 0 == if
        dup h_free_list_remove
        h_block_size over h_block_size +
        0 h_block_set
    else
        drop
    end
    h_free_list_insert
end

# h_find_fit [* | size] -> [* | block_or_0]
word h_find_fit
    >r
    h_free_head@
    while dup 0 != do
        dup h_block_size r@ >= if
            rdrop
            ret
        end
        h_free_next@
    end
    rdrop
end

# ---- Regions ----

# h_region_add [* | bytes] -> [*]
# Maps a region of bytes (whole pages, at least one; its one free block 56
# bytes smaller) and puts it first in the region list (nothing when the
# mapping fails).
word h_region_add
    h_page_align
    dup 4096 < if drop 4096 end
    dup 1048576 <= h_static_used@ 0 == and if
        drop 1048576 __hma_static
        1 h_static_used!
    else
        h_spare@ dup 0 != if dup h_region_size@ 2 pick >= else 0 end if
            nip dup h_region_size@ swap 0 h_spare!
        else
            drop
            dup alloc
            dup 0 < if drop drop ret end
        end
    end
    with size base in
        base @ 0 !
        base @ 8 + h_regions@ !
        base @ 16 + size @ !
        h_regions@ dup 0 != if base @ ! else drop end
        base @ h_regions!
        base @ 24 + 16 1 h_block_set drop
        base @ 40 + size @ 56 - 0 h_block_set h_free_list_insert
        base @ size @ + 16 - 16 1 h_block_set drop
    end
end

# h_region_release [* | region] -> [*]
# Unmaps the region (the static one is marked free instead).
word h_region_release
    dup __hma_static == if
        drop 0 h_static_used!
    else
        dup h_region_size@ free
    end
end

# h_region_retire [* | region] -> [*]
# An emptied region of the live heap: the spare (the larger of it and the
# spare before, the other one unmapped), or marked free when static.
word h_region_retire
    dup __hma_static == if h_region_release ret end
    h_spare@ dup 0 == if drop h_spare! ret end
    over h_region_size@ over h_region_size@ > if swap end
    h_spare! h_region_release
end

# h_unmap_region [* | region] -> [*]
# Takes the region out of the list and retires it (h_region_retire).
word h_unmap_region
    dup h_region_prev@ over h_region_next@
    with r prev next in
        prev @ 0 == if next @ h_regions! else prev @ 8 + next @ ! end
        next @ 0 != if next @ prev @ ! end
        r @ h_region_retire
    end
end

# ---- Automatic Region Cleanup ----

# h_should_unmap_region [*, block | block_size] -> [* | flag]
# Whether the free block is its region's only block (between its prologue
# and its epilogue): then the region is unmapped and the result 1.
word h_should_unmap_region
    over + @ 17 == if
        dup 8 - @ 17 == if
            40 - h_unmap_region
            1
            ret
        end
    end
    drop 0
end

# ---- Init / Shutdown ----

# hinit [* | heap_bytes] -> [*]
# A heap of its own: one in use before is let go of, its blocks left as
# they are (the static region too, then: it stays theirs, and this heap
# and the later ones map their regions).
word hinit
    0 h_free_head!
    0 h_regions!
    0 h_grow_size!
    0 h_alloc_count!
    0 h_init_flag!
    dup 0 <= if drop 1048576 end
    h_page_align
    dup 4096 < if drop 4096 end
    dup h_grow_size!
    h_region_add
    1 h_init_flag!
end

# hshutdown [*] -> [*]
# Releases all allocator regions and resets allocator state.
word hshutdown
    h_regions@
    while dup 0 != do
        dup h_region_next@ swap
        h_region_release
    end
    drop
    h_spare@ dup 0 != if h_region_release else drop end
    0 h_spare!
    0 h_regions!
    0 h_free_head!
    0 h_grow_size!
    0 h_alloc_count!
    0 h_init_flag!
end

# h_ensure_init [*] -> [*]
word h_ensure_init
    h_init_flag@ 0 == if
        1048576 hinit
    end
end

# h_grow [* | min_bytes] -> [*]
# A new region with a free block of at least min_bytes.
word h_grow
    56 + h_grow_size@ max
    h_region_add
end

# ---- Public API ----

# halloc [* | size] -> [* | ptr]
# On successful allocation increments allocation count.
word halloc
    h_ensure_init
    h_req_block_size
    dup 0 == if drop 0 ret end
    >r

    r@ h_find_fit
    dup 0 == if
        drop r@ h_grow
        r@ h_find_fit
    end

    dup 0 == if
        rdrop
        ret                 # the 0 is the result
    end

    dup h_free_list_remove
    dup h_block_size r@ -
    dup 32 >= if
        over r@ +
        -rot swap >r
        0 h_block_set
        h_free_list_insert
        r>
        dup 8 + swap
        r@ 1 h_block_set
        drop
    else
        drop
        dup h_block_size
        over 8 +
        -rot
        1 h_block_set
        drop
    end
    h_alloc_count@ 1 + h_alloc_count!
    rdrop
end

# hfree [* | ptr] -> [*]
# Decrements allocation count; if it reaches zero, calls hshutdown.
word hfree
    h_init_flag@ 0 == if drop ret end
    dup 0 == if drop ret end
    8 -
    dup h_block_size >r

    # merge with previous block if free
    dup 8 - @ h_mask_size
    over swap -
    dup h_block_alloc? 0 == if
        dup h_free_list_remove
        dup h_block_size r@ +
        r> drop >r
        swap drop
    else
        drop
    end

    # merge with next block if free
    dup r@ +
    dup h_block_alloc? 0 == if
        dup h_free_list_remove
        dup h_block_size r@ +
        r> drop >r
        drop
    else
        drop
    end

    r@ 0 h_block_set
    dup r@ h_should_unmap_region
    0 == if
        h_free_list_insert
    else
        drop
    end

    h_alloc_count@ dup 0 > if
        1 - dup h_alloc_count!
        0 == if
            hshutdown
        end
    else
        drop
    end

    rdrop
end

# hrealloc [*, ptr | new_size] -> [* | new_ptr]
# As C's realloc: when no block of the new size can be had, the result is
# 0 and the old block stays allocated (keep a copy of ptr to free it).
word hrealloc
    over 0 == if
        swap drop
        halloc
        ret
    end
    dup 0 == if
        drop
        hfree
        0
        ret
    end
    # a size below 0, or too large: no block (the old one stays)
    dup h_req_block_size 0 == if 2drop 0 ret end

    dup h_req_block_size >r
    over 8 -
    dup h_block_size dup 16 - >r drop

    # shrink in place
    over r@ <= if
        swap drop
        dup h_block_size 1 rpick -
        dup 32 >= if
            over 1 rpick +
            -rot swap >r
            0 h_block_set
            h_insert_merging
            r>
            1 rpick 1 h_block_set drop
        else
            drop drop
        end
        rdrop rdrop
        ret
    end

    # try to expand in place
    dup h_block_size over +
    dup h_block_alloc? 0 == if
        over h_block_size
        over h_block_size
        +
        dup 1 rpick >= if
            1 pick h_free_list_remove
            dup 1 rpick -
            dup 32 >= if
                3 pick 1 rpick +
                swap 0 h_block_set
                h_free_list_insert
                drop
                drop
                swap drop
                1 rpick 1 h_block_set drop
            else
                drop
                swap drop
                rot drop
                1 h_block_set drop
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
    over halloc dup 0 == if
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
    r> hfree
    rdrop rdrop
end

# dump_blocks [*] -> [*]
# Debug helper: print free list blocks and sizes.
word dump_blocks
    "free list:" puts
    h_free_head@
    while dup 0 != do
        "block addr: " write_buf dup puti cr
        "block size: " write_buf dup h_block_size puti cr
        h_free_next@
    end
    drop
end

