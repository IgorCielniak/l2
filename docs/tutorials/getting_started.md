# Getting started with L2

This tutorial is for a programmer who has not written L2 before. It starts with
building the compiler and goes through the stack, words, control flow, locals,
strings, memory, modules, command-line arguments and compile errors. It ends with
three small complete programs. Every example is a whole program: save it to a file,
build it and run it, and it prints what is shown below it.

The [language reference](../reference/README.md) states the rules in full; this tutorial
explains them by example.

## Building the compiler

You need Linux on x86-64 (the compiler assembles and links programs itself). From
the root of the repository:

```bash
./build.sh
```

This builds `selfhost/l2s`, the compiler, from the seed the repository keeps
(`selfhost/seed/l2s`), then the runtime library (`build/libl2.a`,
`build/libl2.so`) and the tools, all with it. The compiler is written in L2 and
compiles itself; no C compiler is needed. It is run as `selfhost/l2s FILE -o
PROGRAM` (`./build.sh` copies it to `bin/l2s`, and `./build.sh install` installs it as
`l2s`).

## Your first program

Save this as `hello.sl`:

```l2
import stdlib.sl

word main
  "Hello, L2!" puts
  0
end
```

```output
Hello, L2!
```

Build and run it:

```bash
selfhost/l2s hello.sl -o hello
./hello
```

Or let the `l2` front end do both steps (it runs `selfhost/l2s` for you):

```bash
./l2 run hello.sl                    # build into a cache directory and run
./l2 build hello.sl -o hello         # build only
./l2 build --release hello.sl -o hello   # with -O3, for a release build
```

What the program says:

- `import stdlib.sl` brings in the core words: stack operations, arithmetic,
  memory and printing. Almost every program starts with it.
