# The test suite's programs (tests/**/*.sl) run through eval (the target's
# libl2, in eval_support.sl's eval host: eval_file, then main) print what
# the compiled programs print, as their .expected files say, apart from the
# known differences listed below with their reasons (those the Python tool
# tools/eval_parity.py listed, as KNOWN_DIFFERENCES).  A listed
# program that matches now fails the test too.
#
# A program that expects a compile error must make eval fail; one that
# reads stdin gets its .stdin (or its meta's "stdin"); one that expects a
# nonzero exit must exit with it.  Programs the eval host cannot run the
# same way are skipped: compile-only ones, native-only ones (async stacks),
# ones built for a C caller, ones that link a library other than libc,
# take arguments or compiler flags, and ones without a .expected.  A
# program's companion C file (NAME.c) is built as a shared library and
# preloaded.  The programs run from the repository's root, with the
# environment their meta gives, and 60 seconds each (their processes are
# killed as a group past it).  The programs are split into four tests by
# their index in path order.
#
#   selfhost/l2s tools/l2tests/test_eval_parity.sl -o build/l2tests/test_eval_parity
#   build/l2tests/test_eval_parity

import ./eval_support.sl
import lang/short_circuit.sl

const SHARDS 4

# The programs (paths without .sl) whose eval output differs from the
# compiled program's for a reason that is not a bug in the compiler:
#   tests/general/start_override: eval calls main; there is no _start to
#     override
#   tests/general/no_stdlib_ct_operator: eval'd compile-time code has '>'
#     without the stdlib
#   tests/general/no_stdlib_ct_pick: eval'd compile-time code has 'pick'
#     without the stdlib
#   tests/general/no_stdlib_error_order: eval's session has the stdlib, its
#     '+' and 'drop' runtime words
#   tests/general/testlib_junit: the report's program name is argv[0], the
#     source file under eval
# and:
#   tests/general/no_stdlib_stack_word: l2s's eval runs native code on the
#     caller's stack, in a session with the stdlib loaded: `nip` is there
#     without an import, and takes the caller's value below the one the
#     text pushed (libl2's VM stack underflows)
#   tests/general/stack_check_parsed_ops: effects that are wrong; eval does
#     not check them
[*] -> [* | sl:List(str)]
word known-differences
    strlist_new
    "tests/general/start_override" strlist_push
    "tests/general/no_stdlib_ct_operator" strlist_push
    "tests/general/no_stdlib_ct_pick" strlist_push
    "tests/general/no_stdlib_error_order" strlist_push
    "tests/general/testlib_junit" strlist_push
    "tests/general/no_stdlib_stack_word" strlist_push
    "tests/general/stack_check_parsed_ops" strlist_push
end

# The programs that end with an error no try catches: a failure by l2.h, so
# the eval host exits 1 where the compiled program exits 70.  Their output
# and message are the compiled program's (built and run to compare).
[*] -> [* | sl:List(str)]
word uncaught-errors
    strlist_new
    "tests/general/except_uncaught" strlist_push
end

# Whether the JSON value is true as Python takes it (0 for a missing one:
# a 0 node): not null, false, 0, "" or empty.
[* | node:ptr] -> [* | bool]
word truthy?
    dup 0 == if ret end
    dup json_type match
        [JSON_NULL] => drop 0
        [JSON_BOOL] => json_bool
        [JSON_INT] => json_int 0 !=
        [JSON_STRING] => json_str nip 0 !=
        [JSON_ARRAY] => json_len 0 !=
        [JSON_OBJECT] => json_len 0 !=
        [_] => drop 1
    end
end

# Whether the JSON array holds a string that is not one of ALLOWED
# (separated by spaces); 0 for a missing one.
[*, node:ptr, allowed:ptr | allowed_len:int] -> [* | bool]
word other-than?
    32 split_char
    let a ok in
        0
        a 0 != if
            a json_type JSON_ARRAY == if
                a json_len for j in
                    j a swap json_at
                    dup json_type JSON_STRING == if
                        json_str ok -rot strlist_contains? not if drop 1 end
                    else drop drop 1 end
                end
            end
        end
    end
end

