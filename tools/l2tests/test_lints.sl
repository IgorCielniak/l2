# The lints (-W NAME, -W all, --lint), --explain, --error-limit and
# --diagnostics-format json/sarif, in the compiler under test (support.sl's
# compiler-path): each case is checked for what it must report, and its whole
# report (status, stdout, stderr, the checkout's path as <root>) is the one
# recorded in tools/l2tests/data/goldens/test_lints.json.
#
#   selfhost/l2s tools/l2tests/test_lints.sl -o build/l2tests/test_lints
#   build/l2tests/test_lints

import ./support.sl
import json.sl
import lang/short_circuit.sl

# Runs the compiler under test in DIR with the arguments (split at
# spaces): code, out and err are its results.
[*, dir:ptr, dir_len:int, args:ptr | args_len:int] -> [*]
word lint-in
    let d dn a an in
        d dn l2s-in a an args run
    end
end

# lint-in in the root.
[*, args:ptr | args_len:int] -> [*]
word lint root 2swap lint-in end

# The last run's report is the one recorded under KEY.
[*, key:ptr | key_len:int] -> [*]
word recorded "test_lints" 2swap golden-report end

# A file of tools/l2tests/data/diagnostics, as an absolute path.
[*, addr:ptr | len:int] -> [*, addr:ptr | len:int]
word case "tools/l2tests/data/diagnostics/" 2swap str_cat root-path end

# The codes of the JSON diagnostics in the text (its lines starting with
# a brace), in order.
[*, addr:ptr | len:int] -> [* | sl:List(str)]
word codes
    lines
    let sl in
        strlist_new
        sl strlist_len for
            sl sl strlist_len r@ - strlist_get
            over u8@ 123 == if
                json_parse "code" json_get json_str strlist_push
            else 2drop end
        end
    end
end

# How many times the string is in the list.
[*, sl:List(str), addr:ptr | len:int] -> [* | n:int]
word count-of
    let sl a n in
        0
        sl strlist_len for
            sl sl strlist_len r@ - strlist_get a n streq if 1 + end
        end
    end
end

# The JSON diagnostics in the text, parsed (a dyn_arr of nodes).
[*, addr:ptr | len:int] -> [* | rows:ptr]
word records
    lines
    let sl in
        16 da_new
        sl strlist_len for
            sl sl strlist_len r@ - strlist_get
            over u8@ 123 == if json_parse da_push else 2drop end
        end
    end
end

# The records' messages.
[* | rows:ptr] -> [* | sl:List(str)]
word messages
    let rs in
        strlist_new
        rs da_len for
            rs rs da_len r@ - da_get "message" json_get json_str strlist_push
        end
    end
end

test "the lints are off by default"
    "lints.sl" case " --no-artifact --no-cache" str_cat lint
    "off by default" recorded
    # (what has the right types and yet cannot be meant is told always: -W suspicious)
    err "warning[" count_of 1 assert=
    err "warning[warning-suspicious]: this is never reached: `ret`" assert-contains
end

test "each lint reports"
    "lints.sl" case " --no-artifact --no-cache --lint --diagnostics-format json" str_cat lint
    "--lint json" recorded
    err codes
    let sl in
        sl "warning-self-recursion" count-of 1 assert=
        sl "warning-unreachable" count-of 3 assert=
        # (not told twice)
        sl "warning-suspicious" count-of 0 assert=
        sl "warning-idiom" count-of 5 assert=
        sl "warning-exit-code" count-of 2 assert=
        sl "warning-main-effect" count-of 1 assert=
        sl "warning-unused" count-of 1 assert=
    end
end

# A program with a word of its own marked noreturn, which one branch of
# pick-one ends with.
[*] -> [*, addr:ptr | len:int]
word noreturn-prog
    "import stdlib.sl

[*, addr:ptr | len:int] -> [*]
word fatal eputs 2 exit end
noreturn

[* | any] -> [* | y:any]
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
    let sl in
        sl "warning-idiom" count-of 0 assert>
        sl strlist_len for
            sl sl strlist_len r@ - strlist_get
            # (-W suspicious is on without being asked for)
            dup 0 == or-if 2dup "warning-suspicious" streq end if 2drop else "warning-idiom" assert-str= end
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
    "tools/l2tests/data/lints" root-path "main.sl --no-artifact --no-cache --lint --diagnostics-format json" lint-in
    "multi-file" recorded
    err records messages
    let sl in
        sl "'helper_unused' is never used" count-of 0 assert>
        sl "'other_word' is never used" count-of 0 assert>
        sl "'helper_used' is never used" count-of 0 assert=
        sl "nothing that the import of 'other.sl' defines is used in this file" count-of 0 assert>
        0
        sl strlist_len for
            sl sl strlist_len r@ - strlist_get "import of" contains? if 1 + end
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
    let log in
        log "version" json_get json_str "2.1.0" assert-str=
        log "runs" json_get 0 json_at "results" json_get
        let rs in
            0 0
            rs json_len for
                rs rs json_len r@ - json_at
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

