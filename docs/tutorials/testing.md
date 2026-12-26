# Testing

A test runs a piece of your code and checks what comes out. `test.sl` makes that easy: you
write the checks next to each other in a file, and the program built from the file runs them
and says which ones fail.

This tutorial tests one word, finds a mistake in it, and then goes through what else
`test.sl` can do.

## The first tests

`count-words` should count the words of a text:

<!-- file: words.sl -->

```l2
import stdlib.sl

#count-words [* | text:str] -> [* | n:int]
word count-words
    0 0 let text:str n inside in
        text.len for i in
            text.ptr i + c@ 32 == if
                0 inside!
            elif inside not if
                n 1 + n!
                1 inside!
            end
        end
        n
    end
end
```

<!-- file: words_test.sl -->

```l2
# docs:skip-check (imports the file above)
import stdlib.sl
import test.sl
import words.sl

test "no words"
    "" count-words 0 assert=
end

test "two words"
    "two words" count-words 2 assert=
end

test "words on two lines"
    "one\ntwo" count-words 2 assert=
end
```

```bash
l2 run words_test.sl
```

<!-- varies: failed in -->

```text
..F

FAIL words on two lines (words_test.sl:14)
  words_test.sl:15: assert= failed
      "one\ntwo" count-words 2 assert=
      expected: 2
        actual: 1

2 passed, 1 failed in 3.28ms
```

- A test is a name and code. The file has no `main`: `test.sl` gives it one that runs the
  tests.
- `assert=` takes the value you got and then the value you expect.
- The first line has a character for each test, `.` or `F`. The report shows the check that
  failed, with its line. The program ends with status 1.

A line break is not a space, so the two lines are one word. Compare with `32 <=` instead of
`32 ==`: then every control character ends a word too.

```bash
sed -i 's/32 ==/32 <=/' words.sl
l2 run words_test.sl
```

<!-- varies: passed in -->

```text
...
3 passed in 2.85ms
```

Each test runs in a process of its own, and several run at once. A test that crashes, calls
`exit` or never ends (60 seconds are the limit) fails, and the others go on. So one test
cannot use what another has left in memory.

## Checks

| Check | Passes when |
|---|---|
| `a b assert=`, also `assert!=` `assert<` `assert<=` `assert>` `assert>=` | the numbers compare so |
| `flag assert-true`, `flag assert-false` | the flag is not 0, is 0 |
| `x low high assert-in-range` | x is from low to high |
| `s1 s2 assert-str=`, `assert-str!=` | the strings are equal, or not |
| `text part assert-contains`, `assert-not-contains` | the part is in the text, or not |
| `text part assert-starts-with`, `assert-ends-with` | the text starts, or ends, with it |
| `text pattern assert-match` | the regular expression fits somewhere |
| `x y eps assert-float~` | the floats differ by no more than eps |

A check that fails does not end the test, so one run shows all that is wrong.
`"why" fail-test` fails the test and ends it, and `"why" skip-test` ends it as skipped.

Some checks run code, in parentheses after them. Use these for code that prints, ends the
program or crashes:

```l2
import stdlib.sl
import test.sl

word greet "hello" puts end
word give-up "fatal error" eputs 3 exit end

test "prints"
    "hello\n" assert-stdout ( greet )
    "fatal error\n" assert-stderr ( 3 assert-exits ( give-up ) )
end

test "crashes"
    assert-raises ( 0 @ drop )
end

test "part of the output"
    capture-stdout ( greet ) let out:str in
        out "ell" assert-contains
        out str_free
    end
end
```

A test also fails when it leaves something on the stack, or takes what is not its own.

## Many cases

`test-each` runs the same code for rows of values. Each row is a test of its own:

<!-- file: rows_test.sl -->

```l2
import stdlib.sl
import test.sl

test-each "length" ( "" 0 ) ( "abc" 3 ) ( "a b" 3 )
    let text:str n in text.len n assert= end
end
```

```bash
l2 run rows_test.sl -v --no-timing
```

```text
PASS  length ("" 0)
PASS  length ("abc" 3)
PASS  length ("a b" 3)

3 passed
```

`property` makes the values itself. You write a rule that must hold for *every* input, and
it tries 100 of them. This rule for a word `middle` is wrong for one kind of input:

<!-- file: middle_test.sl -->

```l2
import stdlib.sl
import test.sl

#middle [*, a:int | b:int] -> [* | c:int]
# The number half way from a to b.
word middle let a b in b a - 2 / a + end end

property "the middle does not depend on the order" ( 0 100 gen-int ) ( 0 100 gen-int )
    let a b in a b middle b a middle assert= end
end
```

```bash
l2 run middle_test.sl --seed 3 --no-timing
```

