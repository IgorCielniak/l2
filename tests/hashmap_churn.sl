import stdlib.sl
import ../stdlib/hashmap.sl

# Inserting and deleting new keys in turn fills a map with tombstones; a
# probe stops only at an empty slot, so with none left an insert or a
# missing key's lookup never ended.  The map is rebuilt (at its size)
# when live entries and tombstones together pass the load limit.

word main
    8 hm_new
    100 1 hm_set 200 2 hm_set     # two that stay
    1000 for r@ 1000 + r@ hm_set r@ 1000 + hm_del drop end
    "churned" puts
    123456 hm_get puti 32 putc puti cr        # 0 0
    100 hm_get puti 32 putc puti cr           # 1 1
    200 hm_get puti 32 putc puti cr           # 1 2
    dup hm_count puti 32 putc dup hm_capacity puti cr
    # growth with tombstones about
    "grow" puts
    500 for r@ r@ 7 * hm_set end
    dup hm_count puti cr
    250 for r@ 2 * hm_del drop end
    0 swap 500 for r@ hm_get nip rot + swap end swap puti cr    # 250
    dup hm_count puti cr
    hm_clear dup hm_count puti cr
    hm_free 0
end