# Every code --explain knows: the codes of selfhost/l2s_docs.sl's table (its
# dg-explain literal, between its DIAGNOSTIC EXPLAIN markers: a line
# "~~~ CODE" before each code's text, so "~~~ " after the literal's quote
# or a \n escape, the code up to the next \n).
[*] -> [* | sl:List(str)]
word explain-codes
    "selfhost/l2s_docs.sl" root-path file_read if 2drop strlist_new ret end
    let src srcn in
        src srcn "BEGIN DIAGNOSTIC EXPLAIN" index_of
        src srcn "END DIAGNOSTIC EXPLAIN" index_of
        let from to in
            from 0 < to from < or if strlist_new ret end
            src from + to from -
            let t tn in
                t tn "word dg-explain" index_of
                strlist_new
                let at sl in
                    at 0 < if sl ret end
                    begin
                        t tn "~~~ " at index_of_from
                        dup 0 < if drop sl ret end
                        let i in
                            i 4 + at!
                            i 1 >= and-if t i + 1 - u8@ '"' == end
                            i 2 >= and-if t i + 2 - 2 "\\n" streq end or if
                                t tn "\\n" i index_of_from
                                dup i 4 + > if
                                    sl t i + 4 + 2 pick i - 4 - strlist_push sl!
                                    at!
                                else drop end
                            end
                        end
                    again
                end
            end
        end
    end
end

# The codes are split among four tests, which run at once.
test-each "--explain" ( 0 ) ( 1 ) ( 2 ) ( 3 )
    explain-codes
    let shard sl in
        sl strlist_len 100 assert>
        sl strlist_len for
            sl strlist_len r@ -
            dup 4 % shard == if
                sl swap strlist_get
                let c cn in
                    "--explain " c cn str_cat lint
                    code 0 assert=
                    out c cn "\n" str_cat starts_with? assert-true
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

# (the case is written next to tools/l2tests/data/lints' as the recorded reports
# name it, and both limits are checked in one test)
test "--error-limit"
    "tools/l2tests/data/lints/errors.sl" root-path
    2dup "word a 1 if end\nword b 1 if end\nword c 1 if end\nword d 1 if end\nword main 0 end\n" file_write ignore
    let p pn in
        p pn " --no-artifact --no-cache --error-limit 1" str_cat lint
        p pn unlink ignore
        "--error-limit 1" recorded
        err "error[parser-nested-definition]" count_of 1 assert=
    end
    "tools/l2tests/data/lints/errors.sl" root-path
    2dup "word a 1 if end\nword b 1 if end\nword c 1 if end\nword d 1 if end\nword main 0 end\n" file_write ignore
    let p pn in
        p pn " --no-artifact --no-cache --error-limit 2" str_cat lint
        p pn unlink ignore
        "--error-limit 2" recorded
        err "error[parser-nested-definition]" count_of 2 assert=
    end
end

test "columns and lengths count characters"
    # (é and ñ: two bytes each)
    "chars.sl" "import stdlib.sl\nword main\n    \"é\" drop putti cr\n    0\nend\n" write-scratch
    let pa pn in
        scratch "--check --diagnostics-format json " pa pn str_cat lint-in
        err
        2dup "\"line\":3,\"column\":14,\"length\":5," assert-contains
        "\"fixes\":[{\"line\":3,\"column\":14,\"length\":5,\"replacement\":\"puti\",\"certain\":true}]" assert-contains
        scratch "--check " pa pn str_cat lint-in
        err "chars.sl:3:14\n" assert-contains
    end
    "idiom.sl" "import stdlib.sl\nword main\n    \"ñ\" drop 1 2 swap swap drop drop 0\nend\n" write-scratch
    let pa pn in
        scratch "--check --lint --diagnostics-format json " pa pn str_cat lint-in
        out err str_cat "\"line\":3,\"column\":18,\"length\":4,\"notes\":[],\"helps\":[],\"fixes\":[{\"line\":3,\"column\":18,\"length\":9,\"replacement\":\"\",\"certain\":true}]" assert-contains
    end
end

# Writes the text to NAME in the scratch directory and runs the compiler
# there on it with the arguments (then --no-artifact --no-cache).
[*, name:ptr, name_len:int, text:ptr, text_len:int, args:ptr | args_len:int] -> [*]
word check-scratch
    let a an in
        write-scratch
        let p pn in
            scratch a an " --no-artifact --no-cache " str_cat p pn str_cat lint-in
        end
    end
end

# -W unused leaves out immediate and compile-only words, as their callers
# run at compile time; a word compile-only only by what it calls is a
# runtime word, and reported.
test "-W unused and compile-time words"
    "un.sl" "import stdlib.sl\nword helper 1 drop end\ncompile-only\nword imm 1 drop end\nimmediate\nword uses helper end\nword main 0 end\n"
    "--check -W unused" check-scratch
    code 0 assert=
    err "'uses' is never used" assert-contains
    err "'helper' is never used" assert-not-contains
    err "'imm' is never used" assert-not-contains
end

# The words a struct gives its fields are one thing to use: the lint names a
# struct nothing uses, once.
test "-W unused and a struct's words"
    "st.sl" "import stdlib.sl
struct P
    field x
    field y 4
end
cstruct Q cfield a i64 cfield b i32 end
cunion U cfield a i64 cfield b i32 end
struct Idle
    field a
    field b
end
word main P.size alloc dup 5 P.x! P.x@ puti Q.b.offset puti &U.size drop 0 end
" "-W unused" check-scratch
    code 0 assert=
    err "struct 'Idle' is never used" assert-contains
    err "1 warning(s) emitted" assert-contains
end

# Words nobody wrote are nobody's to delete: what an enum, a variant or a
# macro makes and names is left out, and so are the tests of a build without -p test.
test "-W unused, generated words and tests"
    "gen.sl" "import stdlib.sl
