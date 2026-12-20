# The lints (-W NAME, -W all, --lint), --explain, --error-limit and
# --diagnostics-format json/sarif, in the compiler under test (support.sl's
# l2c-path): each case is checked for what it must report, and its whole
# report (status, stdout, stderr, the checkout's path as <root>) is the one
# recorded in tools/goldens/test_lints.json.
#
#   build/l2c tools/l2tests/test_lints.sl -o build/l2tests/test_lints
#   build/l2tests/test_lints

import ./support.sl
import json.sl

#lint-in [*, dir, dir_len, args | args_len] -> [*]
# Runs l2c in DIR with the arguments (split at spaces): code, out and err
# are its results.
word lint-in
    with d dn a an in
        d @ dn @ l2c-in a @ an @ args run
    end
end

#lint [*, args | args_len] -> [*]
# lint-in in the root.
word lint root 2swap lint-in end

#recorded [*, key | key_len] -> [*]
# The last run's report is the one recorded under KEY.
word recorded "test_lints" 2swap golden-report end

#case [*, addr | len] -> [*, addr | len]
# A file of tools/diagnostic_cases, as an absolute path.
word case "tools/diagnostic_cases/" 2swap str_cat root-path end

#codes [*, addr | len] -> [* | sl]
# The codes of the JSON diagnostics in the text (its lines starting with
# a brace), in order.
word codes
    lines
    with sl in
        strlist_new
        sl @ strlist_len for
            sl @ sl @ strlist_len r@ - strlist_get
            over c@ 123 == if
                json_parse "code" json_get json_str strlist_push
            else 2drop end
        end
    end
end

#count-of [*, sl, addr | len] -> [* | n]
# How many times the string is in the list.
word count-of
    with sl a n in
        0
        sl @ strlist_len for
            sl @ sl @ strlist_len r@ - strlist_get a @ n @ streq if 1 + end
        end
    end
end

#records [*, addr | len] -> [* | rows]
# The JSON diagnostics in the text, parsed (a dyn_arr of nodes).
word records
    lines
    with sl in
        16 da_new
        sl @ strlist_len for
            sl @ sl @ strlist_len r@ - strlist_get
            over c@ 123 == if json_parse da_push else 2drop end
        end
    end
end

#messages [* | rows] -> [* | sl]
# The records' messages.
word messages
    with rs in
        strlist_new
        rs @ da_len for
            rs @ rs @ da_len r@ - da_get "message" json_get json_str strlist_push
        end
    end
end

test "the lints are off by default"
    "lints.sl" case " --no-artifact --no-cache" str_cat lint
    "off by default" recorded
    err "warning[warning-" assert-not-contains
end

test "each lint reports"
    "lints.sl" case " --no-artifact --no-cache --lint --diagnostics-format json" str_cat lint
    "--lint json" recorded
    err codes
    with sl in
        sl @ "warning-self-recursion" count-of 1 assert=
        sl @ "warning-unreachable" count-of 3 assert=
        sl @ "warning-idiom" count-of 5 assert=
        sl @ "warning-typed-effects" count-of 1 assert=
        sl @ "warning-exit-code" count-of 2 assert=
        sl @ "warning-main-effect" count-of 1 assert=
        sl @ "warning-unused" count-of 1 assert=
    end
end

#noreturn-prog [*] -> [*, addr | len]
# A program with a word of its own marked noreturn, which one branch of
# pick-one ends with.
word noreturn-prog
    "import stdlib.sl

#fatal [*, addr | len] -> [*]
word fatal eputs 2 exit end
noreturn

#pick-one [* | x] -> [* | y]
word pick-one
    dup 0 < if drop \"negative\" fatal 7 end
    1 +
end

word main 5 pick-one puti cr 0 end
"
end

# A word marked noreturn ends its path for the stack effect check, the
# return stack check and the unreachable lint, as exit does; noreturn
# needs a definition before it.
test "a word of the program's marked noreturn"
    "nr.sl" noreturn-prog write-scratch 2drop
    "nr.sl" scratch-path " --no-artifact --no-cache -W unreachable --check-rstack" str_cat lint
    code 0 assert=
    err "stack effect" assert-not-contains
    err "unreachable code after 'fatal'" assert-contains
    "nr2.sl" "noreturn\nword main 0 end\n" write-scratch 2drop
    "nr2.sl" scratch-path " --no-artifact --no-cache" str_cat lint
    code 1 assert=
    err "'noreturn' must follow a definition" assert-contains
end

test "one lint"
    "lints.sl" case " --no-artifact --no-cache -W idiom --diagnostics-format json" str_cat lint
    "-W idiom" recorded
    err codes
    with sl in
        sl @ "warning-idiom" count-of 0 assert>
        sl @ strlist_len for
            sl @ sl @ strlist_len r@ - strlist_get
            dup if "warning-idiom" assert-str= else 2drop end
        end
    end
end

test "--Werror"
    "lints.sl" case " --no-artifact --no-cache -W unused --Werror" str_cat lint
    "--Werror" recorded
    code 1 assert=
    err "error[warning-unused]: 'never' is never used" assert-contains
end

