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
selfhost/l2s double_test.sl -o double_test && ./double_test
```

```text
..
2 passed in 0.30ms
```

Each test prints a character, in the order of the file: `.` passed, `F` failed, `s` skipped, `x`
failed as expected (`@xfail`), `X` passed although marked `@xfail`, `t` is still to
do (`@todo`). A summary line follows, with the run's time (`--no-timing` leaves it
out) and, when properties ran, the seed of their inputs. The program exits with
status 1 when a test failed or passed against its `@xfail`, with 0 otherwise, and
with 2 for a mistake on the command line.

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

`x y eps assert-float~` also passes for two equal values, so `inf` matches `inf`.

`"why" fail-test` fails the test and ends it. `"why" skip-test` ends it as skipped,
unless a check failed before it: then the test fails, with the reason added to the
message. `abort-test` ends it, and `test-failed?` tells whether a check has failed
so far.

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
process, on a copy of the stack, so the test itself goes on. `fail-test`,
`abort-test` or `skip-test` in that code ends the child, not the test (after
`fail-test` its status is 1, and its message is on the child's stderr, which the
failure report shows). `capture-stdout` and `capture-stderr` push what the code
wrote, as a new string. Free it with `str_free` when that matters. When the test
ends inside the captured code, the output goes back where it went before.

Outside these checks, a test fails when it:

- crashes;
- calls `exit`;
- runs past its time limit (60 s by default, `@timeout MS` for one test, `--timeout`
  for all; 0 is no limit);
- leaves the data stack or the return stack other than it found them, or takes
  values from the data stack that it was not given.

The message tells which of these happened, for example:

```text
FAIL takes (t.sl:13)
  t.sl:13: the test took 2 values from the data stack that it was not given
```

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
    dup strbuf_len 0 assert=
end

end-suite
```

`before-each` runs before each test of the suite. What it leaves on the stack is
there for the test, which must leave it for `after-each`. `before-all` and
`after-all` run once, in the runner, before the suite's first test and after its
last. The tests' processes inherit what `before-all` set up, such as a file, a
directory or shared memory. A check in `before-all` or `after-all` that fails is
reported as `FAIL a check of a before-all or after-all`, with its message, and
fails the run.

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
a case fails (a check, `fail-test`, or taking values it was not given), the runner
shrinks the input to a small one that still fails, and reports it with the seed
that reproduces the run (`--seed N`):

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
`min max gen-string` (an address and a length). A failure looks like this:

```text
FAIL small (props.sl:16)
  props.sl:16: property falsified after 2 of 100 cases (seed 3, shrunk in 3 steps)
      input: 51
  props.sl:17: too big
```

for `property "small" ( 0 100 gen-int ) dup 50 > if "too big" fail-test end drop end`:
the first failing input was shrunk to 51, the smallest that still fails.

## A worked example

A word that counts the words of a text, and its tests. The rows of `test-each`
cover the cases you think of; the property checks a rule over inputs you did not
think of:

```l2
import stdlib.sl
import test.sl

# count-words [*, addr | len] -> [* | n]
# The words of a text: runs of bytes other than spaces.
word count-words
  with a n in
    0 0                                    # count, inside-a-word flag
    0 while dup n @ < do                   # count in i
      a @ over + c@ 32 == if
        nip 0 swap                         # a space: outside a word
      else
        over not if rot 1 + -rot end       # a word starts here
        nip 1 swap
      end
      1 +
    end
    2drop
  end
end

suite "count-words"

test-each "counts" ( "" 0 ) ( "one" 1 ) ( "two words" 2 ) ( "  padded  " 1 )
    >r count-words r> assert=
end

test "counts words across lines"
    "one\ntwo" count-words 2 assert=
end

property "at most one word per two bytes" ( 0 40 gen-string )
    dup 1 + 2 / >r count-words r> assert<=
end

end-suite
```

```bash
selfhost/l2s wc_test.sl -o wc_test && ./wc_test --no-timing
```

```text
....F.

FAIL count-words/counts words across lines (wc_test.sl:28)
  wc_test.sl:29: assert= failed
      "one\ntwo" count-words 2 assert=
      expected: 2
        actual: 1

5 passed, 1 failed (seed 1573835005)
```

- Each row is pushed before the body runs: `"two words" 2` is the string's address
  and length, then the expected count. The body moves the expected value away
  (`>r`), counts, and compares; `-v` names the rows, as
  `count-words/counts ("two words" 2)`.
- The newline is not a space, so "one\ntwo" is one word. Changing `32 ==` to
  `32 <=` (a space or a control byte ends a word) makes every test pass:

  ```text
  ......
  6 passed (seed 550091913)
  ```

- `./wc_test 'count-words/counts*'` runs only the rows and the test whose names
  start so, and `--seed N` repeats the property's inputs of an earlier run.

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
| `@timeout MS` | a time limit for this test (0: none) |
| `@runs N` | the number of cases for a property |

## Running and reporting

The program takes options and name patterns. A pattern is a glob or a part of the
name. An option's value follows it, as the next argument or after an `=`
(`--seed 7`, `--seed=7`). `--help` lists all the options:

```bash
./tests                          # everything, a process each, as many at once as CPUs
./tests -j 1 -v 'buffers/*'      # one at a time, a line each, one suite
./tests -x                       # stop starting tests after the first failure
./tests --list                   # the names, without running them
./tests --format tap             # or json, junit; -o FILE writes the report to a file
./tests --no-fork                # in this process (for a debugger; a crash ends the run)
./tests --slowest=10 --show-output   # the ten slowest; what passing tests wrote
L2TEST_OPTS="-q --seed 7" ./tests
```

