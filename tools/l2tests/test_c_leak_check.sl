# The compiler under test (support.sl's compiler-path) runs --leak-check as
# recorded in tools/l2tests/data/goldens/test_c_leak_check.json: the mmap and fd
# leak reports (call sites included) and the exit status.
#
# The programs are the cases in tools/l2tests/data/leak_check (each must be
# reported as a leak: exit status 1) and a few tests that map memory and open
# files.  (That no test of the corpus leaks, and that each prints what it
# should under the checker, is the corpus's own run: l2test --leak-check.)
# Each is run from the root as `L2C X.sl --leak-check --temp-dir DIR`; of a
# test the checker's lines are taken, of a case the lines of stdout then
# stderr without the compiler's and the assembler's warnings and notes,
# addresses (0x...) written as 0x?, DIR as <tmp> and the root as <root>, then
# "exit STATUS".  Skipped where programs cannot be traced (no ptrace).
#
#   selfhost/l2s tools/l2tests/test_c_leak_check.sl -o build/l2tests/test_c_leak_check
#   build/l2tests/test_c_leak_check

import ./parity_support.sl

# The programs' paths from the root.
[*] -> [* | sl:List(str)]
word programs
    "tools/l2tests/data/leak_check" ".sl" files-in
    "tests/alloc.sl tests/async_tasks.sl tests/io_read_file.sl tests/io_write_file.sl tests/ct/ct_loop_body_blocks.sl tests/general/arena_test.sl tests/general/bufio_read_error.sl tests/general/io_getc_error.sl tests/general/net_loopback.sl tests/general/process_test.sl tests/general/pty_spawn.sl"
    split_ws strlist_extend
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
# --leak-check: every line kept?, or the checker's only; its build in the scratch directory's tI.
[*, rel:ptr, rel_len:int, i:int | all:bool] -> [*, addr:ptr | len:int]
word leak-report
    let p pn i all in
        "t" i int>s str_cat scratch-path
        let tmp tmpn in
            tmp tmpn mkdir_p ignore
            l2s p pn cmd_arg "--leak-check" cmd_arg "--temp-dir" cmd_arg tmp tmpn cmd_arg
            300000 cmd_timeout run
            code -110 == if "timed out\n" ret end
            out py-text err py-text str_cat py-splitlines
            let sl in
                64 strbuf_new
                sl strlist_len for j in
                    j sl swap strlist_get
                    2dup all if kept? else "[ctvm]" starts_with? end if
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

# The programs are split among four tests, which run at once.
@timeout 600000
test-each "reports as recorded" ( 0 ) ( 1 ) ( 2 ) ( 3 )
    traceable
    programs
    let shard sl in
        sl strlist_len for i in
            i shard 4 shard? if
                sl i strlist_get
                let p pn in
                    p pn "tools/" starts_with? let case in
                        p pn i case leak-report
                        let t tn in
                            "test_c_leak_check" p pn t tn golden-each
                            # every case is reported as a leak, and no other
                            case if t tn "exit 1\n" else t tn "exit 0\n" end ends_with? not if
                                p pn ": not reported as a leak, or a leak in a test" str_cat "" assert-str=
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

test "what a prepared word leaves is the program's own"
    "p.sl" "import stdlib.sl\nimport lang/gvars.sl\nimport lang/prepared.sl\nglobal tab\n[*] -> [*]\nword make-it 5000 alloc tab! end prepared\nword main 100 alloc ignore tab@ u8@ puti cr 0 end\n" write-scratch let p pn in
        l2s p pn cmd_arg "--leak-check" cmd_arg "--temp-dir" cmd_arg scratch cmd_arg run
        code 1 assert=
        err "leaked_regions=1 leaked_bytes=100 " assert-contains
        err "make-it" assert-not-contains
    end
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
