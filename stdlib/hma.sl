import stdlib.sl
import gvars.sl
ifdef __L2_CHECK_MEMORY
import memcheck.sl
endif

# hma - heap memory allocator

# Heap allocator (free lists by size) with split/coalesce + realloc.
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

# One free block is the top, which a block is cut off the start of when no
# list has one of about its size.  The others are in 128 lists by size: 64
# for the sizes 32, 40, ... 536 each, then four for each power of 2 from 512
# (512, 640, 768 and 896 and up, 1024, ...), the last one for all from 28
# MiB on.  Two cells of bits say which lists have a block (a list's cell
# means nothing while its bit is 0).
#
# State (_H_STATE_SIZE bytes):
#   [0]   1 once the heap is initialized    [8]  the top, or 0
#   [16]  the newest region          [24]  the smallest region mapped
#   [32]  live allocations           [40]  1 while the static region is used
#   [48]  the spare region           [56]  the lists' bits (two cells)
#   [72]  the lists: their first blocks (128 cells)
const _H_STATE_SIZE 1096

#__h_state_reserve [*] -> [*]
word __h_state_reserve
    "alignb 16" ct-output-append-bss
    "h_state_global: resb 1096" ct-output-append-bss
end
immediate compile-only
__h_state_reserve

#h_state [*] -> [* | addr:ptr]
# The heap's state.
:asm h_state [*] -> [* | addr:ptr:rax] { lea rax, [rel h_state_global] }
;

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
    h_state swap !
end

#__h_no_free [*] -> [*]
# No free block.
word __h_no_free
    h_state 8 + 0 ! h_state 56 + 0 ! h_state 64 + 0 !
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

# ---- Free lists ----

# (Two cells of a free block link it: the one before it in its list, 0 for
# the first, and the one after, 0 for the last.)

#__h_high_bit [* | x:int] -> [* | n:int]
# The number of x's highest bit that is set (x is not 0).
:asm __h_high_bit [* | x:int:rax] -> [* | n:int:rax] { bsr rax, rax } ;

#__h_low_bit [* | x:int] -> [* | n:int]
# The number of x's lowest bit that is set (x is not 0).
:asm __h_low_bit [* | x:int:rax] -> [* | n:int:rax] { bsf rax, rax } ;

#__h_list_of [* | size:int] -> [* | list:int]
# The list for free blocks of the size: by size / 8 up to 536 bytes, then by
# its highest bit and the two after it.
word __h_list_of
    dup 544 < if 32 - 3 shr ret end
    dup __h_high_bit 2 -
    let size shift in
        size shift shr shift 4 * + 32 + 127 min
    end
end

#__h_free_list_insert [* | block:ptr] -> [*]
# Puts the free block (its header and footer written) first in its list.
word __h_free_list_insert
    dup @ dup 544 < if 32 - 3 shr else __h_list_of end
    h_state 0
    let block list state was in
        state list 6 shr 8 * + 56 + dup @ 1 list 63 band shl
        # (the list's cell means nothing while its bit is 0)
        2dup band if state list 8 * + 72 + @ was! end
        bor !
        block 8 + 0 !
        block 16 + was !
        was if was 8 + block ! end
        state list 8 * + 72 + block !
    end
end

#__h_unlink [* | block:ptr] -> [*]
# Takes a free block out of its list.
word __h_unlink
    dup 16 + @
    let block next in
        next if next 8 + block 8 + @ ! end
        block 8 + @ if block 8 + @ 16 + next ! ret end
        # (it was the first)
        block @ dup 544 < if 32 - 3 shr else __h_list_of end
        next if 8 * h_state + 72 + next ! ret end
        dup 6 shr 8 * h_state + 56 + dup @ rot 63 band 1 swap shl bxor !
    end
end

#__h_free_block [*, block:ptr | size:int] -> [*]
# Writes the header and the footer of a free block.
inline word __h_free_block 2dup ! dup rot + 8 - swap ! end

#__h_rest [*, block:ptr, size:int | rest:int] -> [* | size:int]
# A block of size bytes with rest more after it: those are a free block of
# their own when they can be one; the size left for the block.
word __h_rest
    let block size rest in
        rest 32 < if size rest + ret end
        block size + rest __h_free_block
        block size + __h_free_list_insert
        size
    end
end

