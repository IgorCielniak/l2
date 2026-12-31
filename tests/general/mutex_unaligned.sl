# A mutex at an address that is no multiple of 4 ends the program with an
# error: a thread waiting for it would spin, as the kernel refuses to wait
# on such a word.

import stdlib.sl
import lang/gvars.sl
import threads.sl

sized_global area 16

word main
    area 4 + dup mutex_init dup mutex_lock mutex_unlock
    "aligned" puts
    area 1 + mutex_lock
    "not reached" puts
    0
end
