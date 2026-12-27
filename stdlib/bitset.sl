# bitset - a fixed-size set of small integers, one bit each
#
#   1000 bitset_new          # room for 0 .. 999
#   42 bitset_add
#   dup 42 bitset_contains? ...   # 1
#   dup bitset_count ...     # 1
#   bitset_free
#
# Layout: [bs + 0] the number of bits, [bs + 8] the bits, 64 to a cell
# (bit i is bit i % 64 of cell i / 64).  Indexes outside 0 .. n - 1 are
# ignored by the setters and read as 0.

import stdlib.sl
import hma.sl
import arr.sl
import math.sl
import quot.sl

# A set of the numbers 0 .. n - 1, all clear (free it with bitset_free).
[* | n:int] -> [* | own bs:ptr]
word bitset_new
    0 max dup 63 + 64 / 1 + cells halloc
    dup 2 pick 63 + 64 / 1 + cells memzero
    dup rot !
end
must-use

[* | bs:ptr] -> [*]
word bitset_free hfree end

# The number of bits (the n it was made with).
[* | bs:ptr] -> [* | n:int]
word bitset_len @ end

[* | bs:ptr] -> [* | cells:int]
word __bitset_cells @ 63 + 64 / end

# The cell holding bit i and the bit's mask.
[*, bs:ptr | i:int] -> [*, cell_addr:ptr | mask:int]
word __bitset_at
    dup 6 shr 1 + cells rot + swap 63 band 1 swap shl
end

[*, bs:ptr | i:int] -> [* | bool]
word __bitset_in? swap @ u< end

# Adds i.
[*, bs:ptr | i:int] -> [* | bs:ptr]
word bitset_add
    2dup __bitset_in? if over swap __bitset_at over @ bor ! else drop end
end

# Removes i.
[*, bs:ptr | i:int] -> [* | bs:ptr]
word bitset_remove
    2dup __bitset_in? if over swap __bitset_at bnot over @ band ! else drop end
end

# Adds i when it is not there, else removes it.
[*, bs:ptr | i:int] -> [* | bs:ptr]
word bitset_toggle
    2dup __bitset_in? if over swap __bitset_at over @ bxor ! else drop end
end

# 1 when i is in the set.
[*, bs:ptr | i:int] -> [* | bool]
word bitset_contains?
    2dup __bitset_in? if __bitset_at swap @ band 0 != else 2drop 0 end
end

ifndef L2_NO_OLD_NAMES
# bitset_add, by its older name and with the set taken.
[*, bs:ptr | i:int] -> [*]
word bitset_set bitset_add drop end

# bitset_remove, by its older name and with the set taken.
[*, bs:ptr | i:int] -> [*]
word bitset_clear bitset_remove drop end

# bitset_toggle, by its older name and with the set taken.
[*, bs:ptr | i:int] -> [*]
word bitset_flip bitset_toggle drop end

# bitset_contains?, by its older name.
[*, bs:ptr | i:int] -> [* | bool]
word bitset_has? bitset_contains? end
endif

# How many numbers are in the set.
[* | bs:ptr] -> [* | n:int]
word bitset_count
    0 swap dup __bitset_cells for j in
        j over swap 1 + cell@ popcount rot + swap
    end
    drop
end

# Removes every number.
[* | bs:ptr] -> [* | bs:ptr]
word bitset_clear_all
    dup 8 + over __bitset_cells cells memzero
end

# The smallest number in the set at or above from, or -1.
[*, bs:ptr | from:int] -> [* | i:int]
word bitset_next
    0 max
    let bs i in
        begin
            i bs @ >= if -1 ret end
            bs i __bitset_at swap @ swap neg band
            # (the bits of the cell from bit i % 64 on)
            dup if
                ctz i -64 band + ret
            end
            drop
            i -64 band 64 + i!
        again
    end
end

# Combines b into a cell by cell with the quotation op
# (over the cells both have).
[*, a:ptr, b:ptr | op:(x:int y:int -> z:int)] -> [* | a:ptr]
word __bitset_op
    let a b op in
        a __bitset_cells b __bitset_cells min for j in
            j 1 + dup a swap cell@ over b swap cell@ op qcall
            a -rot cell!
        end
        a
    end
end

[*, int | y:int] -> [* | z:int]
word __bitset_or bor end

[*, int | y:int] -> [* | z:int]
word __bitset_and band end

[*, int | y:int] -> [* | z:int]
word __bitset_andnot bnot band end

# Adds every number of b to a.
[*, a:ptr | b:ptr] -> [* | a:ptr]
word bitset_union q( __bitset_or ) __bitset_op end

# Keeps in a only the numbers b has too.
[*, a:ptr | b:ptr] -> [* | a:ptr]
word bitset_intersect q( __bitset_and ) __bitset_op end

# Removes from a every number of b.
[*, a:ptr | b:ptr] -> [* | a:ptr]
word bitset_subtract q( __bitset_andnot ) __bitset_op end
