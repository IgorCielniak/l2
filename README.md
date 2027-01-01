# L2

L2 is a small, compiled systems language for Linux on x86-64. A program is made of short
words that pass values on a stack, as in Forth. Any of its code can also run while the
program is compiled, so the language is extended in the language itself.

> **Give the programmer raw power and get out of the way.**

```l2
import stdlib.sl
import parallel.sl

# Whether n can be divided only by 1 and itself.
[* | n:int] -> [* | bool]
word prime?
    let n in
        n 2 < if 0 ret end
        2 let d in
            while d d * n <= do
                n d % 0 == if 0 ret end
                1 d+!
            end
        end
        1
    end
end

word main
    0 let count in
        0 1000000 parallel range i in           # the rounds run on all cores
            i prime? if &count 1 atomic_add drop end
        end
        count puti " primes below a million" puts
    end
    0
end
```

```output
78498 primes below a million
```

Values come first, then the word that takes them: `d d * n <=` is "d times d is at most n". The
line above `prime?` says what the word takes from the stack and what it leaves there, and the
compiler holds the word to it. `let` gives names to values where you want them. `if`, `while` and
`parallel` are not in the compiler: the library defines them, in L2.

- **Close to the machine.** Cells of 64 bits, addresses, system calls, and `:asm` words
  for the instructions you want. `--emit-asm` shows what became of each line.
- **Nothing is hidden.** There is no garbage collector and no runtime that does things
  behind your back. A program holds the words it uses: one that prints a line has 6 KB.
- **Mistakes are found early.** The compiler follows the stack through every word, checks
  the types you name, and warns when an error is dropped. Other checks can be
  built into the program: for memory, threads, overflow and the stacks.
- **Code that writes code.** Macros, `derive`, lints, plugins and build scripts are all L2.
- **It has its tools with it.** The compiler writes executables itself: no assembler, linker
  or C compiler is needed. There is a debugger that also goes back in time, a profiler, a formatter, a
  language server and an editor, all written in L2, as the compiler is.

L2 does not keep you safe. You free your memory, and a wrong address is a crash. If you want
a language that prevents this, take another one; [the philosophy of L2](docs/philosophy.md)
says why this one is as it is.

## Install and start

You need Linux on x86-64, and nothing else:

```bash
git clone https://github.com/IgorCielniak/l2.git && cd l2
./build.sh                          # the compiler, from the seed in the repository, and the tools
./build.sh install PREFIX=$HOME/.local  # or no PREFIX, for /usr/local
```

The build takes about a minute. It makes `l2s`, the compiler, and `l2`, one command for all the tools; the
install puts both in `~/.local/bin`, which has to be on your `PATH`. Without the install they are
`selfhost/l2s` and `./l2` in the repository.

Save this as `hello.sl`:

```l2
import stdlib.sl

word main
    "Hello!" puts
    0
end
```

```bash
l2 run hello.sl                      # compile and run
l2 build hello.sl -o hello           # an executable
l2 build --release hello.sl -o hello # the same, optimized
l2 new app                           # a project, with a test
```

Then there are two ways on. **[Getting started](docs/tutorials/getting_started.md)** teaches the stack
from the beginning, to read. `l2 learn` teaches the same with exercises, in the editor, with results as you
type, and then builds whole programs with you, a step at a time.