With `--no-fork` the tests run one after the other in the runner's own process,
with no time limits; a test that takes values it was not given still fails on its
own, without taking the runner's.

Options in `L2TEST_OPTS` come before the command line's, which suits CI. An option
with a `/` after its dashes is commented out: `L2TEST_OPTS="-v --/seed 7"` runs
without the seed (the value goes with the option). The human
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

The tests also run under `--ct-run-main` and `--script`, where the compiler runs
`main` itself (`--ct-argv ARG` passes the runner its options).

## Tests in the program itself

A program with a `main` of its own can hold its tests beside the words they check:
write them as words, with `test` after the `end`.

```l2
import stdlib.sl
import test.sl

#double [* | x] -> [* | y]
word double 2 * end

word doubles
  4 double 8 assert=
  0 double 0 assert=
end test

word main 21 double puti cr 0 end
```

```output
42
```

A plain build leaves these words out, as nothing calls them. `l2s -p test app.sl --run`
loads the plugin `test`, which makes a program that runs them instead of `main`; the
runner's options go after `--` (`-- --format tap`).

## Tests that drive the compiler

The suites in `tools/l2tests` test the compilers themselves (every check of the
compilers from the outside is one of them). `tools/l2tests/support.sl` gives them
a few words:

- `l2s` (`l2s-in` to run in a given directory)
  makes a command running the compiler under test (`selfhost/l2s`, or what `L2C`
  names), and `cmd_arg` and `args` add its arguments.
- `run` runs the command. `code`, `out` and `err` then give its exit code, stdout
  and stderr, and `out+err` both.
- `write-scratch` writes a file into the test's own scratch directory and gives
  its path, `read-scratch` reads one back, and `scratch` and `scratch-path` name
  that directory and paths in it. `root` and `root-path` name the repository and
  paths in it.
- `golden` compares a text with the one recorded in `tools/goldens/NAME.json`
  (`L2_UPDATE_GOLDENS=1` records it instead).

The commands run with `NO_COLOR=1`. A test looks like this:

```text
test "compiles"
    "prog.sl" "import stdlib.sl\nword main 0 end\n" write-scratch
    with p pn in
        l2s p @ pn @ cmd_arg "--no-artifact" cmd_arg run
    end
    code 0 assert=
    err "error" assert-not-contains
end
```

`support.sl` defines `main`: it runs the tests, then removes the scratch
directories.

`tools/l2tests/run.sh` builds every suite with `selfhost/l2s` (or the compiler `L2C`
names, which the suites then test too) and runs it from the repository's root:

```bash
tools/l2tests/run.sh                                  # every suite
tools/l2tests/run.sh tools/l2tests/test_lints.sl -- -v 'explain*'
```

`./build.sh matrix` (`tools/matrix.sl`) runs each suite as a row of the matrix. A suite of this kind
starts processes, so its time goes to the compilers it runs. Its tests run at once,
and a long loop split over a few rows of `test-each` runs at once too.

## The corpus runner

`tools/l2test.sl` runs the corpus under `tests/`, the examples and the
documentation's examples, with each case in a process of its own and several at
once (it replaced `test.py`, the runner in Python):

```bash
selfhost/l2s tools/l2test.sl -o build/l2test
build/l2test --compiler selfhost/l2s --build-dir build/matrix/mine
build/l2test --compiler selfhost/l2s -j 8 general/ 'ct/*'
build/l2test --compiler selfhost/l2s --ct-run-main -x
build/l2test --compiler selfhost/l2s --durations 10     # the ten slowest cases
```

`build/l2test --help` lists its options, which were `test.py`'s; without `--compiler`
it tests `$L2C`, else `selfhost/l2s`. `tools/l2tests/run.sh tools/l2test.sl -- ARGS`
builds it and runs it with ARGS (`./build.sh test` does that with `--compiler
selfhost/l2s`).

It differed from `test.py` in these ways:

- A failure's diff is its own line diff, not difflib's.
- Regular expressions go through `regex.sl`. The corpus's expressions are in the
  syntax both read.
- A library named in `requires` is looked for as a file: `libNAME.a` or `.so`
  in `tools/vendor`, or the system's library directories; a case whose library is missing is skipped.
- The summary ends with the run's time.
- A program's output is read until the program ends, not until every process that
  inherited its output closes it.

Over the corpus, it gave every case the same status and message as `test.py`, with
l2s (and with the retired l2c in each mode, when it was run).

## Common mistakes

- Writing the expected value first: `5 x assert=` reports `expected: x, actual:
  5`. The actual value goes first.
- Leaving a value on the stack, or taking one more than the test was given: the
  test fails even when every check passed. A fixture's values are the test's to
  leave for `after-each`, not to drop.
- Calling `exit`, or code that exits, outside `assert-exits`: the test fails with
  the exit status instead of checking it.
- Expecting `skip-test` to hide a failure: after a failed check it fails the test.
- Relying on the order of tests or on state one test leaves for another: each test
  runs in a process of its own, several at once, so nothing a test changes in
  memory reaches the next. Shared setup goes in `before-all` or `before-each`.
- Debugging with `--no-fork` and forgetting that a crash then ends the whole run.

## Next steps

- [macros.md](macros.md) and [ct_dsl.md](ct_dsl.md) show how declarations such as
  `test` and `property` are built from compile-time code.
- `stdlib/test.sl`'s header lists every declaration, modifier, check and option in
  one place.
