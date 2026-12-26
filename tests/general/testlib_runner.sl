import stdlib.sl
import test.sl
import strbuf.sl

# The test runner of test.sl with tests that pass: plain tests, suites with
# fixtures, rows, properties, output checks, checks of code that fails, and
# the modifiers; run as `-v --no-timing -j 2 --seed 7`, a line per test in
# the order of the declarations.

global setups

test "integers"
    2 3 + 5 assert=
    1 2 assert!=
    1 2 assert<
    2 2 assert<=
    3 2 assert>
    2 2 assert>=
    1 assert-true
    0 assert-false
    5 1 10 assert-in-range
end

test "strings and bytes"
    "abc" "abc" assert-str=
    "abc" "abd" assert-str!=
    "hello world" "lo wo" assert-contains
    "hello world" "low" assert-not-contains
    "hello" "he" assert-starts-with
    "hello" "llo" assert-ends-with
    "limit=42" "^\\w+=\\d+$" assert-match
    "abcd" drop "abcd" drop 4 assert-mem=
end

test "floats"
    0.1 0.2 f+ 0.3 1e-9 assert-float~
end

test "output"
    "hi\n" assert-stdout ( "hi" puts )
    "oops" assert-stderr ( "oops" ewrite_buf )
    capture-stdout ( 42 puti ) 2dup "42" assert-str= str_free
end

test "code that fails"
    assert-raises ( 1 0 as int / drop )
    3 assert-exits ( 3 exit )
    11 assert-signal ( 0 as ptr @ drop )
end

suite "buffers"

before-all 100 setups! end
before-each 64 strbuf_new setups dup @ 1 + ! end
after-each strbuf_free end

test "starts empty"
    dup strbuf_len 0 assert=
    setups @ 100 assert>
end

test "appends"
    dup "ab" strbuf_append "cd" strbuf_append strbuf_str "abcd" assert-str=
end

end-suite

test-each "doubles" ( 1 2 ) ( 0 0 ) ( -3 -6 )
    swap 2 * assert=
end

@runs 200
property "addition commutes" ( -1000000 1000000 gen-int ) ( -1000000 1000000 gen-int )
    2dup + -rot swap + assert=
end

property "a string's length is in its range" ( 2 9 gen-string )
    nip 2 9 assert-in-range
end

@skip "not on this machine"
test "skipped"
    1 2 assert=
end

@xfail "a known bug"
test "expected to fail"
    1 2 assert=
end

@todo
test "not written yet"
    0 assert-true
end

test "skips itself"
    "nothing to do" skip-test
    1 2 assert=
end
