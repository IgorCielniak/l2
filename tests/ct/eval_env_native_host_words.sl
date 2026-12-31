extern eval_env 3 0

import stdlib.sl
import lang/gvars.sl

# Built with --no-dce --word-table, eval runs the program's own words as
# native code: `bump` changes the runtime global `counter` and `show` prints
# through the runtime stdlib, which an interpreted copy could not do.  `counter@`
# is no word of the table: eval makes it of `counter`.
global counter

preserve word some 1 2 end
preserve word bump 1 counter+! end
preserve word show "native show" puts end

word main
    40 counter!
    "some 3 + +" get_stack_top eval_env
    puti cr
    "bump bump show" get_stack_top eval_env
    counter @ puti cr
    "counter@ 100 +" get_stack_top eval_env
    puti cr
    0
end