```text
F

FAIL the middle does not depend on the order (middle_test.sl:8)
  middle_test.sl:8: property falsified after 2 of 100 cases (seed 3, shrunk in 8 steps)
      input: 0, 1
  middle_test.sl:9: assert= failed
      let a b in a b middle b a middle assert=
      expected: 1
        actual: 0

0 passed, 1 failed (seed 3)
```

To try a single word with inputs of every kind its effect comment names, without writing
a rule, use [`l2 fuzz`](../reference/fuzz.md): it finds inputs that make the word crash, and
`--save` makes a test of one.

When an input fails, the runner tries smaller ones, and reports the smallest it finds that
still fails. Here the reason is easy to see: half of 1 is no whole number, and the result is always
rounded towards the first number. `--seed` gives the same inputs again; without it they are
new in each run, and the report names the seed.
The other generators are `gen-bool`, `gen-char` and `min max gen-string`.

## Preparing and cleaning up

A `suite` groups the tests after it. `before-each` runs before each of them, and what it
leaves on the stack is there for the test. `after-each` takes it back:

```l2
import stdlib.sl
import test.sl

suite "string buffers"

before-each 64 strbuf_new end
after-each strbuf_free end

test "is empty at first"
    dup strbuf_len 0 assert=
end

test "grows"
    let sb in
        sb "ab" strbuf_append strbuf_str "ab" assert-str=
        sb
    end
end

end-suite
```

`before-all` and `after-all` run once for the suite, for a file or a directory that all the
tests read.

## Marks

Write a mark before `test`, `test-each` or `property`:

```l2
import stdlib.sl
import test.sl

@skip "needs the network"
test "fetches a page" 1 1 assert= end

@xfail "nested comments do not work yet"
test "parses nested comments" 1 2 assert= end

@timeout 500
test "is fast" 1 1 assert= end
```

| Mark | Meaning |
|---|---|
| `@skip "WHY"` | do not run it |
| `@xfail "WHY"` | it has to fail; the run fails when it passes |
| `@todo "WHY"` | it may fail |
| `@only` | run only the tests with this mark |
| `@timeout MS` | another time limit |
| `@runs N` | try N inputs, for a property |

## Running

```bash
l2s words_test.sl -o words_test
./words_test -v 'two*'
./words_test --list
```

<!-- varies: ms | [info] -->

```text
[info] built words_test
PASS  two words  (4.93ms)

1 passed in 5.00ms
no words
two words
words on two lines
```

- A name, or a pattern with `*`, picks tests. `-x` stops at the first failure.
- `--format junit` (or `tap`, `json`) writes a report for other tools, `-o FILE` into a file.
- `--no-fork` runs the tests in one process, for a debugger.
- A file with a `main` of its own calls `run-tests` in it, which leaves the exit status.
- `--help` lists the other options. `L2TEST_OPTS` holds options for every run.

## Tests next to the code

You can also keep a test beside the word that it checks. Write it as a word, with `test`
after its `end`:

<!-- file: app.sl -->

```l2
import stdlib.sl
import test.sl

#double [* | x:int] -> [* | y:int]
word double 2 * end

word doubles
    4 double 8 assert=
    0 double 0 assert=
end test

word main 21 double puti cr 0 end
```

```bash
l2 run app.sl
l2s -p test app.sl --run
```

<!-- varies: passed in -->

```text
42
[info] built a.out
.
1 passed in 5.88ms
```

The normal program does not contain the tests. `-p test` builds one that runs them instead
of `main`.

`l2 test` is another way: it runs each program in the directory `tests/` of a project and
compares what it prints with the file `NAME.expected`. It also tests the
[laws](../reference/laws.md) of the project: rewrite rules such as `law dup drop =>`.

## Exercises

1. Write a property for `count-words`: a text of n characters has at most (n + 1) / 2 words.
2. `middle` can overflow when a and b are far apart. Write a test that shows it.

### Solutions

```l2
import stdlib.sl
import test.sl

#count-words [* | text:str] -> [* | n:int]
word count-words
    0 0 let text:str n inside in
        text.len for i in
            text.ptr i + c@ 32 <= if 0 inside!
            elif inside not if n 1 + n! 1 inside! end
        end
        n
    end
end

word middle let a b in b a - 2 / a + end end

property "at most a word for every two characters" ( 0 40 gen-string )
    let text:str in text count-words text.len 1 + 2 / assert<= end
end

@xfail "b - a does not fit into 64 bits"
test "the middle of two numbers far apart"
    -9000000000000000000 9000000000000000000 middle 0 assert=
end
```

## Next steps

- [Finding bugs](debugging.md): when a test fails and you do not see why.
- `l2 docs path:test.sl` lists all checks and declarations.
- [CONTRIBUTING.md](../../CONTRIBUTING.md) tells how L2 itself is tested.
