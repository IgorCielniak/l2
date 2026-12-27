import stdlib.sl
import blk.sl
import arena.sl
import pool.sl
import slab.sl
import dyn_arr.sl
import hashmap.sl
import pq.sl
import deque.sl
import strbuf.sl

# Every container made in each allocator: hma's, an arena, a pool and slab;
# the container keeps the allocator for its growth and its free, and a
# default container (0) works as before.

[*, A:ptr | n:int] -> [*]
word t_da
    let a n in
        4 a da_new_in
        n for j in j da_push end
        dup da_len puti 32 putc dup n 1 - da_get puti 32 putc
        dup da_clone dup da_allocator a == puti 32 putc dup da_len puti da_free 32 putc
        dup da_allocator a == puti cr
        da_free
    end
end

[*, A:ptr | n:int] -> [*]
word t_hm
    let a n in
        8 a hm_new_in
        n for j in j dup 3 * hm_set end
        dup hm_len puti 32 putc dup n 1 - hm_find puti puti 32 putc dup n hm_find puti puti 32 putc
        dup hm_allocator a == puti cr
        hm_free
    end
end

[*, A:ptr | n:int] -> [*]
word t_pq
    let a n in
        a pq_new_in
        n for j in j n over - swap pq_push end
        dup pq_len puti 32 putc pq_pop puti 32 putc puti 32 putc
        dup pq_allocator a == puti cr
        pq_free
    end
end

[*, A:ptr | n:int] -> [*]
word t_dq
    let a n in
        8 a dq_new_in
        n for j in j dq_push_back end
        0 dq_push_front
        dup dq_len puti 32 putc dup n dq_get puti 32 putc dq_pop_front puti 32 putc
        dup dq_allocator a == puti cr
        dq_free
    end
end

[*, A:ptr | n:int] -> [*]
word t_sb
    let a n in
        16 a strbuf_new_in
        n for "ab" strbuf_append end
        dup strbuf_len puti 32 putc dup strbuf_allocator a == puti 32 putc
        strbuf_detach dup puti 32 putc over u8@ puti 32 putc 2dup + 1 - u8@ puti cr
        str_free
    end
end

[*, A:ptr | n:int] -> [*]
word t_all
    let a n in
        a n t_da a n t_hm a n t_pq a n t_dq a n t_sb
    end
end

word main
    "hma" puts
    allocator_hma dup 140000 t_all allocator_free
    "default" puts
    0 140000 t_all
    "arena" puts
    1048576 arena_new dup arena_allocator
    dup 20000 t_all allocator_free arena_free
    "pool" puts
    256 pool_new dup pool_allocator
    dup 6 t_all allocator_free pool_free
    "slab" puts
    slab_allocator dup 20000 t_all allocator_free
    slab_reset
    0
end
