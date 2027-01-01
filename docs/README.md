# L2 documentation

- [Learning L2](#learning-l2)
- [Looking something up](#looking-something-up)
- [Working on L2 itself](#working-on-l2-itself)

## Learning L2

The tutorials build a small program each. Every command and program in them is run by
the tests, so what you see is what you get.

All have small exercises, marked "Try it". `l2 learn` opens them in the editor one after the
other, with results as you type ([how it works](tools.md#learning-l2-step-by-step)).

**First steps**

- [Getting started](tutorials/getting_started.md): build the compiler, learn the stack,
  write words. Begin here, also if you know Forth.
- [Decisions, loops and `match`](tutorials/control_flow.md)
- [Mending programs](tutorials/mending.md): small broken programs, first with the compiler's help, then
  where it says nothing
- [Strings](tutorials/strings.md)
- [Memory](tutorials/memory.md): where it comes from, how to give it back, how to find
  what you forgot
- [Structs, variants and `derive`](tutorials/structs.md)
- [Containers](tutorials/containers.md): arrays, maps, sets, queues
- [Errors](tutorials/errors.md): an error on top of the results, `?ret`, `throw` and `catch`
- [Kinds](tutorials/kinds.md): say what a value is, and let the compiler check it
- [Regular expressions, quotations and JSON](tutorials/data.md)

**Programs that talk to the world**

- [Files and processes](tutorials/files.md)
- [A database file](tutorials/database.md): tables, rows, an index and transactions in a SQLite
  file
- [Networking](tutorials/networking.md): an HTTP server and its client
- [Threads](tutorials/threads.md)
- [System calls, signals and tasks](tutorials/systems.md)
- [A terminal program](tutorials/terminal_app.md) with `stdlib/tui/tui.sl`: a to-do list, with its
  tests
- [Your own terminal multiplexer](tutorials/mux.md): keys, commands and a status line for
  `l2 mux`

**Making it work, making it a project**

- [Finding bugs](tutorials/debugging.md): the compiler's checks, crash reports, gdb
- [Performance](tutorials/performance.md): measure, find the slow part, change it; what the
  optimizer does
- [Testing](tutorials/testing.md) with `stdlib/test.sl`
- [Projects and build scripts](tutorials/build.md): `l2 new`, tests, `build.sl`

**L2 and C**

- [Calling C](tutorials/calling_c.md)
- [A C library written in L2](tutorials/c_library.md): a C program that uses your words
- [Running L2 text from a program](tutorials/embedding.md): `eval`, from L2, C and Python

**Code that writes code**

- [Macros](tutorials/macros.md)
- [A language of your own](tutorials/ct_dsl.md): words that read their own syntax and write
  code
- [Modifiers and plugins](tutorials/modifiers_and_plugins.md): `must-use`, `pure` and your own;
  a lint and a plugin for a project

**Projects**

A project builds one program in small steps, each with its tests. `l2 learn wordfreq` begins one,
and every step goes on with what you wrote in the step before.

- [Which words come most often?](projects/wordfreq.md): strings and containers
- [Always in one of a few states](projects/state_machine.md): an enum, match, and a machine that becomes a table
- [A picture from one formula](projects/mandelbrot.md): numbers with a fraction, a grid as a plane
- [Cells that live and die](projects/game_of_life.md): a state worked out from the one before, moving pictures
- [Search as grep does](projects/minigrep.md): options, files and an exit status: how a good command behaves
- [What comes first, times or plus?](projects/calc.md): a parser written by hand, precedence, errors with their place
- [Run another language](projects/bf.md): an interpreter: operations and a jump table
- [Walk through a tree](projects/json_query.md): a word that calls itself, JSON printed and searched
- [A game, and the screen beside it](projects/snake.md): a model without a screen, a picture, keys and a clock
- [Nothing gets lost](projects/kvstore.md): a small database: a file that is always whole, and a journal
- [Many things at once](projects/primes.md): generators in a chain, threads that share the work
- [Describe a language, get its parser](projects/grammars.md): parsers made from grammars: a value, actions, a tree
- [A file that is a data structure](projects/mapped_dict.md): relative pointers, a file that is mapped and not read
- [A conversation over a socket](projects/http_server.md): a web server, and a client to test it with

The [examples](../examples/README.md) are larger programs to read and change.

## Looking something up

| You want to know | Look at |
|---|---|
| the exact rule of a word like `for`, `struct`, `extern` | the [language reference](reference/README.md) |
| which of several ways to take | [The recommended ways](recommended.md), one page |
| which word does something | `l2 find '3 4 -> 7'` ([by an example](reference/find.md)), `l2 docs`, or `l2s --docs --docs-query TEXT` |
| which module of the standard library to import | [Standard library modules](reference/stdlib.md) |
| what a word of compile-time code does | [The compile-time API](reference/compile_time_api.md) |
| what a compiler option does | `l2s --help OPTION`, and [The compiler](compiler.md) for what is behind it |
| what an error means | `l2 explain CODE`, with the code in the message's brackets |
| what else the `l2` command can do, the REPL, the editor | [The tools](tools.md), and `l2 --help` |
| how an L2 program from before is made one of today | [Changes of the language](migrate.md) |
| a short answer | [Questions and answers](faq.md) |
| why L2 is as it is | [The philosophy of L2](philosophy.md) |

## Working on L2 itself

- [CONTRIBUTING](../CONTRIBUTING.md): building, testing, the parts of the repository
- [The compiler's insides](../selfhost/README.md)
- [Standard library conventions](stdlib_conventions.md): names, errors, who frees what
- [CHANGELOG](../CHANGELOG.md)
