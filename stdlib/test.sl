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
#   l2c tests.sl -o tests && ./tests              # every test, a process each, in parallel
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
# Modifiers, written before `test` (or test-each, property):
#   @skip ["REASON"]  @xfail ["REASON"]  @todo ["REASON"]  @only
#   @timeout MS       @runs N (a property's cases)
#
# Checks (they record a failure with the file and line and go on; a test
# fails when one of its checks failed):
#   a b assert=   assert!=  assert<  assert<=  assert>  assert>=
#   flag assert-true   flag assert-false   x lo hi assert-in-range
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
# them.  The code of assert-raises, assert-exits and assert-signal runs in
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
#
# The older checks below (assert_eq, test_group, test_summary, ...) count
# passes and failures in the program itself, without the runner.

import stdlib.sl
import ct_store.sl
import gvars.sl
import hma.sl
import strbuf.sl
import time.sl
import rand.sl
import float.sl
import regex.sl
import process.sl

# ===========================================================================
#  The tally: checks for a program of its own (no runner)
# ===========================================================================
#
#   word main
#       "math" test_group
#       2 2 + 4 "two and two" assert_eq
#       "abc" drop 2 "ab" "prefix" assert_str_eq
#       5 0 > "positive" assert_true
#       test_summary            # prints "3 passed, 0 failed"; leaves the exit status
#   end
#
# A failed check does not stop the program: it prints a line such as
#   FAIL: math: two and two: expected 4, got 5
# and counts the failure; test_summary prints the totals and leaves 1 when
# anything failed (0 otherwise), which main can return as its exit status,
# and test_exit exits with it.  1 test_verbose also prints a line for each
# check that passes ("ok: ...").  Everything goes to stdout.

#__test_emit_data [*] -> [*]
# The tally: passed, failed, verbose flag, group name address and length.
word __test_emit_data
    "l2_test_state: times 5 dq 0" ct-output-append-data
end
immediate compile-only

__test_emit_data

#__test_state [*] -> [* | addr]
# The address of the tally: passed, failed, verbose flag, group name
# address and length.
:asm __test_state {
    lea rax, [rel l2_test_state]
    sub r12, 8
    mov [r12], rax
}
;

#test_passed [*] -> [* | n]
# The number of checks that passed so far.
word test_passed __test_state @ end

#test_failed [*] -> [* | n]
# The number of checks that failed so far.
word test_failed __test_state 8 + @ end

#test_verbose [* | flag] -> [*]
# With a nonzero flag, checks that pass are printed too.
word test_verbose __test_state 16 + swap ! end

#test_group [*, addr | len] -> [*]
# Names the checks that follow in their messages ("" for none).  The
# string must stay valid while it is used.
word test_group
    __test_state 32 + swap !
    __test_state 24 + swap !
end

#__test_label [*, msg_addr | msg_len] -> [*]
# Writes "group: message", or just the message when there is no group.
word __test_label
    __test_state 32 + @ 0 > if
        __test_state 24 + @ __test_state 32 + @ write_buf ": " write_buf
    end
    write_buf
end

#__test_pass [*, msg_addr | msg_len] -> [*]
# Counts a passed check; when verbose, prints "ok: " and its label.
word __test_pass
    __test_state dup @ 1 + !
    __test_state 16 + @ if
        "ok: " write_buf __test_label cr
    else
        2drop
    end
end

#__test_fail [*, msg_addr | msg_len] -> [*]
# Counts a failure and writes "FAIL: " and the label (the caller ends the
# line).
word __test_fail
    __test_state 8 + dup @ 1 + !
    "FAIL: " write_buf __test_label
end

#assert_eq [*, actual, expected, msg_addr | msg_len] -> [*]
# Checks that two integers are equal.
word assert_eq
    with a e m k in
        a @ e @ == if
            m @ k @ __test_pass
        else
            m @ k @ __test_fail
            ": expected " write_buf e @ puti ", got " write_buf a @ puti cr
        end
    end
end

#assert_ne [*, actual, unexpected, msg_addr | msg_len] -> [*]
# Checks that two integers differ.
word assert_ne
    with a e m k in
        a @ e @ != if
            m @ k @ __test_pass
        else
            m @ k @ __test_fail
            ": expected anything but " write_buf e @ puti cr
        end
    end
end

#assert_str_eq [*, actual_addr, actual_len, expected_addr, expected_len, msg_addr | msg_len] -> [*]
# Checks that two strings have the same bytes.
word assert_str_eq
    with a an e en m k in
        a @ an @ e @ en @ streq if
            m @ k @ __test_pass
        else
            m @ k @ __test_fail
            ": expected \"" write_buf e @ en @ write_buf
            "\", got \"" write_buf a @ an @ write_buf "\"" write_buf cr
        end
    end
end

#assert_true [*, flag, msg_addr | msg_len] -> [*]
# Checks that flag is nonzero.
word assert_true
    rot if
        __test_pass
    else
        __test_fail ": expected true" write_buf cr
    end
end

#assert_false [*, flag, msg_addr | msg_len] -> [*]
# Checks that flag is 0.
word assert_false
    rot if
        __test_fail ": expected false" write_buf cr
    else
        __test_pass
    end
end

#test_summary [*] -> [* | status]
# Prints "P passed, F failed" and leaves 1 when a check failed, else 0.
word test_summary
    test_passed puti " passed, " write_buf test_failed puti " failed" write_buf cr
    test_failed 0 !=
end

#test_exit [*] -> [*]
# test_summary, then exits with its status.
word test_exit
    test_summary exit
end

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

#__l2t-get [* | key] -> [* | value]
# The stored value of a key, or 0 when it has none.
word __l2t-get
    ct-store-get if else drop 0 end
end
compile-only

#__l2t-mf [*, map | key] -> [*, map | value]
# A field of the map below, which stays (for `$( )` in a quotation).
word __l2t-mf
    over swap map-get drop
end
compile-only

#__l2t-escape [* | text] -> [* | escaped]
# The text with \ " newline and tab escaped, for a string literal.
word __l2t-escape
    "\\" "\\\\" string-replace
    "\"" "\\\"" string-replace
    "\n" "\\n" string-replace
    "\t" "\\t" string-replace
    "\r" "\\r" string-replace
end
compile-only

#__l2t-strtok [*, anchor | text] -> [* | token]
# A string literal token holding the text, at the anchor token's place.
word __l2t-strtok
    __l2t-escape "\"" swap string-append "\"" string-append
    token-with-lexeme
end
compile-only

#__l2t-unquote [* | token] -> [* | text]
# A string literal token's lexeme without its quotes (escapes kept).
word __l2t-unquote
    token-lexeme
    dup string-length 2 < if drop "" ret end
    "\"" string-split
    dup list-length 1 - 1 swap list-slice "\"" string-join
end
compile-only

#__l2t-loc [* | token] -> [* | text]
# "path:line" of a token.
word __l2t-loc
    dup token-origin source-origin-path
    ":" string-append
    swap token-line int>string string-append
end
compile-only

#__l2t-mark [*] -> [*]
# Keeps the parser's position: a check's source is read from the last one
# kept (a declaration's start or the previous check) up to the check.  The
# token read last is kept too: tokens made from it (they have its line and
# column), not written in the source, are left out of the text.
word __l2t-mark
    "l2t.mark" ct-parser-get-pos ct-store-set
    "l2t.mark-tok" ct-parser-current ct-store-set
end
compile-only

#__l2t-path [* | token] -> [* | path]
# The path of the file a token comes from ("" when it has no origin).
word __l2t-path
    token-origin dup nil? if drop "" else source-origin-path end
end
compile-only

#__l2t-same-line? [*, anchor | token] -> [* | flag]
# Whether the token is the anchor or comes before it on its line, in the
# same file.
word __l2t-same-line?
    over token-line over token-line == not if 2drop 0 ret end
    over token-column over token-column < if 2drop 0 ret end
    __l2t-path swap __l2t-path string-equal?
end
compile-only

#__l2t-made? [* | token] -> [* | flag]
# Whether the token is on the line of the token __l2t-mark kept and not
# after it: one made from it (or it).
word __l2t-made?
    "l2t.mark-tok" ct-store-get not if 2drop 0 ret end
    dup nil? if 2drop 0 ret end
    over token-line over token-line == not if 2drop 0 ret end
    over token-column over token-column > if 2drop 0 ret end
    __l2t-path swap __l2t-path string-equal?
end
compile-only

#__l2t-line-text [* | token] -> [* | text]
# The tokens of the token's line up to it (the token is the check just
# consumed), its last 32 joined by spaces: the source of a check, for its
# message.  They are read from the position __l2t-mark kept.
word __l2t-line-text
    "l2t.mark" ct-store-get not if 2drop "" ret end   # anchor mark
    ct-parser-get-pos                                  # anchor mark pos
    2dup swap - 4000 > if 2drop drop "" ret end
    ct-parser-slice                                    # anchor toks
    list-new swap                                      # anchor kept toks
    begin
        dup list-empty? if drop break end
        list-pop-front drop                            # anchor kept toks tok
        3 pick over __l2t-same-line? over __l2t-made? not and if
            rot swap list-append swap
        else
            drop
        end
    again
    nip                                                # kept
    while dup list-length 32 > do list-pop-front drop drop end
    __l2t-join
end
compile-only

#__l2t-check [* | name] -> [*]
# Emits the location and the source of the check being compiled (the
# immediate word just read) and a call of the runtime word `name`.
word __l2t-check
    ct-parser-current                            # name anchor
    dup __l2t-line-text over swap __l2t-strtok   # name anchor expr
    swap dup __l2t-loc __l2t-strtok              # name expr loc
    __l2t-mark
    `$( ) $( ) $( )` emit
end
compile-only

#__l2t-at-end [* | tokens] -> [*]
# Appends the tokens at the end of the input (as lambda.sl does), so they
# are compiled after the rest of the file.
word __l2t-at-end
    ct-parser-get-pos ct-parser-remaining + ct-parser-set-pos
    >r
    ct-parser-inject
    r> ct-parser-set-pos drop
end
compile-only

#__l2t-block [*] -> [* | name]
# Reads `( CODE )` and defines a word of CODE at the end of the input: its
# name.  The text of CODE is kept under "l2t.block-text".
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

#__l2t-block-check [* | name] -> [*]
# A check of a block: `&BLOCK loc expr name`.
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

#__l2t-pending [*] -> [* | map]
# The modifiers given since the last test.
word __l2t-pending
    "l2t.pending" ct-store-get if else drop map-new end
end
compile-only

#__l2t-pend-set [*, key | value] -> [*]
# Sets a pending modifier.
word __l2t-pend-set
    __l2t-pending -rot map-set
    "l2t.pending" swap ct-store-set
end
compile-only

#__l2t-pend-get [* | key] -> [* | value]
# A pending modifier, or 0.
word __l2t-pend-get
    __l2t-pending swap map-get if else drop 0 end
end
compile-only

#__l2t-flag [* | bit] -> [*]
# Adds a flag to the pending modifiers, with the reason that follows when
# a string literal does.
word __l2t-flag
    "flags" __l2t-pend-get bor "flags" swap __l2t-pend-set
    0 ct-parser-peek dup nil? if drop ret end
    token-lexeme "\"" string-starts-with? if
        "reason" ct-parser-consume __l2t-pend-set
    end
end
compile-only

#@skip [*] -> [*]
# The next test is not run; a string literal after it gives the reason.
word @skip L2T_SKIP __l2t-flag end
immediate compile-only

#@xfail [*] -> [*]
# The next test is expected to fail: its failure is reported as XFAIL, and
# a pass as XPASS, which fails the run.
word @xfail L2T_XFAIL __l2t-flag end
immediate compile-only

#@todo [*] -> [*]
# The next test is not finished: it runs, and a failure does not fail the
# run (it is reported as TODO).
word @todo L2T_TODO __l2t-flag end
immediate compile-only

#@only [*] -> [*]
# When any test has @only, only such tests run.
word @only L2T_ONLY __l2t-flag end
immediate compile-only

#__l2t-int-arg [* | what] -> [* | n]
# Reads an integer literal for a modifier.
word __l2t-int-arg
    ct-parser-eof? if " needs a number" string-append ct-parser-error end
    ct-parser-consume token-lexeme try-string>int not if
        drop " needs a number" string-append ct-parser-error
    end
    nip
end
compile-only

#@timeout [*] -> [*]
# `@timeout MS`: the next test's time limit in milliseconds (0: none).
word @timeout
    # (kept as -1 for none: 0 is "not given", the runner's --timeout)
    "@timeout" __l2t-int-arg dup 0 <= if drop -1 end "timeout" swap __l2t-pend-set
end
immediate compile-only

#@runs [*] -> [*]
# `@runs N`: how many inputs the next property tries.
word @runs "@runs" __l2t-int-arg "runs" swap __l2t-pend-set end
immediate compile-only

#__l2t-next [* | key] -> [* | n]
# The next number of a counter in the store (0, 1, 2, ...).
word __l2t-next
    dup __l2t-get dup 1 + rot swap ct-store-set
end
compile-only

#__l2t-finish [*] -> [*]
# At the end of the input (after the last test): defines run-tests, which
# runs the runner on the tests declared, and main calling it when the
# program has no main.
word __l2t-finish
    "l2t.n" __l2t-get 1 - int>string "&__l2t_rec_" swap string-append
    `word run-tests $( ) __l2t_main end` emit
    "main" ct-definition-exists? not if
        `word main run-tests end` emit
    end
end
immediate compile-only

#__l2t-schedule-finish [* | anchor] -> [*]
# Appends __l2t-finish at the end of the input, once.
word __l2t-schedule-finish
    "l2t.finish" __l2t-get if drop ret end
    "l2t.finish" 1 ct-store-set
    "__l2t-finish" token-with-lexeme
    list-new swap list-append __l2t-at-end
end
compile-only

#__l2t-ref [* | key] -> [* | ref]
# A stored fixture word as `&NAME`, or 0.
word __l2t-ref
    ct-store-get if "&" swap string-append else drop 0 end
end
compile-only

#__l2t-record [*, anchor, name, kind, arg | body] -> [*]
# Emits the record of a test (name: a string literal token; arg: a word
# name or nil; body: the body word's name).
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

