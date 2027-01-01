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

[* | text:str] -> [* | n:int]
word count-words
    0 0 let text:str n inside in
        text.len for i in
            text.ptr i + u8@ ' ' == if
                0 inside!
            elif inside not if
                1 n+!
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

A line break is not a space, so the two lines are one word. Compare with `' ' <=` instead of
`' ' ==`: then every control character ends a word too.

```bash
sed -i "s/' ' ==/' ' <=/" words.sl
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

### Try it: what shall it do

<!-- exercise: checks -->

`count-words` counts the words of a text. You write what is tested: at least one check for
an empty text, one for a text with a space in front, and one for more than one word. The
right `count-words` must pass, and each of the wrong ones below must be found.

```l2 start
import stdlib.sl
import test.sl

word checks
  "one" count-words 1 assert=
end
```

```l2 tests
import lang/hook.sl

[* | text:str] -> [* | n:int]
hook count-words

[* | text:str] -> [* | n:int]
word right
  0 0 let text:str n inside in
    text.len for i in
      text.ptr i + u8@ ' ' <= if 0 inside!
      elif inside not if 1 n+! 1 inside! end
    end
    n
  end
end

[* | text:str] -> [* | n:int]
word always-one 2drop 1 end

# Right, but for the empty text.
[* | text:str] -> [* | n:int]
word not-empty 2dup nip 0 == if 2drop 1 else right end end

# Counts the spaces, and one more.
[* | text:str] -> [* | n:int]
word gaps
  let text:str in
    text.len 0 == if 0 ret end
    1 text.len for i in text.ptr i + u8@ ' ' == if 1 + end end
  end
end

test "the right one passes" &right is count-words checks end
@xfail "it is wrong"
test "found: always 1" &always-one is count-words checks end
@xfail "it is wrong"
test "found: 1 for an empty text" &not-empty is count-words checks end
@xfail "it is wrong"
test "found: counts the spaces" &gaps is count-words checks end
```

<details>
<summary>Hints</summary>

1. A check is three things in a line: the input, the word, and what must come out. The one
   for the empty text is `"" count-words 0 assert=`.
2. For a space in front write `" two words"`. There are 2 words in it, but a word that counts
   spaces says 3.

</details>

<details>
<summary>Solution</summary>

```l2 solution
import stdlib.sl
import test.sl

word checks
  "one" count-words 1 assert=
  "" count-words 0 assert=
  " two words" count-words 2 assert=
end
```

Worth keeping: nothing, one, many, and something odd: four inputs find most mistakes.

</details>

## Checks

| Check | Passes when |
|---|---|
| `a b assert=`, also `assert!=` `assert<` `assert<=` `assert>` `assert>=` | the numbers compare so |
| `flag assert-true`, `flag assert-false` | the flag is not 0, is 0 |
| `thing assert-found` | it is not 0, as a word leaves when it finds nothing; the thing stays on the stack |
| `x low high assert-in-range` | x is from low to high |
| `s1 s2 assert-str=`, `assert-str!=` | the strings are equal, or not |
| `text part assert-contains`, `assert-not-contains` | the part is in the text, or not |
| `text part assert-starts-with`, `assert-ends-with` | the text starts, or ends, with it |
| `text pattern assert-match` | the regular expression fits somewhere |
| `x y eps assert-float~` | the floats differ by no more than eps |

A check that fails does not end the test, so one run shows all that is wrong. (Only `assert-found`
ends it: what would follow has nothing to work with.)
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
    assert-raises ( 0 as ptr @ drop )
end

test "part of the output"
    capture-stdout ( greet ) let out:str in
        out "ell" assert-contains
        out str_free
    end
end
```

A test also fails when it leaves something on the stack, or takes what is not its own.

### Try it: what it prints

<!-- exercise: prints -->

`greet` shall print "hello, NAME" and a line break. For an empty name it shall print nothing
on stdout, but "no name" on stderr. Write the checks for both, with `assert-stdout` and
`assert-stderr`. Two wrong ones must be found.

```l2 start
import stdlib.sl
import test.sl

word checks
  "hello, Ann\n" assert-stdout ( "Bob" greet )
end
```

