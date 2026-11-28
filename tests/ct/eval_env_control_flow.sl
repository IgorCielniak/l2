extern eval_env 3 0
extern l2_eval_last_failed 0 1

import stdlib.sl

# Top-level code and loops in eval (the C compiler and VM): if, while, for,
# begin/again, break and continue (also out of with blocks), ret out of a
# loop, and an empty for.
word main
    "top_if " write_buf 0 "import stdlib.sl\n1 if 7 else 8 end" get_stack_top eval_env
    l2_eval_last_failed if "failed" puts drop else puti cr end
    "top_for " write_buf 0 "import stdlib.sl\n0 3 for 1 + end" get_stack_top eval_env
    l2_eval_last_failed if "failed" puts drop else puti cr end
    "top_while " write_buf 0 "import stdlib.sl\n0 while dup 5 < do 1 + end" get_stack_top eval_env
    l2_eval_last_failed if "failed" puts drop else puti cr end
    "top_begin " write_buf 0 "import stdlib.sl\n0 begin 1 + dup 5 == if break end again" get_stack_top eval_env
    l2_eval_last_failed if "failed" puts drop else puti cr end
    "while_break " write_buf 0 "import stdlib.sl\n0 while dup 10 < do 1 + dup 3 == if break end end" get_stack_top eval_env
    l2_eval_last_failed if "failed" puts drop else puti cr end
    "for_break " write_buf 0 "import stdlib.sl\n0 10 for 1 + dup 4 == if break end end" get_stack_top eval_env
    l2_eval_last_failed if "failed" puts drop else puti cr end
    "for_continue " write_buf 0 "import stdlib.sl\n0 5 for dup 2 == if 10 + continue end 1 + end" get_stack_top eval_env
    l2_eval_last_failed if "failed" puts drop else puti cr end
    "nested_break " write_buf 0 "import stdlib.sl\n0 3 for 3 for 1 + dup 5 == if break end end end" get_stack_top eval_env
    l2_eval_last_failed if "failed" puts drop else puti cr end
    "word_loops " write_buf 0 "import stdlib.sl\nword f 0 10 for 1 + dup 4 == if break end end 0 begin 1 + dup 3 == if break end again + end f" get_stack_top eval_env
    l2_eval_last_failed if "failed" puts drop else puti cr end
    "break_with " write_buf 0 "import stdlib.sl\nword f 0 10 for dup with v in v @ 4 == if break end end 1 + end end f" get_stack_top eval_env
    l2_eval_last_failed if "failed" puts drop else puti cr end
    "ret_in_for " write_buf 0 "import stdlib.sl\nword g 5 for 7 ret end 0 end word f 0 3 for g + end end f" get_stack_top eval_env
    l2_eval_last_failed if "failed" puts drop else puti cr end
    "empty_for " write_buf 0 "import stdlib.sl\n5 0 for 1 + end" get_stack_top eval_env
    l2_eval_last_failed if "failed" puts drop else puti cr end
    "label_at_start " write_buf 0 "begin 9 break again" get_stack_top eval_env
    l2_eval_last_failed if "failed" puts drop else puti cr end
    "override_break " write_buf 0 "import stdlib.sl\nimport control.sl\n0 10 for 1 + dup 4 == if break end end" get_stack_top eval_env
    l2_eval_last_failed if "failed" puts drop else puti cr end
    "override_continue " write_buf 0 "import stdlib.sl\nimport control.sl\n0 5 for dup 2 == if 10 + continue end 1 + end" get_stack_top eval_env
    l2_eval_last_failed if "failed" puts drop else puti cr end
    "override_while " write_buf 0 "import stdlib.sl\nimport control.sl\n0 while dup 10 < do 1 + dup 3 == if break end end" get_stack_top eval_env
    l2_eval_last_failed if "failed" puts drop else puti cr end
    "r_at " write_buf 0 "import stdlib.sl\n0 3 for r@ + end" get_stack_top eval_env
    l2_eval_last_failed if "failed" puts drop else puti cr end
    "r_at_outer " write_buf 0 "import stdlib.sl\n99 >r 0 3 for r@ + end rdrop" get_stack_top eval_env
    l2_eval_last_failed if "failed" puts drop else puti cr end
    0
end
