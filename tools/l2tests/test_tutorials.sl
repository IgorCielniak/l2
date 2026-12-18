# The tutorials' examples that the documentation tests only compile (they
# show no output block test.py could compare): each is taken from its
# Markdown file, built with the options the tutorial gives, run, and what
# it prints is checked against the text the tutorial shows after it, line
# by line (lines with addresses or times left out).  The compiler is the
# one under test (support.sl's l2c-path), named build/l2c in the text.
#
#   docs/tutorials/debugging.md   the stack-effect warnings, --check-dstack,
#                                 --stack-guard with --crash-handler,
#                                 --check-rstack, the crash report,
#                                 --leak-check, --ir-report and --dump-ir
#   docs/tutorials/embedding.md   a host program linking libl2, eval.sl,
#                                 eval-file and compile-word
#   docs/tutorials/testing.md     the test runner's reports
#
#   build/l2c tools/l2tests/test_tutorials.sl -o build/l2tests/test_tutorials
#   build/l2tests/test_tutorials

import ./support.sl

# ---------------------------------------------------------------------------
#  The documents
# ---------------------------------------------------------------------------

#doc [*, name | name_len] -> [*, addr | len]
# The text of docs/tutorials/NAME (the test fails when it cannot be read).
word doc
    "docs/tutorials/" 2swap str_cat root-path file_read not if
        2drop "cannot read a tutorial" fail-test "" ret
    end
end

#marker-at [*, text, text_len, marker | marker_len] -> [* | index]
# Where the marker is in the text (the test fails when it is not there:
# the tutorial changed).
word marker-at
    with t tn m mn in
        t @ tn @ m @ mn @ index_of
        dup 0 < if
            drop "the tutorial no longer has " m @ mn @ str_cat fail-test 0
        end
    end
end

#example [*, doc, doc_len, marker | marker_len] -> [*, addr | len]
# The source of the ```l2 block of the tutorial that holds the marker.
word example
    with d dn m mn in
        d @ dn @ doc
        with t tn in
            t @ tn @ m @ mn @ marker-at
            # (the block starts after the last "```l2\n" before the marker)
            t @ over "```l2\n" last-before 6 +
            with at from in
                t @ from @ + tn @ from @ - "```" index_of
                t @ from @ + swap
            end
        end
    end
end

#last-before [*, text, end, pattern | pattern_len] -> [* | index]
# The index of the last occurrence of the pattern in the text's first end
# bytes (the test fails when there is none).
word last-before
    last_index_of dup 0 < if drop "no ```l2 block before the marker" fail-test 0 end
end

#shown [*, doc, doc_len, marker, marker_len | k] -> [*, addr | len]
# The k-th ```text block (from 1) after the one holding the marker: the
# output the tutorial shows.
word shown
    with d dn m mn k in
        d @ dn @ doc
        with t tn in
            t @ tn @ m @ mn @ marker-at
            k @ for
                t @ over + tn @ 2 pick - "```text\n" index_of
                dup 0 < if drop "no ```text block after the marker" fail-test end
                + 8 +
            end
            t @ over + tn @ 2 pick - "```" index_of
            swap t @ + swap
        end
    end
end

#shows [*, actual, actual_len, shown, shown_len, skip | skip_len] -> [*]
# Each line of the shown text, except empty ones and those containing SKIP
# (when not empty), is a line of the actual text.
word shows
    with a an s sn k kn in
        "\n" a @ an @ str_cat "\n" str_cat
        s @ sn @ lines
        with t tn sl in
            sl @ strlist_len for
                sl @ sl @ strlist_len r@ - strlist_get
                with l ln in
                    ln @ 0 == kn @ if l @ ln @ k @ kn @ contains? or end not if
                        t @ tn @ "\n" l @ ln @ str_cat "\n" str_cat assert-contains
                    end
                end
            end
        end
    end
end

# ---------------------------------------------------------------------------
#  Building and running
# ---------------------------------------------------------------------------

#build [*, name, name_len, src, src_len, args | args_len] -> [*]
# Writes the source to NAME.sl in the scratch directory and compiles it
# there with the arguments (split at spaces): code, out and err are the
# compiler's.
word build
    with n nn s sn a an in
        n @ nn @ ".sl" str_cat s @ sn @ write-scratch 2drop
        scratch l2c-in n @ nn @ ".sl" str_cat cmd_arg a @ an @ args "--no-cache" cmd_arg run
    end