import lang/enum.sl
import test.sl
enum Colour red green end
variant Shape case dot case circle r:int end
macro pair (a) `word one 1 $a end word two 2 end` emit ;
pair 5
word adds 2 2 + 4 assert= end test
word idle 3 end
word main Colour.red as int puti cr one 2drop 0 end
" "-W unused" check-scratch
    code 0 assert=
    err "'idle' is never used" assert-contains
    err "1 warning(s) emitted" assert-contains
end

# What a block's `end` compiles (a let's locals, a defer's body, an
# arena-scope's or a try's frame) is not code after the call that ends the
# path; a word written after the block is.
test "-W unreachable and the ends of blocks"
    "ends.sl" "import stdlib.sl
import except.sl
import arena.sl
word f let a b in \"x\" throw_msg end end noreturn
word f1 let a b in \"x\" throw_msg end end noreturn
word f2 defer 1 drop end \"x\" throw_msg end noreturn
word f3 arena-scope \"x\" throw_msg end end noreturn
word f4 let a in let b in 1 exit end end end
word f5 try \"x\" throw_msg catch drop end end
word f6 try \"x\" throw_msg finally 1 drop end end
word f7 let a in if a drop \"x\" throw_msg else \"y\" throw_msg end end end noreturn
word main argc 1 == if 1 2 f else argc 2 == if 1 2 f1 else argc 3 == if f2 else argc 4 == if f3 else
    1 2 f4 f5 f6 0 1 f7 end end end end 0 end
" "-W unreachable" check-scratch
    code 0 assert=
    err "" assert-str=
    "after.sl" "import stdlib.sl
word f let a in 1 exit end 5 puti end
word g let a in defer 1 drop end 1 exit end 2 puti end
word main argc if 1 f end 1 g 0 end
" "-W unreachable" check-scratch
    code 0 assert=
    err "after.sl:2:28\n" assert-contains
    err "after.sl:3:45\n" assert-contains
    err "2 warning(s) emitted" assert-contains
end

# A compile-only word's body: &NAME is the word's address (a use of it),
# and a list's [ and ] are no words.
test "&NAME and a list in a compile-only body"
    "amp.sl" "import stdlib.sl\nword twice 2 * end\nword g &twice drop [ 1 2 ] drop end\ncompile-only\nword main 0 end\n"
    "--check --check-references -W unused" check-scratch
    code 0 assert=
    err "reference-unknown" assert-not-contains
    err "'twice' is never used" assert-not-contains
end

# The words of a quotation's text are uses of the imports that define them.
test "a name used only in a quotation"
    "qlib.sl" "word qword 1 end\n" write-scratch 2drop
    "q.sl" "import stdlib.sl\nimport ./qlib.sl\nword mk `1 qword drop` emit end\nimmediate compile-only\nword main mk 0 end\n"
    "--check -W unused-import -W unused" check-scratch
    code 0 assert=
    err "warning[" assert-not-contains
end

# A definition a macro emitted is linted where its text came from (the
# macro's quotation), as the uses of a macro's arguments are.
test "lints in a macro's text"
    "em.sl" "import stdlib.sl\nmacro defw (name) `word $name 1 if 2 else 3 end end` emit ;\ndefw made\nword main 0 end\n"
    "--check -W idiom -W unused" check-scratch
    err "em.sl:2:31\n" assert-contains
    err "'made' is never used\n  --> " assert-contains
    err "em.sl:2:20\n" assert-contains
    "mc.sl" "import stdlib.sl\nmacro wn (cond expr) `$cond if 0 else $expr end` emit ;\nword main\n    wn 0 55 drop\n    0\nend\n"
    "--check -W idiom" check-scratch
    err "the condition is always false" assert-contains
    err "mc.sl:4:8\n" assert-contains
end

# (ü: two bytes, one character)
test "a bad escape's length counts characters"
    "esc.sl" "import stdlib.sl\nword main \"\\q ü\" drop 0 end\n"
    "--check --diagnostics-format json" check-scratch
    err "\"code\":\"lexer-invalid-escape\"" assert-contains
    err "\"line\":2,\"column\":11,\"length\":6," assert-contains
    "ch.sl" "import stdlib.sl\nword main 'üx' drop 0 end\n"
    "--check --diagnostics-format json" check-scratch
    err "\"code\":\"lexer-invalid-char-literal\"" assert-contains
    err "\"line\":2,\"column\":11,\"length\":4," assert-contains
end

# ct-parser-set-pos back into an import's text: a redefinition read again
# there is told in that file.
test "-W redefine after the parser moved into an import"
    "tests/general" root-path "parser_set_pos_into_import.sl --check --no-cache -W redefine --diagnostics-format json" lint-in
    err records
    let rs in
        rs da_len 2 assert>=
        0
        rs da_len for
            rs rs da_len r@ - da_get
            let d in
                d "code" json_get json_str "warning-redefine" streq if
                    d "message" json_get json_str
                    let m mn in
                        m mn "inner-word" contains? if
                            d "path" json_get json_str "import_helpers/rewind_inner.sl" ends_with? assert-true
                            d "line" json_get json_int 4 assert=
                            1 +
                        end
                        m mn "middle-word" contains? if
                            d "path" json_get json_str "import_helpers/rewind_middle.sl" ends_with? assert-true
                            d "line" json_get json_int 3 assert=
                            1 +
                        end
                    end
                end
            end
        end
        2 assert=
    end
end

# The fn DSL's rewrite rules, added after its words were defined, do not
# keep --check from reading main's references.
test "--check on a program of the fn DSL"
    "extra_tests" root-path "fn_test.sl --check --no-cache" lint-in
    code 0 assert=
