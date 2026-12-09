# Testing L2 code

`stdlib/test.sl` is a unit-test framework. You declare tests at the top level of a
file. The compiler collects them while it reads the file, and the program it builds
runs them. Each test runs in a process of its own, and several run at once, so a
crash, an `exit` or an endless loop fails that one test and the rest go on. This
tutorial starts with one test and works up to suites with fixtures, tables of
inputs, generated inputs, reports for CI, and tests that drive the compiler. The
last section covers `tools/l2test.sl`, the runner of this repository's own test
corpus, written in L2.

## A first test

```l2
import stdlib.sl
import test.sl

word double 2 * end

test "doubles a number"
    21 double 42 assert=
end

test "doubles zero"
    0 double 0 assert=
end
```

A test is `test "NAME" BODY end`. Its body is the body of a word. The file has no
`main`, so `test.sl` gives it one that runs the tests. Build the file and run the
program:

```bash
build/l2c double_test.sl -o double_test && ./double_test
```

```text
..
2 passed in 0.30ms
```

Each test prints a character: `.` passed, `F` failed, `s` skipped, `x` failed as
expected. A summary line follows. When a test fails, the program exits with status 1.
It exits with 0 when every test passed and with 2 for a mistake on the command line.

## Checks and their messages

A check takes the actual value first and the expected value second. A failed check
does not stop the test. The test records the failure and goes on, and it fails at
the end. Each message names the file and line and shows the line's source:

```l2
import stdlib.sl
import test.sl

test "a sum"
    2 2 + 5 assert=
end

test "a greeting"
    "hello warld" "hello world" assert-str=
end
```

```text
FAIL a sum (sum_test.sl:4)
  sum_test.sl:5: assert= failed
      2 2 + 5 assert=
      expected: 5
        actual: 4

FAIL a greeting (sum_test.sl:8)
  sum_test.sl:9: assert-str= failed
      "hello warld" "hello world" assert-str=
      expected: "hello world"
        actual: "hello warld"
                        ^ at byte 7

0 passed, 2 failed in 0.30ms
```

When both strings span several lines, the message is a line diff instead of a caret.
The checks are:

| Check | Passes when |
|---|---|
| `a b assert=`, `assert!=`, `assert<`, `assert<=`, `assert>`, `assert>=` | the integers compare so |
| `flag assert-true`, `flag assert-false` | the flag is nonzero / zero |
| `x lo hi assert-in-range` | lo <= x <= hi |
| `s1 s2 assert-str=`, `assert-str!=` | the strings are equal / differ |
| `text part assert-contains`, `assert-not-contains` | part occurs / does not occur in text |
| `s prefix assert-starts-with`, `s suffix assert-ends-with` | the string starts / ends so |
| `s pattern assert-match` | the regular expression (`regex.sl`, Python's syntax) matches somewhere |
| `a b len assert-mem=` | len bytes are the same |
| `x y eps assert-float~` | the doubles are within eps |

`"why" fail-test` fails the test and ends it. `"why" skip-test` ends it as skipped.
`abort-test` ends it, and `test-failed?` tells whether a check has failed so far.

## Output, exits and crashes

Code that writes or ends the process goes in parentheses after the check:

```l2
import stdlib.sl
import test.sl

word greet "hello" puts end
word warn "careful" eputs end
word fatal "fatal error" eputs 3 exit end

test "greets and warns"
    "hello\n" assert-stdout ( greet )
    "careful\n" assert-stderr ( warn )
end

test "fails loudly"
    3 assert-exits ( fatal )
    assert-raises ( 0 @ drop )                  # a crash counts
end

test "captures what it wrote"
    capture-stdout ( greet ) "hell" assert-starts-with
end
```

`assert-raises`, `assert-exits` and `assert-signal` run their code in a child
process, on a copy of the stack, so the test itself goes on. `capture-stdout` and
`capture-stderr` push what the code wrote, as a new string. Free it with `str_free`
when that matters.

Outside these checks, a test fails when it:

- crashes;
- calls `exit`;
- runs past its time limit (60 s by default, `@timeout MS` for one test, `--timeout`
  for all);
- leaves the data stack or the return stack other than it found them.

The message tells which of these happened.

## Suites and fixtures

`suite "NAME"` groups the tests after it, up to the next `suite` or `end-suite`. Their
names become `NAME/TEST`. A suite can have fixtures:

```l2
import stdlib.sl
import test.sl

suite "buffers"

before-each 64 strbuf_new end           # the test gets the buffer...
after-each strbuf_free end              # ...and leaves it for after-each

test "appends"
    dup "ab" strbuf_append strbuf_str "ab" assert-str=
end

test "starts empty"
    dup strbuf_len@ 0 assert=
end

end-suite
```

`before-each` runs before each test of the suite. What it leaves on the stack is
there for the test, which must leave it for `after-each`. `before-all` and
`after-all` run once, in the runner, before the suite's first test and after its
last. The tests' processes inherit what `before-all` set up, such as a file, a
directory or shared memory.

## Tables and properties

`test-each` runs one body over rows of values. Each row becomes a test of its own,
named after its values:

```l2
import stdlib.sl
import test.sl

test-each "doubles" ( 1 2 ) ( 2 4 ) ( -3 -6 )
    swap 2 * assert=
end

test-each "lengths" ( "abc" 3 ) ( "" 0 )
    rot drop assert=
end
```

`property` runs its body on generated inputs, 100 cases by default (`@runs N`). When
a case fails, the runner shrinks the input to a small one that still fails, and
reports it with the seed that reproduces the run (`--seed N`):

```l2
import stdlib.sl
import test.sl

property "addition commutes" ( -1000 1000 gen-int ) ( -1000 1000 gen-int )
    2dup + -rot swap + assert=
end

property "short strings stay short" ( 0 8 gen-string )
    nip 8 assert<=
end
```

The generators are `lo hi gen-int`, `gen-bool`, `gen-char` (printable ASCII) and
`min max gen-string` (an address and a length).

## Marking tests

Write a modifier before `test`, `test-each` or `property`:

```l2
import stdlib.sl
import test.sl

@skip "needs the network"
test "fetches a page" 1 1 assert= end

@xfail "the parser does not handle this yet"
test "parses nested comments" 1 2 assert= end

@todo "the progress bar is not drawn yet"
test "reports progress" 0 assert-true end

@timeout 500
test "is fast" 1 1 assert= end
```

| Modifier | Effect |
|---|---|
| `@skip` | the test does not run |
| `@xfail` | the test is expected to fail; if it passes, it is reported as XPASS |
| `@todo` | the test is not finished: it runs, and a failure is reported as TODO without failing the run |
| `@only` | in a file with any `@only` tests, only those run |
| `@timeout MS` | a time limit for this test |
| `@runs N` | the number of cases for a property |

## Running and reporting

The program takes options and name patterns. A pattern is a glob or a part of the
name. `--help` lists all the options:

```bash
./tests                          # everything, a process each, as many at once as CPUs
./tests -j 1 -v 'buffers/*'      # one at a time, a line each, one suite
./tests -x                       # stop starting tests after the first failure
./tests --list                   # the names, without running them
./tests --format tap             # or json, junit; -o FILE writes the report to a file
./tests --no-fork                # in this process (for a debugger; a crash ends the run)
L2TEST_OPTS="-q --seed 7" ./tests
```

Options in `L2TEST_OPTS` come before the command line's, which suits CI. The human
report is colored on a terminal and plain when `NO_COLOR` is set or the output is not
a terminal. The TAP, JSON and JUnit reports hold the same results and messages for
other tools.

A program with its own `main` calls `run-tests`. It runs the tests with the
program's command line and leaves the exit status:

```l2
import stdlib.sl
import test.sl

test "works" 1 1 assert= end

word main
    "setting up" puts
    run-tests
end
```

The tests also run under `--ct-run-main`, where the compiler runs `main` itself, and
with l2c, l2s and the Python compiler.

## The older checks

Before the runner, `test.sl` had checks that count passes and failures in the
program itself. They print a line for each failure and a summary, and they still
work:

```l2
import stdlib.sl
import test.sl

word main
    "math" test_group
    2 2 + 4 "two and two" assert_eq
    "abc" drop 2 "ab" "prefix" assert_str_eq
    test_summary
end
```

```output
2 passed, 0 failed
```

## Tests that drive the compiler

The suites in `tools/l2tests` test the compilers themselves. `tools/l2tests/support.sl`
gives them a few words:

- `l2c` and `python-l2` (`l2c-in` and `python-l2-in` to run in a given directory) make
  a command, and `arg` and `args` add its arguments.
- `run` runs the command. `code`, `out` and `err` then give its exit code, stdout and
  stderr.
- `write-scratch` writes a file into the test's own scratch directory, and `scratch`
  and `scratch-path` name that directory and paths in it.

The commands run with `NO_COLOR=1`. A test looks like this:

```text
test "--no-events-json rejects a stream"
    "word main 0 end\n" prog "--no-events-json" arg
    "--events-stream" arg "x.jsonl" scratch-path arg run
    code 0 assert!=
    err "--no-events-json" assert-contains
end
```

`tools/l2tests/run.sh` builds every suite with `build/l2c` and runs it from the
repository's root:

```bash
tools/l2tests/run.sh                                  # every suite
tools/l2tests/run.sh tools/l2tests/test_lints.sl -- -v 'explain*'
```

`run_test_matrix.py` runs each suite as a row of the matrix. A suite of this kind
starts processes, so its time goes to the compilers it runs. Its tests run at once,
and a long loop split over a few rows of `test-each` runs at once too.

## The corpus runner

`tools/l2test.sl` runs the corpus under `tests/`, the examples and the
documentation's examples. It is `test.py` written in L2: the same cases, files,
checks, modes and messages, with each case in a process of its own and several at
once:

```bash
build/l2c tools/l2test.sl -o build/l2test
build/l2test --compiler build/l2c --build-dir build/matrix/mine
build/l2test --compiler selfhost/l2s_eval -j 8 general/ 'ct/*'
build/l2test --compiler build/l2c --ct-run-main -x
build/l2test --compiler build/l2c --durations 10     # the ten slowest cases
```

`build/l2test --help` lists its options, which are `test.py`'s. l2c runs the file's
compile-time code with the Keystone assembler. Set `L2_KEYSTONE_PATH` as `test.py` and
`tools/l2tests/run.sh` do, or build it with `tools/l2tests/run.sh tools/l2test.sl --
ARGS`.

It differs from `test.py` in these ways:

- A failure's diff is its own line diff, not difflib's.
- Regular expressions go through `regex.sl`. The corpus's expressions are in the
  syntax both read.
- A Python module named in `requires` is looked for in the repository's `.venv`.
- The summary ends with the run's time.

Over the corpus, it gives every case the same status and message as `test.py`, with
l2c in each mode and with l2s, in about a third of the time.
