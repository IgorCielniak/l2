# The command-line tools of the compiler under test (support.sl's
# compiler-path): --version, --ct-run-main, --emit-asm -o -, --annotate-asm,
# --emit-ir, --emit-tokens, --align, -lPATH, the assembler or linker
# failing or missing, --clean removing only the compiler's files, project
# settings in a flags pragma, -v 1 timing, builds of one name at once,
# --watch, the REPL's :doc/:effect/:stack and multi-line input, and the
# `l2` entry point (new, build, run, test, shebang scripts, how it picks
# its compiler), which runs selfhost/l2s.  Each test works in its scratch
# directory.
#
#   selfhost/l2s tools/l2tests/test_cli_tools.sl -o build/l2tests/test_cli_tools
#   build/l2tests/test_cli_tools

import ./tools_support.sl

# Writes p.sl to the scratch directory: a program with a float, a string
# with an escape, a loop, a branch and a word pointer.
[*] -> [*]
word program
    "p.sl" "import stdlib.sl
word sq dup * end
word f 1.5 drop 0.1 drop \"a\\tb\" drop 3 for 1 drop end 1 if 2 else 3 end drop &sq drop end
word main
    3 sq puti cr f
    0
end
" write-scratch 2drop
end

# Gives the command XDG_CACHE_HOME in DIR/.cache of the scratch directory
# and L2_COMPILER=l2s (the l2 entry point fails without l2s, not falling
# back to another compiler).
[* | cmd:ptr] -> [* | cmd:ptr]
word cache-env
    "XDG_CACHE_HOME" ".cache" scratch-path cmd_env "L2_COMPILER" "l2s" cmd_env
end

# Runs the compiler under test in the scratch directory with the
# arguments (split at spaces) and cache-env.
[*, args:ptr | args_len:int] -> [*]
word cli comp-cmd cache-env run end

# cli, which must succeed: its stdout.
[*, args:ptr | args_len:int] -> [*, addr:ptr | len:int]
word cli-out cli ok out end

test "--version names the commit and the compiler"
    "git" cmd_new "-C" cmd_arg root cmd_arg "rev-parse --short=12 HEAD" args run
    out trim
    let head hn in
        "--version" cli
        out trim "^l2 \\S+ \\((l2s)\\)$" assert-match
        out trim split_ws
        let w in
            w strlist_len 3 assert=
            w strlist_len 3 == if
                w 2 strlist_get "(" "l2s" str_cat ")" str_cat assert-str=
                hn if w 1 strlist_get head hn assert-starts-with end
            end
        end
    end
end

# --ct-run-main exits with main's status (128 + N for signal N) and builds
# the executable all the same.
test "--ct-run-main exits with main's status"
    "three.sl" "import stdlib.sl\nword main \"ran\" puts 3 end\n" write-scratch 2drop
    "trap.sl" "import stdlib.sl\nword main 1 0 / end\n" write-scratch 2drop
    "three.sl --no-cache --ct-run-main -o three" cli
    rc 3 assert=
    out "ran" assert-contains
    "three" scratch-path exists? assert-true
    "trap.sl --no-cache --ct-run-main -o trap" cli
    # (SIGFPE)
    rc 136 assert=
end

# The program of a runtime-only case: main prints "ran" and reaches the
# runtime-only word a directly, through a word, through an inline word's
# body, or through a word compile-time code flags after the call.
[*, name:ptr | name_len:int] -> [*, addr:ptr | len:int]
word rt-source
    let n nn in
        n nn "direct" streq if
            "word a 1 end runtime-only\nword main \"ran\" puts a drop 0 end\n" ret
        end
        n nn "through" streq if
            "word a 1 end runtime-only\nword b a 1 + end\nword main \"ran\" puts b drop 0 end\n" ret
        end
        n nn "inline" streq if
            "word a 1 end runtime-only\ninline word w a 2 + end\nword main \"ran\" puts w drop 0 end\n" ret
        end
        "word a 1 end\nword b a end
word q \"a\" \"runtime-only\" 1 ct-def-set-flag end compile-only
compile-time q\nword main \"ran\" puts b drop 0 end\n"
    end
end

# main runs at compile time with --ct-run-main (--script, --leak-check): a
# runtime-only word it calls is ct-runtime-only-target at the call, and
# main does not run; a plain build runs it.
test-each "--ct-run-main refuses a runtime-only word" ( "direct" ) ( "through" ) ( "inline" ) ( "late" )
    let n nn in
        n nn ".sl" str_cat "import stdlib.sl\n" n nn rt-source str_cat write-scratch 2drop
        "--ct-run-main" "--script" "--leak-check"
        3 for
            let m mn in
                n nn ".sl --no-cache " str_cat m mn str_cat cli
                rc 1 assert=
                out "ran" assert-not-contains
                err "error[ct-runtime-only-target]: word 'a' is runtime-only and cannot be executed at compile time"
                assert-contains
            end
        end
        n nn ".sl --no-cache -o prog" str_cat cli ok
        "prog" exe-out "ran\n" assert-str=
    end
end

test "--script and --ct-run-main link the library that eval.sl's words are in"
    "ev.sl" "import stdlib.sl\nimport eval.sl\nword main \"6 7 *\" eval drop puti cr 0 end\n" write-scratch 2drop
    "--script ev.sl" cli-out "42\n" assert-str=
    "--no-cache --ct-run-main --no-artifact ev.sl" cli-out "42\n" assert-starts-with
end

