import stdlib.sl
import lang/gvars.sl
import lang/short_circuit.sl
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
# The default heap's mapped regions are of a multiple of 2 MiB, a huge page; for
# all but the first the kernel is asked for huge pages, as filling fresh memory
# takes most of its time in the page faults (a heap a little over 1 MiB stays small).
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
# A freed block of up to 536 bytes is first only put aside, as it is, in the
# list of the kept ones of exactly its size, from where the next allocation of
# that size has it back: most programs free and allocate the same few sizes
# over and over, and merging and cutting the blocks each time is several times
# the work.  To the heap a kept block is an allocated one (but not a live one:
# halloc_count leaves it out).  When the kept ones are more than 256 KiB, or more
# than 64 KiB and the top would be cut, or an
# allocation would need a new region, all of them are freed for good.  A kept
# block's first payload cell is the next one.
#
# State (_H_STATE_SIZE bytes):
#   [0]   1 once the heap is initialized    [8]  the top, or 0
#   [16]  the newest region          [24]  the smallest region mapped
#   [32]  live allocations           [40]  1 while the static region is used
#   [48]  the spare region           [56]  the lists' bits (two cells)
#   [72]  the lists: their first blocks (128 cells)
#   [1096]  the first kept block of each size: 32, 40, ... 536 (64 cells)
#   [1608]  the kept blocks' bytes
const _H_STATE_SIZE 1616

# A kept list's place in the state, less the size of its blocks.
const __H_KEPT 1064

[*] -> [*]
word __h_state_reserve
    "alignb 16" ct-output-append-bss
    "h_state_global: resb 1616" ct-output-append-bss
end
immediate compile-only
__h_state_reserve

# The heap's state.
[*] -> [* | addr:ptr:rax]
:asm h_state { lea rax, [rel h_state_global] }
;

# The static region: 1 MiB in .bss (16-byte aligned, as its first block's
# payload then is; payloads are 8-byte aligned).
[*] -> [*]
word __hma_reserve
    "alignb 16" ct-output-append-bss
    "hma_static_region: resb 1048576" ct-output-append-bss
end
immediate compile-only
__hma_reserve

# The static region's address.
[*] -> [* | addr:ptr:rax]
:asm _hma_static { lea rax, [rel hma_static_region] }
;

# ---- State accessors ----

# 1 once the heap is initialized (hinit), 0 before that and after
# hshutdown.
[*] -> [* | bool]
word _h_init_flag@
    h_state @
end

# Sets the initialized flag; nothing else changes.
[* | bool] -> [*]
word __h_init_flag!
    h_state swap !
end

# No free block, and none kept.
[*] -> [*]
word __h_no_free
    h_state 8 + 0 ! h_state 56 + 0 ! h_state 64 + 0 !
    h_state 1096 + 520 0 memset_bytes
end

# The newest of the mapped regions (its base), or 0.
[*] -> [* | region:ptr]
word _h_regions@
    h_state 16 + @
end

# Sets the first node of the region list.
[* | region:ptr] -> [*]
word __h_regions!
    h_state 16 + swap !
end

# The smallest region mapped when the heap grows (set by hinit).
[*] -> [* | bytes:int]
word __h_grow_size@
    h_state 24 + @
end

# Sets the smallest region mapped when the heap grows.
[* | bytes:int] -> [*]
word __h_grow_size!
    h_state 24 + swap !
end

# The number of live halloc allocations; when hfree brings it to 0 the
# heap is shut down.
[*] -> [* | count:int]
word halloc_count
ifdef __L2_CHECK_MEMORY
    _mc_on? if _mc_live else h_state 32 + @ end
elsedef
    h_state 32 + @
endif
end

# Sets the live allocation count.
[* | count:int] -> [*]
word __h_alloc_count!
    h_state 32 + swap !
end

# 1 while the static region is one of the heap's regions.
[*] -> [* | bool]
word _h_static_used@
    h_state 40 + @
end

# Sets whether the static region is in use.
[* | bool] -> [*]
word __h_static_used!
    h_state 40 + swap !
end

# The emptied mapped region kept for the heap's next growth, or 0.
[*] -> [* | region:ptr]
word _h_spare@
    h_state 48 + @
end

# Sets the spare region.
[* | region:ptr] -> [*]
word __h_spare!
    h_state 48 + swap !
