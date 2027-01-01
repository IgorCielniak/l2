# The tools

- [The `l2` command](#the-l2-command)
- [Learning L2, step by step](#learning-l2-step-by-step)
- [Dependencies](#dependencies)
- [Merging by definitions](#merging-by-definitions)
- [Repeated code made a word](#repeated-code-made-a-word)
- [The REPL](#the-repl)
- [Changing a program while it runs](#changing-a-program-while-it-runs)
- [The debugger, `l2db`](#the-debugger-l2db)
- [Every call of a word, `l2 trace`](#every-call-of-a-word-l2-trace)
- [Debugging compile-time code](#debugging-compile-time-code)
- [The documentation explorer](#the-documentation-explorer)
- [lev, the editor](#lev-the-editor)
- [Other editors](#other-editors)

## The `l2` command

`l2` is one command for all the tools (`l2 --help` lists them; `l2 help COMMAND` or
`l2 COMMAND --help` tells more about one, `l2 help options` about the compiler's options). In
the repository it is `./l2`. It builds and runs with `l2s` (`--compiler PATH` names another
compiler):

| Command | Does |
|---|---|
| `l2 build`, `l2 run` | compile a file, or the project (the nearest `project.sl`, whose `flags` hold the build settings); `run` runs it too. `--release` builds with `-O3` |
| `l2 build [DIR\|FILE] [-- ARGS]` | compile and run a build script (`DIR/build.sl`, a file named `build.sl`, else `./build.sl`) in its directory with ARGS; see [the build tutorial](tutorials/build.md) |
| `l2 check`, `l2 lint` | compile without writing anything; with every lint on |
| `l2 debug`, `l2 db`, `l2 prof`, `l2 cov` | build with `--debug` and run under gdb, or under `l2db` (`tools/db/main.sl`; `l2 db --attach PID` [debugs a program that runs](#a-program-that-runs), `l2 db --core FILE` looks at [one that crashed](#a-program-that-crashed), `l2 db --dap` is the debugger [in an editor](#in-an-editor), `l2 db --order 1:200 FILE` tries [other orders of its threads](#going-back), `l2 db --fail FILE` lets [its system calls fail](#when-a-system-call-fails), `l2 db --ct FILE` its macros and compile-time words); build with `--profile` or `--coverage`, run and report. `l2 prof --heap` reports [what each line allocated](compiler.md#the-heap-profile) |
| `l2 trace WORD... [-- FILE]` | every call of the words while the program runs: inputs, results, times ([below](#every-call-of-a-word-l2-trace)) |
| `l2 asm`, `l2 ir`, `l2 tokens` | the assembly with source lines, the op lists, the tokens |
| `l2 stack FILE WORD` | the stack after each token of a word: names, and types where they are known |
| `l2 stack-depth [OPTIONS] [FILE [WORD]]` | how much of its three stacks a program takes ([below](#how-deep-the-stacks-go)) |
| `l2 merge BASE OURS THEIRS` | two changed copies of a file merged by their definitions, for git (below) |
| `l2 bisect GOOD [BAD] -- COMMAND` | the commit that broke a command or made a program slower ([below](#the-commit-that-broke-it)) |
| `l2 reduce FILE.sl -- COMMAND` | a small program out of a large one that still fails in the same way ([below](#a-small-program-that-still-fails)) |
| `l2 migrate --rule NAME PATH...` | source written anew for a change of the language (below) |
| `l2 extract --repeated FILE [N NAME]` | the code that is in FILE several times; number N of it made a word, and the program shown to do the same (below) |
| `l2 find EXAMPLE [FILE]` | the words that do what an example says: `l2 find '3 4 -> 7'`; see [Finding a word by an example](reference/find.md) |
| `l2 find PATTERN [FILE\|DIR]...`, `l2 rewrite PATTERN REPLACEMENT [FILE\|DIR]...` | search, and search and replace, by structure ([below](#search-and-replace-by-structure)) |
| `l2 effects [--write] FILE...` | an effect above each word of FILE that has none, of the types the compiler finds and the names of a leading `let` (`--write` writes them) |
| `l2 test`, `l2 new NAME`, `l2 new --web NAME` | run a project's tests (`tests/*.sl` against `NAME.expected`) and test its [laws](reference/laws.md), [many times](#tests-that-pass-only-sometimes) with `--stress`, in other orders of its threads with `--order`; create a project, or with `--web` a web application |
| `l2 fuzz [FILE] WORD`, `l2 fuzz --same OLD NEW [FILE]` | inputs that make a word fail, from the kinds in its effect; inputs for which two words differ; see [Fuzzing](reference/fuzz.md) |
| `l2 fuzz --laws [FILE]` | test the rewrite rules (`law LEFT => RIGHT`) of a program; see [Laws](reference/laws.md) |
| `l2 python FILE.sl [DIR]` | a Python module of the file's words, with types and exceptions: see [the reference](reference/c.md#a-python-module) |
| `l2 fmt`, `l2 lsp` | format source files (`tools/fmt/main.sl`); the language server (`tools/lsp/main.sl`) |
| `l2 live [PID FILE]` | the running programs built with `--live`; FILE's words into one ([below](#changing-a-program-while-it-runs)) |
| `l2 docs`, `l2 repl`, `l2 explain CODE` | the documentation explorer (`tools/l2docs.sl`), the interactive prompt, a diagnostic code |
| `l2 learn [LESSON]` | the tutorials with exercises, in the editor, results as you type ([below](#learning-l2-step-by-step)) |
| `l2 lev [FILE...]` | the editor (`tools/lev/main.sl`) |
| `l2 top [--once] [--json]` | what the machine does: processor, memory, disks, network, processes ([below](#what-the-machine-does-l2-top)) |
| `l2 dbview FILE [TABLE]` | a SQLite database file: its tables, their rows, and queries; changes to rows ([below](#a-sqlite-file-l2-dbview)); `--query SQL`, `--csv` and `--json` print for scripts |
| `l2 mux [COMMAND]` | several terminals in one, which go on when the terminal is closed, with tmux's keys and commands ([below](#several-terminals-in-one-l2-mux)) |
| `l2 editor NAME` | L2 support and the language server installed in vim, nvim, emacs, vscode or helix |
| `l2 upgrade [--check] [--rollback]` | a newer version of the installation ([below](#installing-and-upgrading)) |
| `l2 doctor [--json]` | what is wrong with this installation, and how to mend it ([below](#when-something-does-not-work-l2-doctor)) |
| `l2 clean`, `l2 clean --cache`, `l2 clean --leftovers [-n]` | removes what builds left in `build/`, L2's caches in your home folder, or what killed programs left behind ([below](#what-l2-keeps-in-your-home-folder)) |
| `l2 add URL [NAME] [--ref REF]`, `l2 deps`, `l2 update [NAME...]`, `l2 remove NAME` | a project's dependencies (below) |
| `l2 audit [NAME...]` | what the dependencies can reach outside of the program, and what they run while it is compiled ([below](#what-a-dependency-can-do)) |

A file that begins with `#!/usr/bin/env -S l2 run` can be run like a shell script.

## Learning L2, step by step

`l2 learn` teaches L2 with exercises. Its lessons are the [tutorials](README.md#learning-l2),
in their order, and it goes on where you stopped. `l2 learn strings` opens a lesson,
`l2 learn strings/tail` one exercise.

It runs in [lev](#lev-the-editor). On one side is a part of the tutorial and the task, on the
other a small program with something missing or wrong, and its tests below it. Write. After
each pause the tests run, and each says at its line what it got. When all are green, the
exercise is done, and Enter opens the next one. The page then shows a line worth keeping,
and how one usually writes it, when you wrote it in another way. A program that crashes or
never ends is stopped after 2 seconds of work (a slow or busy computer does not count), and
the page says in plain words what happened.

After the tutorials come the [projects](README.md#learning-l2): `l2 learn wordfreq` builds one of
the [examples](../examples/README.md), step by step. Each step goes on with the program you wrote
in the one before. If you skipped that one, or want the page's program instead, `:learn take`
(`--take PROJECT/STEP`) puts that into the file. A hint or a solution shows only what is new. After
the last step you have the whole program.

| Key | Command | Does |
|---|---|---|
| `gh` | `:learn hint` | a hint, one more each time; after the last one a solution |
| `]e`, `[e` | `:learn next`, `:learn prev` | the next exercise (this one is left out for now), the one before |
| | `:learn reset` | the program as it was at the start (`u` takes that back) |
| | `:learn take` | in a project: the page's program of the step before, not yours |
| | `:learn solution` | the hints and a solution at once |
| | `:learn page` | the whole tutorial, at the exercise |
| | `:learn try` | an empty program to try things in, with its results |
| | `:learn`, `:learn list` | the list of the lessons and what is done |

What you write stays in `~/.local/share/l2-learn` (`$XDG_DATA_HOME/l2-learn`), a file for each
exercise, and so does what is done, in the file `progress`. Nothing is sent anywhere.

`l2 learn --plain` does without lev. It prints the task and names the file. Edit it in any
editor; each time you save it, the tests run and you see which are green. Enter goes on, `h`
gives a hint, `s` a solution, `n` and `b` go to the next exercise and the one before, `r`
resets, `p` takes the page's program in a project, `t` shows the task again, `l` the list, and `q` ends it. `l2 learn --list` prints the
lessons, `l2 learn --check` checks what you wrote so far, `l2 learn --reset LESSON/EXERCISE`
puts an exercise back.

A tutorial and its lesson are the same file. An exercise is a `### Try it:` section of the
page; the head of `tools/learn/lessons.sl` shows how one is written. `l2 learn --verify` checks that
each has its hints, that its start fails and that its solution passes. With `--docs DIR` (or
`$L2_LEARN_DOCS`) the lessons are your own: `DIR/README.md` links to `(tutorials/NAME.md)`
in their order, and to `(projects/NAME.md)`.

A project's page is the example's source too: `--verify` puts its steps together and compares the
last program, definition by definition, with `examples/NAME.sl`.

## How deep the stacks go

`l2 stack-depth FILE` compiles the program and reads its code: how many bytes main, and each word
started as a thread or a task, can take of each stack, the words that add the most, and the
deepest way:

```
$ l2 stack-depth app.sl
main:
  data    64 bytes: main 48, map_alloc 48
          main 48 -> _thread_spawn_flags -32 -> map_alloc 48
  return  104 bytes: _thread_spawn_flags 104
          main -> _thread_spawn_flags 104
  native  216 bytes: _oom_die 192, main 8, _thread_spawn_flags 8
          main 16 -> _thread_spawn_flags 8 -> map_alloc -> core/mem.sl:__alloc_failed -> _oom_die 192
work (started as a thread or a task):
  data    0 bytes
  return  16 bytes: work 16
          work 16
  native  80 bytes: puti 64, work 8
          work 16 -> puti 64
```

A number below 0: the word takes cells before it goes on. `l2 stack-depth FILE WORD` is for one word.
What cannot be followed (a call of an address, a C function, a word that calls itself) is listed below
the numbers, which then are of the rest. The numbers are those of the build, so give the options the program is
built with (`l2 stack-depth -O3 app.sl`). `trust` lines of
[lang/max_stack.sl](reference/modifiers.md#promises-about-the-stacks-langmax_stacksl), which makes such a
number a promise, count. The command is a plugin: `l2s -p stack-depth=WORD app.sl --no-artifact`.

## Installing and upgrading

`./build.sh install PREFIX=DIR` (`/usr/local` without one) puts `l2` and `l2s` in `DIR/bin`, the
library in `DIR/lib`, the manual in `DIR/share/man`, and the rest (the stdlib, the tools, these
texts) in `DIR/share/l2`; `./build.sh uninstall PREFIX=DIR` removes all of it. `SHARE=DIR/lib/l2`
is another place for the rest, two directories below the prefix.

`l2 upgrade` gets a newer version from the git repository the installation was built from:

```
$ l2 upgrade
asking https://example.org/l2.git ...
installed: ca58491  2026-12-26  first
newest:    9885b60  2026-12-28  second

What is new (CHANGELOG.md):
  - two: a new word

Build and install it? [y/N] y
...
l2 9885b60c02de is installed; the version before is kept (l2 upgrade --rollback)
```

It builds the new version in `~/.cache/l2/upgrade`, compiles and runs a program with it, and only
then exchanges it with the old one, each part by one rename. When the build or the program fails the
old version stays. `l2 upgrade --rollback` puts the version before back (and once more: the newer
one). `--check` only shows what would change, `--to REV` takes a certain commit or tag, `--from URL`
another repository. Nothing asks the repository unless you run the command, and only git talks to it.

`./build.sh deb` writes a Debian package, `build/pkg/l2_VERSION_amd64.deb`, and `./build.sh arch` a
`PKGBUILD` with its source file in `build/pkg/arch` (`makepkg -si` there builds and installs it;
with `URL=GIT_URL` it takes the source from there). `MAINTAINER='NAME <MAIL>'` is who they name. No
tool of the system they are for is needed, and the same commit gives the same `.deb` byte for byte.
A package keeps the tree in `/usr/lib/l2`; `apt remove l2` or `pacman -R l2` removes it, and
`l2 upgrade` leaves it to them. The version is `0.r` with the number of commits, and the commit.

### When something does not work, `l2 doctor`

`l2 doctor` (`build/l2doctor`, `tools/l2doctor.sl`) checks the installation it belongs to, and what it
stands on:

```
$ l2 doctor
l2 doctor: l2 9885b60c02de (l2s)

Installation
  ok    L2                  ~/.local/share/l2, installed by build.sh
  ok    parts               the stdlib, the libraries and the tools are there
  ok    compiler            ~/.local/share/l2/l2s, l2 9885b60c02de (l2s)
  WRONG l2 in PATH          /usr/local/bin/l2 is found first, of /usr/local/share/l2 (ca58491d1f2a), and hides ~/.local/bin/l2, this one (the hidden one is newer)
          -> put ~/.local/bin before /usr/local/bin in PATH, or remove it with ./build.sh uninstall PREFIX=/usr/local in the repository
...
1 thing is wrong, 3 notes
```

- **Installation**: whether all parts are there and of one version, and whether a shell finds this `l2`
  or another one.
- **Environment**: the folders L2 needs, and each `L2_...` variable that is set, with what it changes.
  A value that cannot be is wrong. A name that nothing reads is a note.
- **Programs of the system**: which of them L2 can use, and what is not available without. Only
  `/bin/sh` is needed.
- **Small programs**: one is compiled, linked and run, also with `-O3`, with a C function and with
  `eval.sl`.
- **Kernel**: what the debugger, `l2 find`, `l2 bisect` and `async_uring.sl` need from it, and what is not
  available where it refuses.
- **Caches**: their sizes and limits, damaged files, files of others or of earlier versions.
- **Left behind**: files, sockets and processes of L2's tools whose owner has ended.

`ok` is fine. A `note` is something to know: a part you may not need, or something to clean up.
`WRONG` has to be mended, and the exit status is then 1, else 0. The line after `->` is the command that
does it. `l2 doctor` only looks: it ends nothing and deletes nothing. Where the kernel refuses
something, the way that opens the least comes first. A setting like `kernel.yama.ptrace_scope` is
for all programs of the machine, so it is only named, with what it gives away.

You can paste the output into a bug report. Your home folder is written `~`, and of other programs only
the name is shown. `--json` prints the same as JSON (`checks`, each with `section`, `name`, `state`, `text`
and `fix`), and `--root DIR` looks at another installation.

### What L2 keeps in your home folder

`l2 run`, `l2 find`, the scripts of `l2 mux`, build scripts and C functions called at compile time keep what they built in
`~/.cache/l2` and `~/.cache/l2s` (in `$XDG_CACHE_HOME` when that is set), so that the next time is
faster. All of it together takes at most 512 MB, or `L2_CACHE_MAX_MB` megabytes: the variable that
also limits the build cache of a project. 0 is no limit. A program and its build cache take
about 2 MB, so 512 MB hold some hundred of them.

At most once an hour, one of these commands looks at the size. When it is over the limit, what was
not used for the longest time goes until four fifths are left. These stay:

- what a program has in use, and what was used in the last ten minutes;
- a file or folder with a name L2 does not give, and one of another user;
- the worktrees of `l2 bisect` and the source of `l2 upgrade`, which are not part of the limit.

The same cleaning removes files that only earlier versions of L2 made (`peephole-v1-....pack`), the
sockets of `--live` programs that were killed, and temporary files of a compiler that was.

- `l2 clean --cache` removes all of the caches that is not in use.
- `l2 clean --leftovers` removes what programs of L2 that were killed left in the folder for temporary
  files, and their sockets. A folder without a process id in its name has to be an hour old, and no
  process may have it as an argument or work in it.
- `-n` with either only lists what it would remove.

### Trying the packages

`tools/scripts/try_packages.sh` tries both packages with the real package managers in roots that are thrown
away: it installs the package, uses it as a user without rights (programs built and run, the tools,
lev and `l2 docs` on a terminal, the manual, a C program with `libl2`), upgrades it to a newer
version with a file more and one less, uses that, removes it, and compares the files with those from
before. It stops at the first thing that is wrong.

```sh
tools/scripts/try_packages.sh          # both
tools/scripts/try_packages.sh deb      # on Debian and its relatives
tools/scripts/try_packages.sh arch     # on any system, with the network
```

| | `deb` | `arch` |
|---|---|---|
| the root | this system's files under an overlay whose changes are in memory | Arch's official bootstrap image, unpacked; its signature is checked |
| the tools | `apt-get`, `dpkg` | `makepkg` (a user's), `pacman` |
| needs | `sudo` | `sudo`, `curl`, `zstd`, `sqv` or `gpg`; 150 MB to download, 1.5 GB of disk while it runs |

Nothing is installed on the machine itself. `sudo` is for the mounts and `chroot`; they are in
namespaces of their own, and the mounts and all processes there end with them. The files are in `~/.cache/l2/try-packages`
(`--dir DIR` for another place) and are removed at the end, all but the image's archive, which the
next run takes again; delete the directory for a newer one, or when you are done. `--keep` leaves
everything, to look at. If this system has the package `l2` already, `deb` refuses.

What needs neither root nor the network is in the suite: `tools/l2tests/run.sh tools/l2tests/test_install.sl` has `dpkg`
install, check, upgrade and purge the package in a root of its own.

## Dependencies

A project's dependencies are git repositories. `l2 add URL` clones one into the
project's `deps/NAME` (NAME: the URL's last part without `.git`) and writes a
`# dep NAME URL [REF]` line to `project.sl`, with `flags "-I deps"` before its first
import, so the program imports `NAME/FILE.sl`. `l2.lock`, beside `project.sl`, keeps
each dependency's commit: commit it, and leave `deps/` out of the repository (`l2 add`
adds it to `.gitignore`). A build fetches what `deps/` lacks at the locked commits, as
`l2 deps` does. `l2 update [NAME...]` moves dependencies to the newest commit of their
REF (a branch or a tag; the default branch without one). A dependency's own
`project.sl` dependencies are fetched into the same `deps/`; `l2 remove NAME` drops
one, and what only it needed.

```
$ l2 new app && cd app
$ l2 add https://example.com/mathlib.git
l2: fetching mathlib from https://example.com/mathlib.git
added mathlib: import mathlib/FILE.sl
$ l2 deps
mathlib  76b9e051ec60  https://example.com/mathlib.git
```

`l2 update` tells first what the new commits change for the program, and moves nothing when
the program does not work with them (`--anyway` moves them all the same):

```
$ l2 update
mathlib  76b9e051ec60 -> c7236ff5d1c0
    triple was [* | n:int] -> [* | n:int] and is [*, n:int | k:int] -> [* | n:int]; main uses it (main.sl:4)
    it now reaches network: report > http_post > ... > socket (math.sl:31)
l2 update: nothing is changed; l2 update --anyway moves them
```

These are: a word the program uses that is gone or takes or leaves something else; the compiler's errors,
when the program does not compile with the new commits; a kind of thing the dependency could not reach
before; and lines it did not run while compiling before. `l2 audit --update [NAME...]` tells the same and never
moves anything. Words of a dependency that another dependency uses count as used.

### What a dependency can do

`l2 audit` lists for each dependency what its words can reach outside of the program:

```
$ l2 audit
net  6ad61f11d72d  1 file, 7 definitions
    files           look: file_size > fs.sl:__fs_stat > newstat  (net.sl:10)
    programs        start: sh > run_shell > ... > execve  (net.sl:13)
                    later: start > sh > ... > execve  (net.sl:19)
    C               cos  (net.sl:4)
    unknown         raw: a system call whose number is not written there  (net.sl:16)
  while the program is compiled:
    changes files   note: ct-file-write  (net.sl:22)
    runs            net.sl:25: compile-time note
```

Each line is a word of the dependency, the shortest way from it to what it reaches, and where
it is. The kinds:

| Kind | Is |
|---|---|
| files | opens files, or looks at them and at folders; what is opened may be written to |
| changes files | removes, renames or makes them, or changes who may use them |
| network | sockets, also those between programs of one machine |
| programs | starts other programs |
| processes | signals to others, their memory |
| system | mounts, namespaces, users, the clock, BPF and the like |
| environment | reads the program's variables |
| C | a C function: what that does is not followed |
| unknown | a system call whose number is made while the program runs, or io_uring |

Every call is followed, also through the address of a word and a quotation, and whether the program
uses the word or not. A word that runs what it is given is not charged with it: the word that
gives it is. Only the files the program imports are looked at. Five words of a kind are listed, and long
ways are cut; `--all` shows everything.

To read the program is to compile it, and a dependency may run code then. So the compiler runs in a
[sandbox](../stdlib/sandbox.sl): it sees the project and the system's programs, has no network, and
can write nowhere. Where sandboxes do not work, `l2 audit` refuses, and `l2 update` moves the dependencies
without telling.

It is made for reading what you take in, not to prove that it is harmless: code that runs in the
compiler could change what is reported, and a call through an address read from memory is not seen.

The report comes from a plugin, for programs without a project too: `l2s -p audit=DIR app.sl --check`
prints it as lines with tabs for the files in DIR ([plugins/audit.sl](../stdlib/plugins/audit.sl)).

## Merging by definitions

git merges lines: two branches that add different words at the same place conflict. `l2 merge`
merges definitions. In a repository, once per clone:

```
l2 merge --install
```

writes the driver into `.git/config` and the line `*.sl merge=l2` into `.gitattributes`, and
says so (the global configuration stays as it is). `.gitattributes` can be committed: who has not
installed the driver gets git's own merge. From then on `git merge`, `rebase`, `cherry-pick`
and `stash pop` use it; `git config --remove-section merge.l2` ends it.

- When git's own merge has no conflict and defines nothing twice, it is the result.
- New words, constants, imports, structs and tests both sides added at one place are both there, ours
  first. Two constants with the same number (over 1) are a conflict: both may have taken the
  next free one.
- A word one side changed is taken from that side. When both changed it, its comment and
  its code are merged by git, each on its own, and a conflict is around those lines only.
- A word one side moved or renamed keeps the other side's changes.
- A word both sides added, not the same, or one that one side removed and the other
  changed, is a conflict.
- A long string on one line (eight `\n` or more) is merged by its lines, and entries both added
  at one place are both there: lines, or parts that begin with `~~~ NAME`.
- Lines outside definitions, and what is beside an `ifdef` both added, conflict as in git.

Order, comments and blank lines stay as they are. When a file is not understood (a
word without its `end`), or the merge would lose a line or have it twice, the result is
git's. A name defined twice after the merge is told and is a conflict.

The driver can be used alone: `l2 merge -p BASE OURS THEIRS` prints the merge; without `-p` it
is written into OURS. The exit status is 1 with conflicts, more than 128 when it failed.

## The commit that broke it

`l2 bisect GOOD [BAD] -- COMMAND` finds the first commit after GOOD at which COMMAND fails (BAD
is `HEAD` when it is left out). It is `git bisect` in a worktree of its own in `~/.cache/l2/bisect`:
your files, your index and your branch stay as they are, and the worktree is taken away at the
end, also after Ctrl-C.

```
$ l2 bisect v1 -- build/app --selftest
11 commits to look at, about 4 steps
good  3e6e565460  change 1
bad   5a9c357326  change 12
      exit status 1
skip  4e670600fe  change 6
      does not build: error[emission-unknown-word]: unknown word 'half'
...
7e35500194c1 is the first bad commit
```

Each commit is built first: with `l2 build` where there is a `project.sl` or a `build.sl`, with
`--build 'LINE'`, or not at all (`--no-build`). A commit that does not build, or where the command
exits with 125, is skipped. A COMMAND of one argument with spaces is a shell's line.

What decides can also be the speed:

| Option | Bad is |
|---|---|
| `--time GOOD [BAD] -- COMMAND` | COMMAND slower than at GOOD |
| `--bench FILE.sl GOOD [BAD]` | FILE, as it is now, slower when it is built at that commit (with the libraries it imports from there); `--flags=-O3` for the compiler |
| `--test PATTERN GOOD [BAD]` | in the L2 repository: a test of the corpus, or a suite (`test_NAME:PATTERN`), that fails |

GOOD and BAD are compared first. Runs of the two take turns, and the CPU times of each pair are
compared until the error is small; a commit is bad when it is slower by more than half of what BAD
is. When BAD is less than 3 % slower (`--threshold`), or the runs vary too much to tell, it says so
and stops. Where the kernel lets a program count its instructions (`kernel.perf_event_paranoid`
at 2 or less), those decide when they show the difference too. A `--bench` program that is byte for
byte one it has measured is not run again. At the end it says how much of the difference the
commit found is.

In the L2 repository a step is built with `./build.sh`; `--bench` builds only the compiler, from
its seed.

## Tests that pass only sometimes

`l2 test --stress` builds each test once and runs it 100 times (`--runs N`: N times),
one run after the other. What a test should not depend on is how fast it runs and which
of its threads comes first, so the runs differ in that: on all CPUs, on all CPUs
with others that count at the same time, on one CPU, and on one CPU under such a load.

```sh
$ l2 test --stress
SOMETIMES tests/race.sl: 2 of 100 runs failed; run 13, on all CPUs: its output differs
  line 1: expected 40000, got 31424
PASS tests/words.sl (100 runs)
1 passed every run, 1 did not
```

Of the first run that failed it shows why: the line that differs, or the exit code or signal
with the last lines of its output. A run that takes 50 times as long as the first one (and at least
10 seconds) is ended and counts as failed. The exit status is 0 when every run passed.

What luck does not find, `l2 test --order 1:50` looks for: each test with threads runs in 50 orders
of them, as with [`l2 db --order`](#going-back), which also goes back in the one that fails. Here
the output is compared with `NAME.expected` too:

```sh
$ l2 test --order 1:50 tests/race.sl
FAIL tests/race.sl
200
seed 3 of 50: line 1: expected 400, got 200
(to go back in it: l2 db --check-threads=order tests/race.sl, then record order 3 and run)
0 passed, 1 failed
```

A test with one thread runs once. And [`--check-threads`](compiler.md#data-races-and-the-order-of-locks)
names the loads and stores that nothing orders.

## A small program that still fails

A bug that shows in a large program is hard to look at and hard to report. `l2 reduce` cuts the
program down while it still fails in the same way, and prints what is left. Your file is not
changed.

```
$ l2 reduce big.sl --differs -O0 -O3
l2 reduce: with -O0 the program ends with status 0, with -O3 it prints something else
import hma.sl
word a
    match
        [ 0 ] =>
        [9223372036854775807] =>
        [ 1 ] =>
        [-7] =>
        [3] => 1
    end
end noinline
word main
    3 a puti
end
l2 reduce: 10234 tokens down to 35 in 410 runs, 39 seconds
```

What "fails" is, you say with one of these:

| Question | The smaller program must |
|---|---|
| `-- COMMAND` | make COMMAND end with status 0. It runs in the program's folder, where the file of that name is the one being tried; `{}` stands for its path. One argument with spaces is a shell's line |
| `--error CODE` | give this error (`error[CODE]`, or a part of the message of one without a code), with the same message and no other kind of error |
| `--crash` | end by the same signal in the same word. When it is the compiler that crashes only the signal is compared: `--fine-with` helps |
| `--hangs SECONDS` | work for more than SECONDS of CPU time, or wait for ever, in the same word. These are two reasons: a loop does not turn into a deadlock, and threads that wait for each other do not turn into one that waits |
| `--differs A B` | do something else when it is built with the options B than with A. It must do the same each time, and `--check-memory` and `--check-dstack` must find nothing |

COMMAND's status is the other way round than for `l2 bisect`: 0 means "still fails". So look for
the message, not only for a failure, or any broken program will do:

```
l2 reduce big.sl -- 'l2 run {} 2>&1 | grep -q "wrong total"'
```

For a bug of the compiler `--fine-with L2S` names one that does it right, such as the last good
version. What that one makes of the smaller program must not fail. `--compiler L2S` is the one with
the bug, when it is not the installed one. Other options (`-O3`, `-I DIR`) go to the compiler, and
what follows `--` to the program, but for a COMMAND.

It cuts whole parts first: the files the program imports are put in, then words get empty bodies,
then what is not used goes, then statements, blocks, lines, and at last tokens. Numbers, strings
and names get short at the end. `--pull` cuts the library's words too. The result does not depend on
`--jobs`, and Ctrl-C or `--time SECONDS` gives the smallest so far.

The whole program is run five times first. When it does not fail, or not each time, it says so
with the count. For what fails now and then `--tries N` tries each program up to N times.

**What a cut program may do.** A program with parts missing can do what the whole one never did:
delete a path that is now shorter, or send a signal to every process. So each one runs in a system
of its own (Linux's namespaces; it needs no rights). It can read all files. What it writes in its
folder and in `/tmp` stays in memory and is gone afterwards, and everything else cannot be written.
It sees only its own processes, and no network (`--network` allows that). It may take 1 GB of memory
(`--memory MB`) and four times the CPU time it takes at first (`--limit SECONDS`).

Some systems and containers refuse this to programs without rights. Then `l2 reduce` runs no
program, and no compiler for a program with code of compile time, and says why. `--error` goes on for
the others. `--unsafe` runs them all the same, in a folder of their own that has the files
the program imports and embeds; `--with PATH` puts more in it.

## Repeated code made a word

`l2 extract --repeated FILE` lists the code that is in FILE several times and would make
the program shorter as a word (the lint [`repeated`](reference/compilation.md)). With a
number and a name it shows the change, and says whether the words it touches do what they
did:

```
$ l2 extract --repeated shop.sl
1. 21 tokens that are here 3 times: a word `[*, any | a] -> [* | a]` saves 25
     shop.sl:6:18  x y > if x 3 * y 5 * + dup 9 < if drop 9 end dup 100 > if drop 100 end else 0 end
     shop.sl:13:9
     shop.sl:24:9
$ l2 extract --repeated shop.sl 1 cost
3 places in shop.sl

+ #cost [*, int | y:int] -> [* | int]
+ word cost
...
-         x 3 * y 5 * + dup 9 < if drop 9 end dup 100 > if drop 100 end 7 +
+         x y cost 7 +
...

same code: area, price, third compile to what they were, with cost inlined
```

Nothing is written without `--write`. Code that is all of the body of a word there is
becomes a call of that word, without a name. `l2 extract FILE LINES NAME` does the same for
any code of FILE (`12`, `12-15`, or `12:5-14:20` with columns). Only FILE is changed: what
is alike in the files it imports is counted, since a word can be used only where its file
is imported.

The answers, for each word that changed:

- **same code**: both texts were compiled with `-O3` (then `-O1`), the new word inlined, and
  the word's assembly is the same. So is what it does, for every input.
- **no difference found**: the code is another, and [`l2 fuzz --same`](reference/fuzz.md)
  gave the word and its old text the same inputs for a few seconds (`--time S`, all words
  together). They left the same values, memory, output and globals. A global that cannot be
  compared, since it changes by itself, is named.
- **different**: they do not do the same; an input that shows it is printed, and `--write`
  writes nothing.
- **not checked**, and why: a plain `ptr` among the inputs, a word that writes files or
  starts programs, one that fails with every input the fuzzer can make, or a file that
  does not compile by itself (`--program FILE` names the program that imports it).

A call takes a little time where the code was before. `--inline` makes the new word
`inline`, and the program is as fast as it was.

`l2 extract --check OLD NEW` gives the answers for any two texts of a file, however they
came to differ (`--at FILE`: what they import is found from there). The exit status is 0
when all is as before, 1 when a word does something else, 2 when that could not be checked
for each word.

## Search and replace by structure

`l2 rewrite PATTERN REPLACEMENT` replaces code by its tokens in every `*.sl` file under the
working directory (or in the files and directories named). It shows a diff; `--write` changes
the files:

```
$ l2 rewrite 'if $$a else $$b end' 'not if $$b else $$a end' src/size.sl
--- src/size.sl
+++ src/size.sl
@@ -1,8 +1,8 @@
 word size-text
-    dup 1024 < if
+    dup 1024 < not if
+        1024 / puti "K" puts
+    else
         # (small)
         puti
-    else
-        1024 / puti "K" puts
     end
 end
1 place in 1 file; --write changes it
```

A pattern is L2 code. Its tokens match whatever is between them: spaces, line breaks,
comments. Its holes match what is not said:

| Hole | Matches |
|---|---|
| `$x` | one token: a word, a number, a string; no word that opens, parts or ends a block |
| `$x:int` | one of a kind: `int float number string char literal ident` (`any`: as `$x`) |
| `$$body` | any number of whole nodes, as few as fit: tokens, blocks with their `end`, `( ... )` |
| `$x!`, `p.$f@` | a part of a word |
| `$_`, `$$_` | the same without a name |
| `\$x` | the word `$x` itself |

The same name twice is the same tokens twice: `'$x 1 + $x!'` finds `n 1 + n!`, not
`n 1 + k!`. Nothing inside a string, a comment, a backtick's text or an `:asm` word is matched,
nor the name a definition defines. A pattern whose blocks are whole matches only whole blocks:
`if $$a end` is not the end of an `elif` chain.

- What a hole matched is put in as it stands. The comments and line breaks between the tokens
  stay where they were; a comment whose place is gone follows the replacement.
- A file that was formatted (`l2 fmt`) is formatted after it; another keeps its layout.
- A line break in the replacement is one in the result. `''` removes the place, and its line
  when nothing else is on it.
- Places inside the holes of another are replaced too, with it.

| Option | Does |
|---|---|
| `--write` | writes the files |
| `-i` | shows each place and asks: `y`, `n`, `a` (this and all that follow), `q` (no more); then writes |
| `--in WORD` | only in the definition of WORD |
| `--files` | prints only the names of the files |
| `--check` | compiles the changed files, and warns where the stack effect of the pattern and the replacement, or of a definition, is another. With `--write` nothing stays written when a file does not compile any more |
| `--opener WORD` | WORD opens a block (one your code made a block opener in another file) |

`l2 find PATTERN` only searches: `FILE:LINE:COLUMN: LINE` for each place. Both exit with 0 when
there are places, 1 when there are none, 2 for an error, as `grep` does. In lev it is
[`:rewrite`](#lev-the-editor).

Two others change code by its tokens. The [rewrite rules](reference/compile_time_api.md#rewrites)
of compile-time code work while a program compiles, each time, and leave its source as it is;
their patterns are lists of tokens with the same kinds of holes (`$x:int`; `$*x` for several
tokens, which need not be whole nodes). `l2 migrate` (`tools/migrate/main.sl`) has the changes the
language itself made necessary, each a rule written in L2, for what a pattern cannot decide.

### Changes of the language: `l2 migrate`

One run writes a program as the language is today, whatever changed since it was written:

```sh
l2 migrate .            # each change, FILE:LINE:COLUMN; nothing is written
l2 migrate --diff .     # as a diff
l2 migrate --write .    # written
```

Each change is a rule (`--list-rules`), and each rule reads what the one before it left. `--rule NAME`
runs only that one (again for more). What a rule cannot decide it lists and leaves. Give all files of
the program at once: some rules look a name up in the file that defines it. The rules `elif`,
`with`, `upto`, `range`, `short`, `else-if`, `add`, `is` and `errors` run only when they are named:
`elif` needs an l2s from before that change, and `errors` is for one run only.

### A word that can fail leaves an error on top

A word of the library that can fail leaves its values and, on top of them, an error: an `Err`, 0 when
all went well. Before, it left a negative number in the place of a value, a flag, or how many bytes
it had written. See [Errors](tutorials/errors.md).

The rule is `errors`: `l2 migrate --rule errors --write .`. Run it once: it cannot see whether the
code after a `file_read` is of before or after. It writes anew what it knows right after a call:

| Was | Is |
|---|---|
| `open_file dup 0 < if ret end` | `open_file ?ret` |
| `open_file let fd in fd 0 < if` | `open_file let fd err in err if` |
| `file_write 0 < if` | `file_write if` |
| `file_read if`, `file_read not if` | `file_read 0 == if`, `file_read if` |
| `close drop` | `close ignore` |
| `fd:Fd\|Errno` | `fd:Fd\|Err` |

It lists the other calls for you to look at. Then give the words of your own that can fail an
`err:Err` as their last result: the compiler tells each `?ret` in a word that has none. Two things it
does not tell: a count of bytes that was compared, `write_all n ==`, is `write_all 0 ==` now, and
the flag of `file_read` that was kept in a local has turned round.

### `path_join` always joins

`"/usr" "/tools" path_join` was `/tools`: an absolute second path stood for itself. It is
`/usr/tools` now. No rule can tell which one a program means, so look at each `path_join` whose
second part is not a text in the code. Where it is a path that someone gives (an argument, an
import, a line of a configuration), write `path_from`: it takes an absolute path as it is and joins
any other.

### `c@` and `c!` are `u8@` and `u8!`

The words that read and write a byte are called `u8@` and `u8!`, as `u16@` and `u32@` are. The old
names, which are gone, were a trap: in a block with a local `c`, `c!` sets the local and writes no byte.

The rule is `bytes`: `l2 migrate --rule bytes --write .` runs only this one. A directory stands for its `.sl` and `.md` files; any other file with L2 in it (a C program that
calls `l2_eval`, an editor's file) is named itself.

- `c@` is always the byte. `c!` stays where a local `c` is in scope: a `let` block's, one before a
  library block's `in` (`sq-each name:str c:int in`), one in a pattern (`[Circle c] =>`). An old `with`
  block's `c` and a `for` loop's index have no `c!`, so there it is the byte too.
- Strings with L2 code are read as code, and comments, Markdown text and code blocks change too.
  A text that only looks like code (`"the key c!"`) changes with them: read `--diff` for the strings.
  The text of an `:asm` body stays. So do the names in a file that defines `c@` or `c!` itself.
- The layout stays, and comments below each other stay in their column.
- A `c!` that sets a local, where the compiler has fewer warnings with a byte store in its place, is
  listed: it is a mistake that was there before.
- What cannot be decided is listed and left: a `c!` in a piece of code whose `c` is named elsewhere.
- A second run changes nothing. The exit status is 0 when there is nothing to do, 1 when something
  would change, 2 when something is listed for you to decide.

### `da_set` is `da_set_at`: the value comes last

Every word that stores something at a place takes the object, the place and the value, in this order.
Ten words had it otherwise. They have new names, so that an old call is an error and stores nothing
in a wrong place:

| Before | Now |
|---|---|
| `da_set` `[*, arr, x \| i]` | `da_set_at` `[*, arr, i \| x]` |
| `arr_set` `[*, arr, x \| i]` | `arr_set_at` `[*, arr, i \| x]` |
| `NAME.set` of a `Vec` or a `Soa` `[*, v, x \| i]` | `NAME.set_at` `[*, v, i \| x]` |
| `v2f_set`, `v4f_set`, `v2i_set`, `v4i_set`, `v16b_set` `[*, v, x \| i]` | `v2f_set_lane`, ... `[*, v, i \| x]` |
| `arr_item_ptr` `[*, i \| arr]` | `arr_addr` `[*, arr \| i]` |
| `dq_set`, `NAME.set` of a `Queue` | `dq_set_at`, `NAME.set_at`: the same order as before |

The rule is `order`.

- Where each of the last two inputs only reads (numbers, constants, locals, globals, fields,
  fetches, arithmetic, `da_get`) they change places: `a 5 i 1 + da_set` is `a i 1 + 5 da_set_at`. A
  `swap` or `rot` before the call goes or changes. Else a `swap` is put in: `a x foo i swap
  da_set_at`. With `--swaps` that is done everywhere and nothing changes places.
- A program does the same after it. With `-O2` a `swap` costs nothing.
- Give all files of the program: `NAME.set` is known by its `make NAME Vec(int)`. The `set` of a `Map`
  stays, a key is no index.
- `&da_set` is listed and left: the word that calls it passes the inputs in the old order.
- Strings, comments and Markdown are read as for the rule `bytes`. A call in backticks in a Markdown
  text, or in a string that is no whole word, is listed and left when its inputs are none of the above.

### The library's folders

The modules of `stdlib/` that belong together are in folders now, and `libs/` is gone:

| Before | Now |
|---|---|
| `import core.sl`, `mem.sl`, `io.sl`, `linux.sl`, `control.sl` | `import core/core.sl`, ... |
| `import enum.sl`, `quot.sl`, `is.sl`, `short_circuit.sl`, `gvars.sl`, `template.sl` and others that add to the language | `import lang/enum.sl`, ... |
| `import sqlite.sl`, `sqlite_write.sl` | `import sqlite/sqlite.sl`, `sqlite/write.sl` |
| `import libs/tui.sl`, `libs/vt.sl` | `import tui/tui.sl`, `tui/vt.sl` |
| `import libs/http_server.sl`, `libs/web.sl`, `libs/live_web.sl` | `import web/server.sl`, `web/routes.sl`, `web/live_pages.sl` |
| `import libs/bpf.sl` | `import bpf/bpf.sl` |
| `import libs/mux_api.sl` in a configuration of `l2 mux` | `import tools/mux/api.sl` |

The rule is `folders`: `l2 migrate --rule folders --write .` changes the imports, in Markdown texts too.
A file of your own with such a name, beside the one that imports it, is meant as before. The compiler
helps with one that was forgotten: `did you mean 'lang/enum.sl'?`.

### Asking a container takes it, changing it keeps it

A word that only asks a container takes it off the stack, as `da_get` and `da_len` always did. One
that changes a container leaves it, as `da_push` does. A store at a place (`da_set_at`) leaves nothing,
like `!`. The words that had it otherwise have new names, so that an old call is an error and does
nothing wrong in silence:

| Before | Now |
|---|---|
| `hm_get`, `sm_get`, `smap_get` `[*, m:any \| key:any] -> [*, m:ptr, value:any \| found:bool]` | `hm_find`, `sm_find`, `smap_find` `[*, m:any \| key:any] -> [*, value:any \| found:bool]` |
| `hm_has?`, `sm_has?`, `smap_has?`, `iset_has?`, `sset_has?` `-> [*, m \| bool]` | `hm_contains?`, ... `-> [* \| bool]` |
| `sset_find`, `intern_find` | `sset_slot`, `intern_id` |
| `NAME.get` of a `Map` or `StrMap`, `NAME.has?` of these and a `Set` | `NAME.find`, `NAME.contains?` |
| `bitset_set`, `bitset_clear`, `bitset_flip` `[*, bs:ptr \| i:int] -> [*]` | `bitset_add`, `bitset_remove`, `bitset_toggle` `[*, bs:ptr \| i:int] -> [* \| bs:ptr]` |
| `ring_push`, `ring_clear` | `ring_add`, `ring_reset` |
| `strs_clear`, `strs_remove`, `strs_take` | `strs_reset`, `strs_remove_at`, `strs_take_at` |
| `bitset_has?`, `strlist_has?` | `bitset_contains?`, `strlist_contains?`: the same effect as before |

The rule is `containers`. It needs an l2s, which says what each word takes and leaves.

- What dropped the container after the call goes: `m k smap_has? nip if` is `m k smap_contains? if`,
  `m k hm_get rot drop` is `m k hm_find`. In each branch of an `if` too: `if nip ret end 2drop` is
  `if ret end drop`, and `if nip else 2drop -1 end` is `not if drop -1 end`.
- Where the container is used later, a `dup` before the key keeps it: `m dup k hm_find`. A first name
  of a `let` that only held it goes: `m k hm_get let m v found in` is `m k hm_find let v found in`.
- After a word that changes, a `drop` is put in, or a `dup` before the call goes:
  `b dup 3 bitset_set` is `b 3 bitset_add`, and `b 3 bitset_set b 4 bitset_set` is
  `b 3 bitset_add 4 bitset_add drop`.
- Give all files of the program: `NAME.get` is known by its `make NAME Map(int int)`.
- Listed and left: `&hm_get`, a `NAME.get` whose `make` is in none of the files, and a call in a text
  whose container or key is not in it. A name alone in a comment or a text is renamed.

### `with` blocks as `let` blocks, and loops with a name

The language had a second block with names, `with`, and a second counted loop, `upto`. Three rules
write them as `let` and `for`: `l2 migrate --rule with --rule upto --rule range --write .` runs only
these.

`with` writes each `with` block as a `let` block. A name in it is then its value, `x!` sets it and
`&x` is its address:

| Before | After |
|---|---|
| `x @` | `x` |
| `V x swap !`, `x V !` | `V x!` |
| `V x swap +!` | `V x + x!` |
| `x V +!` | `x V + x!` |
| any other `x` | `&x` |

- `V` is code that makes one value and takes none from before it. The compiler says what each word
  takes and leaves (`l2s --emit-effects`); where that is not known the name becomes `&x`, which does
  what `x` did. A program of several files: give them all, so that it knows their words.
- `x V +!` stays an add through the address (`&x V +!`) where the address of `x` is used elsewhere in
  the block: V could change x.
- A name `x` gets another (`x_`) when a word `x!` is used in the block, or one is defined that the
  store would hide.
- The copies of a quotation, `q( a b | ... )`, change in the same way: they were addresses too. In new
  code `a @` in a quotation reads through the address that `a` is, so without `--rule with` they change
  only where a `with` block shows that the code is old.

`upto` and `range` name the index of a loop that pushed it: `n upto let i in ... end end` is
`n for i in ... end`, `n upto drop ... end` is `n for ... end`, and any other body starts with the new
name: `n upto puti end` is `n for i in i puti end`. `lo hi range ... end` is `lo hi range i in ... end`
in the same way.

Strings with L2 code, the strings in those and Markdown's blocks marked `l2` are read too; comments are
not. Listed and left: a block whose end is not in the text, one whose name a backtick quotation in it
uses, an `upto` or `range` whose body reads the return stack, and what is left of the old forms in a
string (a text put together from pieces, a list of words).

### `if ... else 0 end` as `and-if`

`l2 migrate --rule short --write .` writes conditions with
[`and-if` and `or-if`](reference/control.md#and-if-and-or-if), which works the same and makes the
same code:

| Before | After |
|---|---|
| `A if B else 0 end` | `A and-if B end` |
| `A if 1 else B end` | `A or-if B end` |

- It changes only conditions: what follows only asks whether they are 0 (`if`, `do`, `not`, `and`,
  `or`, `0 ==`), or B leaves a flag (a comparison, a name that ends in `?`, a word whose effect
  names its one result `flag`). `n if n 1 - else 0 end` is a value and stays. `-v` lists what stays.
- A file that changes gets `import lang/short_circuit.sl`. One that defines `if`, `end` or `swap` itself,
  or uses core/control.sl, stays as it is.

### `else A if B end end` as `elif`

`l2 migrate --rule else-if --write .` writes what the warning `else-if` tells: `else A if B end end`
is `elif A if B end` when nothing follows the inner `if` and A has none in it. After the rule `short`
there are many: a condition that was an `if` itself is an `and-if` now. It runs only when it is named,
and an `if` on a later line than its `else` stays.

### `V x+!` for `x V + x!`

The rule `add` runs only when it is named, after `with` when both are:
`l2 migrate --rule add --write .`

| Before | After |
|---|---|
| `x V + x!`, `V x + x!` | `V x+!` |
| `x 3 - x!` | `-3 x+!` |
| `p.f@ V + p.f!` | `V p.f+!` |
| `s.ptr 2 + s.ptr!` (`s:str`) | `2 s.ptr+!` |
| `x A + 1 + x!` | `A 1 + x+!` |
| `G @ V + G!`, `V G @ + G!`, `G @ 3 - G!` | `V G+!`, `V G+!`, `-3 G+!` |

- `x` is a `let` name, `p.f` a field of the struct in one that says its kind. `V` is code that makes
  one value and takes none, as for the rule `with`. `G` is a global that has a word `G+!` (lang/gvars.sl).
- For a field, a global, and where the address of `x` is taken, `V` may only have names, constants, numbers and
  words that compute: another word could change `x` before the sum is stored. Such a place is listed and left.
- `x V - x!` with another `V` than a number stays.
- Strings with L2 code and Markdown's `l2` blocks change too, and comments stay in their column.

### One `foreach`

| Before | After |
|---|---|
| `xs da_foreach ... end` | `xs as List foreach ... end` |
| `names strlist_foreach ... end` | `names as List(str) foreach ... end` |
| `g foreach_gen ... end` | `g dup as Gen foreach ... end` (`foreach` takes the generator) |
| `v Points.foreach ... end` | `v as Points foreach ... end` |

The rule is `foreach`. The `as TYPE` can go where the compiler knows the type: after `let xs:List(int) in`, or when the
word's effect says it.

### `V is? [A | B]` for a chain of comparisons

The rule `is` runs only when it is named: `l2 migrate --rule is --write .`

| Before | After |
|---|---|
| `c ' ' == c '\t' == or` | `c is? [' ' \| '\t']` |
| `c 'a' >= c 'z' <= and c '_' == or` | `c is? ['a'..'z' \| '_']` |
| `dup 1 == over 2 == or swap 3 == or` | `is? [1 \| 2 \| 3]` |
| `a n "if" streq a n "for" streq or` | `a n is? ["if" \| "for"]` |

- The value is a `let` name, a field of one (`p.x@`) or a `dup`. Another value would be computed once
  where it was computed often, so its chain stays.
- An element is a number, a character, a constant's name or a local.
- `import lang/is.sl` is put after the file's last import. A file that does not import `stdlib.sl` stays.
- A chain with a comment in it is listed and left.
- `immediate` and `compile-only` words stay: a range is one `u<`, an `:asm` word, which compile-time code runs
  slower than `>=` and `<=`. So does a file with a word `is?` of its own.

## The REPL

`l2 repl` (or `l2s --repl`) is an interactive prompt on the eval
runtime: `--repl FILE` loads FILE first. Definitions (`word`, `:asm`, `extern`,
`macro`, `struct`, ...) and imports extend the session; any other line runs at once,
and its values stay on the stack. A definition or block goes on over several lines
until it is closed (or end a line with `\`). A line of comment belongs to the definition typed
after it, as its documentation (`:doc`). The commands:

| Command | Does |
|---|---|
| `:stack`, `:clear` | show the data stack (`<N> ...`); empty it, keeping the definitions |
| `:autostack [on\|off]` | show the stack after each line run, when it is not empty (`L2_REPL_STACK=1` starts with it on) |
| `:words [filter]` | the defined words, those containing the filter |
| `:type`, `:doc`, `:effect`, `:asm WORD` | a word's definition, documentation comment, stack effect, assembly |
| `:call WORD` | run a word |
| `:find EXAMPLE` | the words, of the library and the session, that do what the example says: `:find 3 4 -> 7` ([more](reference/find.md)) |
| `:show`, `:load FILE`, `:reset` | the session's source; a file added to it; a fresh session |
| `:mark [NAME]`, `:forget [NAME]`, `:marks` | remember the session as it is; go back to that; list the marks (see below) |
| `:save FILE`, `:open FILE` | the session to a file; go on with one (see below) |
| `:build FILE [WORD]` | a program of the session that runs WORD (`main`) |
| `:edit [FILE]`, `:seteditor [CMD]` | edit the session (or FILE) in `$EDITOR` and reload it; set the editor |
| `:attach PID`, `:detach` | definitions go to the running program of that id, built with `--live` (see below); they are the session's again |
| `:help`, `:quit` (`:q`) | the commands; leave |

The stack has a value as its kind says, when the compiler knows it: the address of a struct
or a variant as what is there (`Point(x: 1, y: 2)`, `Shape.rect(w: 3, h: 4)`, three deep), an
enum's or bits type's name, a float, a `str` as its text in the place of its two cells. Its
type stands behind it, where the text does not begin with that. A word whose effect gives no kinds has those found in its code:

```
l2> import lang/enum.sl
l2> enum Color red green blue end
l2> struct Point field x i32 field y i32 field c Color end
l2> Point.size alloc as Point
l2> dup 3 Point.x! dup Color.blue Point.c!
l2> Color.green "hi" 7
l2> :stack
<5> Point(x: 3, y: 0, c: Color.blue) Color.green "hi":str 7:int
```

On a terminal the line is edited in place (`stdlib/linedit.sl`): the arrows, Home and End, Ctrl-A/E, Ctrl-B/F, Alt-B/F, Ctrl-K/U/W, Ctrl-L,
Ctrl-C (drop the line) and Ctrl-D (at an empty line, leave). Up and Down go through
the history, kept in `TEMP_DIR/repl_history` (`build/` by default, its last 1000
lines), and Tab completes a word's name.

`:mark` remembers the session, `:forget` goes back to it:

```
l2> word area dup * end
l2> :mark
[repl] mark 1 set; :forget goes back to it
l2> word area dup * 3 * end
l2> import json.sl
l2> 5 area
l2> :forget
[repl] back at mark 1: 1 definition, 1 import forgotten
l2> 5 area puti cr
25
```

- Everything in the session is as it was at the mark: definitions (a word defined again
  is the old one), imports, kinds, rules, the data stack, and the values of globals and
  of all other memory. What the forgotten part took is given back.
- The mark goes too: `:mark` again before the next try. A mark without a name is called
  by its number. `:forget NAME` goes back past the newer marks, which are dropped; a name
  is used by one mark at a time.
- The history, `:autostack`, `:seteditor` and `:attach` stay as they are now. `:clear`
  empties only the stack and keeps the marks. `:reset` and an edit of the session with
  `:edit` start the session again without them. `:quit` ends it at once, whatever is marked.
- What left the session does not come back: files written, text printed, what a program
  got by `:attach` or through a socket, memory shared with other processes, processes
  started. A file opened before the mark is open again, but reads on from where the
  forgotten part had got to.

At each mark a process waits with the session as it was, so a mark costs the memory that
changes after it, half a MB or more. In a program that evals text, `l2_words_mark` and
`l2_words_forget` (`bindings/l2.h`) take back definitions only, not values.

### Saved sessions

`:save FILE` writes the session to a file, and `l2 repl FILE` or `:open FILE` goes on with it,
later or on another machine:

```
l2> import json.sl
l2> word area dup * end
l2> 5 area
l2> :save work.l2i
[repl] saved to work.l2i (6.3 MB): 1 definition, 1 import, 1 value on the stack
l2> :quit
$ l2 repl work.l2i
[repl] the saved session goes on: 1 definition, 1 import, 1 value on the stack
l2> puti cr
25
```

The file is an image of l2s's memory, so nothing is compiled or run again and every address is
the same: definitions, imports, kinds, rules, the stack, the globals and all memory they point
to. It takes about 2 MB, and what the imports and the heap take; saving and opening take some
hundredths of a second.

- **An image is code.** Open only files you trust, as you run only programs you trust. l2s opens
  one only when it is told to (`:open`, or the file named on the command line; a name ending
  in `.sl` is always a source). The checksum finds damage, not malice.
- **It holds everything** the session does: all that was typed or loaded, with comments, the
  history, what the variables hold. The environment is not in it, but texts the session took from
  it are. The file is readable by you alone (mode 0600): think before giving it away.
- Only the same build of l2s opens it: after an update of L2 it is refused, so keep what
  should last as source (`:show`).
- Not in the file, and `:save` says so: the marks (they stay in the running session), open files
  and sockets (their numbers stay taken, so that using one fails with EBADF and does not reach
  another file), programs the session started, the program of `:attach`. Memory shared with
  other processes becomes the session's own. The arguments, the environment and the working
  directory are those of the l2s that opens it, as are the standard library's directory (for
  imports from then on) and the terminal's settings.
- `:open` ends the running session with its marks, as `:reset` does; a file that is damaged or
  another build's is refused first and the session stays. `:reset` in an opened session starts
  an empty one.

`:build FILE [WORD]` makes a program of the session as it is. It starts at WORD (`main` when none
is given), which finds the stack and all values as they were, so what took long to load or compute
is there at once:

```
l2> import lang/gvars.sl
l2> import str.sl
l2> global table
l2> 1000 8 * alloc table!
l2> 1000 for i in table @ i 8 * + i i * ! end
l2> word main argv 8 + @ dup strlen parse_int drop 8 * table @ + @ puti cr 0 end
l2> :build squares
[repl] built squares (10.5 MB): it starts at main
$ ./squares 12
144
```

- A word that WORD calls, itself or through others, and that is not defined is told when the
  program is built.
- It has its own arguments, environment and exit status (what WORD leaves on the stack, else 0).
- It carries l2s (5 MB) and runs as compile-time code does: C functions cannot be called. `l2 build`
  makes the small and fast program from source.
- It is meant to be given to others: the history, lines that defined nothing, and the directories
  of this machine are not in it. The definitions are, with their source and comments, and so are the
  values and the texts of strings typed: no program with a password in a variable is one to give away.

Saving needs `/proc`. It works on any Linux; from 6.7 on it is faster.

## Changing a program while it runs

A development build with `--live` takes new definitions of its words while it runs:

```bash
l2s --live app.sl -o app && ./app &
l2 live                 # the programs that run: PID and command
l2 live PID app.sl      # app.sl's words as they are now, into it
```

Three clients send definitions: `l2 live PID FILE` a file, the REPL's `:attach PID`
what is typed, and lev's `:patch` the definition at the cursor (`:attach PID` first,
when more than one runs). A text is taken whole or not at all, and the answer says
what was replaced or, with its place, what is wrong.

- A call of a replaced word runs the new code from then on; one that is running
  ends in the old. `main`'s loop therefore stays as it is: change the words it calls.
- Globals keep their values. New words, globals, constants and imports can be sent too;
  a constant given another value counts only for the words sent with it or after it.
- Refused: a word with another stack effect, a struct laid out otherwise, a word that
  is not of the program's own files (the stdlib's). Those need a new build.
- A word that was `inline` keeps its old code where it was copied (a warning says so).

The program listens on the socket `$XDG_RUNTIME_DIR/l2-live-PID`. Only its own user
can open it (mode 0600), and it asks the kernel who connected: any other user's
process is refused, root's too. Whoever may send definitions runs code in the program,
so `--live` is for development; a build without it has none of this. When
`XDG_RUNTIME_DIR` is unset or others may write there, the program says so and runs
without. A program ended by a signal or by `exit_process` leaves the socket's file,
which `l2 live` removes, as `l2 run` does now and then.

`--live` implies `--word-table --no-dce --no-auto-inline`, adds the compiler's library
(4 MB) and a jump to each call. It does not go with `-O2`, `-O3`, `--strip`,
`--coverage`, `--profile`, `--leak-check` or a library.

`flags "--live"` in a file does the same as the option.

### A web application: `l2 run --debug`

```bash
l2 run --debug                  # the project; or: l2 run --debug app.sl
l2 run --debug -- 0.0.0.0 80    # with arguments of the program
```

A program that serves with `stdlib/web/server.sl` then watches the files it was made from. What is saved is
compiled into the running program, as above, and every browser that shows one of its pages fetches it again:
with `web/live_pages.sl` only what is different changes, and what is typed, opened and scrolled stays. Nothing is
started again, so who is logged in stays so too. What is wrong in a file is shown over the page and in the
terminal, and the words from before go on working until it is right. A file that a word has by `embed`, as a
style, counts too.

What a running program cannot take (a struct with another field, a word with another effect) builds the program
anew beside it; then it starts again in its place, with the same arguments. When that build fails, the old one goes on.

The build is unoptimized, serves in one process (`http_run_workers` too), and no browser keeps its answers. All
of this is in `stdlib/web/debug_pages.sl`, which other builds have nothing of.

## The debugger, `l2db`

`l2db` (`tools/db/main.sl`, `l2 db`) is a debugger written in L2, on ptrace and
`stdlib/elf.sl` (the program's symbols, DWARF line table, locals and types): breakpoints on words, macros
and lines, `run`, `continue`, `step` (into macros and words that have lines), `next` (over
the macros and the words called, and through the lines of words inlined from other files),
`until`, `finish`, `stepi`, `where` (the words on the native stack and the macros in them), `stack` and `rstack` as the REPL shows them,
`regs`, `x ADDR [N]`, `list`. An empty line repeats a step or `continue`; `help` lists
the commands. `l2 db` builds with `--debug -O0` (`--debug` alone is the same: it
optimizes nothing).

At the end of its input l2db ends as with `quit`, once the program that a `continue` runs has
stopped. SIGTERM and SIGHUP end it at any time, with the program it started; one it was
attached to runs on. SIGINT stops the program that runs, as Ctrl-C does.

```
$ l2 db prog.sl
(l2db) break sq
Breakpoint 1 at 0x40018d: sq, prog.sl:4
(l2db) run
Breakpoint 1, sq at prog.sl:4
4           dup *
(l2db) stack
<1> 7
(l2db) where
#0  sq at prog.sl:4
#1  main at prog.sl:15
#2  _start
(l2db) finish
Run till exit
main at prog.sl:15
15          7 sq puti cr
```

`locals` shows what the code sees by its name: `let` locals and the index of a
named `for`. A value is written by its type, as `derive show` and `print_any` do: the address of
a struct as `Point(x: 12, y: -7)` (three deep), of a variant as its case, `Color.red`,
`Perm.r|Perm.w`, a `char*` or a pointer with its length as a text;
`Point(nil)`, `Point(<cannot read 0x10>)` for an address with nothing there. A length is known by
its name: `len`, `n`, `name_len` or `name_n` beside `name`. The text is shown when there is one, and
`print name 0 +` is the address. `frame N` looks at the caller N of `where`, whose
locals they are then. `print EXPR` computes L2's words on a copy of the program's data
stack (nothing in the program changes): locals, `&x` (the address of the local `x`'s cell),
`p.x@` on one that has a struct's address, globals, numbers, texts, loads, arithmetic, comparisons and shuffles. `watch EXPR` prints
it at each stop. `break PLACE if EXPR` stops only when it is not 0, `until LINE` runs to a
line:

```
(l2db) break prog.sl:12 if i 3 == p.x@ 10 > and
(l2db) locals
i = 3
p = Point(x: 12, y: -7)
c = Color.red
(l2db) print p.y@ i *
-21
```

A program with threads stops as a whole. The stop is told of the thread that caused it
(`[thread 3] Breakpoint 1, ...`), whose stacks and locals are the ones shown; `threads`
lists them all with where each is, and `thread N` looks at another. A step moves the one
thread, and the others only while it waits in a system call.

### A program that runs

`l2 db --attach PID` (`l2db --attach PID`, or `attach PID` at its prompt) stops a running
L2 program where it is; `detach`, `quit`, the end of the input or of l2db itself take the
breakpoints out and leave it running, its system calls and signals undisturbed:

```
$ l2 db --attach $(pgrep server)
Attached to 48213, /home/me/server (3 threads), stopped in
#0  syscall3 at /home/me/l2/stdlib/core/linux.sl:127
#1  syscall.read at /home/me/l2/stdlib/core/linux.sl:150
#2  serve at server.sl:28
#3  main at server.sl:42
#4  _start
127         syscall
(l2db) break tick
Breakpoint 1 at 0x401b9f: tick, server.sl:9
(l2db) continue
[thread 2] Breakpoint 1, tick at server.sl:9
9           let k in
(l2db) detach
Detached from 48213: it runs on
```

A program built without `--debug` has only its words' names (at `-O3` those that were not
inlined): `break WORD`, `where`, the stacks and `threads` work with them. l2db reads the
program that runs, not the file at its path, and says when that was built again since, or
when a source file is newer than it. It says too why a program cannot be attached to: it
is another user's, a debugger has it already, it is no L2 program. Many systems let a
process be traced only by the one that started it (`kernel.yama.ptrace_scope` is 1):
start it under l2db, run l2db as root, or let the program allow it for itself with
`0x59616d61 -1 0 0 0 syscall.prctl drop` (PR_SET_PTRACER, any process).
`sudo sysctl kernel.yama.ptrace_scope=0` allows it until the next boot, but for all
programs: each may then read the memory of the others of its user.

A process the program forks runs on without the debugger.

### A program that crashed

`l2 db --core FILE [PROGRAM]` shows a program as it was when it crashed, from the core file the
kernel wrote: why it ended, where, the stacks, locals, memory and all threads:

```
$ ulimit -c unlimited
$ ./server
Segmentation fault (core dumped)
$ l2 db --core core.48213
Core file of process 48213: ./server (4 threads)
Ended by SIGSEGV: address 0x10, where nothing is mapped
handle at server.sl:31
31              req.path@ route
(l2db) locals
req = Req(<cannot read 0x10>)
(l2db) threads
  1  48213  threads.sl:__thread_wait
  2  48214  sleep_ns
* 3  48215  handle at server.sl:31
```

The commands that look work as on a live program (`where`, `frame`, `locals`, `print`, `watch`, `stack`,
`rstack`, `regs`, `x`, `list`, `threads`, `thread`); those that would run it say why they cannot. `run`
starts the program anew with the arguments it had, and `kill`, `record`, `run` lets you go back
from the crash. `core FILE [PROGRAM]` does the same at the prompt.

A core file has the memory, not the code or the lines: those come from the program. Without
PROGRAM it is the one the core file names. l2db compares where it starts, its parts and the first page of
its code with what the core file has of them, and refuses another program or one that was built
differently since. A program built with `--debug` has a [build id](compiler.md#debug-information), which
tells every change. In one without it a change that leaves all of those as they were is not seen; when the
program is newer than the core file, l2db says that. So keep the program with its core file, or build it
from the same source. Build with `--debug` for lines and locals; without it there are the words' names.

**Getting a core file.** Most shells turn them off: `ulimit -c unlimited` turns them on for what is
started from that shell. Where they go is in `/proc/sys/kernel/core_pattern`:

| It says | The core file |
|---|---|
| `core`, or a name with `%p` | in the directory the program was in, often with the process's number: `core.48213` |
| `/some/path/...` | there |
| `\|/usr/lib/systemd/systemd-coredump ...` | systemd has it: `coredumpctl list`, then `coredumpctl dump PID -o core` |
| `\|...` another program | that program has it (Ubuntu's apport: `/var/crash`, `apport-unpack`) |

`l2 db --core` without a FILE says which it is on your machine. A program of another user's or a setuid
one leaves none. `gcore [FILE]` in l2db writes a core file of the program it has stopped, also one
attached to, which then runs on; gdb reads those files too. Memory the program never touched is
left out, so 16 GB reserved and hardly used take some KB. A core file has all that was in memory,
passwords and keys too: think before you send one to somebody.

### When a system call fails

A file that is not there, a full disk, no memory left: what a program does then is seldom tried.
`l2 db --fail FILE [ARGS]` tries it. The program runs once as it is, and the system calls its `main`
makes are counted; then it runs again and again, each time with one of them not done but failing
(`ENOENT`, `ENOSPC`, `ENOMEM`, `EINTR`, ...), or done by half, as a read from a pipe or a write to a
full disk may be. Told are the runs that crash, that do not end, and that end with exit code 0 as if
nothing had been:

```
$ l2 db --fail save.sl
1:ENOMEM  mmap fails with ENOMEM, in page (save.sl:7)
    crashes (SIGSEGV) in main (save.sl:23)
3:short  write on fd 3 does only half, in once (save.sl:11)
    exit code 0, but what was not written is lost

12 system calls that can fail, 19 failures tried, 2 not handled
(one again, with what it writes: l2 db --fail N:ERROR ...)
```

A program does well when it ends with another exit code, says something on stderr, tries the call
again, or writes what it writes anyway. `l2 db --fail 1:ENOMEM save.sl` runs that one again and
shows its output. The exit status is 1 when something was found.

- `--save` writes what was found as a test, `tests/save_fail.sl` in the project: `l2 test` then tries
  all of it again and passes when nothing is found any longer. `l2 db --order SEED:N --save FILE`
  does the same for [other orders of the threads](#going-back).
- The program really runs each time: what it writes to files and deletes is written and deleted.
- What is on stdin is read once and given to every run (from a terminal: nothing).
- A call made at the same place many times is tried the first and the last time.
- What its child processes do is not looked at; its threads are.

### Going back

`record` keeps what the program does from here on, so that one can go back in it; before
`run` it is each run from its start, and `record at PLACE` begins when the program comes to
a word or a line, so what is before runs at full speed. The program goes on as usual, to a
breakpoint, its end or a crash, and from there:

| Command | |
|---|---|
| `rstep`, `rnext` | the line before, into the words called or over them; `rstepi` an instruction |
| `rfinish` | where the word was called |
| `rcontinue` | the last breakpoint (its condition holds then), or the recording's start |
| `last-write EXPR` | where it was written last: a local, a global, `p.x`, an address |
| `goto N`, `goto start`, `goto end` | a place shown before (`history` lists them), the start, the present |

```
$ l2 db crash.sl
(l2db) record
Recording starts when the program does
(l2db) run
Program received SIGSEGV
Node.val@
(l2db) last-write g_head
g_head is written here
(past 2) drop-last at crash.sl:18
18              0 g_head!
(l2db) locals
n = Node(next: 0, val: 0)
```

`(past N)` marks each stop in the past. Everything shown there, locals, stacks, memory,
`where`, is what it was then, and nothing can be changed. `step`, `next`, `continue` and the
others go forward in the recording, to the present at most; the next `continue` there runs
the program on. A value written, or a breakpoint met, millions of times is looked for from
the end, in some seconds; Ctrl-C ends a search.

It works by copies of the program (a forked process each, made now and then) and a log of
what each system call gave: a place is come to by running a copy up to it. So system calls
are not made again: files, the network, the clock, random numbers and memory maps are in the
past what they were, and nothing is written or printed a second time. That has its limits:

- The program is held where it takes another program's place (`exec`), shares memory it can
  write with others (`MAP_SHARED`) or uses `io_uring`: the recording ends there. One can go
  back from that place; `continue` then runs the program on without it. Children it starts
  are not recorded, what they write into its pipes is.
- One thread at a time runs, see below.
- Each system call takes some 30 to 80 µs more; calculations run at full speed.
- The copies and the log take up to 512 MB (`record limit MB`). Over that copies are
  given up, which makes going back slower, and at last the oldest part of the recording,
  which is said. With little memory left in the machine no more copies are made.
- A program stopped by a signal or by Ctrl-C in a long calculation without system calls: the
  part between the last system call and there may have to be left out, which is said too.
- Code that reads the processor itself (`cpuid`, `rdrand`) must get the same answer again;
  `rdtsc` and the C library's clocks, which make no system call, are taken care of.
- Not a program attached to: start it with l2db.
- When a replay does not come out as it was, l2db says so instead of showing something else.

**Several threads.** While recording, one thread runs at a time and the order is part of the
recording, so the past has the same one each time. Another thread goes on where one waits (for
a lock, a queue, data, a time), ends, or had its share of the time. `threads` lists them, now
or in the past, with where each one is and the line of your own files that led there. `thread N`
shows another one where it stands: its stack, locals and registers, until the program is to go on,
which the thread that runs does. `rstep` and the others stay in that thread, over what the rest did meanwhile, and
`last-write` finds the write of any of them, which is what one wants to know when two threads
get in each other's way:

```
(l2db) last-write total
total is written here
(past 2) [thread 3] adder at count.sl:9
9               total @ 1 + total!
```

**Other orders.** Many errors of programs with threads need one certain order, which comes once
in a thousand runs. `l2 db --order 1:200 FILE` runs the program in 200 orders, one after the other,
until one goes wrong: a crash, an exit code that is not 0, or a deadlock. Each order comes from a
random number, its seed: here 1 to 200. This program has two threads that do `n @ 1 + n!`, and
`main` ends with `n @ 2 !=`; 300 plain runs of it went well:

```
$ l2 db --order 1:200 inc.sl
seed 24 of 200: exit code 1
(to go back in it: l2 db --check-threads=order inc.sl, then record order 24 and run)
threadcheck: data race on the global 'n'
  thread 1 (started in main (inc.sl:12)) wrote it in add (inc.sl:8), holding no lock
  thread 2 (started in main (inc.sl:12)) read it in add (inc.sl:7), holding no lock
  (nothing makes one of them wait for the other)
...
```

What the program writes is shown of the run that went wrong only. Then the program runs once more,
built with [`--check-threads`](compiler.md#data-races-and-the-order-of-locks), which names the loads
and stores that nothing orders. The exit status is 0 when all orders went well, 1 when one did not,
and 2 when none could be tried (it does not compile, or has one thread only), so a script or a CI job
can use it. Options of the compiler and arguments of the program stand where they do for `l2 db`.

A deadlock says who waits for whom. A lock has the name of the global that holds its address
(`forks@ + 16` for one in a block of them):

```
$ l2 db --order 1:200 dl.sl
Deadlock: every thread waits for another one
  thread 1 waits at dl.sl:11 (main) for the end of thread 2
  thread 2 waits at dl.sl:6 (one) for the mutex B, which thread 3 holds since dl.sl:7 (two)
  thread 3 waits at dl.sl:7 (two) for the mutex A, which thread 2 holds since dl.sl:6 (one)
[thread 2] threads.sl:__mutex_lock
seed 12 of 200: deadlock: thread 2 waits for a lock that thread 3 holds, thread 3 for one that thread 2 holds
(to go back in it: l2 db --check-threads=order dl.sl, then record order 12 and run)
```

To see how it came to that, go back in it. `record order SEED` before `run` gives that order again:

```
$ l2 db --check-threads=order inc.sl
(l2db) record order 24
Recording starts when the program does
(l2db) run
The program is about to end with exit code 1: continue lets it, the recording ends with it
(l2db) last-write n
n is written here
(past 2) [thread 3] add at inc.sl:8
8           n!
```

Thread 3 stored what it had counted from the old `n`: thread 2 did all of its `add` between the two
lines of thread 3.

- The same seed gives the same order each time, unless the program waits for something from
  outside: a time, the network, input. What was recorded can be gone through again in any case.
- An order counts as wrong when the program says so, by its exit code. `--check-threads` alone finds
  races without the bad luck, but not what comes of them.
- `record order SEED:N` at the prompt tries N seeds as well, and stops at a breakpoint too. The
  program's output is hidden until then; `record order SEED:N show` shows that of all runs.
- Threads change places at system calls, at the words of `threads.sl` that order threads (mutexes,
  conditions, semaphores, and what is made of them: queues, wait groups, read-write locks), at
  `atomic_add`, `atomic_sub`, `atomic_cas` and `atomic_cmpxchg`, and at `pthread_mutex_lock`,
  `sem_wait` and the like of the C library, in any build. `atomic_load`, `atomic_store` and
  `atomic_xchg` are always inlined and look like any other instruction, and so do loads and stores:
  only a program built with `--check-threads=order`, as `l2 db --order` does, has a place to change
  before each of them. One seed in three leaves those alone: locks taken in two orders are found
  sooner without them.
- A thread about to take a second lock is often made to wait until the others can go no further.
- Who holds a lock is known with `record order` only, not with `record` alone, and from the start
  of the first thread on.
- A deadlock is told without a seed as well: every thread waits for a lock, a condition or
  another thread's end, without a time limit, and the program handles no timer's or child's
  signal, which could wake one.

What else is to be known:

- Eight threads that calculate take the time of all eight, one after the other.
- Errors that come from the order in which a processor's cores see each other's writes cannot
  show, as no two threads run at once. For those, and for memory that nothing orders, use
  [`--check-threads`](compiler.md#data-races-and-the-order-of-locks).
- A thread that calculates for long without a system call, or waits for a word in memory to
  change, is held after 50 ms where it is, when another one can go on. That place cannot be
  found again by itself: a copy is made there, and what the thread did between its last system
  call and there cannot be gone back into.
- What the kernel writes for a call that waits (`read`, `recvmsg`, `accept`, `poll`, `select`,
  `waitid`, up to 1 MB and 40 buffers) comes to its place when the thread goes on. For larger reads
  and the word of a futex that hands its owner on (`FUTEX_LOCK_PI`) it comes while others run: when
  they look at it before, the past may differ.
- The recording has to start before the second thread does.

### Two versions compared, `l2 db --diff`

`l2 db --diff OLD NEW [ARGS]` runs two versions of a program with the same arguments and the same
input, and shows the first place where they do something different: the calls that had not
returned, and what each version did next.

```
$ git show HEAD:shop.sl > old.sl
$ l2 db --diff old.sl shop.sl < /dev/null
The same up to call 4, in:
  main()
    pay(name: "tea", it: Item(price: 10, count: 5))

old:
  pay -> total: 25
  item(p: 7, c: -1)
  item -> it: Item(price: 7, count: -1)
new:
  pay -> total: 16
  item(p: 7, c: -1)
  item -> it: Item(price: 7, count: -1)
```

- Compared are the calls of the words that both files, and the files beside them that they import, define:
  what each was given and gave back, as [`l2 trace`](#every-call-of-a-word-l2-trace) shows it. A word that
  only one of them has is passed over, so a helper word may be added or taken out.
- Addresses are not compared. When all calls are the same, the output is, then the exit code.
- Input that is not from a terminal is read to its end first and given to both.
- A time, a random number or the order of threads may differ between two runs of one version too:
  `l2 db --diff shop.sl shop.sl` shows whether it does.
- The exit status is 0 when both do the same, 1 when not, 2 when one could not be run.

### Every call of a word, `l2 trace`

`l2 trace WORD... [-- FILE [ARGS]]` builds the program, runs it, and shows each call of the
words on stderr: what the word was given and gave back, by the names and kinds of its effect
comment, and how long it took. The source stays as it is. A call made inside another is
indented:

```
$ l2 trace pay cost discount -- shop.sl > /dev/null
pay(item: Item(price: 10, count: 5), code: "half")
  cost(item: Item(price: 10, count: 5)) -> total: 50    2.8 us
  discount(total: 50, code: "half") -> total: 25    1.5 us
pay -> total: 25    7.9 us
pay(item: Item(price: 7, count: 1), code: "hafl")
  cost(item: Item(price: 7, count: 1)) -> total: 7    1.5 us
  discount(total: 7, code: "hafl") threw "no such code"    6.6 us
pay threw "no such code"    11.6 us
```

Without a FILE it is the project, and a FILE may also be a program built already. The `--` may be
left out before a FILE that is the last argument (`l2 trace pay shop.sl`). A WORD may
have a `*` in it (`"str_*"`). What `print` of the debugger shows as a text, a struct or an enum's
name is shown so here, and an address with a length after it (`addr len`, `ptr n`, `name name_len`)
as a text when text is there; one that is an error of the system has its name (`-2 ENOENT`).

| Option | |
|---|---|
| `--if EXPR` | only the calls where it is not 0: L2's words on the names of the effect, `--if "n 100 >"`, `--if 'code "half" streq'`, or of the results, `--if "total 0 <"` |
| `--failed` | only calls that throw or leave a negative number, as an error is |
| `--first N` | only the first N; then the program runs on at full speed |
| `--summary` | no lines: how many calls, how many failed, and their times |
| `--no-times` | without the times, for comparing two runs |
| `-o FILE` | into the file |
| `--attach PID` | a program that runs. Ctrl-C ends the trace and leaves it running |

- A word that ends by calling another as its last thing is left before that one starts:
  `outer(n: 5) -> as bad does`, and the call of `bad` comes next. With `--if`, `--failed` or
  `--first`, or when only `outer` is traced, it has the other's result.
- A line is written when the call returns. One that takes long has its start shown before that, so
  that you see what the program waits in.
- With threads each line begins with its thread, `[2] `. Tasks (`async.sl`) and generators keep
  their own nesting. A process the program forks is not traced.
- A word without an effect has its cells without names where the compiler can count them,
  else `(?)`.

**Inlined words.** Only a call can be shown. `l2 trace` builds with `-p trace=WORD,...`, which
keeps the words named out of line, `inline` ones too. What has no call even so is said: a macro, and a
short `:asm` word such as `dup`, which is copied to where it is used. For `--attach`, or an
optimized program, give the option when you build it:

```
$ l2 build -O3 -p trace=handle,"parse_*" server.sl -o server
$ ./server &
$ l2 trace handle --failed --attach $!
```

Without it a word that was put in place is missing, and is said to be; the effects are then read
from the source, and an enum or a struct that no local has is shown as a number.
Compiler options come after the `--` (`l2 trace handle -- -O3 server.sl`): the default is `--debug -O0`.
At `-O3` a float that a word takes or leaves in a register is shown as `?`. `--attach` is
subject to `ptrace_scope` as [the debugger](#a-program-that-runs) is.

**What it costs.** Each call stops the thread twice, where the word starts and where it returns:
25 to 35 µs a call on a machine of 2024, whatever is shown of it, so a million calls take half a
minute. The other code runs at full speed. The time of the stops is measured at the start and taken
from the times shown, but not exactly: a time is right to a few µs, and a call that has traced
calls in it is some more off. Use `l2 prof` to see where time goes in short words. `--debug -O0`
code is slower than the optimized program's.

`traced` of `lang/modifiers.sl` and `print_any` do the like from inside the source, for a word you can change.

### In an editor

`l2 db --dap` is l2db for editors that speak the Debug Adapter Protocol: VS Code, Neovim with
nvim-dap, Emacs with dape or dap-mode, and others. You set breakpoints in the margin and see the
stacks and the locals beside the source.

**VS Code.** `l2 editor vscode` installs the extension. F5 in a `.sl` file builds it and runs it to
the first breakpoint. For arguments and the rest make a `launch.json`; its "Add Configuration" list
has entries for L2:

```json
{
  "version": "0.2.0",
  "configurations": [
    { "type": "l2", "request": "launch", "name": "server", "program": "${workspaceFolder}/server.sl",
      "args": ["8080"], "record": true },
    { "type": "l2", "request": "attach", "name": "running", "pid": "${command:pickProcess}" }
  ]
}
```

**Neovim** with [nvim-dap](https://github.com/mfussenegger/nvim-dap), in your `init.lua`:

```lua
local dap = require('dap')
dap.adapters.l2 = { type = 'executable', command = 'l2', args = { 'db', '--dap' } }
dap.configurations.l2 = {
  { type = 'l2', request = 'launch', name = 'This file', program = '${file}', cwd = '${workspaceFolder}' },
  { type = 'l2', request = 'launch', name = 'This file, recorded', program = '${file}', cwd = '${workspaceFolder}', record = true },
  { type = 'l2', request = 'attach', name = 'A running program', pid = require('dap.utils').pick_process },
}
```

`:DapContinue` starts it. `require('dap').step_back()` and `reverse_continue()` go backwards.

**Emacs** with [dape](https://github.com/svaante/dape), then `M-x dape` and `l2`:

```elisp
(with-eval-after-load 'dape
  (add-to-list 'dape-configs
               '(l2 modes (l2-mode) command "l2" command-args ("db" "--dap") command-cwd dape-command-cwd
                    :type "l2" :request "launch" :program dape-buffer-default :cwd dape-cwd)))
```

or with [dap-mode](https://github.com/emacs-lsp/dap-mode), then `M-x dap-debug`:

```elisp
(with-eval-after-load 'dap-mode
  (dap-register-debug-provider
   "l2" (lambda (conf) (append (list :dap-server-path '("l2" "db" "--dap")) conf)))
  (dap-register-debug-template
   "L2: this file" (list :type "l2" :request "launch" :name "L2: this file" :program "${file}")))
```

What `launch` takes:

| Name | What it is |
|------|------------|
| `program` | the file to debug: a `.sl` file, which is built first; a program built with `--debug`; or a project's directory |
| `args`, `cwd`, `env` | its arguments, its working directory, variables of its environment (`null` takes one away) |
| `buildArgs` | more options for the compiler |
| `stopOnEntry` | stop at the start of `main` |
| `record` | [record](#going-back) from the start, so that you can go back |
| `console` | `internalConsole`: the output comes to the editor and the input is empty. `integratedTerminal`, `externalTerminal`: it runs in a terminal, for programs that read or draw |

`attach` takes `pid`, or `core` with a [core file](#a-program-that-crashed) (and `program`, when the core
file does not name it). When you stop debugging, a program you attached to goes on, and one that was
launched ends.

**Breakpoints** are on lines and on words. A condition is an expression, as after `if` in l2db. A
hit count is `3` (from the third time on), or `== 3`, `< 3`, `% 3` (every third). A log point
prints its text and goes on; `{ }` in it holds an expression: `x is {x}`. You can stop at errors
too: those nobody catches, signals and failed checks always or by default, and each `throw` when you
turn that on, also with a condition (`dup 2 ==`: the error is on the stack).

**Values.** The scopes of a frame are its locals, the data stack, the return stack and the registers.
Structs, arrays and pointers to structs open, texts show as texts, and values can be changed (with
an enum's names too). Hovering a name and the watch list take l2db's expressions. The debug console
takes those and l2db's commands by their long names: `where`, `until 40`, `last-write g_limit`,
`gcore`.

**Going back.** With `record`, or after `record` in the console, "Step Back" and "Reverse" work; an editor
without them has `rstep`, `rnext` and `rcontinue` in the console. In the past values can be looked at
and not changed.

The disassembly view needs `objdump`. Restarting is the editor's: it launches the program again, so
a changed file is built again.

### For tools of your own

`l2db --control IN,OUT PROGRAM [ARGS...]` is for an editor (lev's debugging uses it):
commands, a line `ID COMMAND` each, come on the descriptor IN, and each is answered on
OUT by a line of JSON with what it says, the breakpoint it made, or where the program
stopped: the frames, both stacks, the locals and the watched expressions. The program
has the terminal for itself; `pause`, `kill`, `break` and `watch` work while it runs.
Without a PROGRAM the command `attach PID` comes first. The
header of `tools/db/main.sl` has the whole of it.

### Debugging compile-time code

`l2 db --ct [OPTIONS] FILE` steps through what the compiler runs for the file: macros,
compile-time words (those of `lang/template.sl` and `lang/enum.sl` too), event handlers, token hooks
and rewrites. The commands are those above, and a stop shows two places: the line of
compile-time code, and the line of the file the compiler is reading, with the token marked:

```
$ l2 db --ct check.sl
(l2db) break twice
Breakpoint 1 at twice
(l2db) run
Breakpoint 1, twice at check.sl:5
5           list-new let expr in
            ^
reading `twice` at check.sl:19
19          twice 2 3 * ; + puti cr
            ^
(l2db) break 13 if expr list-length 3 ==
Breakpoint 2 at check.sl:13 if expr list-length 3 ==
(l2db) continue
Breakpoint 2, twice at check.sl:13
13              expr list>syntax emit
                ^
reading `;` at check.sl:19
19          twice 2 3 * ; + puti cr
                        ^
emitted
    | 2 3 *
(l2db) locals
expr = [token `2`, token `3`, token `*`]
```

- `break` takes the name of a macro, a compile-time word or a handler, or a line of one (a
  line without code: the next that has some). `step` instead of `run` stops at the first
  line that the file runs. At the end, `l2db` names the breakpoints never reached: no
  compile-time code ran there.
- `print`, `watch` and `if` take compile-time words: `t token-lexeme`, `expr list-length`,
  `dup` for the top of the stack. They run in a copy of the compiler, for 10 seconds at
  most, and change nothing.
- `stack`, `rstack` and `locals` show values as what they are: numbers, texts, lists, maps,
  tokens. `where` goes down to the line of the source that started it.
- `text` shows what was emitted, and what the compiler reads before it goes on with the file.
- A macro of text is stepped through as the compiler reads its expansion, the token it is at
  in brackets (`expands to 5 [sq] 1 +`); `stepi` goes a token on, `step` into another macro.
- An error that compile-time code raises stops it there, before it is reported: its locals and
  its callers can be looked at (`errors off`: not).
- A token hook runs for each token, so `step` and `next` do not go into one: put a breakpoint
  on it.

The program is not built. `l2s --ct-control` is the compiler's side of it
([compiler.md](compiler.md#looking-into-a-compile)).

## The documentation explorer

`l2 docs [QUERY]` (`build/l2docs`, `tools/l2docs.sl` on `stdlib/tui/tui.sl`) is a
terminal interface to the documentation, in nine tabs: the library's entries
(every documented word, macro, `:asm` word, inline word, compile-time word,
const, global, struct and extern of `stdlib/`), the language
reference ([the language reference](reference/README.md)) by section, the compile-time
reference by entry, the Q&A, the philosophy, the license, Everything (the
search over all of them at once, a text's lines among them), the library's
files (each one's header comment and entries) and the examples (each one's
header, the library words it uses and its source). A search filters a
tab as you type (`/`; every term must match, `"a phrase"` is one term, `-TERM`
leaves out, `name:` `effect:` `desc:` `path:` `kind:` look in one field of a
word, `section:` and `scope:` in the compile-time reference; when nothing
matches, names match loosely, so `strcat` finds `str_cat`; Up and Down in the
search line go through the searches before; an example, `3 4 -> 7` and Enter, finds the words
that do that, see [Finding a word by an example](reference/find.md)), Enter opens an entry (the word's
effect, also as columns of what it takes and leaves, file and line, comment
and source in colour, and links to the words it calls, its callers and its
file's other words: Tab selects one, Enter follows it, Backspace goes back;
a section's text), `]` and `[` go to the next and the previous one, the kind bar over the library's list (`<`
`>` or a click) and `f` filter the words by kind, `f` also by their cells in and
out and by file, `e` opens the word's file in `$EDITOR`, `E` opens the entry's file at its
line in lev, `R` runs the example selected or shown, and `?` lists the
keys. `{` `}` go to the previous or next file,
category, section or heading, `m` and a letter set a mark (`'` and the letter
go back to it), `:` goes to an entry by its name, `y` and `n`, `e` or `f` copy
its name, effect or file and line (OSC 52), and the library's names in the
references and the descriptions are links too. A terminal 150 columns wide or
more shows the list and the selected entry side by side; `--theme light`, `--theme 16` (the
terminal's bright 16-colour palette) and `--theme none` (the default when
`NO_COLOR` is set) change the colours. `--effect '[*, ptr | int] -> [* | int]'` lists the words whose declared
effect has that shape (the same number of inputs and outputs; names are
ignored, `*` is the rest, spaces do not matter). When stdout is not a terminal (or with `--list`) it prints the entries
the query finds instead, a line each (`--tab lang`, `--tab ct` and `--tab all`
for the others'); `--help` lists its options. `l2s --docs` lists the stdlib's words
with their effects.

## What the machine does, `l2 top`

`l2 top` (`build/l2top`, `tools/top/main.sl`) shows the processor (each core), the memory and
swap, the disks, the network and the processes in the terminal, read once a second from `/proc`
and `/sys`; it starts no other program. There are four views: `1` the processes, `2` charts of
the last minutes, `3` the disks, `4` the network (Tab goes on to the next one).

| Key | |
|---|---|
| arrows, PgUp, PgDn, Home, End, the wheel, a click | select a process; Left and Right show the columns that do not fit |
| `/` | only the processes with all these words in what is shown of them; Esc: all again |
| Enter | everything about the process: program, directory, parent, memory, what it read and wrote |
| `k`, F9 | send it a signal: a list of them, then a question that only `y` answers with yes |
| `t`, Space | as a tree of who started whom; Space folds a branch |
| `<` `>`, a click on a title | sort by another column; `r` or a second click: the other way round |
| `P` `M` `T` `N` | sort by processor, memory, time, number |
| `u`, `K` | only your own processes; the kernel's own too, or not |
| `p`, `+` `-` | pause; read more often, less often |
| `[`, `@` | go back in time, when it was recorded (below) |
| `?`, Ctrl-Z, `q` | help, suspend, quit |

A signal goes to the process that was selected and to no other: when it has ended and its number
belongs to another process by now, nothing is sent. 100 in the column CPU% is one core at work.
READ/s and WRITE/s, on a wide screen, are what it has the disks do; `?` means not known, for Linux
tells that of your own processes only, or to root.

**What each program sends and receives.** Linux does not count that, so for root `l2 top` counts it
with two small programs in the kernel ([`bpf/packets.sl`](reference/stdlib.md#programs-in-the-kernel-bpfbpfsl)):
`sudo l2 top`, and `sudo "$(command -v l2)" top` when `sudo` does not find `l2`. The view `4` then lists the
programs with the most traffic below the interfaces, and on a screen of 124 columns or more the
processes have the columns SEND/s and RECV/s. These are the bytes that programs give to tcp and udp and get
from them, also on `lo`, without headers. Programs that began and ended between two reads have a line
together. It takes Linux 6.3. Without root, in a container or on an older kernel the view says in a
line why it does not know, and the rest is as always. `--no-bpf` leaves it out. The two programs are
loaded once at the start and are gone when `l2 top` ends, also after `kill -9`. While it runs, each
send and each receive on the machine takes about 500 processor instructions more, a tenth of what a small packet
over `lo` costs.

`--sort`, `--reverse`, `--filter`, `--tree`, `--mine` and `--interval SECONDS` set it as the keys
do. For scripts, `l2 top --once` prints the machine and the first 20 processes (`--count N`) and
ends, `l2 top --json` prints everything as JSON: sizes in bytes, rates in bytes a second,
shares in percent.

```sh
l2 top --once --sort memory --count 5
l2 top --json | jq '.processes[] | select(.cpu > 50) | .command'
```

In a container the numbers of the processor and the memory can be those of the machine around
it; the title then says so, and a memory limit of the container counts as its memory. The rates of
a disk are always those of the whole device. Linux keeps no rates of its own: the first look
shows none.

### What it did last night

`l2 top --record` has no screen: it writes what the machine does to a file, until Ctrl-C or SIGTERM.
Nothing is recorded unless you start it, and it needs no root.

| | |
|---|---|
| `--history FILE` | the file; else `$XDG_STATE_HOME/l2/top.db`, or `~/.local/state/l2/top.db` |
| `--interval SECONDS` | how often, 1 to 600 (5) |
| `--limit MB` | how large the file may get (32) |
| `--arguments` | the programs' arguments too |

A sample has the machine's numbers and the programs that mattered: the first 8 by processor, the
first 5 by memory, and the first 3 each by reading from and writing to disks. Of a program its name,
user, number and start are kept. Its arguments are not, because they can hold passwords. Only you can
read the file.

The samples are written once a minute, all or nothing. After a crash, a power cut or `kill -9` the file
is whole, and the last minute is missing. After a day the samples are joined to minutes, after two weeks to hours:
a row is then the average of that time. When the file reaches its limit this happens earlier, and in the
end the oldest rows go. A program that lives for less than one interval may not be seen.

With two hundred processes it used 4 seconds of one core an hour (0.12 percent), wrote 6 MB an hour
to the disk, and had 2 MB of memory. A day of samples is about 10 MB of the file.

In `l2 top` these keys show the past, with the same tables and charts. The title has the time.

| Key | |
|---|---|
| `[`, `]` | the sample before, the next one; the first `[` leaves the present |
| `{`, `}` | back and forth by as much as the charts show |
| `@` | go to a time: `3:00` (the last one there was), `yesterday 3:00`, `2026-12-26 3:00`, `-2h` |
| `+`, `-` | longer or shorter charts: 10 minutes, 1 hour, 6 hours, a day, a week, 30 days |
| `w` | the programs of all the time in the charts together, or of the sample |
| `l` | back to now |

`l2 top --at "3:00"` begins there; with `--once` or `--json` it prints that time. A gap in a chart is a time that
was not recorded. The past has no cores or interfaces of their own, only all of them together, and no
signal can be sent from there.

The file is a SQLite database; `l2 dbview` and `sqlite3` read it, also while it is written:

```sh
# which programs used the processor between 3 and 4 at night, and how many seconds of it
l2 dbview ~/.local/state/l2/top.db -q "
  select p.name, sum(u.cpu * s.span) / 1000 as cpu_seconds, max(u.memory) / 1048576 as mb
  from used u join samples s on s.time = u.time join programs p on p.id = u.program
  where u.time >= $(date -d 3:00 +%s) and u.time < $(date -d 4:00 +%s)
  group by p.name order by cpu_seconds desc limit 10"
```

| Table | |
|---|---|
| `samples` | `time` (Unix seconds), `span` (the seconds the row stands for), `seconds` (those that were seen), `cpu`, `cpu_most` (thousandths of all cores), `load` (times 100), `memory`, `swap` (bytes used), `disk_read`, `disk_write`, `net_in`, `net_out` (bytes a second), `processes`, `running`, `threads` |
| `used` | `time`, `program`, `cpu` (thousandths of one core), `memory`, `disk_read`, `disk_write` (`NULL`: not known) |
| `programs` | `id`, `pid`, `started`, `user`, `name`, `command` (`NULL` without `--arguments`) |
| `disks` | `time`, `path`, `size`, `used`, `available`, once an hour |
| `machine` | `time`, `booted`, `host`, `cores`, `memory`, `swap`: a row when one of them changes |

To have it always on, make it a service of your user. L2 does not do that by itself. Put this in
`~/.config/systemd/user/l2top.service`, with the path that `which l2` prints:

```ini
[Unit]
Description=what the machine does, for l2 top

[Service]
ExecStart=/usr/local/bin/l2 top --record
Restart=on-failure
RestartSec=60

[Install]
WantedBy=default.target
```

Then `systemctl --user enable --now l2top`. It runs while you are logged in; `loginctl enable-linger`
makes it run without that too. `systemctl --user disable --now l2top` ends it, and the file stays until
you delete it.

`--root DIR` reads `DIR/proc` and `DIR/sys` instead (recorded files), and `--screen ROWSxCOLS
--keys TEXT` draws one screen as text without a terminal; the tests use both.
`stdlib/proc.sl` reads and takes the files apart, `tools/top/model.sl` makes the numbers of them, and
each source of numbers is one entry in a list there (`top_source`); `tools/top/network.sl` is the one for
the network use of programs. `tools/top/history.sl` writes
and reads the history.

## A SQLite file, `l2 dbview`

`l2 dbview FILE [TABLE]` (`build/l2dbview`, `tools/dbview/main.sl`) shows a SQLite database file in
the terminal: `1` its tables, views and indexes with their columns and numbers of rows, `2` the rows
of one, `3` the answer to a query, `4` the changes that are not written yet. It reads the file itself
(`stdlib/sqlite/sqlite.sl`), SQLite is not needed. It writes nothing before you say so ([Changes](#changes)).

Only the rows near those shown are read, so a table of a million rows opens at once, and its last
row or a rowid is there as fast as the first. A line at the bottom has the value the cursor is on.

| Key | |
|---|---|
| arrows, `h` `j` `k` `l`, PgUp, PgDn, Home, End, the wheel, a click | move the cursor |
| Enter on a table, on an index | its rows; in the index's order |
| `i` | columns, keys, foreign keys, indexes, triggers and the statement that made it |
| Enter on a row, `v` | the row as a card, its values whole; `]` `[` the next one, the one before |
| `/`, `n`, `N` | search all columns for a text (on the tables: only those with these words) |
| `=`, `f` | only the rows with this value in the column, with one that is typed |
| `&` | only the rows that have a text somewhere |
| `s`, `S` | sort by the column (again: the greatest first), the table's own order |
| `o` | the row in another table that a foreign key names (such values are cyan) |
| Backspace | back to the rows before a `=`, `f`, `&` or `o` |
| `g` | go to a rowid; in the order of an index to a value, in a sorted table to a row's number |
| `y`, `Y` | copy the value, the row with tabs between its values (OSC 52) |
| `w` | wide columns, or not |
| `r` | read again |
| Esc | stop what is being done |
| `e`, `a`, `d`, `u`, `W` | [changes](#changes) |
| `?`, Tab, `q` | help, the next view, quit |

`=` and `s` use an index when there is one with the column's order; the title names it. Else
every row is read: the bottom line says how far that is, and Esc stops it. Sorting without an index
keeps the values in memory, up to a gigabyte.

`NULL` is grey, an empty text shows nothing. A blob is `x'00ff'` with its size; the card shows its
first 4096 bytes in hexadecimal, and the first 65536 bytes of a long text.

Other programs can write to the file meanwhile. It is locked only while something is read, for
some hundredths of a second at most. What they wrote is shown within a second; sorted rows stay as
they were, with a note, until `r`. When the file is replaced by another one, `r` opens that. A
damaged file gives a message with the page that is wrong; the other tables can still be read.

### Changes

| Key | |
|---|---|
| `e` | change the value: its line begins with what is there |
| `a` | add a row: a window with the columns; Enter gives one a value, Esc is the end |
| `d` | delete the row; once more: do not |
| `u` | the row as it was |
| `4` | the list of all changes: each value as it was and as it will be |
| Enter, `x`, `X` in the list | change it again, throw one away, throw all away |
| `W` | try the changes, then ask whether to write them; `y` does |

Changes are collected first. The rows show them in yellow, deleted rows in red, and the top line says
how many are not written. `q` asks once more when there are some.

`W` shows the list and tries all of it: the changes are made in one transaction and undone. So a
value that is not unique, or one that is wanted and missing, is known before the question. After `y`
they are made again and written, all or none. The file is open for reading only until `W`, so
there is no option for writing.

Each row that is changed or deleted must be as it was when you changed it, in all its columns. This
is looked at in the try and again when it is written. If another program changed the row or deleted
it, that is said and nothing is written; `x` throws your change away, and you can make it again. The
same goes for a table that has other columns now, and for another file of that name.

What you type is a text, and the column makes of it what it makes in SQLite: `7` is a number in an
`INT` column and a text in a `TEXT` column. In a column without a type a number is a number. An
empty line is `NULL` in a column of numbers, and an empty text elsewhere. After a `=` it is an
expression of a query: `=NULL`, `='7'`, `=x'00ff'`, `=upper('a') || char(10)`. A value of more than
4000 bytes is not changed here, but its row can be deleted. A row's `rowid` stays; an `INTEGER
PRIMARY KEY` can be changed.

`FOREIGN KEY`s are treated as SQLite does it when a program does not turn them on: they stop
nothing, and nothing else is changed or deleted with a row. But the list says before the question
which of your rows will refer to nothing, and how many rows refer to one that you delete or give
another key. Without an index that can take long, so it looks for one second and says when it did
not see everything.

Not written to are tables with triggers, `CHECK`, `ON CONFLICT`, computed columns, an index with a
`WHERE`, on an expression or with an unknown collation, and files in WAL mode or with `auto_vacuum`.
`e`, `a` and `d` say why.

### Queries

`3` shows the line for a query and its answer. The line begins with the table that was looked at.

| Key | |
|---|---|
| `e`, `/` | write in the line |
| Enter in it | run the query; one that is wrong can be written on |
| Tab, Shift-Tab in it | complete the name of a table or column or a word of SQL: the next one, the one before |
| Up, Down in it | the queries before |
| Esc in it | leave the line |
| Enter on a row, `y`, `Y`, `w` | the row as a card, copy the value or the row, wide columns |
| `r` | run it again |
| Esc | stop it; the rows found so far stay |

The queries are kept in `$XDG_STATE_HOME/l2/dbview_history` (else `~/.local/state/l2/`), which only
you can read. The file keeps the newest thousand or two. With `--no-history` it is neither read nor
written. Delete the file to forget them. `--query` keeps nothing.

A query is a `SELECT`: expressions, `WHERE`, `JOIN`, `LEFT JOIN`, `GROUP BY`, `HAVING`, `ORDER BY`,
`LIMIT`, `OFFSET`, `DISTINCT`, `CASE`, `CAST`, `LIKE`, `GLOB`, `IN` with a list, `COLLATE`; a `SELECT` inside
another as a value, in `IN` and in `EXISTS`; `count`,
`sum`, `total`, `avg`, `min`, `max` and `group_concat`; and `abs`, `char`, `coalesce`, `hex`, `ifnull`,
`iif`, `instr`, `length`, `lower`, `ltrim`, `nullif`, `replace`, `round`, `rtrim`, `sign`, `substr`,
`trim`, `typeof`, `unicode` and `upper`. Values, their comparison and collation, and the order of rows that are
grouped are as in SQLite. `sqlite_schema` is a table too.

What it does not have is an error that says so, never another answer: a `SELECT` in `FROM`,
`UNION`, `WITH`, windows, `RIGHT` and `FULL JOIN`, `USING`, parameters, views, virtual tables,
`REGEXP`, functions of dates and of JSON. A blob is `LIKE` nothing; some builds of SQLite take it for
a text.

A comparison with a rowid or with an index's first column uses it (for `<`, `>` and `BETWEEN` only
when the index has all the columns asked for, or few of the rows are between the ends). Two tables joined on equality
are joined by a table in memory; when the conditions leave few rows of one of them, the other's are looked
up by its index. An answer that is sorted or grouped is kept in
memory, up to two gigabytes; more is an error. The viewer keeps the first 100,000 rows of an answer.
When the file changes while a query runs, the query begins again; after the third time it holds the
file until it has read all of it. An answer that is there stays, with a note, until `r`.

### For scripts

| | |
|---|---|
| `l2 dbview FILE --query SQL` | the answer in columns (`-q -` reads the query from the input) |
| `l2 dbview FILE TABLE --csv` | a table, or the answer, as CSV with the names first |
| `l2 dbview FILE TABLE --json` | the same as an array of objects |
| `l2 dbview FILE --table` | the tables and indexes; `--csv` and `--json` do that too |

In CSV `NULL` is an empty field and an empty text `""`. A blob is `x'00ff'` in CSV and JSON, and
numbers have as many digits as it takes to read the same number again. An infinite one is `9e999`.
In columns (`--table`, `-t`) the first thousand rows say how wide a column is, 60 at most. Rows are
written as they are found, and the file is locked meanwhile as `sqlite3` does it. The exit code is 1
when there is no answer or not all of it, 2 for wrong options; the reason is on the error output.

`--screen ROWSxCOLS --keys TEXT` draws one screen as text without a terminal, after these keys; the
tests use it. `tools/dbview/model.sl` reads the rows, `sqlite/select.sl` answers the queries and
`tools/dbview/edit.sl` has the changes (their headers say how to use them).

## Several terminals in one, `l2 mux`

`l2 mux` (`build/l2mux`, `tools/mux/main.sl`) divides a terminal into panes, each with a shell or
another program in it, and keeps more of them in windows, listed in the line at the bottom. It
works as tmux does: a key after the prefix Ctrl-b is for the multiplexer, every other key goes
to the program.

The shells belong to a server that runs in the background, so they go on when the terminal is
closed or the connection breaks. `Ctrl-b d` leaves a session on purpose.

| Command | |
|---|---|
| `l2 mux`, `l2 mux new -s NAME` | a new session (`-A`: or the one of that name; `-d`: without showing it) |
| `l2 mux ls` | the sessions |
| `l2 mux attach`, `attach -t NAME` | show one again; `-d` ends its other terminals |
| `l2 mux send-keys -t NAME 'make test' Enter` | type into it |
| `l2 mux capture-pane -p -t NAME` | the text of its screen (`-S -100`: and of 100 lines before) |
| `l2 mux split-window -h -t NAME 'htop'` | another pane in it |
| `l2 mux kill-session -t NAME`, `kill-server` | the end, for one or for all |

They are tmux's commands with tmux's short names and most of their options; `l2 mux
list-commands` shows all. `;` between them (`\;` in a shell) gives several at once, and
`-t NAME:WINDOW.PANE` says which pane is meant.

| After Ctrl-b | |
|---|---|
| `%`, `"` | another pane at the right, below |
| arrows, `o`, `;` | the pane in that direction, the next one, the last one |
| Ctrl-arrows, Alt-arrows | the pane larger or smaller, by 1 or by 5; more of them within half a second need no prefix |
| `z` | the pane as large as the window, and back |
| `x` | close the pane (it asks) |
| `{`, `}`, Ctrl-o, Alt-o | swap it with the one before or after; turn all of them round |
| `!` | the pane in a window of its own |
| Space, Alt-1 to Alt-5, `E` | the next layout; one of the five; the panes beside this one equally large |
| `q` | the panes' numbers; a number then chooses |
| `c`, `,`, `&` | a new window, its name, close it (it asks) |
| `0` to `9`, `'`, `n`, `p`, `l` | a window by its number, the next, the one before, the last one |
| `w`, `s`, `f` | all windows in a list, all sessions; find a window by its text |
| `.` | the window under another number |
| `[`, PgUp, `]` | look back in the pane's history; paste what was copied |
| `d`, Ctrl-z | leave the session; suspend the client |
| `(`, `)`, `L` | the session before, the next one, the last one |
| `:`, `?` | a command; all keys |
| Ctrl-b | the Ctrl-b itself, for the program |

The mouse chooses panes and windows, moves borders, and its wheel looks back. A program that
wants the mouse gets it.

### Looking back and copying

`Ctrl-b [` (or PgUp after Ctrl-b, or the wheel) stops at what the pane shows and lets the cursor
go through its history. The corner says how many lines up that is, and of how many. The program
goes on meanwhile. The keys are vi's when `$VISUAL` or `$EDITOR` has `vi` or `lev` in it, else
Emacs's (`set mode-keys vi`).

| vi | Emacs | |
|---|---|---|
| `h` `j` `k` `l`, arrows | arrows, Ctrl-b, n, p, f | one place |
| `w` `b` `e`, `W` `B` `E` | Alt-f, Alt-b | words; words of anything but blanks |
| `0` `^` `$` | Ctrl-a, Alt-m, Ctrl-e | the line's start, its first character, its end |
| `{` `}`, `%` | Alt-{, Alt-} | paragraphs; the bracket that belongs to this one |
| `f` `F` `t` `T`, then `;` `,` | the same | to a character in the line, or just before it; again, the other way |
| `H` `M` `L`, `z` | Alt-R, Alt-r | the top, middle, bottom of the pane; this line in the middle |
| `g` `G`, `:` | Alt-<, Alt->, `g` | the oldest line, the last one; so many lines up |
| Ctrl-u, d, b, f, e, y | PgUp, PgDn, Alt-v, Ctrl-v | half a page, a page, a line |
| `/` `?`, `n` `N` | Ctrl-s, Ctrl-r, `n` `N` | search down, up; again, the other way. Capitals count when the text has one |
| `*` `#` | | the word under the cursor, down, up |
| Space, `V`, `v` | Ctrl-Space, `R` (as `v`) | select from here, whole lines, a rectangle or not |
| `o`, Escape | Ctrl-g (as Escape) | the selection's other end; no selection |
| Enter, `y` | Alt-w, Ctrl-w | copy it and leave |
| `D`, `A` | Ctrl-k (as `D`) | copy to the end of the line; put it at the end of what was copied last |
| `X`, Alt-x | the same | mark this place, go to it |
| `q` | `q`, Escape | leave |

With vi's keys a number before a command repeats it. `send-keys -X NAME` does the same from a
key of one's own or the shell; the names are tmux's (`l2 mux list-keys -T copy-mode-vi`).

With the mouse: drag to select, above or below the pane the view moves on; two clicks take a
word, three a line. It is copied when the button is let go. Hold Shift for the terminal's own
selection.

`Ctrl-b ]` pastes. What is copied also goes to the clipboard of the terminal, with OSC 52, which
most terminals know (some only when their settings allow it). `set set-clipboard off` ends that.
A program in a pane can set the clipboard only after `set set-clipboard on`: any file shown with
`cat` could do it. `set copy-command 'xclip -sel c'` gives the text to a command as well.
`list-buffers`, `load-buffer FILE` and `save-buffer FILE` are for what was copied before.

### Settings and scripts

`~/.config/l2/mux.sl` (or `$XDG_CONFIG_HOME/l2/mux.sl`) is the configuration. It is an L2 program:
what stands outside of its words runs from top to bottom when the server starts, then the files
`~/.config/l2/plugins/*.sl`, by their names.

```
import tools/mux/api.sl

"prefix" "C-a" set
"C-a" q( "send-prefix" mux ) bind
"|" q( "split-window -h" mux ) bind                   # Ctrl-a |
"M-Left" q( "select-pane -L" mux ) bind-root          # without the prefix
"MouseDown3Pane" q( "resize-pane -Z" mux ) bind-root

"mode-keys" "vi" set
"history-limit" "20000" set
"status-style" "bg=colour235,fg=white" set
"window-status-current-style" "bg=blue,bold" set

"load" 5000 q( "/proc/loadavg" file_read ignore ' ' str_cut drop 2drop ) status-part
"status-right" "#{load} #[fg=yellow]%H:%M" set

"hello" q( "hello " cmd-arg str_cat message ) command   # :hello YOU, l2 mux hello YOU
"bell" q( this-window "#W wants something" window-format message ) on
```

`"COMMAND" mux` runs a command as `:` does; an error of it is thrown. `l2 mux source-file` reads
the files again: what a file had made (options, keys, commands, clocks, parts of the status line)
is taken back first, so what is no longer in it is gone. `-f FILE` reads another file, `-f NONE`
none.

**With a tmux.conf.** `"~/.tmux.conf" source-tmux` in mux.sl reads it. Much of one works as it is;
a line that is wrong is told with its number, and the others count. `source-file FILE` at `:` does
that once, and `-f FILE` takes such a file as well. (`~/.config/l2/mux.conf` is not read any more:
`"~/.config/l2/mux.conf" source-tmux`.)

| Word | |
|---|---|
| `"NAME" "VALUE" set` | an option, for all sessions and windows |
| `"KEY" q( ... ) bind` | a key after the prefix; `bind-repeat`: again without it for a while; `bind-root`: without it; `bind-copy`: while looking back |
| `"NAME" q( ... ) command` | a command for `:` and the shell; `cmd-arg` is what follows its name, what it prints is its answer |
| `"KEY" "TEXT" key-doc`, `"NAME" "TEXT" command-doc` | what `C-b ?` and `list-commands` say of it |
| `"EVENT" q( ... ) on` | whenever that happens |
| `MS q( ... ) after`, `every` | once in so many milliseconds; again and again |
| `"NAME" MS q( ... ) status-part` | `#{NAME}` in the status line and other formats: the text the quotation gives, every MS |
| `"TEXT" message`, `error` | in the status line; for a command from a shell on its output, and `error` ends that with exit code 1 |
| `"C-b %" keys` | keys as if you typed them |
| `PANE "make\r" type-text` | text for the program in a pane |
| `"make" run` | a command of the shell in a new pane |
| `"date" q( let out:str code in ... end ) run-out` | what it writes, when it has ended |
| `this-session`, `this-window`, `this-pane` | where the key was pressed, or what the event is about |
| `sessions`, `SESSION windows`, `WINDOW panes` | all of them, each a dyn_arr |
| `PANE "#{pane_current_path}" pane-format` | what is known of it, in the words of the status line; `window-format`, `session-format` |
| `PANE pane-text`, `pane-history` | what is on its screen; with all lines before |
| `"NAME" "DIR" new-session` | a session; it is not shown yet (`switch-client -t NAME`) |
| `SESSION "-n logs -c /var/log" "COMMAND" new-window` | a window, with the options of `new-window` (`""`: the shell) |
| `PANE "-h -l 30%" "COMMAND" new-pane` | the pane split, with the options of `split-window` |
| `"COMMAND" mux-out` | what a command answers |

`Session`, `Window` and `Pane` are kinds: the compiler warns when one is given for the other. The
events are `session-created` `session-closed` `session-renamed` `window-created` `window-closed`
`window-renamed` `window-selected` `pane-created` `pane-closed` `pane-selected` `client-attached`
`client-detached` `client-resized` `activity` (once a second for a pane) `bell` `copied`;
`cmd-arg` has the name or the text. All other words of the standard library can be imported.

`l2 check ~/.config/l2/mux.sl`, lev, the language server and `l2fmt` know the file as any other
program. `:l2 CODE` (or `l2 mux l2 'CODE'`) runs a line and shows what it leaves:
`:l2 this-pane pane-text lines strlist_len`.

The tutorial [Your own terminal multiplexer](tutorials/mux.md) goes through it step by step.
[examples/mux](../examples/mux) has files to begin with: a configuration with a menu for the right
mouse button (`mux.sl`), a session for a project (`project.sl`), the load, the memory and the
battery (`status.sl`), Alt-h j k l through panes and lev's windows alike (`lev_move.sl`), and
sessions that are there again after a restart (`keep.sl`).

A script works in the folder of its file: `"notes.txt" file_read` is the one beside it.

**What can go wrong.** Each file is a process of its own, so no script can take the shells
along, and the picture and the keys never wait for a quotation:

- An error that is thrown is a message, with the line when it is in the file's own code
  (`mux.sl:12: there is no option x`).
- A file that cannot be compiled, or fails before its end, leaves nothing behind: the version
  before goes on, and that is said. After a crash later on what the file had made is taken back.
  It is started again with `source-file`, not by itself.
- What runs longer than 5 seconds is ended with its script. `run-out` is for what takes longer.
- Keys that follow one bound to a quotation wait for it, 100 ms at most, so that they come after
  what it does; then they go on.
- `list-scripts` shows the files and how they are, `unload FILE` ends one and takes back what it
  made, `show-messages` has the last messages.

The first start after a change compiles the file, which takes a second or less, and the first window
waits for it, two seconds at most. The programs are kept in `~/.cache/l2/mux`, under the
[limit of L2's caches](#what-l2-keeps-in-your-home-folder). The compiler is the one beside `l2`, or
`L2_COMPILER` or `L2_ROOT` says where; when there is none, the last program is used.

### Options, keys and formats

In a file `set` is for all; typed at `:` or in the shell it is for the session you are in (`setw`,
and `set` of a window's option such as `mode-keys`: for the window), with `-g` for all, with
`-t work` or `-t work:2` for another one. A value of its own goes before the one for all. `set -u
NAME` takes the own value away again, `set -gu NAME` gives the first value back. `show-options NAME`
shows what counts, `-g` that of all. `show-options` and `list-keys` show how things are.

- Keys: `C-` `M-` `S-` before a letter or a name (`Up`, `F5`, `Enter`, `Space`). `bind -n` needs
  no prefix, `bind -r` may be repeated without it, `bind -T copy-mode-vi` is for looking back.
  The mouse has names too: `MouseDown1`, `MouseUp1` (to 3), `WheelUp` or `WheelDown`, then `Pane`,
  `Status` or `Border`, as in `bind -n MouseDown3Pane`. What is bound replaces what the mouse
  does there, and is about the pane or window that the mouse is on.
- Colours: `black` to `white`, `brightred`, `colour0` to `colour255`, `#rrggbb`, `default`; with
  `bold`, `dim`, `italics`, `underscore`, `reverse`.
- The status line: `status-left`, `status-right`, `window-status-format`,
  `window-status-current-format`, `status-position top`, `status off`. `#S` the session, `#I`
  `#W` `#F` the window's number, name and flags, `#P` `#T` the pane's number and title,
  `#{pane_current_path}`, `#{=20:pane_title}` cut to 20, `#{?window_zoomed_flag,zoomed,}`,
  `%H:%M` the time. `#(COMMAND)` is the last line of what a command writes; it runs again every
  `status-interval` seconds (15) and never holds up the picture.

### What it does

A new pane starts in the directory of the one it was made from. A pane keeps the last 2000
lines that went off its top (`set history-limit 10000`). Closing it ends its programs, as
closing a terminal does: they get SIGHUP, and SIGKILL when they are still there two seconds
later. What was started with `nohup` in the background stays.

`:` takes the same commands as the shell: `split-window -h -l 30%`, `resize-pane -x 80`,
`join-pane -s :2`, `select-layout tiled`.

A layout can be a text. `display-message -p '#{window_layout}'` writes the one there is as tmux
does, and `select-layout` takes it back. By hand it is shorter, as only the sizes beside each other
count: `select-layout '3x1{2x1,1x2[1x1,1x1]}'` is one pane of two thirds and beside it two, one
below the other (`{}` side by side, `[]` one below the other).

`display-menu -T TITLE NAME KEY COMMAND ...` shows a menu; arrows and Enter, a key of its own or
the mouse choose, `''` for a name is a line between.

Several terminals can show one session. A window is as large as the terminal that was used last
wants it; a smaller one shows a part, a larger one dots around it.

What happens when something ends:

- The terminal is closed, or the client is killed: the session goes on. The terminal gets its
  settings back.
- The server is killed or fails: everything that ran in it is lost, as after closing a terminal.
  The clients give their terminals back and say so. A fault is noted in `default.log` beside the
  socket. The next `l2 mux` starts a new server.
- `kill -TERM` ends the server in order, with SIGHUP for all programs. `kill -USR1` makes the
  socket again when something cleaned it away.

The socket is in `/tmp/l2mux-UID` (or `$L2MUX_TMPDIR/l2mux-UID`), a directory that must belong to
you and be closed to others; the server talks to no other user but root. `-L NAME` is another
server beside the usual one, `-S PATH` one at a path. `--alone` does without a server: all ends
with the terminal.

`--screen ROWSxCOLS --keys TEXT` draws one screen as text, without a terminal and without
programs. The panes are in `tools/mux/model.sl`, the pictures in `tools/mux/draw.sl`, the commands and
keys in `tools/mux/commands.sl`, the server and its protocol in `tools/mux/server.sl`; each pane is a
screen of `stdlib/tui/vt.sl`.

## lev, the editor

`l2 lev [FILE|DIR|-...]` (`build/lev`, `tools/lev/main.sl`) is a modal editor written in L2,
on `stdlib/text.sl` (the text: a piece table, marks, an undo tree), `stdlib/tui/tui.sl`
and `stdlib/evloop.sl`. `:help [TOPIC]` (or F1, in normal, visual and insert mode) opens
its help in the window: the modes, each mode's keys and the `:` commands (listed from
the editor's keymaps and command table, so a script's maps and commands are there
too, with what `key-doc` and `command-doc` say of them), files and recovery,
registers and the clipboard, L2 files, language servers, programs in windows,
scripting and the words a script calls. Enter follows a `|link|`, Tab goes
to the next one, Ctrl-O back, and q or Esc puts back what the window
showed. `:help KEYS` goes to a key's line (`:help gU`, `:help <C-w>`, `:help ctrl-w`),
`:help :NAME` to a command's.

`/` in the help searches all of it, and so does `:help` with words that are no name
(`:help replace in all files`). A list shows the hits as you type, the best first: the
page, the heading and the line, what matched in bold. The words may be in any order, and
the beginning of a word will do; `copy` finds yank too, `split` finds divide. A key is
found as you write it: `ctrl-w`, `C-w`, `^W`, `<C-w>`, `shift f7`. A typing mistake is
taken for the nearest word, and the list says so. Enter goes to the line, `n` and `N` to
the next hit and the one before, on whatever page they are, and Ctrl-O comes back to the
list. When the help does not have a word but the L2 documentation does, the list offers
`:docs WORD` (Ctrl-D). `?` searches the page alone. A script adds words for the same
thing with `"greet hello" help-same`; what it says with `key-doc` and `command-doc` is
found as well.

lev's keys are vi's:

- **Normal mode** moves and edits, a count before a command repeating it: the
  motions (`h j k l`, `w b e`, `0 ^ $`, `gg G`, `f t F T` with `; ,`, `%`, `{ }`,
  `H M L`, `/ ? n N * #`, marks), the operators `d c y > < g~ gu gU gc` on a motion,
  a text object (`iw aw i( a( i" a" ip ap` ...) or twice for lines, `x X D C s S
  Y p P J r ~`, `u` and Ctrl-R on an undo tree, `.` (the last change again),
  registers (`"a`, `"A` appends, `"0` the last yank, `"_` none, `"+` the system's
  clipboard through wl-copy, xclip or xsel, else OSC 52, shared between levs),
  macros (`qa`, `@a`, `@@`, `@:`), the jump list (Ctrl-O back and Tab forward over
  `G gg / n N % { }`, marks, `:N` and `gd`; its places follow the edits), folds
  (`zf zo zc za zR zM`), several cursors (Ctrl-N, Ctrl-Down).
- **Insert mode** (`i a I A o O`, a count repeating what is typed) types,
  indenting new lines as the one before; Tab inserts spaces to the next stop,
  Backspace takes them back, Ctrl-R types a register, Ctrl-N completes a word; Esc
  leaves it.
- **Visual mode** (`v` characters, `V` lines, Ctrl-V a block; `gv` the last one
  again) selects with the motions; an operator acts on the selection, `p` replaces
  it, `I` and `A` insert on each line.
- **Windows**: `:sp` and `:vs` split, Ctrl-W with `h j k l w c o` moves between
  them and closes them. Ctrl-W `+ - < > _ |` (a count for how much) and `=` size
  them, `:res [N]` and `:vert res [N]` too; Ctrl-W `x` exchanges a window with the
  next, `r` and `R` rotate a row or column of them, `K J H L` move one to the top,
  the bottom, the far left or right. Each keeps its share of the screen when the
  terminal changes size, and none gets less than a line of text and its status
  line, or a column.
- **Commands**: `:w [FILE]`, `:q`, `:wq`, `:x`, `:qa`, `:wa`, `:e [FILE|DIR]`, `:e!`,
  `:e #` (Ctrl-^), `:open`, `:r FILE`, `:r !CMD`, `:!CMD`, `:bn`, `:bp`, `:b N|NAME`,
  `:bd`, `:ls`, `:N`, `:[range]s/re/text/[flags] [count]` (vim's patterns, the flags g c n e i I &; `&`, `g&`, `:&&`, `:~` do it again), `:[range]d`, `:[range]>`,
  `:[range]<`, `:g/re/CMD`, `:v`, `:sort`, `:normal`, `:{range}!CMD` (a filter),
  tab pages (`:tabnew`, `gt`), the quickfix list (`:grep`, `:copen`, `:cn`),
  sessions (`:mksession`, `lev -S`), `:set` (`:set ts=4 sw=2 noet ic scs`,
  `:set nu?`, `:set` alone lists them). Ranges are vi's (`'<,'>`, `'a`, `.,+3`, `%`);
  Tab completes the command line.
- **Fixes**: `g.` (`:fix`) makes the fix that the message on the line knows: the
  word meant, a missing import, `==` for `=`, ... "g. fixes it" after the message says that there is
  one. A certain fix is made at once, several are shown in a list; in visual mode
  and with `:[range]fix` for all the lines. `:fixall` makes every certain fix in the
  file, checks the file again and goes on until none is left: one change for `u`.
  They are the compiler's in L2 files and the quick fixes of the language server
  (those it calls preferred are the certain ones) in others; a text not checked yet
  is checked first.
- **Files**: `lev -o/-O/-p FILES` (windows or tab pages), `+N`, `+/PAT`, `-c CMD`,
  `-R`, `-` (stdin), a directory's listing. A file something else wrote is read
  again when the buffer has no changes, and `:w` refuses to write over it (`:w!`);
  CRLF files stay CRLF. Changes not written are kept in recovery copies in
  `~/.local/state/lev/recover` (written after a pause, on a hangup, SIGTERM or a
  crash, which says where each buffer's went; `:recover` takes one), and the
  terminal is given back however lev ends.
- **Large files**: a file of 64 MB or more opens at once, also one larger than the memory
  (see **Large files** below, and `:help large`).

L2 files are highlighted (comments, strings, numbers, keywords, the names being
defined, effects), and lev knows them as `l2 lsp` does (`tools/shared/source.sl`'s
analysis of the file and its imports):

- under the windows, the stack after the token at the cursor, as `l2 stack`
  follows it (`:set nostack` hides it); `:set stackhints` shows the stack after
  each line of a word after the line (`:set stackline`: the cursor's line only);
- the words that name macros, compile-time words, `:asm` words and locals (`let`'s
  names, a named loop's) coloured by kind (`:set nowordkinds`);
- the compiler's diagnostics (`--check`, run in the background on a copy of the
  text after each `:w`, and by `:check`; opening a file runs none of its code): the place underlined, the line
  number in red or yellow, the message under the windows when the cursor is on
  its line; `]d` and `[d` go to the next and the previous one;
- `K` shows the word at the cursor's effect, file and line and comment; `gd` goes
  to its definition (in its file), Ctrl-O back;
- `:expand` shows what the macros on the cursor's line expand to (the
  compiler's `--macro-preview`);
- `g.` (or `:fix`) applies the compiler's fix for the diagnostic on the cursor's line (the
  name a did-you-mean suggests, or the import of the library an unknown word is
  in);
- `:rename NEW` renames the word at the cursor in every L2 buffer open (its uses,
  `&NAME`, its definition and its effect; one change in each), when the
  file that defines it is one of them; a local is renamed in its block alone (`n`, `n!`,
  `n+!`, `&n`, `n.x@`), and `gr` finds it there;
- `:fmt` formats the buffer as `l2 fmt` does (one change, for `u`);
- `:asm [-ON] [WORD]` shows the word's machine code in a pane at the right (the
  compiler's `--emit-asm --annotate-asm` of the buffer's text, the word's size in
  bytes and the `-O` level at the top); the pane's cursor and the source's follow
  each other by the annotations' lines, `:w` builds it again, and a build's
  errors show in the pane;
- `g[` (or `:effect`) writes the effect of the word at the cursor above it, as the compiler finds it
  in the code, with the names of its first `let`: `[*, text:str | n:int] -> [*]`;
- `:effect EFFECT` lists the words whose stack effect has EFFECT's shape
  (`:effect [*, ptr | int] -> [* | int]`: as many inputs and outputs, names
  ignored) in a picker, from the files the analysis read, or from `l2 lsp`'s
  `effect:` workspace symbols with `:set l2lsp`.

The checks run the tree's l2s (`--compiler PATH` for another).

Other languages' files get their language server (the Language Server Protocol,
JSON-RPC over the server's stdin and stdout; `:help lsp`): `clangd` for C and
C++, `rust-analyzer`, `pyright-langserver --stdio`, `gopls`,
`typescript-language-server --stdio`, and `l2 lsp` (the tree's `build/l2lsp`)
for L2 files with `:set l2lsp` (without it they keep lev's own analysis above).
One server runs per language and project root (the nearest directory with one of
the language's marker files or `.git`), started for the first file and ended
(`shutdown`, `exit`) at quit; one that ends is started again after a pause, and a
command that is not there is said once. In `init.sl`, `"zig" ".zig" "zls"
lsp-server` adds one and `NAME MARKERS lsp-root` sets its project's markers;
`:lsp` lists the servers, `:lsp restart`, `:lsp stop` and `:lsp log` act on the
buffer's. The file's changes go to it as ranges (or whole, for a server that
wants that), with `:w` and `:bd`; where the server can:

- its diagnostics show as the compiler's, with `]d` and `[d`;
- `K` its hover; `gd` and `gD` go to the definition and the declaration (several:
  the quickfix list), `gr` puts the references on the quickfix list;
- Ctrl-N and Ctrl-P in insert mode (and its trigger characters) list its
  completion; Ctrl-Y keeps a snippet, Tab then goes through its places, what is
  typed taking each one's text; Ctrl-K (and `(` `,`) shows its signature help
  under the windows, the parameter in bold;
- `:rename NEW` renames through it, in the buffers and in the files on the disk
  (a workspace edit, file creations, renames and deletions too); `:action` shows
  its code actions in a menu (for the cursor's place or a range's lines; the one
  chosen is resolved, applied, its command run); `:fmt` formats through it
  (`:'<,'>fmt` the lines, when it can);
- its inlay hints are shown after their lines' ends (`:set nohints`), its
  semantic tokens colour the text over lev's own (`:set nosemantic`), and
  `:symbols` and `:wsymbols [QUERY]` list the file's and the project's symbols in
  a picker.

Programs run in windows, on pseudo-terminals. A terminal emulator
(`stdlib/tui/vt.sl`) draws their output, so full-screen programs (vim, less, top)
work. The buffer's text is the screen, in the program's colours, after the
lines that scrolled off it:

- `:term [CMD]` runs a shell, or `sh -c CMD`.
- `:repl [FILE]` runs the compiler's REPL.
- `:patch` puts the definition at the cursor (`:[range]patch` the lines) into a running
  program built with `--live`, its errors shown in place; `:attach [PID]` chooses the
  program, `:detach` none.
- `:run` builds and runs the L2 file (`--run`).
- `:test [ARGS]` runs `l2 test`.
- `:[range]send` types lines to the REPL's window: the definition at the cursor
  when no range is given. It starts the REPL when none is running.
- `:docs [QUERY]` runs the documentation explorer; its `E` opens the entry's file in
  lev (an OSC 51 request: lev's terminals set `LEV_TERM`).
- `:db [ARGS]` builds the L2 file with `--debug` and runs it in `l2db` (`l2 db`). Each
  stop is shown in the file's window, and the debugger keeps the keys. `:break` in the
  file's window sets a breakpoint at the cursor's line. `:debug` (below) needs no prompt.

In such a window, `i` (or `a I A o O`) types to the program, and Esc goes back to
normal mode (Ctrl-\ sends an Esc to the program). Enter on a line that names a place (`FILE:LINE[:COL]`, as the compilers'
errors do) goes there, in the file's window. `:doc [WORD]` shows a word's effect,
place, comment and source in a window.

**Debugging in the text.** F9 (or `gb`, or a click in the margin) sets a breakpoint on
the line, or takes it away; Shift-F9 (`gB`, `:break if i 3 ==`) one that stops only when
the expression is not 0. F5 (`:debug [ARGS]`) builds the L2 file with `--debug` and runs
it: its output and its input have a window at the bottom (`i` there types to it), and it
stops at the breakpoints, or in `main` when there are none. At a stop:

- the file is shown with the program's line marked (`▶`), and each local's value stands
  beside the nearest line above that names it, a struct with its fields (`p = Point(x: 1, y: 2)`);
- a panel shows the calls, the locals, the watched expressions, the breakpoints and both
  stacks. Enter on a call goes there and shows its locals; `c n s f` continue and step,
  `w` asks for an expression to watch, `d` takes one (or a breakpoint) away;
- F10 goes to the next line, F11 into the words called, F12 until the word returns, F8 to
  the cursor's line, F5 on; F6 pauses a running program, Ctrl-F5 starts it again (built
  again when the text changed), Shift-F5 ends it. `:dbg CMD` does the same and more:
  `:dbg print p.x@ 2 *`, `:dbg watch EXPR`, `:dbg frame 1`, and `l2db`'s other commands.

To [go back](#going-back), Shift-F7 records the program from where it is stopped. Then
Ctrl-F10, Ctrl-F11 and Ctrl-F12 go to the line before, into the words called and to where
the word was called, F7 to the breakpoint before, and Shift-F8 to the line that last wrote
the name under the cursor (`p.x` too). In the panel `N S F C` do the same, `W` on a local
or a watched expression goes to who wrote it, and `R` records. The line is marked `◀` in
the past and the panel says `IN THE PAST`; the usual keys go forward again.

A fault is said with its place (`SIGSEGV in bad  prog.sl:5`), and so is the program's
end. The marks move with the text, also while the program runs with the text it was built
from, and `:mksession` keeps the breakpoints and the watched expressions. `:breaks` lists
the breakpoints, `:nobreak` takes the line's away (`:nobreak!` all). `:debug! PROGRAM`
debugs a program built already. `:debug --attach PID` stops a program that runs where it
is, with its threads in the panel (Enter looks at one), and Shift-F5 (`:dbg stop`) or the
end of lev leaves it running. `:debug --ct` steps through the file's macros and
compile-time words, with the same keys: a second window shows the line that the compiler
is reading (`▷`), and the panel the token, a text macro's expansion and the text emitted
([above](#debugging-compile-time-code)). lev talks to `l2db --control`; `:help debugging` has all
of it.

**Speed beside the code.** `:profile [ARGS]` builds the L2 file with `-O3 --profile`, runs
it in a window (a file of tests runs its tests; one that is neither, the program measured
last), and then shows at each hot line its share of the time and its milliseconds
(`12.0%  39 ms, 45.1% with its calls`), at each definition's first line what the whole
word took, and in the margin `▌`, red from 15% of the time and yellow from 4%. The
quickfix list has the words by their own time, the standard library's too: Enter goes
there. What is said of a word stays right while other text is edited and goes when the
word's own text changes. `:coverage [ARGS]` does the same with `--coverage`: `✗` marks the
lines that did not run, `never ran` and `2 of 9 lines ran` stand at the definitions, and
the list has the words with such lines. `:heap [ARGS]` does it with `--heap-profile`: each
line has the bytes it allocated and what of them was never freed (`4.8%  300 B in 3 blocks,
300 B in 3 never freed`), the list has the lines by their bytes, and `:heap leaks` only
those with blocks never freed. For all, `list` shows the list again, `stop` ends
a program that runs on (what it did so far is shown), `off` takes the marks away.

**What the optimizer did, beside the code.** `:optimizer` compiles the program with `-O3 --opt-notes`
in the background and says it at each line: `copied in: sq, area` (the words' code is in place of their
calls), `4 rounds at once, in vectors`, `` `steps` is called once, before the loop ``; and in yellow what
was not done and why, as `one round after the other: a division` or `` `big` is called in each round: 90
operations, and up to 64 are copied in ``. `:optimizer list` has these on the quickfix list, `:optimizer
off` takes the notes away. A note goes when its word's text changes.

**Results as you type.** `gl` on a word or a test, or on an expression selected in visual
mode, marks it: after each pause in typing it runs, and its result stands at the line's
end: the stack it leaves (`=> 7 "abc" 1.5`, `=> Point(x: 1, y: 2) Color.red`) and its output's first line, `passed` or what a
test expected and got, or a short error (`!! unknown word 'x'`). A word that takes values
asks for them; `:live 3 4 add` sets any expression at the cursor's line. The text is as it
is in the window, written or not. Only what is marked runs (a word that writes files
writes them at every pause), each run in a process of its own with 2 seconds and 1 GB at
most (`:live limit MS MB`), ended when the text changes; no mark is kept when lev ends. The
seconds are CPU time, so a busy machine stops nothing; a run that waits has five times as
long, and a test with `@timeout` its own limit. Compiling has 20 seconds of CPU time. What
takes more than a second says so at the line (`.. still compiling ...`).
`:live list` shows the marks, `:live off` takes them away.

**Lessons.** `:learn` lists the [lessons with exercises](#learning-l2-step-by-step) and opens
them.

**Binary files.** `:hex FILE` shows a file's bytes in hex and as text, whatever its size: only
what is shown is read, and nothing is changed. `h j k l`, `Ctrl-F`, `gg` and `G` move as in a
text, `:hex +0x1f0` goes to a byte, and the line below the text says what numbers the bytes
there are. `:hex FILE FORMAT` reads the file as a format described with
[format.sl](reference/stdlib.md#binary-formats-formatsl): each field has a colour, and a line
in a listing beside the bytes with its value. The cursor in one takes the other along; `w` and
`b` go to the next field and the one before, `q` closes it. `/` looks only in the bytes shown.

```
00000000  89 50 4e 47 0d 0a 1a 0a  00 00 00 0d 49 48 44 52  |.PNG........IHDR| │magic: <89504e470d0a1a0a>
00000010  00 00 00 02 00 00 00 01  08 02 00 00 00 7b 40 e8  |.............{@.| │chunks [3]
00000020  dd 00 00 00 02 74 45 58  74 61 62 33 79 84 1e 00  |.....tEXtab3y...| │  [0] PngChunk
00000030  00 00 00 49 45 4e 44 ae  42 60 82                 |...IEND.B`.|      │    size: 13
 [hex] a.png                                                         2:11  All │ [PngFile]
0x10  width: 2  (4 bytes at 0x10)
```

lev has `ElfFile`, `PngFile`, `GzipHead`, `ZipFile`, `DnsMessage` and their parts (`:hex FILE`
says when a file begins like one). Any other format comes from an L2 file that is open, or
from the one named: `:hex FILE FORMAT SOURCE.sl`; a small program is built from it to read the
file. A damaged file is shown as far as it can be read, with what is wrong and where. At most
20000 fields are listed. No `:w` writes from this view, as its text is not the file's bytes.
Of lev's other views (the help, lists, a directory, a diff, the debugger's panel, a terminal)
`:w FILE` writes a copy of the text, but never over a file that is open in lev.

**Search and replace by structure.** `:rewrite 'dup 0 ==' '0=?'` looks for a pattern of tokens
in the project's files, as [`l2 rewrite`](#search-and-replace-by-structure) does (or in the
files named after it, `%` this one, or the lines of a range). The places are listed in the
quickfix window with what would be there; `y` replaces all of them, `c` asks for each, `n`
changes nothing. The files are changed in their buffers: `u` takes one file's change back,
`:wa` saves them. Without a replacement `:rewrite` only lists the places.

**Comments.** `gcc` comments the line out (`3gcc` three), `gc` with a motion or a text object
its lines (`gcip` the paragraph), `gc` in visual mode the selection's, `:[range]comment` a
range's; `.` does it again and `u` takes it back in one step. Lines that are all comments get
their text back; when some are not, each gets a sign, so the next `gc` gives back what was
there. The signs stand at the least indentation of the lines, and empty lines stay empty.
`gcgc` takes the signs of the comment around the cursor away, and `dgc` deletes it. The sign
is the file type's: `#` for L2 (`;` in an `:asm` body), `//`, `--`, `/* */`, `<!-- -->` and so
on. `:set cms=//` or `:set cms=/*%s*/` sets it for files with the current one's extension;
a script does it with `".zig .foo" "//" comment-sign`.

**Spaces and tabs.** `:set list` shows tabs, spaces at a line's end and no-break spaces, dim;
the columns stay as they are. `:set listchars=` (`lcs`) sets the signs as in vim:
`tab:<->` (two or three), `trail:`, `nbsp:`, `space:`, `lead:`, `eol:`, `extends:`,
`precedes:`, with commas between and `\ ` for a space (`:set lcs=tab:>\ ,trail:-,eol:$`). The
default is `tab:→\ ,trail:·,nbsp:␣`. The help, terminals and `:hex` never show them.

**Large files.** A file of 64 MB or more (`:set largefile=N`, `lf`: N megabytes, 0 for never) is
mapped and not read: what the window shows and what a search goes through is read from the file
when it is needed, so a file larger than the memory opens at once and `G` and `50%` are at once
there. A line's number is known when all lines before it were counted; lev counts them while
nothing is typed (`:set nocountlines` turns that off), and `?` stands for it until then. `:N` and `NG`
count as far as line N, `:=` counts all, Ctrl-G says how much is counted. A line longer than 64 KB is
shown as several, with the byte in it on the status line. Ctrl-C stops a search, `:=` or a `:w`.
Such a file can be changed and written: the changes are in memory, and `:w` writes a new file
beside it that takes its place (the disk needs room for it). A range takes 16 MB at most, a
selection or an operator 64 MB, but `"_d` deletes any amount. What needs the whole text is off
(colours, git's signs, language servers, folds, recovery copies) or says that it does not work
there (`:fmt`, `:mcall`, `:rename`, ...). When something else writes the file, the window shows what the
file has now, and lev says so.

**A part of a word as a word of its own.** Select code in a word and type `gx`, then a
name (or `:extract NAME`): the code becomes a word of that name before the one it was in,
with its stack effect, and the name stands in its place. The program means the same as
before, and `u` takes all of it back. With `p i 8 * + @    # the cell` and `dup *` selected
in

```
        n for i in
            p i 8 * + @    # the cell
            dup *
            +
        end
```

and the name `cell-sq`, that is

```
[*, p:ptr | i:int] -> [* | any]
word cell-sq
    8 * + @    # the cell
    dup *
end
```

and `p i cell-sq` in the loop. A local the code reads is pushed before the call; one it
sets that is read later comes back and is stored after it (`n m part n! m!`). A selection
that starts or ends within a word takes it whole. When the same code is in other places of
the file, their number and lines are shown: `y` replaces them too, `n` does not, Esc
changes nothing. What cannot be a word of its own is not changed, and the message says why:
a part of a block, a `break` or `ret` out of the selection's middle, `r@` of a loop outside
it, a `defer`.

**Repeated code.** `:repeated` puts the code that is in the file several times on the
quickfix list (`:cn` `:cp` `:copen`; `:repeated!`: that of the files it imports too), and
`gR` at one of them lists its places. `gX` makes it a word: the name is asked for
(`:repeated NAME`; with `!` the word is `inline`), and all places in the file are
replaced, one step for `u`. Code that is the body of a word there is becomes a call of it.
Places in other files are counted and left alone. Then the changed words are compared with
what they were, [as `l2 extract` does](#repeated-code-made-a-word), while you go on: the
answer is the message, and `:same` shows it for each word. After an `:extract`, `:same`
starts that comparison.

lev is scripted in L2. It is built with l2s's eval (`build/libl2.a`) and its word
table, so eval'd code calls the editor's own words natively. On a terminal it
evaluates `~/.config/lev/init.sl` (or `$LEV_INIT`, or under `$XDG_CONFIG_HOME`) at start,
then `~/.config/lev/plugins/*.sl`; `-u FILE` evaluates FILE instead (`-u NONE`, nothing).
`:source FILE` evaluates a file and `:l2 CODE` a line (showing what it leaves on the
stack). The maps, commands, hooks, timers and words a script makes are its own: sourcing it
again replaces them, `:unload FILE` takes them away (the maps, commands and words they
replaced come back), and so does an error in the script, a throw at its top level included. A script maps keys and defines commands with quotations:

```
"<C-t>" q( "TODO: " insert ) nmap                 # nmap vmap omap (a motion: leaves a position)
"wrap" q( 0 cursor! "(" insert buf-text nip 1 - cursor! ")" insert ) command
"hello" q( cmd-arg message ) command              # :hello ARG
500 q( "half a second later" message ) after      # every: again and again
"date" q( let out:str code in out message end ) run-out  # what a command writes, when it has ended
"write" q( "saved " buf-path str_cat message ) on # hooks: "write", "open" (a file first shown)
"notes" q( "[notes]" "a\nb\n" pane ) command      # a window of text
"make" q( "make -j8" run ) command               # a program in a terminal window
"win" mode-define                                 # a mode: its keys first, then normal mode's
"win" "h" q( "<C-w>h" keys ) mode-map                 # (Esc or mode-leave leaves it; mode names it)
"<C-w>m" q( "win" mode-enter ) nmap
```

The script API includes `cursor`, `cursor!`, `insert`, `delete`, `buf-text`,
`line-text`, `line-count`, `cur-line`, `buf-path`, `message`, `error`, `popup`,
`pane`, `run`, `run-out`, `after`, `every`, `keys` (typed as if by the user), `mode-define`, `mode-map`, `mode-enter`,
`mode-leave`, `mode`, `key-doc` and `command-doc` (what `:help` says of a script's keys
and commands), and every other word of the editor's is callable too. What a script prints shows as
a message. An error thrown in a script (except.sl's `throw`) is reported, and so is
one that doesn't compile, a fault in its code (a bad address, a division by 0, calls
too deep), and Ctrl-C stops one that runs too long; the editor goes on. The session gets only the compile-time
words of lang/short_circuit.sl, lang/quot.sl, except.sl, lang/foreach.sl, lang/during.sl and lang/gvars.sl (`and-if`, `q(`, `try`, `range`, `during`,
`global`). Their runtime words, and any other, are the editor's own, so a script
shares the editor's heap and its `try`. A script's `import` would compile separate
copies, with state of their own.
`lev --screen ROWSxCOLS --keys KEYS FILE` runs without a terminal and prints the
screen: tools/l2tests/test_lev.sl tests it so.

## Other editors

`l2 editor vim` (or `nvim`, `emacs`, `vscode`, `helix`) installs L2 support in that
editor, with the language server; nothing is downloaded. For debugging see
[In an editor](#in-an-editor). For an unknown word that a library
defines a quick fix adds the import; other messages that know the right text (`=` for `==`, `for i` for
`for i in`, a name with a letter wrong) have one too, and those that are certain are marked preferred. The server takes `-W NAME` to turn
a lint on: with `l2 lsp -W repeated` code that is there several times is a warning with its
other places, and a quick fix makes it a word. The server's command `l2.optimizer` with the document's URI (in VS
Code "L2: Show What the Optimizer Did") compiles the document with `-O3 --opt-notes` and shows with the
inlay hints what was done at each line and what not ([the kinds](compiler.md#what-was-done-at-each-line)); given again, it stops. In Neovim:
`:lua vim.lsp.buf_request(0, 'workspace/executeCommand', { command = 'l2.optimizer', arguments = { vim.uri_from_bufnr(0) } })`. The files are in
[editors/](../editors/), and all of them indent as `l2 fmt`.