#__h_take [* | size:int] -> [* | ptr:ptr]
# A block for size bytes, counted as a live one: from the lists, then off
# the top's start; 0 when there is none (or the heap is not initialized), or
# the size is 0 or less or too large.  Up to 536 bytes the first block of the
# first list of its size or a larger one that has a block, above one of its
# list (whose blocks are mostly large enough).
word __h_take
    dup 1 - 4611686018427387904 u>= if drop 0 ret end
    # the block: its header and footer too, 32 bytes at least
    23 + 7 bnot band dup 32 < if drop 32 end
    h_state 0 0
    let need state block rest in
        need 544 < if
            state 56 + @ need 32 - 3 shr shr rest!
            rest if state 40 + need + rest __h_low_bit 8 * + @ block! end
        elif state 64 + @ if
            need __h_find_large block!
        end
        block if
            block __h_unlink
            block @ need - rest!
            rest 32 < if
                need rest + need!
            else
                block need + rest __h_free_block
                block need + __h_free_list_insert
            end
        else
            state 8 + @ block!
            block 0 == if 0 ret end
            block @ need - rest!
            rest 32 >= if
                block need + rest __h_free_block
                state 8 + block need + !
            else
                rest 0 < if 0 ret end
                need rest + need!
                state 8 + 0 !
            end
        end
        block need 1 + !
        block need + 8 - need 1 + !
        state 32 + 1 +!
        block 8 +
    end
end

#__h_find_large [* | need:int] -> [* | block:ptr]
# A free block of need bytes or more, over 536, from the list for them
# (sixteen are looked at, as some are too small); 0 when there is none.
word __h_find_large
    dup __h_list_of 16
    let need list n in
        h_state 64 + @ list 64 - shr 1 band 0 == if 0 ret end
        h_state list 8 * + 72 + @
        while n 0 > do
            dup 0 == if ret end
            dup @ need >= if ret end
            16 + @
            n 1 - n!
        end
        drop 0
    end
end

#__h_new_top [* | need:int] -> [* | found:flag]
# When the top is too small for a block of need bytes: a block of a list of
# large ones that is not is the top instead, and the old top goes to its
# list.  0 when there is none.
word __h_new_top
    h_state 64 + @ 0 == if drop 0 ret end
    dup __h_list_of 64 max h_state 0 0
    let need list state lists block in
        # (the lists from its own on: in the later ones every block will do)
        begin
            state 64 + @ list 64 - shr lists!
            lists 0 == if 0 ret end
            lists __h_low_bit list + list!
            state list 8 * + 72 + @ block!
            while block if block @ need < else 0 end do block 16 + @ block! end
            block if break end
            list 1 + list!
            list 127 > if 0 ret end
        again
        block __h_unlink
        state 8 + @ state 8 + block !
        dup if __h_free_list_insert else drop end
        1
    end
end

#__h_put [* | ptr:ptr] -> [* | todo]
# Frees the block, merged with the free ones beside it.  todo is 0, or what
# is left to do: the region the block was the last one of (not in a list
# then), plus 1 when no live allocation is left.
word __h_put
    dup 0 == if ret end
    h_state @ 0 == if drop 0 ret end
    8 - dup @ 1 - 0 h_state dup 8 + @
    let block size beside state top in
        # the block before it, by its footer
        block 8 - @ beside!
        beside 1 band not if
            block beside - block!
            size beside + size!
            block top != if block __h_unlink end
        end
        block size + @ beside!
        beside 1 band not if
            block size + top == if
                block top!
            else
                block size + __h_unlink
            end
            size beside + size!
        end
        block size __h_free_block
        block 8 - @ 17 == if
            # between its region's prologue and epilogue (the only blocks of
            # 16 bytes) the region is empty
            block size + @ 17 == if
                block top == if state 8 + 0 ! end
                state 32 + @ dup 0 > if
                    1 - dup state 32 + swap ! 0 == block + 40 - ret
                end
                drop block 40 - ret
            end
        end
        block top == if
            state 8 + top !
        elif top 0 == size 544 >= and if
            # (a large block does for a top when there is none)
            state 8 + block !
        else
            block __h_free_list_insert
        end
        state 32 + @ dup 0 <= if drop 0 ret end
        1 - dup state 32 + swap !
        0 ==
    end
end

