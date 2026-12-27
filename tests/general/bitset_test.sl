# bitset.sl: set, clear, flip, counts, the next set bit, and the set operations.
import stdlib.sl
import bitset.sl
word all dup -1 begin over swap 1 + bitset_next dup 0 < if drop break end dup puti space again drop cr end
word main
  130 bitset_new
  0 bitset_add 63 bitset_add 64 bitset_add 129 bitset_add 130 bitset_add -1 bitset_add
  all dup bitset_count puti space dup 64 bitset_contains? puti dup 65 bitset_contains? puti dup 130 bitset_contains? puti cr
  64 bitset_remove 5 bitset_toggle 0 bitset_toggle all
  130 bitset_new 5 bitset_add 100 bitset_add
  2dup bitset_union all drop
  over 63 bitset_add drop
  2dup bitset_intersect all drop
  2dup bitset_subtract all drop
  bitset_free bitset_clear_all dup bitset_count puti cr bitset_free
  0
end