```l2 tests
import lang/hook.sl

[* | name:str] -> [*]
hook greet

[* | name:str] -> [*]
word right dup 0 == if 2drop "no name" eputs else "hello, " write_buf puts end end

[* | name:str] -> [*]
word no-break dup 0 == if 2drop "no name" eputs else "hello, " write_buf write_buf end end

[* | name:str] -> [*]
word silent dup 0 == if 2drop else "hello, " write_buf puts end end

test "the right one passes" &right is greet checks end
@xfail "it is wrong"
test "found: no line break" &no-break is greet checks end
@xfail "it is wrong"
test "found: silent without a name" &silent is greet checks end
```

<details>
<summary>Hints</summary>

1. The first check calls `greet` with another name than the one it expects. Mend that first.
2. The second one has an empty name: `"no name\n" assert-stderr ( "" greet )`.

</details>

<details>
<summary>Solution</summary>

```l2 solution
import stdlib.sl
import test.sl

word checks
  "hello, Ann\n" assert-stdout ( "Ann" greet )
  "no name\n" assert-stderr ( "" greet )
end
```

Worth keeping: test the way a word fails as well as the way it works. It is where nobody looks.

</details>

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

# The number half way from a to b.
[*, a:int | b:int] -> [* | c:int]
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

When an input fails, the runner tries smaller ones, and reports the smallest it finds that
still fails. Here the reason is easy to see: half of 1 is no whole number, and the result is always
rounded towards the first number. `--seed` gives the same inputs again; without it they are
new in each run, and the report names the seed.
The other generators are `gen-bool`, `gen-char` and `min max gen-string`.

### Try it: a rule for all numbers

<!-- exercise: rule -->

`keep-in` keeps a number between two limits: `7 0 5 keep-in` is 5. Write `rule`, which checks
two things for a number n. `n 10 20 keep-in` lies from 10 to 20. And when n itself does, it is
n. The tests give it 100 numbers. There is only the effect yet. Write the whole word.

```l2 start
import stdlib.sl
import test.sl

[* | n:int] -> [*]
```

```l2 tests
import lang/hook.sl

[*, n:int, low:int | high:int] -> [* | m:int]
hook keep-in

[*, n:int, low:int | high:int] -> [* | m:int]
word right rot min max end

[*, n:int, low:int | high:int] -> [* | m:int]
word no-top drop max end

[*, n:int, low:int | high:int] -> [* | m:int]
word ends-only let n low high in n high >= if high else low end end end

property "holds for the right one" ( 0 30 gen-int ) &right is keep-in rule end
@xfail "it is wrong"
property "found: no upper limit" ( 0 30 gen-int ) &no-top is keep-in rule end
@xfail "it is wrong"
property "found: only the limits themselves" ( 0 30 gen-int ) &ends-only is keep-in rule end
```

<details>
<summary>Hints</summary>

1. `n 10 20 keep-in 10 20 assert-in-range` checks the first thing.
2. The second is only for some n: `n 10 >= n 20 <= and if ... end`.

</details>

<details>
<summary>Solution</summary>

```l2 solution
import stdlib.sl
import test.sl

[* | n:int] -> [*]
word rule
  let n in
    n 10 20 keep-in 10 20 assert-in-range
    n 10 >= n 20 <= and if n 10 20 keep-in n assert= end
  end
end
```

Worth keeping: a rule needs no expected number, so it can be tried with inputs nobody thought of.

</details>

## Without a rule: `l2 fuzz`

Many mistakes need no rule to show: the word crashes, reads past the end of a text, or never
ends. `l2 fuzz` looks for an input that does that. It takes a file and a word, and makes the
inputs from the kinds in the effect:

<!-- file: initials.sl -->

```l2
import stdlib.sl
import str.sl

# The first letter of each word.
[* | text:str] -> [* | own s:str]
word initials
    16 strbuf_new let text:str sb in
        text.len for i in
            text.ptr i + u8@ ' ' == if sb text.ptr i 1 + + 1 strbuf_append sb! end
            i 0 == if sb text.ptr 1 strbuf_append sb! end
        end
        sb strbuf_str str_copy sb strbuf_free
    end
end

word main "ada lovelace" initials puts 0 end
```