#__h_resize [*, ptr:ptr | size:int] -> [* | done:flag]
# The block made one for size bytes (a size __h_req_block_size takes) where
# it is, giving to or taking from the free block after it; 0 when there is
# no room.
word __h_resize
    23 + 7 bnot band 32 max swap 8 - dup @ 1 - 0
    let need block rest beside in
        # (rest: what is over, first of the block alone)
        block rest + beside!
        rest need - rest!
        rest 0 >= rest 32 < and if 1 ret end
        beside @ 1 band if
            rest 0 < if 0 ret end
            block need rest __h_rest need!
        else
            rest beside @ + rest!
            rest 0 < if 0 ret end
            beside h_state 8 + @ == if
                # the top's start moves
                rest 32 < if
                    need rest + need!
                    h_state 8 + 0 !
                else
                    block need + rest __h_free_block
                    h_state 8 + block need + !
                end
            else
                beside __h_unlink
                block need rest __h_rest need!
            end
        end
        block need 1 + !
        block need + 8 - need 1 + !
        1
    end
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
ifdef __L2_HEAP_PROFILE
            dup _try_map
elsedef
            dup try_alloc
endif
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
        # its free block is the top now, the top before in a list
        h_state 8 + @ dup if __h_free_list_insert else drop end
        h_state 8 + base @ 40 + size @ 56 - 0 __h_block_set !
        base @ size @ + 16 - 16 1 __h_block_set drop
    end
end

# __h_region_release [* | region] -> [*]
# Unmaps the region (the static one is marked free instead).
word __h_region_release
    dup _hma_static == if
        drop 0 __h_static_used!
    else
ifdef __L2_HEAP_PROFILE
        dup _h_region_size@ munmap drop
elsedef
        dup _h_region_size@ free
endif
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

# ---- Init / Shutdown ----

# A heap of its own: one in use before is let go of, its blocks left as
# they are (the static region too, then: it stays theirs, and this heap
# and the later ones map their regions).
#hinit [* | heap_bytes:int] -> [*]
word hinit
ifdef __L2_CHECK_MEMORY
    1 _mc_forget_kind
endif
    __h_no_free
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
ifdef __L2_HEAP_PROFILE
#__hshutdown_heap [*] -> [*]
word __hshutdown_heap
elsedef
# Releases all allocator regions and resets allocator state.
#hshutdown [*] -> [*]
word hshutdown
endif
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
    __h_no_free
    0 __h_grow_size!
    0 __h_alloc_count!
    0 __h_init_flag!
end
ifdef __L2_CHECK_MEMORY

#hshutdown [*] -> [*]
# Releases all allocator regions and resets allocator state.
word hshutdown 1 _mc_forget_kind __hshutdown_heap end
endif
ifdef __L2_HEAP_PROFILE

#hshutdown [*] -> [*]
# Releases all allocator regions and resets allocator state.
word hshutdown _hp_clear __hshutdown_heap end
endif

#__h_static_start [*] -> [*]
# What hinit does for the default heap, whose region is the static one (not
# in use).
word __h_static_start
    h_state _hma_static let state base in
        base 0 ! base 8 + 0 ! base 16 + 1048576 !
        base 24 + 17 ! base 32 + 17 !                    # the prologue
        base 40 + 1048520 __h_free_block                 # (the size less 56)
        base 1048560 + 17 ! base 1048568 + 17 !          # the epilogue
        state 1 ! state 8 + base 40 + !
        state 16 + base ! state 24 + 1048576 !
        state 32 + 0 ! state 40 + 1 !
        state 56 + 0 ! state 64 + 0 !
    end
end

# __h_ensure_init [*] -> [*]
# (hinit of the default size)
word __h_ensure_init
    _h_init_flag@ 0 == if
ifdef __L2_CHECK_MEMORY
        1048576 hinit
elsedef
        _h_static_used@ if
            1048576 hinit
        else
            __h_static_start
        end
endif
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
ifdef __L2_HEAP_PROFILE
    dup dup __h_take dup if nip else drop __halloc_slow end
    dup rot 1 _hp_new
elsedef
    dup __h_take dup if nip ret end
    drop __halloc_slow
endif
end