test "lints across files"
    "tools/lint_cases" root-path "main.sl --no-artifact --no-cache --lint --diagnostics-format json" lint-in
    "multi-file" recorded
    err records messages
    with sl in
        sl @ "'helper_unused' is never used" count-of 0 assert>
        sl @ "'other_word' is never used" count-of 0 assert>
        sl @ "'helper_used' is never used" count-of 0 assert=
        sl @ "nothing that the import of 'other.sl' defines is used in this file" count-of 0 assert>
        sl @ "'puts' takes cstr on top, but a string literal leaves str" count-of 0 assert>
        0
        sl @ strlist_len for
            sl @ sl @ strlist_len r@ - strlist_get "import of" contains? if 1 + end
        end
        1 assert=
    end
end

test "a text report"
    "lints.sl" case " --no-artifact --no-cache --lint --diagnostics-format text" str_cat lint
    "--lint text" recorded
end

test "a SARIF log"
    "lints.sl" case " --no-artifact --no-cache --lint --diagnostics-format sarif" str_cat lint
    "--lint sarif" recorded
    err lines dup strlist_len 1 - strlist_get json_parse
    with log in
        log @ "version" json_get json_str "2.1.0" assert-str=
        log @ "runs" json_get 0 json_at "results" json_get
        with rs in
            0 0
            rs @ json_len for
                rs @ rs @ json_len r@ - json_at
                dup "ruleId" json_get json_str "warning-idiom" streq if rot 1 + -rot end
                "fixes" json_get if 1 + end
            end
            0 assert> 0 assert>
        end
    end
end

test "did you mean, and a fix"
    "did_you_mean.sl" case " --no-artifact --no-cache --diagnostics-format json" str_cat lint
    "did you mean" recorded
    err records 0 da_get
    dup "helps" json_get 0 json_at json_str "did you mean 'putc'?" assert-str=
    "fixes" json_get 128 strbuf_new swap json_emit strbuf_str
    "[{\"line\":3,\"column\":13,\"length\":4,\"replacement\":\"putc\"}]" assert-str=
end

#explain-codes [*] -> [* | sl]
# Every code --explain knows: the codes of main.c's table (between its
# DIAGNOSTIC EXPLAIN markers).
word explain-codes
    "main.c" root-path file_read not if 2drop strlist_new ret end
    with src srcn in
        src @ srcn @ "BEGIN DIAGNOSTIC EXPLAIN" index_of
        src @ srcn @ "END DIAGNOSTIC EXPLAIN" index_of
        with from to in
            src @ from @ + to @ from @ - lines
            with sl in
                strlist_new
                sl @ strlist_len for
                    sl @ sl @ strlist_len r@ - strlist_get
                    with a n in
                        a @ n @ "    {\"" starts_with? a @ n @ "\"," ends_with? and if
                            a @ 6 + n @ 8 - strlist_push
                        end
                    end
                end
            end
        end
    end
end

# The codes are split among four tests, which run at once.
test-each "--explain" ( 0 ) ( 1 ) ( 2 ) ( 3 )
    explain-codes
    with shard sl in
        sl @ strlist_len 100 assert>
        sl @ strlist_len for
            sl @ strlist_len r@ -
            dup 4 % shard @ == if
                sl @ swap strlist_get
                with c cn in
                    "--explain " c @ cn @ str_cat lint
                    code 0 assert=
                    out c @ cn @ "\n" str_cat starts_with? assert-true
                end
            else drop end
        end
    end
end

test "--explain with a code it does not know"
    "--explain warnig-unused" lint
    "--explain typo" recorded
    code 2 assert=
    err "did you mean 'warning-unused'?" assert-contains
end

# (the case is written next to tools/lint_cases' as the recorded reports
# name it, and both limits are checked in one test)
test "--error-limit"
    "tools/lint_cases/errors.sl" root-path
    2dup "word a 1 if end\nword b 1 if end\nword c 1 if end\nword d 1 if end\nword main 0 end\n" file_write drop
    with p pn in
        p @ pn @ " --no-artifact --no-cache --error-limit 1" str_cat lint
        p @ pn @ unlink drop
        "--error-limit 1" recorded
        err "error[parser-nested-definition]" count_of 1 assert=
    end
    "tools/lint_cases/errors.sl" root-path
    2dup "word a 1 if end\nword b 1 if end\nword c 1 if end\nword d 1 if end\nword main 0 end\n" file_write drop
    with p pn in
        p @ pn @ " --no-artifact --no-cache --error-limit 2" str_cat lint
        p @ pn @ unlink drop
        "--error-limit 2" recorded
        err "error[parser-nested-definition]" count_of 2 assert=
    end
end

test "columns and lengths count characters"
    # (é and ñ: two bytes each; the places as the Python compiler gave them)
    "chars.sl" "import stdlib.sl\nword main\n    \"é\" drop putti cr\n    0\nend\n" write-scratch
    with pa pn in
        scratch "--check --diagnostics-format json " pa @ pn @ str_cat lint-in
        err
        2dup "\"line\":3,\"column\":14,\"length\":1," assert-contains
        "\"fixes\":[{\"line\":3,\"column\":14,\"length\":5,\"replacement\":\"puti\"}]" assert-contains
        scratch "--check " pa @ pn @ str_cat lint-in
        err "chars.sl:3:14\n" assert-contains
    end
    "idiom.sl" "import stdlib.sl\nword main\n    \"ñ\" drop 1 2 swap swap drop drop 0\nend\n" write-scratch
    with pa pn in
        scratch "--check --lint --diagnostics-format json " pa @ pn @ str_cat lint-in
        out err str_cat "\"line\":3,\"column\":18,\"length\":4,\"notes\":[],\"helps\":[],\"fixes\":[{\"line\":3,\"column\":18,\"length\":9,\"replacement\":\"\"}]" assert-contains
    end
end