#__l2t-name [*] -> [*, anchor | name]
# Reads a test's name (a string literal), with the declaration's token.
word __l2t-name
    ct-parser-current
    ct-parser-eof? if "test.sl: a test needs a name (a string literal)" ct-parser-error end
    ct-parser-consume
    dup token-lexeme "\"" string-starts-with? not if
        "test.sl: a test's name must be a string literal" ct-parser-error
    end
end
compile-only

#__l2t-body-name [*] -> [* | name]
# A new name for a body word.
word __l2t-body-name
    "l2t.b" __l2t-next int>string "__l2t_body_" swap string-append
end
compile-only

#__l2t-done [*] -> [*]
# Forgets the pending modifiers.
word __l2t-done
    "l2t.pending" ct-store-delete
end
compile-only

#test [*] -> [*]
# `test "NAME" BODY end`: declares a test.
word test
    __l2t-name                                   # anchor name
    __l2t-mark
    __l2t-body-name dup >r                       # anchor name body
    >r 0 nil r> __l2t-record
    __l2t-done
    `word $(r>)` emit
end
immediate compile-only

#__l2t-rows [*] -> [* | rows]
# The `( ... )` groups that follow, as a list of token lists.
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

#__l2t-join [* | tokens] -> [* | text]
# The lexemes of the tokens, joined by spaces.
word __l2t-join
    list-new swap
    begin
        dup list-empty? if drop break end
        list-pop-front drop token-lexeme rot swap list-append swap
    again
    " " string-join
end
compile-only

#__l2t-row-word [*, anchor | tokens] -> [* | name]
# Defines `word NAME TOKENS end` at the end of the input: its name.
word __l2t-row-word
    "__l2t_row" gensym                           # anchor toks name
    rot over token-with-lexeme                   # toks name nametok
    rot                                          # name nametok toks
    `word $(over) $(dup) end` syntax>list
    nip nip __l2t-at-end
end
compile-only

#test-each [*] -> [*]
# `test-each "NAME" ( ROW ) ( ROW ) ... BODY end`: a test for each row; the
# row's values are pushed before BODY runs.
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

#property [*] -> [*]
# `property "NAME" ( GEN ) ... BODY end`: BODY runs with a value from each
# generator on the stack (the last one on top), for many random inputs.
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

#suite [*] -> [*]
# `suite "NAME"`: the tests that follow are in this suite, until the next
# suite or end-suite; it also starts without fixtures.
word suite
    ct-parser-eof? if "suite: needs a name (a string literal)" ct-parser-error end
    ct-parser-consume
    dup token-lexeme "\"" string-starts-with? not if
        "suite: the name must be a string literal" ct-parser-error
    end
    "l2t.suite" swap ct-store-set
    "l2t.be" ct-store-delete "l2t.ae" ct-store-delete
    "l2t.ba" ct-store-delete "l2t.aa" ct-store-delete
end
immediate compile-only

#end-suite [*] -> [*]
# Ends the suite: the tests that follow are in none, without fixtures.
word end-suite
    "l2t.suite" ct-store-delete
    "l2t.be" ct-store-delete "l2t.ae" ct-store-delete
    "l2t.ba" ct-store-delete "l2t.aa" ct-store-delete
end
immediate compile-only

#__l2t-fixture [* | key] -> [*]
# Starts a fixture word, remembered under key for the tests that follow.
word __l2t-fixture
    "__l2t_fx" gensym
    tuck ct-store-set
    __l2t-mark
    `word $( )` emit
end
compile-only

#before-each [*] -> [*]
# `before-each BODY end`: runs before each following test of the suite;
# what it leaves on the stack is there for the test.
word before-each "l2t.be" __l2t-fixture end
immediate compile-only

#after-each [*] -> [*]
# `after-each BODY end`: runs after each following test of the suite.
word after-each "l2t.ae" __l2t-fixture end
immediate compile-only

#before-all [*] -> [*]
# `before-all BODY end`: runs in the runner once, before the first of the
# following tests of the suite starts.
word before-all "l2t.ba" __l2t-fixture end
immediate compile-only

#after-all [*] -> [*]
# `after-all BODY end`: runs in the runner once, after the last of the
# following tests of the suite ended.
word after-all "l2t.aa" __l2t-fixture end
immediate compile-only

#assert= [*] -> [*]
# `actual expected assert=`: the integers are equal.
word assert= "__l2t_eq" __l2t-check end
immediate compile-only

#assert!= [*] -> [*]
# `a b assert!=`: the integers differ.
word assert!= "__l2t_ne" __l2t-check end
immediate compile-only

#assert< [*] -> [*]
# `a b assert<`: a < b (signed).
word assert< "__l2t_lt" __l2t-check end
immediate compile-only

#assert<= [*] -> [*]
# `a b assert<=`: a <= b (signed).
word assert<= "__l2t_le" __l2t-check end
immediate compile-only

#assert> [*] -> [*]
# `a b assert>`: a > b (signed).
word assert> "__l2t_gt" __l2t-check end
immediate compile-only

#assert>= [*] -> [*]
# `a b assert>=`: a >= b (signed).
word assert>= "__l2t_ge" __l2t-check end
immediate compile-only

#assert-true [*] -> [*]
# `flag assert-true`: the flag is nonzero.
word assert-true "__l2t_true" __l2t-check end
immediate compile-only

#assert-false [*] -> [*]
# `flag assert-false`: the flag is 0.
word assert-false "__l2t_false" __l2t-check end
immediate compile-only

#assert-in-range [*] -> [*]
# `x lo hi assert-in-range`: lo <= x <= hi (signed).
word assert-in-range "__l2t_range" __l2t-check end
immediate compile-only

#assert-str= [*] -> [*]
# `actual expected assert-str=`: the strings have the same bytes; a
# failure shows where they differ (a line diff for text of several lines).
word assert-str= "__l2t_streq" __l2t-check end
immediate compile-only

#assert-str!= [*] -> [*]
# `a b assert-str!=`: the strings differ.
word assert-str!= "__l2t_strne" __l2t-check end
immediate compile-only

#assert-contains [*] -> [*]
# `text part assert-contains`: part occurs in text.
word assert-contains "__l2t_contains" __l2t-check end
immediate compile-only

#assert-not-contains [*] -> [*]
# `text part assert-not-contains`: part does not occur in text.
word assert-not-contains "__l2t_not_contains" __l2t-check end
immediate compile-only

#assert-starts-with [*] -> [*]
# `text prefix assert-starts-with`.
word assert-starts-with "__l2t_starts" __l2t-check end
immediate compile-only

#assert-ends-with [*] -> [*]
# `text suffix assert-ends-with`.
word assert-ends-with "__l2t_ends" __l2t-check end
immediate compile-only

#assert-match [*] -> [*]
# `text pattern assert-match`: the regular expression (regex.sl) matches
# somewhere in the text.
word assert-match "__l2t_match" __l2t-check end
immediate compile-only

#assert-mem= [*] -> [*]
# `actual expected len assert-mem=`: len bytes are the same.
word assert-mem= "__l2t_memeq" __l2t-check end
immediate compile-only

#assert-float~ [*] -> [*]
# `actual expected eps assert-float~`: doubles with |actual - expected| <= eps.
word assert-float~ "__l2t_feq" __l2t-check end
immediate compile-only

#fail-test [*] -> [*]
# `"why" fail-test`: the test fails with the message, and stops.
word fail-test "__l2t_fail_test" __l2t-check end
immediate compile-only

#assert-stdout [*] -> [*]
# `"text" assert-stdout ( CODE )`: CODE writes exactly text to stdout.
word assert-stdout "__l2t_stdout_is" __l2t-block-check end
immediate compile-only

#assert-stderr [*] -> [*]
# `"text" assert-stderr ( CODE )`: CODE writes exactly text to stderr.
word assert-stderr "__l2t_stderr_is" __l2t-block-check end
immediate compile-only

#assert-raises [*] -> [*]
# `assert-raises ( CODE )`: CODE, run in a child process, is ended by a
# signal or exits with a nonzero status (die, a crash, a division by 0).
word assert-raises "__l2t_raises" __l2t-block-check end
immediate compile-only

#assert-exits [*] -> [*]
# `N assert-exits ( CODE )`: CODE, run in a child process, exits with N.
word assert-exits "__l2t_exits" __l2t-block-check end
immediate compile-only

#assert-signal [*] -> [*]
# `SIG assert-signal ( CODE )`: CODE, run in a child process, is ended by
# the signal SIG.
word assert-signal "__l2t_signal" __l2t-block-check end
immediate compile-only

#capture-stdout [*] -> [*]
# `capture-stdout ( CODE )`: runs CODE and pushes what it wrote to stdout,
# as a new string (str_free frees it).
word capture-stdout
    __l2t-block "&" swap string-append `$( ) 1 __l2t_capture` emit
end
immediate compile-only

#capture-stderr [*] -> [*]
# `capture-stderr ( CODE )`: as capture-stdout, for stderr.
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
global __l2t_seed
global __l2t_cur
global __l2t_cwd
global __l2t_cwd_len
global __l2t_tmp
global __l2t_scratch
global __l2t_nedits

#__l2t_reserve [*] -> [*]
# The saved registers of the innermost protected call.
word __l2t_reserve
    "l2t_jmpbuf: times 8 dq 0" ct-output-append-data
end
immediate compile-only

__l2t_reserve

#__l2t_protected [* | fn] -> [* | stopped]
# Calls fn; stopped is 1 when __l2t_unwind ended it early, which leaves
# the data and return stacks as they were before the call (fn popped).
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

#__l2t_unwind [*] -> [*]
# Leaves the innermost protected call at once (exit status 70 when there
# is none).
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

#__l2t_rtop [*] -> [* | r13]
# The return stack pointer.
:asm __l2t_rtop {
    sub r12, 8
    mov [r12], r13
}
;

#__l2t_call [* | fn] -> [* | stopped]
# __l2t_protected, called through a pointer, so the compiler takes no
# stack effect for granted around it.  Where the program runs at compile
# time (CT is 1) fn is simply called, and a test that ends early ends its
# process (__l2t_leave).
word __l2t_call
    CT if call 0 ret end
    &__l2t_protected call
end

#__l2t_leave [*] -> [*]
# Leaves the running test (its result is in its slot): the innermost
# protected call, or, where the program runs at compile time, the test's
# process (killed: the compile-time VM keeps exit from ending it).  In the
# process of an assert-raises, assert-exits or assert-signal, that process
# ends instead.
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

#__l2t_sb [*] -> [* | sb]
# A scratch string buffer, emptied.
word __l2t_sb
    __l2t_scratch @ dup 0 == if drop 256 strbuf_new dup __l2t_scratch swap ! end
    strbuf_reset
end

#__l2t_rel [*, addr | len] -> [*, addr | len]
# A path without the current directory in front.
word __l2t_rel
    __l2t_cwd_len @ 0 == if ret end
    2dup __l2t_cwd @ __l2t_cwd_len @ startswith if
        dup __l2t_cwd_len @ > if
            over __l2t_cwd_len @ + c@ '/' == if
                __l2t_cwd_len @ 1 + -
                swap __l2t_cwd_len @ 1 + + swap
            end
        end
    end
end

#__l2t_out [*, addr | len] -> [*]
# Adds to the test's messages (stderr outside a test; nothing while quiet).
word __l2t_out
    __l2t_quiet @ if 2drop ret end
    __l2t_slot @ 0 == if ewrite_buf ret end
    with a n in
        __l2t_slot @ 32 + @                          # used
        L2T_SLOT_SIZE L2T_SLOT_HDR - over - n @ min  # used k
        dup 0 > if
            __l2t_slot @ L2T_SLOT_HDR + 2 pick + a @ 2 pick memcpy 2drop
        end
        + __l2t_slot @ 32 + swap !
    end
end

#__l2t_outc [* | byte] -> [*]
# Adds one byte to the messages.
word __l2t_outc
    __l2t_tmp swap c! __l2t_tmp 1 __l2t_out
end

#__l2t_outi [* | n] -> [*]
# Adds a signed decimal number to the messages.
word __l2t_outi
    __l2t_sb swap strbuf_append_int strbuf_str __l2t_out
end

#__l2t_hexdigit [* | n] -> [* | byte]
# The lowercase hex digit of 0..15.
word __l2t_hexdigit
    dup 10 < if '0' + else 87 + end
end

#__l2t_outhex [* | byte] -> [*]
# Adds a byte as two hex digits.
word __l2t_outhex
    dup 4 shr 15 band __l2t_hexdigit __l2t_outc
    15 band __l2t_hexdigit __l2t_outc
end

#__l2t_escw [* | byte] -> [* | width]
# How many characters a byte takes in a quoted string.
word __l2t_escw
    dup '"' == over '\\' == or over 10 == or over 9 == or over 13 == or if drop 2 ret end
    dup 32 < swap 127 == or if 4 else 1 end
end

#__l2t_outesc [* | byte] -> [*]
# Adds a byte as it is shown inside a quoted string.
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

#__l2t_outq [*, addr | len] -> [*]
# Adds a string in quotes, escaped, its first L2T_SHOW bytes.
word __l2t_outq
    with a n in
        "\"" __l2t_out
        0 while dup n @ L2T_SHOW min < do
            a @ over + c@ __l2t_outesc 1 +
        end drop
        "\"" __l2t_out
        n @ L2T_SHOW > if
            " ... (" __l2t_out n @ __l2t_outi " bytes)" __l2t_out
        end
    end
end

#__l2t_pass [*] -> [*]
# Counts a check that passed.
word __l2t_pass
    __l2t_slot @ dup if 8 + dup @ 1 + ! else drop end
end

#__l2t_failhead [*, loc, loc_len, expr, expr_len, kind | kind_len] -> [*]
# Counts a failed check and adds "LOC: KIND failed" and the check's source.
word __l2t_failhead
    with la ll ea el ka kl in
        __l2t_slot @ dup if 16 + dup @ 1 + ! else drop end
        la @ ll @ __l2t_rel __l2t_out ": " __l2t_out
        ka @ kl @ __l2t_out " failed\n" __l2t_out
        el @ 0 > if "    " __l2t_out ea @ el @ __l2t_out "\n" __l2t_out end
    end
end

#__l2t_label [*, addr | len] -> [*]
# Adds "    LABEL: ", the label right-aligned in 8 columns.
word __l2t_label
    "    " __l2t_out
    8 over - 0 max for 32 __l2t_outc end
    __l2t_out ": " __l2t_out
end

#__l2t_vint [*, label, label_len | n] -> [*]
# Adds a line "LABEL: n".
word __l2t_vint
    -rot __l2t_label __l2t_outi "\n" __l2t_out
