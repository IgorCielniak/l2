# Finding bugs

A program crashes, or prints a wrong number. This tutorial shows how to get from there to
the line that is wrong. The tools come in the order in which you should try them: first the
compiler's warnings, then a build that checks itself, then a debugger.

Mistakes with memory (leaks, writing past the end of a block) are in
[memory.md](memory.md#finding-leaks). Tests, which keep a bug away once you have found it, are
in [testing.md](testing.md).

## Read the warnings

The compiler follows the stack through every word. This program has three mistakes:

<!-- file: stack.sl -->

```l2
# docs:skip-check (it has mistakes on purpose)
import stdlib.sl

[*, x:int | y:int] -> [* | int]
word square dup * end

# x, kept between 0 and 255.
[* | x:int] -> [* | int]
word to-byte
    dup 255 > if drop 255 end
    dup 0 < if 0 end
end

[* | name:str] -> [*]
word greet "hello, " write_buf puts end

word main
    7 square puti cr
    -5 to-byte puti cr
    greet
    0
end
```

```bash
l2 build stack.sl -o stack
```

```text
error[effect-wrong]: 'square' leaves 2 cells, [*, int | int], but its effect says 1, [* | int]
  --> /home/you/stack.sl:4:23
    |
  4 | [*, x:int | y:int] -> [* | int]
    |                       ^^^^^^^^^
error[effect-wrong]: 'to-byte' leaves the stack +1 on one path and +0 on another where they meet (line 11)
  --> /home/you/stack.sl:8:1
    |
  8 | [* | x:int] -> [* | int]
    | ^^^^^^^^^^^^^^^^^^^^^^^^
error[warning-stack-check]: in 'main': 'greet' needs 2 values, but only 0 on the stack
  --> /home/you/stack.sl:20:5
     |
  20 |     greet
     |     ^^^^^

3 error(s) emitted
```

- `main` calls `greet` without a name. `greet` would print whatever lies below the stack.
- `to-byte` forgets a `drop`: for a negative number it leaves two cells. The line is the one
  where the two ways through the word meet.
- The effect of `square` is wrong. It names two inputs, the word takes one, so one is left over.
  The compiler checks the callers against the effect: it has to be right before the rest is
  looked at.

A loop is checked too: each round must leave the stack as it found it. `for` pushes
nothing, so the `let` of this word takes a cell that is not its own, once a round:

```l2
# docs:skip-check (it has a mistake on purpose)
[* | n:int] -> [*]
word show for let i in i puti cr end end end
```

```text
error[effect-wrong]: 'show' has a loop at line 3 that takes 1 cell a round, so what the word leaves depends on how often it runs, but its effect says [* | n:int] -> [*] (`...` in it is any number of cells)
```

`for i in ... end` is what was meant.

A word whose effect is wrong stops the build. A word without an effect does not, and neither does
the call of `greet`: the program would be built all the same, and even seem to work. Do not run
it. A warning about the stack is almost always a bug. With `--Werror` a warning stops the build.

When you do not see where a word goes wrong, print its stack after each step:

```bash
l2 stack stack.sl to-byte
```

```text
to-byte [* | x:int] -> [* | int]
     10:5  dup   [x:int x:int]
     10:9  255   [x:int x:int 255:int]
    10:13  >     [x:int bool]
    10:15  if    [x:int]
    10:18  drop  []
    10:23  255   [255:int]
     11:5  dup   [255|x:int 255|x:int]
     11:9  0     [255|x:int 255|x:int 0:int]
    11:11  <     [255|x:int bool]
    11:13  if    [255|x:int]
    11:16  0     [255|x:int 0:int]
```

At the end two cells are left where there should be one. An `else` starts from the stack
its `if` had, and where two paths meet a cell that differs is written `a|b`; `?` stands
where the stack is not known. Behind the `:` is the type, when it is known.

`l2 check FILE` looks for mistakes without building, and is stricter: a value of the wrong
[kind](kinds.md) and a forgotten error code are errors there. FILE may be a library, without
`main`: all its words are checked. `l2 lint FILE` adds more warnings, such as words nobody uses.
`l2 explain CODE` explains a message, with the code that stands in its brackets.

### Try it: what the compiler says

<!-- exercise: to-byte -->

This is `to-byte` from above. It shall keep a number between 0 and 255. The compiler has a
complaint about it, and the tests cannot run before that is gone. Read it, and mend the word.

```l2 start
import stdlib.sl

[* | x:int] -> [* | y:int]
word to-byte
  dup 255 > if drop 255 end
  dup 0 < if 0 end
end
```

```l2 tests
import test.sl

test-each "to-byte" ( 100 100 ) ( 300 255 ) ( -5 0 ) ( 0 0 ) ( 255 255 )
  let x want in x to-byte want assert= end
end
```

<details>
<summary>Hints</summary>

1. The two ways through an `if` must leave the same number of cells. Follow the stack for -5:

   ```
   [* | -5]      dup 0 <
   [*, -5 | 1]   if
   [* | -5]      0
   [*, -5 | 0]   end
   ```

2. The first `if` does it right: it drops the old number before it puts the new one there.

</details>

<details>
<summary>Solution</summary>

```l2 solution
import stdlib.sl

[* | x:int] -> [* | y:int]
word to-byte
  dup 255 > if drop 255 end
  dup 0 < if drop 0 end
end
```

Worth keeping: a warning about the stack is almost always a bug. Look at it before you look at
anything else.

</details>

## Build with `--debug`

What the compiler cannot see, the program can check while it runs. Here a list is missing:

<!-- file: crash.sl -->

```l2
import stdlib.sl

# The sum of a [ ... ] list's cells (its count is in the first cell).
[* | list:ptr] -> [* | sum:int]
word sum-list
    0 let list sum in
        list @ for i in
            list i 1 + 8 * + @ sum+!
        end
        sum
    end
end

[*, name:str | list:ptr] -> [*]
word report
    let name:str list in
        name write_buf ": " write_buf list sum-list puti cr
    end
end

word main
    "small" [ 1 2 3 ] report
    "none" 0 report                  # 0 is not a list
    0
end
```

A normal build says only `Segmentation fault`. With `--debug` you get what happened, the word
and its line, and the words that called it:

```bash
l2s crash.sl --debug -o crash
./crash || echo "exit $?"
```

<!-- varies: Segmentation fault -->

```text
[info] built crash
small: 6
none: error: segmentation fault in word sum-list at crash.sl:7: reading address 0 (a null pointer?)
  called from report at crash.sl:17
  called from main at crash.sl:23
data stack: 1 cell
Segmentation fault
exit 139
```

Read it from the top: line 7 in `sum-list` read address 0, where nothing is. `report` called it
in line 17, and `main` called `report` in line 23: there is the 0 that is not a list. A small
address such as 8 or 24 is a null pointer too: a field of a struct, or a cell of a list, that is
at 0. A division by zero and a stack that ran over are called that. See
[what a crash says](../compiler.md#what-a-crash-says) for the rest.

A `--debug` build also stops when a word takes more cells than there are, and when a stack
runs over:

<!-- file: short.sl -->

```l2
# docs:skip-check (it has a mistake on purpose)
import stdlib.sl

[*, a:int, b:int | c:int] -> [* | sum:int]
word add3 + + end

# 1 + 2 + ... + n, and 100 more.
word total
    let n in 0 n for i in i 1 + + end end
    100 add3                         # add3 needs three
end

word main
    10 total puti cr
    0
end
```

```bash
l2s short.sl --debug --no-stack-check -o short 2> /dev/null
./short || echo "exit $?"
```

```text
[info] built short
error: data stack underflow in word: add3
exit 134
```

(`--no-stack-check` is there for the example only: without it the compiler finds this mistake itself,
`in 'main': 'total' needs 2 values, but only 1 on the stack`.)

<!-- file: deep.sl -->

```l2
import stdlib.sl

word count-down
    dup 0 > if dup 1 - count-down end       # leaves its cell behind
end

word main
    100000 count-down
    "done" puts
    0
end
```

```bash
l2s deep.sl --debug -o deep 2> /dev/null
./deep || echo "exit $?"
```

<!-- varies: Segmentation fault | data stack: -->

```text
[info] built deep
error: data stack overflow in word count-down at deep.sl:4 (a recursion without an end? --stack-size makes the stack larger)
  called from main at deep.sl:8
data stack: 8297 cells
Segmentation fault
exit 139
```

The data stack has room for 8192 cells (`--stack-size` changes it). A normal build stops
there too, with `error: data stack overflow` and no words.

A `--debug` build is slow, since nothing is optimized. Use it while you look for a bug. When
the bug shows only in the optimized program, add single checks to a normal build:

| Option | What it finds |
|---|---|
| `--crash-handler` | the cause of a crash, its word and line, and the callers |
| `--check-dstack` | a word called with too few cells |
| `--check-rstack` | a word that leaves something on the return stack, or takes it (`>r`, `r>`) |
| `--check-overflow` | `+`, `-` and `*` whose result does not fit into 64 bits |
| `--check-memory` | writing past a block, or using it after its end ([memory.md](memory.md#overruns-and-use-after-free)) |

All but `--check-rstack`, `--check-overflow` and `--check-memory` are part of `--debug`. In an
optimized build a small word may be part of its caller. The report names it all the same.

### Try it: an answer, not a crash

<!-- exercise: item -->

`item` shall leave a list's cell number i and 1. When there is no such cell, it shall leave 0
and 0, and not crash. When the list is 0, there is no cell at all. There is only the effect
yet. Write the whole word. (A list begins with its count, so cell i is 8 * (i + 1) bytes after
its start.)

```l2 start
import stdlib.sl

[*, list:ptr | i:int] -> [*, value:int | there:bool]
```

```l2 tests
import test.sl

test-each "item" ( 0 10 1 ) ( 2 30 1 ) ( 3 0 0 ) ( -1 0 0 ) ( 1000000000 0 0 )
  let i value there in
    [ 10 20 30 ] i item there assert= value assert=
  end
end

test "0 is no list"
  0 0 item 0 assert= 0 assert=
end
```

<details>
<summary>Hints</summary>

1. Say no first: `if 0 0 ret end`, once for the list that is 0, and once for an i below 0 or
   not below `list @`.
2. The two conditions cannot be one with `or`: it computes both sides, and `list @` of 0
   crashes. So two lines, the one for 0 first (or `or-if`, see
   [Control flow](control_flow.md#only-when-it-matters-and-if-and-or-if)).

</details>

<details>
<summary>Solution</summary>

```l2 solution
import stdlib.sl

[*, list:ptr | i:int] -> [*, value:int | there:bool]
word item
  let list i in
    list 0 == if 0 0 ret end
    i 0 < i list @ >= or if 0 0 ret end
    list i 1 + 8 * + @ 1
  end
end
```

Worth keeping: `and` and `or` compute both sides. What makes the second one safe has to be an `if`
before it, or the condition an `or-if`.

</details>

### Try it: out in the middle

<!-- exercise: first-even --check-rstack -->

`first-even` shall leave the first even number of a list, or 0. It counts on the return stack:
`>r` puts the counter there, `r@` reads it. The word may end in the middle of the loop. Fill in
that line. The tests run with `--check-rstack`, which finds a counter that stays behind.

```l2 start
import stdlib.sl

[* | list:ptr] -> [* | n:int]
word first-even
  dup @ >r
  while r@ 0 > do
    8 +
    # when the cell here is even: leave it, and end the word
    r> 1 - >r
  end
  rdrop drop 0
end
```

```l2 tests
import test.sl

test "in the middle"
  [ 3 7 8 9 10 ] first-even 8 assert=
end

test "the first one"
  [ 2 4 ] first-even 2 assert=
end

test "none"
  [ 3 5 ] first-even 0 assert=
end
```

<details>
<summary>Hints</summary>

1. The address of the cell is on the stack: `dup @ 2 % 0 ==` asks whether it is even. Then
   `@` puts the number in its place.
2. Before `ret` the counter must go: `rdrop`.

</details>

<details>
<summary>Solution</summary>

```l2 solution
import stdlib.sl

[* | list:ptr] -> [* | n:int]
word first-even
  dup @ >r
  while r@ 0 > do
    8 +
    dup @ 2 % 0 == if @ rdrop ret end
    r> 1 - >r
  end
  rdrop drop 0
end
```

Worth keeping: a way out in the middle must tidy up as the end does. With a `let` name for the
counter there is nothing to tidy.

</details>

## Step through the program

`l2 db` builds a program with `--debug` and starts L2's debugger. It stops at a word or a
line, goes on line by line, and shows the stack. Here its commands come from a file. You
would type them at the prompt `(l2db)`:

<!-- file: session.txt -->

```text
break report
run
stack
step
continue
continue
where
quit
```

```bash
l2 db crash.sl < session.txt; echo
```

<!-- varies: (l2db) <3> | Breakpoint 1 at -->

```text
(l2db) Breakpoint 1 at 0x40049a: report, crash.sl:16
(l2db) Breakpoint 1, report at crash.sl:16
16	    let name:str list in
(l2db) <3> 4197347 5 136931438415872
(l2db) report at crash.sl:17
17	        name write_buf ": " write_buf list sum-list puti cr
(l2db) small: 6
Breakpoint 1, report at crash.sl:16
16	    let name:str list in
(l2db) none: Program received SIGSEGV
sum-list at crash.sl:7
7	        list @ for i in
(l2db) #0  sum-list at crash.sl:7
#1  report at crash.sl:17
#2  main at crash.sl:23
#3  _start
(l2db) 
```

`step` goes into a word that is called, `next` goes over it, and `finish` runs to its end.
`stack` prints the data stack, the top last. `list` shows the source, and `help` all
commands.

You can do all of this in an editor too. In VS Code, after `l2 editor vscode`, set a breakpoint in
the margin and press F5. Neovim and Emacs need [a few lines](../tools.md#in-an-editor).

`gdb` works too: `l2 debug crash.sl` starts it. Words are functions there, with their lines.

### After the crash

A program that crashed somewhere else, or once in a week, leaves a core file, when the shell
that started it allows that:

<!-- not run: whether and where the kernel writes the file depends on the machine -->

```bash
ulimit -c unlimited
./crash
l2 db --core core.48213
```

Then `where`, `locals`, `print` and `stack` show the program as it was at its end, all threads
too. Nothing runs any more, so `step` and `continue` do not work. `run` starts the program
again, with the arguments it had. Keep the program you built: the core file has its memory, but
not its code. [The tools](../tools.md#a-program-that-crashed) says where core files go on your
system.

### Going back

The place of a crash is often not the place of the mistake. This program divides by a limit that
is 0. It was 50 at first, so who made it 0?

<!-- file: limit.sl -->

```l2
import stdlib.sl
import lang/gvars.sl

global g_limit
global g_sum

[* | price:int] -> [*]
word take
    dup 100 > if drop 0 g_limit! ret end
    g_sum+!
end

word main
    50 g_limit!
    20 take 5 take 250 take 15 take
    g_sum@ 100 * g_limit@ / puti cr
    0
end
```

Told to `record`, the debugger can go back in what the program did. `last-write` goes to where a
variable was written last, and `rcontinue` runs backwards to the breakpoint before:

<!-- file: back.txt -->

```text
record
run
last-write g_limit
break take
rcontinue
stack
where
quit
```

```bash
l2 db limit.sl < back.txt; echo
```

<!-- varies: Breakpoint 1 at -->

```text
(l2db) Recording starts when the program does
(l2db) Program received SIGFPE
main at limit.sl:16
16	    g_sum@ 100 * g_limit@ / puti cr
(l2db) g_limit is written here
(past 2) take at limit.sl:9
9	    dup 100 > if drop 0 g_limit! ret end
(l2db) Breakpoint 1 at 0x40025d: take, limit.sl:9
(l2db) (past 3) Breakpoint 1, take at limit.sl:9
9	    dup 100 > if drop 0 g_limit! ret end
(l2db) <1> 250
(l2db) #0  take at limit.sl:9
#1  main at limit.sl:15
#2  _start
(l2db) 
```

It was `take`, and it was called with 250. No second run was needed, and no guess where to stop
it. `rstep`, `rnext` and `rfinish` go back by a line, over a call and to the caller.

The same in lev, the editor: F5 starts the program, and Shift-F7 records from where it stands.
Later, with the cursor on `g_limit`, Shift-F8 goes to the line that wrote it last. F7 goes to the
breakpoint before. The line is marked `◀` while you are in the past, and the usual keys go
forward again. [The tools](../tools.md#going-back) lists all of it, and its limits.

## See every call

Sometimes one stop tells too little: you want to see what a word was given each time, and what it
gave back. `l2 trace` shows that, by the names of the effect:

<!-- file: shop.sl -->

```l2
import stdlib.sl
import except.sl
import lang/fill.sl

struct Item
    field price int
    field count int
end

[* | item:Item] -> [* | total:int]
word cost let i:Item in i.price@ i.count@ * end end

[*, total:int | code:str] -> [* | total:int]
word discount
    let total code:str in
        code "" streq if total ret end
        code "half" streq if total 2 / ret end
        "no such code" throw_msg
    end
end

[*, item:Item | code:str] -> [* | total:int]
word pay let i:Item code:str in i cost code discount end end

[*, price:int | count:int] -> [* | item:Item]
word item let p c in Item.size alloc Item{ price: p count: c } end end

word main
    3 4 item "" pay puti cr
    10 5 item "half" pay puti cr
    try 7 1 item "hafl" pay puti cr catch err_free "not paid" puts end
    0
end
```

```bash
l2 trace pay cost discount --no-times -- shop.sl
```

```text
pay(item: Item(price: 3, count: 4), code: "")
  cost(item: Item(price: 3, count: 4)) -> total: 12
  discount(total: 12, code: "") -> total: 12
pay -> total: 12
12
pay(item: Item(price: 10, count: 5), code: "half")
  cost(item: Item(price: 10, count: 5)) -> total: 50
  discount(total: 50, code: "half") -> total: 25
pay -> total: 25
25
pay(item: Item(price: 7, count: 1), code: "hafl")
  cost(item: Item(price: 7, count: 1)) -> total: 7
  discount(total: 7, code: "hafl") threw "no such code"
pay threw "no such code"
not paid
```

A call made inside another is indented. The last customer wrote `hafl`. When there are thousands
of calls, ask for the ones that matter: those that fail, or those where a condition holds.

```bash
l2 trace discount --failed --no-times -- shop.sl
l2 trace cost --if "item.count@ 4 >" --no-times -- shop.sl
```

```text
12
25
discount(total: 7, code: "hafl") threw "no such code"
not paid
12
cost(item: Item(price: 10, count: 5)) -> total: 50
25
not paid
```

Without `--no-times` each line ends with the time the call took. `--summary` counts the calls
and adds up their times, and `--attach PID` looks at a program that runs.
[The tools](../tools.md#every-call-of-a-word-l2-trace) has the rest.

### Try it: read the trace

<!-- exercise: digit-sum -->

`digit-sum` shall add the digits of a number: 6 for 105. It leaves 5. This is its trace:

```
digit-sum(n: 105)
  digit-sum(n: 10) -> sum: 0
digit-sum -> sum: 5
```

Which call gives the first wrong answer? Mend the word.

```l2 start
import stdlib.sl

[* | n:int] -> [* | sum:int]
word digit-sum
  let n in
    n 10 % 0 == if 0 ret end
    n 10 % n 10 / digit-sum +
  end
end
```

```l2 tests
import test.sl

test-each "digit-sum" ( 105 6 ) ( 0 0 ) ( 7 7 ) ( 10 1 ) ( 9000 9 ) ( 1234 10 )
  let n want in n digit-sum want assert= end
end
```

<details>
<summary>Hints</summary>

1. The digits of 10 add up to 1, but `digit-sum(n: 10)` gives 0. It made no call of its own, so it
   ended in its first line.
2. That line asks whether the last digit is 0. When is nothing left to add?

</details>

<details>
<summary>Solution</summary>

```l2 solution
import stdlib.sl

[* | n:int] -> [* | sum:int]
word digit-sum
  let n in
    n 0 == if 0 ret end
    n 10 % n 10 / digit-sum +
  end
end
```

Worth keeping: in a word that calls itself, look for the innermost call whose answer is wrong.
The mistake is there, not in the calls around it.

</details>

## Print something

Often a line of output is the quickest way. `debug.sl` prints the stack and leaves it as it
is:

```l2
import stdlib.sl
import debug.sl

word main
    10 20 30
    depth fdump              # the whole stack, the top last
    2 dump                   # two cells, the top first
    + + puti cr
    0
end
```

```output
[*, 10, 20 | 30]
30
20
60
```

A checkpoint, a comment that begins with `#:`, costs even less: you write down what you think
is on the stack, and the compiler checks it ([kinds.md](kinds.md)).

When you want to look at a program that runs for a long time, use `log.sl`. Its messages have
levels that you can turn off.

### Try it: look at the stack

<!-- exercise: looking -->

What is on the stack after `-rot`? Do not think, look: let the program print the top three
cells there, and go on with them.

```l2 start
import stdlib.sl
import debug.sl

word main
  2 10 3
  -rot
  swap - *
  puti cr
  0
end
```

It shall print:

```output
[*, 3, 2 | 10]
24
```

<details>
<summary>Hints</summary>

1. `N fdump` prints the top N cells, the top one last, in the form of an effect.
2. `-rot 3 fdump`: the next line then goes on with the same three cells.

</details>

<details>
<summary>Solution</summary>

```l2 solution
import stdlib.sl
import debug.sl

word main
  2 10 3
  -rot 3 fdump
  swap - *
  puti cr
  0
end
```

Worth keeping: when a line of stack words is hard to follow, print the stack after each step, or
give the cells names with `let`.

</details>

## Make it small: `l2 reduce`

Your program has 2,000 lines, and somewhere in it something goes wrong. In a program of ten
lines you would see it. `l2 reduce` takes out what it can while the program still fails in the
same way:

<!-- file: average.sl -->

```l2
import stdlib.sl
import lang/gvars.sl

global g_sum

[* | price:int] -> [*]
word add g_sum+! end

[* | n:int] -> [* | average:int]
word average g_sum@ swap / end

word main
    "the shop" puts
    12 add 30 add
    "sum " write_buf g_sum@ puti cr
    0 average puti cr
    0
end
```

```bash
l2 reduce average.sl --crash < /dev/null
```

<!-- varies: l2 reduce: 55 -->

```text
l2 reduce: the program ends by SIGFPE in average
import lang/gvars.sl
global a
[* | price:int] -> [*]
word b drop end
[* | n:int] -> [* | average:int]
word average a@ / end
word main
    0 average
end
l2 reduce: 55 tokens down to 38 in 305 runs, 3 seconds
```

`--crash` says what it has to go on doing. `--error CODE` is for a message of the compiler,
`--hangs SECONDS` for a program that does not end, and after `--` comes any command of yours
that succeeds while the mistake is there. Your file stays as it is.
[The tools](../tools.md#a-small-program-that-still-fails) has all of it.

## For editors and scripts

`l2 lsp` is a language server: an editor shows the errors while you type (`l2 editor NAME`
sets it up for vim, nvim, emacs, vscode or helix). `--diagnostics-format json` gives each
error as a line of JSON, with its place and, where there is one, the correction. `sarif` is a
format that code review tools read.

### Try it: the input that breaks it

<!-- exercise: breaks-it -->

`middle` shall leave the one of three numbers that lies between the other two, and it has a
mistake. Do not mend it. Find three numbers that show it: `breaks-it` shall leave three for
which `middle` is wrong.

```l2 start
import stdlib.sl

[*, a:int, b:int | c:int] -> [* | m:int]
word middle
  let a b c in a b max c min end
end

[*] -> [*, a:int, b:int | c:int]
word breaks-it
  1 3 2
end
```

```l2 tests
import test.sl

test "middle is wrong for them"
  breaks-it middle
  breaks-it let a b c in a b min a b max c min max end
  assert!=
end
```

<details>
<summary>Hints</summary>

1. Read `middle` aloud: the larger of a and b, but not more than c. When is that c, although c
   is not in the middle?
2. Try a c that is the smallest of the three.

</details>

<details>
<summary>Solution</summary>

```l2 solution
import stdlib.sl

[*, a:int, b:int | c:int] -> [* | m:int]
word middle
  let a b c in a b max c min end
end

[*] -> [*, a:int, b:int | c:int]
word breaks-it
  5 3 1
end
```

Worth keeping: first an input that shows the mistake, then the mending. The input becomes the test.

</details>

## Exercises

1. This word should give the largest cell of a list. It gives 0 for `[ -5 -3 ]`. Why?

   ```l2
   # docs:skip-check (a part of a program)
   word largest
       0 let list best in
           list @ for i in list i 1 + 8 * + @ best max best! end
           best
       end
   end
   ```

2. Which option would find the mistake in this word, and what is it?

   ```l2
   # docs:skip-check (a part of a program)
   [* | list:any] -> [* | n:int]
   word first-even
       dup @ >r
       while r@ 0 > do
           8 + dup @ 2 % 0 == if @ ret end
           r> 1 - >r
       end
       rdrop drop 0
   end
   ```

### Solutions

1. `best` begins with 0, and 0 is larger than both. Begin with the first cell,
   `list 8 + @`. No tool finds this one. A test with negative numbers does.
2. `--check-rstack`. The `ret` leaves the counter that `>r` put on the return stack. Write
   `if @ rdrop ret end`.

## Next steps

- [Testing](testing.md): write the test for the bug you have just found.
- [Memory](memory.md): leaks and blocks.
- [Performance](performance.md): the program is right, but slow.
