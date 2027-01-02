# test - a unit-test framework: tests declared in the source, run in
# processes of their own, in parallel, with reports for people and tools
#
#   import test.sl
#
#   test "adds numbers"
#       2 2 + 4 assert=
#   end
#
#   suite "strings"
#
#   before-each 64 strbuf_new end           # a fixture: the test gets the buffer
#   after-each strbuf_free end              # ...and leaves it for after-each
#
#   test "appends"
#       dup "ab" strbuf_append strbuf_str "ab" assert-str=
#   end
#
#   @skip "needs the network"
#   test "fetches a page" ... end
#
#   test-each "doubles" ( 1 2 ) ( 2 4 ) ( -3 -6 )
#       swap 2 * assert=                    # each row's values are the inputs
#   end
#
#   property "addition commutes" ( -1000 1000 gen-int ) ( -1000 1000 gen-int )
#       2dup + -rot swap + assert=
#   end
#
# A file that declares tests and no `main` gets one that runs them (a
# program with its own main calls `run-tests`, which leaves the exit
# status).  Build the file and run it; `--help` lists the options:
#
#   l2s tests.sl -o tests && ./tests              # every test, a process each, in parallel
#   ./tests -j 1 -v 'strings/*'                    # one at a time, a line each, a suite
#   ./tests --format tap                           # or json, junit (-o FILE to write it)
#   L2TEST_OPTS="-x --seed 7" ./tests              # options from the environment too
#
# The exit status is 0 when every selected test passed (or was skipped,
# failed as expected, or is still to do), 1 when one failed, 2 for a
# mistake on the command line.
#
# Declarations (top level):
#   test "NAME" BODY end         a test; BODY is the body of a word
#   test-each "NAME" ( ROW ) ... BODY end
#                                one test per row: the row's values are
#                                pushed, then BODY runs (named "NAME (ROW)")
#   property "NAME" ( GEN ) ... BODY end
#                                BODY runs with values drawn from the
#                                generators (gen-int, gen-bool, gen-char,
#                                gen-string), 100 times by default; a failing
#                                input is shrunk and reported with the seed
#   suite "NAME" ... end-suite   tests in between are named "NAME/TEST";
#                                another suite (or end-suite) ends one
#   before-each BODY end         runs before each test of the suite; the
#                                values it leaves are on the stack for the
#                                test, which must leave them for after-each
#   after-each BODY end          runs after each test of the suite
#   before-all BODY end          runs once, in the runner, before the suite's
#   after-all BODY end           first test (after its last); the tests'
#                                processes inherit what it set up
#   word NAME BODY end test      the word NAME is a test, "NAME", in a build
#                                with -p test (plugins/test.sl), which runs
#                                the tests whatever main the program has;
#                                else it is a word nothing calls.  `test` is
#                                on the line of the definition's end
# Modifiers, written before `test` (or test-each, property, a word that is a
# test):
#   @skip ["REASON"]  @xfail ["REASON"]  @todo ["REASON"]  @only
#   @timeout MS       @runs N (a property's cases)
#
# Checks (they record a failure with the file and line and go on; a test
# fails when one of its checks failed):
#   a b assert=   assert!=  assert<  assert<=  assert>  assert>=
#   flag assert-true   flag assert-false   x lo hi assert-in-range
#   v assert-found (v is not 0; it stays, and without it the test ends)
#   s1 s2 assert-str=  assert-str!=  assert-contains  assert-not-contains
#   assert-starts-with
#   assert-ends-with   s pattern assert-match (a regular expression)
#   a b len assert-mem=   x y eps assert-float~ (doubles, |x - y| <= eps)
#   "text" assert-stdout ( CODE )   "text" assert-stderr ( CODE )
#   assert-raises ( CODE )   N assert-exits ( CODE )   SIG assert-signal ( CODE )
#   capture-stdout ( CODE ) / capture-stderr ( CODE ): what CODE wrote, as a
#   string (free it with str_free)
#   "why" fail-test (fails and ends the test)   "why" skip-test
#   abort-test (ends the test)   test-failed? (whether a check failed)
#
# The left value of a check is the actual one, the right the expected one.
# A test also fails when it crashes (a signal), calls exit, runs past its
# timeout, or leaves the data stack or the return stack other than it found
# them, and in a program built with --check-memory when that reports an
# error.  The code of assert-raises, assert-exits and assert-signal runs in
# a child process, on a copy of the stack; the test's own stack is not
# changed.  assert-match takes regex.sl's syntax (Python's), with no flags:
# "(?m)" at its start makes ^ and $ match at every line.
#
# A message names the check's file and line and shows its source line:
#
#   FAIL strings/appends (tests.sl:13)
#     tests.sl:14: assert-str= failed
#         dup "ab" strbuf_append strbuf_str "abc" assert-str=
#         expected: "abc"
#           actual: "ab"
#                      ^ at byte 2

import stdlib.sl
import lang/ct_store.sl
import lang/gvars.sl
import hma.sl
import strbuf.sl
import str.sl
import time.sl
import rand.sl
import float.sl
import regex.sl
import process.sl
import fs.sl
import termios.sl
import threads.sl
import diff.sl
import term.sl
import lang/short_circuit.sl
import lang/is.sl

# ===========================================================================
#  Declarations (compile time)
# ===========================================================================
#
# Each test becomes two words: its body, `word __l2t_body_N ... end`, and a
# record, `__l2t_rec_N`, which pushes what the runner needs to know (the
# previous record, the body, the name, the file and line, the modifiers,
# the fixtures).  At the end of the input, run-tests is defined to give
# the runner the newest one, so it finds every test by following the
# records from there.  The kept state (the count, the suite, its fixtures, the pending
# modifiers) lives in the compile-time store under keys starting "l2t.".

const L2T_SKIP 1
const L2T_XFAIL 2
const L2T_TODO 4
const L2T_ONLY 8

# The stored value of a key, or 0 when it has none.
[* | key:any] -> [* | value:any]
word __l2t-get
    ct-store-get if else drop 0 end
end
compile-only

# A field of the map below, which stays (for `$( )` in a quotation).
[*, map:a | key:any] -> [*, map:a | value:any]
word __l2t-mf
    over swap map-get drop
end
compile-only

# The text with \ " newline and tab escaped, for a string literal.
[* | text:any] -> [* | escaped:any]
word __l2t-escape
    "\\" "\\\\" string-replace
    "\"" "\\\"" string-replace
    "\n" "\\n" string-replace
    "\t" "\\t" string-replace
    "\r" "\\r" string-replace
end
compile-only

# A string literal token holding the text, at the anchor token's place.
[*, anchor:any | text:any] -> [* | token:any]
word __l2t-strtok
    __l2t-escape "\"" swap string-append "\"" string-append
    token-with-lexeme
end
compile-only

# A string literal token's lexeme without its quotes (escapes kept).
[* | token:any] -> [* | text:any]
word __l2t-unquote
    token-lexeme
    dup string-length 2 < if drop "" ret end
    "\"" string-split
    dup list-length 1 - 1 swap list-slice "\"" string-join
end
compile-only

# "path:line" of a token.
[* | token:any] -> [* | text:any]
word __l2t-loc
    dup token-origin source-origin-path
    ":" string-append
    swap token-line int>string string-append
end
compile-only

# Keeps the parser's position: a check's source is read from the last one
# kept (a declaration's start or the previous check) up to the check.  The
# token read last is kept too: tokens made from it (they have its line and
# column), not written in the source, are left out of the text.
[*] -> [*]
word __l2t-mark
    "l2t.mark" ct-parser-get-pos ct-store-set
    "l2t.mark-tok" ct-parser-current ct-store-set
end
compile-only

# The path of the file a token comes from ("" when it has no origin).
[* | token:any] -> [* | path:any]
word __l2t-path
    token-origin dup nil? if drop "" else source-origin-path end
end
compile-only

# The tokens of the token's line up to it (the token is the check just
# consumed), its last 32 joined by spaces: the source of a check, for its
# message.  They are read from the position __l2t-mark kept.  What a macro
# on the line made (its tokens have the macro's column, those of a body it
# gives again an earlier one) is left out, and what was made from the token
# __l2t-mark kept: what is on its line and not after it.
[* | token:any] -> [* | text:any]
word __l2t-line-text
    "l2t.mark" ct-store-get not if 2drop "" ret end   # anchor mark
    ct-parser-get-pos                                  # anchor mark pos
    2dup swap - 4000 > if 2drop drop "" ret end
    ct-parser-slice                                    # anchor toks
    over token-line 2 pick token-column 3 pick __l2t-path
    "l2t.mark-tok" ct-store-get if
        dup nil? if drop -1 -1 "" else dup token-line over token-column rot __l2t-path end
    else
        drop -1 -1 ""
    end
    list-new -1
    let toks line last path mline mlast mpath kept column in
        drop
        toks list-length for i in toks i list-get let tok in
            tok token-line line == if
                tok token-column let at in
                    at last <= at column > and if
                        # (the paths last: each is a text made)
                        tok __l2t-path let from in
                            from path string-equal? if
                                line mline == at mlast <= and if from mpath string-equal? else 0 end
                                not if
                                    at column!
                                    kept tok list-append drop
                                end
                            end
                        end
                    end
                end
            end end
        end
        kept
    end
    while dup list-length 32 > do list-pop-front drop drop end
    __l2t-join
end
compile-only

# Emits the location and the source of the check being compiled (the
# immediate word just read) and a call of the runtime word `name`.
[* | name:any] -> [*]
word __l2t-check
    ct-parser-current                            # name anchor
    dup __l2t-line-text over swap __l2t-strtok   # name anchor expr
    swap dup __l2t-loc __l2t-strtok              # name expr loc
    __l2t-mark
    `$( ) $( ) $( )` emit
end
compile-only

# Appends the tokens at the end of the input (as lambda.sl does), so they
# are compiled after the rest of the file.
[* | tokens:any] -> [*]
word __l2t-at-end ct-parser-inject-end end
compile-only

# Reads `( CODE )` and defines a word of CODE at the end of the input: its
# name.  The text of CODE is kept under "l2t.block-text".
[*] -> [* | name:any]
word __l2t-block
    ct-parser-current >r
    ct-parser-eof? if rdrop "test.sl: expected ( after the check" ct-parser-error end
    ct-parser-consume token-lexeme "(" string-equal? not if
        rdrop "test.sl: expected ( after the check" ct-parser-error
    end
    "(" ")" ct-parser-collect-balanced
    not if rdrop "test.sl: missing ) after the code" ct-parser-error end
    "l2t.block-text" over list-clone __l2t-join ct-store-set
    "__l2t_blk" gensym                           # body name
    r> over token-with-lexeme                    # body name nametok
    rot                                          # name nametok body
    `word $(over) $(dup) end` syntax>list        # name nametok body toks
    nip nip __l2t-at-end
end
compile-only

# A check of a block: `&BLOCK loc expr name`.
[* | name:any] -> [*]
word __l2t-block-check
    ct-parser-current >r                         # name (r: anchor)
    __l2t-block                                  # name block
    "&" swap string-append                       # name ref
    r@ __l2t-line-text " ( " string-append
    "l2t.block-text" ct-store-get drop string-append " )" string-append
    r@ swap __l2t-strtok                         # name ref expr
    r> dup __l2t-loc __l2t-strtok                # name ref expr loc
    rot                                          # name expr loc ref
    __l2t-mark
    `$( ) $( ) $( ) $( )` emit
end
compile-only

# The modifiers given since the last test.
[*] -> [* | map:any]
word __l2t-pending
    "l2t.pending" ct-store-get if else drop map-new end
end
compile-only

# Sets a pending modifier.
[*, key:any | value:any] -> [*]
word __l2t-pend-set
    __l2t-pending -rot map-set
    "l2t.pending" swap ct-store-set
end
compile-only

# A pending modifier, or 0.
[* | key:any] -> [* | value:any]
word __l2t-pend-get
    __l2t-pending swap map-get if else drop 0 end
end
compile-only

# Adds a flag to the pending modifiers, with the reason that follows when
# a string literal does.
[* | bit:any] -> [*]
word __l2t-flag
    "flags" __l2t-pend-get bor "flags" swap __l2t-pend-set
    0 ct-parser-peek dup nil? if drop ret end
    token-lexeme "\"" string-starts-with? if
        "reason" ct-parser-consume __l2t-pend-set
    end
end
compile-only

# The next test is not run; a string literal after it gives the reason.
[*] -> [*]
word @skip L2T_SKIP __l2t-flag end
immediate compile-only

# The next test is expected to fail: its failure is reported as XFAIL, and
# a pass as XPASS, which fails the run.
[*] -> [*]
word @xfail L2T_XFAIL __l2t-flag end
immediate compile-only

# The next test is not finished: it runs, and a failure does not fail the
# run (it is reported as TODO).
[*] -> [*]
word @todo L2T_TODO __l2t-flag end
immediate compile-only

# When any test has @only, only such tests run.
[*] -> [*]
word @only L2T_ONLY __l2t-flag end
immediate compile-only

# Reads an integer literal for a modifier.
[* | what:any] -> [* | n:int]
word __l2t-int-arg
    ct-parser-eof? if " needs a number" string-append ct-parser-error end
    ct-parser-consume token-lexeme try-string>int not if
        drop " needs a number" string-append ct-parser-error
    end
    nip
end
compile-only

# `@timeout MS`: the next test's time limit in milliseconds (0: none).
[*] -> [*]
word @timeout
    # (kept as -1 for none: 0 is "not given", the runner's --timeout)
    "@timeout" __l2t-int-arg dup 0 <= if drop -1 end "timeout" swap __l2t-pend-set
end
immediate compile-only

# `@runs N`: how many inputs the next property tries.
[*] -> [*]
word @runs "@runs" __l2t-int-arg "runs" swap __l2t-pend-set end
immediate compile-only

# The next number of a counter in the store (0, 1, 2, ...).
[* | key:any] -> [* | n:int]
word __l2t-next
    dup __l2t-get dup 1 + rot swap ct-store-set
end
compile-only

# At the end of the input (after the last test): defines run-tests, which
# runs the runner on the tests declared, and main calling it when the
# program has no main.
[*] -> [*]
word _l2t-finish
    "l2t.n" __l2t-get 1 - int>string "&__l2t_rec_" swap string-append
    `word run-tests $( ) __l2t_main end` emit
    "main" ct-def-exists? not if
        `word main run-tests end` emit
    end
end
immediate compile-only

# Appends _l2t-finish at the end of the input, once.
[* | anchor:any] -> [*]
word __l2t-schedule-finish
    "l2t.finish" __l2t-get if drop ret end
    "l2t.finish" 1 ct-store-set
    "_l2t-finish" token-with-lexeme
    list-new swap list-append __l2t-at-end
end
compile-only

# A stored fixture word as `&NAME`, or 0.
[* | key:any] -> [* | ref:any]
word __l2t-ref
    ct-store-get if "&" swap string-append else drop 0 end
end
compile-only

# Emits the record of a test (name: a string literal token; arg: a word
# name or nil; body: the body word's name).
[*, anchor:any, name:any, kind:any, arg:any | body:any] -> [*]
word __l2t-record
    map-new
    swap "&" swap string-append "body" swap map-set
    swap dup nil? if drop 0 else "&" swap string-append end "arg" swap map-set
    swap "kind" swap map-set
    swap "name" swap map-set
    swap                                         # map anchor
    "l2t.suite" ct-store-get not if drop dup "" __l2t-strtok end
    rot swap "suite" swap map-set swap           # map anchor
    dup __l2t-schedule-finish
    dup token-origin source-origin-path over swap __l2t-strtok
    rot swap "file" swap map-set swap            # map anchor
    token-line "line" swap map-set
    "flags" __l2t-pend-get "flags" swap map-set
    __l2t-pending "reason" map-get not if
        drop "name" __l2t-mf "" __l2t-strtok
    end
    "reason" swap map-set
    "timeout" __l2t-pend-get "timeout" swap map-set
    "runs" __l2t-pend-get "runs" swap map-set
    "be" "l2t.be" __l2t-ref map-set
    "ae" "l2t.ae" __l2t-ref map-set
    "ba" "l2t.ba" __l2t-ref map-set
    "aa" "l2t.aa" __l2t-ref map-set
    "l2t.n" __l2t-next swap
    "index" 2 pick map-set
    over int>string "__l2t_rec_" swap string-append "rec" swap map-set
    over 0 == if
        "prev" 0 map-set
    else
        over 1 - int>string "&__l2t_rec_" swap string-append "prev" swap map-set
    end
    nip
    `word $("rec" __l2t-mf) $("prev" __l2t-mf) $("body" __l2t-mf) $("arg" __l2t-mf)
        $("kind" __l2t-mf) $("name" __l2t-mf) $("suite" __l2t-mf) $("file" __l2t-mf)
        $("line" __l2t-mf) $("flags" __l2t-mf) $("reason" __l2t-mf) $("timeout" __l2t-mf)
        $("runs" __l2t-mf) $("be" __l2t-mf) $("ae" __l2t-mf) $("ba" __l2t-mf)
        $("aa" __l2t-mf) $("index" __l2t-mf) end` emit
    drop
