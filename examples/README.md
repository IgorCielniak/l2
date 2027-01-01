# Examples

Complete L2 programs with comments explaining how they work, most of them a single file.
Most read from standard input or take arguments; the `.stdin` file next to an
example is the input the test suite gives it, so it is a good first run.

Some of them are projects of `l2 learn`: `l2 learn wordfreq` builds that program with you in small
steps ([all projects](../docs/README.md#learning-l2)).

**To read first**

| Example | What it shows |
|---|---|
| [wordfreq.sl](wordfreq.sl) | the most frequent words of a text: `intern.sl` word ids, counts in a `dyn_arr.sl` array, sorted with a comparison word of its own |
| [calc.sl](calc.sl) | an infix calculator with variables: a recursive descent parser, precedence, errors marked with a caret, numbers that are too large refused |
| [minigrep.sl](minigrep.sl) | a grep (`-i -n -c -v -o`) with `regex.sl` and `argparse.sl`; without arguments it runs sample command lines |
| [game_of_life.sl](game_of_life.sl) | Conway's Game of Life in the terminal (an argument: 4 generations without pauses) |
| [mandelbrot.sl](mandelbrot.sl) | the Mandelbrot set in ASCII, with the double arithmetic of `float.sl` |
| [bf.sl](bf.sl) | a Brainfuck interpreter: the program compiled into folded operations with resolved jumps, then run by a jump table |
| [snake.sl](snake.sl) | the Snake game in the terminal, in real time (WASD to steer, q to quit); the game is words that need no terminal |

**Data and files**

| Example | What it shows |
|---|---|
| [json_query.sl](json_query.sl) | `json.sl`: pretty-prints a JSON document by walking its tree through a `bufio.sl` writer, then looks up paths such as `servers.1.host` |
| [typed_config.sl](typed_config.sl) | `import_data.sl`: a JSON configuration file whose structs the compiler makes from a sample; a file that does not fit is refused with the field and the line, a changed one written back |
| [grammars.sl](grammars.sl) | `peg.sl`: grammars in the source that become parsers: arithmetic with precedence, INI, a subset of JSON as a tree, errors with line and column |
| [kvstore.sl](kvstore.sl) | a key-value store (`set`, `get`, `del`, `list`) kept in a file that is always whole, with a journal of the changes: a crash loses nothing |
| [dbview.sl](dbview.sl) | `sqlite/sqlite.sl`, `sqlite/write.sl`: writes a SQLite file and shows what is in any, without SQLite: its tables, all rows of one, the rows with a value, by an index when there is one |
| [mapped_dict.sl](mapped_dict.sl) | a dictionary in a file that is mapped and searched without loading it: a tree with relative pointers (`relptr.sl`); with an argument it prints how long each step takes |
| [on_failure.sl](on_failure.sl) | cleaning up only when something fails (`defer on-failure`): two files both open or neither, a struct with several allocations, a file written whole or not at all |

**Servers, and many things at once**

| Example | What it shows |
|---|---|
| [http_server.sl](http_server.sl) | an HTTP/1.1 server on raw syscalls, one connection at a time (127.0.0.1:8080, `/shutdown` stops it): the shortest server, to read first |
| [http_server_async.sl](http_server_async.sl) | the same server with a task per connection (`async.sl`), all in one `task-group`, each with a time limit: what changes when many clients come at once; `serve/` is a whole server built this way |
| [serve/](serve/serve.sl) | a file server to use: directory pages, parts of files, an access log, a status page, and no way out of the directory; the language as it is now (`let`, `defer`, `arena-scope`, kinds, enums, a variant and `match`, structs in structs, a generator, quotations, `embed`), with its unit tests beside the words |
| [web/](web/repos.sl) | a small web application: a list to look through, search, add to and delete from; pages of `web/html.sl` checked while compiling, routes and forms of `web/routes.sl`, answered by `web/server.sl`; `web/app/` is the application that `l2 new --web` makes |
| [primes.sl](primes.sl) | concurrency: a pipeline of `gen.sl` generators (the concurrent prime sieve) and `threads.sl` workers with an atomic total |
| [lsp_notes.sl](lsp_notes.sl) | a language server for plain-text notes on `stdlib/lsp.sl`: hover counts the word, each TODO is a warning; its `.stdin` is an editor's session |

**Code that runs while the program is compiled**

| Example | What it shows |
|---|---|
| [state_machine.sl](state_machine.sl) | compile-time metaprogramming: a `machine ... end` DSL whose transition tables are computed while compiling |
| [timetable.sl](timetable.sl) | tokens of your own: `9:30` and `45min` as numbers, by a language pack (a token hook, a macro and a rewrite rule) that is switched on and off |
| [powers.sl](powers.sl) | rewrite rules that write better code for some uses of a word, with a guard that may refuse and priorities; a dry run shows what they do |
| [icons.sl](icons.sl) | an error of the compiler repaired by the program: `icon.heart` is defined when it is first used, from a table |
| [eval_runtime.sl](eval_runtime.sl) | `eval` and `eval_program` from `libl2`: L2 source compiled and run by the program itself |

**Small ones, and parts of a project**

| Example | What it shows |
|---|---|
| [build_demo/](build_demo/build.sl) | the build script of a small project: two programs and a library, with targets to build, test and clean |
| [mux/](mux/mux.sl) | files to begin with for [`l2 mux`](../docs/tools.md#several-terminals-in-one-l2-mux): a configuration, a session for a project, a status line |
| [tutorials/](tutorials/) | the finished programs of the [tutorials](../docs/README.md#learning-l2) |
| [hma_test.sl](hma_test.sl) | the `hma.sl` heap: allocations, frees and its free list |
| [time_accuracy.sl](time_accuracy.sl) | measures a one-second sleep with the monotonic clock |

## Building and running

Build the compiler first (`./build.sh` at the top of the repository). Then either
build and run in one step with the `l2` command (what follows the file goes to
the program):

```bash
./l2 run examples/mandelbrot.sl
./l2 run examples/wordfreq.sl 5 < examples/wordfreq.stdin
./l2 run examples/json_query.sl name servers.0.host < examples/json_query.stdin
./l2 run examples/calc.sl              # type expressions, Ctrl-D to end
./l2 run examples/game_of_life.sl
./l2 run examples/lsp_notes.sl < examples/lsp_notes.stdin
```

or build an executable with `l2s` and run it:

```bash
selfhost/l2s examples/minigrep.sl -o minigrep
./minigrep -n -i 'error|warn' examples/minigrep.stdin
./minigrep < examples/minigrep.stdin    # the demo
selfhost/l2s examples/bf.sl -o bf
./bf < examples/bf.stdin
selfhost/l2s -O3 examples/primes.sl -o primes   # -O3: the release build
./primes
```

`eval_runtime.sl` calls into the runtime library, so it is linked with it:

```bash
selfhost/l2s examples/eval_runtime.sl -l build/libl2.a -o eval_runtime
./l2 run -l build/libl2.a examples/eval_runtime.sl
```

## In the test suite

The corpus runner (`tools/l2test.sl`) compiles every example. Those whose `.meta.json` has
`"run_example": true` are also run, with the meta file's `args` and the `.stdin`
file as input, and their output is compared with the `.expected` file (and
standard error with `.stderr`, when there is one):

```bash
build/l2tests/l2test examples/
build/l2tests/l2test --update examples/wordfreq   # rewrite its .expected
```

An example that runs without an `.expected` file is only checked for running
cleanly; to give a new one an expected output, create the file empty and run
`--update` on it.

`serve/`'s unit tests run in the corpus (`pages.sl`, built with `-p test`), and
`tools/l2tests/test_serve.sl` drives the server over sockets.

The other servers and the snake game need a network or a terminal, so the corpus only
compiles them; `tools/l2tests/test_examples_run.sl` runs snake under a
pseudo-terminal and drives the HTTP server over a socket.
