extern eval_env 3 0
extern l2_eval_last_failed 0 1

import stdlib.sl

# Syntax in eval: character literals, priority,
# ifdef/ifndef/elsedef/endif/define, imports anywhere (quoted too), and calls
# to C functions through extern.
word main
    "char " write_buf 0 "import stdlib.sl\n'A'" get_stack_top eval_env
    l2_eval_last_failed if "failed" puts drop else puti cr end
    "char_space " write_buf 0 "import stdlib.sl\n' '" get_stack_top eval_env
    l2_eval_last_failed if "failed" puts drop else puti cr end
    "char_escape " write_buf 0 "import stdlib.sl\n'\\n'" get_stack_top eval_env
    l2_eval_last_failed if "failed" puts drop else puti cr end
    "char_hex " write_buf 0 "import stdlib.sl\n'\\x41'" get_stack_top eval_env
    l2_eval_last_failed if "failed" puts drop else puti cr end
    "char_utf8 " write_buf 0 "import stdlib.sl\n'é'" get_stack_top eval_env
    l2_eval_last_failed if "failed" puts drop else puti cr end
    "prio_kept " write_buf 0 "import stdlib.sl\npriority 5 word pa 1 end\nword pa 2 end\npa" get_stack_top eval_env
    l2_eval_last_failed if "failed" puts drop else puti cr end
    "prio_replaced " write_buf 0 "import stdlib.sl\nword pb 1 end\npriority 3 word pb 2 end\npb" get_stack_top eval_env
    l2_eval_last_failed if "failed" puts drop else puti cr end
    "prio_const " write_buf 0 "import stdlib.sl\npriority 5 const PRIO 10\nconst PRIO 11\nPRIO" get_stack_top eval_env
    l2_eval_last_failed if "failed" puts drop else puti cr end
    "ifdef " write_buf 0 "import stdlib.sl\nifdef NOPE\nword dv 1 end\nelsedef\nword dv 2 end\nendif\ndv" get_stack_top eval_env
    l2_eval_last_failed if "failed" puts drop else puti cr end
    "ifndef " write_buf 0 "import stdlib.sl\nifndef NOPE\nword dv2 7 end\nendif\ndv2" get_stack_top eval_env
    l2_eval_last_failed if "failed" puts drop else puti cr end
    "define " write_buf 0 "import stdlib.sl\ndefine FOO\nifdef FOO\nword dv3 3 end\nendif\ndv3" get_stack_top eval_env
    l2_eval_last_failed if "failed" puts drop else puti cr end
    "import_off " write_buf 0 "import stdlib.sl\nifdef NOPE\nimport no_such_file.sl\nendif\n6" get_stack_top eval_env
    l2_eval_last_failed if "failed" puts drop else puti cr end
    "imports_inline " write_buf 0 "import stdlib.sl import lambda.sl lambda( 1 2 + ) call" get_stack_top eval_env
    l2_eval_last_failed if "failed" puts drop else puti cr end
    "import_quoted " write_buf 0 "import \"stdlib.sl\" 0 3 for 1 + end" get_stack_top eval_env
    l2_eval_last_failed if "failed" puts drop else puti cr end
    "import_later " write_buf 0 "import stdlib.sl\n1 drop import lambda.sl lambda( 4 ) call" get_stack_top eval_env
    l2_eval_last_failed if "failed" puts drop else puti cr end
    "extern " write_buf 0 "import stdlib.sl\nextern long labs(long x)\n-9 labs" get_stack_top eval_env
    l2_eval_last_failed if "failed" puts drop else puti cr end
    "extern_str " write_buf 0 "import stdlib.sl\nextern long strlen(char* s)\n\"hello\" drop strlen" get_stack_top eval_env
    l2_eval_last_failed if "failed" puts drop else puti cr end
    # match is not implemented by the C compiler: a clear error, no crash.
    "match " write_buf 0 "import stdlib.sl\nmacro m match [ $a:int ] => `$a 1 +` emit end ;\nm 41" get_stack_top eval_env
    l2_eval_last_failed if "failed" puts drop else puti cr end
    0
end
