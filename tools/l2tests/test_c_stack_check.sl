# The stack check of the compiler under test (support.sl's compiler-path) warns
# as recorded in tools/l2tests/data/goldens/test_c_stack_check.json: the data stack
# analysis ("warning: stack effect: ..."), the call-site checks
# ("[stack-check] ...", "[extern-type-check] ...") and the return stack
# analysis ("warning: return stack: ...", --check-rstack).  The files are
# the cases in tools/l2tests/data/stack_check, written to be warned about (each
# must compile and be warned about), and the programs of tests, examples
# and extra_tests (not in a build directory); each is compiled from the
# root with --no-artifact --check-rstack, and its warnings (in sorted
# order, the root's path as <root>) must be the recorded ones, or none for
# a file with nothing recorded.  A file that does not compile is not
# checked.
#
# Also: the compiler's table of the compile-time built-ins' effects
# (selfhost/l2s_effect.sl's ct-effects) is the one
# docs/reference/compile_time_api.md documents.
#
#   selfhost/l2s tools/l2tests/test_c_stack_check.sl -o build/l2tests/test_c_stack_check
#   build/l2tests/test_c_stack_check

import ./parity_support.sl

# ---------------------------------------------------------------------------
#  The compile-time built-ins' effects
# ---------------------------------------------------------------------------

# The number of items of a side of a stack effect ("*, a | b": 2; `*`, the
# rest of the stack, is not one), or -1 for a side written with "...".
[*, addr:ptr | len:int] -> [* | n:int]
word count-items
    2dup "..." contains? if 2drop -1 ret end
    44 split_char
    let parts in
        0
        parts strlist_len for j in
            j parts swap strlist_get 124 split_char
            let sl in
                sl strlist_len for k in
                    k sl swap strlist_get trim
                    2dup "*" streq not -rot nip 0 != and if 1 + end
                end
            end
        end
    end
end

# The table's row for the effect: `    {"NAME", IN, OUT},` (a new string).
[*, name:ptr, name_len:int, in:int | out:int] -> [*, addr:ptr | len:int]
word row
    let a n i o in
        "    {" a n json_new_str py-json str_cat ", " str_cat
        i int>s str_cat ", " str_cat o int>s str_cat "}," str_cat
    end
end

# The rows of the effects docs/reference/compile_time_api.md documents: its
# "- `name` `[ins] -> [outs]`" lines, the first for a name, leaving out a
# name whose effect has a side written with "...".
[*] -> [* | sl:List(str)]
word documented-rows
    "docs/reference/compile_time_api.md" root-path file_read if
        2drop "cannot read docs/reference/compile_time_api.md" fail-test strlist_new ret
    end
    "(?m)^[- ] `([^`]+)` `\\[([^\\]]*)\\]\\s*->\\s*\\[([^\\]]*)\\]" 0 regex_compile
    strlist_new strlist_new 0
    let t tn re seen_ rows at in
        begin
            re t tn at regex_search_from not if break end
            re 0 regex_group nip at!
            re 1 regex_group over - swap t + swap
            let na nn in
                # (one that does not come back is not in the table: the check knows it by name)
                seen_ na nn strlist_contains? t at + tn at - "`, does not come back" starts_with? or not if
                    seen_ na nn strlist_push seen_!
                    re 2 regex_group over - swap t + swap count-items
                    re 3 regex_group over - swap t + swap count-items
                    let i o in
                        i 0 >= o 0 >= and if
                            rows na nn i o row strlist_push rows!
                        end
                    end
                end
            end
        again
        re regex_free
        rows strlist_sort
    end
end

# The rows of the compiler's table (selfhost/l2s_effect.sl's ct-effects literal,
# between its CT EFFECTS markers: "NAME IN OUT" items between \n escapes),
# the first for a name, as ct-effect finds it.
[*] -> [* | sl:List(str)]
word table-rows
    "selfhost/l2s_effect.sl" root-path file_read if 2drop "cannot read selfhost/l2s_effect.sl" fail-test strlist_new ret end
    let src srcn in
        src srcn "# BEGIN CT EFFECTS" index_of
        src srcn "# END CT EFFECTS" index_of
        let from to in
            from 0 < to from < or if "selfhost/l2s_effect.sl has no CT EFFECTS table" fail-test strlist_new ret end
            src from + to from -
        end
    end
    let t tn in
        t tn "word ct-effects\n    \"" index_of
        dup 0 < if drop "selfhost/l2s_effect.sl has no ct-effects literal" fail-test strlist_new ret end
        21 +
        t tn "\"" 4 pick index_of_from
        dup 0 < if 2drop "selfhost/l2s_effect.sl's ct-effects literal is not closed" fail-test strlist_new ret end
        over - swap t + swap
    end
    "\\n" split strlist_new strlist_new
    let items names_ rows in
        items strlist_len for j in
            j items swap strlist_get split_ws
            let f in
                f strlist_len 3 == if
                    names_ f 0 strlist_get strlist_contains? not if
                        names_ f 0 strlist_get strlist_push names_!
                        rows f 0 strlist_get
                        f 1 strlist_get parse_int drop f 2 strlist_get parse_int drop
                        row strlist_push rows!
                    end
                end
            end
        end
        rows strlist_sort
    end
end

# The list's strings, a line each (a new string).
[* | sl:List(str)] -> [*, addr:ptr | len:int]
word show join-lines end

test "the effect table is the documented one"
    # (when they differ, selfhost/l2s_effect.sl's ct-effects items are to be made
    # as the expected text shows them)
    table-rows show documented-rows show assert-str=
end

