import stdlib.sl
import blk.sl
import dyn_arr.sl
import hashmap.sl
import pq.sl
import deque.sl
import strbuf.sl

# The containers grow past BLK_BIG bytes (from hma into a mapping of their own,
# grown with mremap) and keep their contents; each is freed with the size it has.

word main
    # blocks: both sides of the limit, a block grown across it
    BLK_BIG puti cr
    100 blk_alloc dup 77 ! 100 100 blk_realloc 77 over @ == puti cr
    100 BLK_BIG 3 * blk_realloc dup @ puti cr
    BLK_BIG 3 * BLK_BIG 6 * blk_realloc dup @ puti cr
    BLK_BIG 6 * blk_free
    BLK_BIG 2 + blk_alloc0 dup BLK_BIG 1 + + u8@ puti cr BLK_BIG 2 + blk_free
    64 blk_alloc0 dup 63 + u8@ puti cr 64 blk_free

    # dynamic array: 100000 cells is 800 KB
    4 da_new
    100000 for j in j da_push end
    dup da_len puti 32 putc dup 99999 da_get puti 32 putc dup 31337 da_get puti cr
    da_free

    # hash map: 40000 keys, 65536 slots of 17 bytes
    8 hm_new
    40000 for j in j dup 3 * hm_set end
    dup hm_len puti 32 putc dup 39999 hm_find puti puti 32 putc dup 40000 hm_find puti puti cr
    hm_free

    # priority queue: 20000 entries of 24 bytes
    pq_new
    20000 for j in j dup 20000 swap - swap pq_push end
    dup pq_len puti 32 putc pq_pop puti 32 putc puti cr
    pq_free

    # deque: 40000 cells grow to 65536
    8 dq_new
    40000 for j in j dq_push_back end
    dup dq_len puti 32 putc dup 39999 dq_get puti 32 putc dq_pop_front puti cr
    dq_free

    # string buffer: 300000 bytes, then detached
    16 strbuf_new
    300000 for j in j 26 % 65 + strbuf_append_char end
    dup strbuf_len puti 32 putc dup strbuf_cap blk_big? puti cr
    # its own contents appended: the source follows the buffer when it moves
    dup dup strbuf_str strbuf_append drop
    dup strbuf_len puti cr
    strbuf_detach dup puti 32 putc over u8@ puti 32 putc 2dup + 1 - u8@ puti cr
    str_free
    0
end
