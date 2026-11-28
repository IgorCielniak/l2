extern eval_env 3 0

import stdlib.sl

# Inside eval, a `with` local's name pushes its cell's address, as in
# compiled code: `x @` reads it and `x value !` writes it.
word main
    "import stdlib.sl 5 with x in x 7 ! x @ end" get_stack_top eval_env
    puti cr
    "import stdlib.sl 5 with x in x @ end" get_stack_top eval_env
    puti cr
    "import stdlib.sl 3 with x in x x @ 4 + ! x @ 10 * end" get_stack_top eval_env
    puti cr
    0
end
