extern eval_env 3 0
extern l2_eval_last_failed 0 1

import stdlib.sl

# Memory in eval: globals and sized globals, alloc, the heap (strbuf, pq),
# list literals, { } lists, and string literals as (address, length) as in a
# compiled program.
word main
    "global " write_buf 0 "import stdlib.sl\nimport lang/gvars.sl\nglobal gg\nword f gg 5 ! gg @ end f" get_stack_top eval_env
    l2_eval_last_failed if "failed" puts drop else puti cr end
    "sized_global " write_buf 0 "import stdlib.sl\nimport lang/gvars.sl\nsized_global sg 32\nsg 24 + 7 ! sg 24 + @" get_stack_top eval_env
    l2_eval_last_failed if "failed" puts drop else puti cr end
    "alloc " write_buf 0 "import stdlib.sl\nword f 64 alloc dup 9 ! dup @ swap 64 free end f" get_stack_top eval_env
    l2_eval_last_failed if "failed" puts drop else puti cr end
    "struct " write_buf 0 "import stdlib.sl\nstruct P\nfield x 8\nend\nword f 16 alloc dup 5 P.x! P.x@ end f" get_stack_top eval_env
    l2_eval_last_failed if "failed" puts drop else puti cr end
    "strbuf " write_buf 0 "import stdlib.sl\nimport strbuf.sl\nword f 4 strbuf_new \"abcdefghij\" strbuf_append dup strbuf_len swap strbuf_free end f" get_stack_top eval_env
    l2_eval_last_failed if "failed" puts drop else puti cr end
    "pq " write_buf 0 "import stdlib.sl\nimport pq.sl\nword f pq_new 5 50 pq_push 1 10 pq_push pq_pop nip swap pq_free end f" get_stack_top eval_env
    l2_eval_last_failed if "failed" puts drop else puti cr end
    "list " write_buf 0 "import stdlib.sl\n[ 4 5 6 ] dup @ swap 16 + @ +" get_stack_top eval_env
    l2_eval_last_failed if "failed" puts drop else puti cr end
    "arr_empty? " write_buf 0 "import stdlib.sl\n[ ] @" get_stack_top eval_env
    l2_eval_last_failed if "failed" puts drop else puti cr end
    "arr_sort " write_buf 0 "import stdlib.sl\nimport arr.sl\nword f [ 3 1 2 ] arr_sort 8 + @ end f" get_stack_top eval_env
    l2_eval_last_failed if "failed" puts drop else puti cr end
    "bss_list " write_buf 0 "import stdlib.sl\n{ 4 5 6 } 16 + @" get_stack_top eval_env
    l2_eval_last_failed if "failed" puts drop else puti cr end
    "bss_sized " write_buf 0 "import stdlib.sl\n{ 7 }:5 @" get_stack_top eval_env
    l2_eval_last_failed if "failed" puts drop else puti cr end
    "string_cells " write_buf 0 "import stdlib.sl\n\"hello\" drop 1 + u8@" get_stack_top eval_env
    l2_eval_last_failed if "failed" puts drop else puti cr end
    "string_len " write_buf 0 "import stdlib.sl\n\"hello\" nip" get_stack_top eval_env
    l2_eval_last_failed if "failed" puts drop else puti cr end
    "streq " write_buf 0 "import stdlib.sl\n\"abc\" \"abc\" streq" get_stack_top eval_env
    l2_eval_last_failed if "failed" puts drop else puti cr end
    "split " write_buf 0 "import stdlib.sl\nimport str.sl\nword f \"a,b,,c\" \",\" split strlist_len end f" get_stack_top eval_env
    l2_eval_last_failed if "failed" puts drop else puti cr end
    0
end
