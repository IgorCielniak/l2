extern eval_env 3 0

import stdlib.sl

# A function pointer's word declared in eval'd text, called with a word of
# this program; by the pointer word's own address, and an extern's, in
# several texts of one session.
word twice 2 * end
callback int twice(int n)

word main
    21 twice.cb
    "extern int (*call_it)(int n)\nword go call_it 1 + end\ngo" get_stack_top eval_env
    puti cr
    21 twice.cb "word apply call end noinline\n&call_it apply" get_stack_top eval_env puti cr
    -5 "extern long labs(long n)\n&labs apply" get_stack_top eval_env puti cr
    -6 "&labs apply" get_stack_top eval_env puti cr
    0
end