test "a runtime-only word main does not reach is no error"
    "unused.sl" "import stdlib.sl\nword a 1 end runtime-only\nword u a end\nword main \"ran\" puts 0 end\n"
    write-scratch 2drop
    "unused.sl --no-cache --script" cli
    rc 0 assert=
    out "ran\n" assert-str=
end

# Builds m.sl with the flags: the lines of its stdout and stderr but the
# [info] ones, with the [macro-profile] lines (their timings vary, and
# their order by them) as their first four fields, in name order, at the
# end.
[*, flags:ptr | flags_len:int] -> [*, addr:ptr | len:int]
word rebuild-report
    "m.sl -o m --temp-dir t " 2swap str_cat cli ok
    out+err lines strlist_new strlist_new
    let sl plain prof in
        sl strlist_len for j in
            j sl swap strlist_get
            let l ln in
                l ln "[info]" starts_with? not if
                    l ln "[macro-profile]" starts_with? if
                        l ln split_ws
                        let w in
                            "" w strlist_len 4 min for i in
                                i if " " str_cat end
                                w i strlist_get str_cat
                            end
                            w strlist_free
                        end
                        prof -rot strlist_push prof!
                    else
                        plain l ln strlist_push plain!
                    end
                end
            end
        end
        plain strlist-show prof strlist_sort strlist-show str_cat
    end
end

# --ct-break, --macro-preview and --macro-profile report again when
# nothing changed (a cached build would skip what they report).
test-each "reports on unchanged rebuilds" ( "--ct-break probe" ) ( "--macro-preview" ) ( "--macro-profile" )
    "m.sl" "import stdlib.sl\nword probe 1 drop end\ncompile-time probe
macro twice (x) `$x $x` emit ;\nword main twice 3 + puti cr 0 end\n" write-scratch 2drop
    let f fn in
        f fn rebuild-report
        f fn rebuild-report
        let a an b bn in
            an 0 assert>
            a an b bn assert-str=
        end
    end
end

# The line before the first that is LABEL in the list ("" when it is not
# there or is the first).
[*, sl:List(str), label:ptr | label_len:int] -> [*, addr:ptr | len:int]
word line-before
    let sl a n in
        sl a n strlist_index_of
        dup 0 > if 1 - sl swap strlist_get else drop "" end
    end
end

# --align aligns each word, also one after a word's `ret` (the pass over
# the assembly takes code after a ret out, not an `align`).
test "--align after a return"
    "a.sl" "import stdlib.sl\nword two 2 end noinline\nword three 3 end noinline
word main two three + puti cr 0 end\n" write-scratch 2drop
    "a.sl --align --emit-asm -o a.asm --no-cache" cli ok
    # the stripped lines that are not empty
    "a.asm" read-scratch lines strlist_new
    let all sl in
        all strlist_len for j in
            j all swap strlist_get trim dup if sl -rot strlist_push sl! else 2drop end
        end
        sl "w_two:" line-before "align 16" assert-str=
        sl "w_three:" line-before "align 16" assert-str=
        sl "w_main:" line-before "align 16" assert-str=
    end
end

# -lPATH (joined) links the library at PATH, as -l PATH does.
test-each "a joined library path" ( "-l ./libtwo.a" ) ( "-l./libtwo.a" )
    let f fn in
        "two.c" "long two(void) { return 2; }\n" write-scratch 2drop
        "cc -c -o two.o two.c && ar rcs libtwo.a two.o" sh-ok
        "uses.sl" "import stdlib.sl\nextern long two()\nword main two puti cr 0 end\n" write-scratch 2drop
        "uses.sl --no-cache -o uses " f fn str_cat cli ok
        "uses" exe-out "2\n" assert-str=
    end
end

# nasm (or ld) failing: its message, then `[error] command failed` and
# exit status 1, no traceback.
test "the assembler failing"
    "bad.sl" "import stdlib.sl\n:asm bad {\n    mov rax, [r12]   # not a nasm comment\n} ;
word main 1 bad drop 0 end\n" write-scratch 2drop
    "bad.sl --no-cache -o bad" comp-cmd "L2_BACKEND" "nasm" cmd_env run
    rc 1 assert=
    err "error[parser-asm-invalid]: " assert-contains
    err "bad.sl:3:5\n" assert-contains
    out+err "Traceback" assert-not-contains
end

# A mistake in an :asm body: told at its place in the source, not by the line of the
# assembly written from it; what the object file of an earlier build says is not needed.
test-each "a mistake in an :asm body is told at its place"
    ( "jmp nowhere" "'nowhere' is no label, register or symbol" "6:9" )
    ( "jmp .near" "'.near' is no label, register or symbol" "6:9" )
    ( "mov rax, rbxx ; rbxx" "'rbxx' is no label, register or symbol" "6:14" )
    ( "movv rax, 1" "'movv' is no instruction" "6:5" )
    ( "mov eax, rbx" "invalid combination of opcode and operands" "6:5" )
    ( "add [rax], 1" "operation size not specified" "6:5" )
    let b bn m mn at atn in
        "nasm" have? not if "nasm is needed" skip-test end
        "bad.sl" "import stdlib.sl\n[*] -> [*]\n:asm bad {\n  .start: ; here\n\n    " b bn str_cat "\n    ret\n}\n;\nword main bad 0 end\n" str_cat write-scratch 2drop
        "bad.sl --no-cache -o bad" cli
        rc 1 assert=
        err "error[parser-asm-invalid]: " m mn str_cat "\n" str_cat assert-contains
        err "bad.sl:" at atn str_cat "\n" str_cat assert-contains
        err "command failed" assert-not-contains
    end
end

