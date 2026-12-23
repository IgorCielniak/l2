# Debugging L2 programs with gdb, in the compiler under test (support.sl's
# l2c-path): --debug maps the code to .sl lines (a breakpoint on a word
# stops at its source, the runtime after it maps to no line), plain gdb's
# bt, break, list, step and next work on the words, and `l2 debug` hands
# gdb the built program (checked with a stand-in gdb that prints its
# arguments, so it needs no gdb).
#
#   selfhost/l2s tools/l2tests/test_gdb.sl -o build/l2tests/test_gdb
#   build/l2tests/test_gdb

import ./support.sl

#ok [*, what | what_len] -> [*]
# Fails the test (with WHAT and the run's output) unless the last run
# exited with 0.
word ok
    code 0 == if 2drop ret end
    " failed (exit " str_cat code int>s str_cat "):\n" str_cat out+err str_cat fail-test
end

const PROGRAM "import stdlib.sl
word inner? dup 1 + 77 drop end
word outer 5 3 for 9 end drop drop drop inner? * end
word main
    2 outer puti cr 0
end
"

#require-gdb [*] -> [*]
# Skips the test when gdb is not installed.
word require-gdb "gdb" have? not if "gdb is not installed" skip-test end end

#ex [*, cmd, addr | len] -> [* | cmd]
# Adds "-ex TEXT" to the command.
word ex rot "-ex" cmd_arg -rot cmd_arg end

#frame-lines [*, addr | len] -> [* | sl]
# The lines of the text that start with "#" (gdb's frames).
word frame-lines
    lines
    with sl in
        strlist_new
        sl @ strlist_len upto
            sl @ swap strlist_get
            2dup "#" starts_with? if strlist_push else 2drop end
        end
    end
end

@timeout 600000
test "gdb on a --debug build"
    require-gdb
    "g.sl" PROGRAM write-scratch
    with src srcn in
        "g_" target-name str_cat scratch-path
        with exe exen in
            scratch l2s-in src @ srcn @ cmd_arg "--no-cache --debug -O0 -o" args exe @ exen @ cmd_arg
            300000 cmd_timeout run
            "the --debug build" ok
            "gdb" cmd_new "-batch" cmd_arg "set debuginfod enabled off" ex
            "break inner?" ex "run" ex "bt" ex "list" ex "break g.sl:5" ex "next" ex "next" ex
            "info line g.sl:5" ex "continue" ex
            exe @ exen @ cmd_arg 300000 cmd_timeout run
            out "g.sl:2" assert-contains
            out "word outer 5 3 for" assert-contains
            out "Breakpoint 2 at" assert-contains
            out "Line 5 of" assert-contains
            out frame-lines
            with fl in
                fl @ strlist_len 3 assert>=
                fl @ strlist_len 3 >= if
                    fl @ 0 strlist_get "inner? () at" assert-contains
                    fl @ 1 strlist_get "in outer () at" assert-contains
                    fl @ 1 strlist_get "g.sl:3" assert-contains
                    fl @ 2 strlist_get "in main () at" assert-contains
                end
            end
        end
    end
end

test "l2 debug"
    # (gdb is a script printing its arguments, a line each)
    "selfhost/l2s" root-path "l2 debug builds with it" require
    "g.sl" PROGRAM write-scratch
    with src srcn in
        "bin" scratch-path mkdir_p drop
        "bin/gdb" "#!/bin/sh\nfor a in \"$@\"; do echo \"$a\"; done\n" write-scratch 493 chmod drop
        # (L2_COMPILER=l2s: l2 fails without l2s, not falling back to another)
        "l2" root-path cmd_new "debug" cmd_arg src @ srcn @ cmd_arg "x" cmd_arg "y" cmd_arg scratch cmd_cwd
        "PATH" "bin" scratch-path ":" str_cat "PATH" getenv drop str_cat cmd_env
        "XDG_CACHE_HOME" ".c" scratch-path cmd_env
        "L2_COMPILER" "l2s" cmd_env 300000 cmd_timeout run
        "l2 debug" ok
        out lines
        with sl in
            sl @ "--args" strlist_index_of
            with i in
                i @ 0 >= if
                    sl @ strlist_len i @ 4 + assert=
                    sl @ i @ 1 + strlist_get exists? assert-true
                    sl @ i @ 2 + strlist_get "x" assert-str=
                    sl @ i @ 3 + strlist_get "y" assert-str=
                else "no --args" fail-test end
            end
        end
    end
end
