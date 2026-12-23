import stdlib.sl
import ../stdlib/hashmap.sl

# Insert and delete in turn with 716 of 1024 slots live (just under the
# 70% limit): the tombstones must not make every few inserts rebuild the
# table (200000 rounds took 7 s that way, 0.04 s now).

word main
    1024 hm_new
    716 for r@ dup hm_set end
    200000 for
        200000 r@ - 717 + dup hm_set
        200000 r@ - 1 + hm_remove drop
    end
    dup hm_len puti cr
    200716 hm_get puti 32 putc puti cr       # the last key in
    1 hm_get puti 32 putc puti cr            # 0 0
    hm_free 0
end
