# Questions and answers

Short answers, with a link to the long one.

- [Where does L2 run?](#where-does-l2-run)
- [Do I have to free memory myself?](#do-i-have-to-free-memory-myself)
- [How do I debug an L2 program?](#how-do-i-debug-an-l2-program)
- [How do I see the generated assembly?](#how-do-i-see-the-generated-assembly)
- [How do I call L2 words from C?](#how-do-i-call-l2-words-from-c)
- [How do I call C functions?](#how-do-i-call-c-functions)
- [How do macros work?](#how-do-macros-work)
- [What do arrays and strings look like in memory?](#what-do-arrays-and-strings-look-like-in-memory)
- [How do I write a word's stack effect?](#how-do-i-write-a-words-stack-effect)
- [In which order does `!` take its two cells?](#in-which-order-does--take-its-two-cells)
- [Why does `and` read a null pointer?](#why-does-and-read-a-null-pointer)
- [Why does my quotation not see the new array?](#why-does-my-quotation-not-see-the-new-array)
- [Two modules have a word of the same name. How do I use both?](#two-modules-have-a-word-of-the-same-name-how-do-i-use-both)
- [Can I make my own `if` or loop?](#can-i-make-my-own-if-or-loop)
- [How do I run code at compile time?](#how-do-i-run-code-at-compile-time)
- [How do I run a program without keeping a binary?](#how-do-i-run-a-program-without-keeping-a-binary)
- [How do I read the program's arguments?](#how-do-i-read-the-programs-arguments)
- [How do I find the word that does what I want?](#how-do-i-find-the-word-that-does-what-i-want)
- [How do I use the build cache?](#how-do-i-use-the-build-cache)
- [How do I only check a program?](#how-do-i-only-check-a-program)
- [How do I leave code out of a build?](#how-do-i-leave-code-out-of-a-build)
- [How do I control warnings?](#how-do-i-control-warnings)
- [How do I draw a word's control flow?](#how-do-i-draw-a-words-control-flow)
- [How do I make my program faster?](#how-do-i-make-my-program-faster)
- [What does the optimizer do?](#what-does-the-optimizer-do)

## Where does L2 run?

On Linux on x86-64, and nowhere else. The compiler writes the machine's code and the system's calls
itself.

## Do I have to free memory myself?

Yes. There is no garbage collector, and nothing stops you from using memory after you freed it. There is
help: `defer` frees when a block is left, `arena-scope` much at once; the compiler warns of memory that
is freed twice or used afterwards, `--check-memory` stops the program there, and `--leak-check` says what
was never freed. See [Memory](tutorials/memory.md).

## How do I debug an L2 program?

With `l2 db my_program.sl`, L2's own debugger: `break area` stops in the word `area`, `next` goes on
a line, `stack` shows the data stack, and `help` lists the rest. It can also
[go back](tools.md#going-back). `l2 debug my_program.sl` starts gdb instead, which knows the words by
their names too; there the data stack is in `r12`, and `x/4gx $r12` shows its four top cells, the top one
first. [Finding bugs](tutorials/debugging.md) begins with what is quicker than a debugger: the compiler's
checks and `--leak-check`.

## How do I see the generated assembly?

```bash
l2s my_program.sl --emit-asm        # writes my_program.asm
l2s my_program.sl --emit-asm -o -   # prints it
```

`--annotate-asm` puts each source line next to its code. `-v` prints the times of the
compile's steps, `-v 2` to `-v 4` more and more about each word.

## How do I call L2 words from C?

Build a library with `--c-abi --emit-header`:

```bash
l2s geo.sl --artifact shared --c-abi --emit-header
```

Your words are then C functions under their own names, with the types their effects
give: `[*, w:float | h:float] -> [* | float]` above `word area` is
`double area(double w, double h)` in `libgeo.h`. See [A library's C
header](reference/c.md#a-librarys-c-header).

## How do I call C functions?

Declare them as C does, or take the declarations from the header:

```
extern int printf(const char* fmt, ...)
extern void* malloc(size_t size)
cimport "my_header.h"
```

and link the library with `-l`: `l2s my_program.sl -l c`. See
[Calling C](tutorials/calling_c.md).

## How do macros work?

A macro is L2 code that runs while the program is compiled. It takes as many tokens as
it has parameters and puts code in the call's place:

```l2
import stdlib.sl

macro add (x y) `$x $y +` emit ;

word main
    add 20 22 puti cr       # becomes 20 22 +
    0
end
```

```output
42
```

See [Macros](tutorials/macros.md).

## What do arrays and strings look like in memory?

- A string is two cells on the stack: its address and its length in bytes. A literal's
  bytes are in the program's data; equal literals share them.
- `[ 1 2 3 ]` makes a list on the heap: a cell with the length, then the elements. Free
  it with `arr_free`.
- `{ 1 2 3 }` is the same in memory that lasts as long as the program, and
  `{ 1 2 3 }:10` has room for 10 elements, the rest 0. Don't free those.
- `dyn_arr.sl` has arrays that grow.

See [Memory](tutorials/memory.md) and [Containers](tutorials/containers.md).

## How do I write a word's stack effect?

On the line above the word, in brackets: what it takes, `->`, and what it leaves. The `|`
is the top of the stack, `*` the cells below that the word does not touch:

```l2
import stdlib.sl

[*, width:int | height:int] -> [* | int]
word area * end

word main
    6 7 area puti cr
    0
end
```

```output
42
```

A name before the type (`width:int`) is optional. The compiler checks the word against the
line: a wrong effect is an error, a missing one a warning (`main` needs none). See [Stack
effects](reference/definitions.md#stack-effects).

## In which order does `!` take its two cells?

The address first, the value on top: `ADDRESS VALUE !`. A `let` name and a global have words
of their own, so the order seldom matters:

```l2
import stdlib.sl
import lang/gvars.sl

global total

word main
    5 total!                    # a global
    2 total+!
    total@ puti cr
    8 alloc let p in
        p 7 !                   # an address, then the value
        p @ puti cr
        p 8 free
    end
    3 let n in
        n 1 + n!                # a let name
        n puti cr
    end
    0
end
```

```output
7
7
4
```

## Why does `and` read a null pointer?

`and` and `or` are words: what stands before them has run already, both sides. So
`n 0 != n.value@ 2 == and` reads `value` also when `n` is 0, and the program crashes.
`and-if` runs its second side only when the first is not 0:

```l2
import stdlib.sl
import lang/short_circuit.sl

struct Node
    field value int
    field next Node*
end

[* | n:Node] -> [* | bool]
word two?
    let n:Node in n 0 != and-if n.value@ 2 == end end
end

word main
    0 two? puti cr
    0
end
```

```output
0
```

`or-if` is the same for `or`: its second side runs only when the first is 0. The compiler
warns about a pointer that is tested and read beside one `and` or `or`
(`warning-null-read`). See
[`and-if` and `or-if`](reference/control.md#and-if-and-or-if).

## Why does my quotation not see the new array?

`q( xs | ... )` keeps the value `xs` has when the quotation is made. `da_push` gives back
the array's address, another one when the array had to grow, and storing that in the
quotation's copy does not change your `xs`. With an `&` before the name the quotation works
with `xs` itself:

```l2
import stdlib.sl
import dyn_arr.sl
import lang/quot.sl

word main
    1 da_new let xs:List(int) in
        q( &xs | let i in xs i da_push xs! end ) let add in
            4 for i in i add qcall end
            add qfree
        end
        xs da_len puti cr
        xs da_free
    end
    0
end
```

```output
4
```

That is good as long as the block of `xs` runs. For a quotation that lives longer, use a box
(`box_new` in `lang/quot.sl`). See [Quotations](tutorials/data.md#code-as-a-value-quotations).

## Two modules have a word of the same name. How do I use both?

A later definition takes the place of the earlier one, everywhere. `import ... as` puts a
module's words under a name of their own, so nothing is replaced:

```l2
import stdlib.sl
import str.sl as s

[*, text:ptr, n:int | byte:int] -> [* | bool]
word contains? drop 2drop 1 end

word main
    "abc" 'z' contains? puti cr
    "abc" "z" s.contains? puti cr
    0
end
```

```output
1
0
```

A word marked `private` is seen in its own file only. See
[`import`](reference/programs.md#import) and
[Private names](reference/definitions.md#private-names).

## Can I make my own `if` or loop?

Yes. `if`, `while`, `for` and the others are written in L2 themselves, and `block-word`
makes one more:

```l2
import stdlib.sl
import core/control.sl

block-word unless as if   word not branch_zero if_false   => label if_false ;

word main
    0 unless "nothing there" puts end
    0
end
```

```output
nothing there
```

See [Block words](reference/compile_time_api.md#block-words).

## How do I run code at compile time?

Write `compile-time` and the name of a word that is defined already:

```l2
import stdlib.sl

[*] -> [*]
word hello "compiling" puts end
compile-time hello

word main 0 end
```

`hello` runs when the compiler reaches the line. A word marked `immediate` runs
wherever its name is read. See [The compile-time
API](reference/compile_time_api.md) for what such code can do.

## How do I run a program without keeping a binary?

`l2s prog.sl --script` builds and runs it and exits with its status. `l2 run prog.sl`
does the same with `prog.sl`'s arguments after its name.

## How do I read the program's arguments?

`argc` is how many there are, the program's own name with them, and `N argv@` is one of
them, a C string:

```l2
import stdlib.sl

word main
    argc for i in
        i 0 > if i argv@ dup strlen puts end
    end
    0
end
```

For options with names, defaults and a `--help` there is `argparse.sl`.

## How do I find the word that does what I want?

`l2 find` searches by example: what is on the stack before and after.

```bash
l2 find '3 4 -> 7'
```

See [Finding a word](reference/find.md). `l2 docs` shows all words with their effects and
comments and searches in them.

## How do I use the build cache?

It is always on: a program none of whose files changed is not compiled again.
`--no-cache` builds without it, `--force` builds anyway.

## How do I only check a program?

`l2s prog.sl --check` parses and compiles it and writes nothing.

## How do I leave code out of a build?

```l2
import stdlib.sl

word main
    ifdef DEBUG
        "debug build" puts
    elsedef
        "release build" puts
    endif
    0
end
```

```output
release build
```

Give the name with `-D DEBUG`, or write `define DEBUG` in the source. See [the
directives](reference/programs.md).

## How do I control warnings?

`-W NAME` turns one on, `-W all` every one, `-W no-NAME` one off, and `--Werror` makes
warnings errors:

```bash
l2s prog.sl -W unused -W redefine
l2s prog.sl -W all --Werror
```

`l2 lint prog.sl` runs them all without building. See
[Lints](reference/compilation.md#lints), also for how to write one.

## How do I draw a word's control flow?

`--dump-cfg` writes a graph for Graphviz:

```bash
l2s prog.sl --dump-cfg              # writes build/prog.cfg.dot
dot -Tpng build/prog.cfg.dot -o cfg.png
```

## How do I make my program faster?

Build it with `-O3` first (`l2 build --release`), then let `l2 prof prog.sl` say where the time
goes. [Performance](tutorials/performance.md) goes on from there.

## What does the optimizer do?

At the default level it folds constants, joins instructions, copies short words into
their callers, unrolls short loops, leaves out words nothing calls, and keeps the values
of words with loops in registers instead of on the stack (`-O1` does not). `-O2` copies
longer words too and does this for more words with loops, and `-O3` keeps every word's values in registers. `-O0`
turns it off, and `--no-folding`, `--no-peephole`, `--no-auto-inline`,
`--no-loop-unroll`, `--no-string-dedup` and `--no-dce` turn off a part.
[The compiler](compiler.md#optimization-levels) says more of each level.
