import stdlib.sl
import hma.sl

# A block that fills a whole region is unmapped when freed, whether its
# region is the newest (first in the list) or an older one: unlinking an
# older region used to corrupt the list and the stack.
word main
    4096 hinit
    16 halloc                       # keeps the heap alive while the big blocks go
    1048576 halloc                  # region 1
    1048576 halloc                  # region 2 (first in the list)
    7 >r
    swap hfree                      # region 1: not first
    hfree                           # region 2
    r> puti cr                      # the caller's return stack is untouched
    3 4 + puti cr                   # and so is its data stack
    100 halloc dup 0 != puti cr
    hfree
    hfree                           # the small block: the heap shuts down
    "ok" puts
    0
end
