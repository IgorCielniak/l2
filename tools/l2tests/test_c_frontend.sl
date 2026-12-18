# Custom frontends (`frontend "IMPL" [ENTRY]` headers): the scenarios of
# tools/test_ct_frontend.py (the same toy frontend, calc.sl) run through
# libl2's eval_file in the eval host (eval_support.sl, linked with the
# target's shared library), then the same frontend read by the compiler
# under test (l2c or l2s) building programs, and the expansion frame its
# tokens carry.  Each test writes its files in its scratch directory.
#
#   build/l2c tools/l2tests/test_c_frontend.sl -o build/l2tests/test_c_frontend
#   build/l2tests/test_c_frontend

import ./eval_support.sl

#calc [*] -> [*, addr | len]
# The toy frontend (tools/test_ct_frontend.py's CALC): plus is +, say is
# puti cr; the bad-* entries misbehave on purpose.
word calc
    "import stdlib.sl

# calc-strip-header [* | tokens] -> [* | tokens]
word calc-strip-header
  dup list-length 0 == if exit end
  dup 0 list-get token-lexeme \"frontend\" string-equal? 0 == if exit end
  dup list-length 2 > if
    dup 2 list-get token-line over 0 list-get token-line == if 3 else 2 end
  else 2 end
  over list-length list-slice
end
compile-only

# calc-emit [*, out | token] -> [* | out]
word calc-emit
  dup token-lexeme \"plus\" string-equal? if \"+\" token-with-lexeme list-append exit end
  dup token-lexeme \"say\" string-equal? if
    dup \"puti\" token-with-lexeme rot swap list-append
    swap \"cr\" token-with-lexeme list-append exit
  end
  list-append
end
compile-only

# frontend-parse [*, text | path] -> [* | tokens]
word frontend-parse
  ct-tokenizer-run calc-strip-header
  list-new swap
  dup list-length for
    dup i list-get rot swap calc-emit swap
  end
  drop
end
compile-only

word calc-parse frontend-parse end
compile-only

word bad-two drop drop 1 2 end
compile-only
word bad-item drop drop list-new \"x\" list-append end
compile-only
word bad-fail drop drop \"boom\" ct-parser-error end
compile-only
word bad-runtime drop drop list-new end
runtime-only
"
end

#put [*, name, name_len, text | text_len] -> [*]
# Writes the file NAME in the scratch directory.
word put write-scratch 2drop end

#with-calc [*] -> [*]
# Writes calc.sl in the scratch directory.
word with-calc "calc.sl" calc put end

#run-eval [*, name | name_len] -> [*]
# Runs the file NAME of the scratch directory in the eval host, from the
# scratch directory.
word run-eval
    scratch-path eval-host cmd_new -rot cmd_arg scratch cmd_cwd eval-env 120000 cmd_timeout run
end

#assert-output [*, name, name_len, expected | expected_len] -> [*]
# NAME runs through eval, exits with 0 and prints EXPECTED.
word assert-output
    2swap run-eval
    code 0 assert=
    code 0 != if err fail-test end
    out 2swap assert-str=
end

#assert-error [*, name, name_len, code | code_len] -> [*]
# NAME fails through eval with the diagnostic code (in brackets on
# stderr).
word assert-error
    2swap run-eval
    code 0 assert!=
    "[" 2swap str_cat "]" str_cat err 2swap assert-contains
end

# (the eval host is built once, in the runner)
before-all eval-host-prebuild end

test "the root file has a frontend"
    with-calc
    "prog.sl" "frontend \"calc.sl\"\nword main 2 3 plus say 0 end\n" put
    "prog.sl" "5\n" assert-output
end

test "an explicit entry and a trailing comment"
    with-calc
    "prog.sl" "frontend \"calc.sl\" calc-parse   # selected entry\nword main 4 4 plus say 0 end\n" put
    "prog.sl" "8\n" assert-output
end

test "the header in an imported file"
    with-calc
    "part.sl" "frontend \"calc.sl\"\nword five 2 3 plus end\n" put
    "main.sl" "import stdlib.sl\nimport part.sl\nword main five puti cr 0 end\n" put
    "main.sl" "5\n" assert-output
end

test "an import without a header inherits the frontend"
    with-calc
    "sub.sl" "word seven 3 4 plus end\n" put
    "prog.sl" "frontend \"calc.sl\"\nimport \"sub.sl\"\nword main seven say 0 end\n" put
    "prog.sl" "7\n" assert-output
end

test "the implementation is loaded once"
    with-calc
    "a.sl" "frontend \"calc.sl\"\nword a 1 1 plus end\n" put
    "b.sl" "frontend \"calc.sl\"\nword b 2 2 plus end\n" put
    "main.sl" "import stdlib.sl\nimport a.sl\nimport b.sl\nword main a b + puti cr 0 end\n" put
    "main.sl" "6\n" assert-output