end

#exe [*, name, name_len, args | args_len] -> [*]
# Runs ./NAME in the scratch directory with the arguments: code, out and
# err are the program's.
word exe
    with n nn a an in
        scratch "./" n @ nn @ str_cat __sup_command a @ an @ args run
    end
end

#transcript [*] -> [*, addr | len]
# The last run's stdout and stderr, then "exit CODE", as the tutorials
# show a command line ending in `; echo "exit $?"`.
word transcript out+err "exit " str_cat code int>s str_cat "\n" str_cat end

global __tt_compiled
global __tt_compiledn

#keep-compiler-output [*] -> [*]
# Keeps the compiler's stdout and stderr, for a transcript of a build and
# a run.
word keep-compiler-output out+err __tt_compiledn swap ! __tt_compiled swap ! end

#compiled [*] -> [*, addr | len]
# The output kept by keep-compiler-output.
word compiled __tt_compiled @ __tt_compiledn @ end

# ---------------------------------------------------------------------------
#  debugging.md
# ---------------------------------------------------------------------------

test "debugging: the stack-effect warnings"
    "stack" "debugging.md" "word clamp-to-byte" example "-o stack" build
    code 0 assert=
    out+err "debugging.md" "word clamp-to-byte" 1 shown "" shows
end

test "debugging: a word that takes too much"
    "underflow" "debugging.md" "100 add3" example "-o underflow" build
    keep-compiler-output
    "underflow" "" exe
    compiled out+err str_cat "debugging.md" "100 add3" 1 shown "" shows
    "underflow" "debugging.md" "100 add3" example "--check-dstack -o underflow" build
    code 0 assert=
    "underflow" "" exe
    transcript "debugging.md" "100 add3" 2 shown "" shows
end

test "debugging: a stack that overflows"
    "overflow" "debugging.md" "100000 count-down" example "--stack-guard --crash-handler -o overflow" build
    code 0 assert=
    "overflow" "" exe
    code 139 assert=
    # (the depth at the fault depends on where the guard page falls in the
    # stack's first page: the tutorial's is l2c's, a little over 8192)
    err "debugging.md" "100000 count-down" 1 shown "data stack: " shows
    err "\ndata stack: 82" assert-contains
end

test "debugging: --check-rstack"
    "returns" "debugging.md" "word has-zero?" example "-o returns" build
    "returns" "" exe
    out "1\n" assert-str=
    "returns" "debugging.md" "word has-zero?" example "--check-rstack -o returns" build
    keep-compiler-output
    "returns" "" exe
    compiled transcript str_cat "debugging.md" "word has-zero?" 1 shown "" shows
end

test "debugging: the crash report"
    "crash" "debugging.md" "word sum-list" example "-o crash" build
    "crash" "" exe
    code 139 assert=
    out "small: 6\n" assert-str=
    "crash" "debugging.md" "word sum-list" example "--crash-handler -o crash" build
    "crash" "" exe
    transcript "debugging.md" "word sum-list" 1 shown "" shows
end

test "debugging: --leak-check"
    "/etc/hostname" is_file? not if "the example reads /etc/hostname" skip-test end
    "leaky" "debugging.md" "word scratch 4096 alloc end" example "--leak-check" build
    # (the address of the mapping is left out)
    transcript "debugging.md" "word scratch 4096 alloc end" 1 shown "bytes at 0x" shows
    err "4096 bytes at 0x" assert-contains
    err "still mapped, mapped in mmap <- alloc <- scratch <- main" assert-contains
end

test "debugging: --ir-report and --dump-ir"
    "ir" "debugging.md" "word raw-write" example "-O3 --ir-report -o ir" build
    code 0 assert=
    out+err "debugging.md" "word raw-write" 1 shown "" shows
    "ir" "debugging.md" "word raw-write" example "-O3 --dump-ir -o ir" build
    out+err "debugging.md" "word raw-write" 2 shown "" shows
end

# ---------------------------------------------------------------------------
#  embedding.md
# ---------------------------------------------------------------------------

