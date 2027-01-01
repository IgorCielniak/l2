import stdlib.sl
import test.sl

# How the test runner of test.sl reports failures: the check's file, line
# and source with both values, a line diff and a caret for strings, a test
# that crashes, exits, runs past its time limit or leaves the stacks
# changed (each in its own process, so the others go on), an unexpected
# pass, a falsified property shrunk to a small input, and the output of a
# failed test.  Run as `-q --no-timing -j 4 --seed 3`.

test "passes"
    1 1 assert=
end

test "integers"
    2 2 + 5 assert=
    3 3 assert<
end

test "lines"
    "alpha\nbeta\ngamma\n" "alpha\nBETA\ngamma\ndelta\n" assert-str=
end

test "a word"
    "hello warld" "hello world" assert-str=
end

test "crashes"
    0 as ptr @ drop
end

test "exits"
    7 exit
end

@timeout 200
test "loops"
    begin again
end

# (the compiler does not check a test that has what before-each leaves)
before-each end

test "leaves values"
    1 2
end

test "takes a value"
    drop
end

@xfail
test "passes unexpectedly"
    1 1 assert=
end

test "gives up"
    "the fixture is missing" fail-test
    "not reached" puts
end

test "prints"
    "to stdout" puts
    "to stderr\n" ewrite_buf
    1 0 assert=
end

property "small numbers" ( 0 1000000 gen-int )
    1000 assert<
end

property "short strings" ( 0 30 gen-string )
    nip 4 assert<=
end

test "code that does not fail"
    assert-raises ( 1 drop )
    2 assert-exits ( 3 exit )
end

test "a part that should not be there"
    "hello world" "lo wo" assert-not-contains
end

macro bump () `1 +` emit ;
test "a macro on the line"
    2 bump 5 assert=  2 bump bump 5 assert=
end

# (what is found stays, and nothing ends the test)
[* | n:int] -> [* | ptr|0]
word place let n in n if "here" drop else 0 as ptr end end end
test "something that is not there"
    1 place assert-found u8@ 'h' assert=
    0 place assert-found u8@ puti
end