test-each "and so without nasm on PATH"
    ( "jmp .near" "'.near' is no label, register or symbol\n" "4:9" )
    ( "mov eax, rbx" "invalid combination of opcode and operands (mov eax, rbx); nasm, which would build it instead, is not on PATH\n" "4:5" )
    let b bn m mn at atn in
        "bad.sl" "import stdlib.sl\n[*] -> [*]\n:asm bad {\n    " b bn str_cat "\n}\n;\nword main bad 0 end\n" str_cat write-scratch 2drop
        "bad.sl --no-cache -o bad" comp-cmd "PATH" "/nowhere" cmd_env run
        rc 1 assert=
        err "error[parser-asm-invalid]: " m mn str_cat assert-contains
        err "bad.sl:" at atn str_cat "\n" str_cat assert-contains
    end
end

test "a mistyped instruction that stands alone is taken for a label, with a warning"
    "nasm" have? not if "nasm is needed" skip-test end
    "alone.sl" "import stdlib.sl\n[*] -> [*]\n:asm alone { syscal } ;\nword main alone 0 end\n" write-scratch 2drop
    "alone.sl --no-cache -o alone" cli ok
    err "warning[parser-asm-invalid]: 'syscal' is no instruction and was taken for a label (one is written `syscal:`)\n" assert-contains
    err "alone.sl:3:14\n" assert-contains
end

# nasm or ld not on PATH: `[error] failed to exec TOOL`, then `[error]
# command failed` and exit status 1, no traceback.
test-each "a missing tool" ( "nasm" "ld" ) ( "ld" "nasm" )
    "nasm" have? "ld" have? and not if "nasm and ld are needed" skip-test end
    "ok.sl" "import stdlib.sl\nword main 1 puti cr 0 end\n" write-scratch 2drop
    let m mn p pn in
        # a directory with the present one alone, as PATH
        "no-" m mn str_cat mkdir-scratch
        let bin binn in
            p pn which drop bin binn p pn path_join symlink
            "ok.sl --no-cache -o ok --temp-dir t-" m mn str_cat comp-cmd cache-env
            "PATH" bin binn cmd_env
            # (nasm's backend: l2s's default is its own assembler, no tool;
            # ld's linker: l2s's default is its own)
            "L2_BACKEND" "nasm" cmd_env "L2_LINKER" "ld" cmd_env run
        end
        rc 1 assert=
        err "[error] failed to exec " m mn str_cat ": No such file or directory" str_cat assert-contains
        err "[error] command failed" assert-contains
        out+err "Traceback" assert-not-contains
    end
end

test "assembly to stdout, and annotated"
    program
    "p.sl --no-cache --emit-asm -o -" cli-out "w_main:" assert-contains
    "-" scratch-path exists? assert-false
    "p.sl --no-cache --emit-asm --annotate-asm -o -" cli-out
    2dup "    ; p.sl:5  3 sq puti cr f" assert-contains
    "%line" assert-not-contains
    "p.sl --no-cache --emit-asm --annotate-asm --debug -o -" cli-out "%line" assert-contains
end

# The assembly's lines that are code: not a comment, not empty.
[*, addr:ptr | len:int] -> [*, addr:ptr | len:int]
word code-of
    lines strlist_new
    let all sl in
        all strlist_len for j in
            j all swap strlist_get trim
            2dup ";" starts_with? over 0 == or if 2drop else sl -rot strlist_push sl! end
        end
        sl strlist-show
    end
end

# -O3's SSA form keeps each op's source line: its code has them as the
# comments -O2 writes, and is the code it writes without them.
test "-O3 annotated: the SSA form's code with its lines"
    "o3a.sl" "import stdlib.sl
word sq dup * end
word tri dup 0 > if dup 1 + * 2 / end end noinline
word main
    3 sq puti cr
    10 tri puti cr
    0
end
" write-scratch 2drop
    "o3a.sl --no-cache -O3 --ir-report --annotate-asm --no-artifact" cli ok
    err "[ir] tri: compiled" assert-contains
    err "[note]" assert-not-contains
    "o3a.sl --no-cache -O3 --emit-asm --annotate-asm -o -" cli-out
    let a an in
        a an "    ; o3a.sl:3  word tri dup 0 > if dup 1 + * 2 / end end noinline\n" assert-contains
        a an "    ; o3a.sl:5  3 sq puti cr\n" assert-contains
        a an "    ; o3a.sl:6  10 tri puti cr\n" assert-contains
        a an code-of
        "o3a.sl --no-cache -O3 --emit-asm -o -" cli-out code-of assert-str=
    end
    "o3a.sl --no-cache -O3 --annotate-asm -o o3a" cli ok
    "o3a" exe-out "9\n55\n" assert-str=
end

test "the builtin syscall is written in place with --annotate-asm and --debug"
    "sys.sl" "import stdlib.sl
word main 1 \"hi\\n\" 3 1 syscall drop 0 end
" write-scratch 2drop
    "sys.sl --no-cache --emit-asm --annotate-asm -o -" cli-out
    2dup "call w_syscall" assert-not-contains
    "    syscall\n" assert-contains
    "sys.sl --no-cache --emit-asm --debug -o -" cli-out
    2dup "call w_syscall" assert-not-contains
    "    syscall\n" assert-contains
end

test "IR and tokens"
    program
    "p.sl --emit-ir" cli-out
    2dup "word f\n  literal 1.5\n  word drop\n  literal 0.1\n" assert-contains
    2dup "  literal \"a\\tb\"\n" assert-contains
    "  word_ptr sq\n" assert-contains
    "p.sl --emit-tokens" cli-out "1:1\timport\n1:8\tstdlib.sl\n2:1\tword\n" assert-starts-with
