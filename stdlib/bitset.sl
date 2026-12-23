# bitset - a fixed-size set of small integers, one bit each
#
#   1000 bitset_new          # room for 0 .. 999
#   dup 42 bitset_set
#   dup 42 bitset_has? ...   # 1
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

#bitset_new [* | n] -> [* | bs]
# A set of the numbers 0 .. n - 1, all clear (free it with bitset_free).
word bitset_new
    0 max dup 63 + 64 / 1 + cells halloc
    dup 2 pick 63 + 64 / 1 + cells memzero
    dup rot !
end

#bitset_free [* | bs] -> [*]
word bitset_free hfree end

#bitset_len [* | bs] -> [* | n]
# The number of bits (the n it was made with).
word bitset_len @ end

#__bitset_cells [* | bs] -> [* | cells]
word __bitset_cells @ 63 + 64 / end

#__bitset_at [*, bs | i] -> [*, cell_addr | mask]
# The cell holding bit i and the bit's mask.
word __bitset_at
    dup 6 shr 1 + cells rot + swap 63 band 1 swap shl
end

#__bitset_in? [*, bs | i] -> [* | flag]
word __bitset_in? swap @ u< end

#bitset_set [*, bs | i] -> [*]
# Adds i.
word bitset_set
    2dup __bitset_in? if __bitset_at over @ bor ! else 2drop end
end

#bitset_clear [*, bs | i] -> [*]
# Removes i.
word bitset_clear
    2dup __bitset_in? if __bitset_at bnot over @ band ! else 2drop end
end

#bitset_flip [*, bs | i] -> [*]
# Adds i when it is not there, else removes it.
word bitset_flip
    2dup __bitset_in? if __bitset_at over @ bxor ! else 2drop end
end

#bitset_has? [*, bs | i] -> [* | flag]
# 1 when i is in the set.
word bitset_has?
    2dup __bitset_in? if __bitset_at swap @ band 0 != else 2drop 0 end
end

#bitset_count [* | bs] -> [* | n]
# How many numbers are in the set.
word bitset_count
    0 swap dup __bitset_cells upto
        over swap 1 + cell@ popcount rot + swap
    end
    drop
end

#bitset_clear_all [* | bs] -> [* | bs]
# Removes every number.
word bitset_clear_all
    dup 8 + over __bitset_cells cells memzero
end

#bitset_next [*, bs | from] -> [* | i]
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

#__bitset_op [*, a, b | op] -> [* | a]
# Combines b into a cell by cell with the quotation op [*, x | y] -> [* | z]
# (over the cells both have).
word __bitset_op
    with a b op in
        a @ __bitset_cells b @ __bitset_cells min upto
            1 + dup a @ swap cell@ over b @ swap cell@ op @ qcall
            a @ -rot cell!
        end
        a @
    end
end

#__bitset_or [*, x | y] -> [* | z]
word __bitset_or bor end

#__bitset_and [*, x | y] -> [* | z]
word __bitset_and band end

#__bitset_andnot [*, x | y] -> [* | z]
word __bitset_andnot bnot band end

#bitset_union [*, a | b] -> [* | a]
# Adds every number of b to a.
word bitset_union q( __bitset_or ) __bitset_op end

#bitset_intersect [*, a | b] -> [* | a]
# Keeps in a only the numbers b has too.
word bitset_intersect q( __bitset_and ) __bitset_op end

#bitset_subtract [*, a | b] -> [* | a]
# Removes from a every number of b.
word bitset_subtract q( __bitset_andnot ) __bitset_op end
