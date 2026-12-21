# The stack check of the compiler under test (support.sl's l2c-path) warns
# as recorded in tools/goldens/test_c_stack_check.json (l2c's warnings from
# when they matched the Python compiler's, since removed): the data stack
# analysis ("warning: stack effect: ..."), the call-site checks
# ("[stack-check] ...", "[extern-type-check] ...") and the return stack
# analysis ("warning: return stack: ...", --check-rstack).  The files are
# the cases in tools/stack_check_cases, written to be warned about (each
# must compile and be warned about), and the programs of tests, examples
# and extra_tests (not in a build directory); each is compiled from the
# root with --no-artifact --check-rstack, and its warnings (in sorted
# order, the root's path as <root>) must be the recorded ones, or none for
# a file with nothing recorded.  A file that does not compile is not
# checked.
#
# Also: the compiler's table of the compile-time built-ins' effects
# (main.c's ct_effect_table) is the one docs/compile_time_reference.txt documents.
#
#   build/l2c tools/l2tests/test_c_stack_check.sl -o build/l2tests/test_c_stack_check
#   build/l2tests/test_c_stack_check

import ./parity_support.sl

# ---------------------------------------------------------------------------
#  The compile-time built-ins' effects
# ---------------------------------------------------------------------------

#count-items [*, addr | len] -> [* | n]
# The number of items of a side of a stack effect ("*, a | b": 2; `*`, the
# rest of the stack, is not one), or -1 for a side written with "...".
word count-items
    2dup "..." contains? if 2drop -1 ret end
    44 split_char
    with parts in
        0
        parts @ strlist_len upto
            parts @ swap strlist_get 124 split_char
            with sl in
                sl @ strlist_len upto
                    sl @ swap strlist_get trim
                    2dup "*" streq not -rot nip 0 != and if 1 + end
                end
            end
        end
    end
end

#row [*, name, name_len, in | out] -> [*, addr | len]
# The table's row for the effect: `    {"NAME", IN, OUT},` (a new string).
word row
    with a n i o in
        "    {" a @ n @ json_new_str py-json str_cat ", " str_cat
        i @ int>s str_cat ", " str_cat o @ int>s str_cat "}," str_cat
    end
end

#documented-rows [*] -> [* | sl]
# The rows of the effects docs/compile_time_reference.txt documents: its
# `  name  [ins] -> [outs]` lines, the first for a name, leaving out a
# name whose effect has a side written with "...".
word documented-rows
    "docs/compile_time_reference.txt" root-path file_read not if
        2drop "cannot read docs/compile_time_reference.txt" fail-test strlist_new ret
    end
    "(?m)^  ([^\\s\"]+)\\s+\\[([^\\]]*)\\]\\s*->\\s*\\[([^\\]]*)\\]" 0 regex_compile
    strlist_new strlist_new 0
    with t tn re seen rows at in
        begin
            re @ t @ tn @ at @ regex_search_from not if break end
            re @ 0 regex_group nip at swap !
            re @ 1 regex_group over - swap t @ + swap
            with na nn in
                seen @ na @ nn @ strlist_has? not if
                    seen @ na @ nn @ strlist_push seen swap !
                    re @ 2 regex_group over - swap t @ + swap count-items
                    re @ 3 regex_group over - swap t @ + swap count-items
                    with i o in
                        i @ 0 >= o @ 0 >= and if
                            rows @ na @ nn @ i @ o @ row strlist_push rows swap !
                        end
                    end
                end
            end
        again
        re @ regex_free
        rows @ strlist_sort
    end
end

#table-rows [*] -> [* | sl]
# The rows of main.c's ct_effect_table (`{"name", in, out}` between its
# opening and the next "};"), the last for a name.
word table-rows
    "main.c" root-path file_read not if 2drop "cannot read main.c" fail-test strlist_new ret end
    with src srcn in
        src @ srcn @ "ct_effect_table[] = {" index_of
        dup 0 < if drop "main.c has no ct_effect_table" fail-test strlist_new ret end
        src @ over + srcn @ 2 pick - "};" index_of
        swap src @ + swap
    end
    "\\{(\"(?:[^\"\\\\]|\\\\.)*\"), (\\d+), (\\d+)\\}" 0 regex_compile
    strlist_new strlist_new 0
    with t tn re names rows at in
        # every row, in order
        begin
            re @ t @ tn @ at @ regex_search_from not if break end
            re @ 0 regex_group nip at swap !
            re @ 1 regex_group over - swap t @ + swap json_parse json_str
            2dup names @ -rot strlist_push names swap !
            re @ 2 regex_group over - swap t @ + swap parse_int drop
            re @ 3 regex_group over - swap t @ + swap parse_int drop
            row rows @ -rot strlist_push rows swap !
        again
        re @ regex_free
        # (the last row for a name is the one kept)
        strlist_new strlist_new
        with kept seen in
            names @ strlist_len for
                names @ strlist_len r@ -
                with i in
                    seen @ names @ i @ strlist_get strlist_has? not if
                        seen @ names @ i @ strlist_get strlist_push seen swap !
                        kept @ rows @ i @ strlist_get strlist_push kept swap !
                    end
                end
            end
            kept @ strlist_sort
        end
    end
