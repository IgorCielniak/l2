# Build scripts

The words of `stdlib/build.sl`, and how `l2 build` runs a script. (Part of the [language
reference](README.md); the [tutorial](../tutorials/build.md) builds one step by step.)

- [A compilation](#a-compilation)
- [Many at once](#many-at-once)
- [Helpers](#helpers)
- [Targets](#targets)

A build script is an L2 program, `build.sl`, that describes how a project is built:
which files are compiled with which options, and what runs before and after.
`stdlib/build.sl` gives it compilations (one run of l2s each, with their results as
records), a way to run many at once, and the helpers a build needs: running
programs, file times, globs, copies and a table of targets.

`l2 build` runs one:

```
l2 build                      # ./build.sl
l2 build DIR                  # DIR/build.sl
l2 build path/to/build.sl
l2 build DIR -- test -j 4     # the arguments after -- go to the script
```

It compiles the script (into the user's cache, `~/.cache/l2s`), runs it in the
script's directory with the arguments after `--`, and exits with its status. `L2S`
holds the path of the compiler, which the script's compilations run. A file of any
other name is a program to compile (`l2 build hello.sl -o hello`). A build script has
the trust of any program you run: it can do anything you can.

`l2s --build [DIR|FILE] [-- ARGS]` does the same without the `l2` tool: the compiler
itself compiles the script into its cache (`~/.cache/l2s`, or `--temp-dir`) and
becomes the script's program. There a FILE may have any name. (`l2 build` runs a
script this way.)

[examples/build_demo/](../../examples/build_demo/) is a complete one: two programs and
a library compiled at once, with targets to build, test and clean. L2's own
[build.sl](../../build.sl), which `./build.sh` runs, is a larger one: a compiler built
until it builds itself, libraries, some twenty programs, an install.

## A compilation

```
import stdlib.sl
import build.sl

word main
    compilation-new
    "src/app.sl" compilation-add-file
    "build/app" compilation-output
    2 compilation-opt
    "-W all" compilation-flags
    let c in
        c compilation-run                   # the exit status, main's too
        dup if c compilation-print end
        c compilation-free
    end
end
```

`compilation-new` makes an empty compilation; each option word takes it and gives it
back, so they chain. Strings are copied.

| Word | Option |
|---|---|
| `compilation-add-file` | a source file |
| `compilation-add-source` | source text (given to the compiler as a file in memory: no file is left, however the script ends) |
| `compilation-output` | `-o PATH` |
| `compilation-artifact` | `--artifact KIND`: `exe`, `shared`, `static`, `obj`, `module` |
| `compilation-opt` | `-O0` to `-O3` (`-1`, the default, gives none) |
| `compilation-debug` | `--debug` when the flag is set |
| `compilation-include`, `compilation-define`, `compilation-lib` | `-I DIR`, `-D NAME`, `-l LIB` (each call adds one) |
| `compilation-link-option` | an argument for the linker as l2s takes it (`-L/opt/lib`, `-Wl,-rpath,/opt/lib`) |
| `compilation-flags` | any other options, as text split at spaces |
| `compilation-argument` | one argument of the command line as it is, spaces and all |
| `compilation-metaprogram`, `compilation-plugin` | `--metaprogram FILE`, `-p NAME` |
| `compilation-compiler` | the compiler to run (`$L2S`, else the `l2s` in the PATH) |
| `compilation-cwd` | the directory it runs in (the script's by default) |

l2s compiles one file: a compilation of more files (or of source text) compiles a
temporary file that imports each of them by its absolute path.

`compilation-run` runs the compiler in a child process and waits for it. It prints
nothing; what the compiler reported is kept in the compilation until the next run:

| Word | Result |
|---|---|
| `compilation-status`, `compilation-ok?` | the exit status (`-1` before a run; `2` when there was nothing to compile) |
| `compilation-artifact-path` | the path of what was built (`""` for none, as with `--check`) |
| `compilation-diagnostic-count`, `compilation-diagnostic` | the diagnostics, as records, in the order reported |
| `compilation-errors`, `compilation-warnings` | how many of them are errors and warnings |
| `compilation-log` | the compiler's other output (a program it ran with `--run` included) |
| `compilation-ms`, `compilation-compile-us` | the run's wall time; the compile's own time, from its time report |
| `compilation-time-report` | the time report as JSON text (`json_parse` it for the phases) |
| `compilation-print` | the diagnostics, the log and a line when it failed, on stderr |

`compilation-exec` runs the compiler on the script's own terminal instead, as typed
there: only its status and `compilation-ms` are kept.

`compilation-run`'s compiler runs with `--diagnostics-format json` and `--time-report-format json`;
each JSON line it writes becomes a `Diagnostic` record: `diagnostic-severity`
(`"error"`, `"warning"`, ...), `diagnostic-code` (`l2s --explain CODE` tells what it
means), `diagnostic-message`, `diagnostic-path`, `diagnostic-line`,
`diagnostic-column`, `diagnostic-length`, `diagnostic-notes` and `diagnostic-helps`
(string lists), `diagnostic-error?`; `diagnostic-text` and `diagnostic-print` write it
as l2s does, without the source lines:

```
error[parser-nested-definition]: 'word' inside the definition of 'main': ...
  --> /home/me/proj/src/app.sl:3:1
  = note: while parsing definition 'main'
```

## Many at once

`compilation-run-all [*, list:ptr | jobs:int] -> [* | failed:int]` runs a `dyn_arr` of
compilations, up to `jobs` at once, each compiler in a process of its own, and gives
the number that failed. `build-jobs` reads the script's `-j N` (`-jN`, `--jobs N`);
without it, it gives 0, which leaves the number to `compilation-run-all`: as many as
there are CPUs (`build-cpus`), and as the free memory has room for. As the runs end,
each one's report (`compilation-print`) is printed in the order of the list, a
compilation's once all before it have ended, so the output is the same however the
runs overlap. One that fails stops none of the others:

```
    4 da_new
    compilation-new "src/hello.sl" compilation-add-file "build/hello" compilation-output da_push
    compilation-new "src/count.sl" compilation-add-file "build/count" compilation-output da_push
    compilation-new "lib/shapes.sl" compilation-add-file
    "build/libshapes.a" compilation-output "static" compilation-artifact da_push
    let list in
        list build-jobs compilation-run-all     # the number that failed
        list da_len for i in list i da_get compilation-free end
        list da_free
    end
```

The room for each compilation is counted as 256 MB, 512 with `--debug` and 1 GB at
`-O3` (a small program takes 10 to 25; l2s itself, 165,000 lines, 400, and 1 GB at `-O3`).
The memory is what the system has available, or what a container's limit leaves
(`build-memory`); `L2_BUILD_MEMORY=2000` in the environment sets it, in MB. One
compilation always runs, and a `-j N` is taken as it is.

Ctrl-C (or SIGTERM, SIGHUP, SIGQUIT) is passed on to the compilers, whatever they
started is killed when they have ended, and then the script ends; a second Ctrl-C
kills them at once. The compilers run with an empty stdin.

## Helpers

| Word | Does |
|---|---|
| `build-run [* \| sl:List(str)] -> [* \| code:int]` | runs a command given as a string list (no shell): its exit code |
| `build-sh [*, addr:ptr \| len:int] -> [* \| code:int]` | runs a shell command line |
| `build-mtime [*, addr:ptr \| len:int] -> [* \| ns:int]` | a file's modification time, `-1` when it is missing |
| `build-newest [* \| sl:List(str)] -> [* \| ns:int]` | the newest of a list of files |
| `build-stale? [*, outputs:ptr \| inputs:ptr] -> [* \| bool]` | an output is missing or older than an input (a missing input counts as new) |
| `build-older? [*, path:ptr, path_len:int \| inputs:ptr] -> [* \| bool]` | the same for one output |
| `build-glob [*, addr:ptr \| len:int] -> [* \| own sl:List(str)]` | the paths matching a pattern, sorted: `*`, `?` and `[...]` within a part, `**` for any number of directories (`"src/**/*.sl"`); names starting with `.` only for a part that does |
| `build-copy [*, from:ptr, from_len:int, to:ptr \| to_len:int] -> [* \| err:Err]` | copies a file, making the target's directory; into a directory, under its own name |
| `build-list-free [* \| own sl:List(str)] -> [*]` | frees a list of `build-glob`'s and its strings |

`fs.sl` and `process.sl` (which `build.sl` imports) have the rest: `mkdir_p`,
`rm_tree`, `walk`, `file_write_atomic`, commands with environment changes and time
limits.

## Targets

A target table names the steps of a build and what each one needs. Here `compile-all` and
`run-tests` are words of the script (see [examples/build_demo/build.sl](../../examples/build_demo/build.sl)):

```
word main
    targets-new
    "all" q( compile-all ) target-add
    "src/*.sl" build-glob target-inputs
    "build/hello" target-output "build/count" target-output
    "test" q( run-tests ) target-add "all" target-dep
    "clean" q( "build" rm_tree as int ) target-add
    targets-main
end
```

`target-add [*, t, name, name_len | fn]` adds a target made by the quotation `fn`,
`[*] -> [* | code:any]` (0 for a target that only groups its dependencies);
`target-compile [*, t, name, name_len | c]` adds one made by a compilation: its source
files are the inputs, its output is the output, and the table frees it. `target-dep`,
`target-input`, `target-inputs` (a list, freed), `target-output` and `target-force`
(it runs whatever the files' times say) add to the target added last.

Making a target makes its dependencies first, in the order given, each target once,
and stops at the first code that is not 0 (a dependency on itself, or on a target that
is not there, is reported with code 2). Compilations next to each other in that order
run at once, as `compilation-run-all` runs them:

```
word main
    targets-new
    "all" 0 target-add "app" target-dep "tool" target-dep
    "app" "src/app.sl" "build/app" program target-compile "src/lib.sl" target-input
    "tool" "src/tool.sl" "build/tool" program target-compile
    targets-main
end
```

A target with outputs is up to date, and skipped, when none of its dependencies ran and
no output is missing, older than an input or older than what a dependency made; a target
that only groups others when none of them ran; any other always runs. Only the times of
the files named count: name what a source imports (a `build-glob`), and the compiler
when it changes too. A program whose compile-time code asks `getenv` needs `target-force`: the
compiler's own cache knows the variables, and skips the work while they are the same. Each target made prints `[build] NAME`; one asked for that is
skipped prints `[build] NAME is up to date`.

`targets-main` makes the targets the command line names, in order (options, and
`-j N`'s value, are not names), else the first target added; `-f` (`--force`) makes them
whatever is up to date, `--list` prints the names. It frees the table and gives the
code. `targets-run [*, t, name | name_len]` makes one by name.

A script has settings and arguments of its own: `build-option [*, name | name_len] ->
[*, addr, len | found]` is the value of an argument `NAME=VALUE`, and `build-arguments`
the list of the arguments after a second `--`:

```
$ l2 build . -- install PREFIX=/usr          # "PREFIX" build-option
$ l2 build . -- test -- --only parser        # build-arguments: --only parser
```

`targets-main` refuses a `NAME=VALUE` the script did not ask for before it.

```
$ l2 build examples/build_demo -- test
[build] all
built hello in 112 ms
built count in 240 ms
built libshapes.a in 108 ms
[build] test
tests passed
$ l2 build examples/build_demo
[build] all is up to date
```
