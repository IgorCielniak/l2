# Getting started with L2

This tutorial is for a programmer who has not written L2 before. You build the
compiler, learn the stack, write words of your own, and end with a program that reads
its input and prints a table.

Every example is a whole program. Save it to a file, run it with `l2 run FILE`, and it
prints what is shown below it. The parts called "Try it" are exercises: write your program
in an editor of your own, or type `l2 learn`. That opens one exercise after the other, tells
as you type whether your program is right, and gives hints.

- [Building the compiler](#building-the-compiler)
- [Your first program](#your-first-program)
- [The stack](#the-stack)
- [Words](#words)
- [Numbers](#numbers)
- [Moving values on the stack](#moving-values-on-the-stack)
- [Names for values: `let`](#names-for-values-let)
- [Decisions and loops](#decisions-and-loops)
- [Strings](#strings)
- [Memory, constants and globals](#memory-constants-and-globals)
- [Files of your own, and the standard library](#files-of-your-own-and-the-standard-library)
- [Arguments, input and the exit status](#arguments-input-and-the-exit-status)
- [Reading the compiler's messages](#reading-the-compilers-messages)
- [A complete program](#a-complete-program)
- [Where to go next](#where-to-go-next)

## Building the compiler

You need Linux on x86-64. Nothing else: the compiler is written in L2, and the
repository has a built one to start from. In the repository's root:

<!-- not run: it builds and installs the compiler -->
```bash
./build.sh
./build.sh install PREFIX=$HOME/.local
```

The second line puts two commands in `~/.local/bin`; that directory must be on your
`PATH`. `l2s` is the compiler. `l2` is the command you will use most: it runs, checks,
tests and formats programs, and calls `l2s` for you.

## Your first program

Save this as `hello.sl`:

<!-- file: hello.sl -->
```l2
import stdlib.sl

word main
    "Hello, L2!" puts
    0
end
```

```bash
l2 run hello.sl
```

```text
Hello, L2!
```

`l2 run` builds the program in a cache directory and runs it. To keep the program,
build it:

```bash
l2s hello.sl -o hello
./hello
```

```text
[info] built hello
Hello, L2!
```

What the program says:

- `import stdlib.sl` brings in the basic words. Almost every program starts with it.
- `word main ... end` defines a *word*, L2's name for a function. The program starts
  at `main`.
- `"Hello, L2!"` is a string, and `puts` prints it and a newline.
- `0` is the program's exit status: what `main` leaves.

### Try it: two lines

<!-- exercise: hello -->

Now it is your turn. Change the program so that it greets Ada, and says one thing more,
on a line of its own.

```l2 start
import stdlib.sl

word main
    "Hello, L2!" puts
    0
end
```

It shall print:

```output
Hello, Ada!
Nice to meet you.
```

<details>
<summary>Hints</summary>

1. The text between the quotes is what is printed. `puts` ends the line by itself.
2. A second line needs a second string and a second `puts`. Put them between the first
   `puts` and the `0`.

</details>

<details>
<summary>Solution</summary>

```l2 solution
import stdlib.sl

word main
    "Hello, Ada!" puts
    "Nice to meet you." puts
    0
end
```

Worth keeping: `puts` prints a text and ends the line.

</details>

## The stack

Every value goes on the *data stack*. Every word takes what it needs from the top of
the stack and leaves its results there. `2 3 +` pushes 2, pushes 3, and `+` takes both
and pushes 5. There are no parentheses and no precedence: things happen in the order
you write them.

A value on the stack is a *cell*, 64 bits. A number, a character, an address and a
true or false are one cell each.

`N fdump` shows the top N cells and leaves them where they are. Use it whenever you are
not sure:

```l2
import stdlib.sl
import debug.sl

word main
    2 3   2 fdump
    +     1 fdump
    10 *  1 fdump
    puti cr
    0
end
```

```output
[*, 2 | 3]
[* | 5]
[* | 50]
50
```

`puti` prints a number and `cr` ends the line.

This way of writing the stack is used everywhere in L2. `*` is the rest of the stack,
the deepest cell comes first, and the top cell comes after the `|`. What a word does is
written as two of them, before and after: `+` is `[*, a:int | b:int] -> [* | sum:int]`. It takes
two cells and leaves one. That is its *stack effect*. The names before the `:` are for the
reader; what stands after it is the cell's *type*, `int` for a whole number.

### Try it: one more step

<!-- exercise: steps -->

This program prints 2 + 3. Let it go on from there and print (2 + 3) * 4.

```l2 start
import stdlib.sl

word main
    2 3 +
    puti cr
    0
end
```

It shall print:

```output
20
```

<details>
<summary>Hints</summary>

1. After `2 3 +` the 5 is on the stack. It waits there for whatever comes next.
2. Push the 4, then multiply. The stack, step by step:

   ```
   2 3    [*, 2 | 3]
   +      [* | 5]
   4      [*, 5 | 4]
   *      [* | 20]
   ```

</details>

<details>
<summary>Solution</summary>

```l2 solution
import stdlib.sl

word main
    2 3 +
    4 *
    puti cr
    0
end
```

Worth keeping: What a word leaves on the stack is what the next one works with.

</details>

### Try it: a value that waits

<!-- exercise: wait -->

Print 10 - (2 + 3). The first number has to wait until the sum is there. `-` takes the
top cell away from the one below it: `7 2 -` is 5.

```l2 start
import stdlib.sl

word main
    10
    puti cr
    0
end
```

It shall print:

```output
5
```

<details>
<summary>Hints</summary>

1. Leave the 10 where it is and make the sum on top of it.
2. What the stack has to look like:

   ```
   10     [* | 10]
   2 3    [*, 10, 2 | 3]
   +      [*, 10 | 5]
   -      [* | 5]
   ```

</details>

<details>
<summary>Solution</summary>

```l2 solution
import stdlib.sl

word main
    10 2 3 + -
    puti cr
    0
end
```

Worth keeping: A value waits on the stack until it is needed: `10 2 3 + -` is 10 - (2 +
3).

</details>

## Words

The body of a word runs from left to right. There is no list of parameters, as the
inputs are on the stack already:

```l2
import stdlib.sl

[* | int] -> [* | r:int]
word square dup * end

[* | int] -> [* | r:int]
word cube dup square * end

word main
    7 square puti cr
    3 cube puti cr
    0
end
```

```output
49
27
```

`dup` copies the top cell. The line above a word is its effect, and the compiler checks it:
it is an error when the word leaves something else, or when a call gives it a text where an
`int` belongs. A name may be left out, as in `[* | int]`, the type may not. Write the effect
of every word; the compiler warns where one is missing. Only `main` needs none, as it is
always the same.

A `#` starts a comment, which goes to the end of the line.

A name can have nearly any characters: `even?`, `>celsius` and `str-len` are names. It
ends at a space, so `2dup*` is one word, not two. A word may use words defined further
down in the file.

### Try it: a word of your own

<!-- exercise: double -->

`double` shall leave twice the number it gets. Write its body.

From here on the exercises have *tests*. A test runs your word and says what it should
leave: `4 double 8 assert=` means "4 double leaves 8". There is no `main` to write.

```l2 start
import stdlib.sl

[* | int] -> [* | r:int]
word double
    # your code goes here
end
```

```l2 tests
import test.sl

test "twice 4 is 8"
    4 double 8 assert=
end

test "twice 0 is 0"
    0 double 0 assert=
end

test "twice -3 is -6"
    -3 double -6 assert=
end
```

<details>
<summary>Hints</summary>

1. The number is on the stack already when the word begins. What has to come after it?
2. `x double` shall do what `x 2 *` does. The `x` is there, so the rest is the body.

</details>

<details>
<summary>Solution</summary>

```l2 solution
import stdlib.sl

[* | int] -> [* | r:int]
word double
    2 *
end
```

Worth keeping: A word finds its values on the stack and leaves its result there. The body
is only what comes after them.

</details>

## Numbers

Whole numbers are 64 bits with a sign. You can write them as `42`, `-7`, `0xff`,
`0b101` or `1_000_000`. `'A'` is a character, that is, its number, 65.

```l2
import stdlib.sl

word main
    7 2 - puti cr           # 7 - 2
    7 2 / puti cr           # division cuts toward zero
    -7 2 % puti cr          # the remainder has the sign of the first number
    3 5 < puti cr           # comparisons leave 1 or 0
    3 5 == puti cr
    3 5 < 5 9 < and puti cr # both are true
    6 3 band puti cr        # and, or, not are for true and false; band, bor, bxor for bits
    1 4 shl puti cr         # shifts: shl, shr, sar
    0
end
```

```output
5
3
-1
1
0
1
2
16
```

Read the operator as if it stood between the two values: `7 2 -` is 7 - 2, and
`a b <` asks whether a is less than b.

Dividing by zero ends the program. A sum that is too large wraps around in silence;
build with `--check-overflow` to be told.

Numbers with a fraction are in `float.sl`. Their words begin with `f`, as they need other
instructions:

```l2
import stdlib.sl
import float.sl
import fmt.sl

word main
    1.5 2.25 f+ 2.0 f* "%.2f\n" printf
    0
end
```

```output
7.50
```

### Try it: even or odd

<!-- exercise: even -->

`even?` shall leave 1 for an even number and 0 for an odd one. (A question mark is a
letter like any other. By custom it ends the names of words that answer yes or no.)

```l2 start
import stdlib.sl

[* | n:int] -> [* | yes:bool]
word even?
    # your code goes here
end
```

```l2 tests
import test.sl

test "4 is even"
    4 even? 1 assert=
end

test "7 is not"
    7 even? 0 assert=
end

test "0 is even"
    0 even? 1 assert=
end
```

<details>
<summary>Hints</summary>

1. What is left when you divide an even number by 2? `%` gives the remainder.
2. `n 2 %` is 0 for an even number. `==` compares two cells and leaves 1 or 0.

</details>

<details>
<summary>Solution</summary>

```l2 solution
import stdlib.sl

[* | n:int] -> [* | yes:bool]
word even?
    2 % 0 ==
end
```

Worth keeping: `n 2 % 0 ==` asks whether n can be divided by 2.

</details>

## Moving values on the stack

When the values are in the wrong order, or you need one twice, a *stack word* helps.
You will use these all the time:

| Word | Effect | |
|---|---|---|
| `dup` | `[* \| a] -> [*, a \| a]` | copy the top |
| `drop` | `[* \| a] -> [*]` | throw the top away |
| `swap` | `[*, a \| b] -> [*, b \| a]` | exchange the top two |
| `over` | `[*, a \| b] -> [*, a, b \| a]` | copy the second |
| `nip` | `[*, a \| b] -> [* \| b]` | throw the second away |
| `rot` | `[*, a, b \| c] -> [*, b, c \| a]` | bring up the third |
| `-rot` | `[*, a, b \| c] -> [*, c, a \| b]` | send the top down to third |
| `2dup`, `2drop`, `2swap` | | the same for two cells, a string for example |

A letter alone, `a`, is a cell of any type: what comes out as `a` is what went in as `a`.

```l2
import stdlib.sl

[*, w:int | h:int] -> [*, area:int | perimeter:int]
word area-and-perimeter
    2dup *          # w h area
    -rot            # area w h
    + 2 *           # area perimeter
end

word main
    3 4 area-and-perimeter
    "perimeter " write_buf puti cr
    "area " write_buf puti cr
    0
end
```

```output
perimeter 14
area 12
```

`write_buf` prints a string without a newline. The comments say what is on the stack
after each line. That is a good habit, but when a word needs many of them, use names.

### Try it: the other way round

<!-- exercise: from -->

`a b from` shall leave b - a: `3 10 from` is 7, "3 from 10". `-` alone would give 3 - 10.

```l2 start
import stdlib.sl

[*, a:int | b:int] -> [* | r:int]
word from
    -
end
```

```l2 tests
import test.sl

test "3 from 10 is 7"
    3 10 from 7 assert=
end

test "10 from 3 is -7"
    10 3 from -7 assert=
end
```

<details>
<summary>Hints</summary>

1. The two values are in the wrong order for `-`. One word of the table puts that right.
2. The stack, for `3 10 from`:

   ```
   3 10   [*, 3 | 10]
   swap   [*, 10 | 3]
   -      [* | 7]
   ```

</details>

<details>
<summary>Solution</summary>

```l2 solution
import stdlib.sl

[*, a:int | b:int] -> [* | r:int]
word from
    swap -
end
```

Worth keeping: `swap -` turns the order of a subtraction round.

</details>

## Names for values: `let`

`let NAMES in ... end` takes cells off the stack and gives them names, the last name
to the top cell. In the block a name pushes its value. `NAME!` gives it a new one, `NAME+!` adds
to it and `NAME-!` subtracts from it:

```l2
import stdlib.sl

# x, but no less than lo and no more than hi.
[*, x:int, lo:int | hi:int] -> [* | r:int]
word between
    let x lo hi in
        x lo max hi min
    end
end

[* | n:int] -> [* | sum:int]
word sum-to
    0 let n total in
        while n 0 > do
            n total+!
            -1 n+!
        end
        total
    end
end

word main
    42 0 10 between puti cr
    100 sum-to puti cr
    0
end
```

```output
10
5050
```

The names of locals have letters, digits and `_` only. When you need three or more
values, start with `let`; the program is as fast as with stack words.

### Try it: three values with names

<!-- exercise: seconds -->

`h m s seconds` shall leave how many seconds h hours, m minutes and s seconds are. With
three values, names are easier than stack words. The `let` is there already.

```l2 start
import stdlib.sl

[*, h:int, m:int | s:int] -> [* | r:int]
word seconds
    let h m s in
        s
    end
end
```

```l2 tests
import test.sl

test "40 seconds"
    0 0 40 seconds 40 assert=
end

test "2 minutes"
    0 2 0 seconds 120 assert=
end

test "1 hour, 1 minute and 1 second"
    1 1 1 seconds 3661 assert=
end
```

<details>
<summary>Hints</summary>

1. An hour has 3600 seconds and a minute has 60. Make the three parts one after the other
   and add them.
2. `h 3600 *` leaves the hours' seconds. Then `m 60 * +` adds the minutes'.

</details>

<details>
<summary>Solution</summary>

```l2 solution
import stdlib.sl

[*, h:int, m:int | s:int] -> [* | r:int]
word seconds
    let h m s in
        h 3600 *
        m 60 * +
        s +
    end
end
```

Worth keeping: From three values on, give them names with `let`.

</details>

## Decisions and loops

`if` takes a cell and runs its block when the cell is not 0:

```l2
import stdlib.sl

[* | n:int] -> [* | s:int]
word sign
    let n in
        n 0 < if -1
        elif n 0 > if 1
        else 0
        end
    end
end

word main
    -12 sign puti cr
    5 sign puti cr
    0
end
```

```output
-1
1
```

`N for i in ... end` counts from 0 to N - 1, and `while CONDITION do ... end` repeats
as long as the condition holds:

```l2
import stdlib.sl

word main
    5 for i in i i * puti " " write_buf end cr
    1 while dup 100 < do dup puti " " write_buf 3 * end drop cr
    0
end
```

```output
0 1 4 9 16 
1 3 9 27 81 
```

`foreach` goes through a list: the body gets each element. `[ 3 1 4 ]` makes a list, and
`arr_free` gives its memory back:

```l2
import stdlib.sl
import arr.sl

word main
    [ 3 1 4 1 5 ] dup foreach puti " " write_buf end cr
    arr_free
    0
end
```

```output
3 1 4 1 5 
```

All paths through an `if` must leave the same number of cells, and a loop's body must
leave the stack as deep as it found it. The compiler checks both. The
[next tutorial](control_flow.md) has the rest: `match`, `break`, leaving a word early,
and cleaning up.

## Strings

A string is *two* cells: the address of its first byte, and its length on top.

```l2
import stdlib.sl
import str.sl

word main
    "hello, world"
    dup puti cr                     # the length
    2dup puts                       # copy both cells, print
    7 - swap 7 + swap puts          # without its first 7 bytes
    "abc" "abc" streq puti cr       # are they equal?
    "a,b" ',' index_of_byte puti cr
    "1234" parse_int if 1 + puti cr else drop "not a number" puts end
    0
end
```

```output
12
hello, world
world
1
1
1235
```

To push a string once more use `2dup`, to throw one away `2drop`. Cutting a string makes no
copy of its bytes: the result is another address and length into the same ones.
`index_of_byte` tells where a character is, and `parse_int` leaves the number and 1, or 0 on
top when the text is none.

`let s:str in ... end` takes both cells under one name: `s` pushes the string, `s.len`
its length and `s.ptr` its address. In an effect `str` stands for the two cells too:
`puts` is `[* | s:str] -> [*]`.

Printing many values is easier with `fmt.sl`. The values come first, in the order in which the
text uses them: `%d` is a number, `%s` a string, `%8s` is 8 wide and `\n` ends the line.

```l2
import stdlib.sl
import fmt.sl

word main
    "apples" 3 1200 "%-8s %3d %6d\n" printf
    0
end
```

```output
apples     3   1200
```

[Strings and text](strings.md) is about all this.

## Memory, constants and globals

`@` reads the cell at an address, `!` writes one. `alloc` gives memory, filled with
zeros, and `free` gives it back:

```l2
import stdlib.sl
import lang/gvars.sl

const SLOTS 4
global calls

[*] -> [*]
word bump 1 calls+! end

word main
    SLOTS cells alloc let a in
        defer a SLOTS cells free end
        a 42 !                      # cell 0
        a 1 cells + 7 !             # cell 1
        a @ a 1 cells + @ + puti cr
    end
    bump bump
    calls@ puti cr
    0
end
```

```output
49
2
```

`cells` turns a count of cells into bytes, 8 each. `defer ... end` keeps its code for later: it
runs when the block around it is left, here the `let`. Write it right after what it gives back,
and you cannot forget it.

`const` gives a number a name, of letters, digits and `_` as a local's. `global` makes a
variable for the whole program: `calls@` reads it, `calls!` writes it and `calls+!` adds to it.
Its name alone pushes its address, so `calls @` reads it too.

`!` takes the address first and the value on top. The other way round is the most
common mistake in L2, and the compiler finds most of them. Nothing stops a
program from writing past the end of its memory, though. [Memory](memory.md) shows
which allocator to use and the tools that find such mistakes.

## Files of your own, and the standard library

`import` reads another file, once. It looks beside the file with the `import` first,
then in the standard library:

<!-- file: geometry.sl -->
```l2
import stdlib.sl

[*, w:int | h:int] -> [* | a:int]
word area * end
```

<!-- file: rooms.sl -->
```l2
# docs:skip-check (needs geometry.sl)
import stdlib.sl
import geometry.sl as geo

word main
    3 4 geo.area puti cr
    0
end
```

```bash
l2 run rooms.sl
```

```text
12
```

`as geo` puts `geo.` before the names of the file. Without it they are used as they
are.

`stdlib.sl` has the basic words; the other modules you import by name: `str.sl`,
`fmt.sl`, `fs.sl` for files, `hashmap.sl`, `json.sl` and
[many more](../reference/stdlib.md). To find a word, run `l2 docs`, an explorer you can
search. On the command line:

```bash
l2 docs str_cat
```

<!-- varies: str_cat | docs entries -->
```text
str_cat                  [*, addr:ptr, len:int, addr2:ptr | len2:int] -> [*, own addr:ptr | len:int]  [/usr/local/share/l2/stdlib/str.sl:285]
```

When you know what a word should do, but not its name, write an example of it. `l2 find` runs
the words and shows those that do it:

```bash
l2 find '"hello" -> "HELLO"'
```

```text
to_upper!  [*, addr:ptr | len:int] -> [*, addr:ptr | len:int]  import str.sl
    Turns the ASCII letters of the string to upper case, in place.
to_upper  [*, addr:ptr | len:int] -> [*, own addr:ptr | len:int]  import str.sl
    A copy of the string with its ASCII letters in upper case.
```

Before the arrow is what the word is given, after it what it leaves; `own` means that the
result is yours to free (a string with `str_free`). In the REPL it is `:find`;
[Finding a word by an example](../reference/find.md) has more.

For a program with more than one file, `l2 new NAME` makes a directory with a
`project.sl`, a source file and a test. In it `l2 run` and `l2 test` need no file name.

## Arguments, input and the exit status

`argc` is the number of arguments, with the program's name, and `N arg` is argument N
as a string:

<!-- file: greet.sl -->
```l2
import stdlib.sl

word main
    argc 2 < if "usage: greet NAME..." eputs 2 exit end
    1 while dup argc < do
        "hello, " write_buf dup arg puts
        1 +
    end drop
    0
end
```

```bash
l2 run greet.sl Ada Grace
l2 run greet.sl || echo "status $?"
```

```text
hello, Ada
hello, Grace
usage: greet NAME...
status 2
```

`eputs` prints to standard error, and `exit` ends the program with a status.

`bufio.sl` reads the input line by line, and `foreach` goes through the lines:

<!-- file: number.sl -->
```l2
import stdlib.sl
import bufio.sl

word main
    0 4096 br_new 1 let input number in
        defer input br_free end
        input foreach
            number puti ": " write_buf puts
            1 number+!
        end
    end
    0
end
```

```bash
printf 'one\ntwo\n' | l2 run number.sl
```

```text
1: one
2: two
```

The 0 of `0 4096 br_new` is the standard input, and 4096 the size of the buffer.

A word that can fail leaves an *error* on top of its results: 0 when all went well, another
number when not. `file_read` of `fs.sl` leaves a file's text and an error. Look at it first:

<!-- file: show.sl -->
```l2
import stdlib.sl
import fs.sl
import str.sl

word main
    "notes.txt" file_read let text:str err in
        err if "cannot read notes.txt" eputs 1 ret end
        defer text str_free end
        text write_buf
    end
    0
end
```

```bash
l2 run show.sl
echo "buy milk" > notes.txt
l2 run show.sl
```

```text
cannot read notes.txt
buy milk
```

`ret` leaves the word at once, here with the exit status 1. [Errors](errors.md) has the rest.

## Reading the compiler's messages

<!-- file: typo.sl -->
```l2
# docs:skip-check (a deliberate error)
import stdlib.sl

word main
    10 sqaure puti cr
    0
end
```

```bash
l2 run typo.sl
```

```text
error[emission-unknown-word]: unknown word 'sqaure'
  --> /home/you/typo.sl:5:8
    |
  5 |     10 sqaure puti cr
    |        ^^^^^^
    |
    = help: check spelling and ensure the word is defined/imported before use
    = help: if this word is compile-time only, avoid calling it from runtime code

1 error(s) emitted
```

The help is about the name where it can be: "did you mean 'square'?" for a word that is a
letter off, "add `import FILE`" for one of the standard library, "write `==`" for the `=` of
another language. `g.` in lev makes that change.

A word of a module you did not import gives the same error. `l2 explain CODE`, with the
code in the brackets, says more about any error.

When an `end` is missing, the error is at the end of the *file*, as each `end` closes
the innermost block that is open. The help names the first `end` that does not stand under what
it closes, and that is where to look:

<!-- file: unclosed.sl -->
```l2
# docs:skip-check (a deliberate error)
import stdlib.sl

word main
    1 2 < if
        "yes" puts
    0
end
```

```bash
l2 run unclosed.sl
```

```text
error[parser-definition-unclosed]: unclosed definition at EOF
  --> /home/you/unclosed.sl:8:1
    |
  8 | end
    | ^^^
    | = note: a definition was opened but not closed before end-of-file
    |
    = help: the `end` at 8:1 closes the `if` at 5:11, and stands further left than it: is that one's own `end` missing?

1 error(s) emitted
```

The compiler also tells of code that would do something else than you think. Here a branch
leaves too much, a call has too few values, and an address and a number are swapped. `l2 check`
compiles without writing a program:

<!-- file: warnings.sl -->
```l2
# docs:skip-check (deliberate errors)
import stdlib.sl
import lang/gvars.sl

global total

[*, a:int | b:int] -> [* | avg:int]
word average
    + 2 /
    dup 0 < if drop 0 0 end
end

word main
    3 5 average puti cr
    average drop
    7 total !
    0
end
```

```bash
l2 check warnings.sl
```

```text
error[effect-wrong]: 'average' leaves the stack +0 on one path and -1 on another where they meet (line 10)
  --> /home/you/warnings.sl:7:1
    |
  7 | [*, a:int | b:int] -> [* | avg:int]
    | ^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^
error[warning-kinds]: address and value look swapped: '!' takes [addr value], but gets an int and a ptr: write `total 7 !` or `7 total!`
  --> /home/you/warnings.sl:16:13
     |
  16 |     7 total !
     |             ^
error[warning-stack-check]: in 'main': 'average' needs 2 values, but only 0 on the stack
  --> /home/you/warnings.sl:15:5
     |
  15 |     average drop
     |     ^^^^^^^

3 error(s) emitted
```

What says `error` stops the build. A warning does not: the program is built, but read them,
most are mistakes too.

By default nothing is checked while the program *runs*. When it crashes, run it with
`l2 run --crash-handler FILE`: it then says in which word. [Finding bugs](debugging.md) is
about that.

### Try it: two mistakes

<!-- exercise: mend -->

This program does not compile. It has two mistakes, both of the kinds shown above. Let
the compiler tell you where they are, and mend one after the other.

```l2 start
import stdlib.sl

word main
    1 2 < if
        "one is less than two" put
    0
end
```

It shall print:

```output
one is less than two
```

<details>
<summary>Hints</summary>

1. One block is open at the end of the file. Count the words that open a block (`word`,
   `if`) and the `end`s.
2. The `if` needs an `end` after its line. Then the compiler finds the second mistake: a
   word whose name lacks a letter. You know it from your first program.

</details>

<details>
<summary>Solution</summary>

```l2 solution
import stdlib.sl

word main
    1 2 < if
        "one is less than two" puts
    end
    0
end
```

Worth keeping: Mend the first error first, then compile again: others are often only its
echo.

</details>

## A complete program

`temps.sl` reads temperatures in Celsius, a line each, and prints a table:

<!-- file: temps.sl -->
```l2
import stdlib.sl
import str.sl
import fmt.sl
import bufio.sl

[* | c:int] -> [* | f:int]
word >fahrenheit 9 * 5 / 32 + end

# A line of the table; a line that is no number is reported.
[* | line:str] -> [*]
word row
    let line:str in
        line trim parse_int
        let c ok in
            ok if
                c c >fahrenheit "%5d %5d\n" printf
            else
                line "not a number: %s\n" eprintf
            end
        end
    end
end

word main
    "    C     F" puts
    0 4096 br_new let input in
        defer input br_free end
        input foreach row end
    end
    0
end
```

```bash
printf -- '-40\n0\nwarm\n 37\n' | l2 run temps.sl
```

```text
    C     F
  -40   -40
    0    32
not a number: warm
   37    98
```

`trim` cuts the blanks off both ends, and `eprintf` is `printf` to standard error. `>fahrenheit`
knows nothing of input, and `row` nothing of where lines come from: small words that do one
thing are easy to try and to test.

## Where to go next

Read [Control flow and locals](control_flow.md) and [Strings and text](strings.md)
next; each builds a larger program than this one. [The recommended ways](../recommended.md)
says on one page what to take for each job. The [map of the documentation](../README.md) has
the rest.
