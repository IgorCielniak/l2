# smap and the string set with keys of all lengths (0, and over 255 bytes) put in, taken out and put in again:
# what is left, each key's text by foreach, and the heap empty at the end
import stdlib.sl
import smap.sl
import set.sl
import intern.sl
import lru.sl
import rand.sl
import hash.sl
import lang/gvars.sl
global R
global T
global H
[* | x:int] -> [*]
word mix H @ bxor 1099511628211 * dup 29 shr bxor H! end
wrapping
[* | range:int] -> [*, addr:ptr | len:int]
word key
    R @ swap rng_below let k in
        # (the same number: the same text)
        k 10 % 0 == if k 7 * 1400 % elif k 3 % 0 == if k 37 * 260 % else k 20 % end let n in
            T @ k 255 band k 8 shr + n memset_bytes
            n 8 >= if T @ k ! end n 8 < n 0 > and if T @ k u8! end
            T @ n
        end
    end
end
[*, rounds:int | range:int] -> [*]
word run
    let rounds range in
        0 smap_new as Map(str int) 0 sset_new 0 smap_new_borrowed as Map(str int) let m s b in
            rounds for t in
                R @ 100 rng_below let what in
                    range key let a n in
                        what t 2000 / 1 band if 35 else 60 end < if
                            m a n t smap_set drop
                            s a n sset_add mix drop
                        elif what 90 < if
                            m a n smap_remove mix drop
                            s a n sset_remove mix drop
                        else
                            m a n smap_find mix mix
                            s a n sset_slot dup if sset_slot_str 2dup + u8@ mix fnv1a64 else as int end mix
                        end
                    end
                end
                t 3000 % 2999 == if
                    0 m foreach let k:str v in k fnv1a64 v bxor + end end mix
                    0 s foreach let k:str in k fnv1a64 + end end mix
                    m smap_len mix s sset_len mix
                    # every second one out in the loop
                    m foreach let k:str v in v 1 band if m k smap_remove mix drop end end end
                    t 2 % if m smap_clear drop s sset_clear drop end
                end
            end
            m foreach let k:str v in b k v smap_set drop end end
            b smap_len mix m foreach let k:str v in b k smap_find mix v - mix end end
            b smap_free m smap_free s sset_free
        end
        H @ putu cr halloc_count puti cr
    end
end
wrapping
word main
    RNG_SIZE alloc 11 xs64_init R! 2000 alloc T!
    100 10 run 6000 300 run 9000 3000 run
    intern_new let t in
        5000 for 2000 key t rot rot intern mix drop end
        t intern_len mix 300 for i in t i intern_str fnv1a64 mix end
        t intern_free
    end
    40 q( mix ) lru_new let c in
        8000 for i in
            c 100 key i 1 band if i i 3 band 1 + lru_put drop else i 7 band 7 == if lru_remove mix drop else lru_find mix mix end end
        end
        c lru_used mix c lru_len mix 0 c as Lru(int) foreach let k:str v in k fnv1a64 v + bxor end end mix
        c lru_free
    end
    H @ putu cr halloc_count puti cr
    R @ RNG_SIZE free T @ 2000 free
    0
end