- `word main ... end` defines a word (L2's name for a function) called `main`. The
  program starts there.
- `"Hello, L2!"` pushes a string, and `puts` prints it followed by a newline.
- `0` is left on the stack when `main` ends: it becomes the exit status.

`l2 new NAME` creates a project directory with a `project.sl`, a `src/main.sl` and a
test; inside it `l2 run` and `l2 test` work without naming a file.

## The stack

L2 has no variables in expressions and no argument lists. Every value goes on the
*data stack*, and every word takes its inputs from the top of the stack and leaves
its results there. `2 3 +` pushes 2, pushes 3, then `+` takes both and pushes 5.

Each value on the stack is a *cell*: a 64-bit integer. Numbers, characters,
addresses and true/false flags are all cells; the words decide what a cell means.

`N fdump`, from `debug.sl`, prints the top N cells and leaves the stack as it was
(apart from taking N), which makes it a good way to watch the stack while you
learn:

```l2
import stdlib.sl
import debug.sl

word main
  2 3 2 fdump          # [*, 2 | 3]
  +   1 fdump          # [* | 5]
  10 * 1 fdump         # [* | 50]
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

The printed form is the *stack-effect notation* used everywhere in L2: `*` stands for
the rest of the stack, cells are listed from the deepest to the top, and the top cell
comes after the `|`. A word's effect is written as two of these: `+` is
`[*, a | b] -> [* | sum]`, "takes a and b, leaves their sum".

## Words

A word is defined with `word NAME ... end`. Its body runs in order when the word is
called; there is no parameter list, because the inputs are already on the stack:

```l2
import stdlib.sl

#square [* | x] -> [* | x*x]
word square
  dup *
end

#cube [* | x] -> [* | x*x*x]
word cube
  dup square *
end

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

The line `#square [* | x] -> [* | x*x]` above each word is a comment (`#` starts a
comment that runs to the end of the line), but the compiler reads this kind:
`#NAME [inputs] -> [outputs]` declares the word's stack effect. The compiler checks
the body against it and checks every call, so write one for each word. Name each
cell: a word that takes two numbers and leaves one is `[*, a | b] -> [* | c]`.

Word names can use almost any character: `square`, `even?`, `>celsius`,
`string-length` and `2x` are all fine names. A name ends at white space; the
characters `( ) [ ] { } ; ,` are tokens of their own and cannot be part of one, and
`#` starts a comment.

Words can be defined in any order: a word may call one that is defined later in the
file.

## Literals

```l2
import stdlib.sl

word main
  42 puti cr               # decimal
  -7 puti cr
  0xff puti cr             # hexadecimal: 255
  0b101 puti cr            # binary: 5
  1_000_000 puti cr        # _ between digits
  'A' puti cr              # a character is its code: 65
  '\n' puti cr             # escapes: \n \t \r \0 \e \\ \' \"
  "tab\there" puts         # strings take the same escapes
  0
end
```

```output
42
-7
255
5
1000000
65
10
tab	here
```

A string literal is not one cell but two; see [Strings](#strings) below.

## Arithmetic and comparison

All arithmetic is on 64-bit integers, and wraps around on overflow:

```l2
import stdlib.sl

word main
  7 2 + puti cr       # 9
  7 2 - puti cr       # 5: the deeper value minus the top one
  7 2 * puti cr       # 14
  7 2 / puti cr       # 3: division truncates toward zero
  -7 2 / puti cr      # -3
  7 2 % puti cr       # 1: the remainder
  -7 2 % puti cr      # -1: it has the sign of the dividend
  5 neg puti cr       # -5
  -5 abs puti cr      # 5
  3 9 max puti cr     # 9
  3 5 < puti cr       # 1: comparisons push 1 or 0
  3 5 == puti cr      # 0
  0
end
```

```output
9
5
14
3
-3
1
-1
-5
5
9
1
0
```

The order matters for `-`, `/`, `%` and the comparisons: `a b -` is `a - b`, and
`a b <` is "a is less than b". Read the operator as if it stood between the two
values.

There is no `/mod`; use `/` and `%`. Dividing by zero stops the program with
SIGFPE, as in C: the compiler adds no checks.

Comparisons and the logical words push 1 for true and 0 for false, and anything
that tests a flag (`if`, `while`, `and`, `or`, `not`) takes any nonzero cell as
true. `and`, `or` and `not` are *logical*. The bitwise operations have their own
names:

```l2
import stdlib.sl

word main
  3 5 < 5 10 < and puti cr     # 1: both are true
  0 not puti cr                # 1
  7 not puti cr                # 0
  6 3 and puti cr              # 1: logical
  6 3 band puti cr             # 2: bitwise (also bor, bxor, bnot)
  1 4 shl puti cr              # 16: shifts are shl, shr, sar
  0
end
```

```output
1
1
0
1
2
16
```

## Shuffling the stack

When the values are on the stack in the wrong order, or you need one twice, a
*stack word* moves them. These are the ones you will use all the time:

| Word | Effect | What it does |
|---|---|---|
| `dup` | `[* \| a] -> [*, a \| a]` | copies the top |
| `drop` | `[* \| a] -> [*]` | discards the top |
| `swap` | `[*, a \| b] -> [*, b \| a]` | exchanges the top two |
| `over` | `[*, a \| b] -> [*, a, b \| a]` | copies the second to the top |
| `rot` | `[*, a, b \| c] -> [*, b, c \| a]` | brings the third to the top |
| `-rot` | `[*, a, b \| c] -> [*, c, a \| b]` | sends the top down to third |
| `nip` | `[*, a \| b] -> [* \| b]` | discards the second |
| `tuck` | `[*, a \| b] -> [*, b, a \| b]` | copies the top below the second |
| `2dup` | `[*, a \| b] -> [*, a, b, a \| b]` | copies the top two (a string, for example) |
| `2drop` | `[*, a \| b] -> [*]` | discards the top two |
| `2swap` | `[*, a, b, c \| d] -> [*, c, d, a \| b]` | exchanges two pairs |
| `pick` | `[* \| n] -> [* \| x]` | copies the cell n below the top (`0 pick` is `dup`) |

```l2
import stdlib.sl
import debug.sl

word main
  1 2 3
  rot  3 fdump        # [*, 2, 3 | 1]
  swap 3 fdump        # [*, 2, 1 | 3]
  over 4 fdump        # [*, 2, 1, 3 | 1]
  nip  3 fdump        # [*, 2, 1 | 1]
  2drop drop
  depth puti cr       # 0: depth is the number of cells on the stack
  0
end
```

```output
[*, 2, 3 | 1]
[*, 2, 1 | 3]
[*, 2, 1, 3 | 1]
[*, 2, 1 | 1]
0
```

Here is a word that needs a shuffle. The area of a rectangle is `w h *`, and the
perimeter is `w h + 2 *`; to compute both from one pair of values, copy the pair
first with `2dup`:

```l2
import stdlib.sl

#area-and-perimeter [*, w | h] -> [*, area | perimeter]
word area-and-perimeter
  2dup *              # w h area
  -rot                # area w h
  + 2 *               # area perimeter
end

word main
  3 4 area-and-perimeter
  "perimeter: " write_buf puti cr
  "area: " write_buf puti cr
  0
end
```

```output
perimeter: 14
area: 12
```

A comment after each step saying what is on the stack, as above, is the most useful
habit to pick up early. When a word needs more than three values at once, the
shuffling gets hard to follow; use [`with` locals](#locals-with-with) instead.

## Conditionals

`if` takes a flag from the stack and runs the block after it when the flag is
nonzero. `else` gives the block for zero, and `end` closes it:

```l2
import stdlib.sl

#describe [* | n] -> [*]
word describe
  dup 2 % 0 == if
    "even" write_buf
  else
    "odd" write_buf
  end
  ": " write_buf puti cr
end

word main
  4 describe
  7 describe
  0
end
```

```output
even: 4
odd: 7
```

`if` consumes only the flag. `dup 2 % 0 ==` computes it from a copy of `n`, so `n`
is still there for `puti` after the `if`. Both branches must leave the stack at the same depth; the compiler warns when
they do not.

For several cases, write an `elif` chain: `elif` tests another condition, the code
between it and its `if`, when the tests before it failed, and one `end` closes the
whole chain:

```l2
import stdlib.sl

#sign [* | n] -> [* | s]
word sign
  dup 0 < if drop -1
  elif 0 > if 1
  else 0
  end
end

word main
  -12 sign puti cr
  0 sign puti cr
  5 sign puti cr
  0
end
```

```output
-1
0
1
```

An `if` after an `else` is a new, nested block, which needs its own `end`:
`else 0 > if 1 else 0 end end` is the same test written as nested blocks.

For many cases on one value, `match` is often clearer: see the
[reference](../reference/control.md#match-in-runtime-code).

## Loops

L2 has three loops. `N for ... end` runs its body N times:

```l2
import stdlib.sl

word main
  3 for "hip " write_buf end "hooray" puts
  5 for r@ puti " " write_buf end cr      # 5 4 3 2 1
  0
end
```

```output
hip hip hip hooray
5 4 3 2 1 
```

The counter of a `for` loop lives on the *return stack*, a second stack, and `r@`
reads it. It counts down, from N to 1. To count up, keep your own counter on the
data stack:

```l2
import stdlib.sl

word main
  0                     # the counter
  5 for
    dup puti " " write_buf
    1 +
  end
  drop cr               # 0 1 2 3 4
  0
end
```

```output
0 1 2 3 4 
```

Giving the loop a name for its index is shorter: `N for i in BODY end` pushes
nothing at the start of each round, and `i` in the body pushes the index, counting up
from 0 to N - 1. Unlike `r@` it also reads right inside a `with` block, and in a loop
nested in another (`1 loop-index` reads the index of the loop one out):

```l2
import stdlib.sl

word main
  5 for i in i puti " " write_buf end cr         # 0 1 2 3 4
  2 for i in
    3 for j in i puti j puti " " write_buf end
  end cr
  0
end
```

```output
0 1 2 3 4 
00 01 02 10 11 12 
```

`arr.sl` has two counted loops that push the index themselves: `N upto BODY end` runs
the body for 0 to N - 1 and `A B range BODY end` for A to B - 1, the index on the
stack at the start of each round (the body takes it); `upto i in` and `range i in`
give it a name as `for` does:

```l2
import stdlib.sl
import arr.sl

word main
  4 upto puti " " write_buf end cr               # 0 1 2 3
  2 5 range i in i puti " " write_buf end cr     # 2 3 4
  0
end
```

```output
0 1 2 3 
2 3 4 
```

`while COND do BODY end` runs COND, and runs BODY and repeats as long as COND left a
nonzero flag:

```l2
import stdlib.sl

#collatz-steps [* | n] -> [* | steps]
word collatz-steps
  0 swap                          # steps n
  while dup 1 != do
    dup 2 % 0 == if 2 / else 3 * 1 + end
    swap 1 + swap                 # count the step
  end
  drop
end

word main
  6 collatz-steps puti cr
  27 collatz-steps puti cr
  0
end
```

```output
8
111
```

`begin ... again` loops for ever. `break` leaves the innermost loop and `continue`
starts its next round; they work in all three loops:

```l2
import stdlib.sl

word main
  1 begin
    2 *
    dup 1000 > if break end
  again
  puti cr                         # the first power of 2 above 1000
  10 for
    r@ 3 % 0 != if continue end   # only the multiples of 3
    r@ puti " " write_buf
  end cr
  0
end
```

```output
1024
9 6 3 
```

`>r` and `r>` move a cell to the return stack and back, which is handy to park a
value for a moment. Anything a loop body puts on the return stack it must take off
again before `end`, or the loop's counter is lost.

## Locals with `with`

Shuffling more than two or three values is error-prone. `with NAMES in ... end` pops
one cell per name into *locals*, the last name getting the top of the stack. Inside
the block a local's name pushes its *address*: read it with `@` and write it with `!`.

```l2
import stdlib.sl

#clamp-add [*, x, y, lo | hi] -> [* | z]
# x + y, kept between lo and hi.
word clamp-add
  with x y lo hi in
    x @ y @ +
    dup lo @ < if drop lo @ end
    dup hi @ > if drop hi @ end
  end
end

#sum-to [* | n] -> [* | sum]
word sum-to
  0 with n total in
    while n @ 0 > do
      total total @ n @ + !       # total = total + n
      n n @ 1 - !                 # n = n - 1
    end
    total @
  end
end

word main
  3 4 0 10 clamp-add puti cr      # 7
  8 9 0 10 clamp-add puti cr      # 10
  100 sum-to puti cr
  0
end
```

```output
7
10
5050
```

Note the order in `total total @ n @ + !`: `!` takes the address first and the value
on top, `[*, addr | value] -> [*]`. So the address is pushed before the new value is
computed. Adding to a cell is common enough to have its own word, `+!`
(`[*, addr | n] -> [*]`): `total n @ +!` does the same, and `count 1 +!` counts.
Each call of a word gets its own locals, so recursion works.

Locals are valid only inside their block, and the names must be plain identifiers
(letters, digits and `_`): `in-word` is not a valid local name, `in_word` is.

### `let`: locals that push their values

Most locals are only read. `let NAMES in ... end` takes its values the same way,
but a name pushes the *value*, and `NAME!` sets it:

```l2
import stdlib.sl

#clamp-add [*, x, y, lo | hi] -> [* | z]
word clamp-add
  let x y lo hi in
    x y +
    dup lo < if drop lo end
    dup hi > if drop hi end
  end
end

#sum-to [* | n] -> [* | sum]
word sum-to
  0 let n total in
    while n 0 > do
      total n + total!
      n 1 - n!
    end
    total
  end
end

word main
  3 4 0 10 clamp-add puti cr      # 7
  100 sum-to puti cr
  0
end
```

```output
7
5050
```

`let` and `with` blocks mix and nest. A name may note its kind, `n:int`; `s:str`
holds a string (two cells): `s` pushes both, `s.ptr` and `s.len` one each.

### Locals and the `for` counter

The locals live on the return stack, on top of a `for` loop's counter. Inside a
`with` block, `r@` therefore does not read the loop counter: in a plain build it
reads the locals' frame (x's cell here), and at `-O3`, where locals can live in
registers, it may read something else again. Don't use `r@` for the counter inside
a `with`:

```l2
# docs:skip-check
import stdlib.sl

word main
  3 for
    r@ 10 * with x in
      r@ puti " " write_buf       # wrong: not the counter
      x @ puti cr
    end
  end
  0
end
```

A named index (`3 for i in ...`, above) has no such trap. Or take the counter into
a local of its own before the block, and use that local inside it:

```l2
import stdlib.sl

word main
  3 for
    r@ with i in
      i @ 10 * with x in
        i @ puti " " write_buf
        x @ puti cr
      end
    end
  end
  0
end
```

```output
3 30
2 20
1 10
```

## Strings

A string is two cells on the stack: the address of its first byte and its length,
with the length on top. `"hello"` pushes both, and the words that take a string
(`puts`, `write_buf`, `streq`, ...) take both. Most string mistakes come from
forgetting that a string is two cells: to copy one, use `2dup`, to drop one,
`2drop`.

```l2
import stdlib.sl

word main
  "hello, world"
  dup puti cr                     # the length: 12
  over c@ putc cr                 # the first byte: h
  2dup puts                       # print it and keep it
  swap 7 + swap 7 -               # the substring after "hello, ": addr+7 len-7
  puts                            # world
  0
end
```

```output
12
h
hello, world
world
```

A substring is just another address and length: no copy is made. String literals
end with a NUL byte that is not counted in the length, so `"text" drop` is a C
string, as C functions expect.

`stdlib.sl` has the basic ones (`strlen`, `streq`, `strcmp`, `index_of_byte`), and
`str.sl` the rest:

```l2
import stdlib.sl
import str.sl

word main
  "abc" "abc" streq puti cr             # 1: equal
  "abc" "abd" strcmp puti cr            # -1: negative, it sorts first
  "hello" "he" starts_with? puti cr     # 1
  "hello" "lo" ends_with? puti cr       # 1
  "hello" "ll" index_of puti cr         # 2: the index, -1 when absent
  "hello" "xyz" contains? puti cr       # 0
  "a,b,c" ',' index_of_byte puti cr     # 1: the index of a byte
  "  padded  " trim write_buf "|" puts  # padded|
  "1234" parse_int drop 1 + puti cr     # 1235
  "12x" parse_int puti " " write_buf puti cr   # 0 0: not a number
  0
end
```

```output
1
-1
1
1
2
0
1
padded|
1235
0 0
```

`parse_int` leaves the number and a flag, with the flag on top: 1 when the whole
string was a number. Use the flag for input you do not control.

Some words *make* a new string in memory you own, and you must free it when you are
done. `str_copy` and `str_cat` are two, and `str_free` frees what they make:

```l2
import stdlib.sl
import str.sl

word main
  42 int>str str_copy             # a new string "42"
  2dup puts
  str_free                        # str_free takes the address and the length
  "foo" "bar" str_cat             # a new string "foobar"
  2dup puts
  str_free
  0
end
```

```output
42
foobar
```

`int>str` alone writes the digits to a buffer that the next call reuses, which is
enough to print them; `str_copy` makes a string of your own. Never free a string
literal: it lives in the program's data, not in allocated memory. The
[data and strings tutorial](data_and_strings.md) covers `str.sl` (split, join,
replace, number parsing), growable string buffers and formatting.

## Printing

| Word | Effect | Prints |
|---|---|---|
| `puts` | `[*, addr \| len] -> [*]` | the string and a newline |
| `write_buf` | `[*, addr \| len] -> [*]` | the string, no newline |
| `puti` | `[* \| n] -> [*]` | a signed decimal, no newline |
| `putu` | `[* \| n] -> [*]` | an unsigned decimal |
| `putc` | `[* \| char] -> [*]` | one byte |
| `cr` | `[*] -> [*]` | a newline |
| `eputs`, `ewrite_buf`, `ecr` | as above | the same, on stderr |
| `die` | `[*, addr \| len] -> [*]` | `error: ` and the message on stderr, then exits with status 1 |

```l2
import stdlib.sl

word main
  "x = " write_buf 42 puti cr
  'A' putc 'B' putc cr
  -1 puti " " write_buf -1 putu cr
  0
end
```

```output
x = 42
AB
-1 18446744073709551615
```

Each of these writes at once with a system call; there is nothing to flush. For
`printf`-style formatting, see `fmt.sl` in the
[data and strings tutorial](data_and_strings.md#formatting-with-fmtsl).

## Memory

`alloc` gives you zeroed memory, `[* | size] -> [* | addr]`, and `free` gives it
back, `[*, addr | size] -> [*]`; `free` needs the size you allocated. `@` and `!`
load and store a cell (8 bytes), `c@` and `c!` a single byte:

```l2
import stdlib.sl

word main
  32 alloc                  # 32 zeroed bytes, room for 4 cells
  dup 42 !                  # cell 0 = 42
  dup 8 + 7 !               # cell 1 = 7: cells are 8 bytes apart
  dup 16 + 'z' c!           # one byte at offset 16
  dup @ puti cr             # 42
  dup 8 + @ puti cr         # 7
  dup 16 + c@ putc cr       # z
  dup 24 + @ puti cr        # 0: alloc clears the memory
  32 free
  0
end
```

```output
42
7
z
0
```

The most common mistake in L2 is the order of `!`'s inputs. It is
`[*, addr | value] -> [*]`: the **address first**, the value on top. `5 counter !`
stores the address of `counter` at address 5, and the program crashes. When the
value is computed and the address is not on the stack yet, `swap` them:
`x @ 1 + x swap !`.

Nothing checks addresses or bounds: reading or writing past what you allocated is
your bug to find; [Reading compile errors](#reading-compile-errors) lists the
build options that help.

### Lists

`[ ... ]` runs the code inside and collects the cells it leaves into new memory:
first the count, then the cells. `arr.sl` has words for such lists, among them
`foreach`, `arr_get`, `arr_sort`, and `arr_free` to free one:

```l2
import stdlib.sl
import arr.sl

word main
  [ 5 3 9 1 ]
  dup @ puti cr                         # the count: 4
  dup 2 arr_get puti cr                 # element 2: 9
  dup arr_sort
  foreach puti " " write_buf end cr     # 1 3 5 9
  arr_free
  0
end
```

```output
4
9
1 3 5 9 
```

Growable arrays, hash maps and sets are in the
[data and strings tutorial](data_and_strings.md).

## Constants and global variables

`const NAME VALUE` defines a constant. `global NAME`, from `gvars.sl`, defines an
8-byte variable that starts at 0; its name pushes its address, as a local's does,
`v NAME!` stores v in it and `n NAME+!` adds n to it. `sized_global NAME BYTES`
reserves a larger block:

```l2
import stdlib.sl
import gvars.sl

const MAX_SCORE 100
global calls
sized_global scratch 16

#bump [*] -> [*]
word bump
  1 calls+!
end

word main
  bump bump bump
  calls @ puti cr                 # 3
  MAX_SCORE 2 / puti cr           # 50
  scratch 'o' c! scratch 1 + 'k' c!
  scratch 2 puts                  # ok
  0
end
```

```output
3
50
ok
```

Constant names, like local names, are plain identifiers: `MAX_SCORE`, not
`MAX-SCORE`. Prefer locals and the stack to globals: a global is shared by every
caller, so a recursive word, or two parts of the program that each think they own
it, will step on each other.

## Imports and the standard library

`import FILE` includes another file, once per program, where the line is. The
compiler looks next to the importing file, then in `.`, then in `stdlib/` (and the
`-I` directories), so your own modules sit next to your program:

```text
geometry.sl:
    import stdlib.sl

    #area [*, w | h] -> [* | area]
    word area * end

main.sl:
    import stdlib.sl
    import geometry.sl

    word main 3 4 area puti cr 0 end
```

All words share one namespace. `import geometry.sl as geo` puts the file's names
under a prefix instead (`geo.area`).

`stdlib.sl` imports `core.sl`, `mem.sl` and `io.sl`. The other modules you import
yourself, by name:

| Module | What it gives |
|---|---|
| `str.sl` | split, join, replace, case, number parsing and printing, UTF-8 |
| `strbuf.sl` | a growable string buffer |
| `fmt.sl` | `printf`, `sprintf` |
| `dyn_arr.sl`, `arr.sl` | growable arrays; list literals and sorting |
| `hashmap.sl`, `set.sl`, `sortedmap.sl` | maps and sets |
| `json.sl`, `regex.sl` | JSON, regular expressions |
| `fs.sl`, `bufio.sl` | files, buffered reading and writing |
| `float.sl`, `math.sl` | floating point, integer math |
| `argparse.sl` | command-line options |
| `gvars.sl`, `debug.sl`, `test.sl` | globals, `fdump` and friends, unit tests |

Each word in the stdlib has its stack-effect comment and a description above it.
`selfhost/l2s --docs` lists them, and `selfhost/l2s --docs --docs-query NAME` finds
one.

## `main` and the exit status

When `main` returns, the cell on top of the stack is the program's exit status
(0 when the stack is empty). `exit` ends the program at once with the status on top,
from any word:

```l2
import stdlib.sl

#check-positive [* | n] -> [* | n]
word check-positive
  dup 0 <= if "not positive" eputs 2 exit end
end

word main
  5 check-positive puti cr
  0
end
```

```output
5
```

With `-5` instead of `5` the program prints `not positive` on stderr and exits with
status 2:

```bash
./check; echo $?
```

```text
not positive
2
```

## Command-line arguments

`argc` pushes the number of arguments, the program's name included, and `argv@`
pushes argument N as a C string (a NUL-terminated address). `strlen` turns that
into an L2 string, and `arg` does both: `[* | n] -> [*, addr | len]`, and `0 0` when
there is no argument N:

```l2
import stdlib.sl
import arr.sl

word main
  argc 1 - puti " argument(s)" puts
  1 argc range i in
    i puti ": " write_buf
    i arg puts                    # argument i as addr len
  end
  0
end
```

```output
0 argument(s)
```

Run without arguments, it prints only the count. With some:

```bash
selfhost/l2s args.sl -o args && ./args one 42
```

```text
2 argument(s)
1: one
2: 42
```

`l2 run args.sl one 42` passes everything after the file name to the program. For
real option parsing (`-v`, `--name=value`, `--help`), use `argparse.sl`.

An argument with a `/` after its dashes is *commented out*: `--/help` is not
`--help`, and `-/o FILE` drops `FILE` with it. The compiler, `argparse.sl`,
`test.sl`'s runner and the examples skip such arguments (up to a `--`, after which
every argument is the program's as written). A program of its own does the same with
`active_argc` and `active_arg n` in place of `argc` and `argv@` (`arg_commented?`
tells one argument).

## Reading input

`getc` reads one byte from standard input, `[*] -> [* | byte]`, and pushes -1 at
the end of the input. A small `wc`, counting lines, words and bytes:

```l2
import stdlib.sl
import str.sl

word main
  0 0 0 0 with lines words bytes inword in
    begin
      getc dup -1 == if drop break end
      bytes 1 +!
      dup '\n' == if lines 1 +! end
      is_space? if
        inword 0 !
      else
        inword @ not if words 1 +! end
        inword 1 !
      end
    again
    lines @ puti " " write_buf
    words @ puti " " write_buf
    bytes @ puti cr
  end
  0
end
```

```bash
printf 'the quick brown fox\njumps over\n  the lazy dog\n' | ./wc
```

```text
3 9 46
```

`bufio.sl` reads whole lines (`br_line`), and `fs.sl` reads a whole file
(`file_read`) or a descriptor to its end: `fd_read_all`, `[* | fd] -> [*, addr, len | res]`,
gives everything read as a new string (`str_free` it) and `res` is 0 at the end of the
input or a negative errno when a read failed; `read_stdin` is `0 fd_read_all`:

```l2
import stdlib.sl
import fs.sl

word main
  read_stdin drop                 # all of standard input
  with a n in
    n @ puti " bytes" puts
    a @ n @ str_free
  end
  0
end
```

```bash
printf 'the quick brown fox\n' | ./size
```

```text
20 bytes
```

## Reading compile errors

The compiler reports an error with a code, the place, the source line and some
help. A misspelled word:

```l2
# docs:skip-check (a deliberate error)
import stdlib.sl

word main
  10 sqaure puti cr
  0
end
```

```text
error[emission-unknown-word]: unknown word 'sqaure'
  --> /home/you/l2-tutorial/typo.sl:5:6
    |
  5 |   10 sqaure puti cr
    |      ^
    | = note: runtime emission could not resolve the referenced word
    | = note: while emitting 'main'
    |
    = help: check spelling and ensure the word is defined/imported before use
    = help: if this word is compile-time only, avoid calling it from runtime code

1 error(s) emitted
```

When the name is close to a known one, the help suggests it (`/mod` gets
`did you mean 'u/mod'?`). A word from a module you did not import gives the same
error: `split` needs `import str.sl`.

A missing `end` is reported where the file ends, because until then each `end` is
taken as closing the innermost open block:

```l2
# docs:skip-check (a deliberate error)
import stdlib.sl

word main
  1 2 > if
    "yes" puts
  0
end
```

```text
error[parser-definition-unclosed]: unclosed definition at EOF
  --> /home/you/l2-tutorial/unclosed.sl:8:1
    |
  8 | end
    | ^^^
    | = note: a definition was opened but not closed before end-of-file
    |
    = help: add a matching `end` for the current definition

1 error(s) emitted
```

The `end` on line 8 closed the `if`, and `main` was left open. `./l2 explain CODE`
explains any error code at more length:

```bash
./l2 explain parser-definition-unclosed
```

Warnings do not stop the build, but read them: most of them are stack mistakes that
would otherwise show up as wrong output or a crash. The stack checker follows every
word and warns when the paths through a word leave different depths, when a word
disagrees with its effect comment, and when a call needs more values than are on the
stack:

```l2
# docs:skip-check (deliberate warnings)
import stdlib.sl

#average [*, a | b] -> [* | avg]
word average
  + 2 /
  dup 0 < if drop 0 0 end        # one 0 too many
end

#add3 [*, a, b | c] -> [* | sum]
word add3 + + end

word main
  3 5 average puti cr
  1 2 add3 puti cr               # only two values
  0
end
```

```text
[stack-check] warning: in 'main': 'add3' needs 3 values, but only 2 on the stack
warning: stack effect: word 'average' leaves the stack +0 on one path and -1 on another where they meet (line 7)
```

At run time nothing checks the stack or memory by default: a stack underflow reads
whatever is below the stack, and a bad address crashes with SIGSEGV. `--debug`
builds a program for gdb (`./l2 debug FILE` runs it under gdb with L2 commands), and
`--crash-handler` makes a crash print the word it happened in and its callers.

## Three complete programs

### FizzBuzz

```l2
import stdlib.sl

#fizzbuzz [* | n] -> [*]
word fizzbuzz
  dup 15 % 0 == if drop "FizzBuzz" puts
  elif dup 3 % 0 == if drop "Fizz" puts
  elif dup 5 % 0 == if drop "Buzz" puts
  else puti cr
  end
end

word main
  1 while dup 15 <= do
    dup fizzbuzz
    1 +
  end
  drop
  0
end
```

```output
1
2
Fizz
4
Buzz
Fizz
7
8
Fizz
Buzz
11
Fizz
13
14
FizzBuzz
```

Each branch of the chain consumes `n`: three drop it after testing, the last prints
it. `dup fizzbuzz` in `main` passes a copy, so the loop keeps its counter.

### A temperature table

Here the numbers are right-aligned by hand, with a word that counts digits. A
`while` loop steps the temperature by 10:

```l2
import stdlib.sl

#digits [* | n] -> [* | count]
# The number of characters puti prints for n.
word digits
  dup 0 < if neg 1 else 0 end swap     # count n
  begin
    swap 1 + swap
    10 /
    dup 0 == if break end
  again
  drop
end

#put-right [*, n | width] -> [*]
# Prints n right-aligned in width columns.
word put-right
  over digits - for ' ' putc end
  puti
end

#>fahrenheit [* | c] -> [* | f]
word >fahrenheit
  9 * 5 / 32 +
end

word main
  "    C     F" puts
  -20 while dup 40 <= do
    dup 5 put-right
    dup >fahrenheit 6 put-right cr
    10 +
  end
  drop
  0
end
```

```output
    C     F
  -20    -4
  -10    14
    0    32
   10    50
   20    68
   30    86
   40   104
```

`for` with a count of 0 or less runs no times, so `put-right` prints no padding when
the number is as wide as the column or wider. `fmt.sl`'s `printf` does the same with
`"%5d%6d\n"`.

### Word lengths

The last program splits a text into words, counts them and finds the longest. It
walks the string byte by byte with an index, and keeps its state in locals:

```l2
import stdlib.sl
import str.sl

#word-stats [*, addr | len] -> [*, count | longest]
word word-stats
  0 0 0 0 with text n i count longest start in
    while i @ n @ < do
      # skip the spaces before a word
      while i @ n @ < if text @ i @ + c@ is_space? else 0 end do
        i 1 +!
      end
      i @ n @ < if
        start i @ !
        while i @ n @ < if text @ i @ + c@ is_space? not else 0 end do
          i 1 +!
        end
        count 1 +!
        i @ start @ -                    # this word's length
        longest @ max longest swap !
      end
    end
    count @ longest @
  end
end

word main
  "the  quick brown fox jumps over the lazy dog" word-stats
  "longest: " write_buf puti cr
  "words: " write_buf puti cr
  "" word-stats puti " " write_buf puti cr
  0
end
```

```output
longest: 5
words: 9
0 0
```

The inner loops' conditions test `i @ n @ <` before reading a byte, so they never
read past the end: `if ... else 0 end` inside the condition makes the second test
run only when the first passed.

## Where to go next

- [Data and strings](data_and_strings.md): `str.sl`, formatting, arrays, hash maps,
  structs, JSON, regular expressions and allocators, building up to a small data
  processing program.
- [Testing](testing.md): unit tests with `stdlib/test.sl`.
- [Calling C](calling_c.md): `extern`, `cimport` and callbacks.
- [Macros](macros.md) and [a compile-time DSL](ct_dsl.md): running L2 code at
  compile time to extend the language.
- The [language reference](../reference/README.md) for the exact rules.