end

#__l2t_vstr [*, label, label_len, addr | len] -> [*]
# Adds a line "LABEL: "the string"".
word __l2t_vstr
    2swap __l2t_label __l2t_outq "\n" __l2t_out
end

#test-failed? [*] -> [* | flag]
# Whether a check of the running test failed.
word test-failed?
    __l2t_slot @ dup if 16 + @ 0 > else drop 0 end
end

#abort-test [*] -> [*]
# Ends the running test now (it passes unless a check failed).
word abort-test
    __l2t_slot @ dup if 24 + 2 ! else drop end
    __l2t_leave
end

#skip-test [*, reason | reason_len] -> [*]
# Ends the running test now, as skipped, with the reason.
word skip-test
    __l2t_out
    __l2t_slot @ dup if 24 + 1 ! else drop end
    __l2t_leave
end

#__l2t_fail_test [*, msg, msg_len, loc, loc_len, expr | expr_len] -> [*]
# fail-test: a failed check with the message, then the test ends.
word __l2t_fail_test
    with ma ml la ll ea el in
        __l2t_slot @ dup if 16 + dup @ 1 + ! else drop end
        __l2t_childfail 1 !
        la @ ll @ __l2t_rel __l2t_out ": " __l2t_out ma @ ml @ __l2t_out "\n" __l2t_out
    end
    abort-test
end

# ---------------------------------------------------------------------------
#  Checks of integers
# ---------------------------------------------------------------------------

#__l2t_eq [*, actual, expected, loc, loc_len, expr | expr_len] -> [*]
# assert=.
word __l2t_eq
    with a e la ll ea el in
        a @ e @ == if __l2t_pass ret end
        la @ ll @ ea @ el @ "assert=" __l2t_failhead
        "expected" e @ __l2t_vint
        "actual" a @ __l2t_vint
    end
end

#__l2t_ne [*, a, b, loc, loc_len, expr | expr_len] -> [*]
# assert!=.
word __l2t_ne
    with a b la ll ea el in
        a @ b @ != if __l2t_pass ret end
        la @ ll @ ea @ el @ "assert!=" __l2t_failhead
        "    expected a value other than " __l2t_out b @ __l2t_outi "\n" __l2t_out
    end
end

#__l2t_order [*, a, b, ok, loc, loc_len, expr, expr_len, kind | kind_len] -> [*]
# A comparison: passes when ok, else shows both sides.
word __l2t_order
    with a b ok la ll ea el ka kl in
        ok @ if __l2t_pass ret end
        la @ ll @ ea @ el @ ka @ kl @ __l2t_failhead
        "left" a @ __l2t_vint
        "right" b @ __l2t_vint
    end
end

#__l2t_lt [*, a, b, loc, loc_len, expr | expr_len] -> [*]
# assert<.
word __l2t_lt
    with a b la ll ea el in
        a @ b @ a @ b @ < la @ ll @ ea @ el @
    end
    "assert<" __l2t_order
end

#__l2t_le [*, a, b, loc, loc_len, expr | expr_len] -> [*]
# assert<=.
word __l2t_le
    with a b la ll ea el in
        a @ b @ a @ b @ <= la @ ll @ ea @ el @
    end
    "assert<=" __l2t_order
end

#__l2t_gt [*, a, b, loc, loc_len, expr | expr_len] -> [*]
# assert>.
word __l2t_gt
    with a b la ll ea el in
        a @ b @ a @ b @ > la @ ll @ ea @ el @
    end
    "assert>" __l2t_order
end

#__l2t_ge [*, a, b, loc, loc_len, expr | expr_len] -> [*]
# assert>=.
word __l2t_ge
    with a b la ll ea el in
        a @ b @ a @ b @ >= la @ ll @ ea @ el @
    end
    "assert>=" __l2t_order
end

#__l2t_true [*, flag, loc, loc_len, expr | expr_len] -> [*]
# assert-true.
word __l2t_true
    with f la ll ea el in
        f @ if __l2t_pass ret end
        la @ ll @ ea @ el @ "assert-true" __l2t_failhead
        "    expected a true (nonzero) value, got 0\n" __l2t_out
    end
end

#__l2t_false [*, flag, loc, loc_len, expr | expr_len] -> [*]
# assert-false.
word __l2t_false
    with f la ll ea el in
        f @ not if __l2t_pass ret end
        la @ ll @ ea @ el @ "assert-false" __l2t_failhead
        "    expected 0 (false), got " __l2t_out f @ __l2t_outi "\n" __l2t_out
    end
end

#__l2t_range [*, x, lo, hi, loc, loc_len, expr | expr_len] -> [*]
# assert-in-range.
word __l2t_range
    with x lo hi la ll ea el in
        x @ lo @ >= x @ hi @ <= and if __l2t_pass ret end
        la @ ll @ ea @ el @ "assert-in-range" __l2t_failhead
        "    expected " __l2t_out lo @ __l2t_outi " <= x <= " __l2t_out hi @ __l2t_outi
        ", got " __l2t_out x @ __l2t_outi "\n" __l2t_out
    end
end

#__l2t_feq [*, actual, expected, eps, loc, loc_len, expr | expr_len] -> [*]
# assert-float~.
word __l2t_feq
    with a e eps la ll ea el in
        # (equal values pass: inf and inf too, whose difference is NaN)
        a @ e @ f== if __l2t_pass ret end
        a @ e @ f- dup 0.0 f< if fneg end
        dup eps @ f< swap eps @ f== or if __l2t_pass ret end
        la @ ll @ ea @ el @ "assert-float~" __l2t_failhead
        "expected" __l2t_label e @ f>str __l2t_out
        " (within " __l2t_out eps @ f>str __l2t_out ")\n" __l2t_out
        "actual" __l2t_label a @ f>str __l2t_out "\n" __l2t_out
    end
end

# ---------------------------------------------------------------------------
#  Checks of strings and memory
# ---------------------------------------------------------------------------

#__l2t_mismatch [*, a, an, b | bn] -> [* | index]
# The index of the first byte where the strings differ (the shorter
# length when one is a prefix of the other).
word __l2t_mismatch
    with a an b bn in
        0
        while dup an @ bn @ min < do
            a @ over + c@ b @ 2 pick + c@ != if ret end
            1 +
        end
    end
end

#__l2t_has_nl [*, addr | len] -> [* | flag]
# Whether the string holds a newline.
word __l2t_has_nl
    10 indexof 0 >=
end


#__l2t_lines_add [*, addr, len | lines] -> [*]
# Appends a line to a line array.
word __l2t_lines_add
    dup @ dup 1 + 2 pick swap !                     # addr len lines count
    16 * 8 + + tuck 8 + swap ! swap !
end

#__l2t_lines [*, addr | len] -> [* | lines]
# The lines of a text (a final newline ends the last line, it does not
# start another), as a new array (hfree it): the count, then each line's
# address and length.
word __l2t_lines
    with a n in
        n @ 2 * 3 + 8 * halloc dup 0 !
        with arr in
            0 0
            while dup n @ < do
                a @ over + c@ 10 == if
                    over a @ + 2 pick 2 pick swap - arr @ __l2t_lines_add
                    nip dup 1 + swap
                end
                1 +
            end
            drop
            dup n @ < if a @ over + n @ rot - arr @ __l2t_lines_add else drop end
            arr @
        end
    end
end

#__l2t_line@ [*, lines | i] -> [*, addr | len]
# A line of a line array.
word __l2t_line@
    16 * 8 + + dup @ swap 8 + @
end

#__l2t_outline [*, addr | len] -> [*]
# Adds a line of text as it is, control characters escaped, its first 200
# bytes.
word __l2t_outline
    with a n in
        0 while dup n @ 200 min < do
            a @ over + c@
            dup 32 < over 127 == or if
                dup 9 == if drop "\\t" __l2t_out else "\\x" __l2t_out __l2t_outhex end
            else
                __l2t_outc
            end
            1 +
        end drop
        n @ 200 > if " ..." __l2t_out end
    end
end

#__l2t_diffline [*, addr, len, mark | mark_len] -> [*]
# Adds a line of a diff: "    MARK text".
word __l2t_diffline
    "    " __l2t_out __l2t_out __l2t_outline "\n" __l2t_out
end

const L2T_CTX 3

#__l2t_cell [*, t, i, j | m] -> [* | addr]
# The address of t[i][j] in a table of m + 1 columns.
word __l2t_cell
    1 + rot * + 8 * +
end

#__l2t_lcs_fill [*, t, el, al, n | m] -> [*]
# Fills the table: t[i][j] is the length of the longest common run of
# lines of e[i..] and a[j..].
word __l2t_lcs_fill
    with t el al n m in
        n @ 1 + for
            r@ 1 -
            m @ 1 + for
                r@ 1 -                                  # i j
                over n @ == over m @ == or if
                    0
                else
                    el @ 2 pick __l2t_line@ al @ 3 pick __l2t_line@ streq if
                        t @ 2 pick 1 + 2 pick 1 + m @ __l2t_cell @ 1 +
                    else
                        t @ 2 pick 1 + 2 pick m @ __l2t_cell @
                        t @ 3 pick 3 pick 1 + m @ __l2t_cell @ max
                    end
                end
                t @ 3 pick 3 pick m @ __l2t_cell swap !
                drop
            end
            drop
        end
    end
end

#__l2t_edit [*, kind, line, ops | count_var] -> [*]
# Appends an edit (kind 0 same, 1 removed, 2 added; the line's index).
word __l2t_edit
    with k l ops nv in
        ops @ nv @ @ 16 * + dup k @ ! 8 + l @ !
        nv @ dup @ 1 + !
    end
end

#__l2t_lcs_walk [*, t, el, al, n, m, ops | count_var] -> [*]
# Follows the table from the start into the edits.
word __l2t_lcs_walk
    with t el al n m ops nv in
        0 0
        while over n @ < over m @ < or do
            over n @ < over m @ < and if
                el @ 2 pick __l2t_line@ al @ 3 pick __l2t_line@ streq
            else 0 end
            if
                0 2 pick ops @ nv @ __l2t_edit
                1 + swap 1 + swap
            else
                over n @ < if
                    dup m @ == if 1 else
                        t @ 2 pick 1 + 2 pick m @ __l2t_cell @
                        t @ 3 pick 3 pick 1 + m @ __l2t_cell @ >=
                    end
                else 0 end
                if
                    1 2 pick ops @ nv @ __l2t_edit
                    swap 1 + swap
                else
                    2 over ops @ nv @ __l2t_edit
                    1 +
                end
            end
        end
        2drop
    end
end

#__l2t_show_edit [*, kind, line, el | al] -> [*]
# Adds one edit's line.
word __l2t_show_edit
    with k l el al in
        k @ 0 == if el @ l @ __l2t_line@ "  " __l2t_diffline ret end
        k @ 1 == if el @ l @ __l2t_line@ "- " __l2t_diffline ret end
        al @ l @ __l2t_line@ "+ " __l2t_diffline
    end
end

#__l2t_show_at [*, ops, i, el | al] -> [*]
# Adds the i-th edit's line.
word __l2t_show_at
    with ops i el al in
        ops @ i @ 16 * + dup @ swap 8 + @ el @ al @ __l2t_show_edit
    end
end

#__l2t_show_edits [*, ops, count, el | al] -> [*]
# Adds the edits, each run of more than 2 * L2T_CTX unchanged lines
# shortened to its first and last L2T_CTX (none at the ends).
word __l2t_show_edits
    with ops nops el al in
        0
        while dup nops @ < do
            ops @ over 16 * + @ 0 == if
                dup
                while dup nops @ < if ops @ over 16 * + @ 0 == else 0 end do 1 + end
                with start stop in
                    stop @ start @ - L2T_CTX 2 * > if
                        start @ 0 != if
                            start @ while dup start @ L2T_CTX + < do
                                ops @ over el @ al @ __l2t_show_at 1 +
                            end drop
                        end
                        "    ...\n" __l2t_out
                        stop @ nops @ != if
                            stop @ L2T_CTX - while dup stop @ < do
                                ops @ over el @ al @ __l2t_show_at 1 +
                            end drop
                        end
                    else
                        start @ while dup stop @ < do
                            ops @ over el @ al @ __l2t_show_at 1 +
                        end drop
                    end
                    stop @
                end
            else
                ops @ over el @ al @ __l2t_show_at
                1 +
            end
        end
        drop
    end
end

#__l2t_linediff [*, actual, actual_len, expected | expected_len] -> [*]
# Adds a line diff of two texts (- expected, + actual).
word __l2t_linediff
    __l2t_lines -rot __l2t_lines                    # el al
    with el al in
        el @ @ al @ @
        with n m in
            n @ m @ * 1000000 > if
                "    (the texts are too long for a line diff)\n" __l2t_out
            else
                n @ 1 + m @ 1 + * 8 * alloc
                n @ m @ + 1 + 16 * halloc
                0 __l2t_nedits swap !
                with t ops in
                    t @ el @ al @ n @ m @ __l2t_lcs_fill
                    t @ el @ al @ n @ m @ ops @ __l2t_nedits __l2t_lcs_walk
                    "    diff (- expected, + actual):\n" __l2t_out
                    ops @ __l2t_nedits @ el @ al @ __l2t_show_edits
                    t @ n @ 1 + m @ 1 + * 8 * free
                    ops @ hfree
                end
            end
        end
        el @ hfree al @ hfree
    end
end

#__l2t_lines_equal [*, a, an, b | bn] -> [* | flag]
# Whether two texts have the same lines (they may differ in a final
# newline).
word __l2t_lines_equal
    with a an b bn in
        an @ 0 > if a @ an @ + 1 - c@ 10 == if an an @ 1 - ! end end
        bn @ 0 > if b @ bn @ + 1 - c@ 10 == if bn bn @ 1 - ! end end
        a @ an @ b @ bn @ streq
    end
end

#__l2t_ends_nl [*, addr | len] -> [*, addr | len]
# Adds "one" or "none": whether the text ends with a newline.
word __l2t_ends_nl
    dup 0 > if 2dup + 1 - c@ 10 == else 0 end
    if "one" else "none" end __l2t_out
end