#__halloc_slow [* | size:int] -> [* | ptr:ptr]
# __halloc when the free lists have no block for the size.
word __halloc_slow
    dup __h_req_block_size
    with size need in
        _h_init_flag@ 0 == if
            __h_ensure_init
            need @ 0 == if 0 ret end
            size @ __h_take dup if ret end drop
        end
        need @ 0 == if 0 ret end
        need @ __h_new_top not if need @ __h_grow end
        size @ __h_take
    end
end noinline

#__hfree [* | ptr:ptr] -> [*]
# hfree without the lock.
word __hfree
ifdef __L2_HEAP_PROFILE
    dup 0 _hp_gone
endif
    __h_put dup if __hfree_rest else drop end
end

#__hfree_rest [* | todo:int] -> [*]
# What __h_put left: the heap shut down after its last live block (which
# lets go of the emptied region too), or the emptied region let go of.
word __hfree_rest
    dup 1 band if
        drop
ifdef __L2_CHECK_MEMORY
        __hshutdown_heap
elsedef
ifdef __L2_HEAP_PROFILE
        __hshutdown_heap
elsedef
        hshutdown
endif
endif
    else
        as ptr __h_unmap_region
    end
end noinline

#__hrealloc [*, ptr:ptr | new_size:int] -> [* | new_ptr:ptr]
# hrealloc without the lock.
word __hrealloc
    over 0 == if nip __halloc ret end
    dup 0 == if drop __hfree 0 ret end
    # a size below 0, or too large: no block (the old one stays)
    dup __h_req_block_size 0 == if 2drop 0 ret end
ifdef __L2_HEAP_PROFILE
    2dup __h_resize if over 0 _hp_gone over swap 1 _hp_new ret end
elsedef
    2dup __h_resize if drop ret end
endif
    # a new block, larger: the old one's bytes copied, the old one freed
    __halloc dup 0 == if nip ret end
    2dup swap dup 8 - __h_block_size 16 - memcpy 2drop
    swap __hfree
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
ifdef __L2_HEAP_PROFILE
word hlocked? __hma_lock @ _hp_busy? bor 0 != end
elsedef
word hlocked? __hma_lock @ 0 != end
endif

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

#halloc [* | size:int] -> [* | own ptr:ptr]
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

#hrealloc [*, own ptr:ptr | new_size:int] -> [* | own new_ptr:ptr]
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

#__halloc_any [* | size:int] -> [* | ptr:ptr]
word __halloc_any
ifdef __L2_HEAP_PROFILE
    dup _threads_on? if __halloc_locked else __halloc end
elsedef
    dup _threads_on? if __halloc_locked else __halloc_slow end
endif
    dup 0 == if drop __halloc_failed else nip end
end noinline

#halloc [* | size:int] -> [* | own ptr:ptr]
# A block of at least size bytes; on success the allocation count goes up.  When none can be
# had the out-of-memory handler (oom_handler) is called, if one is set, and the allocation is
# tried again; then the program ends with a message on standard error (try_halloc returns -12
# instead).  Safe from any number of threads.
word halloc
ifndef __L2_HEAP_PROFILE
    # (one thread, and a block in the free lists: at once)
    _threads_on? not if dup __h_take dup if nip ret end drop end
endif
    __halloc_any
end noinline
must-use

#hfree [* | ptr:ptr] -> [*]
# Frees a block from halloc or hrealloc (0: nothing); the count goes down,
# and at 0 the heap's regions are let go of (hshutdown).
word hfree
    _threads_on? if __hfree_locked ret end
ifdef __L2_HEAP_PROFILE
    __hfree
elsedef
    __h_put dup if __hfree_rest else drop end
endif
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

#hrealloc [*, own ptr:ptr | new_size:int] -> [* | own new_ptr:ptr]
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

#__h_dump_block [* | block] -> [*]
word __h_dump_block
    "block addr: " write_buf dup puti cr
    "block size: " write_buf __h_block_size puti cr
end

# Debug helper: print free list blocks and sizes.
#halloc_dump [*] -> [*]
word halloc_dump
    "free list:" puts
    0
    while dup 128 < do
        dup 64 / cells h_state 56 + + @ over 63 band shr 1 band if
            dup cells h_state 72 + + @
            while dup 0 != do dup __h_dump_block 16 + @ end
            drop
        end
        1 +
    end
    drop
    h_state 8 + @ dup if __h_dump_block else drop end
end
