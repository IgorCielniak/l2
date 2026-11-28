extern eval_env 3 0

import stdlib.sl

# One eval imports the stdlib and defines a word; a later eval calls it
# through a word pointer.
word main
    "import stdlib.sl word a \"gg\" puts end" get_stack_top eval_env
    "&a call" get_stack_top eval_env
    "eval_env ok" puts
    0
end