end
compile-only

# Reads a test's name (a string literal), with the declaration's token.
[*] -> [*, anchor:any | name:any]
word __l2t-name
    ct-parser-current
    ct-parser-eof? if "test.sl: a test needs a name (a string literal)" ct-parser-error end
    ct-parser-consume
    dup token-lexeme "\"" string-starts-with? not if
        "test.sl: a test's name must be a string literal" ct-parser-error
    end
end
compile-only

# A new name for a body word.
[*] -> [* | name:any]
word __l2t-body-name
    "l2t.b" __l2t-next int>string "__l2t_body_" swap string-append
end
compile-only

# Forgets the pending modifiers.
[*] -> [*]
word __l2t-done
    "l2t.pending" ct-store-remove
end
compile-only

# test, test-each, property and the fixtures open blocks that `end` closes:
# the compiler's scans ahead for an `end` (an else-if chain's closed by one
# `end`, a let's) count them as such, so the ends of a test after a word
# are not taken for the word's.
[*] -> [*]
word __l2t-register
    "test" ct-parser-register-block-opener
    "test-each" ct-parser-register-block-opener
    "property" ct-parser-register-block-opener
    "before-each" ct-parser-register-block-opener
    "after-each" ct-parser-register-block-opener
    "before-all" ct-parser-register-block-opener
    "after-all" ct-parser-register-block-opener
end
immediate
compile-only
__l2t-register

# The mark of a test's body: what may be nothing needs no test before it is used, the
# test that crashes tells it.
[* | h:any] -> [*]
word _l2t-body-h "crash-tells" 1 ct-def-tag end
compile-only

[*] -> [*]
word __l2t-body-mark "_l2t-body" "_l2t-body-h" "prefix" nil ct-modifier-define end
immediate
compile-only
__l2t-body-mark

# What stands before a test's body: that it takes and leaves nothing, unless what
# before-each leaves is there, and the mark.
[*] -> [* | tokens:any]
word __l2t-body-effect
    "l2t.be" ct-store-has? "l2t.ae" ct-store-has? or if `_l2t-body` else `[*] -> [*] _l2t-body` end syntax>list
end
compile-only

# `test "NAME" BODY end`: declares a test.
[*] -> [*]
word test
    __l2t-name                                   # anchor name
    __l2t-mark
    over >r
    __l2t-body-name dup >r                       # anchor name body
    >r 0 nil r> __l2t-record
    __l2t-done
    r> r> "word" token-with-lexeme               # body word
    __l2t-body-effect `$( ) $( ) $( )` emit
end
immediate compile-only

# Compile time: declares a test, as `test` does, that another file runs: its
# word DRIVER is called in the test's process with the address of the body
# (async_test.sl's test-async; _l2t_child_run runs the body in a child).
[* | driver:any] -> [*]
word _l2t-driven
    >r __l2t-name                                # anchor name
    __l2t-mark
    __l2t-body-name dup "l2t.cur-body" swap ct-store-set
    2 r> rot __l2t-record
    __l2t-done
    __l2t-body-effect `$( ) word $("l2t.cur-body" __l2t-get)` emit
end
compile-only

# The modifier test, after a word's end: `word NAME BODY end test`
# declares the test "NAME" that runs the word, when the plugin test is
# loaded (l2s -p test); without it the word stays as it is, called by
# nothing (the tag tells the lint of unused words that it is meant to be).
[* | h:any] -> [*]
word _l2t-tested
    "l2t.plugin" ct-store-has? not if "used" 1 ct-def-tag __l2t-done ret end
    let h in
        ct-parser-current
        dup h ct-def-name __l2t-strtok 0 nil h ct-def-name __l2t-record
        __l2t-done
    end
end
compile-only

[*] -> [*]
word __l2t-modifier "test" "_l2t-tested" "suffix" nil ct-modifier-define end
immediate
compile-only
__l2t-modifier

# The `( ... )` groups that follow, as a list of token lists.
[*] -> [* | rows:any]
word __l2t-rows
    list-new
    begin
        0 ct-parser-peek dup nil? if drop break end
        token-lexeme "(" string-equal? not if break end
        ct-parser-consume drop
        "(" ")" ct-parser-collect-balanced
        not if "test.sl: missing ) in a row" ct-parser-error end
        list-append
    again
end
compile-only

# The lexemes of the tokens, joined by spaces.
[* | tokens:any] -> [* | text:any]
word __l2t-join
    list-new swap
    begin
        dup list-empty? if drop break end
        list-pop-front drop token-lexeme rot swap list-append swap
    again
    " " string-join
end
compile-only

# Defines `word NAME TOKENS end` at the end of the input: its name.
[*, anchor:any | tokens:any] -> [* | name:any]
word __l2t-row-word
    "__l2t_row" gensym                           # anchor toks name
    rot over token-with-lexeme                   # toks name nametok
    rot                                          # name nametok toks
    `word $(over) $(dup) end` syntax>list
    nip nip __l2t-at-end
end
compile-only

# `test-each "NAME" ( ROW ) ( ROW ) ... BODY end`: a test for each row; the
# row's values are pushed before BODY runs.
[*] -> [*]
word test-each
    __l2t-name                                   # anchor name
    __l2t-rows                                   # anchor name rows
    __l2t-mark
    dup list-empty? if "test-each: no rows ( ... ) after the name" ct-parser-error end
    __l2t-body-name                              # anchor name rows body
    "l2t.cur-body" over ct-store-set drop
    begin
        dup list-empty? if drop break end
        list-pop-front drop                      # anchor name rows row
        3 pick over __l2t-row-word               # anchor name rows row rowword
        swap __l2t-join __l2t-escape             # anchor name rows rowword text
        3 pick __l2t-unquote " (" string-append swap string-append ")" string-append
        "\"" swap string-append "\"" string-append
        4 pick swap token-with-lexeme            # anchor name rows rowword rowname
        4 pick swap 0 3 pick "l2t.cur-body" __l2t-get __l2t-record
        drop
    again
    drop drop
    __l2t-done
    `word $("l2t.cur-body" __l2t-get)` emit
end
immediate compile-only

# `property "NAME" ( GEN ) ... BODY end`: BODY runs with a value from each
# generator on the stack (the last one on top), for many random inputs.
[*] -> [*]
word property
    __l2t-name                                   # anchor name
    __l2t-rows                                   # anchor name gens
    __l2t-mark
    dup list-empty? if "property: no generators ( ... ) after the name" ct-parser-error end
    list-new                                     # anchor name gens toks
    2 pick "[" token-with-lexeme list-append
    swap begin
        dup list-empty? if drop break end
        list-pop-front drop rot swap list-extend swap
    again
    2 pick "]" token-with-lexeme list-append     # anchor name toks
    2 pick swap __l2t-row-word                   # anchor name gensword
    __l2t-body-name dup >r                       # anchor name gens body
    >r 1 swap r> __l2t-record
    __l2t-done
    `word $(r>)` emit
end
immediate compile-only

# `suite "NAME"`: the tests that follow are in this suite, until the next
# suite or end-suite; it also starts without fixtures.
[*] -> [*]
word suite
    ct-parser-eof? if "suite: needs a name (a string literal)" ct-parser-error end
    ct-parser-consume
    dup token-lexeme "\"" string-starts-with? not if
        "suite: the name must be a string literal" ct-parser-error
    end
    "l2t.suite" swap ct-store-set
    "l2t.be" ct-store-remove "l2t.ae" ct-store-remove
    "l2t.ba" ct-store-remove "l2t.aa" ct-store-remove
end
immediate compile-only

# Ends the suite: the tests that follow are in none, without fixtures.
[*] -> [*]
word end-suite
    "l2t.suite" ct-store-remove
    "l2t.be" ct-store-remove "l2t.ae" ct-store-remove
    "l2t.ba" ct-store-remove "l2t.aa" ct-store-remove
end
immediate compile-only

# Starts a fixture word, remembered under key for the tests that follow.
[* | key:any] -> [*]
word __l2t-fixture
    "__l2t_fx" gensym
    tuck ct-store-set
    __l2t-mark
    `word $( )` emit
end
compile-only

# `before-each BODY end`: runs before each following test of the suite;
# what it leaves on the stack is there for the test.
[*] -> [*]
word before-each "l2t.be" __l2t-fixture end
immediate compile-only

# `after-each BODY end`: runs after each following test of the suite.
[*] -> [*]
word after-each "l2t.ae" __l2t-fixture end
immediate compile-only

# `before-all BODY end`: runs in the runner once, before the first of the
# following tests of the suite starts.
[*] -> [*]
word before-all "l2t.ba" __l2t-fixture end
immediate compile-only

# `after-all BODY end`: runs in the runner once, after the last of the
# following tests of the suite ended.
[*] -> [*]
word after-all "l2t.aa" __l2t-fixture end
immediate compile-only

# `actual expected assert=`: the integers are equal.
[*] -> [*]
word assert= "_l2t_eq" __l2t-check end
immediate compile-only

# `a b assert!=`: the integers differ.
[*] -> [*]
word assert!= "_l2t_ne" __l2t-check end
immediate compile-only

# `a b assert<`: a < b (signed).
[*] -> [*]
word assert< "_l2t_lt" __l2t-check end
immediate compile-only

# `a b assert<=`: a <= b (signed).
[*] -> [*]
word assert<= "_l2t_le" __l2t-check end
immediate compile-only

# `a b assert>`: a > b (signed).
[*] -> [*]
word assert> "_l2t_gt" __l2t-check end
immediate compile-only

# `a b assert>=`: a >= b (signed).
[*] -> [*]
word assert>= "_l2t_ge" __l2t-check end
immediate compile-only

# `flag assert-true`: the flag is nonzero.
[*] -> [*]
word assert-true "_l2t_true" __l2t-check end
immediate compile-only

# `flag assert-false`: the flag is 0.
[*] -> [*]
word assert-false "_l2t_false" __l2t-check end
immediate compile-only

# `v assert-found`: a word that may find nothing found something: v is not 0,
# and stays.  The test ends when there is nothing.
#   users "ada" user-named assert-found let u:User in ...
[*] -> [*]
word assert-found "_l2t_found" __l2t-check end
immediate compile-only

# `x lo hi assert-in-range`: lo <= x <= hi (signed).
[*] -> [*]
word assert-in-range "_l2t_range" __l2t-check end
immediate compile-only

# `actual expected assert-str=`: the strings have the same bytes; a
# failure shows where they differ (a line diff for text of several lines).
[*] -> [*]
word assert-str= "_l2t_streq" __l2t-check end
immediate compile-only

# `a b assert-str!=`: the strings differ.
[*] -> [*]
word assert-str!= "_l2t_strne" __l2t-check end
immediate compile-only

# `text part assert-contains`: part occurs in text.
[*] -> [*]
word assert-contains "_l2t_contains" __l2t-check end
immediate compile-only

# `text part assert-not-contains`: part does not occur in text.
[*] -> [*]
word assert-not-contains "_l2t_not_contains" __l2t-check end
immediate compile-only

# `text prefix assert-starts-with`.
[*] -> [*]
word assert-starts-with "_l2t_starts" __l2t-check end
immediate compile-only

# `text suffix assert-ends-with`.
[*] -> [*]
word assert-ends-with "_l2t_ends" __l2t-check end
immediate compile-only

# `text pattern assert-match`: the regular expression (regex.sl) matches
# somewhere in the text.
[*] -> [*]
word assert-match "_l2t_match" __l2t-check end
immediate compile-only

# `actual expected len assert-mem=`: len bytes are the same.
[*] -> [*]
word assert-mem= "_l2t_memeq" __l2t-check end
immediate compile-only

# `actual expected eps assert-float~`: doubles with |actual - expected| <= eps.
[*] -> [*]
word assert-float~ "_l2t_feq" __l2t-check end
immediate compile-only

# `"why" fail-test`: the test fails with the message, and stops.
[*] -> [*]
word fail-test "_l2t_fail_test" __l2t-check end
immediate compile-only

# `"text" assert-stdout ( CODE )`: CODE writes exactly text to stdout.
[*] -> [*]
word assert-stdout "_l2t_stdout_is" __l2t-block-check end
immediate compile-only

# `"text" assert-stderr ( CODE )`: CODE writes exactly text to stderr.
[*] -> [*]
word assert-stderr "_l2t_stderr_is" __l2t-block-check end
immediate compile-only

# `assert-raises ( CODE )`: CODE, run in a child process, is ended by a
# signal or exits with a nonzero status (die, a crash, a division by 0).
[*] -> [*]
word assert-raises "_l2t_raises" __l2t-block-check end
immediate compile-only

# `N assert-exits ( CODE )`: CODE, run in a child process, exits with N.
[*] -> [*]
word assert-exits "_l2t_exits" __l2t-block-check end
immediate compile-only

# `SIG assert-signal ( CODE )`: CODE, run in a child process, is ended by
# the signal SIG.
[*] -> [*]
word assert-signal "_l2t_signal" __l2t-block-check end
immediate compile-only

# `capture-stdout ( CODE )`: runs CODE and pushes what it wrote to stdout,
# as a new string (str_free frees it).
[*] -> [*]
word capture-stdout
    __l2t-block "&" swap string-append `$( ) 1 __l2t_capture` emit
end
immediate compile-only

# `capture-stderr ( CODE )`: as capture-stdout, for stderr.
[*] -> [*]
word capture-stderr
    __l2t-block "&" swap string-append `$( ) 2 __l2t_capture` emit
end
immediate compile-only

# ===========================================================================
#  The state of a test's process
# ===========================================================================
#
# A test records its checks in a result slot: a shared mapping the runner
# reads after the test's process ended.
#   [slot +  0]  1 when the test ran to its end
#   [slot +  8]  checks passed
#   [slot + 16]  checks failed
#   [slot + 24]  how it ended: 0 normally, 1 skipped, 2 stopped
#   [slot + 32]  bytes of messages
#   [slot + 40]  property cases run
#   [slot + L2T_SLOT_HDR]  the messages

const L2T_SLOT_SIZE 262144
const L2T_SLOT_HDR 64

global __l2t_slot
global __l2t_quiet
global __l2t_forkchild
global __l2t_fxslot
global __l2t_childfail
global __l2t_captures       # the captures around the code that runs: of stdout, and 1000 for each of stderr
global __l2t_seed
global __l2t_cur:L2tCase
global __l2t_cwd
global __l2t_cwd_len
global __l2t_tmp
global __l2t_scratch

# The saved registers of the innermost protected call.
[*] -> [*]
word __l2t_reserve
    "align 8\nl2t_jmpbuf: times 8 dq 0" ct-output-append-data
end
immediate compile-only

__l2t_reserve

# Calls fn; stopped is 1 when __l2t_unwind ended it early, which leaves
# the data and return stacks as they were before the call (fn popped).
[* | fn:ptr] -> [* | stopped:bool]
:asm __l2t_protected {
    mov rax, [r12]
    add r12, 8
    lea rcx, [rel l2t_jmpbuf]
    push qword [rcx + 32]
    push qword [rcx + 24]
    push qword [rcx + 16]
    push qword [rcx + 8]
    push qword [rcx]
    sub rsp, 8
    mov [rcx], rsp
    mov [rcx + 8], r12
    mov [rcx + 16], r13
    mov [rcx + 24], rbp
    lea rdx, [rel .stopped]
    mov [rcx + 32], rdx
    call rax
    xor eax, eax
    jmp .restore
.stopped:
    mov eax, 1
.restore:
    add rsp, 8
    lea rcx, [rel l2t_jmpbuf]
    pop qword [rcx]
    pop qword [rcx + 8]
    pop qword [rcx + 16]
    pop qword [rcx + 24]
    pop qword [rcx + 32]
    sub r12, 8
    mov [r12], rax
}
;

# Leaves the innermost protected call at once (exit status 70 when there
# is none).
[*] -> [*]
:asm __l2t_unwind {
    lea rcx, [rel l2t_jmpbuf]
    mov rdx, [rcx + 32]
    test rdx, rdx
    jz .none
    mov rsp, [rcx]
    mov r12, [rcx + 8]
    mov r13, [rcx + 16]
    mov rbp, [rcx + 24]
    jmp rdx
.none:
    mov edi, 70
    mov eax, 231
    syscall
}
;

# The return stack pointer.
[*] -> [* | r13:ptr]
:asm __l2t_rtop {
    sub r12, 8
    mov [r12], r13
}
;

# The data stack pointer (before the push).
[*] -> [* | r12:ptr]
:asm __l2t_dtop {
    mov rax, r12
    sub r12, 8
    mov [r12], rax
}
;