#__l2t_strdiff [*, actual, actual_len, expected | expected_len] -> [*]
# Adds how two strings differ: both, with a caret at the first
# difference, or a line diff when either has several lines.
word __l2t_strdiff
    with a an e en in
        a @ an @ __l2t_has_nl e @ en @ __l2t_has_nl or if
            a @ an @ e @ en @ __l2t_lines_equal if
                "    the texts differ only in their final newline: expected " __l2t_out
                e @ en @ __l2t_ends_nl 2drop
                ", actual " __l2t_out
                a @ an @ __l2t_ends_nl 2drop
                "\n" __l2t_out
            else
                a @ an @ e @ en @ __l2t_linediff
            end
            ret
        end
        "expected" e @ en @ __l2t_vstr
        "actual" a @ an @ __l2t_vstr
        a @ an @ e @ en @ __l2t_mismatch
        dup L2T_SHOW < if
            15 0 while dup 3 pick < do
                en @ over > if e @ over + c@ __l2t_escw else 1 end
                rot + swap 1 +
            end drop
            for 32 __l2t_outc end
            "^ at byte " __l2t_out __l2t_outi "\n" __l2t_out
        else
            drop
        end
    end
end

#__l2t_streq [*, actual, actual_len, expected, expected_len, loc, loc_len, expr | expr_len] -> [*]
# assert-str=.
word __l2t_streq
    with a an e en la ll ea el in
        a @ an @ e @ en @ streq if __l2t_pass ret end
        la @ ll @ ea @ el @ "assert-str=" __l2t_failhead
        a @ an @ e @ en @ __l2t_strdiff
    end
end

#__l2t_strne [*, a, an, b, bn, loc, loc_len, expr | expr_len] -> [*]
# assert-str!=.
word __l2t_strne
    with a an b bn la ll ea el in
        a @ an @ b @ bn @ streq not if __l2t_pass ret end
        la @ ll @ ea @ el @ "assert-str!=" __l2t_failhead
        "    expected a string other than " __l2t_out b @ bn @ __l2t_outq "\n" __l2t_out
    end
end

#__l2t_str2 [*, ok, s, sn, p, pn, loc, loc_len, expr, expr_len, kind, kind_len, what | what_len] -> [*]
# A check of a string against another: passes when ok, else shows both.
word __l2t_str2
    with ok s sn p pn la ll ea el ka kl wa wl in
        ok @ if __l2t_pass ret end
        la @ ll @ ea @ el @ ka @ kl @ __l2t_failhead
        "text" s @ sn @ __l2t_vstr
        wa @ wl @ p @ pn @ __l2t_vstr
    end
end

#__l2t_contains [*, text, text_len, part, part_len, loc, loc_len, expr | expr_len] -> [*]
# assert-contains.
word __l2t_contains
    with s sn p pn la ll ea el in
        s @ sn @ p @ pn @ find 0 >= s @ sn @ p @ pn @ la @ ll @ ea @ el @
        "assert-contains" "part" __l2t_str2
    end
end

#__l2t_not_contains [*, text, text_len, part, part_len, loc, loc_len, expr | expr_len] -> [*]
# assert-not-contains.
word __l2t_not_contains
    with s sn p pn la ll ea el in
        s @ sn @ p @ pn @ find 0 < s @ sn @ p @ pn @ la @ ll @ ea @ el @
        "assert-not-contains" "part" __l2t_str2
    end
end

#__l2t_starts [*, text, text_len, prefix, prefix_len, loc, loc_len, expr | expr_len] -> [*]
# assert-starts-with.
word __l2t_starts
    with s sn p pn la ll ea el in
        s @ sn @ p @ pn @ startswith s @ sn @ p @ pn @ la @ ll @ ea @ el @
        "assert-starts-with" "prefix" __l2t_str2
    end
end

#__l2t_ends [*, text, text_len, suffix, suffix_len, loc, loc_len, expr | expr_len] -> [*]
# assert-ends-with.
word __l2t_ends
    with s sn p pn la ll ea el in
        s @ sn @ p @ pn @ endswith s @ sn @ p @ pn @ la @ ll @ ea @ el @
        "assert-ends-with" "suffix" __l2t_str2
    end
end

#__l2t_match [*, text, text_len, pattern, pattern_len, loc, loc_len, expr | expr_len] -> [*]
# assert-match.
word __l2t_match
    with s sn p pn la ll ea el in
        s @ sn @ p @ pn @ regex_matches? s @ sn @ p @ pn @ la @ ll @ ea @ el @
        "assert-match" "pattern" __l2t_str2
    end
end

#__l2t_outbytes [*, addr, from | to] -> [*]
# Adds the bytes [from, to) as hex, separated by spaces.
word __l2t_outbytes
    with a f t in
        f @ while dup t @ < do
            dup f @ != if 32 __l2t_outc end
            a @ over + c@ __l2t_outhex 1 +
        end drop
    end
end

#__l2t_memeq [*, actual, expected, len, loc, loc_len, expr | expr_len] -> [*]
# assert-mem=.
word __l2t_memeq
    with a e n la ll ea el in
        a @ e @ n @ memeq if __l2t_pass ret end
        la @ ll @ ea @ el @ "assert-mem=" __l2t_failhead
        a @ n @ e @ n @ __l2t_mismatch
        with k in
            "    first difference at byte " __l2t_out k @ __l2t_outi
            " of " __l2t_out n @ __l2t_outi "\n" __l2t_out
            k @ 8 - 0 max dup 16 + n @ min
            with f t in
                "expected" __l2t_label e @ f @ t @ __l2t_outbytes "\n" __l2t_out
                "actual" __l2t_label a @ f @ t @ __l2t_outbytes "\n" __l2t_out
                "    (bytes " __l2t_out f @ __l2t_outi " to " __l2t_out t @ 1 - __l2t_outi ")\n" __l2t_out
            end
        end
    end
end

# ---------------------------------------------------------------------------
#  Output and child processes
# ---------------------------------------------------------------------------

#__l2t_memfd [*] -> [* | fd]
# A new anonymous file (memfd_create), closed on exec.
word __l2t_memfd
    "l2t" drop 1 syscall.memfd_create
end

#__l2t_slurp [* | fd] -> [*, addr | len]
# The whole content of a file, from its start, as a new string (str_free
# frees it).
word __l2t_slurp
    with fd in
        fd @ 0 2 syscall.lseek 0 max
        dup 1 + strbuf_new
        with size sb in
            0 while dup size @ < do
                fd @ sb @ strbuf_data@ 2 pick + size @ 3 pick - 3 pick syscall.pread64
                dup 0 <= if drop break end
                +
            end
            sb @ 8 + swap !
            sb @ strbuf_detach
        end
    end
end

#__l2t_capture [*, fn | fd] -> [*, addr | len]
# Runs fn with the descriptor fd (1 or 2) sent to a new file, then pushes
# what fn wrote there.
word __l2t_capture
    __l2t_memfd
    over syscall.dup
    with fn fd m saved in
        m @ fd @ syscall.dup2 drop
        # (the fd is put back also when CODE ends the test, which then ends)
        fn @ __l2t_call
        saved @ fd @ syscall.dup2 drop
        saved @ syscall.close drop
        if m @ syscall.close drop __l2t_leave end
        m @ __l2t_slurp
        m @ syscall.close drop
    end
end

#__l2t_out_is [*, expected, expected_len, fn, loc, loc_len, expr, expr_len, fd, kind | kind_len] -> [*]
# assert-stdout / assert-stderr.
word __l2t_out_is
    with e en fn la ll ea el fd ka kl in
        fn @ fd @ __l2t_capture
        2dup e @ en @ streq if str_free __l2t_pass ret end
        la @ ll @ ea @ el @ ka @ kl @ __l2t_failhead
        2dup e @ en @ __l2t_strdiff
        str_free
    end
end

#__l2t_stdout_is [*, expected, expected_len, fn, loc, loc_len, expr | expr_len] -> [*]
# assert-stdout.
word __l2t_stdout_is 1 "assert-stdout" __l2t_out_is end

#__l2t_stderr_is [*, expected, expected_len, fn, loc, loc_len, expr | expr_len] -> [*]
# assert-stderr.
word __l2t_stderr_is 2 "assert-stderr" __l2t_out_is end

#__l2t_shared [* | size] -> [* | addr]
# A shared anonymous mapping (seen by child processes too).
word __l2t_shared
    0 swap 3 33 -1 0 mmap
end

#__l2t_wait [* | pid] -> [* | status]
# Waits for the child: its wait status.
word __l2t_wait
    with pid in
        __l2t_tmp 0 !
        begin
            pid @ __l2t_tmp 0 0 syscall.wait4
            -4 != if break end
        again
        __l2t_tmp @ 4294967295 band
    end
end

#__l2t_forked [* | fn] -> [*, status, returned, out, out_len, err | err_len]
# Runs fn in a child process on a copy of the stack (its output
# captured): the wait status, whether fn returned, and what it wrote to
# stdout and stderr (new strings).
word __l2t_forked
    __l2t_memfd __l2t_memfd 4096 __l2t_shared
    with fn ofd efd flag in
        flag @ 0 !
        syscall.fork
        dup 0 == if
            drop
            0 __l2t_slot swap !
            __l2t_forkchild 1 ! __l2t_childfail 0 !
            ofd @ 1 syscall.dup2 drop
            efd @ 2 syscall.dup2 drop
            fn @ call
            flag @ 1 !
            0 syscall.exit_group
        end
        __l2t_wait
        flag @ @
        ofd @ __l2t_slurp efd @ __l2t_slurp
        ofd @ syscall.close drop efd @ syscall.close drop
        flag @ 4096 munmap drop
    end
end

#__l2t_signame [* | sig] -> [*, addr | len]
# A signal's name.
word __l2t_signame
    match
        [1] => "SIGHUP"
        [2] => "SIGINT"
        [3] => "SIGQUIT"
        [4] => "SIGILL"
        [5] => "SIGTRAP"
        [6] => "SIGABRT"
        [7] => "SIGBUS"
        [8] => "SIGFPE"
        [9] => "SIGKILL"
        [10] => "SIGUSR1"
        [11] => "SIGSEGV"
        [12] => "SIGUSR2"
        [13] => "SIGPIPE"
        [14] => "SIGALRM"
        [15] => "SIGTERM"
        [_] => "a signal"
    end
end

#__l2t_how [*, status | returned] -> [*]
# Adds how a child process ended.
word __l2t_how
    if drop "    the code returned normally\n" __l2t_out ret end
    dup 127 band 0 == if
        "    the code exited with status " __l2t_out 8 shr 255 band __l2t_outi "\n" __l2t_out
    else
        127 band "    the code was ended by signal " __l2t_out dup __l2t_outi
        " (" __l2t_out __l2t_signame __l2t_out ")\n" __l2t_out
    end
end

#__l2t_child_out [*, out, out_len, err | err_len] -> [*]
# Adds what a child process wrote, then frees it.
word __l2t_child_out
    dup 0 > if "stderr" 2over __l2t_vstr end str_free
    dup 0 > if "stdout" 2over __l2t_vstr end str_free
end

#__l2t_raises [*, fn, loc, loc_len, expr | expr_len] -> [*]
# assert-raises.
word __l2t_raises
    with fn la ll ea el in
        fn @ __l2t_forked
        with st rv oa on xa xn in
            rv @ not st @ 0 != and if
                oa @ on @ str_free xa @ xn @ str_free __l2t_pass
            else
                la @ ll @ ea @ el @ "assert-raises" __l2t_failhead
                "    expected the code to fail (a signal or a nonzero exit status)\n" __l2t_out
                st @ rv @ __l2t_how
                oa @ on @ xa @ xn @ __l2t_child_out
            end
        end
    end
end

#__l2t_exits [*, code, fn, loc, loc_len, expr | expr_len] -> [*]
# assert-exits.
word __l2t_exits
    with code fn la ll ea el in
        fn @ __l2t_forked
        with st rv oa on xa xn in
            rv @ not st @ 127 band 0 == and st @ 8 shr 255 band code @ 255 band == and if
                oa @ on @ str_free xa @ xn @ str_free __l2t_pass
            else
                la @ ll @ ea @ el @ "assert-exits" __l2t_failhead
                "    expected the code to exit with status " __l2t_out code @ __l2t_outi "\n" __l2t_out
                st @ rv @ __l2t_how
                oa @ on @ xa @ xn @ __l2t_child_out
            end
        end
    end
end

#__l2t_signal [*, sig, fn, loc, loc_len, expr | expr_len] -> [*]
# assert-signal.
word __l2t_signal
    with sig fn la ll ea el in
        fn @ __l2t_forked
        with st rv oa on xa xn in
            rv @ not st @ 127 band sig @ == and st @ 127 band 0 != and if
                oa @ on @ str_free xa @ xn @ str_free __l2t_pass
            else
                la @ ll @ ea @ el @ "assert-signal" __l2t_failhead
                "    expected the code to be ended by signal " __l2t_out sig @ __l2t_outi
                " (" __l2t_out sig @ __l2t_signame __l2t_out ")\n" __l2t_out
                st @ rv @ __l2t_how
                oa @ on @ xa @ xn @ __l2t_child_out
            end
        end
    end
end

# The table of declared tests and their results.
struct L2tCase
    field name 8
    field name_len 8
    field suite 8
    field suite_len 8
    field file 8
    field file_len 8
    field line 8
    field flags 8
    field reason 8
    field reason_len 8
    field timeout 8
    field runs 8
    field body 8
    field arg 8
    field kind 8
    field be 8
    field ae 8
    field ba 8
    field aa 8
    field index 8
    field status 8
    field ns 8
    field msg 8
    field msg_len 8
    field out 8
    field out_len 8
    field err 8
    field err_len 8
    field checks 8
    field done 8
    field started 8
    field cases 8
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

#__l2t_gen [*, kind, lo, hi | target] -> [* | gen]
# A new generator.
word __l2t_gen
    with k lo hi t in
        32 halloc
        dup k @ ! dup 8 + lo @ ! dup 16 + hi @ ! dup 24 + t @ !
    end
end

#gen-int [*, lo | hi] -> [* | gen]
# Integers from lo to hi (signed, both included), shrunk towards 0 (or the
# bound nearest to it).
word gen-int
    2dup 0 -rot clamp
    with lo hi t in L2T_GEN_INT lo @ hi @ t @ __l2t_gen end
end

#gen-bool [*] -> [* | gen]
# 0 or 1, shrunk towards 0.
word gen-bool L2T_GEN_BOOL 0 1 0 __l2t_gen end

#gen-char [*] -> [* | gen]
# A printable ASCII character (32 to 126), shrunk towards 'a'.
word gen-char L2T_GEN_INT 32 126 'a' __l2t_gen end

