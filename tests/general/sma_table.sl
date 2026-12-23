import ../../stdlib/stdlib.sl
import ../../stdlib/sma.sl

# Many live blocks: the table grows and shrinks, every block keeps its
# value, srealloc keeps the bytes, and the blocks freed in any order.

word main
    1000 8 * alloc
    with v in
        1000 for
            r@ 8 * salloc dup r@ !          # a block holding its number
            v @ r@ 1 - 8 * + swap !
        end
        0
        1000 for v @ r@ 1 - 8 * + @ @ r@ == if 1 + end end
        puti cr                            # 1000
        # grow a few
        0 100 for
            v @ r@ 1 - 8 * + @ r@ 8 * 64 + srealloc
            dup @ r@ == if swap 1 + swap end
            v @ r@ 1 - 8 * + swap !
        end
        puti cr                            # 100
        # free in a scattered order
        0 1000 for
            r@ 7 * 1000 % v @ swap 8 * + @ sfree
        end
        1000 for v @ r@ 1 - 8 * + @ drop end
        3 salloc 8 sfree
        0 sfree
        40 salloc dup 77 ! dup @ puti cr sfree
        sfree                              # the 3 bytes
        v @ 1000 8 * free
    end
    0
end