# ---------------------------------------------------------------------------
#  The warnings
# ---------------------------------------------------------------------------

# The files checked: the .sl files under tests, examples, extra_tests and
# tools/l2tests/data/stack_check (not in a build directory), as paths from the
# root, sorted.
[*] -> [* | sl:any]
word sources
    strlist_new
    let sl in
        "tests" "examples" "extra_tests" "tools/l2tests/data/stack_check"
        4 for
            ".sl" files-under
            let found in
                found strlist_len for j in
                    j found swap strlist_get
                    2dup in-build? if 2drop else sl -rot strlist_push sl! end
                end
            end
        end
        sl strlist_sort
    end
end

# Whether the line is one of the stack check's warnings, or its error about an effect.
[*, addr:ptr | len:int] -> [* | bool]
word warning?
    let a n in
        a n "warning: stack effect:" starts_with? a n "error: stack effect:" starts_with? or
        a n "[stack-check]" starts_with? or
        a n "[extern-type-check]" starts_with? or
        a n "warning: return stack:" starts_with? or
        a n "error[effect-wrong]:" starts_with? or
    end
end

# Compiles the file (its path from the root) with --no-artifact
# --check-rstack: its warnings, sorted, a line each, and whether it
# compiled (exit status 0, within 300 seconds; or its effects, or a call in main, are wrong).
[*, rel:ptr | rel_len:int] -> [*, addr:ptr, len:int | compiled:bool]
word warnings
    let p pn in
        l2s p pn cmd_arg "--no-artifact" cmd_arg "--check-rstack" cmd_arg
        300000 cmd_timeout run
        out py-text "\n" str_cat err py-text str_cat py-splitlines
        let sl in
            strlist_new
            sl strlist_len for j in
                j sl swap strlist_get
                2dup warning? if rel-root strlist_push else 2drop end
            end
            strlist_sort join-lines
        end
        code 0 == err "error[effect-wrong]" contains? or err "[stack-check] error: " contains? or
    end
end

# The file's warnings are the ones recorded for it, or none when nothing
# is recorded.  Under L2_UPDATE_GOLDENS=1 the warnings of a file that has
# some, now or in the recording, are recorded instead.
[*, rel:ptr, rel_len:int, text:ptr | text_len:int] -> [*]
word as-recorded
    let k kn t tn in
        "L2_UPDATE_GOLDENS" env-set? if
            tn "test_c_stack_check" golden-doc k kn json_get 0 != or if
                "test_c_stack_check" k kn t tn golden
            end
            ret
        end
        t tn
        "test_c_stack_check" golden-doc k kn json_get json_str
        dup 0 == if 2drop "" end
        "tools/l2tests/data/goldens/test_c_stack_check.json" k kn _l2t_streq
    end
end

# The files are split among eight tests, which run at once.
@timeout 600000
test-each "warnings as recorded" ( 0 ) ( 1 ) ( 2 ) ( 3 ) ( 4 ) ( 5 ) ( 6 ) ( 7 )
    sources
    let shard sl in
        sl strlist_len 0 assert>
        sl strlist_len for i in
            i shard 8 shard? if
                sl i strlist_get
                let p pn in
                    p pn warnings
                    let t tn ok in
                        ok if p pn t tn as-recorded end
                        # every case compiles and is warned about
                        p pn "tools/l2tests/data/stack_check/" starts_with? if
                            ok not tn 0 == or if
                                p pn ": a case not compiled, or not warned about" str_cat "" assert-str=
                            end
                        end
                    end
                end
            end
        end
    end
end

test "the cases are there"
    "tools/l2tests/data/stack_check" ".sl" files-under strlist_len 0 assert>
end

# A program of more ops than l2s's log first held (1400 words of 200
# pushes and drops each), then a word whose comment does not match it.
[*] -> [*, addr:ptr | len:int]
word big-source
    4096 strbuf_new "import stdlib.sl\n" strbuf_append
    1400 for
        "word big" strbuf_append
        r@ int>str strbuf_append
        200 for " 1 drop" strbuf_append end
        " end\n" strbuf_append
    end
    "[*, a:any | b:any] -> [* | c:any]\nword late drop drop end\nword main 0 end\n" strbuf_append
    dup strbuf_data over strbuf_len str_copy rot strbuf_free
end

test "a word after many ops is checked as the others"
    "big.sl" big-source write-scratch
    let p pn in
        l2s p pn cmd_arg "--no-artifact --no-cache" args run
        out+err "error[effect-wrong]: 'late' leaves 0 cells, but its effect says 1\n" assert-contains
    end
end

# A match of three guards, guard BAD of them leaving a cell too many.
[* | bad:int] -> [*, ptr | int]
word guards-source
    let bad in
        256 strbuf_new
        "import stdlib.sl\n[* | n:int] -> [* | r:int]\nword pick\n    match\n" strbuf_append
        3 for i in
            "        [*] when " strbuf_append
            i bad == if "dup " strbuf_append end
            i 1 + int>str strbuf_append " == => 1\n" strbuf_append
        end
        "        [*] => 0\n    end\nend\nword main 3 pick puti 0 end\n" strbuf_append
        dup strbuf_data over strbuf_len str_copy rot strbuf_free
    end
end

test-each "each guard of a match is checked" ( 0 ) ( 1 ) ( 2 )
    let bad in
        "guards.sl" bad guards-source write-scratch
        let p pn in
            l2s p pn cmd_arg "--check --no-cache" args run
            "has a match guard (line " bad 5 + int>str str_cat ") that changes the stack by +1" str_cat
            let m mn in out+err m mn assert-contains end
        end
    end
end