#with-libl2s [*, args | args_len] -> [*, addr | len]
# The arguments, and for l2c the l2s library an eval.sl program links (l2s
# links it itself): build/libl2s.a.
word with-libl2s
    l2s? if ret end
    " -l " str_cat "build/libl2s.a" root-path str_cat
end

test "embedding: a host program calling eval_env"
    lib-a "the target's eval library (tools/build_l2_lib.sh, tools/build_libl2s.sh)" require
    "host" "embedding.md" "extern eval_env 3 0" example
    "-o host -l " lib-a str_cat " -lc" str_cat build
    code 0 assert=
    "host" "" exe
    code 0 assert=
    out "100\n1\n" assert-str=
    err "nosuchword" assert-contains
end

test "embedding: eval.sl"
    "build/libl2s.a" root-path "l2s's library (tools/build_libl2s.sh)" require
    "evals" "embedding.md" "\"1 2 +\" eval" example "-o evals" with-libl2s build
    code 0 assert=
    "evals" "" exe
    code 0 assert=
    out "3\n100\n0\n" assert-str=
end

test "embedding: eval-file and compile-word"
    "build/libl2s.a" root-path "l2s's library (tools/build_libl2s.sh)" require
    # (rules.sl is the first text the tutorial shows after the example)
    "rules.sl" "embedding.md" "word tax 3 * 100 / end" 1 shown write-scratch 2drop
    "prices" "embedding.md" "word tax 3 * 100 / end" example "--source-embed -o prices" with-libl2s build
    code 0 assert=
    "prices" "" exe
    code 0 assert=
    out "embedding.md" "word tax 3 * 100 / end" 2 shown assert-str=
    # (without --source-embed, the program's own tax is unknown to eval)
    "prices" "embedding.md" "word tax 3 * 100 / end" example "-o prices" with-libl2s build
    "prices" "" exe
    out "140\n" assert-starts-with
    out "206" assert-not-contains
end

# ---------------------------------------------------------------------------
#  testing.md
# ---------------------------------------------------------------------------

#run-test-file [*, name, name_len, marker, marker_len, args | args_len] -> [*]
# Builds testing.md's example holding the marker as NAME.sl and runs it
# with the arguments, in the scratch directory.
word run-test-file
    with n nn m mn a an in
        n @ nn @ "testing.md" m @ mn @ example "-o " n @ nn @ str_cat build
        code 0 assert=
        n @ nn @ a @ an @ exe
    end
end

test "testing: a first test file"
    "double_test" "doubles zero" "" run-test-file
    code 0 assert=
    out "..\n2 passed in " assert-starts-with
end

test "testing: failed checks"
    "sum_test" "hello warld" "" run-test-file
    code 1 assert=
    # (the summary's time is left out)
    out "testing.md" "hello warld" 1 shown " in " shows
    out "0 passed, 2 failed in " assert-contains
end

test "testing: output, exits and crashes"
    "out_test" "captures what it wrote" "-v" run-test-file
    code 0 assert=
    out "3 passed" assert-contains
end

test "testing: a suite with fixtures"
    "suite_test" "suite \"buffers\"" "-v" run-test-file
    code 0 assert=
    out "buffers/appends" assert-contains
    out "buffers/starts empty" assert-contains
    out "2 passed" assert-contains
end

test "testing: test-each and properties"
    "rows_test" "test-each \"lengths\"" "-v" run-test-file
    code 0 assert=
    out "doubles (-3 -6)" assert-contains
    out "5 passed" assert-contains
    "props_test" "property \"short strings stay short\"" "" run-test-file
    code 0 assert=
    out "2 passed" assert-contains
end

test "testing: a worked example"
    "wc_test" "suite \"count-words\"" "--no-timing" run-test-file
    code 1 assert=
    # (the properties' seed is left out)
    out "testing.md" "suite \"count-words\"" 1 shown "(seed " shows
    out "5 passed, 1 failed (seed " assert-contains
end

test "testing: modifiers"
    "mod_test" "@todo \"the progress bar" "" run-test-file
    code 0 assert=
    out "sxt.\n" assert-starts-with
end

test "testing: a program with its own main"
    "main_test" "\"setting up\" puts" "" run-test-file
    code 0 assert=
    out "setting up\n." assert-starts-with
    out "1 passed" assert-contains
end