end

#show [* | sl] -> [*, addr | len]
# The list's strings, a line each (a new string).
word show join-lines end

test "the effect table is the documented one"
    # (when they differ, main.c's ct_effect_table rows are to be regenerated
    # as the expected text shows them)
    table-rows show documented-rows show assert-str=
end

# ---------------------------------------------------------------------------
#  The warnings
# ---------------------------------------------------------------------------

#sources [*] -> [* | sl]
# The files checked: the .sl files under tests, examples, extra_tests and
# tools/stack_check_cases (not in a build directory), as paths from the
# root, sorted.
word sources
    strlist_new
    with sl in
        "tests" "examples" "extra_tests" "tools/stack_check_cases"
        4 for
            ".sl" files-under
            with found in
                found @ strlist_len upto
                    found @ swap strlist_get
                    2dup in-build? if 2drop else sl @ -rot strlist_push sl swap ! end
                end
            end
        end
        sl @ strlist_sort
    end
end

#warning? [*, addr | len] -> [* | flag]
# Whether the line is one of the stack check's warnings.
word warning?
    with a n in
        a @ n @ "warning: stack effect:" starts_with?
        a @ n @ "[stack-check]" starts_with? or
        a @ n @ "[extern-type-check]" starts_with? or
        a @ n @ "warning: return stack:" starts_with? or
    end
end

#warnings [*, rel | rel_len] -> [*, addr, len | compiled]
# Compiles the file (its path from the root) with --no-artifact
# --check-rstack: its warnings, sorted, a line each, and whether it
# compiled (exit status 0, within 300 seconds).
word warnings
    with p pn in
        l2c p @ pn @ cmd_arg "--no-artifact" cmd_arg "--check-rstack" cmd_arg
        300000 cmd_timeout run
        out py-text "\n" str_cat err py-text str_cat py-splitlines
        with sl in
            strlist_new
            sl @ strlist_len upto
                sl @ swap strlist_get
                2dup warning? if rel-root strlist_push else 2drop end
            end
            strlist_sort join-lines
        end
        code 0 ==
    end
end

#as-recorded [*, rel, rel_len, text | text_len] -> [*]
# The file's warnings are the ones recorded for it, or none when nothing
# is recorded.  Under L2_UPDATE_GOLDENS=1 the warnings of a file that has
# some are recorded instead.
word as-recorded
    with k kn t tn in
        "L2_UPDATE_GOLDENS" env-set? if
            tn @ if "test_c_stack_check" k @ kn @ t @ tn @ golden end
            ret
        end
        t @ tn @
        "test_c_stack_check" golden-doc k @ kn @ json_get json_str
        dup 0 == if 2drop "" end
        "tools/goldens/test_c_stack_check.json" k @ kn @ _l2t_streq
    end
end

# The files are split among eight tests, which run at once.
@timeout 600000
test-each "warnings as recorded" ( 0 ) ( 1 ) ( 2 ) ( 3 ) ( 4 ) ( 5 ) ( 6 ) ( 7 )
    sources
    with shard sl in
        sl @ strlist_len 0 assert>
        sl @ strlist_len upto
            with i in
                i @ shard @ 8 shard? if
                    sl @ i @ strlist_get
                    with p pn in
                        p @ pn @ warnings
                        with t tn ok in
                            ok @ if p @ pn @ t @ tn @ as-recorded end
                            # every case compiles and is warned about
                            p @ pn @ "tools/stack_check_cases/" starts_with? if
                                ok @ not tn @ 0 == or if
                                    p @ pn @ ": a case not compiled, or not warned about" str_cat "" assert-str=
                                end
                            end
                        end
                    end
                end
            end
        end
    end
end

test "the cases are there"
    "tools/stack_check_cases" ".sl" files-under strlist_len 0 assert>
end

#big-source [*] -> [*, addr | len]
# A program of more ops than l2s's log first held (1400 words of 200
# pushes and drops each), then a word whose comment does not match it.
word big-source
    4096 strbuf_new "import stdlib.sl\n" strbuf_append
    1400 for
        "word big" strbuf_append
        r@ int>str strbuf_append
        200 for " 1 drop" strbuf_append end
        " end\n" strbuf_append
    end
    "#late [*, a | b] -> [* | c]\nword late drop drop end\nword main 0 end\n" strbuf_append
    dup strbuf_data over strbuf_len str_copy rot strbuf_free
end

test "a word after many ops is checked as the others"
    "big.sl" big-source write-scratch
    with p pn in
        l2c p @ pn @ cmd_arg "--no-artifact --no-cache" args run
        out+err "warning: stack effect: word 'late' has the comment [2 in] -> [1 out] (net -1) but its net effect is -2" assert-contains
    end
end
