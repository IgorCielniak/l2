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
import stdlib.sl

#square [*, x | y] -> [* | x*x]
word square dup * end

#to-byte [* | x] -> [* | y]
# x, kept between 0 and 255.
word to-byte
    dup 255 > if drop 255 end
    dup 0 < if 0 end
end

#greet [* | name:str] -> [*]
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
warning: stack effect: word 'square' has the comment [2 in] -> [1 out] (net -1) but its net effect is +0
warning: stack effect: word 'to-byte' leaves the stack +1 on one path and +0 on another where they meet (line 10)
[stack-check] warning: in 'main': 'greet' needs 2 values, but only 0 on the stack
[info] built stack
```

- `main` calls `greet` without a name. `greet` would print whatever lies below the stack.
- `to-byte` forgets a `drop`: for a negative number it leaves two cells. The line is the one
  where the two ways through the word meet.
- The comment of `square` is wrong. It names two inputs, the word takes one. Correct it: the
  compiler checks the callers against the comment.

The program is built all the same, and even seems to work. Do not run it. A warning about
the stack is almost always a bug. With `--Werror` a warning stops the build.

When you do not see where a word goes wrong, print its stack after each step:

```bash
l2 stack stack.sl to-byte
```

```text
to-byte [* | x] -> [* | y]
      9:5  dup   [x x]
      9:9  255   [x x 255]
     9:13  >     [x flag:flag]
     9:15  if    [x]
     9:18  drop  []
     9:23  255   [255]
     10:5  dup   [x x]
     10:9  0     [x x 0]
    10:11  <     [x flag:flag]
    10:13  if    [x]
    10:16  0     [x 0]
```

At the end two cells are left where there should be one. An `else` starts from the stack
its `if` had, and where two paths meet a cell that differs is written `a|b`; `?` stands
where the stack is not known.

`l2 check FILE` looks for mistakes without building, and is stricter: a value of the wrong
[kind](kinds.md) and a forgotten error code are errors there. `l2 lint FILE` adds more
warnings, such as words nobody uses. `l2 explain CODE` explains a message, with the code
that stands in its brackets.

## Build with `--debug`

What the compiler cannot see, the program can check while it runs. Here a list is missing:

<!-- file: crash.sl -->

```l2
import stdlib.sl

#sum-list [* | list] -> [* | sum]
# The sum of a [ ... ] list's cells (its count is in the first cell).
word sum-list
    0 let list sum in
        list @ for i in
            sum list i 1 + 8 * + @ + sum!
        end
        sum
    end
end

#report [*, name:str | list] -> [*]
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

A normal build says only `Segmentation fault`. With `--debug` you get the word, and the
words that called it:

```bash
l2s crash.sl --debug -o crash
./crash || echo "exit $?"
```

<!-- varies: Segmentation fault -->

```text
[info] built crash
small: 6
none: error: segmentation fault in word sum-list
  called from report
  called from main
  called from _start
data stack: 1 cells
Segmentation fault
exit 139
```

Read it from the top: `sum-list` read a bad address, and `report` gave it to it, called from
`main`. `arithmetic error` instead of `segmentation fault` is a division by zero.

A `--debug` build also stops when a word takes more cells than there are, and when a stack
runs over:

<!-- file: short.sl -->

```l2
import stdlib.sl

#add3 [*, a, b | c] -> [* | sum]
word add3 + + end

#total [* | n] -> [* | sum]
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
l2s short.sl --debug -o short 2> /dev/null
./short || echo "exit $?"
```

```text
[info] built short
error: data stack underflow in word: add3
exit 134
```

<!-- file: deep.sl -->

```l2
import stdlib.sl

#count-down [* | n] -> [*]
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
error: segmentation fault (data stack overflow) in word count-down
  called from main
  called from _start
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
| `--crash-handler` | the word where a crash happened, and its callers |
| `--check-dstack` | a word called with too few cells |
| `--check-rstack` | a word that leaves something on the return stack, or takes it (`>r`, `r>`) |
| `--check-overflow` | `+`, `-` and `*` whose result does not fit into 64 bits |
| `--check-memory` | writing past a block, or using it after its end ([memory.md](memory.md#overruns-and-use-after-free)) |

All but `--check-rstack`, `--check-overflow` and `--check-memory` are part of `--debug`. In an
optimized build a small word may be part of its caller. Then the report names the caller.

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

<!-- varies: (l2db) <3> -->

```text
(l2db) Breakpoint 1 at 0x40045a: report, crash.sl:16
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

`gdb` works too: `l2 debug crash.sl` starts it. Words are functions there, with their lines.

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

## For editors and scripts

`l2 lsp` is a language server: an editor shows the errors while you type (`l2 editor NAME`
sets it up for vim, nvim, emacs, vscode or helix). `--diagnostics-format json` gives each
error as a line of JSON, with its place and, where there is one, the correction. `sarif` is a
format that code review tools read.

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
   #first-even [* | list] -> [* | n]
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