end

test "--clean removes only the compiler's files"
    "b/sub" mkdir-scratch 2drop
    "b/x.o" "" write-scratch 2drop
    "b/x.asm" "" write-scratch 2drop
    "b/y.o" "" write-scratch 2drop
    "b/prog" "" write-scratch 2drop
    "--clean --temp-dir " "b" scratch-path str_cat cli
    code 0 assert=
    "b" scratch-path listdir ignore
    let dl in
        dl dl_len 3 assert=
    end
    "b/y.o" scratch-path exists? assert-true
    "b/prog" scratch-path exists? assert-true
    "b/x.o" scratch-path exists? assert-false
end

test "options in a flags pragma"
    "src" mkdir-scratch 2drop
    "src/main.sl" "import stdlib.sl\nword main \"hi\" puts 0 end\n" write-scratch 2drop
    "project.sl" "flags \"-o out/app -O2\"\nimport src/main.sl\n" write-scratch 2drop
    "project.sl --no-cache" cli ok
    "out/app" exe-out "hi\n" assert-str=
end

# Writes c.sl: program's p.sl with an immediate word that runs
# compile-time code (a word it calls twice).
[*] -> [*]
word ct-program
    program
    "c.sl" "import p.sl
word ct-sq dup * end compile-only
word ct-four 2 ct-sq ct-sq drop end immediate compile-only
word unused ct-four end
" write-scratch 2drop
end

test "--time-report: the phases, the slowest definitions, the compile-time words"
    ct-program
    "c.sl --no-cache --no-artifact --time-report" cli ok
    err "time report: " assert-contains
    err "\n  parse " assert-contains
    err "\n    c.sl " assert-contains
    err "\n      p.sl " assert-contains
    err "\n  checks " assert-contains
    err "\n  optimize " assert-contains
    err "\n  emission " assert-contains
    err "definitions that took the most time" assert-contains
    err "  ct-sq  <- ct-four x2" assert-contains
    err "  ct-four  <- (source) x1" assert-contains
    # (written: no artifact, the backend's phases with one)
    "c.sl --no-cache -o c --time-report r.txt" cli ok
    "r.txt" read-scratch
    let a n in
        a n "\n  backend " assert-contains
        a n "\n    parse and encode " assert-contains
    end
end

test "--macro-profile: a view of the time report's macros"
    "m.sl" "import stdlib.sl
macro twice (x) `$x $x +` emit ;
const SEVEN 7
word main twice 2 twice 3 + SEVEN + puti cr 0 end
" write-scratch 2drop
    "m.sl --no-cache --no-artifact --macro-profile --time-report" cli ok
    err "[macro-profile] twice 2 6 " assert-contains
    err "[macro-profile] SEVEN 1 1 " assert-contains
    # (the time report's call tree has the same macros, by line)
    err "  twice (macro)  <- (source) x2" assert-contains
    err "  SEVEN (macro)  <- (source) x1" assert-contains
end

test "--time-report-format json and --time-report-stacks"
    ct-program
    "c.sl --no-cache --no-artifact --time-report r.json --time-report-format json --time-report-stacks s.txt" cli ok
    "r.json" read-scratch json_parse
    let d in
        d 0 assert!=
        d if
            d "phases" json_get "name" json_get json_str "compile" assert-str=
            d "phases" json_get "children" json_get json_len 3 assert>=
            d "definitions" json_get json_len 0 assert>
            # (ct-sq's row: its calls and its caller)
            d "compile_time" json_get 0 0
            let ct row i in
                while i ct json_len < do
                    ct i json_at dup "name" json_get json_str "ct-sq" streq if row! else drop end
                    1 i+!
                end
                row 0 assert!=
                row if
                    row "calls" json_get json_int 2 assert=
                    row "callers" json_get 0 json_at "name" json_get json_str "ct-four" assert-str=
                end
            end
            d json_free
        end
    end
    "s.txt" read-scratch "\nc.sl:4;ct-four;ct-sq " assert-contains
end

# (what a static-assert runs is called by no word of the program: the report took its
# place in the table of words from it, and crashed)
test "--time-report: a word that a static-assert runs"
    "sa.sl" "import stdlib.sl\nword k 88 end\nstatic-assert k 88 == \"no\" end\nword main 0 end\n" write-scratch 2drop
    "sa.sl --no-cache --no-artifact --time-report" cli ok
end

test "--time-report: every caller of a word, and calls nested 4500 deep"
    "" 100 for i in
        "word c" str_cat i int>s str_cat " leaf end compile-only\ncompile-time c" str_cat i int>s str_cat "\n" str_cat
    end
    "many.sl" 2swap "import stdlib.sl\nword leaf 1 drop end compile-only\n" 2swap str_cat
    "word deep dup 0 > if 1 - deep end end compile-only\nword go 4500 deep drop end compile-only\ncompile-time go\nword main 0 end\n" str_cat
    write-scratch 2drop
    "many.sl --no-cache --no-artifact --ct-max-depth 9000 --time-report r.json --time-report-format json" cli ok
    "r.json" read-scratch json_parse
    let d in
        d 0 assert!=
        d if
            d "compile_time" json_get
            let ct in
                0
                ct json_len for j in
                    j let found i in
                        ct i json_at
                        let row in
                            row "name" json_get json_str "leaf" streq if
                                row "callers" json_get json_len 100 assert= 1 found+!
                            end
                            row "name" json_get json_str "deep" streq if
                                row "calls" json_get json_int 4501 assert= 1 found+!
                            end
                        end
                        found
                    end
                end
                2 assert=
            end
            d json_free
        end
    end