# The data stack pointer set: the stack as it was where __l2t_dtop read it
# (after a test that took more than it was given, below the stack's end,
# where nothing may run: --check-dstack stops a word there).
[* | r12:ptr] -> [*]
:asm __l2t_dtop! {
    mov r12, [r12]
}
;

# __l2t_protected, called through a pointer, so the compiler takes no
# stack effect for granted around it.  Where the program runs at compile
# time (CT is 1) fn is simply called, and a test that ends early ends its
# process (__l2t_leave).
[* | fn:ptr] -> [* | stopped:bool]
word __l2t_call
    CT if call 0 ret end
    &__l2t_protected call
end

# Leaves the running test (its result is in its slot): the innermost
# protected call, or, where the program runs at compile time, the test's
# process (killed: the compile-time VM keeps exit from ending it).  In the
# process of an assert-raises, assert-exits or assert-signal, that process
# ends instead.
[*] -> [*]
word __l2t_leave
    # (in the child of assert-exits and the like: the child ends, with
    # status 1 after fail-test, else 0; the test goes on in its process)
    __l2t_forkchild @ if __l2t_childfail @ syscall.exit_group drop end
    CT if
        __l2t_slot @ dup if 1 ! else drop end
        syscall.getpid 9 syscall.kill drop
    end
    __l2t_unwind
end
noreturn

# A scratch string buffer, emptied.
[*] -> [* | sb:ptr]
word __l2t_sb
    __l2t_scratch @ dup 0 == if drop 256 strbuf_new dup __l2t_scratch! end
    strbuf_reset
end

# A path without the current directory in front.
[*, addr:ptr | len:int] -> [*, addr:ptr | len:int]
word __l2t_rel
    __l2t_cwd_len @ 0 == if ret end
    2dup __l2t_cwd @ __l2t_cwd_len @ starts_with? if
        dup __l2t_cwd_len @ > if
            over __l2t_cwd_len @ + u8@ '/' == if
                __l2t_cwd_len @ 1 + -
                swap __l2t_cwd_len @ 1 + + swap
            end
        end
    end
end

# Adds to the test's messages (stderr outside a test; nothing while quiet).
[*, addr:ptr | len:int] -> [*]
word __l2t_out
    __l2t_quiet @ if 2drop ret end
    __l2t_slot @ 0 == if ewrite_buf ret end
    let a n in
        __l2t_slot @ 32 + @                          # used
        L2T_SLOT_SIZE L2T_SLOT_HDR - over - n min  # used k
        dup 0 > if
            __l2t_slot @ L2T_SLOT_HDR + 2 pick + a 2 pick memcpy 2drop
        end
        + __l2t_slot @ 32 + swap !
    end
end

# Adds one byte to the messages.
[* | byte:int] -> [*]
word __l2t_outc
    __l2t_tmp swap u8! __l2t_tmp 1 __l2t_out
end

# Adds a signed decimal number to the messages.
[* | n:int] -> [*]
word __l2t_outi
    __l2t_sb swap strbuf_append_int strbuf_str __l2t_out
end

# Adds a byte as two hex digits.
[* | byte:int] -> [*]
word __l2t_outhex
    dup 4 shr 15 band hex_char __l2t_outc
    15 band hex_char __l2t_outc
end

# How many characters a byte takes in a quoted string.
[* | byte:int] -> [* | width:int]
word __l2t_escw
    dup is? ['"' | '\\' | 10 | 9 | 13] if drop 2 ret end
    dup 32 < swap 127 == or if 4 else 1 end
end

# Adds a byte as it is shown inside a quoted string.
[* | byte:int] -> [*]
word __l2t_outesc
    dup '"' == if drop "\\\"" __l2t_out ret end
    dup '\\' == if drop "\\\\" __l2t_out ret end
    dup 10 == if drop "\\n" __l2t_out ret end
    dup 9 == if drop "\\t" __l2t_out ret end
    dup 13 == if drop "\\r" __l2t_out ret end
    dup 32 < over 127 == or if "\\x" __l2t_out __l2t_outhex ret end
    __l2t_outc
end

const L2T_SHOW 400

# Adds a string in quotes, escaped, its first L2T_SHOW bytes.
[*, addr:ptr | len:int] -> [*]
word __l2t_outq
    let a n in
        "\"" __l2t_out
        0 while dup n L2T_SHOW min < do
            a over + u8@ __l2t_outesc 1 +
        end drop
        "\"" __l2t_out
        n L2T_SHOW > if
            " ... (" __l2t_out n __l2t_outi " bytes)" __l2t_out
        end
    end
end

# Counts a check that passed.
[*] -> [*]
word __l2t_pass
    __l2t_slot @ dup if 8 + dup @ 1 + ! else drop end
end

# One more failed check of the running test.
[*] -> [*]
inline word __l2t_count_failed __l2t_slot @ dup if 16 + dup @ 1 + ! else drop end end

# Counts a failed check and adds "LOC: KIND failed" and the check's source.
[*, loc:ptr, loc_len:int, expr:ptr, expr_len:int, kind:ptr | kind_len:int] -> [*]
word __l2t_failhead
    let la ll ea el ka kl in
        __l2t_count_failed
        la ll __l2t_rel __l2t_out ": " __l2t_out
        ka kl __l2t_out " failed\n" __l2t_out
        el 0 > if "    " __l2t_out ea el __l2t_out "\n" __l2t_out end
    end
end

# Adds "    LABEL: ", the label right-aligned in 8 columns.
[*, addr:ptr | len:int] -> [*]
word __l2t_label
    "    " __l2t_out
    8 over - 0 max for 32 __l2t_outc end
    __l2t_out ": " __l2t_out
end

# Adds a line "LABEL: n".
[*, label:ptr, label_len:int | n:int] -> [*]
word __l2t_vint
    -rot __l2t_label __l2t_outi "\n" __l2t_out
end

# Adds a line "LABEL: "the string"".
[*, label:ptr, label_len:int, addr:ptr | len:int] -> [*]
word __l2t_vstr
    2swap __l2t_label __l2t_outq "\n" __l2t_out
end

# Whether a check of the running test failed.
[*] -> [* | bool]
word test-failed?
    __l2t_slot @ dup if 16 + @ 0 > else drop 0 end
end

# Ends the running test now (it passes unless a check failed).
[*] -> [*]
word abort-test
    __l2t_slot @ dup if 24 + 2 ! else drop end
    __l2t_leave
end
noreturn

# Ends the running test now, as skipped, with the reason.
[*, reason:ptr | reason_len:int] -> [*]
word skip-test
    __l2t_out
    __l2t_slot @ dup if 24 + 1 ! else drop end
    __l2t_leave
end
noreturn

# fail-test: a failed check with the message, then the test ends.
[*, msg:ptr, msg_len:int, loc:ptr, loc_len:int, expr:ptr | expr_len:int] -> [*]
word _l2t_fail_test
    let ma ml la ll ea el in
        __l2t_count_failed
        1 __l2t_childfail!
        la ll __l2t_rel __l2t_out ": " __l2t_out ma ml __l2t_out "\n" __l2t_out
    end
    abort-test
end
noreturn

# ---------------------------------------------------------------------------
#  Checks of integers
# ---------------------------------------------------------------------------

# assert=.
[*, actual:any, expected:any, loc:ptr, loc_len:int, expr:ptr | expr_len:int] -> [*]
word _l2t_eq
    let a e la ll ea el in
        a e == if __l2t_pass ret end
        la ll ea el "assert=" __l2t_failhead
        "expected" e as int __l2t_vint
        "actual" a as int __l2t_vint
    end
end

# assert!=.
[*, a:any, b:any, loc:ptr, loc_len:int, expr:ptr | expr_len:int] -> [*]
word _l2t_ne
    let a b la ll ea el in
        a b != if __l2t_pass ret end
        la ll ea el "assert!=" __l2t_failhead
        "    expected a value other than " __l2t_out b as int __l2t_outi "\n" __l2t_out
    end
end

# A comparison: passes when ok, else shows both sides.
[*, a:any, b:any, ok:bool, loc:ptr, loc_len:int, expr:ptr, expr_len:int, kind:ptr | kind_len:int] -> [*]
word __l2t_order
    let a b ok la ll ea el ka kl in
        ok if __l2t_pass ret end
        la ll ea el ka kl __l2t_failhead
        "left" a as int __l2t_vint
        "right" b as int __l2t_vint
    end
end

# assert<.
[*, a:any, b:any, loc:ptr, loc_len:int, expr:ptr | expr_len:int] -> [*]
word _l2t_lt
    let a b la ll ea el in
        a b a b < la ll ea el
    end
    "assert<" __l2t_order
end

# assert<=.
[*, a:any, b:any, loc:ptr, loc_len:int, expr:ptr | expr_len:int] -> [*]
word _l2t_le
    let a b la ll ea el in
        a b a b <= la ll ea el
    end
    "assert<=" __l2t_order
end

# assert>.
[*, a:any, b:any, loc:ptr, loc_len:int, expr:ptr | expr_len:int] -> [*]
word _l2t_gt
    let a b la ll ea el in
        a b a b > la ll ea el
    end
    "assert>" __l2t_order
end

# assert>=.
[*, a:any, b:any, loc:ptr, loc_len:int, expr:ptr | expr_len:int] -> [*]
word _l2t_ge
    let a b la ll ea el in
        a b a b >= la ll ea el
    end
    "assert>=" __l2t_order
end

# assert-true.
[*, flag:any, loc:ptr, loc_len:int, expr:ptr | expr_len:int] -> [*]
word _l2t_true
    let f la ll ea el in
        f if __l2t_pass ret end
        la ll ea el "assert-true" __l2t_failhead
        "    expected a true (nonzero) value, got 0\n" __l2t_out
    end
end

# assert-false.
[*, flag:any, loc:ptr, loc_len:int, expr:ptr | expr_len:int] -> [*]
word _l2t_false
    let f la ll ea el in
        f not if __l2t_pass ret end
        la ll ea el "assert-false" __l2t_failhead
        "    expected 0 (false), got " __l2t_out f __l2t_outi "\n" __l2t_out
    end
end

# assert-found.
[*, v:any, loc:ptr, loc_len:int, expr:ptr | expr_len:int] -> [* | v:any]
word _l2t_found
    let v la ll ea el in
        v if __l2t_pass v ret end
        la ll ea el "assert-found" __l2t_failhead
        "    expected something, found nothing (0)\n" __l2t_out
        abort-test
    end
end

# assert-in-range.
[*, int, lo:int, hi:int, loc:ptr, loc_len:int, expr:ptr | expr_len:int] -> [*]
word _l2t_range
    let x lo hi la ll ea el in
        x lo >= x hi <= and if __l2t_pass ret end
        la ll ea el "assert-in-range" __l2t_failhead
        "    expected " __l2t_out lo __l2t_outi " <= x <= " __l2t_out hi __l2t_outi
        ", got " __l2t_out x __l2t_outi "\n" __l2t_out
    end
end

# assert-float~.
[*, actual:float, expected:float, eps:float, loc:ptr, loc_len:int, expr:ptr | expr_len:int] -> [*]
word _l2t_feq
    let a e eps la ll ea el in
        # (equal values pass: inf and inf too, whose difference is NaN)
        a e f== if __l2t_pass ret end
        a e f- dup 0.0 f< if fneg end
        dup eps f< swap eps f== or if __l2t_pass ret end
        la ll ea el "assert-float~" __l2t_failhead
        "expected" __l2t_label e f>str __l2t_out
        " (within " __l2t_out eps f>str __l2t_out ")\n" __l2t_out
        "actual" __l2t_label a f>str __l2t_out "\n" __l2t_out
    end
end

# ---------------------------------------------------------------------------
#  Checks of strings and memory
# ---------------------------------------------------------------------------

# The index of the first byte where the strings differ (the shorter
# length when one is a prefix of the other).
[*, a:ptr, an:int, b:ptr | bn:int] -> [* | index:int]
word __l2t_mismatch
    let a an b bn in
        0
        while dup an bn min < do
            a over + u8@ b 2 pick + u8@ != if ret end
            1 +
        end
    end
end

# Whether the string holds a newline.
[*, addr:ptr | len:int] -> [* | bool]
word __l2t_has_nl
    10 index_of_byte 0 >=
end


# Adds a line of text as it is, control characters escaped, its first 200
# bytes.
[*, addr:ptr | len:int] -> [*]
word __l2t_outline
    let a n in
        0 while dup n 200 min < do
            a over + u8@
            dup 32 < over 127 == or if
                dup 9 == if drop "\\t" __l2t_out else "\\x" __l2t_out __l2t_outhex end
            else
                __l2t_outc
            end
            1 +
        end drop
        n 200 > if " ..." __l2t_out end
    end
end

# Adds a line of a diff: "    MARK text".
[*, addr:ptr, len:int, mark:ptr | mark_len:int] -> [*]
word __l2t_diffline
    "    " __l2t_out __l2t_out __l2t_outline "\n" __l2t_out
end

const L2T_CTX 3

# Adds the i-th edit's line.
[*, edits:ptr, i:int, el:ptr | al:ptr] -> [*]
word __l2t_show_at
    let ops i el al in
        ops i diff_index ops i diff_kind
        let l k in
            k DIFF_SAME == if el l strlist_get "  " __l2t_diffline ret end
            k DIFF_DEL == if el l strlist_get "- " __l2t_diffline ret end
            al l strlist_get "+ " __l2t_diffline
        end
    end
end

# Adds the edits, each run of more than 2 * L2T_CTX unchanged lines
# shortened to its first and last L2T_CTX (none at the ends).
[*, edits:ptr, el:ptr | al:ptr] -> [*]
word __l2t_show_edits
    2 pick diff_len -rot
    let ops nops el al in
        0
        while dup nops < do
            ops over diff_kind DIFF_SAME == if
                dup
                while dup nops < and-if ops over diff_kind DIFF_SAME == end do 1 + end
                let start stop in
                    stop start - L2T_CTX 2 * > if
                        start 0 != if
                            start while dup start L2T_CTX + < do
                                ops over el al __l2t_show_at 1 +
                            end drop
                        end
                        "    ...\n" __l2t_out
                        stop nops != if
                            stop L2T_CTX - while dup stop < do
                                ops over el al __l2t_show_at 1 +
                            end drop
                        end
                    else
                        start while dup stop < do
                            ops over el al __l2t_show_at 1 +
                        end drop
                    end
                    stop
                end
            else
                ops over el al __l2t_show_at
                1 +
            end
        end
        drop
    end
end

# Adds a line diff of two texts (- expected, + actual).
[*, actual:ptr, actual_len:int, expected:ptr | expected_len:int] -> [*]
word __l2t_linediff
    lines -rot lines                                # el al
    let el al in
        el strlist_len al strlist_len * 1000000 > if
            "    (the texts are too long for a line diff)\n" __l2t_out
        else
            el al diff_lines
            "    diff (- expected, + actual):\n" __l2t_out
            dup el al __l2t_show_edits
            diff_free
        end
        el strlist_free al strlist_free
    end
end

# Whether two texts have the same lines (they may differ in a final
# newline).
[*, a:ptr, an:int, b:ptr | bn:int] -> [* | bool]
word __l2t_lines_equal
    let a an b bn in
        an 0 > if a an + 1 - u8@ 10 == if -1 an+! end end
        bn 0 > if b bn + 1 - u8@ 10 == if -1 bn+! end end
        a an b bn streq
    end
end

# Adds "one" or "none": whether the text ends with a newline.
[*, addr:ptr | len:int] -> [*, addr:ptr | len:int]
word __l2t_ends_nl
    dup 0 > and-if 2dup + 1 - u8@ 10 == end
    if "one" else "none" end __l2t_out
end

# Adds how two strings differ: both, with a caret at the first
# difference, or a line diff when either has several lines.
[*, actual:ptr, actual_len:int, expected:ptr | expected_len:int] -> [*]
word __l2t_strdiff
    let a an e en in
        a an __l2t_has_nl e en __l2t_has_nl or if
            a an e en __l2t_lines_equal if
                "    the texts differ only in their final newline: expected " __l2t_out
                e en __l2t_ends_nl 2drop
                ", actual " __l2t_out
                a an __l2t_ends_nl 2drop
                "\n" __l2t_out
            else
                a an e en __l2t_linediff
            end
            ret
        end
        "expected" e en __l2t_vstr
        "actual" a an __l2t_vstr
        a an e en __l2t_mismatch
        dup L2T_SHOW < if
            15 0 while dup 3 pick < do
                en over > if e over + u8@ __l2t_escw else 1 end
                rot + swap 1 +
            end drop
            for 32 __l2t_outc end
            "^ at byte " __l2t_out __l2t_outi "\n" __l2t_out
        else
            drop
        end
    end
end

