# The compiler: `l2s`

What the options of the compiler do, and what is behind them. For how to use them step by
step see the tutorials: [Finding bugs](tutorials/debugging.md) for the checks,
[Performance](tutorials/performance.md) for the optimizer and the profiler, [Calling
C](tutorials/calling_c.md) for libraries. `l2s --help` lists the options used most, `l2s --help-all` every one, and
`l2s --help OPTION` says all about one.

- [The command line](#the-command-line)
- [From source to program](#from-source-to-program)
- [Optimization levels](#optimization-levels)
- [Running `main` in the compiler, and the leak check](#running-main-in-the-compiler-and-the-leak-check)
- [Checks in the program](#checks-in-the-program)
- [Looking into a compile](#looking-into-a-compile)
- [Debug information](#debug-information)
- [Profiles and coverage](#profiles-and-coverage)
- [The heap profile](#the-heap-profile)
- [Libraries](#libraries)
- [The cache](#the-cache)
- [The assembler](#the-assembler)
- [The linker](#the-linker)

## The command line

```bash
l2s app.sl -o app                 # an executable (a.out without -o)
l2s app.sl -O3 -o app             # optimized, for a release
l2s app.sl --run -- one two       # built, and run with two arguments
l2s app.sl --check                # only the errors and warnings
l2s app.sl --emit-asm -o app.asm  # the assembly instead
```

| Option | What it does |
|---|---|
| `-o FILE` | the name of what is built |
| `-O0` to `-O3`, `--fast-build` | how much to [optimize](#optimization-levels); the last one counts |
| `--run` | runs the program when it is built; its arguments come after `--` |
| `--watch` | builds again each time a source file changes |
| `--script` | runs it without leaving an executable |
| `--check` | reports all that can be found without running the program, and writes nothing: also words nobody calls, the stack effects, the return stack. Errors give the status 1, warnings only with `--Werror`. A file without `main` is checked as a library, all its words, and a line says so |
| `-W NAME`, `--lint` | more warnings: one lint, or all |
| `-l LIB`, `-L DIR` | links a library. `-l "libssl.so.3\|libssl.so.4"` takes the first that is installed |
| `-I DIR` | another directory for `import` |
| `-D NAME` | a name for `ifdef` |
| `-p NAME` | loads a [plugin](reference/compilation.md#plugins) before the program |
| `--stack-size BYTES`, `--rstack-size BYTES` | the size of the data and the return stack (65536 each) |
| `--strip`, `--small` | a smaller executable: without its symbol table; with fewer headers too, and without the line that says why it crashed (a stack's overflow is still told) |
| `--artifact KIND` | builds a `shared` or `static` library, an `obj` or a `module` ([below](#libraries)) |
| `--debug`, `--crash-handler`, `--check-memory`, ... | [checks](#checks-in-the-program) and [debug information](#debug-information) |
| `--profile`, `--coverage` | [where the time goes, and what runs](#profiles-and-coverage) |
| `--heap-profile` | [what each line allocates, and what is never freed](#the-heap-profile) |
| `--type-info` | the program's types [as data in it](reference/types.md#types-while-the-program-runs-langtypeinfosl) |
| `--live` | a program that [takes new words while it runs](tools.md#changing-a-program-while-it-runs) |
| `--build`, `--metaprogram FILE` | runs a [build script](reference/build.md), or a [program that decides what is compiled](reference/compilation.md#a-metaprogram-the-command-line-itself) |
| `--explain CODE` | explains a message |
| `--diagnostics-format json` (or `sarif`) | the messages for a program to read: a JSON object each on stderr (`code`, `message`, `path`, `line`, `column`, `length`, `fixes`; `end_line`, `end_column` and `related` when a lint gives them). A fix has `line`, `column`, `length` and `replacement`, and `"certain":true` when it is what was meant: a tool can make those without asking. The fixes of a message belong together, except that several imports are a choice |
| `--error-limit N` | how many errors are reported before the compiler stops (20) |
| `-v`, `-vv`, ... | tells what the compiler does |
| `--docs`, `--repl` | lists the documented words; the interactive prompt ([`l2 docs`](tools.md#the-documentation-explorer) and [`l2 repl`](tools.md#the-repl) do the same with more comfort) |

Options that contradict each other are refused. An option with a `/` after its dashes is
switched off: `--/debug` does nothing, and `-/o FILE` drops the FILE too. So you can keep it
in a long command. `argparse.sl` and the tools read their options in the same way.

## From source to program

1. The source is cut into tokens.
2. Macros and rewrites change them, and compile-time code runs, while the parser reads.
3. The stack effects and kinds are checked.
4. The words are optimized, and assembly is made of them; at `-O3` each word goes through
   an SSA form first, by default and at `-O2` the words with loops.
5. The compiler's own assembler makes machine code of it, and writes the executable.
6. The compiler's own linker adds C libraries, or makes a library.

`--emit-tokens`, `--emit-ir` and `--emit-asm` print what is there after 1, 2 and 4.
`--emit-types` prints what the check of the types (`selfhost/l2s_kind_check.sl`) finds for each
word where its effect says nothing (`selfhost/l2s_infer.sl`): a line `FILE:LINE`, name and
effect, `[*, ptr | int] -> [* | int]`, tabs between. `?` is a cell of which nothing is known, `?int`
one whose callers give ints, `=0` the first input again, `+` a text's length, `|0` a value
that may be 0.
`--annotate-asm` puts the source lines into the assembly.

## Optimization levels

| Level | What it does |
|---|---|
| no `-O` (the default) | as `-O1`, with the words the program is likely to spend its time in, those with loops, compiled through the SSA form of `-O3` ([below](#what-the-default-level-does)) |
| `-O1` | constant folding, the peephole rules, unrolling of short constant loops, the stack cache (values kept in registers within a word), inlining of small `:asm` words and of words of up to 6 operations at their calls, and the pass over the assembly |
| `-O2` | as `-O1`, but words of up to 16 operations are inlined, and a call with a constant on top inlines a word of up to 32 operations, where the constant folds into its code; a call with a known quotation on top (`&cmp quot sort_by`, `q( ... ) sort_by`) calls a copy of the word that calls the quotation's word directly, and so does a call with a word's address on top (`&cmp each_pair`) of a word that runs it with `call`; the words with loops go through the SSA form as by default, about twice as many of them |
| `-O3` | as `-O2`, with each word compiled through an SSA form: values in registers across the whole word, register calls between such words (below) |
| `-O0` | none of `-O1`'s optimizations, except that small `:asm` words are still inlined (`--no-auto-inline` stops that too); the stack-effect and extern checks stay on |
| `--fast-build` | the quickest compile: no optimization at all, not even inlining of `:asm` words, and no stack-effect or extern argument checks |

### What the default level does

Without an `-O` the compiler looks for the words that matter: those with a loop, and
those called in one (a word that runs a word's address counts as a loop around it).
It takes the ones with a loop of their own first, then those with more loops around
their calls, then the small ones called from many places, until it has 4 percent of
the program's operations, or 10000 in a small program: there most often every word that
qualifies. `-O2` does the same with 8 percent, or 20000. These words go through the
SSA form that `-O3` gives every word (the next section), with words of up to 32
operations inlined into them; the others are compiled as at `-O1`, or with `-O2`'s own
inlining. A program that spends its time in loops runs about as fast as at `-O3`. The
compile takes longer than at `-O1`: up to 40 ms for a program of some hundred
lines, less than a tenth for a large one. `-O2` takes a little longer still, and `-O3`,
which gives every word the form, about four times as long for a large program.

The choice depends on the program's text alone, so the same source gives the same
output. No word goes through the form

- at `-O1` or `-O0`, on the command line or in a `flags` line: `-O1` is the way to turn
  this off;
- with an option that checks, traces or measures the words as they are written:
  `--debug`, `--check-dstack`, `--check-rstack`, `--check-overflow`,
  `--crash-handler`, `--no-stack-check`, `--coverage`, `--profile`, `--heap-profile`, `--leak-check`,
  `--live`, `--annotate-asm`, `--fast-build`, and with one that turns an optimization off
  (`--no-peephole`, `--no-auto-inline`, ...);
- in the code of an `eval`.

`--opt-notes` says at each line of your files what was done there and what not and why ([below](#what-was-done-at-each-line)). `--ir-report` and `--dump-ir` tell of the words that went through the form.

### What `-O3` does

`-O3` is `-O2`, and then each word goes through an SSA form (static single assignment: each value
gets a name once) instead of the stack cache. Its stack values, its return-stack values (`for`
counters) and its locals become values in registers, given out over the whole word, across its
branches and loops. You need not know the rest of this section to use it.

**Inlining.** Words of up to 64 operations are copied into the word (a word into itself once), at
most 2048 operations a word.

**On values:**

- equal values are worked out once, constants are folded, and the program's own
  [laws](reference/laws.md#on-values-not-only-on-words) are used
- equal calls of a `pure` word are made once; one that a loop repeats with the same arguments is made
  before it, when the loop's first round is sure to make it before any other call (the word may
  divide by 0 or not return)
- divisions by constants are made without the step for negative numbers where branches tell that the
  dividend is 0 or more

**On memory:**

- a global's cells are read and written as `[rel label + offset]`, and a cell that is loaded, changed and
  stored back is changed in place (`add qword [mem], 1`)
- stores to cells of the data stack that nothing reads afterwards are dropped

**On branches:**

- short ones become `cmov`; one whose test is settled by a test above it is dropped
- bounds checks of one value are made one; a branch on `a and b` or `a or b` is a compare and a jump for
  each test
- a `match` on integers, or a chain of tests of one value, against at least 5 constants close together
  (over at most 4 times as many numbers) is a jump through a table
- a `match` on a string compares the length, then the bytes eight at a time
- a word's base case returns before its frame is made

**On loops:**

- what does not change is moved out of them, and the test is made at their end
- counted loops of sums become closed forms, loops that fill or copy memory become `rep stos` and
  `rep movs`
- simple loops over arrays (each element worked out by itself, sums of integers, counts of the
  elements equal to something) do 2, 4, 8 or 16 elements at once in xmm registers, where the arrays do
  not overlap in a way that would show

**Calls.** A word whose effect is known and whose code keeps to its own cells also gets a register body: its
callers pass arguments in `rdi rsi rdx rcx r8 r9` and take results from `rax rdx rcx rsi` (it keeps `rbx`
and `r14`). Its usual entry moves the cells in and out for every other caller. A call of any other word, or
of a C function, writes the stacks back to memory first; so does a call whose effect is not known (`call`
of an address). A call that is the last act of a word is a jump.

**Other parts of the language:**

- a local whose address is taken (`&x`) lives in the word's frame
- the code that a throw runs for the `defer`s of a scope is a word of its own, `NAME[defer]`
- in a word with a `try` the locals live in its frame, where they are found again after a throw

A word that the form does not take is compiled as `-O2` compiles a word without a loop. That is rare: 4 of
the 14,000 words of `l2s`. Reasons are a syscall whose number or count of arguments is not known, a list
literal of a number of values not known, a `match` whose guard returns, and ways into a join that leave
different return stacks or `let` blocks. `--o3-fallbacks` lists those words, with file, line and reason,
`--ir-report` says what came of every word, and `--dump-ir` prints the form with the registers given out.

### What was done at each line

`-O3 --opt-notes` prints a line on stderr for each thing that was done at a line of your own files, and for what
was not done:

```
app.sl:12: copied: `sq` is copied in here
app.sl:12: vectors: 4 rounds at once, in vectors
app.sl:20: once: `steps` is called once, before the loop
app.sl:31: vectors: one round after the other: a division
app.sl:40: called: `big` is called in each round: 90 operations, and up to 64 are copied in (`inline` asks for it)
```

| Kind | |
|---|---|
| `copied` | the word's code is in place of its call (not said of `inline` words, which ask for it) |
| `called` | a call in a loop that stays one, and why |
| `vectors` | how many rounds of a loop go at once; or why one goes after the other, with the line when it is another |
| `unrolled` | rounds between two tests of a loop's end (`--profile-use`) |
| `once` | a call of a `pure` word, made before the loop |
| `same` | a call of a `pure` word that was made already |
| `law` | one of the program's [laws](reference/laws.md) was used |
| `memory` | values of a word with a loop for which there was no register |
| `slower` | the word is compiled as at `-O2`, and why |

The code is the same with it and without it. In lev, `:optimizer` shows the notes beside the lines.

The steps themselves are a list, which a program or a plugin can read and change
(`ct-optimizer-steps`, see [the compile-time words](reference/compile_time_api.md)).

### Single optimizations

`--debug` builds as `-O0` whatever `-O` is given;
`--fast-build` with `-O1`, `-O2` or `-O3` is refused, and
so is `--hot-words` with `--fast-build`, `-O0` or `--no-auto-inline`. Words marked `inline` are
inlined at every level, and a call right before a word returns becomes a jump at
every level. A small `:asm` word is one of at most 8 instructions, without labels
and without `rsp`. A `word` definition is not inlined automatically when `noinline`
follows it, nor under `--check-rstack` (each word checks its own return) or
`--leak-check` (the report names the words that mapped memory). The single passes
can also be turned off: `--no-folding`, `--no-peephole` (also the stack cache),
`--no-loop-unroll`, `--no-auto-inline` (all automatic inlining, and the stack
cache), `--no-asm-opt`, `--no-gs` (see [`defer`](reference/locals.md#defer)). `--debug` turns them all off, as `-O0`.

## Running `main` in the compiler, and the leak check

`--ct-run-main` and `--script` run the program's `main` after parsing as native code.
Compile-time code (macros, immediate and `compile-time` words, parser and output words)
runs in the compile-time VM while parsing, as always; `main` is ordinary runtime code, so
it is built into a separate executable (`<temp-dir>/<name>.ctrun`, in which `CT` is 1) and
run as a child process with the compiler's stdin, stdout and stderr. Programs that switch
native stacks (`stdlib/async.sl`) therefore work in these modes, `main` runs at full
speed, and the run's exit status is the program's. A `main` already run by `compile-time
main` is not run again. The compile exits with that status (128 + N when signal N ended
`main`, as a shell reports it): `--script` builds nothing more, `--ct-run-main` goes on to build
the executable, and a failed build exits 1.

`--leak-check` runs it the same way, traced with `ptrace`: every `mmap`, `munmap` and
`mremap` system call the program's own code makes (whichever word or inline `:asm` makes
it) is recorded with the addresses and lengths passed and the result. Address ranges are
tracked as the kernel does, so unmapping the start, the end or the middle of a region, or
several regions at once, releases just that part. Mappings still alive at exit, and
unmaps or remaps of memory the program never mapped, fail the check. File descriptors are checked
the same way: those the program opens (`open`, `socket`, `accept`, `pipe`, `dup`, ...) and
does not close, and closes of descriptors that are not open, fail it too. The descriptors
it started with (stdin, stdout, stderr) are its own to close. Each problem is reported with
its call site, the word that made the system call and that word's callers:

```
[ctvm] mmap leak check failed: leaked_regions=1 leaked_bytes=4096 mmap_calls=1 ...
[ctvm]   4096 bytes at 0x7f3a5c2e1000 still mapped, mapped in mmap <- alloc <- main
[ctvm] fd leak check failed: leaked_fds=1 opened=1 closed=0 anomalies=0
[ctvm]   fd 3 (socket) still open, opened in sock_open <- main
```

A small `:asm` word is inlined into its caller, so the caller is named instead. Mappings
and descriptors made by the dynamic loader or by C libraries the program links are not
the program's and are not counted. A seccomp filter stops the program only at the system
calls the check needs, so a program doing heavy I/O runs almost at full speed, and call
sites are only worked out for what the report shows. The system calls of l2s's library
(libl2, linked into a program that evals) are left out too: its memory is kept for the
process's life.

`--leak-check` implies `--ct-run-main` and writes no executable. The compile exits
with status 1 when the check fails and with the program's own status when it passes;
the summary lines go to stderr when the check fails and to stdout when it passes:

```bash
l2s leaky.sl --leak-check
echo $?                              # 1 when something leaked
```

`--libc` cannot be combined with `--leak-check` or `--ct-run-main`.

## Checks in the program

| Option | The program stops, or reports, when |
|---|---|
| `--check-dstack` | a word is called with fewer cells than its effect names |
| `--check-rstack` | a word leaves the return stack otherwise than its effect says |
| `--check-overflow` | `+ - * neg abs inc dec shl +!` give a number that does not fit into 64 bits, but not in a word marked `wrapping` |
| `--check-memory` | a block is written past its end, or used after its `free` ([memory.md](tutorials/memory.md#overruns-and-use-after-free)); `--check-memory=full` looks at every load and store, and is slow |
| `--check-threads` | two threads touch the same memory with nothing that orders them, or take locks in different orders ([below](#data-races-and-the-order-of-locks)) |
| `--crash-handler` | it crashes: what happened, in which word and line, and its callers ([below](#what-a-crash-says)) |
| `--debug` | the same as with `--check-dstack` or `--crash-handler` |

A library adds its own checks to a build with `ifdef __L2_CHECK_DSTACK` (`--check-dstack`
and `--debug`) and `ifdef __L2_CHECK_MEMORY` (`--check-memory`), as stack.sl does; `__L2_CHECK_THREADS`,
`__L2_ORDER_THREADS` (`--check-threads=order`),
`__L2_HEAP_PROFILE` and `__L2_LEAK_CHECK` are set for the options of those names.

A program without these options has no such code in it. A stack that runs over its end
stops every program, with a line that names the stack ([machine.md](reference/machine.md#cells-and-stacks));
`--stack-guard`, the option for it, is on always.

`--check-rstack` (or `L2_CHECK_RSTACK=1`) checks that every word leaves the return stack
as its effect says (as it found it, unless an `R:` part says otherwise; see
[Stack effects](reference/definitions.md#stack-effects)), two ways. While compiling, each word's paths are
followed with their return stack depth (`for` counters, `let` frames, and the effect
of each word called, `>r` and `r>` among them), and a word that returns with another
depth than its `R:` effect gives, reaches further into its caller's return stack than
it declares (an `r@` of the caller's loop counter), or whose branches meet at
different depths, is reported:

```
warning: return stack: word 'find' returns with different return stack depths on different paths: +0 cells (at a ret), +1 cells (at its end)
```

And in the program built, every word saves `r13` on entry and compares it at each return
(with what its `R:` effect leaves, or takes, allowed; one that is not known is not
compared);
a mismatch prints `error: return stack changed by word: NAME` and exits with status 134.
A loop that moves a varying number of cells to the return stack and back in another loop
cannot be followed while compiling and is left to the run-time check. Words that use
`jmp` are not checked.

`L2_CHECK_RSTACK` set to anything but an empty string, `0`, `false` or `no` turns the
check on as the flag does, so a whole run can be checked without
changing its command lines (`L2_CHECK_RSTACK=1 build/l2tests/l2test`). While it is on, no
`word` is inlined automatically, since each word checks its own returns. Without the
check, a word that leaves cells on the return stack still returns to its caller (return
addresses are on the native stack, `rsp`, not on the return stack); the stray cells
stay behind and upset the caller's `r@`, `r>` or `for` counter instead.

### Data races and the order of locks

`--check-threads` is for programs that use `threads.sl`:

```l2
import stdlib.sl
import threads.sl
global hits

[* | arg:any] -> [* | int]
word add
    drop 1000 for 1 hits+! end 0
end

word main
    &add 0 thread_spawn ignore &add 0 thread_spawn ignore
    thread_free thread_free
    hits @ puti cr
    0
end
```

```
$ l2s hits.sl --check-threads --run
threadcheck: data race on the global 'hits'
  thread 1 (started in main (hits.sl:11)) wrote it in add (hits.sl:7), holding no lock
  thread 2 (started in main (hits.sl:11)) wrote it in add (hits.sl:7), holding no lock
  (nothing makes one of them wait for the other)
2000
threadcheck: 1 data race
```

The sum was right this time. The race is reported all the same: what counts is that
nothing makes one thread wait for the other, not that they met. Each pair of places is
reported once, on standard error, and a program that ends with 0 ends with 1 instead.

A race is two accesses of the same bytes by two threads, at least one of them a write,
with no order between them. Orders are made by everything in `threads.sl` (starting and
joining a thread, mutexes, condition variables, semaphores, channels, wait groups,
`once`, read-write locks), by the `atomic_` words, and by system calls: what a thread did
before a `write` to a pipe is before what follows a `read`. An atomic access and a plain
one of the same cell with no order between them are a race too. A `free` counts as a
write of the whole block.

Locks taken in different orders are reported even when no thread got stuck:

```
threadcheck: locks taken in different orders: 2 threads can each wait for the next for ever
  thread 1 (started in main (pay.sl:15)) took the lock 'from' in move (pay.sl:7),
    then the lock 'to' in move (pay.sl:7)
  thread 2 (started in main (pay.sl:16)) took the lock 'to' in back (pay.sl:11),
    then the lock 'from' in back (pay.sl:11)
```

There is no report when the two cannot happen at once: a third lock is held both times, or
one thread ended before the other started. Reported too: a mutex locked twice by its
thread (the program would wait for ever, so it ends there), unlocked by a thread that
does not hold it, or not locked at all.

`:asm` code is not looked into. Code with a lock or a wait of its own says what it does with
the `thread_note_` words of `threads.sl` ([stdlib.md](reference/stdlib.md#telling---check-threads-what-orders-what)),
and `thread_note_races` marks memory where races are on purpose. Those words do nothing
in other builds.

Good to know:

- Only code that ran is checked. Use it with the tests.
- One lock for a flag that another thread asks for again and again orders the memory, but not
  the locks: `thread_note_release` and `thread_note_acquire` say so when that gives a
  wrong report.
- C functions' accesses are not seen, nor are those of `libl2`'s `eval`.
- The four newest accesses of each 8 bytes are kept, so a race of accesses far apart, with
  many others between, can be missed.
- Work on shared memory runs about 15 times slower, locks and the heap about 6 times, and
  arithmetic on the stack as before. Each 8 bytes that threads touch take 64 bytes more.
- It works at each `-O` level and with `--check-memory`. For a library, or a program that does
  not import `threads.sl`, it does nothing. A program built without it has the same code as
  ever.

`--check-threads=order` is something else, for [`l2 db --order`](tools.md#going-back), which tries
the orders in which the threads can run: it checks nothing, but gives the program a place before each load and store where the debugger can
change from one thread to another. Without the debugger the program does what it always does.

### What a crash says

Every program says in a line why it crashed (`error: division by zero`, `error: segmentation fault:
address 0, or one near it, was used`, `error: data stack overflow`).
One built with `--crash-handler` or `--debug` also tells where:

```text
error: segmentation fault in word next at list.sl:4: reading address 8 (a null pointer?)
  called from length at list.sl:9
  called from main at list.sl:14
data stack: 1 cell
```

It says whether an address was read, written or executed. For an address near 0, for one that no
program has (a number taken for an address), for a string literal that was written to and for
the end of a mapped file it says what it may be. A division by zero is called that, as is one
whose quotient does not fit (the smallest number divided by -1), an illegal instruction, and a stack
that ran over. A path under the directory the program runs in is shortened.

- A word that the compiler copied into its caller is named as if it was called. With `--debug` a
  macro is named too; a word marked `inline` is then not, and its code has the line of its call.
- A word whose last act is to call another word is left with a jump, at every level. It has no
  frame then, and is not in the list.
- A word that calls itself is one line, with how many times. Of a longer list the first twelve
  lines and the last four are shown.
- An `:asm` word has the line where it is defined.
- The report does not need the program's stack, and goes on when the stack or the program's data is
  destroyed: it leaves out what it cannot read, and says so.
- Then the program ends by the signal, as it would without the report.

A path in the compiler's own library is told from the compiler's directory (`stdlib/core/mem.sl`).

What it costs: the program's code is the same and as fast. A program is about 10 KB larger, and has
12 bytes for each piece of code from another line, in read-only data: `l2 top`, a program of 900 KB, has
1.5 MB with `--crash-handler`. With `-O3`, which mixes the lines more, it has 2.2 MB. The build takes
a few percent longer. A build without the two options has nothing of it.

## Looking into a compile

```bash
# Print each macro expansion and rewrite, at its source location
l2s source.sl --macro-preview

# Show timing for each macro expansion
l2s source.sl --macro-profile

# Print expanded source after macros/CT execution
l2s source.sl --no-artifact --preview

# Write detailed profile to file
l2s source.sl --macro-profile build/profile.txt

# Time the words compile-time code runs; print the stack each time it runs WORD
l2s source.sl --ct-profile
l2s source.sl --ct-break WORD
# Step through it, with breakpoints, the locals and the line being read
l2 db --ct source.sl

# Where the compile's time went: phases (files and imports, checks, passes,
# emission, backend), the slowest definitions and compile-time words
l2s source.sl --time-report --no-artifact
l2s source.sl --time-report report.json --time-report-format json
# Compile-time code's collapsed stacks, for flame graph tools
l2s source.sl --time-report-stacks ct.folded --no-artifact
```

[`l2 db --ct`](tools.md#debugging-compile-time-code) runs the compiler with
`--ct-control IN,OUT`: commands (`go step`, `break 1 WORD`, `eval 0 EXPR`) come on the open
descriptor IN, and each stop is a line of JSON on OUT. The header of
`selfhost/l2s_ctdebug.sl` lists them. Without the option nothing of it runs.

## Debug information

Debug the built program with gdb or perf:

```bash
# Source lines for gdb; the crash handler, stack guards and checks too
l2s source.sl --debug -o prog
l2 debug source.sl                    # the same, under gdb
l2 db source.sl                       # the same, under l2db (no gdb needed)

# A crash reported with the word and the line, and the words that called it
l2s source.sl --crash-handler -o prog

# perf's call graphs follow the words
perf record --call-graph dwarf ./prog
```

l2s's `--debug`, `--crash-handler` and `--profile` builds carry a frame table
(`__l2_frames`: how far rsp is from the return address at each point of the code,
read from the assembly it writes) and the same information as DWARF call frame
information in `.debug_frame` (which valgrind reads too), so gdb's `bt`, `up` and
`finish` and perf's `--call-graph dwarf` unwind through the program's words at every
optimization level: through `let` locals, the registers -O3 pushes (their values in
the callers' frames) and C calls. Where the frame is not known the return address is
undefined and the unwinder stops rather than guessing. The crash handler walks the
same table, and has one more for the lines (`__l2_lines`). A default build has none of them.

A `--debug` program has a build id (the note `NT_GNU_BUILD_ID`, as `readelf -n` shows it), computed
from its contents: the same source gives the same id, any change another one. By it gdb, `coredumpctl`
and [l2db](tools.md#a-program-that-crashed) tell which program a core file belongs to. Other programs have
none; `-Wl,--build-id` gives them one with `--linker ld` or `cc`.

Its `--debug` and `--crash-handler` programs also carry `.debug_info`: each word is a
function named as the word (-O3's register body and the plain one alike), so gdb's `bt`
shows `sumsq () at prog.sl:6` and not an internal label, and `break sumsq` stops at the word.
`--debug` adds `.debug_line`, the source line of each word's code: `break prog.sl:12`,
`list`, `step` (into a word) and `next` (over one) work as in C, and code the compiler
made (the runtime, `_start`) has no line, so `step` goes past it. A macro's code has
the lines of the macro's body, in a function of the macro's name inlined where it is
called: `bt` shows it as a frame, `step` goes into it, `next` and `finish` over it,
and `break MACRO` or a line of its body stops in each of its expansions. An argument's
code is the caller's, at the caller's line. The locals of `let` and a named
`for`'s index are its variables, in the callers' frames too (`info locals`, `print s`;
a `str` is a struct of its length and
address, a `p:Point` the address of its struct: `print *p`; an enum, `bits` or a variant's
case has its name). The compiler writes
all of it as data in the assembly, so the own assembler writes the program with it and
nasm needs no `-g`; an object's or a library's `--debug` build has it too (its words
named, its relocations in `.rela.debug_*`), for the program that links it. gdb stops `bt` at `main`; `set backtrace past-main on` shows `_start` too.

```
$ l2s prog.sl --debug -o prog && gdb -q prog
(gdb) break sq
Breakpoint 1 at 0x40029d: file prog.sl, line 3.
(gdb) run
Breakpoint 1, sq () at prog.sl:3
3           dup *
(gdb) bt
#0  sq () at prog.sl:3
#1  0x00000000004002f5 in sumsq () at prog.sl:6
#2  0x0000000000400358 in main () at prog.sl:12
(gdb) finish
sumsq () at prog.sl:7
7           swap sq
(gdb) next
8           +
(gdb) step
main () at prog.sl:13
13          puti cr
```

[`l2db`](tools.md#the-debugger-l2db) is a debugger that reads the same data.

## Profiles and coverage

```bash
l2 prof source.sl                     # build with --profile, run, report the busiest words
l2s source.sl --profile -o prog && ./prog && build/l2prof prog --tree
l2 cov source.sl                      # build with --coverage, run, report the lines run
```

A `--profile` build samples the program every millisecond of its CPU time into
`l2prof.out`: the address it runs at and the return addresses of the words it is in,
up to 64 deep, found with the frame table. `build/l2prof PROGRAM` (tools/prof/main.sl) reports each
word's own time and its total (with its callees); `--callers WORD`, `--callees WORD`,
`--chains` (the busiest words' commonest caller chains), `--tree` (the call tree),
`--time` (a picture of when the busiest words ran),
`--collapsed FILE` (collapsed stacks for flame graph tools) and `--lines` (source lines,
for a `--debug` build) look closer. `--hot FILE` writes the busiest words to a file
that `--hot-words FILE` takes: those words are then inlined at their calls (up to 32
operations). An `-O3 --profile` build's `l2prof.out` has the program's source lines too:
`-O3 --profile-use l2prof.out` inlines larger words where the program spent its time
and unrolls the loops it was in (`--profile-layout` also writes the code it never ran
after the rest). The profile goes by the lines' text, so it stays good for the lines not changed since.
A `--coverage` build records the source lines it reaches in `l2cov.out`
and lists them in `PROGRAM.covmap`; `l2 cov FILE` (or `build/l2cov PROGRAM`) reports the lines and the
words that ran and those that did not. `--lcov FILE` writes the lines to a file as well, in the
format of lcov (`coverage.info`) that editors and other programs read:

```bash
l2 cov --lcov coverage.info source.sl
```

## The heap profile

```bash
l2 prof --heap source.sl              # build with --heap-profile, run, report
l2 prof --heap --leaks source.sl      # only what was never freed
l2s source.sl --heap-profile -o prog && ./prog && build/l2prof --heap prog --paths
l2 prof --heap --attach PID           # a program that runs: what has grown
```

A `--heap-profile` build counts every block it allocates, by the calls that led there, in
`l2heap.out`:

```text
6.1 KB in 23 blocks allocated, 600 B in use at most, 300 B in 3 blocks never freed

 allocated    times      peak    in use   blocks  line
    5.8 KB       20     300 B       0 B        0  prog.sl:11  churns
     300 B        3     300 B     300 B        3  prog.sl:5  keeps
```

`allocated` and `times` are all the line ever got, `peak` is what it had when the program
used the most, `in use` what was not freed at the end. A block counts for the line of your
own files that asked for it: `str_cat` in your word is that word's line, not one of the
stdlib. `--paths` shows each way there, `--at FILE:LINE` only those of one line; `--leaks`
leaves what was not freed, `--by times`, `peak` or `use` sorts by another column.

- Counted are the blocks of `halloc` and `alloc` and all that is made of them (strings,
  arrays, maps). `hrealloc` frees the old block and allocates the new one, at its own line.
  What an arena, a pool or slab hands out is in a table of its own; their chunks are the
  memory, so an arena that is freed has no leaks. C's `malloc` and mappings made with
  `mmap` are not counted.
- The file is right whenever the program ends: by `exit`, a signal, `kill -9` or an
  uncaught `throw`. Every thread is counted, also when another one frees its block. A child
  made with `fork` that allocates writes `l2heap.out.PID`, which starts with the blocks it
  was born with.
- A block allocated and freed takes 0.1 to 0.3 microseconds more, and without an `-O` the
  words with loops run as at `-O1`. A program that allocates a lot takes two to six times
  as long. A program built without the option has nothing of it.
- `--attach PID` reads the file of a program that runs, which goes on undisturbed. The
  first look shows what is in use, each later one what has grown since the one before
  (kept in `l2heap.out.last`); `--every 60` looks each minute. So a server that leaks
  slowly shows the line. `--heap-profile` goes with `-O3`.
- It does not go with `--profile`, `--check-memory` or `--leak-check`.

## Libraries

```bash
l2s geo.sl --artifact shared --c-abi --emit-header   # libgeo.so and libgeo.h
l2s geo.sl --artifact static                         # libgeo.a, for L2 programs
```

`--c-abi` makes the words of the file C functions. With `--emit-header` they have their own
names and C's types; the reference has [the rules](reference/c.md#a-librarys-c-header). Without
it each has the name `l2_NAME` and takes the number of its arguments first:
`l2_add2(2, a, b)`.

A library has all words of the file. `--library-dce` leaves only what the words marked
`preserve` need. `--extern-runtime` leaves out the stacks, which the program that links the
library then brings.

## The cache

`l2s` does not compile an unchanged program again:

- **Build cache**: the whole assembly of a compile is kept in `<temp>/.l2cache/l2s`
  (`$L2_CACHE_DIR/l2s` when that is set), valid while the options, the compiler and
  every file the compile read are the same, and the environment variables its compile-time
  code asked `getenv` for (`-v 1` reports a hit)
- **Image of the program's start** (Linux 6.7 and later): when a file of the program was edited, what comes
  before the edit is not read again. `l2s` goes on from its memory at one of two places:
  after the imports the program's file starts with, or just before the form that was edited
  last (a definition, or the `import` that reads the edited file). The image for the second
  place is written when it was edited twice, so the third edit there is the first fast one.
  The program and the messages are those of a
  full compile
- **Incremental steps**: the `.asm` is rewritten only when its text changes, and the
  assembler and the linker run only when their inputs changed

Use `--no-cache` to skip the build cache (but keep the incremental steps). Use `--force`
to rebuild from scratch.

An image is written by a process of its own, after the second compile of a program, when
200 KB of text or more come before the place, and 100 KB more than before the other one.
Only the contents of the files count: one that is written again with the text it had
changes nothing. An image takes 15 to 30 MB in the cache's directory, 110 for a program as
large as lev; all images together take at most half of what the cache may hold
(`L2_CACHE_MAX_MB`, 512 when not set, 0 for no limit), and those used longest ago go first. There is none
when compile-time code before the place looks at the text that follows (`ct-parser-remaining`, say; `ct-parser-inject-end` does
not). After an edit of a line for the preprocessor (`flags`, `define`, `ifdef`...) the
program is compiled from nothing. The variable `L2_PREFIX_IMAGE` changes it: `off` uses
and writes no images, `check` compiles from nothing too and stops with an error if the
assembly is another, `wait` has `l2s` end after the image is written, `why` tells on
standard error which image is used or written, or why there is none. `-v 1` tells that
too, but uses and writes none itself.

`--clean [SOURCE]` removes the compiler's files from its directory for temporary files.
The caches in the home folder have a limit of their own, by the same variable: see
[What L2 keeps in your home folder](tools.md#what-l2-keeps-in-your-home-folder).

Warnings are told for every file of a program, the ones it imports too, each once. Those
in l2's own `stdlib/`, the directory beside the compiler (`L2_ROOT`), are left
out: they are nothing a program can mend. A program that is itself below that
directory, as those of l2's repository, is told them all.

The warnings of a compile are kept with its result and shown again each time, in colours
when the terminal takes them (with `--diagnostics-format json`: the same records). A result
of `--check` is kept too. A compile with errors is not kept, nor one whose compile-time
code reads or changes something the cache does not follow (files, the clock, processes: see
[Compile-time API](reference/compile_time_api.md)).

The stack checks of a large program (5000 words or more) are made by a second process beside the
one that makes the code, when a processor is free for it: 12 % less time for lev. Not with `-O3`, nor
with options that need both in one. `L2_SPLIT=0` leaves it out, `L2_SPLIT=N` takes another number of words.

At `-O3`, where most of the time goes into the words' code, several processes write it: one, and one more
for each processor that is free, at most 8. With six processors free lev takes 1.8 s in place of 3.8, the
compiler itself 2.8 in place of 5.6, and a tenth more memory in all. The program is the same, byte for
byte, whatever their number. A program of fewer than 400 words is written by one process, and so is one
built with options that follow the words as they are written (`--profile`, `--coverage`, `--leak-check`),
or whose compile-time code calls C functions. `L2_JOBS=N` sets the number of processes: `L2_JOBS=1` is one,
as for a machine that is to stay free for something else.

## The assembler

l2s assembles the program with its own assembler and writes the executable
itself (an object that the own linker links when the program has externs or libraries,
or for `--artifact`, `--pie` and `--libc`). The encoder writes nasm's bytes for every
instruction nasm takes in 64-bit mode: the common ones by hand-written cases, the rest
from nasm's instruction table (`tools/gen/x86_table.sl` turns nasm's `insns.dat` into
it), matched and encoded as nasm does (`tools/l2tests/test_x86_encoder.sl` checks it against
nasm). `--backend nasm` (or `L2_BACKEND=nasm`) uses `nasm` instead, as does
any program the own assembler cannot build.

l2s assembles the body of an `:asm` word compile-time code runs with its own assembler
(the native encoder, the default backend's); an instruction it rejects is the error
`[ct-asm-failed] the own assembler failed for word 'NAME': ...` (the encoder's reason,
then the body as the compile-time wrapper gives it).

With nasm (`--backend nasm`), large executables are assembled
by several nasm processes at once: whole word definitions that cannot fall through into
each other are split into parts, labels used across parts get hidden aliases, and `ld -r`
joins the parts into the usual object file. Anything unusual (nasm macros, alignment or
data directives inside a word, exported labels, a part that fails or warns, a build with
the frame table of `--profile` or `--crash-handler`) assembles the file in one piece
instead, so errors and warnings are nasm's own. `L2_NASM_PARALLEL=0` turns it off.

## The linker

The own linker (`--linker own`, the default; `L2_LINKER` sets another) links the
object with the libraries the command line gives (`-l`, `-L`, archives, objects and
shared libraries, GNU linker scripts such as `libc.so`'s) into a dynamically linked
executable or PIE (`PT_INTERP`, `PT_DYNAMIC`, a lazy PLT and a GOT, copy relocations
for C data such as `stdout`, thread-local storage with `PT_TLS` and ld's relaxations
of an executable's TLS code) or a shared library, and writes `--artifact static`'s
archive with its symbol index itself. With `--libc` it adds the C library's start
(`__libc_start_main`) itself. Its output has `DT_HASH` and `DT_GNU_HASH` tables,
records the versions of the symbols it binds to versioned libraries such as libc
(as ld's output does), and its GOT is read-only once it is relocated
(`PT_GNU_RELRO`; `-Wl,-z,now` binds every function at start and makes `.got.plt`
read-only too, `-Wl,-z,norelro` leaves it writable). It links REL objects too, and
read-only data with addresses in a shared library or PIE (`DT_TEXTREL`, with ld's
warning; an error with `-Wl,-z,text`). What it cannot link (an `-Wl` option it does
not know, a thin archive, a linker script command other than `GROUP`, `INPUT`,
`AS_NEEDED`, `SEARCH_DIR`, `OUTPUT_FORMAT` and `OUTPUT_ARCH`) goes to `ld` (`cc` with
`--libc`), said with `-v`, or is an error with `--linker own`. The `-Wl` options it
knows: `-rpath`, `-soname`, `-dynamic-linker`, `--no-undefined` (`-z defs`),
`-z now`/`lazy`, `-z relro`/`norelro`, `-z text`/`notext`, `-z nodelete`, `-z origin`,
`--as-needed`, `--export-dynamic` (`-E`), `--hash-style`, `--enable-new-dtags` and
`--disable-new-dtags`, `-Bstatic`/`-Bdynamic`, `-L`, `-l`, and some that change nothing
it writes (`--start-group`, `--end-group`, `--gc-sections`, `--build-id`, `-O1`). `--linker ld` links with ld (cc with
`--libc`, ar for an archive) as before, `--linker cc` with cc.
`tools/l2tests/test_own_linker.sl` builds programs and libraries with both and
compares them.
