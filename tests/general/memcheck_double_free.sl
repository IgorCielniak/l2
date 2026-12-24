import ../../stdlib/stdlib.sl
import ../../stdlib/hma.sl

# --check-memory: a block freed twice is reported with the allocation's
# call chain, the first free's and the second's; the second free does
# nothing.

word main
    40 halloc
    dup hfree
    dup hfree
    halloc_count puti cr                # 0: the block is freed once
    drop 0
end
