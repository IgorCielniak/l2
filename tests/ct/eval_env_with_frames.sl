extern eval_env 3 0

import stdlib.sl

# Inside eval (the C compiler and VM), `with` locals get a frame per run of
# the block: recursion, ret out of a block, and shadowing.
word main
    "import stdlib.sl word f with n in n @ 1 <= if 1 ret end n @ 1 - f n @ * end end 6 f" get_stack_top eval_env
    puti cr
    "import stdlib.sl 1 2 with x y in 5 with x in x @ y @ + end x @ + end" get_stack_top eval_env
    puti cr
    0
end