```output
al
```

```bash
l2 fuzz initials.sl initials --seed 1 | head -6
```

```text
initials: segmentation fault in word memcpy at stdlib/core/mem.sl:270
  it reads 1 byte past the end of text
  called from strbuf_append at stdlib/strbuf.sl:173
  called from initials at initials.sl:9

    " " edge_copy initials
```

The last line is the call that fails, as short as it can be made. `edge_copy` puts the text at
the end of the readable memory, so that one byte too far is a crash and not luck. `--save`
writes a test of it into a file. Then the word is mended, and the test stays.
[The reference](../reference/fuzz.md) tells what else is a failure.

When you write a word anew, `l2 fuzz --same OLD NEW FILE` looks for an input for which the two do
not do the same.

### Try it: the input that l2 fuzz found

<!-- exercise: initials -->

This is the word from above. It shall leave the first letter of each word, one after the
other, as a new string. For the input " " it reads past the end. And two spaces in a row are
not right either. Mend it.

```l2 start
import stdlib.sl
import str.sl

[* | text:str] -> [* | own s:str]
word initials
  16 strbuf_new let text:str sb in
    text.len for i in
      text.ptr i + u8@ ' ' == if sb text.ptr i 1 + + 1 strbuf_append sb! end
      i 0 == if sb text.ptr 1 strbuf_append sb! end
    end
    sb strbuf_str str_copy sb strbuf_free
  end
end
```

```l2 tests
import test.sl
import lang/values.sl

test-each "initials" ( "ada lovelace" "al" ) ( "one" "o" ) ( "" "" ) ( " " "" ) ( "a  b " "ab" ) ( " x" "x" )
  let text:str want:str in
    # (a copy that ends where the readable memory ends)
    text edge_copy initials let s:str in s want assert-str= s str_free end
  end
end
```

<details>
<summary>Hints</summary>

1. After a space there may be another space, or nothing at all. Look at each letter itself and
   not at the one after a space: it counts when it is no space, and when it is the first one
   or has a space in front.
2. The test for a letter that counts:

   ```
   text.ptr i + u8@ ' ' != if
     i 0 == or-if text.ptr i 1 - + u8@ ' ' == end if ... end
   end
   ```

</details>

<details>
<summary>Solution</summary>

```l2 solution
import stdlib.sl
import str.sl

[* | text:str] -> [* | own s:str]
word initials
  16 strbuf_new let text:str sb in
    text.len for i in
      text.ptr i + u8@ ' ' != if
        i 0 == or-if text.ptr i 1 - + u8@ ' ' == end if
          sb text.ptr i + 1 strbuf_append sb!
        end
      end
    end
    sb strbuf_str str_copy sb strbuf_free
  end
end
```

Worth keeping: looking back is safer than looking ahead: what you have passed is there.

</details>

## Two ways that shall do the same: `law`

Sometimes the rule is that two pieces of code do the same. Write that down as a law. `l2 test` runs
both sides with the same random inputs, and the compiler puts the right side in place of the left
one in your program:

<!-- file: laws.sl -->

```l2
import stdlib.sl
import lang/law.sl

[* | n:int] -> [* | n:int]
word twice 2 * end

[* | n:int] -> [* | n:int]
word half 2 / end

law twice twice => 4 *
law twice half =>

word main 5 twice twice puti cr 0 end
```

```bash
l2 test laws.sl | grep ' law ' | sed 's/ *(.*//'
```

```text
PASS law twice twice => 4 *
FAIL law twice half =>
```

Did you believe the second one? Below the line `l2 test` prints a number for which it is wrong,
such as 4611686018427387904: twice that does not fit into a cell. So run the tests before you trust
a law. [The reference](../reference/laws.md) has more, also ready-made laws for texts.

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

### Try it: a buffer for every test

<!-- exercise: a-buffer -->

Each of the tests needs a `strbuf` with "log: " in it, and it must be freed afterwards. Fill in
`before-each` and `after-each`. The test finds what the first leaves on the stack, and leaves
the buffer there for the second.

```l2 start
import stdlib.sl
import test.sl
import strbuf.sl

before-each
  0
end

after-each
  drop
end
```

