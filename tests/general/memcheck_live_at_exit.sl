import ../../stdlib/stdlib.sl
import ../../stdlib/hma.sl
import ../../stdlib/blk.sl

# --check-memory: the blocks still allocated when the program ends have
# their guards checked then, also when it ends by exit.
# (The writes out of bounds are memset_bytes's, which --check-memory=full
# does not check as it happens: the report is the same there.)

word main
    10 halloc 10 + 1 66 memset_bytes
    400000 blk_alloc 400008 + 1 1 memset_bytes   # its guard's 9th byte
    "exiting" puts
    3 exit
end
