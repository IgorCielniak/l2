# test - checks for test programs, with a tally of passes and failures
#
#   import test.sl
#
#   word main
#       "math" test_group
#       2 2 + 4 "two and two" assert_eq
#       "abc" 2 "ab" "prefix" assert_str_eq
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
#
# debug.sl's assert and assert_msg are different: they abort at the first
# failure.

import stdlib.sl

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