end

test "-v 1 times the phases"
    program
    "p.sl --no-cache -v 1 -o p" cli
    err "[v1] parse:" assert-contains
    err "[v1] checks, optimization and code emission:" assert-contains
    err "[v1] total:" assert-contains
end

# Sources of one name share <temp>/<stem>.asm and .o: builds of them at
# once wait for each other.
test "builds of one name at once"
    8 for i in
        "d" i int>s str_cat
        let d dn in
            d dn mkdir-scratch 2drop
            d dn "/prog.sl" str_cat
            "import stdlib.sl\nword main " i int>s str_cat " puti cr 0 end\n" str_cat write-scratch 2drop
        end
    end
    # (the eight builds started together by the shell, each one's output
    # and status kept in its directory)
    "sh" cmd_new "-c" cmd_arg
    "for i in 0 1 2 3 4 5 6 7; do (\"$0\" d$i/prog.sl --no-cache -o d$i/prog > d$i/log 2>&1; echo $? > d$i/rc) & done; wait"
    cmd_arg compiler-path cmd_arg scratch cmd_cwd "NO_COLOR" "1" cmd_env cache-env run
    8 for i in
        "d" i int>s str_cat
        let d dn in
            d dn "/rc" str_cat read-scratch "0\n" streq not if
                "the build of " d dn str_cat "/prog.sl failed:\n" str_cat
                d dn "/log" str_cat read-scratch str_cat fail-test
            end
            d dn "/prog" str_cat exe-out i int>s "\n" str_cat assert-str=
        end
    end
end

@timeout 120000
test "--watch builds again when the source changes"
    "w.sl" "import stdlib.sl\nword main 1 puti cr 0 end\n" write-scratch 2drop
    # (the watcher's stdout and stderr in watch.log; exec: the pid is the
    # compiler's)
    "sh" cmd_new "-c" cmd_arg "exec \"$0\" w.sl -o w --watch > watch.log 2>&1" cmd_arg
    compiler-path cmd_arg scratch cmd_cwd "NO_COLOR" "1" cmd_env
    dup cmd_spawn 0 assert= swap cmd_free
    monotonic_ns 60000000000 +
    let pid deadline in
        while "w" scratch-path exists? not monotonic_ns deadline < and do 200 sleep_ms end
        500 sleep_ms
        "w.sl" "import stdlib.sl\nword main 2 puti cr 0 end\n" write-scratch 2drop
        # (a run may find the program being written again)
        while monotonic_ns deadline < do
            300 sleep_ms
            "w" exe-out "2\n" streq if break end
        end
        "w" exe-out
        pid 15 kill ignore pid 0 waitpid ignore 2drop
        "2\n" assert-str=
    end
    "watch.log" read-scratch "[watch] w.sl changed; building again" assert-contains
end

test "--check-integrity, --docs and the REPL"
    "--check-integrity" cli out "ok\n" assert-str=
    "--docs --docs-query puts" cli
    out "puts" assert-contains
    out "[*, addr:ptr | len:int] -> [*]" assert-contains
    "--repl" comp-cmd cache-env
    "word sq\n  dup *\nend\n5 sq puti cr\n7 8\n:stack\n:doc puts\n:effect strlen\n:quit\n" cmd_stdin run
    out "25" assert-contains
    out "<2> 7:int 8:int" assert-contains
    out "puts [*, addr:ptr | len:int] -> [*]" assert-contains
    out "l2> [* | addr:ptr:rsi] -> [* | len:int:rax]" assert-contains
end

# Runs the l2 entry point (the root's l2) in DIR (in the scratch
# directory) with the arguments, NO_COLOR=1 and cache-env's settings for
# DIR.
[*, dir:ptr, dir_len:int, args:ptr | args_len:int] -> [*]
word l2-in
    let d dn a an in
        "l2" root-path cmd_new a an args
        d dn scratch-path cmd_cwd "NO_COLOR" "1" cmd_env
        "XDG_CACHE_HOME" d dn "/.cache" str_cat scratch-path cmd_env "L2_COMPILER" "l2s" cmd_env
        run
    end
end

# Goes on with selfhost/l2s (the one the l2 entry point runs), else the
# test is skipped (fails under L2_REQUIRE_TARGET=1).
[*] -> [*]
word require-l2s "selfhost/l2s" root-path "the l2 entry point's compiler" require end

# (-O3 with --release)
test-each "the l2 entry point" ( "" ) ( "--release" )
    require-l2s
    let f fn in
        "demo" f fn "-" "_" replace str_cat
        let name nn in
            "." "new " name nn str_cat l2-in
            code 0 assert=
            name nn "run " f fn str_cat l2-in
            code 0 assert=
            out "Hello from " name nn str_cat "!\n" str_cat assert-str=
            name nn "test " f fn str_cat l2-in
            code 0 == not if "l2 test failed:\n" report str_cat fail-test end
            out "1 passed, 0 failed" assert-contains
            name nn "build " f fn str_cat l2-in
            code 0 assert=
            name nn "/build/" str_cat name nn str_cat scratch-path exists? assert-true
        end
    end
end

# The driver older than its source is built again, once, also when it comes
# out the same and the compiler leaves the file as it is.
test "the l2 script builds the driver once"
    "cp" cmd_new "l2" root-path cmd_arg "." scratch-path cmd_arg run ok
    "mkdir -p selfhost build tools/l2
