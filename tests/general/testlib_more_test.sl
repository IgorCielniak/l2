import stdlib.sl
import test.sl

# test.sl's words no other test calls, in tests that pass: @only (only
# the marked tests run; the others are counted as not run), after-all (it
# runs once, in the runner, after the last test of its suite), capture-stderr
# (what the block wrote to stderr, as a string), test-failed? (0 while no
# check failed; 1 after one, in an @xfail test whose output is shown),
# gen-bool (0 or 1) and gen-char (printable ASCII) in properties.  Run as
# `-v --no-timing -j 1 --seed 5 --show-output`.

test "not marked: not run"
    1 2 assert=
end

@only
test "captures stderr"
    capture-stderr ( "to stderr" ewrite_buf "!" eputs ) 2dup "to stderr!\n" assert-str= str_free
    capture-stderr ( ) 2dup "" assert-str= str_free
end

@only
test "no check failed yet"
    test-failed? 0 assert=
    1 1 assert=
    test-failed? 0 assert=
end

@only @xfail "a check fails on purpose"
test "a check failed"
    1 2 assert=
    "failed? " write_buf test-failed? puti cr
end

suite "fixtures"

after-all "after-all ran" puts end

@only
test "first"
    "first ran" puts
end

@only
test "second"
    "second ran" puts
end

end-suite

@only
property "booleans" ( gen-bool )
    0 1 assert-in-range
end

@only
property "characters" ( gen-char )
    32 126 assert-in-range
end

@only
property "both" ( gen-bool ) ( gen-char )
    32 126 assert-in-range
    0 1 assert-in-range
end
