extern eval_env 3 0

import stdlib.sl

# Inside eval, a `let` local is set by `x!` and through its address `&x`,
# as in compiled code.
word main
    "import stdlib.sl 5 let x in 7 x! x end" get_stack_top eval_env
    puti cr
    "import stdlib.sl 5 let x in x end" get_stack_top eval_env
    puti cr
    "import stdlib.sl 3 let x in x 4 + x! x 10 * end" get_stack_top eval_env
    puti cr
    0
end
