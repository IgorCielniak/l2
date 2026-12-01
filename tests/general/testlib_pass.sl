import stdlib.sl
import test.sl

# test.sl when every check passes: quiet checks, verbose checks with a
# group name, the tally, and an exit status of 0 from test_summary.

word main
    2 2 + 4 "two and two" assert_eq
    -1 1 "signs differ" assert_ne
    "abc" "abc" "same string" assert_str_eq
    "" "" "empty strings" assert_str_eq
    3 0 > "positive" assert_true
    7 "nonzero is true" assert_true
    0 "zero is false" assert_false
    test_passed puti 32 putc test_failed puti cr       # 7 0
    1 test_verbose
    "strings" test_group
    "hello" drop 4 "hell" "prefix" assert_str_eq
    "" test_group
    10 3 % 1 "remainder" assert_eq
    0 test_verbose
    1 "quiet again" assert_true
    test_summary                                         # 10 passed, 0 failed; status 0
end