end

# ---- Region accessors ----

[* | region:ptr] -> [* | prev:any]
word __h_region_prev@
    @
end

[* | region:ptr] -> [* | next:any]
word _h_region_next@
    8 + @
end

[* | region:ptr] -> [* | size:any]
word _h_region_size@
    16 + @
end

# ---- Helpers ----

[* | size:int] -> [* | aligned:int]
word __h_align
    7 + 7 bnot band
end

[* | size:int] -> [* | aligned:int]
word __h_page_align
    4095 + 4095 bnot band
end

[* | size_flags:int] -> [* | size:int]
word __h_mask_size
    1 bnot band
end

[* | block:ptr] -> [* | size:int]
word __h_block_size
    @ __h_mask_size
end

[* | block:ptr] -> [* | bool]
word __h_block_alloc?
    @ 1 band
end

# Writes header/footer with size|flag. Size includes header+footer.
[*, block:a, size:int | bool] -> [* | block:a]
word __h_block_set
    rot >r
    bor
    dup r@ swap !
    dup __h_mask_size r@ + 8 - swap !
    r>
end

# The block a payload of size bytes takes; 0 for a size of 0 or less, or
# one too large to have (over 2^62 bytes, which would overflow).
[* | size:int] -> [* | block_size:int]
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

# The number of x's highest bit that is set (x is not 0).
[* | x:int:rax] -> [* | n:int:rax]
:asm __h_high_bit { bsr rax, rax } ;

# The number of x's lowest bit that is set (x is not 0).
[* | x:int:rax] -> [* | n:int:rax]
:asm __h_low_bit { bsf rax, rax } ;

# The list for free blocks of the size: by size / 8 up to 536 bytes, then by
# its highest bit and the two after it.
[* | size:int] -> [* | list:int]
word __h_list_of
    dup 544 < if 32 - 3 shr ret end
    dup __h_high_bit 2 -
    let size shift in
        size shift shr shift 4 * + 32 + 127 min
    end
end

# Puts the free block (its header and footer written) first in its list.
[* | block:ptr] -> [*]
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

# Takes a free block out of its list.
[* | block:ptr] -> [*]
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

# Writes the header and the footer of a free block.
[*, block:ptr | size:int] -> [*]
inline word __h_free_block 2dup ! dup rot + 8 - swap ! end

# A block of size bytes with rest more after it: those are a free block of
# their own when they can be one; the size left for the block.
[*, block:ptr, size:int | rest:int] -> [* | size:int]
word __h_rest
    let block size rest in
        rest 32 < if size rest + ret end
        block size + rest __h_free_block
        block size + __h_free_list_insert
        size
    end
end

# A block for size bytes, counted as a live one: from the lists, then off
# the top's start; 0 when there is none (or the heap is not initialized), or
# the size is 0 or less or too large.  Up to 536 bytes the first block of the
# first list of its size or a larger one that has a block, above one of its
# list (whose blocks are mostly large enough).
[* | size:int] -> [* | ptr]
word __h_take
    dup 1 - 4611686018427387904 u>= if drop 0 ret end
    # the block: its header and footer too, 32 bytes at least
    23 + 7 bnot band dup 32 < if drop 32 end
    h_state 0 0
    let need state block rest in
        need 544 < if
            # (a kept one is as it was when it was in use)
            state need + __H_KEPT + @ block!
            block if
                state need + __H_KEPT + block 8 + @ !
                state 1608 + dup @ need - !
                state 32 + 1 +!
                block 8 + ret
            end
            state 56 + @ need 32 - 3 shr shr rest!
            rest if state 40 + need + rest __h_low_bit 8 * + @ block! end
        elif state 64 + @ if
            need __h_find_large block!
        end
        block if
            block __h_unlink
            block @ need - rest!
            rest 32 < if
                rest need+!
            else
                block need + rest __h_free_block
                block need + __h_free_list_insert
            end
        else
            state 8 + @ block!
            # (with many kept, 0 too: __halloc_slow frees them first, or a program
            # that changes the size of its blocks would put more and more aside)
            block 0 == state 1608 + @ 65536 > or if 0 ret end
            block @ need - rest!
            rest 32 >= if
                block need + rest __h_free_block
                state 8 + block need + !
            else
                rest 0 < if 0 ret end
                rest need+!
                state 8 + 0 !
            end
        end
        block need 1 + !
        block need + 8 - need 1 + !
        state 32 + 1 +!
        block 8 +
    end