end

# A SARIF log after a build: the program's assembly is not lost.
test "a build with --diagnostics-format sarif"
    "cr.sl" "import stdlib.sl\nword main \"hi\" puts 0 end\n" write-scratch
    let p pn in
        scratch "--no-cache --diagnostics-format sarif -o cr " p pn str_cat lint-in
        code 0 assert=
        err "\"version\":\"2.1.0\"" assert-contains
        "cr" scratch-path cmd_new run
        code 0 assert=
        out "hi\n" assert-str=
    end
end

test "must-use: on by default, an error under --check, -W no-must-use"
    "mu.sl" "import stdlib.sl\nword main open_pipe ignore close drop close ignore 0 end\n" write-scratch 2drop
    scratch "mu.sl --no-cache -o mu" lint-in
    code 0 assert=
    err "warning[warning-must-use]: the result of 'close' is dropped: handle it, or drop it with `ignore`" assert-contains
    scratch "mu.sl --no-cache -o mu -W no-must-use" lint-in
    code 0 assert=
    err "must-use" assert-not-contains
    scratch "mu.sl --no-cache -o mu -W no-all" lint-in
    code 0 assert=
    err "must-use" assert-not-contains
    "ma.sl" "import stdlib.sl\nimport threads.sl\nimport strbuf.sl\nword main 64 alloc drop 8 strbuf_new drop mutex_new drop 0 end\n" write-scratch 2drop
    scratch "ma.sl --no-cache -o ma" lint-in
    code 0 assert=
    err "the result of 'alloc'" assert-contains
    err "the result of 'strbuf_new'" assert-contains
    err "the result of 'mutex_new'" assert-contains
    scratch "mu.sl --check" lint-in
    code 1 assert=
    err "error[warning-must-use]: the result of 'close' is dropped: handle it, or drop it with `ignore`" assert-contains
    scratch "mu.sl --check -W no-must-use" lint-in
    code 0 assert=
end

# (LINE:COLUMN of each `NAME!` that is told, in order)
test-each "local-hides-word: NAME! sets a local where a word NAME! is"
    ( "a word before it" "word tally! drop end\nword f let tally in 1 tally! tally 2 tally! end end" "3:23 3:38" )
    ( "a word after it, its first place" "word f let tally in 1 tally! tally 2 tally! end end\nword tally! drop end" "2:23" )
    ( "words after them, the second's local not the first" "word f let v in 1 v! end end\nword g let tally cut in 1 tally! 2 cut! end end\nword tally! drop end\nword cut! drop end" "3:27 3:36" )
    ( "a word after it, a library's local of the name before it" "import fmt.sl\nword f let n in 1 n! n end end\nword n! drop end" "3:19" )
    ( "a library's word" "word f let cell in 1 cell! cell end end" "2:22" )
    ( "a global's" "import lang/gvars.sl\nglobal sum\nword f let sum in 1 sum! sum end end" "4:21" )
    ( "in compile-time code" "word tally! drop end\nword f 1 let tally in 2 tally! tally drop end end immediate\nword g f end" "3:25" )
    ( "a word that is not hidden" "word tally! drop end\nword f let tally in tally end 1 tally! end\nword g 1 let tally_ in 1 tally! end end" "" )
    ( "a library's local, a global of the program" "import lang/gvars.sl\nglobal n\nglobal x\nimport fmt.sl\nimport float.sl\nword f n! x! end" "" )
    ( "a local of no word's name" "word f let tally in 1 tally! tally end end\nword tally 1 end\nword tally@ 1 end" "" )
    let what whatn t tn want wantn in
        "lw.sl" "import stdlib.sl\n" t tn str_cat "\nword main 0 end\n" str_cat write-scratch 2drop
        scratch "lw.sl --no-cache --no-artifact -W no-suspicious" lint-in
        code 0 assert=
        strlist_new
        let places in
            err lines let ls in
                ls strlist_len for i in
                    ls i strlist_get 2dup "/lw.sl:" index_of dup 0 < if drop 2drop
                    else 7 + rot over + -rot - places -rot strlist_push drop end
                end
            end
            places " " join want wantn assert-str=
        end
        wantn if
            err "` here; name it otherwise if the word is meant" assert-contains
            scratch "lw.sl --no-cache --no-artifact -W no-suspicious -W no-local-hides-word" lint-in
            code 0 assert=
            err "" assert-str=
            scratch "lw.sl --no-cache --no-artifact -W no-suspicious --Werror" lint-in
            code 1 assert=
        end
    end
end

test-each "must-use after an extern is the extern's"
    ( "extern int abs(int n) must-use" "1 abs drop" "'abs'" )
    ( "extern abs 1 1\nmust-use" "1 abs drop" "'abs'" )
    ( "extern int (*fp)(int n) must-use" "1 0 fp drop" "'fp'" )
    ( "extern int (*fp)(int n) must-use" "1 0 fp ignore 1 before drop" "" )
    let e en b bn m mn in
        "mx.sl" "import stdlib.sl\n\nword before end\n" e en str_cat "\nword main " str_cat b bn str_cat " 0 end\n" str_cat write-scratch 2drop
        scratch "mx.sl --no-cache --no-artifact" lint-in
        code 0 assert=
        mn if
            err "warning[warning-must-use]: the result of " m mn str_cat " is dropped" str_cat assert-contains
            err "1 warning(s)" assert-contains
        else err "must-use" assert-not-contains end
    end
