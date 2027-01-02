import stdlib.sl
import smap.sl
import set.sl
import lru.sl
import hma.sl
import hash.sl
# Keys of 0 to 600 bytes, each the first, and then the third, its map has a copy of: built with
# --check-memory, which finds what is written past a block.
word main
    0 700 alloc let sum k in
        k 700 97 memset_bytes
        601 for n in
            n 232 < n 264 > or n 50 % 0 != and if continue end
            1 smap_new as Map(str int) 1 sset_new let m s in
                3 for i in
                    k i 98 + u8!
                    m k n i smap_set drop s k n sset_add 2drop
                end
                m foreach let a l v in a l fnv1a64 1023 band l + v + sum + sum! end end
                m k n smap_remove 2drop s k n sset_remove 2drop
                m k n 9 smap_set drop s k n sset_add 2drop
                m foreach let a l v in a l fnv1a64 1023 band l + v + sum + sum! end end
                m smap_free s sset_free
            end
        end
        sum puti cr
        k 700 free
    end
    0
end