# assert-str=.
[*, actual:ptr, actual_len:int, expected:ptr, expected_len:int, loc:ptr, loc_len:int, expr:ptr | expr_len:int] -> [*]
word _l2t_streq
    let a an e en la ll ea el in
        a an e en streq if __l2t_pass ret end
        la ll ea el "assert-str=" __l2t_failhead
        a an e en __l2t_strdiff
    end
end

# assert-str!=.
[*, a:ptr, an:int, b:ptr, bn:int, loc:ptr, loc_len:int, expr:ptr | expr_len:int] -> [*]
word _l2t_strne
    let a an b bn la ll ea el in
        a an b bn streq not if __l2t_pass ret end
        la ll ea el "assert-str!=" __l2t_failhead
        "    expected a string other than " __l2t_out b bn __l2t_outq "\n" __l2t_out
    end
end

# A check of a string against another: passes when ok, else shows both.
[*, ok:bool, s:ptr, sn:int, p:ptr, pn:int, loc:ptr, loc_len:int, expr:ptr, expr_len:int, kind:ptr, kind_len:int, what:ptr | what_len:int] -> [*]
word __l2t_str2
    let ok s sn p pn la ll ea el ka kl wa wl in
        ok if __l2t_pass ret end
        la ll ea el ka kl __l2t_failhead
        "text" s sn __l2t_vstr
        wa wl p pn __l2t_vstr
    end
end

# assert-contains.
[*, text:ptr, text_len:int, part:ptr, part_len:int, loc:ptr, loc_len:int, expr:ptr | expr_len:int] -> [*]
word _l2t_contains
    let s sn p pn la ll ea el in
        s sn p pn index_of 0 >= s sn p pn la ll ea el
        "assert-contains" "part" __l2t_str2
    end
end

# assert-not-contains.
[*, text:ptr, text_len:int, part:ptr, part_len:int, loc:ptr, loc_len:int, expr:ptr | expr_len:int] -> [*]
word _l2t_not_contains
    let s sn p pn la ll ea el in
        s sn p pn index_of 0 < s sn p pn la ll ea el
        "assert-not-contains" "part" __l2t_str2
    end
end

# assert-starts-with.
[*, text:ptr, text_len:int, prefix:ptr, prefix_len:int, loc:ptr, loc_len:int, expr:ptr | expr_len:int] -> [*]
word _l2t_starts
    let s sn p pn la ll ea el in
        s sn p pn starts_with? s sn p pn la ll ea el
        "assert-starts-with" "prefix" __l2t_str2
    end
end

# assert-ends-with.
[*, text:ptr, text_len:int, suffix:ptr, suffix_len:int, loc:ptr, loc_len:int, expr:ptr | expr_len:int] -> [*]
word _l2t_ends
    let s sn p pn la ll ea el in
        s sn p pn ends_with? s sn p pn la ll ea el
        "assert-ends-with" "suffix" __l2t_str2
    end
end

# assert-match.
[*, text:ptr, text_len:int, pattern:ptr, pattern_len:int, loc:ptr, loc_len:int, expr:ptr | expr_len:int] -> [*]
word _l2t_match
    let s sn p pn la ll ea el in
        s sn p pn regex_matches? s sn p pn la ll ea el
        "assert-match" "pattern" __l2t_str2
    end
end

# Adds the bytes [from, to) as hex, separated by spaces.
[*, addr:ptr, from:int | to:int] -> [*]
word __l2t_outbytes
    let a f t in
        f while dup t < do
            dup f != if 32 __l2t_outc end
            a over + u8@ __l2t_outhex 1 +
        end drop
    end
end

# assert-mem=.
[*, actual:ptr, expected:ptr, len:int, loc:ptr, loc_len:int, expr:ptr | expr_len:int] -> [*]
word _l2t_memeq
    let a e n la ll ea el in
        a e n memeq if __l2t_pass ret end
        la ll ea el "assert-mem=" __l2t_failhead
        a n e n __l2t_mismatch
        let k in
            "    first difference at byte " __l2t_out k __l2t_outi
            " of " __l2t_out n __l2t_outi "\n" __l2t_out
            k 8 - 0 max dup 16 + n min
            let f t in
                "expected" __l2t_label e f t __l2t_outbytes "\n" __l2t_out
                "actual" __l2t_label a f t __l2t_outbytes "\n" __l2t_out
                "    (bytes " __l2t_out f __l2t_outi " to " __l2t_out t 1 - __l2t_outi ")\n" __l2t_out
            end
        end
    end
end

# ---------------------------------------------------------------------------
#  Output and child processes
# ---------------------------------------------------------------------------

# A new anonymous file (memfd_create), closed on exec.
[*] -> [* | fd:Fd]
word __l2t_memfd
    "l2t" drop 1 syscall.memfd_create
end

# The whole content of a file, from its start, as a new string (str_free
# frees it).
[* | fd:Fd] -> [*, addr:ptr | len:int]
word __l2t_slurp
    dup 0 0 syscall.lseek drop
    fd_read_all 0 < if "test.sl: cannot read back what a test wrote" die end
end

# Runs fn with the descriptor fd (1 or 2) sent to a new file, then pushes
# what fn wrote there.
[*, fn:ptr | fd:Fd] -> [*, addr:ptr | len:int]
word __l2t_capture
    __l2t_memfd
    over syscall.dup
    let fn fd m saved in
        m fd syscall.dup2 drop
        # (the fd is put back also when CODE ends the test, which then ends)
        fd 2 == if 1000 else 1 end __l2t_captures+!
        fn __l2t_call
        fd 2 == if -1000 else -1 end __l2t_captures+!
        saved fd syscall.dup2 drop
        saved syscall.close drop
        if m syscall.close drop __l2t_leave end
        m __l2t_slurp
        m syscall.close drop
    end
end

# assert-stdout / assert-stderr.
[*, expected:ptr, expected_len:int, fn:ptr, loc:ptr, loc_len:int, expr:ptr, expr_len:int, fd:Fd, kind:ptr | kind_len:int] -> [*]
word __l2t_out_is
    let e en fn la ll ea el fd ka kl in
        fn fd __l2t_capture
        2dup e en streq if str_free __l2t_pass ret end
        la ll ea el ka kl __l2t_failhead
        2dup e en __l2t_strdiff
        str_free
    end
end

# assert-stdout.
[*, expected:ptr, expected_len:int, fn:ptr, loc:ptr, loc_len:int, expr:ptr | expr_len:int] -> [*]
word _l2t_stdout_is 1 "assert-stdout" __l2t_out_is end

# assert-stderr.
[*, expected:ptr, expected_len:int, fn:ptr, loc:ptr, loc_len:int, expr:ptr | expr_len:int] -> [*]
word _l2t_stderr_is 2 "assert-stderr" __l2t_out_is end

# A shared anonymous mapping (seen by child processes too).
[* | size:int] -> [* | addr:ptr]
word __l2t_shared
    0 swap 3 33 -1 0 mmap dup as int 0 < if "no memory to share with the tests\n" ewrite_buf 1 exit end as ptr
end

# Waits for the child: its wait status.
[* | pid:Pid] -> [* | status:int]
word __l2t_wait
    let pid in
        0 __l2t_tmp!
        begin
            pid __l2t_tmp 0 0 syscall.wait4
            -4 != if break end
        again
        __l2t_tmp u32@
    end
end

global __l2t_prof       # the profiler's timer (an itimerval), as the runner has it

# Before a process is made: the profiler's timer read (all 0: none).
[*] -> [*]
word __l2t_timer
    __l2t_prof @ 0 == if 32 alloc __l2t_prof! end
    2 __l2t_prof @ syscall.getitimer drop
end

# In the process made, in a program built with --profile: the profiler's
# timer (ITIMER_PROF) set as the runner has it, for a process does not get
# it from the one that made it.
[*] -> [*]
word __l2t_profiled
    __l2t_prof @
    let t in
        t @ t 8 + @ bor 0 == if ret end
        t 16 + t @ ! t 24 + t 8 + @ !
        2 t 0 syscall.setitimer drop
    end
end

# Runs fn in a child process on a copy of the stack (its output
# captured): the wait status, whether fn returned, and what it wrote to
# stdout and stderr (new strings).
[* | fn:ptr] -> [*, status:int, returned:int, out:ptr, out_len:int, err:ptr | err_len:int]
word __l2t_forked
    __l2t_memfd __l2t_memfd 4096 __l2t_shared
    let fn ofd efd flag in
        flag 0 !
        __l2t_timer
        syscall.fork
        dup 0 == if
            drop __l2t_profiled
            1 9 0 0 0 syscall.prctl drop      # it does not outlive the test
            0 __l2t_slot!
            1 __l2t_forkchild! 0 __l2t_childfail!
            ofd 1 syscall.dup2 drop
            efd 2 syscall.dup2 drop
            fn call
            flag 1 !
            0 syscall.exit_group
        end
        __l2t_wait
        flag @
        ofd __l2t_slurp efd __l2t_slurp
        ofd syscall.close drop efd syscall.close drop
        flag 4096 munmap drop
    end
end

# A signal's name ("a signal" for an unknown number).
[* | sig:int] -> [*, addr:ptr | len:int]
word __l2t_signame
    signal_name dup 0 == if 2drop "a signal" end
end

# Adds how a child process ended.
[*, status:int | returned:int] -> [*]
word __l2t_how
    if drop "    the code returned normally\n" __l2t_out ret end
    dup 127 band 0 == if
        "    the code exited with status " __l2t_out 8 shr 255 band __l2t_outi "\n" __l2t_out
    else
        127 band "    the code was ended by signal " __l2t_out dup __l2t_outi
        " (" __l2t_out __l2t_signame __l2t_out ")\n" __l2t_out
    end
end

# Adds what a child process wrote, then frees it.
[*, out:ptr, out_len:int, err:ptr | err_len:int] -> [*]
word __l2t_child_out
    dup 0 > if "stderr" 2over __l2t_vstr end str_free
    dup 0 > if "stdout" 2over __l2t_vstr end str_free
end

# A child process ended as it should: what it wrote goes on to a capture
# around it (`"text" assert-stderr ( 3 assert-exits ( CODE ) )`), then away.
[*, out:ptr, out_len:int, err:ptr | err_len:int] -> [*]
word __l2t_child_passed
    let oa on xa xn in
        __l2t_captures @ 1000 % if 1 oa on write_all ignore end
        __l2t_captures @ 1000 / if 2 xa xn write_all ignore end
        oa on str_free xa xn str_free
    end
end

# assert-raises.
[*, fn:ptr, loc:ptr, loc_len:int, expr:ptr | expr_len:int] -> [*]
word _l2t_raises
    let fn la ll ea el in
        fn __l2t_forked
        let st rv oa on xa xn in
            rv not st 0 != and if
                oa on xa xn __l2t_child_passed __l2t_pass
            else
                la ll ea el "assert-raises" __l2t_failhead
                "    expected the code to fail (a signal or a nonzero exit status)\n" __l2t_out
                st rv __l2t_how
                oa on xa xn __l2t_child_out
            end
        end
    end
end

# assert-exits.
[*, code:int, fn:ptr, loc:ptr, loc_len:int, expr:ptr | expr_len:int] -> [*]
word _l2t_exits
    let code fn la ll ea el in
        fn __l2t_forked
        let st rv oa on xa xn in
            rv not st 127 band 0 == and st 8 shr 255 band code 255 band == and if
                oa on xa xn __l2t_child_passed __l2t_pass
            else
                la ll ea el "assert-exits" __l2t_failhead
                "    expected the code to exit with status " __l2t_out code __l2t_outi "\n" __l2t_out
                st rv __l2t_how
                oa on xa xn __l2t_child_out
            end
        end
    end
end

# assert-signal.
[*, sig:int, fn:ptr, loc:ptr, loc_len:int, expr:ptr | expr_len:int] -> [*]
word _l2t_signal
    let sig fn la ll ea el in
        fn __l2t_forked
        let st rv oa on xa xn in
            rv not st 127 band sig == and st 127 band 0 != and if
                oa on xa xn __l2t_child_passed __l2t_pass
            else
                la ll ea el "assert-signal" __l2t_failhead
                "    expected the code to be ended by signal " __l2t_out sig __l2t_outi
                " (" __l2t_out sig __l2t_signame __l2t_out ")\n" __l2t_out
                st rv __l2t_how
                oa on xa xn __l2t_child_out
            end
        end
    end
end

# The table of declared tests and their results.
struct L2tCase
    field name
    field name_len
    field suite
    field suite_len
    field file
    field file_len
    field line
    field flags
    field reason
    field reason_len
    field timeout
    field runs
    field body
    field arg
    field kind
    field be
    field ae
    field ba
    field aa
    field index
    field status
    field ns
    field msg
    field msg_len
    field out
    field out_len
    field err
    field err_len
    field checks
    field done
    field started
    field cases
end

# ---------------------------------------------------------------------------
#  Properties
# ---------------------------------------------------------------------------
#
# A generator is 4 cells: its kind, the smallest and largest value (or
# string length), and the value a failing input is shrunk towards.  The
# values of a case are 2 cells per generator (a string's address and
# length; a number in the first).

const L2T_GEN_INT 0
const L2T_GEN_BOOL 1
const L2T_GEN_STR 2

global __l2t_gens
global __l2t_ngens
global __l2t_vals
global __l2t_cand
global __l2t_pv
global __l2t_rng
global __l2t_tries
global __l2t_shrinks

# A new generator.
[*, kind:int, lo:int, hi:int | target:any] -> [* | gen:ptr]
word __l2t_gen
    let k lo hi t in
        32 halloc
        dup k ! dup 8 + lo ! dup 16 + hi ! dup 24 + t !
    end
end

# Integers from lo to hi (signed, both included), shrunk towards 0 (or the
# bound nearest to it).
[*, lo:int | hi:int] -> [* | own gen:ptr]
word gen-int
    2dup 0 -rot clamp
    let lo hi t in L2T_GEN_INT lo hi t __l2t_gen end
end

# 0 or 1, shrunk towards 0.
[*] -> [* | own gen:ptr]
word gen-bool L2T_GEN_BOOL 0 1 0 __l2t_gen end

# A printable ASCII character (32 to 126), shrunk towards 'a'.
[*] -> [* | own gen:ptr]
word gen-char L2T_GEN_INT 32 126 'a' __l2t_gen end

# A string of printable ASCII characters (two cells), its length from
# min_len to max_len, shrunk towards shorter strings of 'a's.
[*, min_len:int | max_len:int] -> [* | own gen:ptr]
word gen-string
    let lo hi in L2T_GEN_STR lo hi 0 __l2t_gen end
end

# The i-th generator of the running property.
[* | i:int] -> [* | gen:ptr]
word __l2t_gen@ 8 * 8 + __l2t_gens @ + @ end

# A random integer, one time in eight a bound or a value near 0.
[*, lo:int | hi:int] -> [* | int]
word __l2t_draw_int
    let lo hi in
        __l2t_rng @ 8 rng_below 0 == if
            __l2t_rng @ 5 rng_below
            dup 0 == if drop lo ret end
            dup 1 == if drop hi ret end
            2 - 1 - lo hi clamp ret
        end
        __l2t_rng @ lo hi rng_range
    end
end

# Draws the i-th value of a new case.
[* | i:int] -> [*]
word __l2t_draw
    dup __l2t_gen@ swap 16 * __l2t_vals @ +
    let g s in
        g @ L2T_GEN_STR == if
            __l2t_rng @ g 8 + @ g 16 + @ rng_range
            dup 1 + halloc
            0 while dup 3 pick < do
                2dup + __l2t_rng @ 32 126 rng_range u8!
                1 +
            end drop
            s swap ! s 8 + swap !
        else
            g 8 + @ g 16 + @ __l2t_draw_int s swap !
        end
    end
end

# Pushes the values of the case at __l2t_pv.
[*] -> [*, values ...]
word __l2t_push_vals
    __l2t_ngens @ for
        __l2t_ngens @ r@ -
        dup 16 * __l2t_pv @ + swap __l2t_gen@ @ L2T_GEN_STR == if
            dup @ swap 8 + @
        else
            @
        end
    end
end

# Counts a failure of the running test itself and starts its message with
# "FILE:LINE: " of the test.
[*] -> [*]
word __l2t_casefail
    __l2t_count_failed
    __l2t_cur@ dup L2tCase.file@ swap L2tCase.file_len@ __l2t_rel __l2t_out
    ":" __l2t_out __l2t_cur@ L2tCase.line@ __l2t_outi ": " __l2t_out
end

# Adds "N value" or "N values".
[* | n:int] -> [*]
word __l2t_cells
    dup __l2t_outi 1 == if " value" else " values" end __l2t_out
end