# The path without its .sl.
[*, path:ptr | path_len:int] -> [*, addr:ptr | len:int]
word stem 3 - end

# The program's companion file with the extension (".expected", ...): its
# stem and EXT (a new string).
[*, path:ptr, path_len:int, ext:ptr | ext_len:int] -> [*, addr:ptr | len:int]
word companion 2swap stem 2swap str_cat end

# The program's NAME.meta.json, or an empty object.
[*, path:ptr | path_len:int] -> [* | node:ptr]
word meta-of
    ".meta.json" companion file_read if 2drop 0 else json_parse end
    dup 0 == if drop json_new_object end
end

# Why the eval host cannot run the program as test.py runs it, or "".
[*, path:ptr, path_len:int | meta:ptr] -> [*, addr:ptr | len:int]
word skip-reason
    let p pn m in
        m "compile_only" json_get truthy? if "compile-only" ret end
        m "native_only" json_get truthy? if "native only" ret end
        m "external_caller" json_get truthy? if "built for a C caller" ret end
        # (the host links libl2 and libc: a program that calls eval itself,
        # use_l2, or needs only libc runs as it is)
        m "libs" json_get "libc.so.6 c" other-than? if "links a library" ret end
        m "args" json_get truthy? if "takes arguments" ret end
        m "compile_args" json_get "--no-cache" other-than? if "compile flags" ret end
        m "expect_compile_error" json_get truthy? not
        p pn ".expected" companion exists? not and if "no .expected" ret end
        ""
    end
end

global __ep_found

# The string without its first n bytes (a new string).
[*, addr:ptr, len:int | n:int] -> [*, addr:ptr | len:int]
word /string-rest
    let a n k in a k + n k - str_copy end
end

# walk's callback: keeps a .sl file outside build directories (as a path
# from the root) that has a .expected or expects a compile error.
[*, path:ptr, path_len:int | type:any] -> [*]
word __ep_visit
    DT_REG != if 2drop ret end
    2dup ".sl" ends_with? not if 2drop ret end
    root nip 1 + /string-rest
    let r rn in
        "/" r rn str_cat "/build/" contains? if ret end
        r rn ".expected" companion root-path exists?
        r rn root-path meta-of "expect_compile_error" json_get truthy? or
        if __ep_found @ r rn strlist_push __ep_found! end
    end
end

# The programs eval is compared on, as paths from the root, in order.
[*] -> [* | sl:List(str)]
word parity-programs
    strlist_new __ep_found!
    "tests" root-path q( __ep_visit ) walk ignore
    __ep_found @ strlist_sort
end

# The program's stdin: its NAME.stdin, else its meta's "stdin", else "".
[*, path:ptr, path_len:int | meta:ptr] -> [*, addr:ptr | len:int]
word stdin-of
    let p pn m in
        p pn ".stdin" companion file_read 0 == if ret end 2drop
        m "stdin" json_get dup truthy? if json_str else drop "" end
    end
end

# The program's companion C file (NAME.c) built as a shared library in
# the scratch directory (test.py links it into the program), or "" when
# it has none.
[*, path:ptr | path_len:int] -> [*, addr:ptr | len:int]
word preload
    let p pn in
        p pn ".c" companion
        2dup exists? not if 2drop "" ret end
        "lib" p pn stem path_base str_cat ".so" str_cat scratch-path
        let c cn lib libn in
            "cc" cmd_new "-shared" cmd_arg "-fPIC" cmd_arg "-O2" cmd_arg c cn cmd_arg
            "-o" cmd_arg lib libn cmd_arg run
            code 0 != if "cannot build " c cn str_cat ":\n" str_cat err str_cat fail-test end
            lib libn
        end
    end
end

# The text without \r before a newline and without trailing newlines, as
# test.py compares.
[*, addr:ptr | len:int] -> [*, addr:ptr | len:int]
word normalize
    "\r\n" "\n" replace
    while dup 0 > and-if 2dup + 1 - u8@ 10 == end do 1 - end
end

# The last run's first stderr line with "[error]", or "".
[*] -> [*, addr:ptr | len:int]
word first-error
    err lines
    let sl in
        ""
        sl strlist_len for
            sl sl strlist_len r@ - strlist_get
            2dup "[error]" contains? 3 pick 0 == and if 2swap 2drop else 2drop end
        end
    end
