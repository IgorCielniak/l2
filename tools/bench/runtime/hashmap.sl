import stdlib.sl
import hashmap.sl

# 2000000 inserts into a hash map (growing from 16 slots), then a lookup of
# each key; prints the sum of the values found.
word main
    16 hm_new
    2000000 for r@ dup 3 * hm_set end
    0 2000000 for swap dup r@ hm_find drop rot + end
    puti cr
    hm_free
    0
end
