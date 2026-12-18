# Debugging L2 programs with gdb, in the compiler under test (support.sl's
# l2c-path): --debug maps the code to .sl lines (a breakpoint on a word
# stops at its source, the runtime after it maps to no line), the commands
# of tools/gdb/l2.py (l2-break, l2-stack, l2-rstack, l2-bt, l2-word), and
# `l2 debug` handing gdb the built program and the script (checked with a
# stand-in gdb that prints its arguments, so it needs no gdb).
#
#   build/l2c tools/l2tests/test_gdb.sl -o build/l2tests/test_gdb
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

#second-word [*, addr | len] -> [*, addr | len]
# The text between its first and second space (Python's split(" ")[1]).
word second-word
    32 split_char dup strlist_len 2 < if drop "" else 1 strlist_get end
end

@timeout 600000
test "the commands of tools/gdb/l2.py"
    require-gdb
    "g.sl" PROGRAM write-scratch
    with src srcn in
        "g_" target-name str_cat scratch-path
        with exe exen in
            scratch l2c-in src @ srcn @ cmd_arg "--no-cache --debug -O0 -o" args exe @ exen @ cmd_arg
            300000 cmd_timeout run
            "the --debug build" ok
            "gdb" cmd_new "-batch" cmd_arg "set debuginfod enabled off" ex
            "-x" cmd_arg "tools/gdb/l2.py" root-path cmd_arg
            "l2-break inner?" ex "run" ex "l2-stack" ex "l2-rstack" ex "l2-bt" ex "l2-word $pc" ex
            exe @ exen @ cmd_arg 300000 cmd_timeout run
            out "g.sl:2" assert-contains
            out "data stack: 2 cells\n  [0] 5 (0x5)\n  [1] 2 (0x2)" assert-contains
            out "return stack: 0 cells" assert-contains
            out frame-lines
            with fl in
                ""
                fl @ strlist_len upto
                    fl @ swap strlist_get second-word str_cat " " str_cat
                end
                "inner? outer main _start " assert-str=
                fl @ strlist_len 4 assert>=
                fl @ strlist_len 4 >= if
                    fl @ 1 strlist_get "g.sl:3" assert-contains
                    # (no line in the compiler's own .debug_line)
                    fl @ 3 strlist_get " at " assert-not-contains
                end
            end
            out lines dup strlist_len 1 - strlist_get "inner?" assert-str=
        end
    end
end

test "l2 debug"
    # (gdb is a script printing its arguments, a line each)
    "build/l2c" root-path exists? not if "build/l2c not built (l2 debug builds with it)" skip-test end
    "g.sl" PROGRAM write-scratch
    with src srcn in
        "bin" scratch-path mkdir_p drop
        "bin/gdb" "#!/bin/sh\nfor a in \"$@\"; do echo \"$a\"; done\n" write-scratch 493 chmod drop
        # (L2_COMPILER=l2c: l2 fails without l2c, not falling back to main.py)
        "l2" root-path cmd_new "debug" cmd_arg src @ srcn @ cmd_arg "x" cmd_arg "y" cmd_arg scratch cmd_cwd
        "PATH" "bin" scratch-path ":" str_cat "PATH" getenv drop str_cat cmd_env
        "XDG_CACHE_HOME" ".c" scratch-path cmd_env
        "L2_COMPILER" "l2c" cmd_env 300000 cmd_timeout run
        "l2 debug" ok
        out lines
        with sl in
            sl @ "tools/gdb/l2.py" root-path strlist_has? assert-true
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