end

# parity's, for one of uncaught-errors, after its eval: the compiled
# program's stdout and message, and a failed eval.
[*, rel:ptr | rel_len:int] -> [*, verdict:int, note:ptr | note_len:int]
word uncaught-parity
    rc out err
    let r rn ecode eo eon ee een in
        ecode 1 != if 2 "the eval of an uncaught error did not fail" ret end
        l2s r rn cmd_arg "-o" cmd_arg "uncaught" scratch-path cmd_arg "--no-cache" cmd_arg
        root cmd_cwd run
        code 0 != if 2 "the program did not build" ret end
        "uncaught" scratch-path cmd_new root cmd_cwd 60000 cmd_timeout run
        rc 70 != if 2 "the compiled program did not exit with 70" ret end
        out eo eon streq not if 2 "output differs" ret end
        err ee een streq not if 2 "message differs" ret end
        1 ""
    end
end

# Runs the program (a path from the root) through eval and compares:
# verdict 0 when it is skipped (the note says why), 1 when it gives what
# the compiled program does, 2 when it differs (the note says how).
[*, rel:ptr | rel_len:int] -> [*, verdict:int, note:ptr | note_len:int]
word parity
    let r rn in
        r rn root-path
        let p pn in
            p pn meta-of
            let m in
                p pn m skip-reason dup if 0 -rot ret end 2drop
                # (from the root, as test.py runs the compiled program: the
                # host's eval_file finds its imports next to it; under
                # timeout(1), which kills its process group past 60 s)
                "timeout" cmd_new "-k" cmd_arg "5" cmd_arg "60" cmd_arg
                eval-host cmd_arg r rn cmd_arg root cmd_cwd
                p pn m stdin-of cmd_stdin
                m "env" json_get
                dup 0 != if
                    dup json_type JSON_OBJECT == if
                        let cmd env in
                            env json_len for j in
                                j cmd env 2 pick json_key_at env 4 pick json_at json_str cmd_env
                                cmd! drop
                            end
                            cmd
                        end
                    else drop end
                else drop end
                eval-env
                p pn preload dup if "LD_PRELOAD" 2swap cmd_env else 2drop end
                90000 cmd_timeout run
                code 124 == code -110 == or if 2 "timed out" ret end
                m "expect_compile_error" json_get truthy? if
                    # its compile error must stop eval too
                    rc 0 != if 1 "" else 2 "eval did not fail" end ret
                end
                uncaught-errors r rn stem strlist_contains? if r rn uncaught-parity ret end
                m "expected_exit" json_get dup if json_int else drop 0 end rc ==
                out normalize p pn ".expected" companion file_read ignore normalize streq and
                if 1 "" ret end
                2 first-error dup 0 == if
                    2drop rc 0 == if "output differs" else "eval failed" end
                end
            end
        end
    end
end

# Compares the programs whose index is SHARD modulo SHARDS: none may
# differ unless it is a known difference, and no known difference may
# match.
[* | shard:int] -> [*]
word parity-shard
    eval-host 2drop
    known-differences parity-programs strlist_new strlist_new
    let shard known progs unexpected stale in
        progs strlist_len 100 assert>
        progs strlist_len for j in
            j dup SHARDS % shard == if
                progs swap strlist_get
                let r rn in
                    r rn parity
                    let verdict note notelen in
                        r rn stem
                        let name namen in
                            verdict 2 == known name namen strlist_contains? not and if
                                unexpected name namen ": " str_cat note notelen str_cat
                                strlist_push unexpected!
                            end
                            verdict 1 == known name namen strlist_contains? and if
                                stale name namen strlist_push stale!
                            end
                        end
                    end
                end
            else drop end
        end
        # (the programs that differ without being known)
        unexpected "\n" join "" assert-str=
        # (known differences that match now: remove them from the list)
        stale "\n" join "" assert-str=
    end
end

# (the eval host is built once, in the runner)
before-all eval-host-prebuild end

@timeout 900000
test-each "eval gives the compiled programs' output" ( 0 ) ( 1 ) ( 2 ) ( 3 )
    parity-shard
end