echo > tools/l2/main.sl
echo > tools/l2/editor.sl
printf '#!/bin/sh\\necho built >> log\\n' > selfhost/l2s
printf '#!/bin/sh\\necho driver\\n' > build/l2
chmod +x selfhost/l2s build/l2
touch -d '2020-01-01' build/l2
./l2
./l2
cat log" sh-ok out "driver\ndriver\nbuilt\n" assert-str=
end

test "a shebang script"
    require-l2s
    "hello.sl" "#!/usr/bin/env -S l2 run\nimport stdlib.sl\nword main argc puti cr 0 end\n" write-scratch
    2dup 493 chmod ignore
    cmd_new "a" cmd_arg "b" cmd_arg scratch cmd_cwd
    "PATH" root ":" str_cat "PATH" getenv drop str_cat cmd_env
    "XDG_CACHE_HOME" ".c" scratch-path cmd_env "L2_COMPILER" "l2s" cmd_env
    run
    code 0 assert=
    out "3\n" assert-str=
    "build" scratch-path exists? assert-false
end

# l2-in with L2_COMPILER set to the compiler ("" for none).
[*, dir:ptr, dir_len:int, compiler:ptr, compiler_len:int, args:ptr | args_len:int] -> [*]
word l2-env-in
    let d dn c cn a an in
        "l2" root-path cmd_new a an args
        d dn scratch-path cmd_cwd "NO_COLOR" "1" cmd_env
        "XDG_CACHE_HOME" d dn "/.cache" str_cat scratch-path cmd_env
        cn if "L2_COMPILER" c cn cmd_env else "L2_COMPILER" cmd_unset_env end
        run
    end
end

# l2 effects: an effect above each word of a file that has none, of the types that
# the compiler finds and the names of a leading let; --write writes them, after which there is nothing to change.
test "l2 effects"
    require-l2s
    "fx" mkdir-scratch 2drop
    "fx/e.sl" "import stdlib.sl\n\n# Doubles.\nword twice let n in n 2 * end end\n[*, a | b:any] -> [* | a]\nword keep drop end\n:asm put8 {\n    sub r12, 8\n    mov qword [r12], 8\n}\n;\nword say let s:str n:int in s puts n puti end end\nword main 0 end\n"
    write-scratch 2drop
    "fx" "effects e.sl" l2-in
    code 1 assert=
    out " # Doubles.\n+[* | n:int] -> [* | int]\n word twice " assert-contains
    out " word keep drop end\n+[*] -> [* | any]\n :asm put8 {" assert-contains
    err "would rewrite 1 of 1 file (3 edits)" assert-contains
    "fx" "effects --write e.sl" l2-in
    code 0 assert=
    "fx/e.sl" read-scratch
    "import stdlib.sl\n\n# Doubles.\n[* | n:int] -> [* | int]\nword twice let n in n 2 * end end\n[*, a | b:any] -> [* | a]\nword keep drop end\n[*] -> [* | any]\n:asm put8 {\n    sub r12, 8\n    mov qword [r12], 8\n}\n;\n[*, s:str | n:int] -> [*]\nword say let s:str n:int in s puts n puti end end\nword main 0 end\n"
    assert-str=
    "fx" "effects e.sl" l2-in
    code 0 assert= out "" assert-str= err "l2 migrate: nothing to change in 1 file\n" assert-str=
end

# l2 trace: what is before the -- is its own, what follows is the compiler's and
# the program's.
test "l2 trace"
    require-l2s
    "tr" mkdir-scratch 2drop
    "tr/t.sl" "import stdlib.sl\n[* | n:int] -> [* | m:int]\ninline word twice 2 * end\nword main argc twice puti cr argc 3 == if 4 else 0 end end\n" write-scratch 2drop
    "tr" "trace twice --no-times -- t.sl -v x" l2-in
    code 4 assert= out "6\n" assert-str= err "twice(n: 3) -> m: 6\n" assert-str=
    "tr" "trace twice --no-times -o t.txt -- -O3 t.sl -x" l2-in
    code 0 assert= out "4\n" assert-str= err "" assert-str=
    "tr/t.txt" read-scratch "twice(n: 2) -> m: 4\n" assert-str=
    "tr" "build t.sl --debug -p trace=twice -o t" l2-in
    code 0 assert=
    "tr" "trace tw* --if n_1_== --no-times -- ./t -y" l2-in
    code 2 assert= err "unknown word 'n_1_=='" assert-contains
    "tr" "trace tw* --no-times -- ./t -y" l2-in
    code 0 assert= err "twice(n: 2) -> m: 4\n" assert-str=
    # (the -- left out: a file at the end is the program)
    "tr" "trace twice --no-times t.sl" l2-in
    code 0 assert= err "twice(n: 1) -> m: 2\n" assert-str=
    "tr" "trace twice t.sl x" l2-in
    code 2 assert= err "l2 trace: write -- before t.sl" assert-contains
    "tr" "trace twice" l2-in
    code 1 assert= err "l2 trace: no FILE given and no project.sl" assert-contains
    "tr" "trace" l2-in
    code 2 assert= err "usage: l2 trace [OPTIONS] WORD..." assert-contains
end

# l2 stack-depth: main (and what it starts), or the word named after the file.
test "l2 stack-depth"
    require-l2s
    "sd" mkdir-scratch 2drop
    "sd/e.sl" "import stdlib.sl\nword show puti cr end\nword main 7 show 0 end\n" write-scratch 2drop
    "sd" "stack-depth -O0 e.sl" l2-in
    code 0 assert=
    out "main:\n  data    " assert-contains
    out " -> show " assert-contains
    "sd" "stack-depth e.sl show" l2-in
    code 0 assert=
    out "show:\n  data    " assert-contains
    out "main" assert-not-contains
    "sd" "stack-depth e.sl show more" l2-in
    code 0 != assert-true
    out err str_cat "usage: l2 stack-depth [OPTIONS] [FILE [WORD]]" assert-contains
