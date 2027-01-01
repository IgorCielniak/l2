# The compiler under test (support.sl's compiler-path) runs --leak-check as
# recorded in tools/l2tests/data/goldens/test_c_leak_check.json: the program's output,
# the mmap and fd leak reports (call sites included) and the exit status.
#
# The programs are the cases in tools/l2tests/data/leak_check (each must be
# reported as a leak: exit status 1) and the tests test.py's leak-check
# mode runs: a tests/**/X.sl with an X.expected, no X.c or X.stdin, not
# in a build directory, whose meta file asks for none of compile_only,
# expect_compile_error, expected_exit, args, compile_args, libs,
# native_only, use_l2, nor has --leak-check in skip_flags, nor sets ct_run_main false.  (Not process_late: how often it
# opens /proc's files while it waits depends on the machine's load; nor
# async_uring_test and async_uring_cancel_test: how many files they open does,
# and whether there is a ring; test_async_uring looks at them.)  Each
# is run from the root as `L2C X.sl --leak-check --temp-dir DIR`; its report is the lines of stdout then stderr without
# the compiler's and the assembler's warnings and notes, addresses (0x...)
# written as 0x?, DIR as <tmp> and the root as <root>, then "exit STATUS".
# Skipped where programs cannot be traced (no ptrace).
#
#   selfhost/l2s tools/l2tests/test_c_leak_check.sl -o build/l2tests/test_c_leak_check
#   build/l2tests/test_c_leak_check

import ./parity_support.sl

# The programs' paths from the root: the cases, then the tests, each in
# name order.
[*] -> [* | sl:List(str)]
word programs
    "tools/l2tests/data/leak_check" ".sl" files-in
    "tests" ".sl" files-under
    let sl tests in
        tests strlist_len for j in
            j tests swap strlist_get
            let t tn in
                t tn meta-of
                let m in
                    t tn in-build? not
                    t tn "tests/general/process_late.sl" streq not and
                    t tn "tests/general/async_uring_test.sl" streq not and
                    t tn "tests/general/async_uring_cancel_test.sl" streq not and
                    t tn ".expected" with-suffix exists? and
                    m "compile_only" meta? not and
                    m "expect_compile_error" meta? not and
                    m "expected_exit" meta? not and
                    m "args" meta? not and
                    m "compile_args" meta? not and
                    m "libs" meta? not and
                    m "native_only" meta? not and
                    m "use_l2" meta? not and
                    m "skip_flags" json_get dup if "--leak-check" json_get end 0 == and
                    m "ct_run_main" json_get dup 0 == if drop 1 else json_bool end and
                    t tn ".c" with-suffix exists? not and
                    t tn ".stdin" with-suffix exists? not and
                    if sl t tn strlist_push sl! end
                end
            end
        end
        sl
    end
end

global __note_re

# Whether the line is an assembler's own warning or note
# (r"^\S+:\d+: (warning|note): ", `file.asm:12: warning: ...`: they depend
# on its version).
[*, addr:ptr | len:int] -> [* | bool]
word assembler-note?
    __note_re @ 0 == if
        "^\\S+:\\d+: (warning|note): " 0 regex_compile __note_re!
    end
    __note_re @ -rot regex_search
end

# Whether the line of output is part of the report: not a compiler's
# warning or note ("warning: ", "[warn]", "[note]", "[info] built") nor an
# assembler's.
[*, addr:ptr | len:int] -> [* | bool]
word kept?
    let a n in
        a n "warning: " starts_with?
        a n "[warn]" starts_with? or
        a n "[note]" starts_with? or
        a n "[info] built" starts_with? or
        a n assembler-note? or not
    end
end

# The report of running the program (its path from the root) with
# --leak-check, its build in the scratch directory's tI.
[*, rel:ptr, rel_len:int | i:int] -> [*, addr:ptr | len:int]
word leak-report
    let p pn i in
        "t" i int>s str_cat scratch-path
        let tmp tmpn in
            tmp tmpn mkdir_p drop
            l2s p pn cmd_arg "--leak-check" cmd_arg "--temp-dir" cmd_arg tmp tmpn cmd_arg
            300000 cmd_timeout run
            code -110 == if "timed out\n" ret end
            out py-text err py-text str_cat py-splitlines
            let sl in
                64 strbuf_new
                sl strlist_len for j in
                    j sl swap strlist_get
                    2dup kept? if
                        "0x[0-9a-f]+" "0x?" re-sub tmp tmpn "<tmp>" replace rel-root
                        strbuf_append 10 strbuf_append_char
                    else 2drop end
                end
                "exit " strbuf_append rc strbuf_append_int 10 strbuf_append_char
                strbuf_detach
            end
        end
    end
end

# Skips the test where programs cannot be traced (a leak check of
# tests/fib.sl says it cannot trace).
[*] -> [*]
word traceable
    "trace" scratch-path
    let tmp tmpn in
        l2s "tests/fib.sl" cmd_arg "--leak-check" cmd_arg "--temp-dir" cmd_arg tmp tmpn cmd_arg run
        err "cannot trace" contains? if
            "l2s" " is not built, or programs cannot be traced here" str_cat skip-test
        end
    end
end

# The programs are split among eight tests, which run at once.
@timeout 600000
test-each "reports as recorded" ( 0 ) ( 1 ) ( 2 ) ( 3 ) ( 4 ) ( 5 ) ( 6 ) ( 7 )
    traceable
    programs
    let shard sl in
        sl strlist_len 0 assert>
        sl strlist_len for i in
            i shard 8 shard? if
                sl i strlist_get
                let p pn in
                    p pn i leak-report
                    let t tn in
                        "test_c_leak_check" p pn t tn golden-each
                        # every case is reported as a leak
                        p pn "tools/l2tests/data/leak_check/" starts_with? if
                            t tn "exit 1\n" ends_with? not if
                                p pn ": not reported as a leak" str_cat "" assert-str=
                            end
                        end
                    end
                end
            end
        end
    end
end

test "the cases are there"
    "tools/l2tests/data/leak_check" ".sl" files-in strlist_len 0 assert>
end

# An int3 in a traced program: the tracer passes its SIGTRAP on (an exec's
# stop is the tracer's event, not a signal), so the program ends there and
# the compiler reports status 133; in a process the program forks too.
test "an int3 ends the traced program"
    traceable
    "trace-int3" scratch-path
    let tmp tmpn in
        l2s "tests/general/debug_int3_test.sl" cmd_arg "--leak-check" cmd_arg "--temp-dir" cmd_arg
        tmp tmpn cmd_arg run
        rc 133 assert=
        out "before" contains? assert-true
        out "not reached" contains? assert-false
        "int3_fork.sl"
        "import stdlib.sl\nimport debug.sl\nword main\n    0 57 syscall\n    dup 0 == if drop \"child\" puts int3 \"child not reached\" puts 0 1 60 syscall end\n    0 0 0 4 61 syscall drop \"parent\" puts 0\nend\n"
        write-scratch
        let p pn in
            l2s p pn cmd_arg "--leak-check" cmd_arg "--temp-dir" cmd_arg tmp tmpn cmd_arg run
            out "child\n" contains? assert-true
            out "child not reached" contains? assert-false
            out "parent" contains? assert-true
        end
    end
end