#gen-string [*, min_len | max_len] -> [* | gen]
# A string of printable ASCII characters (two cells), its length from
# min_len to max_len, shrunk towards shorter strings of 'a's.
word gen-string
    with lo hi in L2T_GEN_STR lo @ hi @ 0 __l2t_gen end
end

#__l2t_gen@ [* | i] -> [* | gen]
# The i-th generator of the running property.
word __l2t_gen@ 8 * 8 + __l2t_gens @ + @ end

#__l2t_draw_int [*, lo | hi] -> [* | x]
# A random integer, one time in eight a bound or a value near 0.
word __l2t_draw_int
    with lo hi in
        __l2t_rng @ 8 rng_below 0 == if
            __l2t_rng @ 5 rng_below
            dup 0 == if drop lo @ ret end
            dup 1 == if drop hi @ ret end
            2 - 1 - lo @ hi @ clamp ret
        end
        __l2t_rng @ lo @ hi @ rng_range
    end
end

#__l2t_draw [* | i] -> [*]
# Draws the i-th value of a new case.
word __l2t_draw
    dup __l2t_gen@ swap 16 * __l2t_vals @ +
    with g s in
        g @ @ L2T_GEN_STR == if
            __l2t_rng @ g @ 8 + @ g @ 16 + @ rng_range
            dup 1 + halloc
            0 while dup 3 pick < do
                2dup + __l2t_rng @ 32 126 rng_range c!
                1 +
            end drop
            s @ swap ! s @ 8 + swap !
        else
            g @ 8 + @ g @ 16 + @ __l2t_draw_int s @ swap !
        end
    end
end

#__l2t_push_vals [*] -> [*, values ...]
# Pushes the values of the case at __l2t_pv.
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

#__l2t_casefail [*] -> [*]
# Counts a failure of the running test itself and starts its message with
# "FILE:LINE: " of the test.
word __l2t_casefail
    __l2t_slot @ dup if 16 + dup @ 1 + ! else drop end
    __l2t_cur @ dup L2tCase.file@ swap L2tCase.file_len@ __l2t_rel __l2t_out
    ":" __l2t_out __l2t_cur @ L2tCase.line@ __l2t_outi ": " __l2t_out
end

#__l2t_cells [* | n] -> [*]
# Adds "N value" or "N values".
word __l2t_cells
    dup __l2t_outi 1 == if " value" else " values" end __l2t_out
end

#__l2t_case_fails [* | vals] -> [* | failed]
# Runs the property's body on a case: whether a check failed.  While
# quiet, the case leaves the counts of checks as they were.
word __l2t_case_fails
    __l2t_pv swap !
    depth __l2t_slot @ 8 + @ __l2t_slot @ 16 + @
    with d0 p0 f0 in
        __l2t_push_vals
        __l2t_cur @ L2tCase.body@ __l2t_call if
            # (ended early: the case's values are still there)
            depth d0 @ - for drop end
            # abort-test or skip-test end the test; fail-test fails the case
            __l2t_slot @ 16 + @ f0 @ > not if 0 __l2t_quiet swap ! __l2t_leave end
            __l2t_slot @ 24 + 0 !
            0
        else
            depth d0 @ -
        end
        dup 0 < if
            0 __l2t_quiet swap !
            __l2t_casefail "the property's body took " __l2t_out dup neg __l2t_cells
            " it was not given\n    input: " __l2t_out drop
            __l2t_show_vals "\n" __l2t_out
            abort-test
        end
        dup 0 > if
            __l2t_casefail "the property's body left " __l2t_out dup __l2t_cells
            " on the data stack\n" __l2t_out
            for drop end
        else
            drop
        end
        __l2t_slot @ 16 + @ f0 @ >
        __l2t_quiet @ if
            __l2t_slot @ 8 + p0 @ !
            __l2t_slot @ 16 + f0 @ !
        end
    end
end

#__l2t_try [*, i, v0 | v1] -> [* | accepted]
# Tries the current case with value i replaced: when it fails too, it
# becomes the current case.
word __l2t_try
    with i v0 v1 in
        __l2t_tries @ 2000 > if 0 ret end
        __l2t_tries dup @ 1 + !
        __l2t_cand @ __l2t_vals @ __l2t_ngens @ 16 * memcpy 2drop
        __l2t_cand @ i @ 16 * + dup v0 @ ! 8 + v1 @ !
        __l2t_cand @ __l2t_case_fails if
            __l2t_vals @ __l2t_cand @ __l2t_ngens @ 16 * memcpy 2drop
            __l2t_shrinks dup @ 1 + !
            1
        else
            0
        end
    end
end

#__l2t_shrink_int [* | i] -> [* | improved]
# Tries values nearer the target: the target, then half way, a quarter
# of the way, ... from the current value.
word __l2t_shrink_int
    dup __l2t_gen@ 24 + @ over 16 * __l2t_vals @ + @
    with i t v in
        v @ t @ -
        begin
            dup 0 == if drop 0 ret end
            i @ v @ 2 pick - 0 __l2t_try if drop 1 ret end
            2 /
        again
    end
end

#__l2t_shrink_str [* | i] -> [* | improved]
# Tries shorter strings (the shortest allowed, half, one byte less at
# either end), then 'a' in place of each of the first 32 bytes.
word __l2t_shrink_str
    dup __l2t_gen@ 8 + @ over 16 * __l2t_vals @ + dup @ swap 8 + @
    with i lo s n in
        n @ lo @ > if
            i @ s @ lo @ __l2t_try if 1 ret end
            n @ 2 / lo @ > if i @ s @ n @ 2 / __l2t_try if 1 ret end end
            i @ s @ n @ 1 - __l2t_try if 1 ret end
            i @ s @ 1 + n @ 1 - __l2t_try if 1 ret end
        end
        0 while dup n @ 32 min < do
            s @ over + c@ 'a' != if
                n @ 1 + halloc s @ n @ memcpy drop
                dup 2 pick + 'a' c!
                i @ swap n @ __l2t_try if drop 1 ret end
            end
            1 +
        end drop
        0
    end
end

#__l2t_shrink [*] -> [*]
# Shrinks the failing case at __l2t_vals while some smaller one fails.
word __l2t_shrink
    begin
        0
        __l2t_ngens @ for
            __l2t_ngens @ r@ -
            dup __l2t_gen@ @
            dup L2T_GEN_STR == if drop __l2t_shrink_str else
                L2T_GEN_BOOL == if
                    dup 16 * __l2t_vals @ + @ 0 != if 0 0 __l2t_try else drop 0 end
                else
                    __l2t_shrink_int
                end
            end
            if drop 1 break end
        end
        not if break end
        __l2t_tries @ 2000 > if break end
    again
end

#__l2t_show_vals [*] -> [*]
# Adds the values of the current case, separated by commas.
word __l2t_show_vals
    0 while dup __l2t_ngens @ < do
        dup 0 > if ", " __l2t_out end
        dup 16 * __l2t_vals @ + over __l2t_gen@
        with s g in
            g @ @ L2T_GEN_STR == if s @ @ s @ 8 + @ __l2t_outq
            else s @ @ __l2t_outi end
        end
        1 +
    end drop
end

#__l2t_property [*] -> [*]
# Runs the property of the running test: up to its number of cases with
# random values; the first failing case is shrunk and reported (with the
# seed), then run again with its messages.
word __l2t_property
    __l2t_cur @ L2tCase.arg@ call __l2t_gens swap !
    __l2t_gens @ @ __l2t_ngens swap !
    __l2t_ngens @ 16 * dup halloc __l2t_vals swap ! halloc __l2t_cand swap !
    RNG_SIZE alloc
    __l2t_seed @ __l2t_cur @ L2tCase.index@ 1 + -7046029254386353131 * bxor
    xs64_init __l2t_rng swap !
    0 __l2t_tries swap ! 0 __l2t_shrinks swap !
    __l2t_cur @ L2tCase.runs@ dup 0 <= if drop 100 end
    with runs in
        1 __l2t_quiet swap !
        0
        runs @ for
            1 +
            __l2t_ngens @ for __l2t_ngens @ r@ - __l2t_draw end
            __l2t_slot @ 40 + over !
            __l2t_vals @ __l2t_case_fails if
                __l2t_shrink
                0 __l2t_quiet swap !
                __l2t_casefail "property falsified after " __l2t_out dup __l2t_outi " of " __l2t_out
                runs @ __l2t_outi " cases (seed " __l2t_out __l2t_seed @ __l2t_outi
                ", shrunk in " __l2t_out __l2t_shrinks @ __l2t_outi " steps)\n    input: " __l2t_out
                __l2t_show_vals "\n" __l2t_out
                __l2t_vals @ __l2t_case_fails drop
                neg break
            end
        end
        0 __l2t_quiet swap !
        0 > if __l2t_pass end
    end
end

# ---------------------------------------------------------------------------
#  Running a test (in its own process)
# ---------------------------------------------------------------------------

#__l2t_main_body [*] -> [*]
# The test itself: its row's values and its body, or its property.
word __l2t_main_body
    __l2t_cur @ L2tCase.kind@ 1 == if __l2t_property ret end
    __l2t_cur @ L2tCase.arg@ dup if call else drop end
    __l2t_cur @ L2tCase.body@ call
end

#__l2t_exec [* | case] -> [*]
# Runs a test, its fixtures and the stack checks; the result goes to the
# slot at __l2t_slot.
word __l2t_exec
    __l2t_cur swap !
    depth __l2t_rtop
    with d0 r0 in
        __l2t_cur @ L2tCase.be@ dup if
            __l2t_call if __l2t_slot @ 1 ! ret end
        else drop end
        depth 0
        with d1 r1 in
            r1 __l2t_rtop !
            &__l2t_main_body __l2t_call drop
            __l2t_rtop r1 @ - CT if drop 0 end dup 0 != if
                __l2t_casefail "the test changed the return stack by " __l2t_out
                8 / neg __l2t_outi " cells\n" __l2t_out
                __l2t_slot @ 1 ! ret
            end
            drop
            depth d0 @ < if
                __l2t_casefail "the test took " __l2t_out depth neg d0 @ + __l2t_cells
                " from the data stack that it was not given\n" __l2t_out
                __l2t_slot @ 1 ! ret
            end
            depth d1 @ -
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
        __l2t_cur @ L2tCase.ae@ dup if __l2t_call drop else drop end
        depth d0 @ - dup 0 != if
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

global __l2t_cases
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

#__l2t_casesel [* | i] -> [* | case]
# The i-th selected test.
word __l2t_casesel 8 * __l2t_sel @ + @ end

#__l2t_p [*, addr | len] -> [*]
# Adds to the report.
word __l2t_p __l2t_rsb @ -rot strbuf_append drop end

#__l2t_pc [* | byte] -> [*]
# Adds a byte to the report.
word __l2t_pc __l2t_rsb @ swap strbuf_append_char drop end

#__l2t_pi [* | n] -> [*]
# Adds a signed decimal number to the report.
word __l2t_pi __l2t_rsb @ swap strbuf_append_int drop end

#__l2t_flush [*] -> [*]
# Writes the report so far.
word __l2t_flush
    __l2t_outfd @ __l2t_rsb @ strbuf_str write_all drop
    __l2t_rsb @ strbuf_reset drop
end

#__l2t_col [* | code] -> [*]
# An ANSI color (SGR code; 0 resets) when the report is in color.
word __l2t_col
    __l2t_color @ 1 == if "\e[" __l2t_p __l2t_pi "m" __l2t_p else drop end
end

#__l2t_p2 [* | n] -> [*]
# Adds n as two digits.
word __l2t_p2 dup 10 < if '0' __l2t_pc end __l2t_pi end

#__l2t_p3 [* | n] -> [*]
# Adds n as three digits.
word __l2t_p3 dup 100 < if '0' __l2t_pc end __l2t_p2 end

#__l2t_pdur [* | ns] -> [*]
# Adds a duration: "0.42ms", "12.30ms" or "1.23s".
word __l2t_pdur
    dup 1000000000 < if
        10000 / dup 100 / __l2t_pi '.' __l2t_pc 100 % __l2t_p2 "ms" __l2t_p
    else
        10000000 / dup 100 / __l2t_pi '.' __l2t_pc 100 % __l2t_p2 "s" __l2t_p
    end
end

#__l2t_pms [* | ns] -> [*]
# Adds a duration in milliseconds with three decimals (for JSON; 0 with
# --no-timing).
word __l2t_pms
    __l2t_timing @ not if drop 0 end
    1000 / dup 1000 / __l2t_pi '.' __l2t_pc 1000 % __l2t_p3
end

#__l2t_psec [* | ns] -> [*]
# Adds a duration in seconds with three decimals (for JUnit; 0 with
# --no-timing).
word __l2t_psec
    __l2t_timing @ not if drop 0 end
    1000000 / dup 1000 / __l2t_pi '.' __l2t_pc 1000 % __l2t_p3
end

#__l2t_pid [* | case] -> [*]
# Adds a test's name: "SUITE/NAME", or "NAME" outside a suite.
word __l2t_pid
    dup L2tCase.suite_len@ 0 > if
        dup L2tCase.suite@ over L2tCase.suite_len@ __l2t_p "/" __l2t_p
    end
    dup L2tCase.name@ swap L2tCase.name_len@ __l2t_p
end

#__l2t_idstr [* | case] -> [*, addr | len]
# A test's name as a string (valid until the next call).
word __l2t_idstr
    __l2t_sb
    over L2tCase.suite_len@ 0 > if
        over L2tCase.suite@ 2 pick L2tCase.suite_len@ strbuf_append "/" strbuf_append
    end
    over L2tCase.name@ 2 pick L2tCase.name_len@ strbuf_append
    nip strbuf_str
end

#__l2t_ploc [* | case] -> [*]
# Adds "FILE:LINE" of a test.
word __l2t_ploc
    dup L2tCase.file@ over L2tCase.file_len@ __l2t_rel __l2t_p
    ":" __l2t_p L2tCase.line@ __l2t_pi
end

