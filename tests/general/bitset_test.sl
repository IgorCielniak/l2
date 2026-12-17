# bitset.sl: set, clear, flip, counts, the next set bit, and the set operations.
import stdlib.sl
import bitset.sl
word sp 32 putc end
word all dup -1 begin over swap 1 + bitset_next dup 0 < if drop break end dup puti sp again drop cr end
word main
  130 bitset_new
  dup 0 bitset_set dup 63 bitset_set dup 64 bitset_set dup 129 bitset_set dup 130 bitset_set dup -1 bitset_set
  all dup bitset_count puti sp dup 64 bitset_has? puti dup 65 bitset_has? puti dup 130 bitset_has? puti cr
  dup 64 bitset_clear dup 5 bitset_flip dup 0 bitset_flip all
  130 bitset_new dup 5 bitset_set dup 100 bitset_set
  2dup bitset_union all drop
  over 63 bitset_set
  2dup bitset_intersect all drop
  2dup bitset_subtract all drop
  bitset_free bitset_clear_all dup bitset_count puti cr bitset_free
  0
end