end

# Words that call each other: the way is told once (it never ended).
test "l2 stack-depth of a program with a task-group"
    require-l2s
    "sd" mkdir-scratch 2drop
    "sd/g.sl" "import stdlib.sl\nimport taskgroup.sl\nword main task-group 3 for i in q( 1 puti ) task_start end end 0 end\n" write-scratch 2drop
    "sd" "stack-depth g.sl" l2-in
    code 0 assert=
    out "taskgroup.sl:__member (started as a thread or a task):" assert-contains
end

test-each "l2 COMMAND --help: what the usage says of it"
    ( "stack-depth" "l2 stack-depth [OPTIONS] [FILE [WORD]]" )
    ( "check" "l2 check [OPTIONS] [FILE] " )
    ( "db" "l2 db --ct [OPTIONS] [FILE]" )
    let c cn m mn in
        "sd" mkdir-scratch 2drop
        "sd" c cn " --help" str_cat l2-in
        code 0 assert= err "" assert-str=
        out m mn assert-contains
        out "l2 build" assert-not-contains
    end
end

# l2s --emit-effects: a line for each definition the stack check follows,
# NAME IN OUT FILE:LINE, with `commented` when it has an effect
# (the cells inferred, not the comment's); nothing is built.
test "l2s --emit-effects"
    require-l2s
    "fx2" mkdir-scratch 2drop
    "fx2/f.sl" "import stdlib.sl\nword w1 dup + end\n[*, a:any | b:any] -> [* | c:any]\nword w2 swap drop end\nword w3 drop 5 end\nword w4 1 + dup 0 < if drop ret end drop end\nword w5 0 exit end\nword main 0 end\n"
    write-scratch
    let fa fn in
        "selfhost/l2s" root-path cmd_new fa fn cmd_arg "--emit-effects" cmd_arg scratch cmd_cwd run
        code 0 assert=
        out lines
        let sl in
            "" sl strlist_len for j in
                j sl swap strlist_get 2dup fa fn contains? if
                    fa fn "" replace "\n" str_cat str_cat
                else 2drop end
            end
            "w1 1 1 :2\nw2 2 1 :4 commented\nw3 1 1 :5\nw4 1 0 :6\nw5 0 noreturn :7\nmain 0 1 :8\n" assert-str=
        end
        "fx2/f" scratch-path exists? assert-false
    end
end

# (another compiler: a script that prints a version of its own, and runs
# l2s for anything else)
[*] -> [*, path:ptr | path_len:int]
word fake-compiler
    "fake/l2x" "#!/bin/sh\nif [ \"$1\" = --version ]; then echo 'l2 0 (fake)'; exit 0; fi\nexec "
    "selfhost/l2s" root-path str_cat " \"$@\"\n" str_cat write-scratch
    2dup 493 chmod ignore
end

test "the l2 entry point's compiler"
    require-l2s
    "pick" mkdir-scratch 2drop
    "fake" mkdir-scratch 2drop
    "pick/v.sl" "import stdlib.sl\nword main 0 end\n" write-scratch 2drop
    fake-compiler
    let fa fn in
        # (--compiler, L2_COMPILER, then project.sl's line; l2s without them)
        "pick" "" "version" l2-env-in out "(l2s)" assert-contains
        "pick" "" "--version" l2-env-in out "(l2s)" assert-contains
        "pick" "" "version --compiler " fa fn str_cat l2-env-in out "(fake)" assert-contains
        "pick" fa fn "version" l2-env-in out "(fake)" assert-contains
        "pick" fa fn "version --compiler l2s" l2-env-in out "(l2s)" assert-contains
        "pick" fa fn "version --l2s" l2-env-in out "(l2s)" assert-contains
        "pick/project.sl" "# compiler: " fa fn str_cat "\nimport v.sl\n" str_cat write-scratch 2drop
        "pick" "" "version" l2-env-in out "(fake)" assert-contains
        "pick" "" "run" l2-env-in code 0 assert=
    end
    "pick" "" "version --compiler " "selfhost/l2s" root-path str_cat l2-env-in out "(l2s)" assert-contains
    # (no such compiler; the Python compiler is not run)
    "pick" "" "version --compiler /nonexistent/l2x" l2-env-in
    code 1 assert= err "/nonexistent/l2x does not exist" assert-contains
    "pick" "python" "version" l2-env-in
    code 1 assert= err "the Python compiler is gone" assert-contains
    "pick" "" "nosuch" l2-env-in
    code 2 assert= err "unknown command 'nosuch'" assert-contains
    # (near to a command, to an option)
    "pick" "" "biuld" l2-env-in
    code 2 assert= err "unknown command 'biuld' (did you mean build?)" assert-contains
    "pick" "" "merge --theris x" l2-env-in
    code 0 assert!= err "unknown option --theris (did you mean --theirs?)" assert-contains
end

# The l2 commands: those the files of tools/l2/ register.
[*] -> [* | names:ptr]
word commands
    strlist_new "cat " "tools/l2/" root-path str_cat "*.sl" str_cat "sh" cmd_new "-c" cmd_arg -rot cmd_arg cmd_output 0 assert= lines
    let names ls in
        ls strlist_len for i in
            ls i strlist_get
            let a n in
                a n "end command \"" index_of
                let at in
                    at 0 >= if
                        a at + 13 + n at - 13 - 2dup "\"" index_of nip names -rot strlist_push names!
                    end
                end
            end
        end
        names
    end
