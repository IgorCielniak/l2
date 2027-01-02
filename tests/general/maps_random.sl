import stdlib.sl
import lang/gvars.sl
import str.sl
import strbuf.sl
import smap.sl
import set.sl
import sortedmap.sl
import arr.sl
import hash.sl
import arena.sl

# Random adds, removals and lookups in a string map, a string set and a
# sorted map: the hash of every answer and of what each map's walk meets (the
# hash maps' in no order: their entries' hashes are added up).

global seed
global out

[* | n:int] -> [* | int]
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

# A key for n: some are empty, some long.
[* | n:int] -> [*, addr:ptr | len:int]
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
                m k smap_find note note s k sset_contains? note
                o range_ rnd 100 - sm_find note note
                k str_free
            end
        end
        0 m as Map(str any) foreach let k:str v in k fnv1a64 v 1 + * + end end note m smap_len note
        0 s as Set(str) foreach fnv1a64 dup * + end note s sset_len note
        o as SortedMap(int) foreach note note end
        m smap_clear "x" 1 smap_set smap_len note
        s sset_clear "y" sset_add note drop
    end
end
wrapping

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
