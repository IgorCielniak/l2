# L2

L2 is a small, compiled systems language for Linux on x86-64. A program is made of short
words that pass values on a stack, as in Forth. Any of its code can also run while the
program is compiled, so the language can be extended in the language itself.

> **Give the programmer raw power and get out of the way.**

```l2
import stdlib.sl

#greet [*, name | len] -> [*]
word greet
  "Hello, " write_buf puts
end

word main
  "World" greet
  0
end
```

```output
Hello, World
```

- **Close to the machine.** Cells of 64 bits, addresses, system calls, and `:asm` words
  for the instructions you want. `--emit-asm` shows what became of each line.
- **Nothing is hidden.** There is no garbage collector and no runtime that does things
  behind your back. A program holds the words it uses, and a small one has a few KB.
- **Mistakes are found early.** The compiler follows the stack through every word, checks
  the kinds you name, and warns when a result that matters is dropped. Other checks can be
  built into the program: for memory, overflow and the stacks.
- **Code that writes code.** Macros, `derive`, lints, plugins and build scripts are all L2.
- **It has its tools with it.** The compiler writes executables itself: no assembler, linker
  or C compiler is needed. There is a debugger, a profiler, a formatter, a language server
  and an editor, all written in L2, as the compiler is.

L2 does not keep you safe. You free your memory, and a wrong address is a crash. If you want
a language that prevents this, take another one; [the philosophy of L2](docs/philosophy.md)
says why this one is as it is.

## Install

You need Linux on x86-64, and nothing else:

```bash
./build.sh                          # the compiler, from the seed in the repository, and the tools
./build.sh install PREFIX=~/.local  # or no PREFIX, for /usr/local
```

`l2 upgrade` later installs the newest version from the repository the checkout was cloned from,
and `l2 upgrade --rollback` goes back. `./build.sh deb` and `./build.sh arch` make a package for
Debian and Arch instead ([docs/tools.md](docs/tools.md#installing-and-upgrading)). When something
does not work, [`l2 doctor`](docs/tools.md#when-something-does-not-work-l2-doctor) says what is wrong.

The first build takes a few minutes. The programs are `l2s`, the compiler, and `l2`, one
command for all the tools. Without the install they are `selfhost/l2s` and `./l2` in the
repository.

```bash
l2 run hello.sl               # compile and run
l2s hello.sl -o hello         # compile
l2 build --release hello.sl   # optimized
```

Some things need more: `cimport` reads C headers with a C compiler, and
`libs/l2.py` needs Python 3.

**[Getting started](docs/tutorials/getting_started.md)** goes on from here. It teaches the
stack from the beginning. `./l2 learn` teaches the same with exercises, in the editor, with
results as you type, and then builds whole programs with you, a step at a time.

## A look at the language

A word takes its values from the stack and leaves its results there. The comment above it
says which, and the compiler checks it. Names for the values are there when you want them:

```l2
import stdlib.sl

struct Account
  field number int
  field cents int
end

#deposit [*, account:Account | cents:int] -> [*]
word deposit
  let account:Account cents in
    account.cents@ cents + account.cents!
  end
end

word main
  Account.size alloc let mine:Account in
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

And where you want to write the instructions yourself:

```l2
import stdlib.sl

#bits [* | x] -> [* | n]
# How many bits of x are 1.
:asm bits {
  popcnt rax, [r12]     ; r12 points at the top of the stack
  mov [r12], rax
} ;

word main 255 bits puti cr 0 end
```

```output
8
```

The standard library has strings, containers, files, processes, sockets, HTTP and TLS,
threads, JSON, regular expressions, terminal programs and [more](docs/reference/stdlib.md).
Only the modules that you import are compiled.

## Documentation

**[docs/README.md](docs/README.md)** is the map: what to read for what.

- [Tutorials](docs/README.md#learning-l2), each around a small program
- [The language reference](docs/reference/README.md)
- [The compiler](docs/compiler.md): its options, optimizations and checks
- [The tools](docs/tools.md): the `l2` command, the REPL, the debugger, the editor
- [Examples](examples/README.md): a snake game, HTTP servers, a calculator and others
- `l2 docs` searches all of it in the terminal, and the words of the library

## The repository

| Directory | What is in it |
|---|---|
| [selfhost/](selfhost/README.md) | the compiler, and the seed it is built from |
| [stdlib/](stdlib/) | the standard library |
| [libs/](libs/) | larger libraries: terminal interfaces, language servers, text buffers, ... |
| [tools/](tools/) | the `l2` command and what it runs |
| [examples/](examples/README.md), [docs/](docs/README.md) | programs to read, and the documentation |
| [tests/](tests/), [tools/l2tests/](tools/l2tests/) | the tests: programs with their expected output, and suites for the compiler and the tools |

`./bin/test` runs all tests. [CONTRIBUTING.md](CONTRIBUTING.md) says how the parts are
built, tested and changed.

L2 owes its stack to Forth, its code that writes code to Lisp, and its liking for plain
things to assembly, Lua and Zig.
