# --preview, --macro-preview and --macro-profile in the compiler under
# test (support.sl's compiler-path), compared with the output recorded in
# tools/l2tests/data/goldens/test_c_previews.json (the scratch directory and the root's
# path written as <dir> and <root>):
#
# * --preview: the compile-time execution trace and the transformed source
#   are the recorded text (generated label numbers aside);
# * --macro-preview: every macro and rewrite preview is the recorded one;
# * --macro-profile: the recorded macros, expansion counts and token
#   counts (the times, and so the order of rows with equal counts, are
#   each run's own), and the profile written to a file;
# * a preview is not taken from the compile cache.
#
# The programs are the one below (prog.sl, written to the scratch
# directory) and three of the suite's; each compile runs from the root
# with --no-artifact --temp-dir SCRATCH/build.
#
#   selfhost/l2s tools/l2tests/test_c_previews.sl -o build/l2tests/test_c_previews
#   build/l2tests/test_c_previews

import ./parity_support.sl

# The program written as prog.sl.
[*] -> [*, addr:ptr | len:int]
word preview-source
    "import stdlib.sl
macro sq (x) `$x $x *` emit ;
word helper 3 0 for 1 + end end
word setup \"hello\" drop 42 end
compile-time setup
word main
  sq 5 puti cr
  0 if \"yes\" puts else \"no\" puts end
  [ 1 2 3 ] drop
  &helper drop
  helper puti cr
  0
end
"
end

# The program to compile: prog.sl (written to the scratch directory, as an
# absolute path) or a path from the root.
[*, name:ptr | name_len:int] -> [*, addr:ptr | len:int]
word source
    2dup "prog.sl" streq if preview-source write-scratch end
end

# Compiles the program from the root with --no-artifact --temp-dir
# SCRATCH/build and the flag (and an argument, when the flag has a space:
# "--macro-profile FILE"); a check that it exits with 0 (a failure shows
# stderr).
[*, source:ptr, source_len:int, flag:ptr | flag_len:int] -> [*]
word compile
    let s sn f fn in
        l2s 300000 cmd_timeout s sn cmd_arg "--no-artifact" cmd_arg
        "--temp-dir" cmd_arg "build" scratch-path cmd_arg f fn args run
        rc 0 == if ret end
        "exit " rc int>s str_cat ":\n" str_cat err py-text str_cat "" assert-str=
    end
end

# The text, with the scratch directory and the root written as <dir> and
# <root>, is the one recorded under "KIND NAME".
[*, text:ptr, text_len:int, kind:ptr, kind_len:int, name:ptr | name_len:int] -> [*]
word recorded
    let t tn k kn s sn in
        "test_c_previews" k kn " " str_cat s sn str_cat
        t tn scratch "<dir>" replace rel-root golden
    end
end

# The part of the text from "[preview] compile-time execution trace:" to
# the last "[preview] end\n" after it ("" when there is none).
[*, addr:ptr | len:int] -> [*, addr:ptr | len:int]
word trace
    let a n in
        a n "[preview] compile-time execution trace:" index_of
        a n "[preview] end\n" last_index_of
        let from to in
            from 0 < to from 39 + < or if "" ret end
            a from + to 14 + from -
        end
    end
end

test-each "--preview" ( "prog.sl" ) ( "tests/ct/meta_rewrite_superpowers.sl" )
    ( "extra_tests/fn_dsl_test.sl" ) ( "tests/macros/match_repetition.sl" )
    let name namen in
        name namen source "--preview" compile
        out py-text trace
        dup 0 assert>
        labels "preview" name namen recorded
    end
end

# The macro and rewrite previews of the text: each "[macro-preview]" or
# "[rewrite-preview]" line and the lines starting with two spaces after
# it, joined by newlines (a new string).
[*, addr:ptr | len:int] -> [*, addr:ptr | len:int]
word previews
    py-splitlines
    0 let sl keep in
        strlist_new
        sl strlist_len for j in
            j sl swap strlist_get
            let a n in
                a n "[macro-preview]" starts_with? a n "[rewrite-preview]" starts_with? or if
                    1 keep!
                elif a n "  " starts_with? not if
                    0 keep!
                end
                keep if a n strlist_push end
            end
        end
        "\n" join
    end
