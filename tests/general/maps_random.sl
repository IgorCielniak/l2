import stdlib.sl
import gvars.sl
import str.sl
import strbuf.sl
import smap.sl
import set.sl
import sortedmap.sl
import arr.sl
import hash.sl
import arena.sl

# Random adds, removals and lookups in a string map, a string set and a
# sorted map: the hash of every answer and of each map's walk, which is what
# maps with plain probe loops gave (the order of a walk is part of it).

global seed
global out

#rnd [* | n:int] -> [* | x:int]
word rnd
    seed @ 6364136223846793005 * 1442695040888963407 + dup seed!
    33 shr swap %
end
wrapping

word note out @ swap strbuf_append_int 32 strbuf_append_char drop end
word told
    out @ strbuf_len puti " " write_buf out @ strbuf_str fnv1a64 putu cr
    out @ strbuf_reset drop
end

#key [* | n:int] -> [*, addr:ptr | len:int]
# A key for n: some are empty, some long.
word key
    let n in
        n 0 == if "" str_copy ret end
        n 7 * int>str
        n 5 % 0 == if "0123456789abcdefghijklmnop" 2swap str_cat else str_copy end
    end
end

word round
    let range_ m s o in
        400 for turn in
            range_ rnd key let k:str in
                3 rnd if
                    m k turn smap_set drop s k sset_add note drop
                    o range_ rnd 100 - turn sm_set drop
                else
                    m k smap_remove note drop s k sset_remove note drop
                    o range_ rnd 100 - sm_remove note drop
                end
                m k smap_get note note drop s k sset_has? note drop
                o range_ rnd 100 - sm_get note note drop
                k str_free
            end
        end
        m q( note fnv1a64 note ) smap_each m smap_len note
        s q( fnv1a64 note ) sset_each s sset_len note
        o q( note note ) sm_each
        m smap_clear "x" 1 smap_set smap_len note
        s sset_clear "y" sset_add note drop
    end
end

word main
    7 seed!
    4096 strbuf_new out!
    60 for
        1 200 rnd +
        200 rnd smap_new 60 rnd sset_new sm_new
        let range_ m s o in
            range_ m s o round
            m smap_free s sset_free o sm_free
        end
    end
    told
    # a map made in an arena-scope that takes alloc is gone with it
    3 for
        arena-scope
            1 arena_redirect
            4 smap_new_borrowed 100 for "a key of the program" r@ 20 % - r@ smap_set end
            smap_len note
        end
    end
    told
    out @ strbuf_free
    0
end