end

# A free block of need bytes or more, over 536, from the list for them
# (sixteen are looked at, as some are too small); 0 when there is none.
[* | need:int] -> [* | block:ptr]
word __h_find_large
    dup __h_list_of 16
    let need list n in
        h_state 64 + @ list 64 - shr 1 band 0 == if 0 ret end
        h_state list 8 * + 72 + @
        while n 0 > do
            dup 0 == if ret end
            dup @ need >= if ret end
            16 + @
            -1 n+!
        end
        drop 0
    end
end

# When the top is too small for a block of need bytes: a block of a list of
# large ones that is not is the top instead, and the old top goes to its
# list.  0 when there is none.
[* | need:int] -> [* | found:bool]
word __h_new_top
    h_state 64 + @ 0 == if drop 0 ret end
    dup __h_list_of 64 max h_state 0 0
    let need list state lists block in
        # (the lists from its own on: in the later ones every block will do)
        begin
            state 64 + @ list 64 - shr lists!
            lists 0 == if 0 ret end
            lists __h_low_bit list+!
            state list 8 * + 72 + @ block!
            while block and-if block @ need < end do block 16 + @ block! end
            block if break end
            1 list+!
            list 127 > if 0 ret end
        again
        block __h_unlink
        state 8 + @ state 8 + block !
        dup if __h_free_list_insert else drop end
        1
    end
end

# Frees a block of size bytes for good, merged with the free ones beside it:
# the region it was the last one of (not in a list then), or 0.
[*, block:ptr | size:int] -> [* | region:ptr|0]
word __h_merge
    0 h_state dup 8 + @
    let block size beside state top in
        # the block before it, by its footer
        block 8 - @ beside!
        beside 1 band not if
            block beside - block!
            beside size+!
            block top != if block __h_unlink end
        end
        block size + @ beside!
        beside 1 band not if
            block size + top == if
                block top!
            else
                block size + __h_unlink
            end
            beside size+!
        end
        block size __h_free_block
        block 8 - @ 17 == if
            # between its region's prologue and epilogue (the only blocks of
            # 16 bytes) the region is empty
            block size + @ 17 == if
                block top == if state 8 + 0 ! end
                block 40 - ret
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
        0
    end
end

# Frees the block: one of up to 536 bytes is kept.
# todo is 0, or what is left to do: a region that is empty now (not in a
# list then), plus 1 when no live allocation is left.
[* | ptr] -> [* | todo:any]
word __h_put
    dup 0 == if ret end
    h_state @ 0 == if drop 0 ret end
    8 - dup @ 1 - h_state
    let block size state in
        state 32 + @ 1 - dup 0 < if drop 0 else dup state 32 + swap ! 0 == end
        size 544 < if
            block 8 + state size + __H_KEPT + @ !
            state size + __H_KEPT + block !
            state 1608 + size +!
            # (with no live one left the heap is shut down)
            state 1608 + @ 262144 > if dup not if __h_free_kept end end
        else
            block size __h_merge +
        end
    end
end

# A block for size bytes off the top's start, when the top is twice as large at
# least; else 0.  One that had to move to grow will most likely grow again, and
# there it can where it is.
[* | size:int] -> [* | ptr|0]
word __h_take_top
    23 + 7 bnot band h_state dup 8 + @
    let need state block in
        need 544 < block 0 == or if 0 ret end
        block @ need 2 * < if 0 ret end
        block need + block @ need - __h_free_block
        state 8 + block need + !
        block need 1 + !
        block need + 8 - need 1 + !
        state 32 + 1 +!
        block 8 +
    end
end

# The block made one for size bytes (a size __h_req_block_size takes) where
# it is, giving to or taking from the free block after it; 0 when there is
# no room.
[*, ptr | size:int] -> [* | done:bool]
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
            beside @ rest+!
            rest 0 < if 0 ret end
            beside h_state 8 + @ == if
                # the top's start moves
                rest 32 < if
                    rest need+!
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

