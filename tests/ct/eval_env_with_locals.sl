extern eval_env 3 0

import stdlib.sl

# `with` locals inside eval: each name is stored in a cell and read back.
word main
    "import stdlib.sl 3 4 with a b in a @ b @ - a @ b @ * + end" get_stack_top eval_env
    puti cr
    "import stdlib.sl word sq with x in x @ x @ * end end 7 sq 2 sq +" get_stack_top eval_env
    puti cr
    0
end