# Runs the property's body on a case: whether a check failed.  While
# quiet, the case leaves the counts of checks as they were.
[* | vals:any] -> [* | failed:bool]
word __l2t_case_fails
    __l2t_pv!
    depth __l2t_slot @ 8 + @ __l2t_slot @ 16 + @ __l2t_dtop 24 +
    let d0 p0 f0 s0 in
        __l2t_push_vals
        __l2t_cur@ L2tCase.body@ __l2t_call if
            # (ended early: the case's values are still there)
            depth d0 - for drop end
            # abort-test or skip-test end the test; fail-test fails the case
            __l2t_slot @ 16 + @ f0 > not if 0 __l2t_quiet! __l2t_leave end
            __l2t_slot @ 24 + 0 !
            0
        else
            depth d0 -
        end
        dup 0 < if
            neg
            let t in
                s0 __l2t_dtop!
                0 __l2t_quiet!
                __l2t_casefail "the property's body took " __l2t_out t __l2t_cells
                " it was not given\n    input: " __l2t_out
                __l2t_show_vals "\n" __l2t_out
                abort-test
            end
        end
        dup 0 > if
            __l2t_casefail "the property's body left " __l2t_out dup __l2t_cells
            " on the data stack\n" __l2t_out
            for drop end
        else
            drop
        end
        __l2t_slot @ 16 + @ f0 >
        __l2t_quiet @ if
            __l2t_slot @ 8 + p0 !
            __l2t_slot @ 16 + f0 !
        end
    end
end

# Tries the current case with value i replaced: when it fails too, it
# becomes the current case.
[*, i:int, v0:any | v1:any] -> [* | accepted:bool]
word __l2t_try
    let i v0 v1 in
        __l2t_tries @ 2000 > if 0 ret end
        __l2t_tries dup @ 1 + !
        __l2t_cand @ __l2t_vals @ __l2t_ngens @ 16 * memcpy 2drop
        __l2t_cand @ i 16 * + dup v0 ! 8 + v1 !
        __l2t_cand @ __l2t_case_fails and-if
            __l2t_vals @ __l2t_cand @ __l2t_ngens @ 16 * memcpy 2drop
            __l2t_shrinks dup @ 1 + !
            1
        end
    end
end

# Tries values nearer the target: the target, then half way, a quarter
# of the way, ... from the current value.
[* | i:int] -> [* | improved:bool]
word __l2t_shrink_int
    dup __l2t_gen@ 24 + @ over 16 * __l2t_vals @ + @
    let i t v in
        v t -
        begin
            dup 0 == if drop 0 ret end
            i v 2 pick - 0 __l2t_try if drop 1 ret end
            2 /
        again
    end
end

# How many values __l2t_shrink_near tries at either end.
const __L2T_NEAR 64

# Value i failed again when it came BY nearer to its target (step: the
# way there, 1 or -1, is down or up): tries BY times 2, 4, ... at once.
[*, i:int, step:int | by:int] -> [*]
word __l2t_shrink_by
    let i step by in
        i 16 * __l2t_vals @ + i __l2t_gen@ 24 + @
        let v t in
            by while dup v @ t - abs 2 / <= do 2 * end
            while dup by >= do
                dup v @ t - abs <= if
                    i v @ 2 pick step * - 0 __l2t_try drop
                end
                2 /
            end drop
        end
    end
end
wrapping

# Where halving finds no more: tries the values below the current one,
# then those from the target on, one by one, so that a check that fails
# for some values only (the odd ones) gets its smallest too.
[* | i:int] -> [* | improved:bool]
word __l2t_shrink_near
    dup __l2t_gen@ 24 + @ over 16 * __l2t_vals @ + @
    let i t v in
        v t < if -1 else 1 end v t - abs
        let step far in
            1 while dup far __L2T_NEAR min < do
                i v 2 pick step * - 0 __l2t_try if
                    i step rot __l2t_shrink_by 1 ret
                end
                1 +
            end drop
            1 while dup far __L2T_NEAR - __L2T_NEAR min <= do
                i over step * t + 0 __l2t_try if drop 1 ret end
                1 +
            end drop
        end
        0
    end
end
wrapping

# Tries shorter strings (the shortest allowed, half, one byte less at
# either end), then 'a' in place of each of the first 32 bytes.
[* | i:int] -> [* | improved:bool]
word __l2t_shrink_str
    dup __l2t_gen@ 8 + @ over 16 * __l2t_vals @ + dup @ swap 8 + @
    let i lo s n in
        n lo > if
            i s lo __l2t_try if 1 ret end
            n 2 / lo > if i s n 2 / __l2t_try if 1 ret end end
            i s n 1 - __l2t_try if 1 ret end
            i s 1 + n 1 - __l2t_try if 1 ret end
        end
        0 while dup n 32 min < do
            s over + u8@ 'a' != if
                n 1 + halloc s n memcpy drop
                dup 2 pick + 'a' u8!
                i swap n __l2t_try if drop 1 ret end
            end
            1 +
        end drop
        0
    end
end

# Makes one value of the failing case smaller; near: with
# __l2t_shrink_near, for the integers alone.
[* | near:bool] -> [* | improved:bool]
word __l2t_shrink_pass
    let near in
        0 while dup __l2t_ngens @ < do
            dup dup __l2t_gen@ @
            dup L2T_GEN_INT == if
                drop near if __l2t_shrink_near else __l2t_shrink_int end
            elif near if
                2drop 0
            elif L2T_GEN_STR == if
                __l2t_shrink_str
            else
                dup 16 * __l2t_vals @ + @ 0 != if 0 0 __l2t_try else drop 0 end
            end
            if drop 1 ret end
            1 +
        end drop
        0
    end
end

# Shrinks the failing case at __l2t_vals while some smaller one fails.
[*] -> [*]
word __l2t_shrink
    begin
        0 __l2t_shrink_pass not if
            1 __l2t_shrink_pass not if break end
        end
        __l2t_tries @ 2000 > if break end
    again
end

# Adds the values of the current case, separated by commas.
[*] -> [*]
word __l2t_show_vals
    0 while dup __l2t_ngens @ < do
        dup 0 > if ", " __l2t_out end
        dup 16 * __l2t_vals @ + over __l2t_gen@
        let s g in
            g @ L2T_GEN_STR == if s @ s 8 + @ __l2t_outq
            else s @ __l2t_outi end
        end
        1 +
    end drop
end

# Runs the property of the running test: up to its number of cases with
# random values; the first failing case is shrunk and reported (with the
# seed), then run again with its messages.
[*] -> [*]
word __l2t_property
    __l2t_cur@ L2tCase.arg@ call __l2t_gens!
    __l2t_gens @ @ __l2t_ngens!
    __l2t_ngens @ 16 * dup halloc __l2t_vals! halloc __l2t_cand!
    RNG_SIZE alloc
    __l2t_seed @ __l2t_cur@ L2tCase.index@ 1 + -7046029254386353131 * bxor
    xs64_init __l2t_rng!
    0 __l2t_tries! 0 __l2t_shrinks!
    __l2t_cur@ L2tCase.runs@ dup 0 <= if drop 100 end
    let runs in
        1 __l2t_quiet!
        0
        runs for
            1 +
            __l2t_ngens @ for __l2t_ngens @ r@ - __l2t_draw end
            __l2t_slot @ 40 + over !
            __l2t_vals @ __l2t_case_fails if
                __l2t_shrink
                0 __l2t_quiet!
                __l2t_casefail "property falsified after " __l2t_out dup __l2t_outi " of " __l2t_out
                runs __l2t_outi " cases (seed " __l2t_out __l2t_seed @ __l2t_outi
                ", shrunk in " __l2t_out __l2t_shrinks @ __l2t_outi " steps)\n    input: " __l2t_out
                __l2t_show_vals "\n" __l2t_out
                __l2t_vals @ __l2t_case_fails drop
                neg break
            end
        end
        0 __l2t_quiet!
        0 > if __l2t_pass end
    end
end
wrapping

# ---------------------------------------------------------------------------
#  Tests another file runs (_l2t-driven)
# ---------------------------------------------------------------------------

# How often the running test is to run its body (@runs, 100 without it).
[*] -> [* | n:int]
word _l2t_runs __l2t_cur@ L2tCase.runs@ dup 0 <= if drop 100 end end

# The run's seed (--seed, or a new one).
[*] -> [* | seed:int]
word _l2t_seed __l2t_seed @ end

# Adds text to the running test's messages.
[*, addr:ptr | len:int] -> [*]
word _l2t_say __l2t_out end

# Counts a failure of the running test and starts its message with
# "FILE:LINE: ".
[*] -> [*]
word _l2t_say_failed __l2t_casefail end

# A result slot for _l2t_child_run (a shared mapping).
[*] -> [* | slot:ptr]
word _l2t_slot_new L2T_SLOT_SIZE __l2t_shared end

[* | slot:ptr] -> [*]
word _l2t_slot_free L2T_SLOT_SIZE munmap drop end

# Ends the child of _l2t_child_run at once: its test is over.
[*] -> [*]
word _l2t_child_leave
    __l2t_slot @ dup if 1 ! else drop end
    0 syscall.exit_group drop
end

# Runs the test's body in a child process, after setup ([*] -> [*]) there:
# 0 when it passed, 1 when it failed (its messages are in the slot), 2 when
# it was skipped.  quiet: what it writes goes nowhere.
[*, body:ptr(... -> ...), setup:ptr(... -> ...), slot:ptr | quiet:bool] -> [* | how:int]
word _l2t_child_run
    let body setup slot quiet in
        slot L2T_SLOT_HDR memzero
        __l2t_timer
        syscall.fork
        dup 0 == if
            drop __l2t_profiled
            1 9 0 0 0 syscall.prctl drop      # it does not outlive the test
            quiet if
                "/dev/null" drop 1 0 syscall.open
                dup 1 syscall.dup2 drop dup 2 syscall.dup2 drop
                syscall.close drop
            end
            slot __l2t_slot!
            # (the fixtures have run in the test's process)
            __l2t_cur@
            dup 0 L2tCase.kind! dup 0 L2tCase.arg! dup body L2tCase.body!
            dup 0 L2tCase.be! dup 0 L2tCase.ae!
            setup call
            __l2t_exec
            0
ifdef __L2_CHECK_MEMORY
            _mc_at_exit
endif
            syscall.exit_group
        end
        dup 0 < if drop "test.sl: no process can be made" die end
        __l2t_wait
        let st in
            __l2t_slot @ 8 + dup @ slot 8 + @ + !
            slot @ 1 == slot 16 + @ 0 == and st 0 == CT or and if
                slot 24 + @ 1 == if 2 else 0 end ret
            end
            slot @ 1 != if
                __l2t_slot @ slot __l2t_slot!
                let own in
                    st 127 band 0 != if
                        "    the test crashed: signal " __l2t_out st 127 band dup __l2t_outi
                        " (" __l2t_out __l2t_signame __l2t_out ")\n" __l2t_out
                    else
                        "    the test exited with status " __l2t_out st 8 shr 255 band __l2t_outi
                        " before it ended\n" __l2t_out
                    end
                    own __l2t_slot!
                end
            elif slot 16 + @ 0 == if
                __l2t_slot @ slot __l2t_slot!
                "    the test uses memory wrongly (--check-memory's report is in its stderr)\n" __l2t_out
                __l2t_slot!
            end
            1
        end
    end
end

# The messages of a slot.
[* | slot:ptr] -> [*, addr:ptr | len:int]
word _l2t_slot_text dup L2T_SLOT_HDR + swap 32 + @ end

# ---------------------------------------------------------------------------
#  Running a test (in its own process)
# ---------------------------------------------------------------------------

# The test itself: its row's values and its body, or its property.
[*] -> [*]
word __l2t_main_body
    __l2t_cur@ L2tCase.kind@ 1 == if __l2t_property ret end
    __l2t_cur@ L2tCase.kind@ 2 == if __l2t_cur@ dup L2tCase.body@ swap L2tCase.arg@ call ret end
    __l2t_cur@ L2tCase.arg@ dup if call else drop end
    __l2t_cur@ L2tCase.body@ call
end

# Runs a test, its fixtures and the stack checks; the result goes to the
# slot at __l2t_slot.
[* | case:ptr] -> [*]
word __l2t_exec
    __l2t_cur!
    depth __l2t_rtop __l2t_dtop 16 +
    let d0 r0 s0 in
        __l2t_cur@ L2tCase.be@ dup if
            __l2t_call if __l2t_slot @ 1 ! ret end
        else drop end
        depth 0
        let d1 r1 in
            __l2t_rtop r1!
            &__l2t_main_body __l2t_call drop
            __l2t_rtop r1 - CT if drop 0 end dup 0 != if
                __l2t_casefail "the test changed the return stack by " __l2t_out
                8 / neg __l2t_outi " cells\n" __l2t_out
                __l2t_slot @ 1 ! ret
            end
            drop
            depth d0 < if
                depth neg d0 +
                let t in
                    s0 __l2t_dtop!
                    __l2t_casefail "the test took " __l2t_out t __l2t_cells
                    " from the data stack that it was not given\n" __l2t_out
                end
                __l2t_slot @ 1 ! ret
            end
            depth d1 -
            dup 0 < if
                __l2t_casefail "the test took " __l2t_out neg __l2t_cells
                " of before-each's (they are after-each's)\n" __l2t_out
                __l2t_slot @ 1 ! ret
            end
            dup 0 > if
                __l2t_casefail "the test left " __l2t_out dup __l2t_cells
                " on the data stack\n" __l2t_out
                for drop end
            else
                drop
            end
        end
        __l2t_cur@ L2tCase.ae@ dup if __l2t_call drop else drop end
        depth d0 - dup 0 != if
            __l2t_casefail "after-each changed the data stack by " __l2t_out __l2t_cells "\n" __l2t_out
        else
            drop
        end
    end
    __l2t_slot @ 1 !
end

# ---------------------------------------------------------------------------
#  The runner
# ---------------------------------------------------------------------------

const L2T_PASS 1
const L2T_FAIL 2
const L2T_SKIPPED 3
const L2T_XFAILED 4
const L2T_XPASSED 5
const L2T_TODOED 6

global __l2t_cases:L2tCase
global __l2t_ncases
global __l2t_sel
global __l2t_nsel
global __l2t_jobs
global __l2t_stop
global __l2t_listonly
global __l2t_verbosity
global __l2t_format
global __l2t_outfd
global __l2t_timeout
global __l2t_cputime
global __l2t_nofork
global __l2t_timing
global __l2t_color
global __l2t_slowest
global __l2t_showout
global __l2t_seed_given
global __l2t_pats
global __l2t_npats
global __l2t_rsb
global __l2t_t0
global __l2t_failed_any
global __l2t_stopping
global __l2t_dots
global __l2t_printed
global __l2t_running
global __l2t_jobtab
global __l2t_only
global __l2t_argi
global __l2t_av
global __l2t_ac
global __l2t_oa
global __l2t_on
global __l2t_va
global __l2t_vn
global __l2t_hasval
global __l2t_ran_fx
global __l2t_nran_fx
global __l2t_has_prop
global __l2t_wstatus
global __l2t_sigset
global __l2t_noset
global __l2t_progname
global __l2t_progname_len
sized_global __l2t_ts 16

# The i-th selected test.
[* | i:int] -> [* | case:ptr]
word __l2t_casesel 8 * __l2t_sel @ + @ end

# Adds to the report.
[*, addr:ptr | len:int] -> [*]
word __l2t_p __l2t_rsb @ -rot strbuf_append drop end

# Adds a byte to the report.
[* | byte:int] -> [*]
word __l2t_pc __l2t_rsb @ swap strbuf_append_char drop end

# Adds a signed decimal number to the report.
[* | n:int] -> [*]
word __l2t_pi __l2t_rsb @ swap strbuf_append_int drop end

# Writes the report so far.
[*] -> [*]
word __l2t_flush
    __l2t_outfd @ __l2t_rsb @ strbuf_str write_all ignore
    __l2t_rsb @ strbuf_reset drop
end

# An ANSI color (SGR code; 0 resets) when the report is in color.
[* | code:int] -> [*]
word __l2t_col
    __l2t_color @ 1 == if "\e[" __l2t_p __l2t_pi "m" __l2t_p else drop end
end

# Adds n as two digits.
[* | n:int] -> [*]
word __l2t_p2 dup 10 < if '0' __l2t_pc end __l2t_pi end

# Adds n as three digits.
[* | n:int] -> [*]
word __l2t_p3 dup 100 < if '0' __l2t_pc end __l2t_p2 end

# Adds a duration: "0.42ms", "12.30ms" or "1.23s".
[* | ns:int] -> [*]
word __l2t_pdur
    dup 1000000000 < if
        10000 / dup 100 / __l2t_pi '.' __l2t_pc 100 % __l2t_p2 "ms" __l2t_p
    else
        10000000 / dup 100 / __l2t_pi '.' __l2t_pc 100 % __l2t_p2 "s" __l2t_p
    end