# Maps a region of bytes (whole pages, at least one; its one free block 56
# bytes smaller) and puts it first in the region list (nothing when the
# mapping fails).
[* | bytes:int] -> [*]
word __h_region_add
    __h_page_align
    dup 4096 < if drop 4096 end
    dup 1048576 <= _h_static_used@ 0 == and if
        drop 1048576 _hma_static
        1 __h_static_used!
    else
        # (the default heap's are of whole huge pages)
        __h_grow_size@ 1048576 >= if 2097151 + -2097152 band end
        _h_spare@ dup 0 != and-if dup _h_region_size@ 2 pick >= end if
            nip dup _h_region_size@ swap 0 __h_spare!
        else
            drop
ifdef __L2_HEAP_PROFILE
            dup _try_map
elsedef
            dup try_alloc
endif
            dup 0 == if 2drop ret end
            # in a heap that has a mapped region before it the kernel is asked for huge
            # pages (a page at a time is most of what filling fresh memory takes)
            over 2097151 band 0 == if
                _h_regions@ dup if _h_region_next@ end 0 != 2 pick 4194304 >= or if
                    2dup swap 14 syscall.madvise drop     # MADV_HUGEPAGE
                end
            end
        end
    end
    let size base in
        base 0 !
        base 8 + _h_regions@ !
        base 16 + size !
        _h_regions@ dup 0 != if base ! else drop end
        base __h_regions!
        base 24 + 16 1 __h_block_set drop
        # its free block is the top now, the top before in a list
        h_state 8 + @ dup if __h_free_list_insert else drop end
        h_state 8 + base 40 + size 56 - 0 __h_block_set !
        base size + 16 - 16 1 __h_block_set drop
    end
end

# Unmaps the region (the static one is marked free instead).
[* | region:ptr] -> [*]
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

# An emptied region of the live heap: the spare (the larger of it and the
# spare before, the other one unmapped), or marked free when static.
[* | region:ptr] -> [*]
word __h_region_retire
    dup _hma_static == if __h_region_release ret end
    _h_spare@ dup 0 == if drop __h_spare! ret end
    over _h_region_size@ over _h_region_size@ > if swap end
    __h_spare! __h_region_release
end

# Takes the region out of the list and retires it (__h_region_retire).
[* | region:ptr] -> [*]
word __h_unmap_region
    dup __h_region_prev@ over _h_region_next@
    let r prev next in
        prev 0 == if next __h_regions! else prev 8 + next ! end
        next 0 != if next prev ! end
        r __h_region_retire
    end
end

# ---- Init / Shutdown ----

# A heap of its own: one in use before is let go of, its blocks left as
# they are (the static region too, then: it stays theirs, and this heap
# and the later ones map their regions).
[* | heap_bytes:int] -> [*]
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
[*] -> [*]
word __hshutdown_heap
elsedef
ifdef __L2_HEAP_PROFILE
[*] -> [*]
word __hshutdown_heap
elsedef
# Releases all allocator regions and resets allocator state.
[*] -> [*]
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

# Releases all allocator regions and resets allocator state.
[*] -> [*]
word hshutdown 1 _mc_forget_kind __hshutdown_heap end
endif
ifdef __L2_HEAP_PROFILE

# Releases all allocator regions and resets allocator state.
[*] -> [*]
word hshutdown _hp_clear __hshutdown_heap end
endif

# What hinit does for the default heap, whose region is the static one (not
# in use).
[*] -> [*]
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

# (hinit of the default size)
[*] -> [*]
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

# A new region with a free block of at least min_bytes.
[* | min_bytes:int] -> [*]
word __h_grow
    56 + __h_grow_size@ max
    __h_region_add
end

# ---- Public API ----

# halloc without the lock.
[* | size:int] -> [* | ptr]
word __halloc
ifdef __L2_HEAP_PROFILE
    dup dup __h_take dup if nip else drop __halloc_slow end
    dup rot 1 _hp_new
elsedef
    dup __h_take dup if nip ret end
    drop __halloc_slow
endif
end

# __halloc when the free lists have no block for the size.
[* | size:int] -> [* | ptr]
word __halloc_slow
    dup __h_req_block_size
    let size need in
        _h_init_flag@ 0 == if
            __h_ensure_init
            need 0 == if 0 ret end
            size __h_take dup if ret end drop
        end
        need 0 == if 0 ret end
        __h_free_kept
        size __h_take dup if ret end drop
        need __h_new_top not if need __h_grow end
        size __h_take
    end
