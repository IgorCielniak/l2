# Every scan ahead takes its blocks from the block words' definitions: words registered as
# source, words known before they are read, a defer's scope in a loop of the program's own.
import stdlib.sl
import arr.sl
import core/control.sl
block-word whilst as whilst_open with stop then doing   label top ;
block-word doing after whilst_open as whilst loop top stop   branch_zero stop => jump top label stop ;
block-word repeat loop next done then until   label begin ;
block-word until after repeat   label next branch_zero begin label done ;

# compile time: words of a source registered, with blocks of the program's own
[*] -> [*]
word reg
    "word three 0 whilst dup 3 < doing 1 + end puti cr end word two 0 repeat 1 + dup 2 == until puti cr end" ct-definition-register-source drop
end
compile-only
compile-time reg
[*] -> [*] word pre ct-definition-predeclare-all end immediate compile-only
pre
[*] -> [*]
word list-it [ 1 2 3 ] let l in l foreach let x in x puti end end cr l arr_free end end
[*] -> [*]
word outer
    defer "out" puts end
    0 let n in n whilst dup 2 < doing defer "in" puts end 1 + end drop end
end
word main list-it three two outer 0 end