`l2 upgrade` later installs the newest version from the repository you cloned, and
`l2 upgrade --rollback` goes back. `./build.sh deb` and `./build.sh arch` make a package for
Debian and Arch ([docs/tools.md](docs/tools.md#installing-and-upgrading)). When something
does not work, [`l2 doctor`](docs/tools.md#when-something-does-not-work-l2-doctor) says what is wrong.

Some things need more: `cimport` reads C headers with a C compiler, and
`bindings/l2.py` needs Python 3.

## A look at the language

A word takes its values from the stack and leaves its results there. Types have names of yours, and
a struct's fields are read with `@` and set with `!`:

```l2
import stdlib.sl

import lang/fill.sl

struct Account
    field number int
    field cents int = 0
end

[*, account:Account | cents:int] -> [*]
word deposit
    let account:Account cents in
        cents account.cents+!
    end
end

word main
    Account.size alloc Account{ number: 7 } let mine:Account in
        mine 1250 deposit
        mine 50 deposit
        mine.cents@ puti cr
        mine Account.size free
    end
    0
end
```

```output
1300
```

A word that does not do what the line above it says is an error:

```l2 error
import stdlib.sl

[*, width:int | height:int] -> [* | area:int]
word area
    dup *
end

word main 6 7 area puti cr 0 end
```

```text
error[effect-wrong]: 'area' leaves 2 cells, [*, int | int], but its effect says 1, [* | area:int]
  --> area.sl:3:32
    |
  3 | [*, width:int | height:int] -> [* | area:int]
    |                                ^^^^^^^^^^^^^^
```

C functions are declared as in C, and called as words. libc is linked by itself:

```l2
import stdlib.sl

extern long strtol(const char* text, char** end, int base)

word main
    "ff" drop 0 16 strtol puti cr
    0
end
```

```output
255
```

A macro is L2 code that runs in the compiler and gives the code that takes its place:

```l2
import stdlib.sl

macro unless (condition body)
    `$condition if else $body end` emit
;

word main
    unless `2 3 >` `"2 is not above 3" puts`
    0
end
```

```output
2 is not above 3
```

Larger pieces of syntax are libraries too. With `peg.sl` a grammar in the source becomes a parser
while the program is compiled:

```l2
import stdlib.sl
import str.sl
import float.sl
import peg.sl

grammar Calc
    skip ' '*
    operators expr -> float = atom
        left "+" { f+ } "-" { f- }
        left "*" { f* } "/" { f/ }
    rule atom "a number" -> float = "(" expr ")" / <[0-9]+ ('.' [0-9]+)?> { str>float drop }
end

[* | text:str] -> [*]
word calc
    Calc.parse let result:float err:str in
        err.len if err puts err str_free else result f>str_short puts end
    end
end

word main
    "2 * (3 + 4) / 8" calc
    "2 * (3 + )" calc
    0
end
```

```output
1.75
line 1:10: expected a number, got ')'
```

And where you want to write the instructions yourself:

```l2
import stdlib.sl

# How many bits of x are 1.
[* | x:int] -> [* | n:int]
:asm bits {
    popcnt rax, [r12]     ; r12 points at the top of the stack
    mov [r12], rax
} ;

word main 255 bits puti cr 0 end
```

```output
8
```

The [standard library](docs/reference/stdlib.md) has strings, containers, files, processes, sockets,
threads and tasks, JSON, TOML and CSV, regular expressions, SQLite files, a web server with pages and
components, git repositories and terminal programs. Only the modules that you import are compiled.

## Documentation

**[docs/README.md](docs/README.md)** is the map: what to read for what.

- [Tutorials](docs/README.md#learning-l2), each around a small program, and projects, each a larger one
- [Questions and answers](docs/faq.md), and [the recommended ways](docs/recommended.md) on one page
- [The language reference](docs/reference/README.md)
- [The compiler](docs/compiler.md): its options, optimizations and checks
- [The tools](docs/tools.md): the `l2` command, the REPL, the debugger, the editor
- [Examples](examples/README.md): a snake game, HTTP servers, a calculator and others
- `l2 docs` searches all of it in the terminal, and the words of the library

## The repository

| Directory | What is in it |
|---|---|
| [selfhost/](selfhost/README.md) | the compiler, and the seed: a built compiler to start from |
| [stdlib/](stdlib/) | the standard library |
| [tools/](tools/) | the `l2` command and what it runs |
| [examples/](examples/README.md), [docs/](docs/README.md) | programs to read, and the documentation |
| [tests/](tests/), [tools/l2tests/](tools/l2tests/) | the tests: programs with their expected output, and suites for the compiler and the tools |

`./bin/test` runs all tests. [CONTRIBUTING.md](CONTRIBUTING.md) says how the parts are
built, tested and changed.

L2 owes its stack to Forth, its code that writes code to Lisp, and its liking for plain
things to assembly, Lua and Zig.