end noinline

# The kept blocks freed for good.
[*] -> [*]
word __h_free_kept
    h_state 1608 + 0 !
    h_state 1096 + let lists in
        64 for i in
            lists i cells + dup @ swap 0 !
            while dup do
                dup 8 + @ swap i cells 32 + __h_merge dup if __h_unmap_region else drop end
            end
            drop
        end
    end
end noinline

# hfree without the lock.
[* | ptr] -> [*]
word __hfree
ifdef __L2_HEAP_PROFILE
    dup 0 _hp_gone
endif
    __h_put dup if __hfree_rest else drop end
end

# What __h_put left: the heap shut down after its last live block (which
# lets go of the emptied region too), or the emptied region let go of.
[* | todo:int] -> [*]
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

# hrealloc without the lock.
[*, ptr | new_size:int] -> [* | new_ptr:ptr]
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
    dup __h_take_top dup if
ifdef __L2_HEAP_PROFILE
        dup rot 1 _hp_new
elsedef
        nip
endif
    else
        drop __halloc
    end
    dup 0 == if nip ret end
    2dup swap dup 8 - __h_block_size 16 - memcpy 2drop
    swap __hfree
end

# The lock the entry points take once threads run (core.sl's _tls_lock):
# one heap for every thread.
global __hma_lock

# (The entry points are a test and a jump: the locked calls are words of
# their own, so that a caller's code holds no copy of them.)

[* | size:int] -> [* | ptr]
word __halloc_locked __hma_lock _tls_lock __halloc __hma_lock _tls_unlock end noinline

[* | ptr] -> [*]
word __hfree_locked __hma_lock _tls_lock __hfree __hma_lock _tls_unlock end noinline

[*, ptr | new_size:int] -> [* | new_ptr:ptr]
word __hrealloc_locked __hma_lock _tls_lock __hrealloc __hma_lock _tls_unlock end noinline

# Whether an allocation or a free is under way (its lock taken; before
# threads run it takes none): for a signal handler, which must not
# allocate then.
ifdef __L2_HEAP_PROFILE
[*] -> [* | bool]
word hlocked? __hma_lock @ _hp_busy? bor 0 != end
elsedef
[*] -> [* | bool]
word hlocked? __hma_lock @ 0 != end
endif

# The heap's lock let go of, whoever holds it: for a handler that leaves
# (a throw) an allocation or a free that faulted.
[*] -> [*]
word hlock_reset 0 __hma_lock! end

# For a crash handler, when the heap may be damaged or its lock held by
# the code that faulted: a new heap in its place.  The blocks of the old
# one can still be read; do not free or resize them.
[*] -> [*]
word heap_abandon
    hlock_reset
    0 __h_spare!
    1048576 hinit
end

ifdef __L2_CHECK_MEMORY
# (--check-memory: the blocks are memcheck.sl's, their raw blocks these;
# at compile time, where memcheck.sl is off, they are the plain ones)

[* | rawsize:int] -> [* | raw:ptr]
word _mc_hma_get _threads_on? if __halloc_locked else __halloc end end

[*, raw:ptr | rawsize:int] -> [*]
word _mc_hma_put drop _threads_on? if __hfree_locked else __hfree end end

[* | size:int] -> [* | own ptr|0]
word try_halloc
    _mc_on? not if _mc_hma_get ret end
    1 &_mc_hma_get &_mc_hma_put "try_halloc" _mc_alloc
end noinline allocator heap
must-use

[* | size:int] -> [* | ptr]
word __halloc_failed
    dup 0 <= if drop 0 ret end
    _oom_call
    dup try_halloc
    dup 0 == if drop "halloc" _oom_die else nip end
end

[* | size:int] -> [* | own ptr]
word halloc
    _mc_on? not if dup try_halloc dup 0 == if drop __halloc_failed else nip end ret end
    dup 1 &_mc_hma_get &_mc_hma_put "halloc" _mc_alloc
    dup 0 == if drop __halloc_failed else nip end
end noinline allocator heap
must-use

[* | own ptr] -> [*]
word hfree _mc_on? not if 0 _mc_hma_put ret end 1 "hfree" _mc_free drop end noinline allocator heap