end

# ---- Lints as plugins ---------------------------------------------------------

# A lint of the program's directory: plugins/lint/lone-cr.sl.
[*] -> [*]
word own-lint
    "plugins/lint" scratch-path mkdir_p ignore
    "plugins/lint/lone-cr.sl" "import core/core.sl
word run let defs in
    defs list-length for i in
        defs i list-get let h in
            h \"%int|puti cr\" ct-def-find-ops let ms in
                ms list-length for k in
                    \"lone-cr\" \"a cr\" ms k list-get 1 list-get ct-lint-warn
                end
            end
        end
    end
end end compile-only
word plugin-init \"lone-cr\" \"run\" ct-lint-define end compile-only
" write-scratch 2drop
end

[*] -> [*, addr:ptr | len:int]
word cr-prog "import stdlib.sl\nword unused_one 1 puti cr end\nword main\n    2 puti cr 3 cr drop 0\nend\n" end

test "a lint of one's own"
    own-lint
    "p.sl" cr-prog "-W lone-cr" check-scratch
    code 0 assert=
    err "warning[warning-lone-cr]: a cr" count_of 3 assert=
    err "p.sl:2:24" assert-contains
    err "p.sl:4:12" assert-contains
    err "p.sl:4:17" assert-contains
    err "never used" assert-not-contains
    "p.sl" cr-prog "-W lone-cr --Werror" check-scratch
    code 1 assert=
    err "error[warning-lone-cr]: a cr" assert-contains
    "p.sl" cr-prog "-W lone-cr -W no-lone-cr" check-scratch
    err "" assert-str=
end

test "the lints of -W all, and all but one"
    own-lint
    "p.sl" cr-prog "-W all" check-scratch
    err "'unused_one' is never used" assert-contains
    err "lone-cr" assert-not-contains
    "p.sl" cr-prog "-W all -W no-unused" check-scratch
    code 0 assert=
    err "" assert-str=
end

test "a lint that is not there"
    "p.sl" cr-prog "-W exitcode" check-scratch
    code 1 assert=
    err "lint 'exitcode' not found; did you mean 'exit-code'?" assert-contains
end

# The places ct-lint-warn takes, and what ct-source-token reads at them.
test "the places of a lint's warnings"
    "plugins/lint" scratch-path mkdir_p ignore
    "plugins/lint/places.sl" "import core/core.sl
word tell let p in \"places\" \"at \" p ct-source-token string-append p ct-lint-warn end end compile-only
word run
    0 list-get let h in
        h tell
        h ct-def-place tell
        h ct-def-ops 1 list-get tell
        h ct-def-tree 2 list-get tell
        h ct-def-ops 0 list-get map-clone \"column\" 8 map-set tell
    end
end compile-only
word plugin-init \"places\" \"run\" ct-lint-define end compile-only
" write-scratch 2drop
    "p.sl" "import stdlib.sl\nword a 1 2 + end\nword main a drop 0 end\n" "-W places" check-scratch
    code 0 assert=
    err "at word" count_of 2 assert=
    err "at 2" assert-contains
    err "at +" assert-contains
    err "at 1" assert-contains
end

test "-W syscall-names"
    "s.sl" "import stdlib.sl
import core/linux.sl
const SYS 1
word main
    1 \"a\" swap 1 3 1 syscall drop
    1 \"a\" swap 1 1 syscall3 drop
    1 \"a\" swap 1 syscall.write drop
    1 \"a\" swap 1 3 SYS syscall drop
    0 2 60 syscall drop
    0
end
" "-W syscall-names" check-scratch
    code 0 assert=
    err "`3 1 syscall` is `syscall.write` (linux.sl)" count_of 1 assert=
    err "`1 syscall3` is `syscall.write` (linux.sl)" count_of 1 assert=
    err "2 warning(s) emitted" assert-contains
end

test "-W stack-juggling"
    "j.sl" "import stdlib.sl
word f rot swap rot over 2drop 2drop end
word g swap over end
word main 1 2 3 f 4 5 g drop 2drop 0 end
" "-W stack-juggling" check-scratch
    err "`rot swap rot over` moves the cells about: name them with `let`" assert-contains
    err "j.sl:2:8" assert-contains
    err "1 warning(s) emitted" assert-contains
end

# `?ret` in a compile-time word goes on when there is no error: the code after it
# runs.  After fail-ret none does.
test "-W unreachable: ?ret and fail-ret in compile-time words"
    "q.sl" "import stdlib.sl
word goes-on dup 2 % if dup as Err ?ret drop 0 end 2 / end
compile-only
word stops dup 2 % if fail-ret 1 drop end 2 / end
compile-only
word main 0 end
" "-W unreachable" check-scratch
    err "unreachable code" count_of 1 assert=
    err "q.sl:4:" assert-contains
end

test "-W else-if"
    "e.sl" "import stdlib.sl
word f
    let x in
        x 1 == if 10 else x 2 == if 20 else x 3 == if 30 else 0 end end end
        x 4 == if drop 1 else
            x 5 == if drop 2 end
        end
        x if drop 3 elif x 4 == if drop 4 end
        x if drop 5 else x if drop 6 end drop 7 end
        x 1 == if drop 8 else x if x 5 < else 0 end if drop 9 end end
        x x 1 == if drop else if 10 else 11 end drop end
        # (no conditions: one stores first, one leaves a number for its if)
        x 1 == if 1 x! else 2 x! x 2 == if 3 x! end end
        x 1 == if 1 else 2 x 2 == if 3 + end end drop
    end
