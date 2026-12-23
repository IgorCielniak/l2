import ../../stdlib/stdlib.sl
import ../../stdlib/arr.sl
import ../../stdlib/sma.sl

# 20000 live blocks freed in the order they were made (each one found at
# once), the blocks left kept through the frees of the others, some grown,
# and a block freed twice or never made left alone.

word main
    20000 8 * alloc
    with v in
        20000 upto i in
            i 8 * 8 + salloc dup i ! v @ i 8 * + swap !
        end
        0
        20000 upto i in
            i 2 % 0 == if
                v @ i 8 * + @ dup @ i == if swap 1 + swap end sfree
            end
        end
        puti cr                              # 10000: they held their numbers
        0
        20000 upto i in
            i 2 % if v @ i 8 * + @ @ i == if 1 + end end
        end
        puti cr                              # 10000
        v @ @ sfree
        1234 sfree
        0
        # the others grown (their numbers kept), then all freed from the last
        20000 upto i in
            i 2 % if
                v @ i 8 * + dup @ 400 srealloc
                dup @ i == if rot 1 + -rot end
                swap !
            end
        end
        puti cr                              # 10000
        20000 upto i in
            19999 i - 2 % if v @ 19999 i - 8 * + @ sfree end
        end
        v @ 20000 8 * free
    end
    0
end