end

test-each "--macro-preview" ( "prog.sl" ) ( "tests/ct/meta_rewrite_superpowers.sl" )
    ( "extra_tests/fn_dsl_test.sl" ) ( "tests/macros/match_repetition.sl" )
    let name namen in
        name namen source "--macro-preview" compile
        err py-text previews
        dup 0 assert>
        "macro-preview" name namen recorded
    end
end

# The --macro-profile rows of the text (its "[macro-profile]" lines but
# the heading): each one's name, calls and tokens, in sorted order, a row
# a line, joined by newlines (a new string).
[*, addr:ptr | len:int] -> [*, addr:ptr | len:int]
word profile-rows
    py-splitlines
    let sl in
        strlist_new
        sl strlist_len for j in
            j sl swap strlist_get
            2dup "[macro-profile]" starts_with? -rot 2dup "total-ms" contains? not
            let ok a n inner in
                ok inner and if
                    # the fields 1 to 3, joined by a byte that sorts before
                    # any a field holds (as Python sorts the tuples)
                    a n split_ws
                    let f in
                        64 strbuf_new
                        f strlist_len 4 min 1 max 1 - for k in
                            k dup if swap 1 strbuf_append_char swap end
                            f swap 1 + strlist_get strbuf_append
                        end
                        strbuf_detach strlist_push
                    end
                end
            end
        end
        strlist_sort "\n" join
        # (the fields joined by spaces)
        1 strbuf_new 1 strbuf_append_char strbuf_detach " " replace
    end
end

test-each "--macro-profile" ( "tests/ct/meta_rewrite_superpowers.sl" )
    ( "extra_tests/fn_dsl_test.sl" ) ( "tests/macros/match_repetition.sl" )
    let name namen in
        name namen "--macro-profile" compile
        err py-text profile-rows
        dup 0 assert>
        "macro-profile" name namen recorded
    end
end

test "--macro-profile into a file"
    "profile/macros.txt" scratch-path
    let p pn in
        "tests/ct/meta_rewrite_superpowers.sl" "--macro-profile " p pn str_cat compile
        out py-text "[info] wrote macro profile to " p pn str_cat assert-contains
        p pn file_read not if 2drop "" end
        "[macro-profile] name calls tokens total-ms avg-us max-us" assert-starts-with
    end
end

# The words an immediate word at the top level makes, and one whose name
# has a dash: definitions of the file like its others; the stdlib's are not.
test "--preview shows the definitions compile-time code makes"
    "makes.sl" "import stdlib.sl
word pair ct-parser-consume let n in
    `word $( n token-lexeme ).one 11 end word $( n token-lexeme ).two 22 end` emit
end end immediate compile-only
pair nums
word do-it nums.one nums.two + end
word main do-it puti cr 0 end
" write-scratch "--preview" compile
    out "word nums.one\n    11\nend\n\nword nums.two\n    22\nend\n" assert-contains
    out "word do-it\n    nums.one\n    nums.two\n    +\nend\n" assert-contains
    out "word cr\n" assert-not-contains
end

test "previews are not cached"
    "prog.sl" source
    let s sn in
        l2s 120000 cmd_timeout s sn cmd_arg "-o" cmd_arg "p" scratch-path cmd_arg
        "--temp-dir" cmd_arg "build" scratch-path cmd_arg run
        rc 0 assert=
        l2s 120000 cmd_timeout s sn cmd_arg "-o" cmd_arg "p" scratch-path cmd_arg
        "--temp-dir" cmd_arg "build" scratch-path cmd_arg "--preview" cmd_arg run
        out py-text "2. compile-time setup" assert-contains
    end
end
