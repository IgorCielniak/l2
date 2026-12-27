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

#bitset_new [* | n:int] -> [* | own bs:ptr]
# A set of the numbers 0 .. n - 1, all clear (free it with bitset_free).
word bitset_new
    0 max dup 63 + 64 / 1 + cells halloc
    dup 2 pick 63 + 64 / 1 + cells memzero
    dup rot !
end
must-use

#bitset_free [* | bs:ptr] -> [*]
word bitset_free hfree end

#bitset_len [* | bs:ptr] -> [* | n:int]
# The number of bits (the n it was made with).
word bitset_len @ end

#__bitset_cells [* | bs:ptr] -> [* | cells:int]
word __bitset_cells @ 63 + 64 / end

#__bitset_at [*, bs:ptr | i:int] -> [*, cell_addr:ptr | mask:int]
# The cell holding bit i and the bit's mask.
word __bitset_at
    dup 6 shr 1 + cells rot + swap 63 band 1 swap shl
end

#__bitset_in? [*, bs:ptr | i:int] -> [* | flag:flag]
word __bitset_in? swap @ u< end

#bitset_add [*, bs:ptr | i:int] -> [* | bs:ptr]
# Adds i.
word bitset_add
    2dup __bitset_in? if over swap __bitset_at over @ bor ! else drop end
end

#bitset_remove [*, bs:ptr | i:int] -> [* | bs:ptr]
# Removes i.
word bitset_remove
    2dup __bitset_in? if over swap __bitset_at bnot over @ band ! else drop end
end

#bitset_toggle [*, bs:ptr | i:int] -> [* | bs:ptr]
# Adds i when it is not there, else removes it.
word bitset_toggle
    2dup __bitset_in? if over swap __bitset_at over @ bxor ! else drop end
end

#bitset_contains? [*, bs:ptr | i:int] -> [* | flag:flag]
# 1 when i is in the set.
word bitset_contains?
    2dup __bitset_in? if __bitset_at swap @ band 0 != else 2drop 0 end
end

ifndef L2_NO_OLD_NAMES
#bitset_set [*, bs:ptr | i:int] -> [*]
# bitset_add, by its older name and with the set taken.
word bitset_set bitset_add drop end

#bitset_clear [*, bs:ptr | i:int] -> [*]
# bitset_remove, by its older name and with the set taken.
word bitset_clear bitset_remove drop end

#bitset_flip [*, bs:ptr | i:int] -> [*]
# bitset_toggle, by its older name and with the set taken.
word bitset_flip bitset_toggle drop end

#bitset_has? [*, bs:ptr | i:int] -> [* | flag:flag]
# bitset_contains?, by its older name.
word bitset_has? bitset_contains? end
endif

#bitset_count [* | bs:ptr] -> [* | n:int]
# How many numbers are in the set.
word bitset_count
    0 swap dup __bitset_cells upto
        over swap 1 + cell@ popcount rot + swap
    end
    drop
end

#bitset_clear_all [* | bs:ptr] -> [* | bs:ptr]
# Removes every number.
word bitset_clear_all
    dup 8 + over __bitset_cells cells memzero
end

#bitset_next [*, bs:ptr | from:int] -> [* | i:int]
# The smallest number in the set at or above from, or -1.
word bitset_next
    0 max
    with bs i in
        begin
            i @ bs @ @ >= if -1 ret end
            bs @ i @ __bitset_at swap @ swap neg band
            # (the bits of the cell from bit i % 64 on)
            dup if
                ctz i @ -64 band + ret
            end
            drop
            i i @ -64 band 64 + !
        again
    end
end

#__bitset_op [*, a:ptr, b:ptr | op:Quot] -> [* | a:ptr]
# Combines b into a cell by cell with the quotation op [*, x:int | y:int] -> [* | z:int]
# (over the cells both have).
word __bitset_op
    let a b op in
        a __bitset_cells b __bitset_cells min upto
            1 + dup a swap cell@ over b swap cell@ op qcall
            a -rot cell!
        end
        a
    end
end

#__bitset_or [*, x:int | y:int] -> [* | z:int]
word __bitset_or bor end

#__bitset_and [*, x:int | y:int] -> [* | z:int]
word __bitset_and band end

#__bitset_andnot [*, x:int | y:int] -> [* | z:int]
word __bitset_andnot bnot band end

#bitset_union [*, a:ptr | b:ptr] -> [* | a:ptr]
# Adds every number of b to a.
word bitset_union q( __bitset_or ) __bitset_op end

#bitset_intersect [*, a:ptr | b:ptr] -> [* | a:ptr]
# Keeps in a only the numbers b has too.
word bitset_intersect q( __bitset_and ) __bitset_op end

#bitset_subtract [*, a:ptr | b:ptr] -> [* | a:ptr]
# Removes from a every number of b.
word bitset_subtract q( __bitset_andnot ) __bitset_op end
