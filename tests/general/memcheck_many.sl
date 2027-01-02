import ../../stdlib/stdlib.sl
import ../../stdlib/hma.sl

# --check-memory=full with many blocks of all sizes, made and freed in no order: no access
# of a block's own bytes is an error, and the three wrong ones are told with their block.

const SLOTS 600
sized_global blocks 4800
sized_global sizes 4800
global seed

[* | below:int] -> [* | n:int]
word below-n seed @ 6364136223846793005 * 1442695040888963407 + dup seed! 33 shr swap % end wrapping

[* | i:int] -> [* | size:int]
word size-of i>cell sizes + @ end

[* | i:int] -> [* | cell:int]
inline word i>cell 8 * end

[* | i:int] -> [*]
word make
    let i in
        20 below-n 0 == if 14000 else 200 end below-n 1 + let n in
            i i>cell sizes + n !
            n halloc let p:ptr in
                p 1 u8! p n 1 - + 2 u8! p n 2 / + 3 u8!
                i i>cell blocks + p !
            end
        end
    end
end

# The block's first byte, its last one and one between them.
[* | i:int] -> [* | sum:int]
word look
    dup i>cell blocks + @ as ptr swap size-of let p n in
        p u8@ p n 1 - + u8@ + p n below-n + u8@ +
    end
end

[* | i:int] -> [* | p:ptr]
word freed i>cell blocks + @ as ptr dup hfree end

[*] -> [* | int]
word main
    SLOTS for i in i make end
    0 let sum in
        30000 for
            SLOTS below-n let i in
                i look sum+!
                4 below-n 0 == if i freed drop i make end
            end
        end
        sum 0 > puti cr
    end
    5000 halloc dup 5000 + u8@ drop hfree       # the byte after it
    9000 halloc dup hfree 4500 + @ drop         # the middle of what was freed
    40 halloc dup 4 - @ drop hfree              # from before its start into it
    0
end