end

# Adds a duration in milliseconds with three decimals (for JSON; 0 with
# --no-timing).
[* | ns:int] -> [*]
word __l2t_pms
    __l2t_timing @ not if drop 0 end
    1000 / dup 1000 / __l2t_pi '.' __l2t_pc 1000 % __l2t_p3
end

# Adds a duration in seconds with three decimals (for JUnit; 0 with
# --no-timing).
[* | ns:int] -> [*]
word __l2t_psec
    __l2t_timing @ not if drop 0 end
    1000000 / dup 1000 / __l2t_pi '.' __l2t_pc 1000 % __l2t_p3
end

# Adds a test's name: "SUITE/NAME", or "NAME" outside a suite.
[* | case:ptr] -> [*]
word __l2t_pid
    dup L2tCase.suite_len@ 0 > if
        dup L2tCase.suite@ over L2tCase.suite_len@ __l2t_p "/" __l2t_p
    end
    dup L2tCase.name@ swap L2tCase.name_len@ __l2t_p
end

# A test's name as a string (valid until the next call).
[* | case:ptr] -> [*, addr:ptr | len:int]
word __l2t_idstr
    __l2t_sb
    over L2tCase.suite_len@ 0 > if
        over L2tCase.suite@ 2 pick L2tCase.suite_len@ strbuf_append "/" strbuf_append
    end
    over L2tCase.name@ 2 pick L2tCase.name_len@ strbuf_append
    nip strbuf_str
end

# Adds "FILE:LINE" of a test.
[* | case:ptr] -> [*]
word __l2t_ploc
    dup L2tCase.file@ over L2tCase.file_len@ __l2t_rel __l2t_p
    ":" __l2t_p L2tCase.line@ __l2t_pi
end

# Copies what a test record pushed into the table of tests.
[*, prev:a, body:ptr, arg:any, kind:int, name:ptr, name_len:int, suite:ptr, suite_len:int, file:ptr, file_len:int, line:int, flags:int, reason:ptr, reason_len:int, timeout:int, runs:int, be:any, ae:any, ba:any, aa:any | index:int] -> [* | prev:a]
word __l2t_store
    let prev body arg kind na nl sa sl fa fl line flags ra rl tmo runs be ae ba aa idx in
        __l2t_cases@ idx L2tCase.size * +
        dup na L2tCase.name! dup nl L2tCase.name_len!
        dup sa L2tCase.suite! dup sl L2tCase.suite_len!
        dup fa L2tCase.file! dup fl L2tCase.file_len!
        dup line L2tCase.line! dup flags L2tCase.flags!
        dup ra L2tCase.reason! dup rl L2tCase.reason_len!
        dup tmo L2tCase.timeout! dup runs L2tCase.runs!
        dup body L2tCase.body! dup arg L2tCase.arg! dup kind L2tCase.kind!
        dup be L2tCase.be! dup ae L2tCase.ae!
        dup ba L2tCase.ba! dup aa L2tCase.aa!
        idx L2tCase.index!
        prev
    end
end

# Reads the test records, from the newest one, into the table of tests.
[* | rec:ptr] -> [*]
word __l2t_collect
    0 __l2t_ncases!
    dup 0 == if drop ret end
    call
    dup 1 + __l2t_ncases!
    __l2t_ncases @ L2tCase.size * alloc __l2t_cases!
    __l2t_store
    begin
        dup 0 == if drop break end
        call __l2t_store
    again
end

# Whether the patterns select a test (all do when there are none): a glob
# of its full name or of its name, or a part of its full name.
[* | case:ptr] -> [* | bool]
word __l2t_matches
    __l2t_npats @ 0 == if drop 1 ret end
    let c in
        0 while dup __l2t_npats @ < do
            dup 16 * __l2t_pats @ + dup @ swap 8 + @
            let pa pn in
                c __l2t_idstr pa pn glob_match?
                c dup L2tCase.name@ swap L2tCase.name_len@ pa pn glob_match? or
                c __l2t_idstr pa pn index_of 0 >= or
                if drop 1 ret end
            end
            1 +
        end
        drop 0
    end
end

# The selected tests, in the order of their declarations: those the
# patterns select, and of these only the @only ones when there are any.
[*] -> [*]
word __l2t_select
    __l2t_ncases @ 1 max 8 * alloc __l2t_sel!
    0 __l2t_nsel!
    0 __l2t_only!
    0 while dup __l2t_ncases @ < do
        dup L2tCase.size * __l2t_cases@ +
        dup __l2t_matches if
            dup L2tCase.flags@ L2T_ONLY band if 1 __l2t_only! end
            __l2t_sel @ __l2t_nsel @ 8 * + swap !
            __l2t_nsel dup @ 1 + !
        else
            drop
        end
        1 +
    end drop
    __l2t_only @ if
        0 0 while dup __l2t_nsel @ < do
            dup __l2t_casesel dup L2tCase.flags@ L2T_ONLY band if
                __l2t_sel @ 3 pick 8 * + swap ! swap 1 + swap
            else
                drop
            end
            1 +
        end drop
        __l2t_nsel @ over - __l2t_only!
        __l2t_nsel!
    end
end

# ---------------------------------------------------------------------------
#  The command line
# ---------------------------------------------------------------------------

# Prints the options.
[*] -> [*]
word __l2t_usage
    "usage: " write_buf __l2t_progname @ __l2t_progname_len @ write_buf
    " [options] [pattern ...]\n" write_buf
    "Runs the tests of this program, each in a process of its own, several at once.
A pattern selects the tests whose name (SUITE/NAME) or part of it matches it,
as a glob (* ? [...]) or as a part of the name.

options:
  -j, --jobs N         run N tests at once (default: the number of CPUs)
  -x, --stop-on-fail   start no more tests after the first failure
  --list               print the names of the selected tests and stop
  -v, --verbose        a line for each test (default: a character each)
  -q, --quiet          only the failures and the summary
  --format FORMAT      human (default), tap, json or junit
  --tap, --json, --junit
                       the same as --format tap, json, junit
  -o, --output FILE    write the report to FILE
  --timeout MS         a test's time limit in milliseconds (default 60000,
                       0: none; @timeout gives one test its own)
  --cpu-time           the time limits count the CPU time a test uses, so a
                       busy machine fails none; one that waits has five
                       times as long
  --seed N             the seed of the properties' random inputs
  --no-fork            run the tests in this process, one at a time (a
                       crash ends the run; no time limits)
  --no-timing          no durations in the report
  --slowest N          list the N slowest tests (default 5; 0: none)
  --show-output        show what passing tests wrote, too
  --color WHEN         auto (default), always or never; NO_COLOR is honored
  -h, --help           this help
Options in the environment variable L2TEST_OPTS come before the command line's.
An option with a / after its dashes (--/verbose, -/j 4) is commented out:
ignored, with its value.
" write_buf
end

# Whether the option being read is the string.
[*, addr:ptr | len:int] -> [* | bool]
word __l2t_is __l2t_oa @ __l2t_on @ streq end

# Reports a mistake on the command line and exits with status 2.
[*, msg:ptr | msg_len:int] -> [*]
word __l2t_bad_arg
    __l2t_progname @ __l2t_progname_len @ ewrite_buf ": " ewrite_buf
    ewrite_buf __l2t_oa @ __l2t_on @ ewrite_buf ecr
    2 exit
end

# The value of the option being read: after its "=", or the next argument.
[*] -> [*, addr:ptr | len:int]
word __l2t_value
    __l2t_hasval @ if __l2t_va @ __l2t_vn @ ret end
    __l2t_argi @ __l2t_ac @ >= if "a value is missing after " __l2t_bad_arg 0 0 ret end
    __l2t_argi @ __l2t_av@
    __l2t_argi dup @ 1 + !
end

# A number given on the command line.
[*, addr:ptr | len:int] -> [* | n:int]
word __l2t_int
    parse_int not if drop "a number is expected after " __l2t_bad_arg 0 end
end

# --format.
[*, addr:ptr | len:int] -> [*]
word __l2t_set_format
    2dup "human" streq if 2drop 0 __l2t_format! ret end
    2dup "tap" streq if 2drop 1 __l2t_format! ret end
    2dup "json" streq if 2drop 2 __l2t_format! ret end
    2dup "junit" streq if 2drop 3 __l2t_format! ret end
    2drop "the format is human, tap, json or junit: " __l2t_bad_arg
end

# --color.
[*, addr:ptr | len:int] -> [*]
word __l2t_set_color
    2dup "auto" streq if 2drop -1 __l2t_color! ret end
    2dup "always" streq if 2drop 1 __l2t_color! ret end
    2dup "never" streq if 2drop 0 __l2t_color! ret end
    2drop "--color is auto, always or never: " __l2t_bad_arg
end

# -o FILE: the report goes to the file.
[*, addr:ptr | len:int] -> [*]
word __l2t_set_output
    dup 1 + alloc dup >r -rot memcpy 2drop
    r> 577 420 syscall.open
    dup 0 < if drop "cannot write the file of " __l2t_bad_arg ret end
    __l2t_outfd!
end

# Adds a pattern.
[*, addr:ptr | len:int] -> [*]
word __l2t_add_pattern
    __l2t_npats @ 64 >= if 2drop ret end
    __l2t_pats @ __l2t_npats @ 16 * + tuck 8 + swap ! swap !
    __l2t_npats dup @ 1 + !
end

# Reads one argument.
[*, addr:ptr | len:int] -> [*]
word __l2t_opt
    0 __l2t_hasval!
    2dup __l2t_on! __l2t_oa!
    over u8@ '-' != over 1 <= or if __l2t_add_pattern ret end
    2dup "--" streq if 2drop ret end
    over 1 + u8@ '-' == if
        2dup '=' index_of_byte dup 0 > if
            1 __l2t_hasval!
            2 pick over + 1 + __l2t_va!
            2dup - 1 - __l2t_vn!
            # (the name: up to the '=')
            __l2t_on! 2drop
        else
            drop 2drop
        end
    else
        2drop
    end
    "-h" __l2t_is "--help" __l2t_is or if __l2t_usage 0 exit end
    "--list" __l2t_is if 1 __l2t_listonly! ret end
    "-x" __l2t_is "--stop-on-fail" __l2t_is or "--exitfirst" __l2t_is or if 1 __l2t_stop! ret end
    "-v" __l2t_is "--verbose" __l2t_is or if 2 __l2t_verbosity! ret end
    "-q" __l2t_is "--quiet" __l2t_is or if 0 __l2t_verbosity! ret end
    "--tap" __l2t_is if 1 __l2t_format! ret end
    "--json" __l2t_is if 2 __l2t_format! ret end
    "--junit" __l2t_is if 3 __l2t_format! ret end
    "--format" __l2t_is if __l2t_value __l2t_set_format ret end
    "-o" __l2t_is "--output" __l2t_is or if __l2t_value __l2t_set_output ret end
    "-j" __l2t_is "--jobs" __l2t_is or if __l2t_value __l2t_int __l2t_jobs! ret end
    "--timeout" __l2t_is if __l2t_value __l2t_int __l2t_timeout! ret end
    "--cpu-time" __l2t_is if 1 __l2t_cputime! ret end
    "--seed" __l2t_is if __l2t_value __l2t_int __l2t_seed! 1 __l2t_seed_given! ret end
    "--no-fork" __l2t_is if 1 __l2t_nofork! ret end
    "--no-timing" __l2t_is if 0 __l2t_timing! ret end
    "--slowest" __l2t_is if __l2t_value __l2t_int __l2t_slowest! ret end
    "--show-output" __l2t_is if 1 __l2t_showout! ret end
    "--color" __l2t_is if __l2t_value __l2t_set_color ret end
    "--no-color" __l2t_is if 0 __l2t_color! ret end
    __l2t_on @ 2 > and-if __l2t_oa @ __l2t_on @ "-j" starts_with? end if
        __l2t_oa @ 2 + __l2t_on @ 2 - __l2t_int __l2t_jobs! ret
    end
    "unknown option " __l2t_bad_arg
end

# The commented-out argument is an option that takes the next argument as
# its value.
[*, addr:ptr | len:int] -> [* | bool]
word __l2t_valued?
    let a n in
        a n is? ["--/format" | "-/o" | "--/output" | "-/j" | "--/jobs" | "--/timeout" | "--/seed" |
            "--/slowest" | "--/color"]
    end
end

const L2T_MAX_ARGS 256

# Reads the options: those in the environment variable L2TEST_OPTS
# (separated by spaces), then the command line's.
[*] -> [*]
word __l2t_args
    L2T_MAX_ARGS 16 * alloc __l2t_av!
    0 __l2t_ac!
    "L2TEST_OPTS" getenv if __l2t_split_args else 2drop end
    1 while dup argc < do dup argv@ dup strlen __l2t_av_add 1 + end drop
    0 __l2t_argi!
    begin
        __l2t_argi @ __l2t_ac @ >= if break end
        __l2t_argi @ __l2t_av@
        __l2t_argi dup @ 1 + !
        2dup arg_commented? if
            # (commented out: --/help is not --help; -/o FILE drops FILE too)
            __l2t_valued? __l2t_argi @ __l2t_ac @ < and if __l2t_argi dup @ 1 + ! end
        else
            __l2t_opt
        end
    again
    __l2t_jobs @ 1 < if cpu_count __l2t_jobs! end
end


# Adds an argument to read (up to L2T_MAX_ARGS).
[*, addr:ptr | len:int] -> [*]
word __l2t_av_add
    __l2t_ac @ L2T_MAX_ARGS >= if 2drop ret end
    __l2t_av @ __l2t_ac @ 16 * + tuck 8 + swap ! swap !
    __l2t_ac dup @ 1 + !
end

# The i-th argument to read.
[* | i:int] -> [*, addr:ptr | len:int]
word __l2t_av@ 16 * __l2t_av @ + dup @ swap 8 + @ end

# Adds the words of a text (separated by spaces and tabs) as arguments.
[*, addr:ptr | len:int] -> [*]
word __l2t_split_args
    let a n in
        0 0
        while dup n < do
            a over + u8@ is? [32 | 9] if
                2dup < if a 2 pick + over 3 pick - __l2t_av_add end
                nip dup 1 + swap
            end
            1 +
        end
        2dup < if a 2 pick + over 3 pick - __l2t_av_add end
        2drop
    end
end

# Whether an environment variable is set and not empty.
[*, name:ptr | name_len:int] -> [* | bool]
word __l2t_env_set?
    getenv if nip 0 > else 2drop 0 end
end

# The options' defaults and the runner's buffers.
[*] -> [*]
word __l2t_defaults
    4096 strbuf_new __l2t_rsb!
    1 __l2t_outfd!
    1 __l2t_verbosity!
    60000 __l2t_timeout!
    1 __l2t_timing!
    -1 __l2t_color!
    5 __l2t_slowest!
    cpu_count __l2t_jobs!
    64 16 * alloc __l2t_pats!
    512 8 * alloc __l2t_ran_fx!
    4096 alloc dup 4096 syscall.getcwd 0 > if
        dup __l2t_cwd! strlen __l2t_cwd_len!
    else
        drop
    end
    0 argv@ dup strlen
    2dup '/' last_index_of_byte 1 + dup >r - swap r> + swap
    __l2t_progname_len! __l2t_progname!
end

# ---------------------------------------------------------------------------
#  Reports
# ---------------------------------------------------------------------------

# Whether a result fails the run.
[* | status:int] -> [* | bool]
word __l2t_bad? is? [L2T_FAIL | L2T_XPASSED] end

# A result's tag.
[* | status:int] -> [*, addr:ptr | len:int]
word __l2t_tag
    match
        [1] => "PASS"
        [2] => "FAIL"
        [3] => "SKIP"
        [4] => "XFAIL"
        [5] => "XPASS"
        [6] => "TODO"
        [_] => "----"
    end
end

# A result's color.
[* | status:int] -> [* | sgr:int]
word __l2t_tagcol
    match
        [1] => 32
        [2 | 5] => 31
        [3 | 4] => 33
        [_] => 36
    end
end

# A result's name in the summary and in JSON.
[* | status:int] -> [*, addr:ptr | len:int]
word __l2t_word
    match
        [1] => "passed"
        [2] => "failed"
        [3] => "skipped"
        [4] => "xfailed"
        [5] => "xpassed"
        [6] => "todo"
        [_] => "not run"
    end
end

# Adds a text with the prefix before each line, and a final newline.
[*, addr:ptr, len:int, prefix:ptr | prefix_len:int] -> [*]
word __l2t_pindent
    let a n pa pn in
        n 0 == if ret end
        1
        0 while dup n < do
            swap if pa pn __l2t_p end
            a over + u8@ dup __l2t_pc 10 == swap 1 +
        end
        drop
        not if "\n" __l2t_p end
    end
end