end
word main 1 f puti cr 0 end
" "-W else-if" check-scratch
    err "`else ... if ... end end` is `elif ... if ... end`" count_of 2 assert=
    err "e.sl:4:22" assert-contains
    err "e.sl:4:40" assert-contains
end

# A word whose last `end` compile-time code took and put in again: its text ends in
# the file all the same.
test "the text of a word whose end was put in the input again"
    "o.sl" "import stdlib.sl

# Takes all that follows up to the word's end, and puts it there again.
[*] -> [*]
word once-more
    list-new 1 let l depth in
        begin
            ct-parser-consume let t in
                l t list-append drop
                t token-lexeme let s in
                    s \"if\" string-equal? s \"let\" string-equal? or if 1 depth+! end
                    s \"end\" string-equal? if 1 depth-! end
                end
            end
            depth 0 == if break end
        again
        l ct-parser-inject
    end
end
immediate
compile-only

[* | n:int] -> [*]
word show
    once-more
    let n in
        n 1 == if 2 puti else n 2 == if 3 puti end end
    end
end

word main 1 show 0 end
" "-W all" check-scratch
    err "1 warning(s) emitted" assert-contains
    err "o.sl:27:26" assert-contains
end

# The first `if` after an elif is its own: one more on the line, after the
# chain's end, was meant to be it.  A chain that is a value is none of those.
test "-W elif-condition"
    "c.sl" "import stdlib.sl
[*, a:ptr | n:int] -> [*]
word f
    let a n in
        n 7 == if 1
        elif n 0 > if a u8@ '#' == else 0 end if drop else drop end
        n 7 == if 1
        elif n 8 == if 5
        elif n 0 > if a u8@ '#' == else 0 end if drop else drop end
        n 7 == if 1 elif n 0 > if 4 else 0 end if a puti end
        n 7 == if 1
        elif n 0 > if 4
        else 0 end if a puti end
        n 7 == if 1
        elif n 0 > if 4 else 0 end
        if a puti end
    end
end
word main 0 end
" "-W elif-condition --no-stack-check" check-scratch
    err "2 warning(s) emitted" assert-contains
    err "c.sl:6:47" assert-contains
    err "c.sl:9:47" assert-contains
    # (an elif whose if stands at its end)
    "c.sl" "import stdlib.sl
[* | n:int] -> [*]
word f
    let n in
        n 7 == if 1 puti
        elif n 8 ==
            n puti
        if end
        n 7 == if 1 puti elif n 8 == if else 2 puti end
        n if end
    end
end
word main 0 end
" "-W elif-condition --no-stack-check" check-scratch
    err "1 warning(s) emitted" assert-contains
    err "c.sl:8:9" assert-contains
end

# What is there several times is told once, with its other places, the word it
# could be and what that saves; the same tokens as a word's body are a call of
# that word.
test "-W repeated"
    "help.sl" "word far let a n in 0 while dup n < if a over + u8@ '/' != else 0 end do 1 + end end end\n" write-scratch 2drop
    "r.sl" "import stdlib.sl
import help.sl
word one let a n in
    0 while dup n < if a over + u8@ '/' != else 0 end do 1 + end puti cr end end
word two let n a in 1 puti
    0 while dup n < if a over + u8@ '/' != else 0 end do 1 + end
    puti end end
word bump dup 100 > if drop 0 else dup 50 > if 2 * else 1 + end end end
word three 1 + dup 100 > if drop 0 else dup 50 > if 2 * else 1 + end end puti cr end
word main \"a/b\" one 1 \"a\" two drop 7 bump three \"a/b\" far drop 0 end
" "-W repeated --diagnostics-format json" check-scratch
    code 0 assert=
    err records let rs in
        rs da_len 2 assert=
        # (the program's file is before those it imports)
        rs 1 da_get let r in
            r "message" json_get json_str "19 tokens that are here 3 times: a word `[*, n:any | a:any] -> [* | any]` saves 21" assert-str=
            r "path" json_get json_str "help.sl" ends_with? assert-true
            r "line" json_get json_int 1 assert= r "column" json_get json_int 21 assert=
            r "end_line" json_get json_int 1 assert= r "end_column" json_get json_int 81 assert=
            r "related" json_get let l in
                l json_len 2 assert=
                l 0 json_at let q in
                    q "path" json_get json_str "/r.sl" ends_with? assert-true
                    q "line" json_get json_int 4 assert= q "column" json_get json_int 5 assert=
                    q "end_line" json_get json_int 4 assert= q "end_column" json_get json_int 65 assert=
                end
                l 1 json_at "line" json_get json_int 6 assert=
            end
        end
        rs 0 da_get let r in
            r "message" json_get json_str "18 tokens that are the body of 'bump': call it (17 tokens fewer)" assert-str=
            r "line" json_get json_int 9 assert=
            r "related" json_get 0 json_at "line" json_get json_int 8 assert=
        end
    end
    scratch "--check --no-cache -W repeated r.sl" lint-in
    err "note: also at " assert-contains
    err "r.sl:4:5, " assert-contains
    scratch "--check --no-cache -W repeated --diagnostics-format sarif r.sl" lint-in
    err "\"relatedLocations\":[{\"physicalLocation\":" assert-contains
end

# What cannot be cut out is not told: a way out, a break of the loop around it,
# a local set, the index of the `for` around it, the return stack.  A loop with
# its own break can, and what is left between two such places.
test "-W repeated: what cannot be cut out"
    "n.sl" "import stdlib.sl
