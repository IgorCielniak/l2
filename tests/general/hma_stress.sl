import stdlib.sl
import gvars.sl
import arr.sl
import hma.sl

# Random halloc, hrealloc and hfree of blocks of many sizes: every block
# keeps its bytes, and the heap stays in order: in each region the blocks
# follow each other with the same size in header and footer, no two free
# ones side by side, and each free one is found where it should be (a block
# taken that was in no list, or a list with a block in use, would show as
# one of these soon).

const SLOTS 400

global seed
global blocks     # SLOTS records: address, size, first byte of the pattern
global bad

#rnd [* | n:int] -> [* | x:int]
word rnd
    seed @ 6364136223846793005 * 1442695040888963407 + dup seed!
    33 shr swap %
end
wrapping

#fail [*, addr:ptr | len:int] -> [*]
word fail bad @ 5 < if puts else 2drop end bad 1 +! end

#fill [*, p:ptr, n:int | b:int] -> [*]
word fill
    let p n b in
        # the first and the last bytes (all of a small block)
        n 64 min for j in j dup p + swap b + u8! end
        n 64 min for j in j dup p + n + 64 n min - swap b + 7 + u8! end
    end
end

#check [*, p:ptr, n:int | b:int] -> [*]
word check
    let p n b in
        n 128 >= if n 64 min for j in j dup p + u8@ swap b + 255 band != if "the start of a block" fail end end end
        n 64 min for j in j dup p + n + 64 n min - u8@ swap b + 7 + 255 band != if "the end of a block" fail end end
    end
end

#a-size [*] -> [* | n:int]
word a-size
    100 rnd let k in
        k 60 < if 200 rnd 1 + ret end
        k 85 < if 3000 rnd 1 + ret end
        k 99 < if 60000 rnd 1 + ret end
        1500000 rnd 1 +
    end
end

#walk [*] -> [* | free:int]
# The number of free blocks.
word walk
    0 _h_regions@
    while dup do
        dup dup _h_region_size@ + 16 - over 40 +
        1                                    # the block before is in use
        # free region end block was-used
        begin
            let end_ b used in
                b end_ == if used drop break end
                b end_ > if "a region's blocks" fail break end
                b @ -2 band let size in
                    size 32 < size 7 band or if "a block's size" fail break end
                    b size + 8 - @ b @ != if "a footer" fail end
                    b @ 1 band dup used or not if "free blocks side by side" fail end
                    let now in
                        now not if swap 1 + swap end
                        end_ b size + now
                    end
                end
            end
        again
        _h_region_next@
    end
    drop
end

#listed [*] -> [* | n:int]
# The number of blocks in the lists and the top, each checked.
word listed
    0
    h_state 8 + @ dup if @ 1 band if "the top is in use" fail end 1 + else drop end
    128 for i in
        h_state 56 + i 64 / cells + @ i 63 band shr 1 band if
            0 h_state 72 + i cells + @
            while dup do
                # n prev block
                dup @ 1 band if "a listed block in use" fail end
                dup 8 + @ 2 pick != if "a list's links" fail end
                rot 1 + -rot nip dup 16 + @
            end
            2drop
        end
    end
end

#slot [* | i:int] -> [* | rec:ptr]
word slot 24 * blocks @ + end

#step [*] -> [*]
word step
    SLOTS rnd slot let r in
        r @ if
            r @ r 8 + @ r 16 + @ check
            3 rnd if
                r @ hfree r 0 !
            else
                a-size let n in
                    r @ n hrealloc r swap !
                    r 8 + @ n min let kept in
                        # the bytes kept (an end that was cut off is not looked at)
                        r 8 + @ 128 >= if kept 64 min else 0 end for j in j dup r @ + u8@ swap r 16 + @ + 255 band != if "hrealloc's bytes" fail end end
                    end
                    r 8 + n !
                    r @ n r 16 + @ fill
                end
            end
        else
            a-size let n in
                r n halloc !
                r 8 + n !
                r 16 + 200 rnd !
                r @ n r 16 + @ fill
            end
        end
    end
end

word main
    SLOTS 24 * alloc blocks!
    99 seed!
    16 halloc                       # keeps the heap
    40 for
        150 for step end
        walk listed != if "a free block not listed" fail end
    end
    SLOTS for j in j slot dup @ dup if hfree else drop end 0 ! end
    walk listed != if "a free block not listed" fail end
    halloc_count puti cr
    hfree
    _h_regions@ 0 == _h_spare@ 0 == and puti cr
    bad @ 0 == if "ok" puts end
    blocks @ SLOTS 24 * free
    0
end