[*, ptr | new_size:int] -> [* | new_ptr:ptr]
word __hrealloc_any
    _mc_on? not if _threads_on? if __hrealloc_locked else __hrealloc end ret end
    dup 0 == if drop 1 "try_hrealloc" _mc_free drop 0 ret end
    1 &_mc_hma_get &_mc_hma_put "try_hrealloc" _mc_realloc drop
end noinline

[*, ptr | new_size:int] -> [* | new_ptr:ptr|0]
word try_hrealloc __hrealloc_any end
must-use

[*, ptr | size:int] -> [* | new_ptr:ptr]
word __hrealloc_failed
    _oom_call
    dup >r
    __hrealloc_any
    dup 0 == if drop r> "hrealloc" _oom_die end
    rdrop
end

[*, own ptr | new_size:int] -> [* | own new_ptr:ptr]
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
end noinline allocator heap
must-use

elsedef
# A block of at least size bytes, or 0 when none can be had; never ends the program.
# On success the allocation count goes up.  Safe from any number of threads.
[* | size:int] -> [* | own ptr|0]
word try_halloc
    _threads_on? if __halloc_locked else __halloc end
end noinline allocator heap
must-use

[* | size:int] -> [* | ptr]
word __halloc_failed
    dup 0 <= if drop 0 ret end     # no bytes asked: no block, as before
    _oom_call
    dup try_halloc
    dup 0 == if drop "halloc" _oom_die else nip end
end

[* | size:int] -> [* | ptr]
word __halloc_any
ifdef __L2_HEAP_PROFILE
    dup _threads_on? if __halloc_locked else __halloc end
elsedef
    dup _threads_on? if __halloc_locked else __halloc_slow end
endif
    dup 0 == if drop __halloc_failed else nip end
end noinline

# A block of at least size bytes; on success the allocation count goes up.  When none can be
# had the out-of-memory handler (oom_handler) is called, if one is set, and the allocation is
# tried again; then the program ends with a message on standard error (try_halloc returns 0
# instead).  Safe from any number of threads.
[* | size:int] -> [* | own ptr]
word halloc
ifndef __L2_HEAP_PROFILE
    # (one thread, and a block in the free lists: at once)
    _threads_on? not if dup __h_take dup if nip ret end drop end
endif
    __halloc_any
end noinline allocator heap
must-use

# Frees a block from halloc or hrealloc (0: nothing); the count goes down,
# and at 0 the heap's regions are let go of (hshutdown).
[* | own ptr] -> [*]
word hfree
    _threads_on? if __hfree_locked ret end
ifdef __L2_HEAP_PROFILE
    __hfree
elsedef
    __h_put dup if __hfree_rest else drop end
endif
end noinline allocator heap

[*, ptr | new_size:int] -> [* | new_ptr:ptr]
word __hrealloc_any
    _threads_on? if __hrealloc_locked else __hrealloc end
end noinline

# hrealloc that never ends the program: 0 when no block of the new size can be had (the old
# block stays allocated), and for a new_size of 0, which frees it.
[*, ptr | new_size:int] -> [* | new_ptr:ptr|0]
word try_hrealloc __hrealloc_any end
must-use

[*, ptr | size:int] -> [* | new_ptr:ptr]
word __hrealloc_failed
    _oom_call
    dup >r
    __hrealloc_any
    dup 0 == if drop r> "hrealloc" _oom_die end
    rdrop
end

# As C's realloc: a block of new_size bytes holding the old one's first bytes (0 for a new_size
# of 0, which frees it).  When none can be had the out-of-memory handler is called, if one is
# set, and it is tried again; then the program ends with a message on standard error.
[*, own ptr | new_size:int] -> [* | own new_ptr:ptr]
word hrealloc
    dup 0 == if __hrealloc_any ret end
    2dup __hrealloc_any
    dup 0 == if drop __hrealloc_failed else nip nip end
end noinline allocator heap
must-use
endif

[* | block:ptr] -> [*]
word __h_dump_block
    "block addr: " write_buf dup as int puti cr
    "block size: " write_buf __h_block_size puti cr
end

# Debug helper: prints the free blocks, and the ones that are kept.
[*] -> [*]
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
    h_state 1608 + @ if "kept:" puts end
    64 for i in
        h_state 1096 + i cells + @
        while dup do dup __h_dump_block 8 + @ end
        drop
    end
end