end

test "the frontend's output skips reader rewrites"
    with-calc
    "rules.sl" "import stdlib.sl
word add-rule
  list-new \"seven\" list-append list-new \"7\" list-append ct-rewrite-add-reader drop
end
compile-time add-rule
" put
    "calc_rw.sl" "import rules.sl\nimport calc.sl\n" put
    "prog.sl" "frontend \"calc_rw.sl\"\nword main seven say 0 end\n" put
    "prog.sl" run-eval
    code 0 assert!=
    err "seven" assert-contains
end

test "a word named frontends is not a header"
    with-calc
    "lib.sl" "word frontends 1 end\n" put
    "main.sl" "import stdlib.sl\nimport lib.sl\nword main frontends puti cr 0 end\n" put
    "main.sl" "1\n" assert-output
end

test-each "a bad header is an error"
        ( "frontend calc.sl" "frontend-header-invalid" )
        ( "frontend \"calc.sl\" a b" "frontend-header-invalid" )
        ( "frontend" "frontend-header-invalid" )
        ( "frontend \"\"" "frontend-header-invalid" )
        ( "frontend \"calc.sl\" 9x" "frontend-header-invalid" )
        ( "frontend \"calc.sl\" (" "frontend-header-invalid" )
        ( "frontend \"unterminated" "frontend-header-invalid" )
        ( "frontend \"nope.sl\"" "frontend-implementation-unavailable" )
        ( "frontend \"calc.sl\" no-such-entry" "frontend-entry-unavailable" )
        ( "frontend \"calc.sl\" bad-runtime" "frontend-entry-unavailable" )
        ( "frontend \"calc.sl\" bad-two" "frontend-invalid-result" )
        ( "frontend \"calc.sl\" bad-item" "frontend-invalid-result" )
    with h hn c cn in
        with-calc
        "prog.sl" h @ hn @ "\nword main 0 end\n" str_cat put
        "prog.sl" c @ cn @ assert-error
    end
end

test "a failing entry and an import with a frontend are errors"
    with-calc
    "prog.sl" "frontend \"calc.sl\" bad-fail\nword main 0 end\n" put
    "prog.sl" "frontend-entry-failed" assert-error
    err "boom" assert-contains
    "sub.sl" "word x 1 end\n" put
    "prog.sl" "frontend \"calc.sl\"\nimport sub.sl\nword main 0 end\n" put
    "prog.sl" "import-malformed" assert-error
end

# ---------------------------------------------------------------------------
#  The same frontend read by the compiler program (l2c or l2s)
# ---------------------------------------------------------------------------

#build-run [*, name | name_len] -> [*, build_out | build_out_len]
# Builds NAME (of the scratch directory, from there) into prog with the
# compiler under test, then runs prog: out gives what it printed; the
# build's stdout and stderr are left.
word build-run
    with n nn in
        scratch l2c-in n @ nn @ cmd_arg "-o" cmd_arg "prog" cmd_arg "--no-cache" cmd_arg
        300000 cmd_timeout run
        code 0 assert=
        code 0 != if out+err fail-test end
        out+err
        "prog" scratch-path cmd_new 30000 cmd_timeout run
    end
end

test "programs built with a frontend"
    with-calc
    "prog.sl" "frontend \"calc.sl\"\nword main 2 3 plus say 0 end\n" put
    "prog.sl" build-run 2drop out "5\n" assert-str=
    "part.sl" "frontend \"calc.sl\"\nword five 2 3 plus end\n" put
    "main.sl" "import stdlib.sl\nimport part.sl\nword main five puti cr 0 end\n" put
    "main.sl" build-run 2drop out "5\n" assert-str=
    "sub.sl" "word seven 3 4 plus end\n" put
    "prog.sl" "frontend \"calc.sl\"\nimport \"sub.sl\"\nword main seven say 0 end\n" put
    "prog.sl" build-run 2drop out "7\n" assert-str=
end

test "the frontend's frame"
    with-calc
    "prog.sl" "frontend \"calc.sl\"
import \"stdlib.sl\"
word peek-chain 0 ct-parser-peek token-expansion-chain repr ct-diagnostic-note end
immediate compile-only
word main peek-chain 1 2 plus say 0 end
" put
    "prog.sl" build-run
    "[{\"call-site\":{\"end\":18,\"end_column\":19,\"end_line\":1,\"path\":\"prog.sl\",\"start\":0,\"start_column\":1,\"start_line\":1},\"definition-origin\":null,\"expansion-frame\":1,\"kind\":\"frontend\",\"name\":\"frontend-parse\"}]"
    assert-contains
    out "3\n" assert-str=
end