end

global g_faults         # what the test below found (a string)
global g_faultsn

# Notes what is wrong with the l2 command just run.
[*, bad:bool, args:ptr, args_len:int, what:ptr | what_len:int] -> [*]
word fault-if
    let bad a an w wn in
        bad if g_faults @ g_faultsn @ "l2 " str_cat a an str_cat ": " str_cat w wn str_cat "\n" str_cat g_faultsn! g_faults! end
    end
end

# l2 with the arguments, which ask for the command's help: on stdout,
# status 0.  (lev is a program of its own too.)
[*, dir:ptr, dir_len:int, name:ptr, name_len:int, args:ptr | args_len:int] -> [*]
word helps
    let d dn n nn a an in
        d dn a an l2-in
        code a an "its status is not 0" fault-if
        err nip a an "something on stderr" fault-if
        out n nn "lev" streq if "" else "l2 " end n nn str_cat contains? not a an "stdout does not name the command" fault-if
    end
end

test "l2 alone, l2 help and l2 --help say the same few commands"
    require-l2s
    "none" mkdir-scratch 2drop
    "none" "help" l2-in code 0 assert= out str_copy commands as List(str) let few:str names:List(str) in
        "none" "--help" l2-in code 0 assert= out few assert-str=
        "none" "" l2-in code 0 assert= out few assert-str=
        few '\n' count_byte 40 < assert-true
        # (each of them is a command)
        few lines foreach let line:str in
            line "    l2 " starts_with? if
                line.ptr 7 + line.len 7 - ' ' cut_char 2drop let name:str in
                    names name strlist_contains? name "help" streq or not if "l2 help names a command that is none: " name str_cat fail-test end
                end
            end
        end end
    end
end

# Every command there is, with a project and without one: --help, -h and
# `l2 help NAME` print its help and do nothing else, an option it has not
# is an error that names the command, and `l2 help all` lists it.
test "each l2 command has a help and refuses an unknown option"
    require-l2s
    "" g_faultsn! g_faults!
    "none" mkdir-scratch 2drop
    "proj" mkdir-scratch 2drop
    "proj/project.sl" "import stdlib.sl\nword main 0 end\n" write-scratch 2drop
    "none" "help all" l2-in
    code 0 assert=
    out str_copy commands
    let ua un names in
        # (the list is read: some of its first and last)
        names strlist_len 35 assert>
        names "db" strlist_contains? names "add" strlist_contains? and names "version" strlist_contains? and assert-true
        names strlist_len for i in
            names i strlist_get
            let n nn in
                ua un "\n    l2 " n nn str_cat contains? not n nn "l2 help all does not list it" fault-if
                2 for k in
                    k if "proj" else "none" end
                    let d dn in
                        d dn n nn n nn " --help" str_cat helps
                        d dn n nn n nn " -h" str_cat helps
                        d dn n nn "help " n nn str_cat helps
                        d dn n nn " --no-such" str_cat l2-in
                        code 0 == n nn "--no-such is no error" fault-if
                        out nip n nn "--no-such: something on stdout" fault-if
                        err n nn "lev" streq if "" else "l2 " end n nn str_cat contains? not
                        n nn "--no-such: the message does not name the command" fault-if
                        err "--no-such" contains? not n nn "--no-such: the message does not name the option" fault-if
                    end
                end
            end
        end
    end
    g_faults @ g_faultsn @ "" assert-str=
    # (nothing was built, made or removed; a cache may be there)
    "ls none proj" sh-ok out "none:\n\nproj:\nproject.sl\n" assert-str=
end

# (the tool's source is tools/migrate/main.sl)
test "l2 migrate builds its tool when the tree has none"
    require-l2s
    "R=" root str_cat "; mkdir tree tree/build && ln -s $R/stdlib $R/selfhost $R/tools tree && cp $R/build/l2 tree/build && tree/build/l2 migrate --list-rules" str_cat sh-ok
    out "bytes: " assert-contains
    "ls tree/build/l2migrate" sh-ok
end

test "the help of an l2 command's parts, and what is the program's"
    require-l2s
    "hp" mkdir-scratch 2drop
    "hp/p.sl" "import stdlib.sl\nword main 1 arg puts 0 end\n" write-scratch 2drop
    "hp" "db --ct --help" l2-in code 0 assert= out "l2 db --ct [OPTIONS] [FILE]" assert-contains
    "hp" "prof --heap -h" l2-in code 0 assert= out "--by WHAT" assert-contains
    "hp" "help prof --heap" l2-in code 0 assert= out "--by WHAT" assert-contains
    "hp" "help options -O3" l2-in code 0 assert= out "-O3\n" assert-starts-with
    "hp" "help nosuch" l2-in code 2 assert= err "there is no command 'nosuch'" assert-contains
    # (what follows the file is the program's)
    "hp" "run p.sl --help" l2-in code 0 assert= out "--help\n" assert-ends-with
    "hp" "run p.sl -h" l2-in code 0 assert= out "-h\n" assert-ends-with
    "hp" "check --no-such p.sl" l2-in code 2 assert=
    err "l2 check: unknown option: --no-such (l2 help options lists them)" assert-contains
    # (without a project: an option there is, or its value)
    "hp" "check -O2 -o" l2-in code 1 assert= err "l2 check: no FILE given" assert-contains
end
