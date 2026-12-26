# Runaway compiles end in a diagnostic, in the compiler under test
# (support.sl's compiler-path): compile-time recursion (--ct-max-depth), a
# macro that expands into itself, a macro bomb (--max-expansions), and big
# inputs (a 5 MB string, a 300k-token line, deeply nested blocks, 2000
# inline words each copying the one before it) compile.
#
#   selfhost/l2s tools/l2tests/test_limits.sl -o build/l2tests/test_limits
#   build/l2tests/test_limits

import ./tools_support.sl
import fmt.sl

#repeat [*, sb, addr, len | n] -> [* | sb]
# Appends the string n times to the buffer.
word repeat
    let sb a an n in
        n for sb a an strbuf_append drop end
        sb
    end
end

#limit-source [*, name | name_len] -> [*, addr | len]
# The program of a case (a new string).
word limit-source
    let n nn in
        n nn "ctrec" streq if
            "import stdlib.sl\nword f f end immediate compile-only\nword main f 0 end\n" "" str_cat ret
        end
        n nn "selfmacro" streq if
            "import stdlib.sl\nmacro loop () loop ;\nword main loop 0 end\n" "" str_cat ret
        end
        4096 strbuf_new "import stdlib.sl\n" strbuf_append
        n nn "bomb" streq if
            # m0 expands to m1 m1, ..., m39 to m40 m40, and m40 to 1
            40 upto
                let i in
                    "macro m" strbuf_append i strbuf_append_int " () m" strbuf_append
                    i 1 + strbuf_append_int " m" strbuf_append i 1 + strbuf_append_int " ;\n" strbuf_append
                end
            end
            "macro m40 () 1 ;\nword main m0 0 end\n" strbuf_append strbuf_detach ret
        end
        n nn "bigstring" streq if
            "word main \"" strbuf_append "x" 5000000 repeat "\" drop drop 0 end\n" strbuf_append strbuf_detach ret
        end
        n nn "longline" streq if
            "word main" strbuf_append " 1 drop" 300000 repeat " 0 end\n" strbuf_append strbuf_detach ret
        end
        n nn "inlinechain" streq if
            # i0 to i1999, each inline word copying the one before it
            "inline word i0 1 + end\n" strbuf_append
            1999 upto
                let i in
                    "inline word i" strbuf_append i 1 + strbuf_append_int " i" strbuf_append
                    i strbuf_append_int " 1 + end\n" strbuf_append
                end
            end
            "word main 0 i1999 drop 0 end\n" strbuf_append strbuf_detach ret
        end
        # nested
        "word main " strbuf_append "1 if " 5000 repeat "end " 5000 repeat "0 end\n" strbuf_append strbuf_detach
    end
end

# ( case, the error it must end in, "" for none )
@timeout 600000
test-each "a runaway or big compile"
    ( "ctrec" "ct-recursion-limit" )
    ( "selfmacro" "ct-recursion-limit" )
    ( "bomb" "macro-expansion-limit" )
    ( "bigstring" "" )
    ( "longline" "" )
    ( "nested" "" )
    ( "inlinechain" "" )
    let n nn c cn in
        n nn ".sl" str_cat n nn limit-source write-scratch
        let p pn in
            l2s p pn cmd_arg "--no-cache --no-artifact" args
            n nn "bomb" streq if "--max-expansions 20000" args end
            run
        end
        cn if
            rc 1 assert=
            err "error[" c cn str_cat "]" str_cat assert-contains
        else
            # (the end of its stderr)
            code 0 == not if
                "the compile failed:\n" err let e en in e en 500 - 0 max + en 500 min end str_cat fail-test
            end
        end
    end
end

# (its own directory comes from the name it was started by then)
test "without /proc"
    "unshare" have? not if "needs unshare" skip-test end
    "unshare" cmd_new "-rm true" args run
    code 0 != if "no namespaces for this user" skip-test end
    "np.sl" "import stdlib.sl\nword main 7 puti 0 end\n" write-scratch
    let src srcn in
        "unshare" cmd_new "-rm sh -c" args "mount -t tmpfs none /proc; exec \"$@\"" cmd_arg "x" cmd_arg
        compiler-path cmd_arg src srcn cmd_arg "--no-cache -o" args "np" scratch-path cmd_arg run
        code 0 assert=
        "np" scratch-path cmd_new run
        out "7" assert-str=
    end
end

# (the memory it shares is a file of 32 GB to the kernel, which ends a process
# that goes over the limit, unless that signal is ignored)
test "with a limit for files (ulimit -f)"
    25 signal_default ignore
    "f.sl" "import stdlib.sl\nword main 7 puti 0 end\n" write-scratch 2drop
    compiler-path "ulimit -f 4096; '%s' f.sl --no-cache -o f && ./f" sprintf sh-ok out "7" assert-contains
    "c.sl" "import stdlib.sl\nextern long labs(long n)\nword five -5 labs ct-int end\nimmediate\nword main five 0 end\n" write-scratch 2drop
    compiler-path "ulimit -f 4096; '%s' c.sl --no-cache -o c" sprintf sh code 1 assert=
    report "l2s's memory cannot be shared" assert-contains
end
