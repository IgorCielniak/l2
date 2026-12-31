extern eval_env 3 0
extern l2_eval_last_failed 0 1

import stdlib.sl

# What carries over between evals of one eval_env context, and what does not:
# `exit` ends the eval (not the host), a data label declared by one eval is
# usable by a later one, and `define`s do not carry over.
word main
    # exit ends the eval'd program: nothing after it runs, the code is on top.
    "import stdlib.sl\nword f 5 exit 99 end\nf 77" get_stack_top eval_env
    puti cr
    "import stdlib.sl\n\"bye\" puts 3 exit \"not printed\" puts" get_stack_top eval_env
    puti cr
    "import stdlib.sl\n8" get_stack_top eval_env
    puti cr
    # One eval declares a global, a later one is the first to use it.
    "import stdlib.sl\nimport lang/gvars.sl\nglobal shared" get_stack_top eval_env
    "import stdlib.sl\nshared 41 ! shared @ 1 +" get_stack_top eval_env
    puti cr
    # A define does not carry over to the next eval.
    "define FOO\nifdef FOO\n1\nendif" get_stack_top eval_env
    puti cr
    "ifdef FOO\n1\nelsedef\n2\nendif" get_stack_top eval_env
    puti cr
    0
end
