# Every word called (or referenced by pointer) from a definition or macro
# body in stdlib/ must exist once that file is imported:
# the --check-references lint.  Unknown words are otherwise reported only
# when a definition is emitted or run, so a typo in an unused library word
# would never fail a build.  Checked with the compiler under test
# (support.sl's compiler-path), run from the root.
#
#   selfhost/l2s tools/l2tests/test_library_references.sl -o build/l2tests/test_library_references
#   build/l2tests/test_library_references

import ./tools_support.sl

# Compiles the file with --no-artifact --no-cache and the flags, from the
# root, with the target's settings.
[*, path:ptr, path_len:int, flags:ptr | flags_len:int] -> [*]
word check
    let p pn f fn in
        l2s p pn cmd_arg "--no-artifact --no-cache" args f fn args target-env run
    end
end

# The library's modules, as paths from the root, in order; and what users of l2 mux import.
[*] -> [* | sl:List(str)]
word libraries
    library-files strlist_new let from sl in
        from strlist_len for i in sl "stdlib/" from i strlist_get str_cat strlist_push sl! end
        sl "tools/mux/api.sl" strlist_push
    end
end

# The --check-references lint over the library, imported: its errors (an
# unknown word, or a file that does not compile), with its stderr when
# any; "" when it is clean.  A library that makes main itself, of the code
# outside of words (tools/mux/api.sl), gets none.
[*, library:ptr | library_len:int] -> [*, addr:ptr | len:int]
word unresolved
    let l ln in
        l ln root-path file_read ignore let text:str in
            "refs.sl" "import stdlib.sl\nimport " l ln str_cat
            text "ct-parser-top-code" contains? if "\n" else "\nword main 0 end\n" end str_cat write-scratch
        end
        "--check-references" check
        ""
        err lines
        let sl in
            sl strlist_len for j in
                j sl swap strlist_get 2dup "error" starts_with? if str_cat "\n" str_cat else 2drop end
            end
        end
        dup 0 == code 0 != and if 2drop "exit status " code int>s str_cat "\n" str_cat end
        dup if l ln ":\n" str_cat 2swap str_cat err str_cat end
    end
end

# The libraries are split between four tests, which run at once.
test-each "every reference resolves" ( 0 ) ( 1 ) ( 2 ) ( 3 )
    libraries
    let shard sl in
        sl strlist_len 10 assert>
        sl strlist_len for j in
            j dup 4 % shard == if
                sl swap strlist_get unresolved "" assert-str=
            else drop end
        end
    end
end

test "unknown words in unused definitions are reported"
    "bad.sl" "word unused typo-word end\nmacro m () `x` emit nope ;\nword main 0 end\n" write-scratch
    let p pn in
        p pn "" check
        code 0 == not if "the plain build failed:\n" report str_cat fail-test end
        p pn "--check-references" check
        code 1 assert=
        err "'unused' refers to unknown word 'typo-word'" assert-contains
        err "'m' refers to unknown word 'nope'" assert-contains
    end
end
