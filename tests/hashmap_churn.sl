import stdlib.sl
import ../stdlib/hashmap.sl

# Inserting and deleting new keys in turn fills a map with tombstones; a
# probe stops only at an empty slot, so with none left an insert or a
# missing key's lookup never ended.  The map is rebuilt (at its size)
# when live entries and tombstones together pass the load limit.

word main
    8 hm_new
    100 1 hm_set 200 2 hm_set     # two that stay
    1000 for r@ 1000 + r@ hm_set r@ 1000 + hm_remove drop end
    "churned" puts
    dup 123456 hm_find puti 32 putc puti cr   # 0 0
    dup 100 hm_find puti 32 putc puti cr      # 1 1
    dup 200 hm_find puti 32 putc puti cr      # 1 2
    dup hm_len puti 32 putc dup hm_cap puti cr
    # growth with tombstones about
    "grow" puts
    500 for r@ r@ 7 * hm_set end
    dup hm_len puti cr
    250 for r@ 2 * hm_remove drop end
    0 swap 500 for dup r@ hm_find nip rot + swap end swap puti cr # 250
    dup hm_len puti cr
    hm_clear dup hm_len puti cr
    hm_free 0
end