word a1 let x in x 1 + 2 * 3 + 4 * dup 9 > if ret end 5 + 6 * 7 + 8 * end end
word a2 let x in x 1 + 2 * 3 + 4 * dup 9 > if ret end 5 + 6 * 7 + 8 * end end
word b1 let x in begin x 1 + 2 * 3 + 9 > if break end x 5 + 6 * 7 + puti again end end
word b2 let x in 0 puti begin x 1 + 2 * 3 + 9 > if break end x 5 + 6 * 7 + puti again end end
word c1 let x in x 1 + 2 * 3 + 4 * x! x 5 + 6 * 7 + 8 * puti end end
word c2 let x in 0 puti x 1 + 2 * 3 + 4 * x! x 5 + 6 * 7 + 8 * puti end end
word d1 3 for r@ 1 + 2 * r@ 3 + + r@ 4 + + r@ 5 + + r@ 6 + + puti end end
word d2 4 for r@ 1 + 2 * r@ 3 + + r@ 4 + + r@ 5 + + r@ 6 + + puti end end
word e1 1 >r 2 3 + 4 * 5 + r> + 1 >r 2 3 + 4 * 5 + r> + puti end
word e2 0 puti 1 >r 2 3 + 4 * 5 + r> + 1 >r 2 3 + 4 * 5 + r> + puti end
word main 1 a1 drop 1 a2 drop 1 b1 1 b2 1 c1 1 c2 d1 d2 e1 e2 0 end
" "-W repeated" check-scratch
    code 0 assert=
    err "tokens that are here" count_of 1 assert=
    err "n.sl:8:11" assert-contains
    err "a word `[* | any] -> [*]`" assert-contains
end

# It is asked for by name: some of what is alike is better left so.
test "-W all does not have -W repeated"
    "r2.sl" "import stdlib.sl
word a 1 + 2 * 3 + 4 * 5 + 6 * 7 + 8 * 9 + 10 * 11 + 12 * 13 + 14 * puti end
word b 0 puti 1 + 2 * 3 + 4 * 5 + 6 * 7 + 8 * 9 + 10 * 11 + 12 * 13 + 14 * puti end
word main 1 a 2 b 0 end
" "-W all" check-scratch
    err "" assert-str=
    scratch "--check --no-cache -W repeated r2.sl" lint-in
    err "the body of 'a': call it" assert-contains
end

# A lint is read as `lint-NAME`: its consts and its structs' fields keep their
# names, a dash in NAME or a word with a field's name.
test "a lint with consts and structs"
    "plugins/lint" scratch-path mkdir_p ignore
    "plugins/lint/two-words.sl" "import core/core.sl
const LIMIT 3
struct Seen field run int end
word run drop 16 alloc-it let s:Seen in LIMIT s.run! \"two-words\" s.run@ int>string \"main\" ct-def-find ct-lint-warn end end compile-only
word alloc-it 0 swap 3 34 -1 0 mmap end
word plugin-init \"two-words\" \"run\" ct-lint-define end compile-only
" write-scratch 2drop
    "t.sl" "word main 0 end\n" "-W two-words" check-scratch
    err "warning[warning-two-words]: 3" assert-contains
end

# A file of imports only is there for them.
test "-W unused-import: a file that only imports"
    "all.sl" "import stdlib.sl\nimport lang/gvars.sl\n" write-scratch 2drop
    "some.sl" "import all.sl\nimport float.sl\nglobal g\nword main 0 end\n" "-W unused-import" check-scratch
    err "all.sl:" assert-not-contains
    err "import of 'float.sl'" assert-contains
end

# A preserve word is for who links it: its file is not named where it is
# imported.
test "-W unused-import: a file with a preserve word"
    "kept.sl" "preserve word hook 1 end\n" write-scratch 2drop
    "plain.sl" "word other 1 end\n" write-scratch 2drop
    "keeps.sl" "import stdlib.sl\nimport kept.sl\nimport plain.sl\nword main 1 puti 0 end\n" "-W unused-import" check-scratch
    err "import of 'plain.sl'" assert-contains
    err "import of 'kept.sl'" assert-not-contains
end

# A main file imports the parts of a program; what only another part names is
# needed all the same, unless that part imports it itself.
test "-W unused-import: code made under the name of no file"
    "made.sl" "import float.sl\nword mk \"word made 5 end\" \"nofile.sl\" ct-tokenizer-run ct-parser-inject end\nimmediate compile-only\nmk\nword main made end\n" "-W unused-import" check-scratch
    code 0 assert=
    err "nothing that the import of 'float.sl' defines" assert-contains
end

test "-W unused-import: a file that only defines a mark"
    "marks.sl" "import stdlib.sl\n[* | h:any] -> [*]\nword mark-loud drop end\ncompile-only\nword def \"loud\" \"mark-loud\" \"suffix\" list-new \"word\" list-append ct-modifier-define end\ncompile-only\ncompile-time def\n" write-scratch 2drop
    "marked.sl" "import stdlib.sl\nimport marks.sl\nword a 1 puti end loud\nword main a 0 end\n" "-W unused-import" check-scratch
    err "unused-import" assert-not-contains
end

