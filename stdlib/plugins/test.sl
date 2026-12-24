# test - runs a program's tests, whatever main it has: a plugin
#
#   l2s -p test app.sl --run -- --format tap
#
# The program declares them with stdlib/test.sl: `test "NAME" BODY end`, or a
# word with `test` after its end,
#
#   import test.sl
#   word adds 2 2 + 4 assert= end test
#
# which is a test in this build only (in another it is a word nothing
# calls).  The program made runs the tests: its options are test.sl's
# runner's (--help lists them), and the program's own main is not called.

import ../test.sl

#_tests-main [* | event] -> [*]
# program.parsed: main runs the tests (the program's own is program-main
# then).
word _tests-main
    "round" event-payload-get drop 1 == not if ret end
    "run-tests" ct-definition-exists? not if
        "the program has no tests (word NAME ... end test, or test \"NAME\" ... end)" ct-diagnostic-error
        ret
    end
    "main" "program-main" ct-definition-rename-by-name drop
    "word main run-tests end" ct-program-add-source
end
compile-only

#plugin-init [*] -> [*]
word plugin-init
    "l2t.plugin" 1 ct-store-set
    "program.parsed" "_tests-main" nil ct-event-subscribe drop
end
compile-only