#__l2t_store [*, prev, body, arg, kind, name, name_len, suite, suite_len, file, file_len, line, flags, reason, reason_len, timeout, runs, be, ae, ba, aa | index] -> [* | prev]
# Copies what a test record pushed into the table of tests.
word __l2t_store
    with prev body arg kind na nl sa sl fa fl line flags ra rl tmo runs be ae ba aa idx in
        __l2t_cases @ idx @ L2tCase.size * +
        dup na @ L2tCase.name! dup nl @ L2tCase.name_len!
        dup sa @ L2tCase.suite! dup sl @ L2tCase.suite_len!
        dup fa @ L2tCase.file! dup fl @ L2tCase.file_len!
        dup line @ L2tCase.line! dup flags @ L2tCase.flags!
        dup ra @ L2tCase.reason! dup rl @ L2tCase.reason_len!
        dup tmo @ L2tCase.timeout! dup runs @ L2tCase.runs!
        dup body @ L2tCase.body! dup arg @ L2tCase.arg! dup kind @ L2tCase.kind!
        dup be @ L2tCase.be! dup ae @ L2tCase.ae!
        dup ba @ L2tCase.ba! dup aa @ L2tCase.aa!
        idx @ L2tCase.index!
        prev @
    end
end

#__l2t_collect [* | rec] -> [*]
# Reads the test records, from the newest one, into the table of tests.
word __l2t_collect
    0 __l2t_ncases swap !
    dup 0 == if drop ret end
    call
    dup 1 + __l2t_ncases swap !
    __l2t_ncases @ L2tCase.size * alloc __l2t_cases swap !
    __l2t_store
    begin
        dup 0 == if drop break end
        call __l2t_store
    again
end

#__l2t_class [*, c, p, pn | i] -> [*, matched | next]
# Matches the byte c against the class at p[i] ("[abc]", "[a-z]", "[!x]"):
# whether it matched, and the index after the class (i itself when the
# class has no "]").
word __l2t_class
    with c p pn i in
        i @ 1 + 0 0
        with j ng m in
            j @ pn @ < if p @ j @ + c@ '!' == if 1 ng swap ! j @ 1 + j swap ! end end
            j @
            with start in
                begin
                    j @ pn @ >= if 0 i @ ret end
                    p @ j @ + c@ ']' == j @ start @ > and if break end
                    j @ 2 + pn @ < if
                        p @ j @ + 1 + c@ '-' == p @ j @ + 2 + c@ ']' != and
                    else
                        0
                    end
                    if
                        c @ p @ j @ + c@ >= c @ p @ j @ + 2 + c@ <= and if 1 m swap ! end
                        j @ 3 + j swap !
                    else
                        c @ p @ j @ + c@ == if 1 m swap ! end
                        j @ 1 + j swap !
                    end
                again
                m @ ng @ if not end j @ 1 +
            end
        end
    end
end

#__l2t_glob [*, s, sn, p | pn] -> [* | flag]
# Whether the string matches the glob pattern: * any run of bytes, ? any
# byte, [...] a class of bytes.
word __l2t_glob
    with s sn p pn in
        0 0 -1 0
        with si pi star mark in
            begin
                si @ sn @ >= if break end
                pi @ pn @ < if p @ pi @ + c@ else 0 end
                with pc in
                    pi @ pn @ < pc @ '*' == and if
                        pi @ star swap ! si @ mark swap ! pi @ 1 + pi swap !
                    else
                        0
                        pi @ pn @ < if
                            pc @ '?' == if
                                drop 1 pi @ 1 + pi swap !
                            else
                                pc @ '[' == if
                                    s @ si @ + c@ p @ pn @ pi @ __l2t_class
                                    dup pi @ == if
                                        2drop
                                        s @ si @ + c@ '[' == if drop 1 pi @ 1 + pi swap ! end
                                    else
                                        swap if pi swap ! drop 1 else drop end
                                    end
                                else
                                    s @ si @ + c@ pc @ == if drop 1 pi @ 1 + pi swap ! end
                                end
                            end
                        end
                        if
                            si @ 1 + si swap !
                        else
                            star @ 0 < if 0 ret end
                            star @ 1 + pi swap ! mark @ 1 + dup mark swap ! si swap !
                        end
                    end
                end
            again
            begin
                pi @ pn @ < if p @ pi @ + c@ '*' == else 0 end
                not if break end
                pi @ 1 + pi swap !
            again
            pi @ pn @ ==
        end
    end
end

#__l2t_matches [* | case] -> [* | flag]
# Whether the patterns select a test (all do when there are none): a glob
# of its full name or of its name, or a part of its full name.
word __l2t_matches
    __l2t_npats @ 0 == if drop 1 ret end
    with c in
        0 while dup __l2t_npats @ < do
            dup 16 * __l2t_pats @ + dup @ swap 8 + @
            with pa pn in
                c @ __l2t_idstr pa @ pn @ __l2t_glob
                c @ dup L2tCase.name@ swap L2tCase.name_len@ pa @ pn @ __l2t_glob or
                c @ __l2t_idstr pa @ pn @ find 0 >= or
                if drop 1 ret end
            end
            1 +
        end
        drop 0
    end
end

#__l2t_select [*] -> [*]
# The selected tests, in the order of their declarations: those the
# patterns select, and of these only the @only ones when there are any.
word __l2t_select
    __l2t_ncases @ 1 max 8 * alloc __l2t_sel swap !
    0 __l2t_nsel swap !
    0 __l2t_only swap !
    0 while dup __l2t_ncases @ < do
        dup L2tCase.size * __l2t_cases @ +
        dup __l2t_matches if
            dup L2tCase.flags@ L2T_ONLY band if 1 __l2t_only swap ! end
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
        __l2t_nsel @ over - __l2t_only swap !
        __l2t_nsel swap !
    end
end

# ---------------------------------------------------------------------------
#  The command line
# ---------------------------------------------------------------------------

#__l2t_cpus [*] -> [* | n]
# The number of CPUs this process may run on (sched_getaffinity), at
# least 1.
:asm __l2t_cpus {
    sub rsp, 128
    xor edi, edi
    mov esi, 128
    mov rdx, rsp
    mov eax, 204
    syscall
    xor ecx, ecx
    xor edx, edx
.next:
    cmp rdx, rax
    jge .done
    popcnt r8, qword [rsp + rdx]
    add rcx, r8
    add rdx, 8
    jmp .next
.done:
    add rsp, 128
    mov eax, 1
    test rcx, rcx
    cmovz rcx, rax
    sub r12, 8
    mov [r12], rcx
}
;

#__l2t_usage [*] -> [*]
# Prints the options.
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
  --seed N             the seed of the properties' random inputs
  --no-fork            run the tests in this process, one at a time (a
                       crash ends the run; no time limits)
  --no-timing          no durations in the report
  --slowest N          list the N slowest tests (default 5; 0: none)
  --show-output        show what passing tests wrote, too
  --color WHEN         auto (default), always or never; NO_COLOR is honored
  -h, --help           this help
Options in the environment variable L2TEST_OPTS come before the command line's.
" write_buf
end

#__l2t_is [*, addr | len] -> [* | flag]
# Whether the option being read is the string.
word __l2t_is __l2t_oa @ __l2t_on @ streq end

#__l2t_bad_arg [*, msg | msg_len] -> [*]
# Reports a mistake on the command line and exits with status 2.
word __l2t_bad_arg
    __l2t_progname @ __l2t_progname_len @ ewrite_buf ": " ewrite_buf
    ewrite_buf __l2t_oa @ __l2t_on @ ewrite_buf ecr
    2 exit
end

#__l2t_value [*] -> [*, addr | len]
# The value of the option being read: after its "=", or the next argument.
word __l2t_value
    __l2t_hasval @ if __l2t_va @ __l2t_vn @ ret end
    __l2t_argi @ __l2t_ac @ >= if "a value is missing after " __l2t_bad_arg 0 0 ret end
    __l2t_argi @ __l2t_av@
    __l2t_argi dup @ 1 + !
end

#__l2t_int [*, addr | len] -> [* | n]
# A number given on the command line.
word __l2t_int
    toint? not if drop "a number is expected after " __l2t_bad_arg 0 end
end

#__l2t_set_format [*, addr | len] -> [*]
# --format.
word __l2t_set_format
    2dup "human" streq if 2drop 0 __l2t_format swap ! ret end
    2dup "tap" streq if 2drop 1 __l2t_format swap ! ret end
    2dup "json" streq if 2drop 2 __l2t_format swap ! ret end
    2dup "junit" streq if 2drop 3 __l2t_format swap ! ret end
    2drop "the format is human, tap, json or junit: " __l2t_bad_arg
end

#__l2t_set_color [*, addr | len] -> [*]
# --color.
word __l2t_set_color
    2dup "auto" streq if 2drop -1 __l2t_color swap ! ret end
    2dup "always" streq if 2drop 1 __l2t_color swap ! ret end
    2dup "never" streq if 2drop 0 __l2t_color swap ! ret end
    2drop "--color is auto, always or never: " __l2t_bad_arg
end

#__l2t_set_output [*, addr | len] -> [*]
# -o FILE: the report goes to the file.
word __l2t_set_output
    dup 1 + alloc dup >r -rot memcpy 2drop
    r> 577 420 syscall.open
    dup 0 < if drop "cannot write the file of " __l2t_bad_arg ret end
    __l2t_outfd swap !
end

#__l2t_add_pattern [*, addr | len] -> [*]
# Adds a pattern.
word __l2t_add_pattern
    __l2t_npats @ 64 >= if 2drop ret end
    __l2t_pats @ __l2t_npats @ 16 * + tuck 8 + swap ! swap !
    __l2t_npats dup @ 1 + !
end

#__l2t_opt [*, addr | len] -> [*]
# Reads one argument.
word __l2t_opt
    0 __l2t_hasval swap !
    2dup __l2t_on swap ! __l2t_oa swap !
    over c@ '-' != over 1 <= or if __l2t_add_pattern ret end
    2dup "--" streq if 2drop ret end
    over 1 + c@ '-' == if
        2dup '=' indexof dup 0 > if
            1 __l2t_hasval swap !
            2 pick over + 1 + __l2t_va swap !
            2dup - 1 - __l2t_vn swap !
            # (the name: up to the '=')
            __l2t_on swap ! 2drop
        else
            drop 2drop
        end
    else
        2drop
    end
    "-h" __l2t_is "--help" __l2t_is or if __l2t_usage 0 exit end
    "--list" __l2t_is if 1 __l2t_listonly swap ! ret end
    "-x" __l2t_is "--stop-on-fail" __l2t_is or "--exitfirst" __l2t_is or if 1 __l2t_stop swap ! ret end
    "-v" __l2t_is "--verbose" __l2t_is or if 2 __l2t_verbosity swap ! ret end
    "-q" __l2t_is "--quiet" __l2t_is or if 0 __l2t_verbosity swap ! ret end
    "--tap" __l2t_is if 1 __l2t_format swap ! ret end
    "--json" __l2t_is if 2 __l2t_format swap ! ret end
    "--junit" __l2t_is if 3 __l2t_format swap ! ret end
    "--format" __l2t_is if __l2t_value __l2t_set_format ret end
    "-o" __l2t_is "--output" __l2t_is or if __l2t_value __l2t_set_output ret end
    "-j" __l2t_is "--jobs" __l2t_is or if __l2t_value __l2t_int __l2t_jobs swap ! ret end
    "--timeout" __l2t_is if __l2t_value __l2t_int __l2t_timeout swap ! ret end
    "--seed" __l2t_is if __l2t_value __l2t_int __l2t_seed swap ! 1 __l2t_seed_given swap ! ret end
    "--no-fork" __l2t_is if 1 __l2t_nofork swap ! ret end
    "--no-timing" __l2t_is if 0 __l2t_timing swap ! ret end
    "--slowest" __l2t_is if __l2t_value __l2t_int __l2t_slowest swap ! ret end
    "--show-output" __l2t_is if 1 __l2t_showout swap ! ret end
    "--color" __l2t_is if __l2t_value __l2t_set_color ret end
    "--no-color" __l2t_is if 0 __l2t_color swap ! ret end
    __l2t_on @ 2 > if __l2t_oa @ __l2t_on @ "-j" startswith else 0 end if
        __l2t_oa @ 2 + __l2t_on @ 2 - __l2t_int __l2t_jobs swap ! ret
    end
    "unknown option " __l2t_bad_arg
end

const L2T_MAX_ARGS 256

#__l2t_args [*] -> [*]
# Reads the options: those in the environment variable L2TEST_OPTS
# (separated by spaces), then the command line's.
word __l2t_args
    L2T_MAX_ARGS 16 * alloc __l2t_av swap !
    0 __l2t_ac swap !
    "L2TEST_OPTS" getenv if __l2t_split_args else 2drop end
    1 while dup argc < do dup argv@ dup strlen __l2t_av_add 1 + end drop
    0 __l2t_argi swap !
    begin
        __l2t_argi @ __l2t_ac @ >= if break end
        __l2t_argi @ __l2t_av@
        __l2t_argi dup @ 1 + !
        __l2t_opt
    again
    __l2t_jobs @ 1 < if __l2t_cpus __l2t_jobs swap ! end
end


#__l2t_av_add [*, addr | len] -> [*]
# Adds an argument to read (up to L2T_MAX_ARGS).
word __l2t_av_add
    __l2t_ac @ L2T_MAX_ARGS >= if 2drop ret end
    __l2t_av @ __l2t_ac @ 16 * + tuck 8 + swap ! swap !
    __l2t_ac dup @ 1 + !
end

#__l2t_av@ [* | i] -> [*, addr | len]
# The i-th argument to read.
word __l2t_av@ 16 * __l2t_av @ + dup @ swap 8 + @ end

#__l2t_split_args [*, addr | len] -> [*]
# Adds the words of a text (separated by spaces and tabs) as arguments.
word __l2t_split_args
    with a n in
        0 0
        while dup n @ < do
            a @ over + c@ dup 32 == swap 9 == or if
                2dup < if a @ 2 pick + over 3 pick - __l2t_av_add end
                nip dup 1 + swap
            end
            1 +
        end
        2dup < if a @ 2 pick + over 3 pick - __l2t_av_add end
        2drop
    end
end

#__l2t_env_set? [*, name | name_len] -> [* | flag]
# Whether an environment variable is set and not empty.
word __l2t_env_set?
    getenv if nip 0 > else 2drop 0 end
end

#__l2t_isatty [* | fd] -> [* | flag]
# Whether the descriptor is a terminal.
word __l2t_isatty
    21505 64 alloc dup >r syscall.ioctl 0 == r> 64 free
end