test "-W unused-import: a file another file of the program needs"
    "low.sl" "word low-one 1 end\n" write-scratch 2drop
    "own.sl" "word own-one 1 end\n" write-scratch 2drop
    "high.sl" "import own.sl\nword high-one low-one own-one + end\n" write-scratch 2drop
    "parts.sl" "import stdlib.sl\nimport low.sl\nimport own.sl\nimport high.sl\nword main high-one puti 0 end\n" "-W unused-import" check-scratch
    err "import of 'low.sl'" assert-not-contains
    err "import of 'own.sl'" assert-contains
end

# What a file has through another one goes with that one's import.
test "-W unused-import: a file that is needed through the one with the import"
    "deep.sl" "word deep-one 1 end\n" write-scratch 2drop
    "middle.sl" "import deep.sl\nword middle-one 2 end\n" write-scratch 2drop
    "above.sl" "import stdlib.sl\nimport middle.sl\nword main deep-one middle-one + puti 0 end\n" "-W unused-import" check-scratch
    err "unused-import" assert-not-contains
end

# The `*` of an effect is not the word `*`.
test "-W unused-import: an effect is no use of `*`"
    "times.sl" "import core/core.sl\n[*] -> [*]\nword main end\n" "-W unused-import" check-scratch
    err "import of 'core/core.sl'" assert-contains
end

# An :asm body is text: the quotes in its comments open nothing, and what it
# names is used.
test "-W unused after an :asm body with a quote in a comment"
    "aq.sl" "import stdlib.sl
[*] -> [* | n:int:rax]
:asm one {
    mov eax, 1          ; the caller's
} ;
struct P field a end
word p-at P.a@ end
word idle 1 end
[*] -> [* | n:int:rax]
:asm two {
    mov eax, 2          ; not the caller's
} ;
word main one two + puti &one p-at drop 0 end
" "-W unused" check-scratch
    code 0 assert=
    err "'idle' is never used" assert-contains
    err "1 warning(s) emitted" assert-contains
end

# A word of the program with the name of a built-in the lint calls: the
# lint's words are checked with the built-in's effect.
test "a program's word named as a built-in"
    "b.sl" "import stdlib.sl\nword map-get 2drop 2drop 5 end\nword main 1 2 3 4 map-get puti cr 0 end\n" "--lint" check-scratch
    err "stack effect" assert-not-contains
end

# ---- l2s's own sources -------------------------------------------------------

# --lint has nothing to say of selfhost/'s files, read by the compiler under
# test with the arguments; a failure shows each finding and its place.
[*, args:ptr | args_len:int] -> [*]
word clean
    "--lint --check -W no-redefine -I " 2swap str_cat lint
    code 0 assert=
    err lines "" ""
    let sl f fn out on in
        sl strlist_len for i in
            sl i strlist_get
            let a n in
                a n "warning[" starts_with? if
                    a n fn! f!
                elif a n "  --> " starts_with? fn 0 > and if
                    out on f fn str_cat " " str_cat a n str_cat "\n" str_cat on! out!
                    0 fn!
                end
            end
        end
        out on "" assert-str=
    end
end

# (l2s_root.sl: the file ./build.sh writes beside the library)
test "l2s's sources have no findings"
    scratch " selfhost/l2s.sl" str_cat clean
end

test "libl2s's sources have no findings"
    "l2s_root.sl" "word l2s-root-dir \"/\" end\n" write-scratch 2drop
    scratch " -D L2S_CLI selfhost/libl2s_live.sl" str_cat clean
end

# (l2s_min.sl defines dup, drop and the like itself: hence no-redefine)
test "l2s_min's source has no findings"
    scratch " selfhost/l2s_min.sl" str_cat clean
end

test-each "an else in the text an ifdef leaves out" (
    "ifdef FAST\nword a 1 end\nelse\nword a 2 end\nendif\nword main 0 end\n" 1 "4:1" "at line 2 leaves out"
) ( "word main\n  ifdef FAST\n    1\n  else\n    2\n  endif\n  0\nend\n" 1 "5:3" "at line 3 leaves out"
) ( "word b if 1 else 2 end end\nifdef FAST\nword a if 1 else 2 end end\nelse\nword a 2 end\nendif\nword main 0 end\n" 1 "5:1" ""
) ( "# (the else of an if around it, and of one in the text)\nword main\n  1 if\n    3\n  ifdef FAST\n    4 +\n  else\n    5 +\n  endif\n  end drop 0\nend\n" 0 "" ""
) ( "ifdef FAST\nword a\n  if\n    1\n  else\n    2\n  end\nend\nendif\nword main 0 end\n" 0 "" ""
) ( "ifdef FAST\nword a 1 end\nelsedef\nword a 2 end\nendif\nword main 0 end\n" 0 "" ""
) ( "ifdef FAST\nifdef OTHER\nword a 1 end\nelsedef\nword a 3 end\nendif\nelse   \nword a 2 end\nendif\nword main 0 end\n" 1 "8:1" "" )
    let s sn n at at_len m mn in
        "other.sl" "import stdlib.sl\n" s sn str_cat write-scratch 2drop
        scratch "--check --no-cache other.sl" lint-in
        code 0 assert=
        out err str_cat "[warning-skipped-else]" count_of n assert=
        n if
            out err str_cat 2dup "other.sl:" at at_len str_cat "\n" str_cat assert-contains
            m mn assert-contains
            scratch "--check --no-cache --diagnostics-format json other.sl" lint-in
            out err str_cat "\"replacement\":\"elsedef\",\"certain\":true" assert-contains
            scratch "--check --no-cache -W no-skipped-else other.sl" lint-in
            out err str_cat "skipped-else" index_of 0 < assert-true
        end
    end
end