# A test's character (or line, with -v) as it ends.
[* | case:ptr] -> [*]
word __l2t_human_one
    __l2t_verbosity @ 0 == if drop ret end
    dup L2tCase.status@
    let c s in
        __l2t_verbosity @ 1 == if
            s __l2t_tagcol __l2t_col
            s match
                [1] => '.' [2] => 'F' [3] => 's' [4] => 'x' [5] => 'X' [_] => 't'
            end
            __l2t_pc 0 __l2t_col
            __l2t_dots dup @ 1 + ! __l2t_dots @ 64 % 0 == if "\n" __l2t_p end
            ret
        end
        s __l2t_tagcol __l2t_col s __l2t_tag __l2t_p 0 __l2t_col
        s __l2t_tag nip 5 swap - 1 + for 32 __l2t_pc end
        c __l2t_pid
        __l2t_timing @ if
            "  " __l2t_p 2 __l2t_col "(" __l2t_p c L2tCase.ns@ __l2t_pdur ")" __l2t_p 0 __l2t_col
        end
        s is? [L2T_SKIPPED | L2T_XFAILED | L2T_TODOED] if
            c L2tCase.reason_len@ 0 > if
                ": " __l2t_p c L2tCase.reason@ c L2tCase.reason_len@ __l2t_p
            end
        end
        "\n" __l2t_p
    end
end

# A test's TAP line (and its YAML block when it failed).
[*, case:ptr | n:int] -> [*]
word __l2t_tap_one
    let c n in
        c L2tCase.status@
        let s in
            s is? [L2T_PASS | L2T_SKIPPED] if "ok " else "not ok " end __l2t_p
            n __l2t_pi " - " __l2t_p c __l2t_pid
            s L2T_SKIPPED == if
                " # SKIP" __l2t_p
                c L2tCase.reason_len@ 0 > if " " __l2t_p c L2tCase.reason@ c L2tCase.reason_len@ __l2t_p end
            end
            s is? [L2T_XFAILED | L2T_TODOED] c L2tCase.flags@ L2T_TODO band s L2T_PASS == and or if
                " # TODO" __l2t_p
                c L2tCase.reason_len@ 0 > if " " __l2t_p c L2tCase.reason@ c L2tCase.reason_len@ __l2t_p end
            end
            "\n" __l2t_p
            s __l2t_bad? if
                "  ---\n  at: " __l2t_p c __l2t_ploc "\n" __l2t_p
                __l2t_timing @ if "  duration_ms: " __l2t_p c L2tCase.ns@ __l2t_pms "\n" __l2t_p end
                c L2tCase.msg_len@ 0 > if
                    "  message: |\n" __l2t_p c L2tCase.msg@ c L2tCase.msg_len@ "    " __l2t_pindent
                end
                c L2tCase.out_len@ 0 > if
                    "  stdout: |\n" __l2t_p c L2tCase.out@ c L2tCase.out_len@ "    " __l2t_pindent
                end
                c L2tCase.err_len@ 0 > if
                    "  stderr: |\n" __l2t_p c L2tCase.err@ c L2tCase.err_len@ "    " __l2t_pindent
                end
                "  ...\n" __l2t_p
            end
        end
    end
end

# Reports the tests that ended, in their order, as far as all before them
# ended.
[*] -> [*]
word __l2t_flush_ready
    begin
        __l2t_printed @ __l2t_nsel @ >= if break end
        __l2t_printed @ __l2t_casesel
        dup L2tCase.done@ not if drop break end
        __l2t_printed dup @ 1 + !
        __l2t_format @ 0 == if __l2t_human_one else
            __l2t_format @ 1 == if __l2t_printed @ __l2t_tap_one else drop end
        end
    again
    __l2t_flush
end

# How many selected tests ended with the status.
[* | status:int] -> [* | n:int]
word __l2t_count
    0 0 while dup __l2t_nsel @ < do
        dup __l2t_casesel dup L2tCase.done@ swap L2tCase.status@ 4 pick == and
        if swap 1 + swap end
        1 +
    end
    drop nip
end

# How many selected tests ended.
[*] -> [* | n:int]
word __l2t_ndone
    0 0 while dup __l2t_nsel @ < do
        dup __l2t_casesel L2tCase.done@ if swap 1 + swap end
        1 +
    end
    drop
end

# Whether a selected test that ran is a property.
[*] -> [* | bool]
word __l2t_has_props
    0 while dup __l2t_nsel @ < do
        dup __l2t_casesel dup L2tCase.kind@ 0 != swap L2tCase.started@ and if drop 1 ret end
        1 +
    end
    drop 0
end

# A failed test's messages and output.
[* | case:ptr] -> [*]
word __l2t_details
    let c in
        "\n" __l2t_p
        c L2tCase.status@ dup __l2t_tagcol __l2t_col 1 __l2t_col __l2t_tag __l2t_p 0 __l2t_col
        " " __l2t_p c __l2t_pid " (" __l2t_p c __l2t_ploc ")\n" __l2t_p
        c L2tCase.msg@ c L2tCase.msg_len@ "  " __l2t_pindent
        c L2tCase.out_len@ 0 > if
            "  stdout:\n" __l2t_p c L2tCase.out@ c L2tCase.out_len@ "    " __l2t_pindent
        end
        c L2tCase.err_len@ 0 > if
            "  stderr:\n" __l2t_p c L2tCase.err@ c L2tCase.err_len@ "    " __l2t_pindent
        end
    end
end

# The slowest tests, slowest first.
[*] -> [*]
word __l2t_slowest_list
    __l2t_nsel @ 8 * alloc
    let order in
        0 while dup __l2t_nsel @ < do
            dup __l2t_casesel order 2 pick 8 * + swap ! 1 +
        end
        drop
        # a selection sort of the first N by duration
        0 while dup __l2t_slowest @ < over __l2t_nsel @ < and do
            dup dup 1 + while dup __l2t_nsel @ < do
                order over 8 * + @ L2tCase.ns@ order 3 pick 8 * + @ L2tCase.ns@ > if nip dup end
                1 +
            end
            drop
            order 2 pick 8 * + order 2 pick 8 * +
            2dup @ swap @ rot swap ! !
            drop
            1 +
        end
        drop
        "\nslowest:\n" __l2t_p
        0 while dup __l2t_slowest @ < over __l2t_nsel @ < and do
            order over 8 * + @
            dup L2tCase.started@ if
                "  " __l2t_p dup L2tCase.ns@ __l2t_pdur "  " __l2t_p __l2t_pid "\n" __l2t_p
            else
                drop
            end
            1 +
        end
        drop
        order __l2t_nsel @ 8 * free
    end
end

# The last line: how many tests ended how, and the time taken.
[*] -> [*]
word __l2t_summary
    __l2t_failed_any @ if 31 else 32 end __l2t_col 1 __l2t_col
    L2T_PASS __l2t_count __l2t_pi " passed" __l2t_p
    L2T_FAIL while dup L2T_TODOED <= do
        dup __l2t_count dup 0 > if
            ", " __l2t_p __l2t_pi " " __l2t_p dup __l2t_word __l2t_p
        else
            drop
        end
        1 +
    end
    drop
    __l2t_timing @ if " in " __l2t_p monotonic_ns __l2t_t0 @ - __l2t_pdur end
    0 __l2t_col
    __l2t_has_props if " (seed " __l2t_p __l2t_seed @ __l2t_pi ")" __l2t_p end
    "\n" __l2t_p
    __l2t_only @ if
        "@only: " __l2t_p __l2t_only @ __l2t_pi " other tests not run\n" __l2t_p
    end
    __l2t_nsel @ __l2t_ndone - dup 0 > if
        "stopped after a failure: " __l2t_p __l2t_pi " tests not run\n" __l2t_p
    else
        drop
    end
end

# The end of the human report: the failures, the slowest tests, the
# summary.
[*] -> [*]
word __l2t_human_end
    __l2t_verbosity @ 1 == __l2t_dots @ 64 % 0 != and if "\n" __l2t_p end
    0 while dup __l2t_nsel @ < do
        dup __l2t_casesel dup L2tCase.done@ if
            dup L2tCase.status@ __l2t_bad? __l2t_showout @ or if __l2t_details else drop end
        else
            drop
        end
        1 +
    end
    drop
    __l2t_timing @ __l2t_slowest @ 0 > and __l2t_nsel @ __l2t_slowest @ > and if
        __l2t_slowest_list
    end
    __l2t_failed_any @ __l2t_showout @ or __l2t_verbosity @ 2 == or if "\n" __l2t_p end
    __l2t_summary
end

# Adds a JSON string.
[*, addr:ptr | len:int] -> [*]
word __l2t_pj
    let a n in
        '"' __l2t_pc
        0 while dup n < do
            a over + u8@
            dup '"' == if drop "\\\"" __l2t_p else
                dup '\\' == if drop "\\\\" __l2t_p else
                    dup 10 == if drop "\\n" __l2t_p else
                        dup 9 == if drop "\\t" __l2t_p else
                            dup 13 == if drop "\\r" __l2t_p else
                                dup 32 < if
                                    "\\u00" __l2t_p dup 4 shr hex_char __l2t_pc 15 band hex_char __l2t_pc
                                else
                                    __l2t_pc
                                end
                            end
                        end
                    end
                end
            end
            1 +
        end
        drop
        '"' __l2t_pc
    end
end

# The JSON report.
[*] -> [*]
word __l2t_json_end
    "{\"tests\": [" __l2t_p
    0 0 while dup __l2t_nsel @ < do
        dup __l2t_casesel dup L2tCase.done@ if
            rot dup if "," __l2t_p end 1 + -rot
            let c in
                "\n  {\"id\": " __l2t_p c __l2t_idstr __l2t_pj
                ", \"name\": " __l2t_p c L2tCase.name@ c L2tCase.name_len@ __l2t_pj
                ", \"suite\": " __l2t_p c L2tCase.suite@ c L2tCase.suite_len@ __l2t_pj
                ", \"file\": " __l2t_p c L2tCase.file@ c L2tCase.file_len@ __l2t_rel __l2t_pj
                ", \"line\": " __l2t_p c L2tCase.line@ __l2t_pi
                ", \"status\": " __l2t_p c L2tCase.status@ __l2t_word __l2t_pj
                ", \"duration_ms\": " __l2t_p c L2tCase.ns@ __l2t_pms
                ", \"checks\": " __l2t_p c L2tCase.checks@ __l2t_pi
                c L2tCase.kind@ 0 != if ", \"cases\": " __l2t_p c L2tCase.cases@ __l2t_pi end
                ", \"message\": " __l2t_p c L2tCase.msg@ c L2tCase.msg_len@ __l2t_pj
                ", \"stdout\": " __l2t_p c L2tCase.out@ c L2tCase.out_len@ __l2t_pj
                ", \"stderr\": " __l2t_p c L2tCase.err@ c L2tCase.err_len@ __l2t_pj
                "}" __l2t_p
            end
        else
            drop
        end
        1 +
    end
    2drop
    "\n ],\n \"summary\": {\"total\": " __l2t_p __l2t_ndone __l2t_pi
    L2T_PASS while dup L2T_TODOED <= do
        ", " __l2t_p dup __l2t_word __l2t_pj ": " __l2t_p dup __l2t_count __l2t_pi
        1 +
    end
    drop
    ", \"not_run\": " __l2t_p __l2t_nsel @ __l2t_ndone - __l2t_pi
    ", \"duration_ms\": " __l2t_p monotonic_ns __l2t_t0 @ - __l2t_pms
    "},\n \"seed\": " __l2t_p __l2t_seed @ __l2t_pi
    ", \"jobs\": " __l2t_p __l2t_jobs @ __l2t_pi "}\n" __l2t_p
end

# Adds text escaped for XML (control characters other than tab and
# newline dropped).
[*, addr:ptr | len:int] -> [*]
word __l2t_px
    let a n in
        0 while dup n < do
            a over + u8@
            dup '&' == if drop "&amp;" __l2t_p else
                dup '<' == if drop "&lt;" __l2t_p else
                    dup '>' == if drop "&gt;" __l2t_p else
                        dup '"' == if drop "&quot;" __l2t_p else
                            dup 32 < over 9 != and over 10 != and if drop else __l2t_pc end
                        end
                    end
                end
            end
            1 +
        end
        drop
    end
end

# The first line of a text.
[*, addr:ptr | len:int] -> [*, addr:ptr | len:int]
word __l2t_firstline
    2dup 10 index_of_byte dup 0 >= if nip else drop end
end

# Whether two tests are in the same suite.
[*, a:ptr | b:ptr] -> [* | bool]
word __l2t_same_suite
    over L2tCase.suite@ 2 pick L2tCase.suite_len@
    2 pick L2tCase.suite@ 3 pick L2tCase.suite_len@ streq nip nip
end

# A <testcase> element.
[* | case:ptr] -> [*]
word __l2t_junit_case
    let c in
        "    <testcase classname=\"" __l2t_p
        c L2tCase.suite_len@ 0 > if c L2tCase.suite@ c L2tCase.suite_len@ else __l2t_progname @ __l2t_progname_len @ end __l2t_px
        "\" name=\"" __l2t_p c L2tCase.name@ c L2tCase.name_len@ __l2t_px
        "\" file=\"" __l2t_p c L2tCase.file@ c L2tCase.file_len@ __l2t_rel __l2t_px
        "\" line=\"" __l2t_p c L2tCase.line@ __l2t_pi
        "\" time=\"" __l2t_p c L2tCase.ns@ __l2t_psec "\">\n" __l2t_p
        c L2tCase.status@
        dup __l2t_bad? if
            "      <failure message=\"" __l2t_p
            dup L2T_XPASSED == if "the test passed, but it is marked @xfail" else
                c L2tCase.msg@ c L2tCase.msg_len@ __l2t_firstline
            end
            __l2t_px "\">" __l2t_p
            c L2tCase.msg@ c L2tCase.msg_len@ __l2t_px "</failure>\n" __l2t_p
        else
            dup L2T_PASS != if
                "      <skipped message=\"" __l2t_p
                dup __l2t_word __l2t_px
                c L2tCase.reason_len@ 0 > if ": " __l2t_p c L2tCase.reason@ c L2tCase.reason_len@ __l2t_px end
                "\"/>\n" __l2t_p
            end
        end
        drop
        c L2tCase.out_len@ 0 > if
            "      <system-out>" __l2t_p c L2tCase.out@ c L2tCase.out_len@ __l2t_px "</system-out>\n" __l2t_p
        end
        c L2tCase.err_len@ 0 > if
            "      <system-err>" __l2t_p c L2tCase.err@ c L2tCase.err_len@ __l2t_px "</system-err>\n" __l2t_p
        end
        "    </testcase>\n" __l2t_p
    end
end

# Whether the i-th selected test is the first ended one of its suite.
[* | i:int] -> [* | bool]
word __l2t_suite_first?
    dup __l2t_casesel
    let i c in
        0 while dup i < do
            dup __l2t_casesel dup L2tCase.done@ swap c __l2t_same_suite and if drop 0 ret end
            1 +
        end
        drop 1
    end
end

# The JUnit XML report: a <testsuite> per suite.
[*] -> [*]
word __l2t_junit_end
    "<?xml version=\"1.0\" encoding=\"UTF-8\"?>\n<testsuites name=\"" __l2t_p
    __l2t_progname @ __l2t_progname_len @ __l2t_px
    "\" tests=\"" __l2t_p __l2t_ndone __l2t_pi
    "\" failures=\"" __l2t_p L2T_FAIL __l2t_count L2T_XPASSED __l2t_count + __l2t_pi
    "\" skipped=\"" __l2t_p L2T_SKIPPED __l2t_count L2T_XFAILED __l2t_count + L2T_TODOED __l2t_count + __l2t_pi
    "\" time=\"" __l2t_p monotonic_ns __l2t_t0 @ - __l2t_psec "\">\n" __l2t_p
    0 while dup __l2t_nsel @ < do
        dup __l2t_casesel L2tCase.done@ if
            dup __l2t_suite_first? if
                dup __l2t_casesel
                let first in
                    0 0 0 0
                    let nt nf ns t_ in
                        0 while dup __l2t_nsel @ < do
                            dup __l2t_casesel dup L2tCase.done@ over first __l2t_same_suite and if
                                1 nt+!
                                dup L2tCase.ns@ t_+!
                                L2tCase.status@ dup __l2t_bad? if 1 nf+! end
                                dup L2T_PASS != swap __l2t_bad? not and if 1 ns+! end
                            else
                                drop
                            end
                            1 +
                        end
                        drop
                        "  <testsuite name=\"" __l2t_p
                        first L2tCase.suite_len@ 0 > if first L2tCase.suite@ first L2tCase.suite_len@ else __l2t_progname @ __l2t_progname_len @ end __l2t_px
                        "\" tests=\"" __l2t_p nt __l2t_pi
                        "\" failures=\"" __l2t_p nf __l2t_pi
                        "\" errors=\"0\" skipped=\"" __l2t_p ns __l2t_pi
                        "\" time=\"" __l2t_p t_ __l2t_psec "\">\n" __l2t_p
                        0 while dup __l2t_nsel @ < do
                            dup __l2t_casesel dup L2tCase.done@ over first __l2t_same_suite and if
                                __l2t_junit_case
                            else
                                drop
                            end
                            1 +
                        end
                        drop
                        "  </testsuite>\n" __l2t_p
                    end
                end
            end
        end
        1 +
    end
    drop
    "</testsuites>\n" __l2t_p