#__l2t_defaults [*] -> [*]
# The options' defaults and the runner's buffers.
word __l2t_defaults
    4096 strbuf_new __l2t_rsb swap !
    1 __l2t_outfd swap !
    1 __l2t_verbosity swap !
    60000 __l2t_timeout swap !
    1 __l2t_timing swap !
    -1 __l2t_color swap !
    5 __l2t_slowest swap !
    __l2t_cpus __l2t_jobs swap !
    64 16 * alloc __l2t_pats swap !
    512 8 * alloc __l2t_ran_fx swap !
    4096 alloc dup 4096 syscall.getcwd 0 > if
        dup __l2t_cwd swap ! strlen __l2t_cwd_len swap !
    else
        drop
    end
    0 argv@ dup strlen
    2dup '/' __l2t_rindex 1 + dup >r - swap r> + swap
    __l2t_progname_len swap ! __l2t_progname swap !
end

#__l2t_rindex [*, addr, len | byte] -> [* | index]
# The index of the last occurrence of the byte, or -1.
word __l2t_rindex
    with a n b in
        n @ while dup 0 > do
            1 - a @ over + c@ b @ == if ret end
        end
        drop -1
    end
end

# ---------------------------------------------------------------------------
#  Reports
# ---------------------------------------------------------------------------

#__l2t_bad? [* | status] -> [* | flag]
# Whether a result fails the run.
word __l2t_bad? dup L2T_FAIL == swap L2T_XPASSED == or end

#__l2t_tag [* | status] -> [*, addr | len]
# A result's tag.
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

#__l2t_tagcol [* | status] -> [* | sgr]
# A result's color.
word __l2t_tagcol
    match
        [1] => 32
        [2 | 5] => 31
        [3 | 4] => 33
        [_] => 36
    end
end

#__l2t_word [* | status] -> [*, addr | len]
# A result's name in the summary and in JSON.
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

#__l2t_pindent [*, addr, len, prefix | prefix_len] -> [*]
# Adds a text with the prefix before each line, and a final newline.
word __l2t_pindent
    with a n pa pn in
        n @ 0 == if ret end
        1
        0 while dup n @ < do
            swap if pa @ pn @ __l2t_p end
            a @ over + c@ dup __l2t_pc 10 == swap 1 +
        end
        drop
        not if "\n" __l2t_p end
    end
end

#__l2t_human_one [* | case] -> [*]
# A test's character (or line, with -v) as it ends.
word __l2t_human_one
    __l2t_verbosity @ 0 == if drop ret end
    dup L2tCase.status@
    with c s in
        __l2t_verbosity @ 1 == if
            s @ __l2t_tagcol __l2t_col
            s @ match
                [1] => '.' [2] => 'F' [3] => 's' [4] => 'x' [5] => 'X' [_] => 't'
            end
            __l2t_pc 0 __l2t_col
            __l2t_dots dup @ 1 + ! __l2t_dots @ 64 % 0 == if "\n" __l2t_p end
            ret
        end
        s @ __l2t_tagcol __l2t_col s @ __l2t_tag __l2t_p 0 __l2t_col
        s @ __l2t_tag nip 5 swap - 1 + for 32 __l2t_pc end
        c @ __l2t_pid
        __l2t_timing @ if
            "  " __l2t_p 2 __l2t_col "(" __l2t_p c @ L2tCase.ns@ __l2t_pdur ")" __l2t_p 0 __l2t_col
        end
        s @ L2T_SKIPPED == s @ L2T_XFAILED == or s @ L2T_TODOED == or if
            c @ L2tCase.reason_len@ 0 > if
                ": " __l2t_p c @ L2tCase.reason@ c @ L2tCase.reason_len@ __l2t_p
            end
        end
        "\n" __l2t_p
    end
end

#__l2t_tap_one [*, case | n] -> [*]
# A test's TAP line (and its YAML block when it failed).
word __l2t_tap_one
    with c n in
        c @ L2tCase.status@
        with s in
            s @ L2T_PASS == s @ L2T_SKIPPED == or if "ok " else "not ok " end __l2t_p
            n @ __l2t_pi " - " __l2t_p c @ __l2t_pid
            s @ L2T_SKIPPED == if
                " # SKIP" __l2t_p
                c @ L2tCase.reason_len@ 0 > if " " __l2t_p c @ L2tCase.reason@ c @ L2tCase.reason_len@ __l2t_p end
            end
            s @ L2T_XFAILED == s @ L2T_TODOED == or c @ L2tCase.flags@ L2T_TODO band s @ L2T_PASS == and or if
                " # TODO" __l2t_p
                c @ L2tCase.reason_len@ 0 > if " " __l2t_p c @ L2tCase.reason@ c @ L2tCase.reason_len@ __l2t_p end
            end
            "\n" __l2t_p
            s @ __l2t_bad? if
                "  ---\n  at: " __l2t_p c @ __l2t_ploc "\n" __l2t_p
                __l2t_timing @ if "  duration_ms: " __l2t_p c @ L2tCase.ns@ __l2t_pms "\n" __l2t_p end
                c @ L2tCase.msg_len@ 0 > if
                    "  message: |\n" __l2t_p c @ L2tCase.msg@ c @ L2tCase.msg_len@ "    " __l2t_pindent
                end
                c @ L2tCase.out_len@ 0 > if
                    "  stdout: |\n" __l2t_p c @ L2tCase.out@ c @ L2tCase.out_len@ "    " __l2t_pindent
                end
                c @ L2tCase.err_len@ 0 > if
                    "  stderr: |\n" __l2t_p c @ L2tCase.err@ c @ L2tCase.err_len@ "    " __l2t_pindent
                end
                "  ...\n" __l2t_p
            end
        end
    end
end

#__l2t_flush_ready [*] -> [*]
# Reports the tests that ended, in their order, as far as all before them
# ended.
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

#__l2t_count [* | status] -> [* | n]
# How many selected tests ended with the status.
word __l2t_count
    0 0 while dup __l2t_nsel @ < do
        dup __l2t_casesel dup L2tCase.done@ swap L2tCase.status@ 4 pick == and
        if swap 1 + swap end
        1 +
    end
    drop nip
end

#__l2t_ndone [*] -> [* | n]
# How many selected tests ended.
word __l2t_ndone
    0 0 while dup __l2t_nsel @ < do
        dup __l2t_casesel L2tCase.done@ if swap 1 + swap end
        1 +
    end
    drop
end

#__l2t_has_props [*] -> [* | flag]
# Whether a selected test that ran is a property.
word __l2t_has_props
    0 while dup __l2t_nsel @ < do
        dup __l2t_casesel dup L2tCase.kind@ 1 == swap L2tCase.started@ and if drop 1 ret end
        1 +
    end
    drop 0
end

#__l2t_details [* | case] -> [*]
# A failed test's messages and output.
word __l2t_details
    with c in
        "\n" __l2t_p
        c @ L2tCase.status@ dup __l2t_tagcol __l2t_col 1 __l2t_col __l2t_tag __l2t_p 0 __l2t_col
        " " __l2t_p c @ __l2t_pid " (" __l2t_p c @ __l2t_ploc ")\n" __l2t_p
        c @ L2tCase.msg@ c @ L2tCase.msg_len@ "  " __l2t_pindent
        c @ L2tCase.out_len@ 0 > if
            "  stdout:\n" __l2t_p c @ L2tCase.out@ c @ L2tCase.out_len@ "    " __l2t_pindent
        end
        c @ L2tCase.err_len@ 0 > if
            "  stderr:\n" __l2t_p c @ L2tCase.err@ c @ L2tCase.err_len@ "    " __l2t_pindent
        end
    end
end

#__l2t_slowest_list [*] -> [*]
# The slowest tests, slowest first.
word __l2t_slowest_list
    __l2t_nsel @ 8 * alloc
    with order in
        0 while dup __l2t_nsel @ < do
            dup __l2t_casesel order @ 2 pick 8 * + swap ! 1 +
        end
        drop
        # a selection sort of the first N by duration
        0 while dup __l2t_slowest @ < over __l2t_nsel @ < and do
            dup dup 1 + while dup __l2t_nsel @ < do
                order @ over 8 * + @ L2tCase.ns@ order @ 3 pick 8 * + @ L2tCase.ns@ > if nip dup end
                1 +
            end
            drop
            order @ 2 pick 8 * + order @ 2 pick 8 * +
            2dup @ swap @ rot swap ! !
            drop
            1 +
        end
        drop
        "\nslowest:\n" __l2t_p
        0 while dup __l2t_slowest @ < over __l2t_nsel @ < and do
            order @ over 8 * + @
            dup L2tCase.started@ if
                "  " __l2t_p dup L2tCase.ns@ __l2t_pdur "  " __l2t_p __l2t_pid "\n" __l2t_p
            else
                drop
            end
            1 +
        end
        drop
        order @ __l2t_nsel @ 8 * free
    end
end

#__l2t_summary [*] -> [*]
# The last line: how many tests ended how, and the time taken.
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

#__l2t_human_end [*] -> [*]
# The end of the human report: the failures, the slowest tests, the
# summary.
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

#__l2t_pj [*, addr | len] -> [*]
# Adds a JSON string.
word __l2t_pj
    with a n in
        '"' __l2t_pc
        0 while dup n @ < do
            a @ over + c@
            dup '"' == if drop "\\\"" __l2t_p else
                dup '\\' == if drop "\\\\" __l2t_p else
                    dup 10 == if drop "\\n" __l2t_p else
                        dup 9 == if drop "\\t" __l2t_p else
                            dup 13 == if drop "\\r" __l2t_p else
                                dup 32 < if
                                    "\\u00" __l2t_p dup 4 shr __l2t_hexdigit __l2t_pc 15 band __l2t_hexdigit __l2t_pc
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

#__l2t_json_end [*] -> [*]
# The JSON report.
word __l2t_json_end
    "{\"tests\": [" __l2t_p
    0 0 while dup __l2t_nsel @ < do
        dup __l2t_casesel dup L2tCase.done@ if
            rot dup if "," __l2t_p end 1 + -rot
            with c in
                "\n  {\"id\": " __l2t_p c @ __l2t_idstr __l2t_pj
                ", \"name\": " __l2t_p c @ L2tCase.name@ c @ L2tCase.name_len@ __l2t_pj
                ", \"suite\": " __l2t_p c @ L2tCase.suite@ c @ L2tCase.suite_len@ __l2t_pj
                ", \"file\": " __l2t_p c @ L2tCase.file@ c @ L2tCase.file_len@ __l2t_rel __l2t_pj
                ", \"line\": " __l2t_p c @ L2tCase.line@ __l2t_pi
                ", \"status\": " __l2t_p c @ L2tCase.status@ __l2t_word __l2t_pj
                ", \"duration_ms\": " __l2t_p c @ L2tCase.ns@ __l2t_pms
                ", \"checks\": " __l2t_p c @ L2tCase.checks@ __l2t_pi
                c @ L2tCase.kind@ 1 == if ", \"cases\": " __l2t_p c @ L2tCase.cases@ __l2t_pi end
                ", \"message\": " __l2t_p c @ L2tCase.msg@ c @ L2tCase.msg_len@ __l2t_pj
                ", \"stdout\": " __l2t_p c @ L2tCase.out@ c @ L2tCase.out_len@ __l2t_pj
                ", \"stderr\": " __l2t_p c @ L2tCase.err@ c @ L2tCase.err_len@ __l2t_pj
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

#__l2t_px [*, addr | len] -> [*]
# Adds text escaped for XML (control characters other than tab and
# newline dropped).
word __l2t_px
    with a n in
        0 while dup n @ < do
            a @ over + c@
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

#__l2t_firstline [*, addr | len] -> [*, addr | len]
# The first line of a text.
word __l2t_firstline
    2dup 10 indexof dup 0 >= if nip else drop end
end

#__l2t_same_suite [*, a | b] -> [* | flag]
# Whether two tests are in the same suite.
word __l2t_same_suite
    over L2tCase.suite@ 2 pick L2tCase.suite_len@
    2 pick L2tCase.suite@ 3 pick L2tCase.suite_len@ streq nip nip
end

#__l2t_junit_case [* | case] -> [*]
# A <testcase> element.
word __l2t_junit_case
    with c in
        "    <testcase classname=\"" __l2t_p
        c @ L2tCase.suite_len@ 0 > if c @ L2tCase.suite@ c @ L2tCase.suite_len@ else __l2t_progname @ __l2t_progname_len @ end __l2t_px
        "\" name=\"" __l2t_p c @ L2tCase.name@ c @ L2tCase.name_len@ __l2t_px
        "\" file=\"" __l2t_p c @ L2tCase.file@ c @ L2tCase.file_len@ __l2t_rel __l2t_px
        "\" line=\"" __l2t_p c @ L2tCase.line@ __l2t_pi
        "\" time=\"" __l2t_p c @ L2tCase.ns@ __l2t_psec "\">\n" __l2t_p
        c @ L2tCase.status@
        dup __l2t_bad? if
            "      <failure message=\"" __l2t_p
            dup L2T_XPASSED == if "the test passed, but it is marked @xfail" else
                c @ L2tCase.msg@ c @ L2tCase.msg_len@ __l2t_firstline
            end
            __l2t_px "\">" __l2t_p
            c @ L2tCase.msg@ c @ L2tCase.msg_len@ __l2t_px "</failure>\n" __l2t_p
        else
            dup L2T_PASS != if
                "      <skipped message=\"" __l2t_p
                dup __l2t_word __l2t_px
                c @ L2tCase.reason_len@ 0 > if ": " __l2t_p c @ L2tCase.reason@ c @ L2tCase.reason_len@ __l2t_px end
                "\"/>\n" __l2t_p
            end
        end
        drop
        c @ L2tCase.out_len@ 0 > if
            "      <system-out>" __l2t_p c @ L2tCase.out@ c @ L2tCase.out_len@ __l2t_px "</system-out>\n" __l2t_p
        end
        c @ L2tCase.err_len@ 0 > if
            "      <system-err>" __l2t_p c @ L2tCase.err@ c @ L2tCase.err_len@ __l2t_px "</system-err>\n" __l2t_p
        end
        "    </testcase>\n" __l2t_p
    end
end

#__l2t_suite_first? [* | i] -> [* | flag]
# Whether the i-th selected test is the first ended one of its suite.
word __l2t_suite_first?
    dup __l2t_casesel
    with i c in
        0 while dup i @ < do
            dup __l2t_casesel dup L2tCase.done@ swap c @ __l2t_same_suite and if drop 0 ret end
            1 +
        end
        drop 1
    end
