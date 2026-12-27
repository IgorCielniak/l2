import ../../stdlib/stdlib.sl
import ../../stdlib/hma.sl
import ../../stdlib/sma.sl
import ../../stdlib/blk.sl
import ../../stdlib/arena.sl
import ../../stdlib/dyn_arr.sl
import ../../stdlib/hashmap.sl
import ../../stdlib/strbuf.sl
import ../../stdlib/str.sl

# --check-memory: a program that keeps to its blocks reports nothing, and
# runs as without it: halloc, hrealloc, salloc, srealloc, blk_alloc's
# mappings growing, arenas (marks, an arena-scope taking alloc) and the
# containers built on them.

word main
    # hma: grown and shrunk in place and moved, the bytes kept
    16 halloc dup 7 !
    100 hrealloc dup @ puti cr           # 7
    8 hrealloc dup @ puti cr             # 7
    hfree
    0 24 hrealloc 0 hrealloc as int puti cr     # a block and its free: 0
    # sma
    10 salloc dup 9 + 65 u8! 4000 srealloc dup 9 + u8@ puti cr sfree # 65
    # blk: a small block grown into a mapping and back
    100 blk_alloc dup 99 + 1 u8!
    100 500000 blk_realloc dup 99 + u8@ puti cr                      # 1
    dup 499999 + 2 u8!
    500000 50 blk_realloc 50 blk_free
    # containers
    4 da_new
    1000 for r@ da_push end
    dup 10 da_get puti cr                # 990
    da_free
    16 hm_new
    500 for r@ r@ 2 * hm_set end
    dup 7 hm_get drop puti cr drop       # 14
    hm_free
    16 strbuf_new
    200 for "ab" strbuf_append end
    strbuf_detach dup puti cr str_free   # 400
    # arenas
    1024 arena_new_heap
    dup arena_mark
    over 2000 arena_zalloc 1999 + u8@ puti cr                         # 0
    over swap arena_release
    dup "text" arena_strdup puts
    arena_free
    arena-scope
        1 arena_redirect
        64 alloc dup 63 + 5 u8! 64 free
        100 for 32 arena_current swap arena_alloc drop end
    end
    halloc_count puti cr                 # 0
    0
end
