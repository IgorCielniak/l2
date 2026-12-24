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

#t_da [*, A | n] -> [*]
word t_da
    with a n in
        4 a @ da_new_in
        n @ upto da_push end
        dup da_len puti 32 putc dup n @ 1 - da_get puti 32 putc
        dup da_clone dup da_allocator a @ == puti 32 putc dup da_len puti da_free 32 putc
        dup da_allocator a @ == puti cr
        da_free
    end
end

#t_hm [*, A | n] -> [*]
word t_hm
    with a n in
        8 a @ hm_new_in
        n @ upto dup 3 * hm_set end
        dup hm_len puti 32 putc n @ 1 - hm_get puti puti 32 putc n @ hm_get puti puti 32 putc
        dup hm_allocator a @ == puti cr
        hm_free
    end
end

#t_pq [*, A | n] -> [*]
word t_pq
    with a n in
        a @ pq_new_in
        n @ upto n @ over - swap pq_push end
        dup pq_len puti 32 putc pq_pop puti 32 putc puti 32 putc
        dup pq_allocator a @ == puti cr
        pq_free
    end
end

#t_dq [*, A | n] -> [*]
word t_dq
    with a n in
        8 a @ dq_new_in
        n @ upto dq_push_back end
        0 dq_push_front
        dup dq_len puti 32 putc dup n @ dq_get puti 32 putc dq_pop_front puti 32 putc
        dup dq_allocator a @ == puti cr
        dq_free
    end
end

#t_sb [*, A | n] -> [*]
word t_sb
    with a n in
        16 a @ strbuf_new_in
        n @ upto drop "ab" strbuf_append end
        dup strbuf_len puti 32 putc dup strbuf_allocator a @ == puti 32 putc
        strbuf_detach dup puti 32 putc over c@ puti 32 putc 2dup + 1 - c@ puti cr
        str_free
    end
end

#t_all [*, A | n] -> [*]
word t_all
    with a n in
        a @ n @ t_da a @ n @ t_hm a @ n @ t_pq a @ n @ t_dq a @ n @ t_sb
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
