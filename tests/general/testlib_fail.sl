import stdlib.sl
import test.sl

# test.sl when checks fail: each failure prints a line (with its group)
# and the program goes on; test_summary counts them and its status, 1,
# becomes the exit status.

word main
    1 1 "fine" assert_eq
    2 2 + 5 "two and two" assert_eq
    "math" test_group
    3 3 "equal" assert_ne
    "abd" "abc" "strings" assert_str_eq
    "ab" "abc" "lengths" assert_str_eq
    0 "zero" assert_true
    "" test_group
    -5 "minus five" assert_false
    1 "still counting" assert_true
    test_passed puti 32 putc test_failed puti cr       # 2 6
    test_summary
end