end

#__l2t_junit_end [*] -> [*]
# The JUnit XML report: a <testsuite> per suite.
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
                with first in
                    0 0 0 0
                    with nt nf ns t in
                        0 while dup __l2t_nsel @ < do
                            dup __l2t_casesel dup L2tCase.done@ over first @ __l2t_same_suite and if
                                nt @ 1 + nt swap !
                                dup L2tCase.ns@ t @ + t swap !
                                L2tCase.status@ dup __l2t_bad? if nf @ 1 + nf swap ! end
                                dup L2T_PASS != swap __l2t_bad? not and if ns @ 1 + ns swap ! end
                            else
                                drop
                            end
                            1 +
                        end
                        drop
                        "  <testsuite name=\"" __l2t_p
                        first @ L2tCase.suite_len@ 0 > if first @ L2tCase.suite@ first @ L2tCase.suite_len@ else __l2t_progname @ __l2t_progname_len @ end __l2t_px
                        "\" tests=\"" __l2t_p nt @ __l2t_pi
                        "\" failures=\"" __l2t_p nf @ __l2t_pi
                        "\" errors=\"0\" skipped=\"" __l2t_p ns @ __l2t_pi
                        "\" time=\"" __l2t_p t @ __l2t_psec "\">\n" __l2t_p
                        0 while dup __l2t_nsel @ < do
                            dup __l2t_casesel dup L2tCase.done@ over first @ __l2t_same_suite and if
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

#__l2t_list [*] -> [*]
# --list: the selected tests' names.
word __l2t_list
    0 while dup __l2t_nsel @ < do
        dup __l2t_casesel __l2t_pid "\n" __l2t_p
        1 +
    end
    drop
    __l2t_flush
end

#__l2t_color_auto [*] -> [*]
# Decides on color: never with NO_COLOR, TERM=dumb, a report that is not
# for a person, or one that is not written to a terminal.
word __l2t_color_auto
    __l2t_color @ 0 >= if ret end
    0 __l2t_color swap !
    __l2t_format @ 0 != if ret end
    "NO_COLOR" __l2t_env_set? if ret end
    "TERM" getenv if "dumb" streq if ret end else 2drop end
    __l2t_outfd @ __l2t_isatty if 1 __l2t_color swap ! end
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

#__l2t_job [* | i] -> [* | job]
# The i-th job.
word __l2t_job 64 * __l2t_jobtab @ + end

#__l2t_free_job [*] -> [* | job]
# A job not in use.
word __l2t_free_job
    0 while dup __l2t_jobs @ < do
        dup __l2t_job @ 0 == if __l2t_job ret end
        1 +
    end
    drop 0
end

#__l2t_by_pid [* | pid] -> [* | job]
# The job of a process, or 0.
word __l2t_by_pid
    0 while dup __l2t_jobs @ < do
        dup __l2t_job @ 2 pick == if nip __l2t_job ret end
        1 +
    end
    2drop 0
end

#__l2t_sigblock [* | how] -> [*]
# Blocks (how 0) or unblocks (1) SIGCHLD.
word __l2t_sigblock
    __l2t_sigset 65536 !
    __l2t_sigset 0 8 syscall.rt_sigprocmask drop
end

#__l2t_sigwait [* | ns] -> [*]
# Waits for a child process to end, at most ns nanoseconds.
word __l2t_sigwait
    dup 1000000000 / __l2t_ts swap !
    1000000000 % __l2t_ts 8 + swap !
    __l2t_sigset 65536 !
    __l2t_sigset 0 __l2t_ts 8 syscall.rt_sigtimedwait drop
end

#__l2t_child [*, case | job] -> [*]
# In the test's new process: runs the test, its output in the job's files
# and its result in the job's slot, then exits.
word __l2t_child
    with c j in
        2 __l2t_noset 0 8 syscall.rt_sigprocmask drop
        0 0 syscall.setpgid drop
        "/dev/null" drop 0 0 syscall.open
        dup 0 >= if dup 0 syscall.dup2 drop syscall.close drop else drop end
        j @ 32 + @ 1 syscall.dup2 drop
        j @ 40 + @ 2 syscall.dup2 drop
        j @ 48 + @ __l2t_slot swap !
        c @ __l2t_exec
        0 syscall.exit_group drop
    end
end

#__l2t_prepare [*, case | job] -> [*]
# Gets a job ready for a test.
word __l2t_prepare
    with c j in
        c @ 1 L2tCase.started!
        j @ 48 + @ L2T_SLOT_HDR memzero
        __l2t_memfd j @ 32 + swap !
        __l2t_memfd j @ 40 + swap !
        j @ 8 + c @ !
        j @ 56 + 0 !
        monotonic_ns j @ 16 + swap !
        c @ L2tCase.timeout@ dup 0 == if drop __l2t_timeout @ end
        dup 0 > if 1000000 * j @ 16 + @ + else drop 9223372036854775807 end
        j @ 24 + swap !
    end
end

#__l2t_start [* | case] -> [*]
# Starts a test in a new process.
word __l2t_start
    __l2t_free_job
    with c j in
        c @ j @ __l2t_prepare
        syscall.fork
        dup 0 == if drop c @ j @ __l2t_child 0 end
        dup 0 < if
            drop
            j @ 32 + @ syscall.close drop j @ 40 + @ syscall.close drop
            c @ L2T_FAIL L2tCase.status!
            "the runner could not start a process for the test"
            c @ swap L2tCase.msg_len! c @ swap L2tCase.msg!
            c @ 1 L2tCase.done!
            1 __l2t_failed_any swap !
            ret
        end
        dup dup syscall.setpgid drop
        j @ swap !
        __l2t_running dup @ 1 + !
    end
end

#__l2t_sbloc [*, sb | case] -> [* | sb]
# Adds "FILE:LINE: " of a test to a string buffer.
word __l2t_sbloc
    with c in
        c @ L2tCase.file@ c @ L2tCase.file_len@ __l2t_rel strbuf_append
        ":" strbuf_append c @ L2tCase.line@ strbuf_append_int ": " strbuf_append
    end
end

#__l2t_fx_ran? [* | fn] -> [* | flag]
# Whether a fixture of the runner already ran.
word __l2t_fx_ran?
    0 while dup __l2t_nran_fx @ < do
        dup 8 * __l2t_ran_fx @ + @ 2 pick == if 2drop 1 ret end
        1 +
    end
    2drop 0
end

#__l2t_fx_run [* | fn] -> [*]
# Runs a fixture of the runner (before-all, after-all) once.
word __l2t_fx_run
    dup __l2t_fx_ran? if drop ret end
    __l2t_nran_fx @ 512 < if
        dup __l2t_ran_fx @ __l2t_nran_fx @ 8 * + swap !
        __l2t_nran_fx dup @ 1 + !
    end
    # (its checks count in a slot of its own: one that fails fails the run)
    __l2t_fxslot @ 0 == if L2T_SLOT_SIZE halloc __l2t_fxslot swap ! end
    __l2t_fxslot @ L2T_SLOT_HDR memzero
    __l2t_fxslot @ __l2t_slot swap !
    depth >r __l2t_call drop
    depth r> - dup 0 > if for drop end else drop end
    0 __l2t_slot swap !
    __l2t_fxslot @ 16 + @ 0 > if
        1 __l2t_failed_any swap !
        "FAIL a check of a before-all or after-all\n" ewrite_buf
        __l2t_fxslot @ L2T_SLOT_HDR + __l2t_fxslot @ 32 + @ ewrite_buf
    end
end

#__l2t_after_all? [* | case] -> [*]
# Runs the test's after-all when every selected test of it is done.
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

#__l2t_after_all_rest [*] -> [*]
# Runs the after-all of every suite that started and did not get it (the
# run stopped early).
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

#__l2t_complete [*, job | status] -> [*]
# A test's process ended with the wait status: its result.
word __l2t_complete
    with j st in
        j @ 8 + @ j @ 48 + @
        with c shm in
            c @ monotonic_ns j @ 16 + @ - L2tCase.ns!
            j @ 32 + @ __l2t_slurp c @ swap L2tCase.out_len! c @ swap L2tCase.out!
            j @ 40 + @ __l2t_slurp c @ swap L2tCase.err_len! c @ swap L2tCase.err!
            j @ 32 + @ syscall.close drop
            j @ 40 + @ syscall.close drop
            c @ shm @ 8 + @ shm @ 16 + @ + L2tCase.checks!
            c @ shm @ 40 + @ L2tCase.cases!
            256 strbuf_new shm @ L2T_SLOT_HDR + shm @ 32 + @ strbuf_append
            L2T_FAIL
            with sb s in
                j @ 56 + @ if
                    sb @ c @ __l2t_sbloc "the test ran past its time limit of " strbuf_append
                    c @ L2tCase.timeout@ dup 0 == if drop __l2t_timeout @ end
                    strbuf_append_int " ms\n" strbuf_append drop
                else
                    shm @ @ 1 == if
                        # (skip-test after a failed check: a failure)
                        shm @ 24 + @ 1 == shm @ 16 + @ 0 == and if
                            L2T_SKIPPED s swap !
                        else
                            shm @ 16 + @ 0 == if L2T_PASS s swap ! end
                        end
                    else
                        st @ 127 band 0 != if
                            sb @ c @ __l2t_sbloc "the test crashed: signal " strbuf_append
                            st @ 127 band strbuf_append_int " (" strbuf_append
                            st @ 127 band __l2t_signame strbuf_append ")\n" strbuf_append drop
                        else
                            sb @ c @ __l2t_sbloc "the test exited with status " strbuf_append
                            st @ 8 shr 255 band strbuf_append_int " before it ended\n" strbuf_append drop
                        end
                    end
                end
                c @ L2tCase.flags@ L2T_XFAIL band if
                    s @ L2T_FAIL == if L2T_XFAILED s swap ! else
                        s @ L2T_PASS == if
                            L2T_XPASSED s swap !
                            sb @ c @ __l2t_sbloc "the test passed, but it is marked @xfail\n" strbuf_append drop
                        end
                    end
                end
                c @ L2tCase.flags@ L2T_TODO band s @ L2T_FAIL == and if L2T_TODOED s swap ! end
                c @ s @ L2tCase.status!
                sb @ strbuf_detach c @ swap L2tCase.msg_len! c @ swap L2tCase.msg!
                s @ L2T_SKIPPED == c @ L2tCase.reason_len@ 0 == and if
                    c @ dup L2tCase.msg@ L2tCase.reason!
                    c @ dup L2tCase.msg_len@ L2tCase.reason_len!
                end
                s @ __l2t_bad? if
                    1 __l2t_failed_any swap !
                    __l2t_stop @ if 1 __l2t_stopping swap ! end
                end
            end
            c @ 1 L2tCase.done!
            j @ 0 !
            __l2t_running dup @ 1 - !
            c @ __l2t_after_all?
        end
    end
end

#__l2t_reap [*] -> [* | n]
# Takes the results of the tests whose processes ended: how many.
word __l2t_reap
    0
    begin
        -1 __l2t_wstatus 1 0 syscall.wait4
        dup 0 <= if drop break end
        __l2t_wstatus @ 4294967295 band
        swap __l2t_by_pid dup if swap __l2t_complete else 2drop end
        1 +
    again
end

#__l2t_wait_some [*] -> [*]
# Waits until a test's process ends or one runs past its time, which is
# then killed (with the processes it started).
word __l2t_wait_some
    monotonic_ns
    with now in
        1000000000
        0 while dup __l2t_jobs @ < do
            dup __l2t_job
            with jb in
                jb @ @ 0 != jb @ 56 + @ 0 == and if
                    jb @ 24 + @ now @ - rot min swap
                end
            end
            1 +
        end
        drop
        1000 max __l2t_sigwait
    end
    monotonic_ns
    with now in
        0 while dup __l2t_jobs @ < do
            dup __l2t_job
            with jb in
                jb @ @ 0 != jb @ 56 + @ 0 == and jb @ 24 + @ now @ <= and if
                    jb @ @ neg 9 syscall.kill drop
                    jb @ 56 + 1 !
                end
            end
            1 +
        end
        drop
    end
end

#__l2t_skip_case [* | case] -> [*]
# A test marked @skip: not run.
word __l2t_skip_case
    dup L2T_SKIPPED L2tCase.status!
    dup dup L2tCase.reason@ L2tCase.msg!
    dup dup L2tCase.reason_len@ L2tCase.msg_len!
    1 L2tCase.done!
end

#__l2t_inproc [* | case] -> [*]
# Runs a test in this process (--no-fork), its output captured.  The test
# runs above 64 cells of its own, so one that takes values it was not given
# (it fails) takes them and not the runner's.
word __l2t_inproc
    0 __l2t_job
    with c j in
        c @ j @ __l2t_prepare
        1 syscall.dup 2 syscall.dup
        with s1 s2 in
            j @ 32 + @ 1 syscall.dup2 drop
            j @ 40 + @ 2 syscall.dup2 drop
            j @ 48 + @ __l2t_slot swap !
            depth
            with d in
                64 for 0 end
                c @ __l2t_exec
                depth d @ - for drop end
            end
            0 __l2t_slot swap !
            s1 @ 1 syscall.dup2 drop s2 @ 2 syscall.dup2 drop
            s1 @ syscall.close drop s2 @ syscall.close drop
        end
        __l2t_running dup @ 1 + !
        j @ 0 __l2t_complete
    end
end

#__l2t_run_all [*] -> [*]
# Runs the selected tests, up to __l2t_jobs at once.
word __l2t_run_all
    __l2t_jobs @ 64 * alloc __l2t_jobtab swap !
    __l2t_nofork @ if 1 __l2t_jobs swap ! end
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

#__l2t_main [* | rec] -> [* | status]
# The runner, given the newest test record: reads the command line, runs
# the selected tests and reports; the exit status is 1 when a test failed,
# 2 for a bad command line.
word __l2t_main
    __l2t_defaults
    __l2t_args
    __l2t_collect
    __l2t_select
    __l2t_listonly @ if __l2t_list 0 ret end
    __l2t_nsel @ 0 == __l2t_npats @ 0 > and if
        "no test matches the patterns\n" ewrite_buf 1 ret
    end
    __l2t_seed_given @ not if rng_entropy 2147483647 band __l2t_seed swap ! end
    __l2t_color_auto
    monotonic_ns __l2t_t0 swap !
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