end

# --list: the selected tests' names.
[*] -> [*]
word __l2t_list
    0 while dup __l2t_nsel @ < do
        dup __l2t_casesel __l2t_pid "\n" __l2t_p
        1 +
    end
    drop
    __l2t_flush
end

# Decides on color: never with NO_COLOR, TERM=dumb, a report that is not
# for a person, or one that is not written to a terminal.
[*] -> [*]
word __l2t_color_auto
    __l2t_color @ 0 >= if ret end
    0 __l2t_color!
    __l2t_format @ 0 != if ret end
    __l2t_outfd @ term_color? __l2t_color!
end

# ---------------------------------------------------------------------------
#  Running the tests
# ---------------------------------------------------------------------------
#
# A job is a running test: 8 cells.
#   [job +  0]  its process id (0: the job is free)
#   [job +  8]  the test
#   [job + 16]  when it started (monotonic ns)
#   [job + 24]  when its time is up
#   [job + 32]  the file of its stdout
#   [job + 40]  the file of its stderr
#   [job + 48]  its result slot
#   [job + 56]  1 when it was stopped for its time

# The i-th job.
[* | i:int] -> [* | job:ptr]
word __l2t_job 64 * __l2t_jobtab @ + end

# A job not in use.
[*] -> [* | job:ptr]
word __l2t_free_job
    0 while dup __l2t_jobs @ < do
        dup __l2t_job @ 0 == if __l2t_job ret end
        1 +
    end
    drop 0
end

# The job of a process, or 0.
[* | pid:Pid] -> [* | job:ptr]
word __l2t_by_pid
    0 while dup __l2t_jobs @ < do
        dup __l2t_job @ 2 pick == if nip __l2t_job ret end
        1 +
    end
    2drop 0
end

# Blocks (how 0) or unblocks (1) SIGCHLD.
[* | how:int] -> [*]
word __l2t_sigblock
    65536 __l2t_sigset!
    __l2t_sigset 0 8 syscall.rt_sigprocmask drop
end

# Waits for a child process to end, at most ns nanoseconds.
[* | ns:int] -> [*]
word __l2t_sigwait
    dup 1000000000 / __l2t_ts!
    1000000000 % __l2t_ts 8 + swap !
    65536 __l2t_sigset!
    __l2t_sigset 0 __l2t_ts 8 syscall.rt_sigtimedwait drop
end

# In the test's new process: runs the test, its output in the job's files
# and its result in the job's slot, then exits.
[*, case:ptr | job:ptr] -> [*]
word __l2t_child
    let c j in
        2 __l2t_noset 0 8 syscall.rt_sigprocmask drop
        0 0 syscall.setpgid drop
        # (in a group of its own a signal to the runner's does not end it: it
        # does not outlive the runner)
        1 9 0 0 0 syscall.prctl drop
        "/dev/null" drop 0 0 syscall.open
        dup 0 >= if dup 0 syscall.dup2 drop syscall.close drop else drop end
        j 32 + @ 1 syscall.dup2 drop
        j 40 + @ 2 syscall.dup2 drop
        j 48 + @ __l2t_slot!
        c __l2t_exec
        0
ifdef __L2_CHECK_MEMORY
        # (an error it reported, or finds now, fails the test)
        _mc_at_exit
endif
        syscall.exit_group drop
    end
end

# A test's time limit (0 or less: none).
[* | case:ptr] -> [* | ms:int]
word __l2t_limit L2tCase.timeout@ dup 0 == if drop __l2t_timeout @ end end

# Gets a job ready for a test.
[*, case:ptr | job:ptr] -> [*]
word __l2t_prepare
    let c j in
        c 1 L2tCase.started!
        j 48 + @ L2T_SLOT_HDR memzero
        __l2t_memfd j 32 + swap !
        __l2t_memfd j 40 + swap !
        j 8 + c !
        j 56 + 0 !
        monotonic_ns j 16 + swap !
        c __l2t_limit
        dup 0 > if 1000000 * j 16 + @ + else drop 9223372036854775807 end
        j 24 + swap !
    end
end

# Starts a test in a new process.
[* | case:ptr] -> [*]
word __l2t_start
    __l2t_free_job
    let c j in
        c j __l2t_prepare
        __l2t_timer
        syscall.fork
        dup 0 == if drop __l2t_profiled c j __l2t_child 0 end
        dup 0 < if
            drop
            j 32 + @ syscall.close drop j 40 + @ syscall.close drop
            c L2T_FAIL L2tCase.status!
            "the runner could not start a process for the test"
            c swap L2tCase.msg_len! c swap L2tCase.msg!
            c 1 L2tCase.done!
            1 __l2t_failed_any!
            ret
        end
        dup dup syscall.setpgid drop
        j swap !
        __l2t_running dup @ 1 + !
    end
end

# Adds "FILE:LINE: " of a test to a string buffer.
[*, sb:ptr | case:ptr] -> [* | sb:ptr]
word __l2t_sbloc
    let c in
        c L2tCase.file@ c L2tCase.file_len@ __l2t_rel strbuf_append
        ":" strbuf_append c L2tCase.line@ strbuf_append_int ": " strbuf_append
    end
end

# Whether a fixture of the runner already ran.
[* | fn:ptr] -> [* | bool]
word __l2t_fx_ran?
    0 while dup __l2t_nran_fx @ < do
        dup 8 * __l2t_ran_fx @ + @ 2 pick == if 2drop 1 ret end
        1 +
    end
    2drop 0
end

# Runs a fixture of the runner (before-all, after-all) once.
[* | fn:ptr] -> [*]
word __l2t_fx_run
    dup __l2t_fx_ran? if drop ret end
    __l2t_nran_fx @ 512 < if
        dup __l2t_ran_fx @ __l2t_nran_fx @ 8 * + swap !
        __l2t_nran_fx dup @ 1 + !
    end
    # (its checks count in a slot of its own: one that fails fails the run)
    __l2t_fxslot @ 0 == if L2T_SLOT_SIZE halloc __l2t_fxslot! end
    __l2t_fxslot @ L2T_SLOT_HDR memzero
    __l2t_fxslot @ __l2t_slot!
    depth >r __l2t_call drop
    depth r> - dup 0 > if for drop end else drop end
    0 __l2t_slot!
    __l2t_fxslot @ 16 + @ 0 > if
        1 __l2t_failed_any!
        "FAIL a check of a before-all or after-all\n" ewrite_buf
        __l2t_fxslot @ L2T_SLOT_HDR + __l2t_fxslot @ 32 + @ ewrite_buf
    end
end

# Runs the test's after-all when every selected test of it is done.
[* | case:ptr] -> [*]
word __l2t_after_all?
    L2tCase.aa@ dup 0 == if drop ret end
    0 while dup __l2t_nsel @ < do
        dup __l2t_casesel dup L2tCase.aa@ 3 pick == swap L2tCase.done@ not and if
            2drop ret
        end
        1 +
    end
    drop __l2t_fx_run
end

# Runs the after-all of every suite that started and did not get it (the
# run stopped early).
[*] -> [*]
word __l2t_after_all_rest
    0 while dup __l2t_nsel @ < do
        dup __l2t_casesel dup L2tCase.started@ if
            L2tCase.aa@ dup if __l2t_fx_run else drop end
        else
            drop
        end
        1 +
    end
    drop
end

# A test's process ended with the wait status: its result.
[*, job:ptr | status:int] -> [*]
word __l2t_complete
    let j st in
        j 8 + @ j 48 + @
        let c shm in
            c monotonic_ns j 16 + @ - L2tCase.ns!
            j 32 + @ __l2t_slurp c swap L2tCase.out_len! c swap L2tCase.out!
            j 40 + @ __l2t_slurp c swap L2tCase.err_len! c swap L2tCase.err!
            j 32 + @ syscall.close drop
            j 40 + @ syscall.close drop
            c shm 8 + @ shm 16 + @ + L2tCase.checks!
            c shm 40 + @ L2tCase.cases!
            256 strbuf_new shm L2T_SLOT_HDR + shm 32 + @ strbuf_append
            L2T_FAIL
            let sb s in
                j 56 + @ if
                    c __l2t_limit
                    let ms in
                        sb c __l2t_sbloc
                        j 56 + @ 2 == if
                            "the test had not ended after " strbuf_append ms PROCESS_WAITS * strbuf_append_int
                            " ms, most of them spent waiting (its time limit is " strbuf_append ms strbuf_append_int " ms)\n" strbuf_append
                        elif j 56 + @ 3 == if
                            "the test took far longer than its time limit of " strbuf_append ms strbuf_append_int " ms\n" strbuf_append
                        else
                            "the test ran past its time limit of " strbuf_append ms strbuf_append_int " ms\n" strbuf_append
                        end
                        drop
                    end
                else
                    shm @ 1 == if
                        # (skip-test after a failed check: a failure)
                        shm 24 + @ 1 == shm 16 + @ 0 == and if
                            L2T_SKIPPED s!
                        elif shm 16 + @ 0 == st 0 != and if
                            # (__l2t_child: --check-memory's last checks)
                            sb c __l2t_sbloc "the test uses memory wrongly (--check-memory's report is in its stderr)\n" strbuf_append drop
                        else
                            shm 16 + @ 0 == if L2T_PASS s! end
                        end
                    else
                        st 127 band 0 != if
                            sb c __l2t_sbloc "the test crashed: signal " strbuf_append
                            st 127 band strbuf_append_int " (" strbuf_append
                            st 127 band __l2t_signame strbuf_append ")\n" strbuf_append drop
                        else
                            sb c __l2t_sbloc "the test exited with status " strbuf_append
                            st 8 shr 255 band strbuf_append_int " before it ended\n" strbuf_append drop
                        end
                    end
                end
                c L2tCase.flags@ L2T_XFAIL band if
                    s L2T_FAIL == if L2T_XFAILED s! else
                        s L2T_PASS == if
                            L2T_XPASSED s!
                            sb c __l2t_sbloc "the test passed, but it is marked @xfail\n" strbuf_append drop
                        end
                    end
                end
                c L2tCase.flags@ L2T_TODO band s L2T_FAIL == and if L2T_TODOED s! end
                c s L2tCase.status!
                sb strbuf_detach c swap L2tCase.msg_len! c swap L2tCase.msg!
                s L2T_SKIPPED == c L2tCase.reason_len@ 0 == and if
                    c dup L2tCase.msg@ L2tCase.reason!
                    c dup L2tCase.msg_len@ L2tCase.reason_len!
                end
                s __l2t_bad? if
                    1 __l2t_failed_any!
                    __l2t_stop @ if 1 __l2t_stopping! end
                end
            end
            c 1 L2tCase.done!
            j 0 !
            __l2t_running dup @ 1 - !
            c __l2t_after_all?
        end
    end
end

# Takes the results of the tests whose processes ended: how many.
[*] -> [* | n:int]
word __l2t_reap
    0
    begin
        -1 __l2t_wstatus 1 0 syscall.wait4
        dup 0 <= if drop break end
        __l2t_wstatus u32@
        swap __l2t_by_pid dup if swap __l2t_complete else 2drop end
        1 +
    again
end

# A test's time is up: 1.  With --cpu-time WHY is process_late's; for 0 the
# time to look again is set.
[*, job:ptr | now:int] -> [* | why:int]
word __l2t_past
    __l2t_cputime @ not if 2drop 1 ret end
    let jb now in
        jb @ jb 8 + @ __l2t_limit jb 16 + @ process_late
        1000000 * now + jb 24 + swap !
    end
end

# Waits until a test's process ends or one runs past its time, which is
# then killed (with the processes it started).
[*] -> [*]
word __l2t_wait_some
    monotonic_ns
    let now in
        1000000000
        0 while dup __l2t_jobs @ < do
            dup __l2t_job
            let jb in
                jb @ 0 != jb 56 + @ 0 == and if
                    jb 24 + @ now - rot min swap
                end
            end
            1 +
        end
        drop
        1000 max __l2t_sigwait
    end
    monotonic_ns
    let now in
        0 while dup __l2t_jobs @ < do
            dup __l2t_job
            let jb in
                jb @ 0 != jb 56 + @ 0 == and jb 24 + @ now <= and if
                    jb now __l2t_past
                    let why in
                        why if jb @ neg 9 syscall.kill drop jb 56 + why ! end
                    end
                end
            end
            1 +
        end
        drop
    end
end

# A test marked @skip: not run.
[* | case:ptr] -> [*]
word __l2t_skip_case
    dup L2T_SKIPPED L2tCase.status!
    dup dup L2tCase.reason@ L2tCase.msg!
    dup dup L2tCase.reason_len@ L2tCase.msg_len!
    1 L2tCase.done!
end

# Runs a test in this process (--no-fork), its output captured.  The test
# runs above 64 cells of its own, so one that takes values it was not given
# (it fails) takes them and not the runner's.
[* | case:ptr] -> [*]
word __l2t_inproc
    0 __l2t_job
    let c j in
        c j __l2t_prepare
        1 syscall.dup 2 syscall.dup
        let s1 s2 in
            j 32 + @ 1 syscall.dup2 drop
            j 40 + @ 2 syscall.dup2 drop
            j 48 + @ __l2t_slot!
            depth
            let d in
                64 for 0 end
                c __l2t_exec
                depth d - for drop end
            end
            0 __l2t_slot!
            s1 1 syscall.dup2 drop s2 2 syscall.dup2 drop
            s1 syscall.close drop s2 syscall.close drop
        end
        __l2t_running dup @ 1 + !
        j 0 __l2t_complete
    end
end

# Runs the selected tests, up to __l2t_jobs at once.
[*] -> [*]
word __l2t_run_all
    __l2t_jobs @ 64 * alloc __l2t_jobtab!
    __l2t_nofork @ if 1 __l2t_jobs! end
    0 while dup __l2t_jobs @ < do
        L2T_SLOT_SIZE __l2t_shared over __l2t_job 48 + swap !
        1 +
    end
    drop
    __l2t_nofork @ if
        0 while dup __l2t_nsel @ < __l2t_stopping @ not and do
            dup __l2t_casesel
            dup L2tCase.flags@ L2T_SKIP band if
                __l2t_skip_case
            else
                dup L2tCase.ba@ dup if __l2t_fx_run else drop end
                __l2t_inproc
            end
            __l2t_flush_ready
            1 +
        end
        drop
        __l2t_after_all_rest
        ret
    end
    0 __l2t_sigblock
    0
    begin
        begin
            __l2t_stopping @ if break end
            dup __l2t_nsel @ >= if break end
            __l2t_running @ __l2t_jobs @ >= if break end
            dup __l2t_casesel
            dup L2tCase.flags@ L2T_SKIP band if
                __l2t_skip_case
            else
                dup L2tCase.ba@ dup if __l2t_fx_run else drop end
                __l2t_start
            end
            1 +
            __l2t_flush_ready
        again
        __l2t_running @ 0 == if break end
        __l2t_reap 0 == if __l2t_wait_some end
        __l2t_flush_ready
    again
    drop
    1 __l2t_sigblock
    __l2t_after_all_rest
end

# The runner, given the newest test record: reads the command line, runs
# the selected tests and reports; the exit status is 1 when a test failed,
# 2 for a bad command line.
[* | rec:ptr] -> [* | status:int]
word __l2t_main
    __l2t_defaults
    __l2t_args
    __l2t_collect
    __l2t_select
    __l2t_listonly @ if __l2t_list 0 ret end
    __l2t_nsel @ 0 == __l2t_npats @ 0 > and if
        "no test matches the patterns\n" ewrite_buf 1 ret
    end
    __l2t_seed_given @ not if rng_entropy 2147483647 band __l2t_seed! end
    __l2t_color_auto
    monotonic_ns __l2t_t0!
    __l2t_format @ 1 == if "TAP version 13\n" __l2t_p __l2t_flush end
    __l2t_run_all
    __l2t_flush_ready
    __l2t_format @ 0 == if __l2t_human_end end
    __l2t_format @ 1 == if
        "1.." __l2t_p __l2t_ndone __l2t_pi "\n" __l2t_p
    end
    __l2t_format @ 2 == if __l2t_json_end end
    __l2t_format @ 3 == if __l2t_junit_end end
    __l2t_flush
    __l2t_failed_any @ if 1 else 0 end
end
