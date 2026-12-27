import ../../stdlib/stdlib.sl
import ../../stdlib/hma.sl
import ../../stdlib/blk.sl

# --check-memory: the blocks still allocated when the program ends have
# their guards checked then, also when it ends by exit.
# (The writes out of bounds are those of an :asm word, which --check-memory=full
# does not check as they happen: the report is the same there.)

#put-byte [*, addr:ptr | byte] -> [*]
:asm put-byte [*, addr:ptr:rax | byte:rcx] -> [*] { mov [rax], cl } ;

word main
    10 halloc 10 + 66 put-byte
    400000 blk_alloc 400008 + 1 put-byte   # its guard's 9th byte
    "exiting" puts
    3 exit
end