```l2 tests
test "begins with the word"
  dup if dup strbuf_str "log: " assert-str= else "there is no buffer" fail-test end
end

test "can be written to"
  dup if "x" strbuf_append dup strbuf_str "log: x" assert-str= else "there is no buffer" fail-test end
end

global live
before-all halloc_count live! end
after-all halloc_count live@ - 0 assert= end
```

<details>
<summary>Hints</summary>

1. `64 strbuf_new` makes one. `"log: " strbuf_append` takes the buffer from the stack and
   leaves it there.
2. `after-each` has the buffer on the stack: `strbuf_free`.

</details>

<details>
<summary>Solution</summary>

```l2 solution
import stdlib.sl
import test.sl
import strbuf.sl

before-each
  64 strbuf_new "log: " strbuf_append
end

after-each
  strbuf_free
end
```

Worth keeping: each test begins with a fresh one, so the order of the tests does not matter.

</details>

## Tasks: `test-async`

A test of a program with tasks ([task groups](../reference/stdlib.md#task-groups-taskgroupsl))
has two problems. It waits as long as the tasks wait. And it runs them in one order, when
the bug is in another. `test-async` runs its body 100 times, each time in another order. In
it, time stands still while a task can run, and then jumps to the next timer. This counter
loses a visitor:

<!-- file: visitors_test.sl -->

```l2
# docs:skip-check (a test that fails)
import stdlib.sl
import taskgroup.sl
import async_test.sl

global visitors

# A visitor comes after some milliseconds; the number is saved somewhere slow.
[* | after:int] -> [*]
word visit
    async_sleep_ms
    visitors @
    5 async_sleep_ms
    1 + visitors!
end

test-async "every visitor counts"
    0 visitors!
    task-group
        q( 3600000 visit ) task_start
        q( 1000 rand 20 % + visit ) task_start
        q( 1000 visit ) task_start
    end
    visitors @ 3 assert=
end
```

```bash
l2s visitors_test.sl -o visitors_test
./visitors_test --seed 7 --no-timing
```

<!-- varies: [info] -->

```text
[info] built visitors_test
F

FAIL every visitor counts (visitors_test.sl:17)
  visitors_test.sl:17: 30 of 100 runs fail, the shortest with 10 steps
      again, alone: L2_ASYNC_SEED=7/0 (async.sl's own order)
  visitors_test.sl:24: assert= failed
      visitors @ 3 assert=
      expected: 3
        actual: 2
      the steps of the tasks:
            0 ms  task 2 (visitors_test.sl:20): sleeps until 3600000 ms, in async_sleep_ms < visit
            0 ms  task 3 (visitors_test.sl:21): sleeps until 1004 ms, in async_sleep_ms < visit
            0 ms  task 4 (visitors_test.sl:22): sleeps until 1000 ms, in async_sleep_ms < visit
         1000 ms  task 4 (visitors_test.sl:22): sleeps until 1005 ms, in async_sleep_ms < visit
         1004 ms  task 3 (visitors_test.sl:21): sleeps until 1009 ms, in async_sleep_ms < visit
         1005 ms  task 4 (visitors_test.sl:22): ends
         1009 ms  task 3 (visitors_test.sl:21): ends
      3600000 ms  task 2 (visitors_test.sl:20): sleeps until 3600005 ms, in async_sleep_ms < visit
      3600005 ms  task 2 (visitors_test.sl:20): ends

0 passed, 1 failed (seed 7)
```

One visitor comes after an hour, and the test takes no time. The message shows the shortest
failing run that was found: task 3 read the
number at 1004 ms, and task 4 saved its own at 1005 ms. The seed gives the same run again:

```bash
L2_ASYNC_SEED=7/0 ./visitors_test --no-timing | grep "expected\|actual"
```

```text
      expected: 3
        actual: 2
```

Other things that fail such a test:

- **A deadlock**: no task can run, and no timer will wake one. The message says what each
  task waits for.
- **A loop that yields until a time has come.** Time stands still while it runs, so it never
  ends. Let it sleep.

A socket of the network, another program or a child process takes the time it takes. No clock
can jump over that, and the message says when a test waited for one. Use `mem_pair` in place
of a connection: two ends, each like a socket. `mem_listener` and `mem_connect` are for a
server that accepts. `@runs N` before `test-async` gives another number of runs. More is at
the top of `stdlib/async_test.sl`.

### Try it: the last ticket

<!-- exercise: last-ticket -->

`buy` sells a ticket: 1 when the buyer has one, 0 when none is left. Paying takes a while, and
meanwhile others buy too. Then there are more buyers with a ticket than tickets. Change `buy`
so that this can't happen, in any order.

```l2 start
import stdlib.sl
import taskgroup.sl

global left

[*] -> [*]
word pay 20 async_sleep_ms end

[*] -> [* | ok:bool]
word buy
  left@ 0 == if 0 ret end
  pay
  left@ 1 - left!
  1
end
```

```l2 tests
import async_test.sl
import test.sl

global sold

word sell-to let buyers in
  0 sold!
  task-group
    buyers for q( rand 40 % async_sleep_ms buy sold+! ) task_start end
  end
end end

test-async "enough for all"
  5 left!
  3 sell-to
  sold@ 3 assert=
  left@ 2 assert=
end

test-async "more buyers than tickets"
  3 left!
  6 sell-to
  sold@ 3 assert=
  left@ 0 assert=
end

test-async "paying still takes its time"
  1 left!
  monotonic_ns task-group q( buy 1 assert= ) task_start end elapsed_ms 20 assert=
end
```

<details>
<summary>Hints</summary>

1. Between the look at `left` and the change of `left` there is a wait. All others can run
   there.
2. Take the ticket first, then pay.

</details>

<details>
<summary>Solution</summary>

```l2 solution
import stdlib.sl
import taskgroup.sl

global left

[*] -> [*]
word pay 20 async_sleep_ms end

[*] -> [* | ok:bool]
word buy
  left@ 0 == if 0 ret end
  left@ 1 - left!
  pay
  1
end
```

Worth keeping: a task is only interrupted where it waits. What must not be interrupted stands
between two waits.

</details>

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
- `--cpu-time` lets the time limits count what a test works and not the clock's time, so that a
  busy machine fails none. One that waits has five times as long.
- `--no-fork` runs the tests in one process, for a debugger.
- A file with a `main` of its own calls `run-tests` in it, which leaves the exit status.
- `--help` lists the other options. `L2TEST_OPTS` holds options for every run.

`l2 cov` runs the tests and says how many lines of each file they reached:

```bash
l2 cov words_test.sl | grep lines
```

```text
/home/you/words.sl: 11/11 lines (100.0%)
/home/you/words_test.sl: 7/7 lines (100.0%)
total: 18/18 lines (100.0%)
```

Lines that no test reached are listed under their file. They are the place for the next test.

## A test that passes only sometimes

Yesterday it failed, today it passes, and nobody changed anything. Such a test depends on how fast
it runs, or on which of its threads comes first. `l2 test --stress` runs each test of a project 100
times, on all CPUs and on one, with other programs beside it and without:

<!-- not run: what luck finds differs each time -->

```text
$ l2 test --stress
SOMETIMES tests/race.sl: 2 of 100 runs failed; run 13, on all CPUs: its output differs
  line 1: expected 40000, got 31424
PASS tests/words.sl (100 runs)
1 passed every run, 1 did not
```

With threads there is a surer way than luck. `l2 test --order 1:50` runs the test in 50 orders
of its threads and says which one failed. The same number gives the same order again, so you can
look at that run in the debugger: [threads.md](threads.md) and
[the tools](../tools.md#tests-that-pass-only-sometimes) show how.

## Tests next to the code

You can also keep a test beside the word that it checks. Write it as a word, with `test`
after its `end`:

<!-- file: app.sl -->

```l2
import stdlib.sl
import test.sl

[* | int] -> [* | y:int]
word double 2 * end

[*] -> [*]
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

[* | text:str] -> [* | n:int]
word count-words
    0 0 let text:str n inside in
        text.len for i in
            text.ptr i + u8@ ' ' <= if 0 inside!
            elif inside not if 1 n+! 1 inside! end
        end
        n
    end
end

[*, a:int | b:int] -> [* | int]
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
