# Coverage in the compiler under test (support.sl's l2c-path): a
# --coverage build records the source lines it reaches in l2cov.out (also
# when the program exits through a syscall); OUTPUT.covmap lists the
# points; a label's line counts when a jump reaches it; tools/l2cov.py
# reports the lines not run and the words that never ran; `l2 cov` does it
# in one command.
#
#   build/l2c tools/l2tests/test_coverage.sl -o build/l2tests/test_coverage
#   build/l2tests/test_coverage

import ./support.sl

#ok [*, what | what_len] -> [*]
# Fails the test (with WHAT and the run's output) unless the last run
# exited with 0.
word ok
    code 0 == if 2drop ret end
    " failed (exit " str_cat code int>s str_cat "):\n" str_cat out+err str_cat fail-test
end

#cov-build [*, src, src_len, exe | exe_len] -> [*]
# Builds SRC with --coverage into EXE, in the scratch directory.
word cov-build
    with s sn e en in
        scratch l2c-in s @ sn @ cmd_arg "--no-cache --coverage -o" args e @ en @ cmd_arg
        300000 cmd_timeout run
        "the --coverage build" ok
    end
end

#in-scratch [*, prog | prog_len] -> [*]
# Runs the program in the scratch directory (60 seconds at most).
word in-scratch cmd_new scratch cmd_cwd 60000 cmd_timeout run end

#l2cov [*, exe | exe_len] -> [*]
# Runs tools/l2cov.py on the program, in the scratch directory.
word l2cov
    with e en in
        scratch python-in "tools/l2cov.py" root-path cmd_arg e @ en @ cmd_arg 60000 cmd_timeout run
    end
end

#point-lines [*, exe, exe_len, src | src_len] -> [*, addr | len]
# The lines of SRC that have points in EXE.covmap, in order, each with
# whether one of its points ran (a nonzero byte at its index in
# l2cov.out): "4:1 5:1 7:0 ..." (a new string).
word point-lines
    with e en s sn in
        64 cells alloc dup 64 cells 255 memset
        e @ en @ ".covmap" str_cat file_read not if "no .covmap" fail-test end lines
        "l2cov.out" scratch-path file_read not if "no l2cov.out" fail-test end
        with seen sl c cn in
            sl @ strlist_len upto
                with i in
                    sl @ i @ strlist_get 9 split_char
                    with f in
                        f @ strlist_len 3 assert=
                        f @ 0 strlist_get s @ sn @ streq if
                            f @ 1 strlist_get parse_int drop
                            with line in
                                line @ 0 >= line @ 64 < and if
                                    i @ cn @ < if c @ i @ + c@ 0 != else 0 end
                                    seen @ line @ cells + @ 1 == or
                                    seen @ line @ cells + swap !
                                end
                            end
                        end
                    end
                end
            end
            ""
            64 upto
                seen @ over cells + @ dup 0 < if 2drop else
                    with line ran in
                        dup if " " str_cat end
                        line @ int>s str_cat ":" str_cat ran @ int>s str_cat
                    end
                end
            end
        end
    end
end

test "counts and the report"
    "c.sl" "import stdlib.sl
word unused 1 2 + end
word choose
    0 > if
        \"positive\" puts
    else
        \"not\" puts
    end
end
word main
    5 choose
    0
end
" write-scratch
    with src srcn in
        "c_" target-name str_cat scratch-path
        with exe exen in
            src @ srcn @ exe @ exen @ cov-build
            exe @ exen @ in-scratch
            code 0 assert= out "positive\n" assert-str=
            exe @ exen @ src @ srcn @ point-lines "4:1 5:1 6:1 7:0 8:1 11:1 12:1" assert-str=
            exe @ exen @ l2cov
            out "6/7 lines (85.7%)" assert-contains
            out "not run 7: \"not\" puts" assert-contains
            out "words that never ran: unused (2)" assert-contains
        end
    end
end

test "inlined words ran"
    # A word inlined into its callers ran when its code did (its points
    # are the caller's in the map).
    "i.sl" "import stdlib.sl\n#sq [* | n] -> [* | n2]\nword sq dup * end
inline word twice 2 * end\nword unused 1 drop end
word main\n    5 sq puti cr\n    3 twice puti cr\n    0\nend\n" write-scratch
    "i_" target-name str_cat scratch-path
    with exe exen in
        exe @ exen @ cov-build
        exe @ exen @ in-scratch
        out "25\n6\n" assert-str=
        exe @ exen @ l2cov
        out "words that never ran: unused (5)\n" assert-contains
    end
end

test "an exit by syscall, and l2 cov"
    "e.sl" "import stdlib.sl\nword main\n    \"before\" puts\n    3 exit\n    \"after\" puts\nend\n" write-scratch
    with src srcn in
        "l2" root-path cmd_new "cov" cmd_arg src @ srcn @ cmd_arg scratch cmd_cwd
        "XDG_CACHE_HOME" ".c" scratch-path cmd_env 300000 cmd_timeout run
        out "before" assert-contains
        out "the program exited with 3" assert-contains
        out "2/3 lines" assert-contains
        out "not run 5: \"after\" puts" assert-contains
    end
end
