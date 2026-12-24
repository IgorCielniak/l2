# Self-hosted L2

This directory holds two compilers for L2 written in L2, each of which compiles
itself. `l2s_min.sl` is the smallest such compiler, for a small subset of the
language. `l2s.sl` (l2s) is L2's compiler. It began as a second implementation of
`l2c` (`main.c`), the compiler in C, which is now retired: it takes the whole
language and l2c's options, its optimizer is l2c's (its `-O3` SSA form and the
table-driven part of its x86-64 encoder are main.c's code translated into L2), and
it builds programs with its own assembler. A checkout builds it from its seed (see
[Bootstrapping](#bootstrapping)), the test suite runs through it (`make matrix`, see
[Tests](#tests)), and its library, `libl2s`, is `libl2`, the eval library programs
link.

## What is here

| File | What it is |
|---|---|
| `l2s_min.sl` | The smallest self-hosting compiler (about 500 lines): `word`, `:asm`, `if`/`else`, `while`, decimal integers, strings, comments. It reads the source on stdin. |
| `l2s.sl` | The larger compiler (about 64,000 lines; with the two files below, about 87,000), which takes the language as l2c does. It is written with the stdlib, its system calls the stdlib's `syscall.NAME` words (its own `:asm` words are the entry points of the code it runs and its assembler's hot loops), and it needs no fixed addresses: it runs as a PIE too. Each of its tables has a slot of its own in one region of address space (eight times what it once had, 64 MiB at least, given memory only as it is used), with a guard page at its end, so a table that fills its slot stops l2s with the table's name (`l2s: out of room: its table 'dict' is full`) instead of writing over the next. It takes the file to compile as its argument (or reads stdin) and builds the program with its own assembler (and `ld` when it links), or with `nasm` and `ld` as l2c does (`--backend nasm`); `l2s --help` lists its options. |
| `l2s_ssa.sl` | The C world of the translated code below: its memory model, the C library functions it calls, and l2c's structures (words, definitions, ops) made from l2s's dictionary and ops. `l2s.sl` imports it. |
| `l2s_ssa_c.sl` | l2c's `-O3` SSA form and the table-driven part of its x86-64 encoder, in L2 (translated from main.c once, edited by hand since; main.c's are frozen with l2c). |
| `libl2s.sl` | `l2s.sl` as a library with libl2's C API (`libs/l2.h`) and the L2 words of `stdlib/eval.sl`: eval'd text compiled by l2s into memory and run natively (see [As a library: eval](#as-a-library-eval)). `tools/build_libl2s.sh` builds `build/libl2s.a` and `build/libl2s.so` (`--l2-only`, or `make libl2s-l2`: `build/libl2s-l2.a`, without the C API). |
| `hello.sl` | `import stdlib.sl` and a `main` that prints `hello`. |
| `tests/` | `features.sl` (each construct `l2s.sl` takes) and `out.sl`, which it imports. |
| `seed/` | l2s's seed, committed: `l2s`, the executable a checkout's `selfhost/l2s` is built from, and `l2s.asm`, its assembly (see [Bootstrapping](#bootstrapping)). |

Both compilers write NASM x86-64 assembly for Linux with the same conventions as `l2c`
(`l2s.sl` then assembles it itself, unless `--emit-asm` asks for the assembly):
- `r12` holds the data stack and `r13` the return stack;
- a `with` block's frame lives on the return stack and in `rbp`;
- `sys_argc` and `sys_argv` are set before `main` runs;
- the value `main` leaves, if any, is the exit code.

## Bootstrapping

`selfhost/l2s` is not kept in the repository; its seed is. `seed/l2s` is a static
x86-64 executable, an l2s built from an earlier `l2s.sl` (its fixed point, at
`-O3`), and `seed/l2s.asm` its assembly (the `--emit-asm` of the same build). No
other compiler is needed: a fresh checkout's `selfhost/l2s` is built from the seed
by `tools/bootstrap_l2s.sh`. The seed builds `l2s.sl` at `-O3` into stage 1, each
stage builds the next, and the first stage that is byte for byte the compiler that
built it (within five builds), l2s's fixed point, becomes `selfhost/l2s`.

`./build.sh` runs it when `selfhost/l2s` is missing or older than its sources
(`l2s.sl`, `l2s_ssa.sl`, `l2s_ssa_c.sl`, `libl2s.sl`), the stdlib or the seed; `make`
and `tools/build_l2_lib.sh` when it is missing (they keep one that is there);
`tools/build_l2_lib.sh --rebuild` always.

```bash
tools/bootstrap_l2s.sh                          # selfhost/seed/l2s -> selfhost/l2s
tools/bootstrap_l2s.sh --seed X -o OUT          # another seed, another output
tools/bootstrap_l2s.sh --stages DIR             # the stages kept in DIR (else in
                                                # build/l2s_stages, removed after)
```

By hand (l2s finds the repository's `stdlib/` by looking up from its executable's
directory, so build the stages inside the repository; `L2_ROOT` names another
tree):

```bash
cd selfhost
seed/l2s l2s.sl -O3 -o l2s1                     # stage 1, built by the seed
./l2s1 l2s.sl -O3 -o l2s2 && cmp l2s1 l2s2      # stage 2: the same file, a fixed point
                                                # (else stage 3, by stage 2)
./l2s1 l2s.sl -O3 --emit-asm -o l2s1.asm        # stage 1's assembly
./l2s2 l2s.sl -O3 --emit-asm -o - | cmp - l2s1.asm   # the same text again

./l2s1 hello.sl -o hello && ./hello             # the stdlib, compiled by l2s
./l2s1 hello.sl --run                           # the same, built and run
```

A compiler built from `l2s.sl` writes the same text however it was built
(`tools/l2tests/test_selfhost.sl` checks stage 0 built at `-O0` to `-O3`), so stage
2 is always the fixed point, and stage 1 already is when the seed was made from the
current `l2s.sl`. Build l2s at `-O3`: an l2s built at the default level compiles itself
about twice as slowly (see [Performance](#performance)). `tools/build_libl2s.sh`
builds l2s's library at `-O3` too.

### The seed

The seed changes only when it has to: before `l2s.sl`, or the stdlib it imports,
uses syntax or a word the seed does not have. Otherwise it is left as it is, and an
older seed builds the current `l2s.sl`. To use something new in `l2s.sl`:

1. add the feature to `l2s.sl` (and the stdlib) without using it there;
2. build (`./build.sh`): the current seed builds that `l2s.sl`;
3. run `tools/refresh_seed.sh` (from `selfhost/l2s`, or `--from L2S`): it builds
   `l2s.sl` to its fixed point at `-O3` (`tools/bootstrap_l2s.sh`), writes that
   and its `--emit-asm` as the new `seed/l2s` and `seed/l2s.asm`, and checks that the
   new seed builds `l2s.sl` into itself;
4. commit both files (`git add selfhost/seed/l2s selfhost/seed/l2s.asm`);
5. then use the feature in `l2s.sl`.

The assembly makes the seed again without trusting the executable (to audit it, or
where a committed binary is not wanted), with nasm and ld:

```bash
nasm -O1 -f elf64 --before '%use smartalign' --before 'alignmode p6' \
    -o l2s.o selfhost/seed/l2s.asm && ld -z noexecstack -o l2s l2s.o
```

`-O1` keeps conditional jumps in their long form: it takes about ten seconds, where
nasm's passes that shorten them take some twenty minutes on the whole file. The
executable is larger than the seed and builds `l2s.sl` byte for byte as the seed
does, to the same fixed point. `tools/l2tests/test_seed.sl` checks both forms: the
executable reaches `selfhost/l2s` through `tools/bootstrap_l2s.sh`, and the one
from the assembly builds `l2s.sl` as the executable does. When it fails, the seed
no longer builds `l2s.sl` (refresh it, as above) or `selfhost/l2s` is not what the
seed builds (`./build.sh` builds it again).

## Options

As l2c's: `l2s [options] [SOURCE.sl] [-- program arguments]`. By default it
builds an executable, `a.out` unless `-o` names the output, with its own
assembler (`ld` links a program that calls C functions, with libc and libm).

- `--emit-asm` writes the assembly instead (`STEM.asm`, or stdout with `-o -`).
- `--artifact shared|static|obj|module` builds `libSTEM.so`, `libSTEM.a` (with
  `ar`) or `STEM.o`; `--c-abi` adds C wrappers and a header beside the output.
- `-l LIB` (`-l m`, `-l libfoo.so`, or a path), `-L DIR`, `-Wl,...` and `.o`, `.a`
  and `.so` files go to the linker.
- `--run` runs the program it built with the arguments after `--`, and exits with
  its status.
- `--backend native`, the default (`L2_BACKEND` names another when `--backend`
  is not given: `nasm` or `keystone`), assembles with l2s's own assembler and
  ELF writer, a port of l2c's (its
  native encoder, not keystone): a program that needs no linker becomes an
  executable without `nasm` or `ld`, and any other (one calling C functions,
  `--artifact obj|shared|static`, `--libc`, `--pie`, `-l`) an object that `ld`
  or `ar` then takes. Its encoder is l2c's: the instructions the hand-written
  cases do not cover are encoded from nasm's instruction table by l2c's table
  encoder, in L2 (`l2s_ssa_c.sl`), so
  it writes nasm's bytes for every instruction nasm takes in 64-bit mode. What
  it does not take goes to `nasm` (the `--debug` build of an object or a
  library; an instruction nasm rejects too), with l2c's line `[info] backend
  native: WHY; using nasm` when native was asked for; as the default it goes
  quietly. `--backend keystone` has keystone (`tools/vendor/libkeystone.a`,
  linked into the helper that calls C at compile time) encode each
  instruction that names no symbol, as l2c does, and the native encoder the
  rest. `-v 1` prints its phases' times.
- `-I DIR`, `-D NAME`, and l2c's checks, tables and run options (below).
- `--check` compiles without writing anything; `--error-limit N`,
  `--ct-max-depth N` and `--macro-expansion-limit N` set l2c's limits;
  `--stack-size` and `--rstack-size` the stacks' sizes (64 KiB by default, as l2c's);
  `--strip` (and `--small`) drops the symbol table; `--no-events` turns the
  compiler's events off, `--no-events-json` only their stream.
- `--diagnostics-format json|sarif` reports the errors and notices as records,
  as l2c's (a JSON object a line, with fix-its, or one SARIF log at the end).
- l2c's lints: `-W NAME` (self-recursion, unreachable, idiom, typed-effects,
  exit-code, main-effect, unused, unused-import, redefine), `-W all` and
  `--lint` report what l2c's report, on the definitions of the program's own
  files (not those of a directory named `stdlib`); `--Werror` makes them
  errors.  The words compile-time code runs (immediate, compile-only, an event's
  handler) are not linted, nor the definitions a macro's text makes.  `-W
  no-NAME` turns one off.
- l2s's own warning `-W implicit-compile-only`, on by default: a word made
  compile-only only by a compile-only word it calls, which the program does not
  reach, reported at that call (an immediate word's, with a note, when the
  call is in the code it emitted).
- `--check-references` reports the unknown words every definition names, run
  or not, as l2c's.
- l2c's stack checks: every definition's data stack effect is followed on its
  operations (its paths, the effects of the words it calls, an `:asm` word's
  read from its moves of r12, the compile-time built-ins' from the table
  in l2s.sl, `CT EFFECTS`) and checked against its
  `[...] -> [...]` comment, a declared effect and its match guards, as l2c
  warns (`--no-stack-check` and `--fast-build` turn it off); `--check-rstack`
  checks the return stack too.  Then the calls of the words `main` reaches
  that take more values than are there, and C functions given too few
  arguments, are told on stdout, as l2c's (`--no-extern-type-check` turns the
  latter off).  The words compile-time code runs are not followed.
- `--script` is `--no-artifact --ct-run-main`; `--ct-argv ARG` gives the program
  it runs an argument.
- `--emit-tokens` prints the source file's tokens and `--explain CODE` what a
  diagnostic code means, as l2c's (the same texts, in l2s.sl's
  `DIAGNOSTIC EXPLAIN` table); `--emit-ir` prints the ops of the definitions of
  the program's own files as l2c's does (the same text for every program of
  `tests/`, `extra_tests/`, `examples/` and `docs/`), once the program is read and its
  emission finds no errors, and builds nothing; `--version` prints l2s's
  version.
- The optimizer is l2c's: in a plain build (not `--debug`, `--coverage`,
  `--annotate-asm`, `--profile`, `--leak-check`, `--check-rstack` or
  `--check-dstack`) each definition's body is kept as a list of ops and its
  code is written from them once the program is read, after l2c's passes
  over them in l2c's order and with its limits (a `for` loop of a constant
  count up to 8 rounds unrolled, the peephole's rules, literals folded into the word after them, then up to
  8 rounds of the peephole and the folding per definition); a word of at most
  6 ops (16 under `-O2`) and a small `:asm` word are copied into their callers
  (`noinline` keeps a word a call), and a call in tail position is a `jmp`
  (in the builds that are not plain too, as l2c's, but under `--check-rstack`
  and `--leak-check`).
  The code of the ops is written through l2c's stack cache: the stdlib's
  stack words, arithmetic, comparisons, shifts, division by a constant, memory
  access, the return stack and `with` cells work on values held in registers,
  constants, frame addresses and cells not read yet, written back (in l2c's
  register order) before what the cache does not model (a call, text of a
  construct of its own) and at labels and jumps; a branch on a comparison is
  its `cmp` and jump, a loop's head keeps the top cell in `r10` (and a `for`
  loop's counter in `r9`), and an `:asm` body that pops first takes the top
  value in its register.  The builtin `syscall` is
  written in place as l2c's (with its count and number literals before it,
  only the registers it takes; else the count clamped), a variadic C
  function's constants are pushed as literals, an else-chain's branches jump
  to its first `if`'s end, and lists, `{ }` lists, floats (from `flt_N` data),
  word addresses, C calls and callbacks are l2c's code; a word calling a C
  function or taking a word's address is copied into its callers when small,
  as l2c's.
  Then l2c's pass over the code written runs on each definition's code (no-ops,
  jump threading, code after a jump, inverted branches, merged labels, data
  stack loads forwarded and dead stores dropped).  A plain build's labels are
  named as l2c's (`L_if_false_N`, ...), so the asm snapshots of
  `tests/optimizer/peephole_words` and `peephole_literals` are l2c's.
  `-O0` (and `--fast-build`) turns them all off; `--no-peephole`,
  `--no-loop-unroll`, `--no-folding`, `--no-auto-inline`, `--no-asm-opt` and
  `--no-string-dedup` each its part; `L2_OPT_DISABLE` turns rules off by l2c's
  names, so `tools/l2tests/test_optimizer_mutation.sl` runs on l2s.
  The cache is on where l2c's is: not with `-O0`, `--fast-build`,
  `--no-peephole` or `--no-auto-inline`, nor in the builds above that are not
  plain; there the code of each op is l2c's code of it with the cache off.
  Where l2s's code still differs from l2c's: a `match` is tested clause by
  clause before each body (l2c tests them all first, or through a jump
  table); `label` and `goto` are text the cache writes the stack back around
  (l2c's are labels of its own, a loop head among them), with names of their
  own; the pass over the code written runs on each definition's code, so a
  jump to a word whose code is a jump goes to that word (l2c's runs on all of
  it and goes on).
- Dead code is left out as l2c leaves it out, in every build: only the words
  `main` reaches (and the program's own `_start` and the `preserve` words),
  through the calls of their bodies as the optimizer leaves them, the words
  they point to and the names after `call` in `:asm` bodies, are written; of
  those, a word nothing names any more (every call of it copied inline) is
  dropped too.  `--no-dce` writes every word; so do a library (`--artifact
  shared|static|obj`) and a program without `main`, unless `--library-dce`
  (l2s's own) leaves out of a library the words its `preserve` words do not
  reach (every `w_` label an `:asm` body names counts, a `lea` of a word's
  address too; `main` and `_start` are no roots), as `libl2s` is built.
  `--extern-runtime` (l2s's own too) makes a library's runtime labels (the
  stacks, `list_capture_sp`, ...) the program's that links it, as `libl2s.a` is built.
  A library has l2c's runtime words: an immediate word (not compile-only) is
  one too, and a word compile-only only through compile-time words whose
  names a runtime definition took over later is read again, from its body's
  text, as a runtime word.
  A program built with `--word-table` has the words `main` reaches in its
  table, as l2c's: eval'd code calls the others when they are `preserve`.
- `-O3` adds l2c's SSA form, as l2c's: in a plain build with the peephole and
  the copies of small words on, each definition goes through it (a word whose
  stack effect it knows takes its arguments and gives its results in
  registers, called from the others with them), else its code is the ops'
  as at `-O2` (with `--coverage`, `--annotate-asm`, `--check-rstack` and
  `--check-dstack`, whose code is the parse's, a note says so; `--profile`
  and `--leak-check` take it); `--ir-report` says for each what came of it and `--dump-ir`
  prints the form, and l2c's testing switches (`L2_IR_OFF`, `L2_IR_SKIP`,
  `L2_IR_REGS`, `L2_IR_NO_REGISTER_CALLS`, `L2_IR_VERIFY`) are taken.  Its
  code is main.c's, in L2 (`selfhost/l2s_ssa_c.sl`, translated once and
  edited by hand since), with l2c's structures made from
  l2s's dictionary and ops by `selfhost/l2s_ssa.sl`: the code l2s writes as
  text (a list literal, a `{ }` list, a word's address, a C call, a label or
  `goto`, a call of a word defined later) is read back as l2c's ops, and a
  `match` (its tests text) is given by a record l2s keeps of it, its
  clauses' tests, guards and labels, as l2c's MatchSpec.  On the
  repository's programs each definition l2c's form compiles has l2c's code.
- l2c's build cache: a compile's assembly is kept in `<temp-dir>/.l2cache/l2s`
  (`$L2_CACHE_DIR/l2s` when that is set) and used again while the source, the
  options, l2s itself and every file the compile read are unchanged (`-v 1`
  reports the hit); the assembler and the linker run only when their inputs
  changed (`[info] OUTPUT is up to date`). A run (`--script`, `--ct-run-main`,
  `--leak-check`) and a compile with by-products a cached assembly cannot give
  (events, previews, reports, `--coverage`'s map, a C header) are not cached.
  `--force` rebuilds, `--no-cache` skips the cache.
- Budgets: `--ct-time-limit SECONDS` (60 s by default) ends a compile whose
  compile-time code takes more CPU time, at the word running, with its callers
  (the programs it starts and the parse of text it compiles do not count);
  `--ct-memory-limit MB` (8192 MB) one whose compile-time code takes more
  memory; `--max-expansions N` limits a compile's macro expansions.
- `--dump-cfg [PATH]` writes each word's control flow graph as l2c's
  (Graphviz DOT, `<temp-dir>/SOURCE.cfg.dot` by default); `--align` starts words
  and loop heads at 16-byte boundaries, as l2c's.
- `-h`, `--help` lists them all.

`l2s_min.sl` writes assembly only and bootstraps by hand, reading its source on
stdin:

```bash
./l2s l2s_min.sl -o l2s_min
./l2s_min < l2s_min.sl > m1.asm && nasm -f elf64 m1.asm -o m1.o && ld m1.o -o m1
./m1 < l2s_min.sl | cmp - m1.asm
```

## What `l2s.sl` takes

- **Definitions:** `word NAME ... end`, `inline word`, `:asm NAME { ... } ;` (also
  `inline :asm` and `(effects ...)`), `const NAME VALUE`, `import PATH` and
  `import PATH as P` (the file's names as `P.NAME`), `priority N`. As in l2c, a name
  can be defined again: the definition of the highest priority is used, the newest on
  a tie, everywhere (calls before it too), and a definition is seen from its end on.
- **C headers:** `cimport "header.h"` (and `as P`) runs the C preprocessor (`cc -E`)
  and reads the header the way l2c does: its functions become externs, its structs
  and unions `cstruct` and `cunion`, its enum constants and integer `#define`s
  consts. For the system headers tried (`stdio.h`, `stdlib.h`, `math.h`,
  `pthread.h`, ...) the declarations are the same text as l2c's, and constant
  expressions get the same 64-bit values.
- **C functions:** `extern NAME IN OUT`, `extern NAME` and the C form
  `extern RET NAME(TYPE name, ...)`, with l2c's calling sequence: integer and
  pointer arguments in registers, `double` and `float` in `xmm` registers, the rest
  on the stack, narrow results extended by their type, and variadic functions with
  the count of their extra arguments last. Structs (`struct NAME`, a `cstruct`) are
  passed and returned by value, in registers by their SysV classes or in memory.
  `callback RET NAME(...)` makes `NAME.cb`, a C function that runs the word. A
  program that calls C is linked with libc (see below).
- **Structs:** `struct` with `field`, `cstruct` and `cunion` with `cfield` (C
  layouts, arrays, nested `struct NAME` fields), and the words l2c makes for them.
- **Macros:** a macro whose body is a quotation it emits,
  ``macro NAME (P ...) `... $P ...` emit ;``, read as if the expansion were in the
  source; and a macro whose body is code, run in the compiler (below). A macro
  named in a macro's body runs when that body does, as l2c's: its arguments
  are read from the input then, and what it gives is the running macro's
  output.
- **Compile-time code:** words marked `immediate` (run where the parser meets them)
  or `compile-only`, macros of code, `$( CODE )` in quotations and `compile-time NAME`
  run in a compile-time VM of l2s's own. A body is compiled to operations the first
  time it runs. Its values are integers, strings, lists, maps, tokens, Syntax (kept
  as its text) and source cursors, and it has every one of l2c's built-ins: the stack
  words and operators, strings (`string-append`, `string-split`, `string-replace`,
  `try-string>int`, ...), lists and maps (`list-insert`, `list-slice`, `map-set`,
  `map-get`, `map-merge`, ...), tokens and Syntax (`token-with-lexeme`,
  `list>syntax`, `syntax-concat`, ...), source cursors, `emit`,
  `ct-parser-consume`/`-peek`/`-current`/`-inject`, `ct-output-append-data`/`-bss`,
  `gensym` and `static-assert`, and definitions and macros as values
  (`ct-definition-exists?`, `-list-names`, `-asm-by-name`, `-body-by-name`
  (l2c's ops, with its labels), `-set-body-by-name`, `-prefer-l2-by-name`, `ct-macro-get-by-name`
  and `-set-by-name`), and blocks of its own: control frames (`ct-control-push`,
  `-pop`, `-peek`, `-add-close-op`, ...) whose `end` places their operations
  (`ct-op-emit`'s `label`, `jump`, `branch_zero`, `for_begin`, `for_end`, `word`,
  `literal`), `break` and `continue` of such loops, and `ct-control-register-override`,
  with which `control.sl` replaces `if`, `else`, `for`, `while` and `do`, in programs
  and in compile-time code. A word that uses a compile-only word is compile-only
  itself (an error where `main` would run it, a warning where it does not). `match` in compile-time code tests the input that
  follows, as in l2c: tokens, `*`, `$name` and `$name:TYPE` bindings, ranges,
  alternatives, `when` guards, `[_]` and `$( ... )*` groups (with a separator), and
  a quotation repeats `$( ... )*` once per value of a group's bindings. A built-in is chosen
  over a word of its name as l2c chooses. With it, `gvars.sl`'s `global` and
  `sized_global` and the stdlib's data-reserving words work.
- **Control flow:** `if`/`else`/`end`, including else-if chains on one line and
  l2c's rules for more or fewer `end`s than blocks; `while ... do ... end`;
  `N for ... end` with `r@`; `begin ... again`; `break`, `continue`, `ret`;
  `label`/`goto`; `match` (integers, characters, constants, strings, ranges,
  alternatives, `*`, `_` and `when` guards).
- **Locals:** `with A B ... in ... end`. A name pushes its cell's address, as in L2.
- **Words:** `&NAME` word pointers, words used before their definition, and words
  named as a form (`with`, `if`, ...), which replace it where they are seen.
- **Literals:**
  - integers: decimal, `0x`, `0b`, `0o`, with `_` separators;
  - floats: `1.5`, `-2.5e-3`, `.5`, correctly rounded (big-integer arithmetic);
  - characters: `'a'`, `'\n'`, `'\x41'`, UTF-8;
  - strings with escapes, deduplicated as in L2;
  - lists: `[ ... ]` and `{ 1 2 3 }:N`.
- **Directives:** `ifdef`, `ifndef`, `elsedef`, `endif`, `define`, and
  `flags "..."` (its `-I` and `-D` options, which l2s also takes on its command line).
- **Runtime:** the built-in `syscall`, `here`, `CT` (0), an `:asm _start` of the
  program's own, and l2c's runtime symbols (`dstack`, `list_capture_sp`, `l2_tls_on`, ...).
- **Frontends:** a file that starts with `frontend "impl.sl" [ENTRY]` is read by
  the entry word of the implementation file, run at compile time, as l2c reads it.
- **Errors:** reported as l2c reports them (its codes, places, notes and helps);
  the errors of compile-time built-ins are l2c's too, for every built-in and kind
  of argument.

A program that calls C functions is linked with libc; l2s runs the linker as

```bash
ld prog.o -o prog -dynamic-linker /lib64/ld-linux-x86-64.so.2 -lc -lm
```

## As a library: eval

`libl2s.sl` is l2s as a library, with libl2's C API (`libs/l2.h`):
`tools/build_libl2s.sh` builds `build/libl2s.a` (for L2 programs; built with
`--extern-runtime`, so it uses the program's runtime) and `build/libl2s.so` (for C
and Python hosts) with `selfhost/l2s` (`L2S` names another, `L2S_OUT` another
directory). An eval compiles its text with l2s, in a session kept for the
process's life: the text's top-level code becomes words of its own, the assembly
is assembled by the own assembler into memory, at the address it runs at (labels
of earlier evals, compile-time memory's and C functions, by `dlsym`, resolved as it
goes), and its top level is run on the caller's stacks. The session starts with
the stdlib and the program's own words (`--source-embed`: its text compiled again;
`--word-table`: a call of each word's code). An error ends the eval where l2s
would end: the text's definitions are taken back and the stack is as it was.
Contexts (`l2_ctx_*`) have l2s's variables of their own (its dictionary, its
tables' places) and a region of their own; the sandbox refuses `:asm`, `extern`,
`cimport`, `callback`, `syscall`, `call`, `jmp` and the names of C functions
outside the stdlib. The lock is
held while an eval runs, so threads take turns. `eval_program` runs its `main` in
a child process (natively, or at compile time when it uses compile-time words).

An L2 program built by l2s imports `stdlib/eval.sl` (`eval`, `eval-file`,
`eval-ok?`, `compile-word`, `jit-asm`: `( a n -- results... flag )` and the like)
and l2s links `build/libl2s.a` beside its own directory into it (`L2S_LIB` names
another, such as `build/libl2s-l2.a`, the library without the C API, which
`make libl2s-l2` or `tools/build_libl2s.sh --l2-only` builds). It is `libl2`
too: `make` and `tools/build_l2_lib.sh` copy it to `build/libl2.a` and
`build/libl2.so`, and `build/l2tests/l2test` links the tests that use eval with it.

Eval'd code goes through l2s's optimizer as a program's does: each eval's
definitions and top-level code, once the text is read, get the op passes
(folding, the peephole rules, loop unrolling), the auto-inlining of small words
(an earlier eval's words too), tail jumps and the asm pass; the labels the
passes rename and the places of the words written are those of the eval's own
words. The session's own text (the stdlib, the program's with
`--source-embed`, the word table's stubs) is compiled as it is read, without
them: they would make the first eval slower, for code eval'd text mostly
calls. The library is built at `-O3` with `--library-dce`: its roots
are its C and L2 entry points (`preserve`), so it has the words they reach and
not l2s's command line (`libl2s.so` 6.2 MB, 7.9 MB with every word; about
1,000 words of 4,500).

What it costs, against main.c's library (`build/libl2c.so`; a C host calling
`l2_eval_ex`, 3,000 evals each; measured in December 2026):

| | libl2s | libl2c |
|---|---|---|
| the first eval (the session made) | 15 ms | 0.3 ms |
| `1 2 +` | 17 us | 3 us |
| `7 sq` (`sq` an earlier eval's) | 22 us | 2.5 us |
| a definition | 24 us | 5 us |
| a loop of 10^8 additions | 0.06 s | 12 s |

An eval's cost does not grow with the evals before it (the labels of the
eval's own words renamed, not the whole dictionary's; an eval's run and
top-level labels not kept for the next). What it costs is l2s's own work on
the eval's text: reading it, the optimizer's passes and the assembler.

A text's top-level code runs after the whole text is compiled, not form by
form, and a `ret` in a `for` loop of eval'd code drops the loop's counter (as
libl2's compile-time VM does; a program's `ret` leaves it, as l2c's native code
does).

## Performance

Measured in December 2026 on one machine; the numbers move with most
changes. Building `l2s.sl` into an executable:

| compiler | default level | `-O3` |
|---|---|---|
| `selfhost/l2s` (built at `-O3`, as installed) | 2.0 s | 5.5 s |
| l2s built at the default level | 4.4 s | 11 s |
| l2c | 4.1 s | 6.6 s |

Of l2s's 2.0 s, its front end and code generation take 1.45 s and its own
assembler 0.55 s: reading and encoding the 16.7 MB of assembly 0.48 s, the 548
passes of the layout 0.07 s, the fixups and the ELF file 0.01 s (at `-O3`, 18.3
MB of assembly and 919 passes: 0.73 s). `-v 1` prints these times. Each
instruction is encoded once, as it is read; the fields its labels fill are
kept as fixups, filled once the layout has placed the labels. The labels are
in a hash table, and the layout's passes go over runs of bytes, jumps and
labels, not over the instructions, and skip a block that moved as a whole.
l2c's own assembler lays it out the same way and allows as many passes (up to
20,000). With `--backend nasm`, nasm takes about 12 minutes on the same
assembly.

## How far it gets

- It compiles itself, at every `-O` level, and stage 1 and stage 2 are
  identical. Stage 0 built at any `-O` level writes the same text. Its seed
  builds it from a fresh checkout, with no other compiler.
- It compiles the stdlib's `stdlib.sl`, with `core.sl`, `mem.sl`, `io.sl`
  and `linux.sl` unchanged, and every other stdlib file.
  `hello.sl` works.
- The whole test suite passes through it: `build/l2tests/l2test --compiler
  selfhost/l2s` builds the test programs of `tests/` (441), `extra_tests/`,
  `examples/` and the examples of `README.md` and `docs/` with l2s and checks
  their output, their compile errors and the assembly lines their tests ask for;
  the matrix (`build/l2matrix`, `make matrix`) runs it at `-O0`, `-O2` and `-O3`,
  with `--ct-run-main`, `--script` and `--leak-check`, with the return-stack check
  and with the nasm and keystone backends, and runs the tools' tests against l2s
  (`L2_TARGET=l2s`, see `tools/l2tests/support.sl`).
- Its own assembler is the default backend. Every test program it builds runs
  as the `nasm` build does, and the object of each (and of `l2s.sl`) has nasm's
  `.text` and `.data` bytes, `.bss` size and relocations (offsets and types).
  `.data`'s `align` padding is smartalign's, as in code (l2c's own
  assembler pads it the same way). l2s builds itself with it, to the same fixed
  point.
- Its `--debug` and `--crash-handler` builds carry l2c's frame table and DWARF
  (`.debug_frame` and `.debug_info`; `--debug`'s `.debug_line` too), the same
  text as l2c's, written by its own assembler: gdb and perf unwind and name
  l2s's programs' words as l2c's (`tools/l2tests/test_debug_frame.sl` and
  `test_debug_info.sl` check it against the recorded text, l2c's). Its `--profile`
  builds carry the frame table as l2c's.
- Its labels are l2c's (the name's letters, digits and `_` kept, any other byte as `_`
  and its two hex digits), so the assembly lines the tests' `*.asm.require` files ask
  for are there.

## Compile-time code, and where l2s still differs

Every compile-time built-in of l2c is there.  `ct-parser-set-pos`,
`ct-parser-restore` and a session's rollback go to any position, as l2c's:
back, to the reader's state kept at that token (a rollback drops the text
injected since); ahead, reading on to it.  A position inside a token l2s reads
as one (a quotation, an `:asm` body, a constant's value, the names of a
`with`) is an error that says so.  The positions are l2c's: they count the
tokens l2c's reader and parser have (a quotation's backticks and tokens, an
`:asm` body and its `}`, the cells a `with` sets, a constant's value, none for
an `import`), and `ct-parser-slice` gives them, with the tokens compile-time
code emitted, at their lines and columns.  Going back into an imported file the
parse has finished reads it again from there and then each importer's text after
its import, as l2c reads the imports' tokens among their importer's (l2s reads an
import as a compile of its own, nested in the importer's: each import keeps its
importer's state after it, and the reader put back in its text has them below
it).  `token-expansion-chain` gives l2c's frames (a frontend's, each macro's,
rewrite's and token hook's, outermost first).

The stack checks are l2c's for compile-time words too: the effect each
immediate or compile-only word's body has against its comment, its returns
with different effects, and the calls that take more values than the stack
holds (a string one value there).  The call-site checks read the ops l2c's
do, those the optimizer's passes left (`drop drop` is `2drop` from `-O1`
on), and a warning on stdout comes before the ones on stderr, as l2c holds
those back until its emission ends.

Compile-error recovery works as in l2c for an unknown word, in compile-time code
or called by a definition: it is published as `compiler.error` with its
diagnostic, a handler can register definitions (`ct-definition-register-source`)
and resume (`ct-recovery-*`), and the word is looked up again, up to the retry
limit. A definition registered is seen by compile-time code at once, and its code
is compiled after the input.

Events work as in l2c: `on-event PATTERN` after a definition, `ct-event-subscribe`,
`-unsubscribe`, `-emit`, `-emit-object`, the `event-*` words, and the compiler's
events: `import.begin` and `import.end` as l2c's preprocessor walks the import
graph before the parse (its ifdef, define and flags lines read as it reads
them), `word.compile.begin`, `compile` and `word.compile.end` of each word and
`:asm` word, `definition.candidates.changed` and `definition.selection.changed`
as a definition is registered (a const at its first use, as l2c's macro, or
as the parse ends when only a pointer names it) and as
the macros never expanded are unregistered after the parse, `macro.expansion`
of each expansion of a macro, a const or a macro of code (its tokens with
their origins and expansion frames), `rewrite.applied`,
`compiler.error`, `compile.recovery.start` and `compile.recovery.end` around a
chain a handler resumed (its success at the next top-level form, as l2c's
restore points find it), `ct.execute.begin` and `ct.execute.end` of each word
compile-time code runs (not a macro, nor a stack, list or map built-in l2c runs
on its fast path; with l2c's hidden words of `with` frames and quotation
unquotes, `main` run by `--ct-run-main`, and the ends an error unwinds before
it is dispatched, begun again when a handler resumes in place),
`compile.begin` (with the bytes of l2c's text of the input: its preprocessor
lines and a `cimport`'s declarations), the optimization passes' markers,
`dce.eliminate` (the words main does not reach, once the optimizer's passes
have run, as l2c's), `emit.section` and `word.compile.end` of
each word emitted, in l2c's order (a word compile-time code registered at its
registration, a struct's words, an inline word kept by `preserve` or whose
address is taken; the sizes are those of l2s's assembly), stopped at a word
that cannot be emitted and begun again when a handler resumes its error, and
`compile.end`; `repr` gives l2c's JSON.  `--events-stream PATH` writes each
event as l2c's JSON line, `--events-filter` limits them,
`ct-event-stream-enabled?` and `-set-enabled` pause it.  `compile.diagnostic`
is published for a warning or a note compile-time code raises.  An error is
published at l2c's place and restore point (the token the parser dispatched,
the outermost `with` block whose end its scan finds missing, the end of the
input; a token of an expansion where its text came from), with l2c's related places (the compile-time code that raised it); an
error an event handler raises names the handler and is dispatched to the other
handlers once, and a handler failing ends the recovery chain with an error.
An import with no target is l2c's preprocessor error, before `compile.begin`;
a body `ct-definition-set-body` gives that does not parse is an error at once,
at the body, with the compile-time stack that set it; `here` outside a
definition is l2c's top-level literal.
A quotation left open, or a `$(` in it, is reported as l2c reports it and the
parse goes on after it.  Definitions a struct, a `cimport`, an aliased import or
a macro generates have l2c's origins, and so does the first token a rewrite gives
(the first it matched) and a token's expansion chain (each macro's and token
hook's frame, outermost first).  At `-O0` every event of the repository's
programs is l2c's. `ct-definition-clone-by-name`, `-rename-by-name` and `-predeclare-all`,
`ct-parser-get-pos` and `-set-pos` to the input's end and back (what `lambda.sl`
does), and `ct-rng-seed`, `-int` and `-range` (the same numbers as l2c's) work too.

`:asm` words (and `syscall`) run at compile time as in l2c, natively, assembled the
first time they run into memory of l2s's own, as l2c assembles them: by the own
assembler first (its in-memory entry, `oa-flat`: the text laid out at an address,
the labels it does not define given by compile-time memory), then by keystone, then
by `nasm`. An instruction the own assembler rejects, in a body keystone does not take
either, is l2c's error (`[ct-asm-failed] the own assembler failed for word ...`, with
the native encoder's reason and the body as l2c's compile-time wrapper gives it). With
keystone as a static library (`tools/vendor/libkeystone.a`, which
`tools/build_keystone_static.sh` builds; looked for beside l2s, in an `-I` directory,
or the directory above either), l2s links it into the helper that also calls C
functions (below) and gives it the text l2c gives keystone (`[rel X]` replaced by X's
address, `SIZE [` as `SIZE ptr [`). A body neither takes (a symbol keystone does not
know, a call) is assembled by `nasm`. The output's data and bss lines compile-time
code adds are placed by the own assembler too (by `nasm` when it does not take
them). In l2s's memory the labels of the
output's data and bss (`global`, `ct-output-append-bss`, ...) and of l2c's runtime
(`list_capture_sp`, `l2_tls_on`, ...) keep their values between calls. The values on the
compile-time stack are passed as l2c passes them (a string as its address and
length), and `@` and `!` at compile time read and write memory at an integer
address. A fault in compile-time code is an error, not a crash. Once such code has
run, what it writes to stdout goes to stderr, as stdout is the assembly's (with
`--no-artifact` or `--leak-check`, which write none, it stays on stdout).

C functions (`extern`) run at compile time too, called as a compiled program calls
them, a string passed as the address of its text. l2s has no C library: its memory
is a memfd, and a helper process linked with libc and libm maps it at the same
address (l2s asks the kernel for 0x20000000, and takes another when that is
taken), finds the function with `dlsym` and runs the call l2s assembles. The
helper is built by `nasm` and `ld` (or `cc` with keystone) the first time it is
needed and kept in l2s's cache directory (`$XDG_CACHE_HOME/l2s`, else
`~/.cache/l2s`), named by a hash of its source and of the keystone linked, so later
compiles start it at once.

What compile-time code maps is the C functions' too, as it is in l2c's one
process: the memfd's last 16 GiB is a heap both map, and an anonymous private
`mmap` compile-time code makes with no address asked (`alloc`, `realloc`'s
`mremap`, a buffer for `qsort` or `memset`), its `munmap` and its `mremap`, are
served from it (a range given back has its pages dropped, zeros when it is taken
again); the code's `syscall` instructions are calls of a trap that hands those
three to l2s and makes the others as they are. A callback (`NAME.cb`) given to a C
function runs the word when C calls it: in the helper the entry asks l2s, which
runs the word in a context of its own on the native stacks C called it with, as
l2c runs it, and answers with the data stack it leaves. `call NAME` and
`call w_NAME` in compile-time asm call a word as `&NAME` does (its stub is within
a 32-bit call's reach).

Rewrites (`ct-rewrite-*`, `meta.sl`) work as in l2c (a rule sees a quotation as
its backticks and tokens, as l2c's rules do).  A body read later is read with
the rules in force at its definition, as l2c reads a body once: when the rules
change, a word's that they would change is compiled for compile time then, and an
inline word's is made the text they make of it, which its uses (and a run at
compile time) read with none.  A rewrite loop is caught by the step budget only.

Language packs (`ct-lang-*`) and token hooks (`ct-parser-set-token-hook`) work as
in l2c. Compile-time words and macros are compiled as they are defined, as in l2c
(a word they name that is not defined yet is looked up when they run). Another
body read later (a word run at compile time, an inline word) has the hooks run on
it again; an inline word's read while token hooks run (which may emit operations,
not tokens) is an error (`l2s cannot read this body: ...`) when it is read after
the packs or hooks changed.

l2s takes l2c's options for checks at run time and writes l2c's code for them:
`--check-rstack` (a word whose return stack changed ends the program with 134,
naming it), `--check-dstack` (a word called with fewer cells than its
stack-effect comment takes), `--stack-guard` (guard pages below the stacks) and
`--crash-handler` (a fault reported with the word and its callers, found with
l2c's frame table, from which both compilers write the same DWARF call frame
information in `.debug_frame` for gdb, perf and valgrind, and a function per
word in `.debug_info`; with nasm or with its own assembler, in an executable or
an object). With
`--word-table` and `--source-embed` the program has l2c's tables for `eval` in
libl2: its words' code by name, and its source with the definitions' text.
`--artifact KIND` other than `exe` makes a library (no `_start`, no `main`
needed), and `--c-abi` adds l2c's wrappers, `l2_NAME(argc, ...)` for each word,
and their C header, written beside the output. `--ct-run-main` builds the
program, linked as a build links it (its `-l` libraries and archives, libl2 for
eval), and runs it, as l2c runs `main`: its `argv[0]` is l2c's name for it, the
output's path; it is not run again when a `compile-time` directive ran it; its exit
status is l2s's. `--no-artifact` writes no output, and a `flags` pragma's options
apply as on the command line. l2s prints l2c's `[info]` lines (`built`, `wrote`,
`skipped artifact generation`) and, as l2c, leaves the program's assembly at
`<temp-dir>/<stem>.asm` (`build/` unless `--temp-dir`).

`--leak-check` builds the program and runs it traced, as l2c does (`ptrace`,
through system calls): the calls of the program's own code that map memory or
open descriptors are kept, and what is left mapped or open at its end is
reported with the words that did it, in l2c's words; its exit status is 1 then.

`--macro-preview` prints each macro expansion and each rewrite as l2c does
(`[rewrite-preview] ...`), and `--macro-profile [PATH]` each macro's
expansions, tokens and time after the compile (to stderr, stdout or a file).

`--preview` (or a `flags` pragma naming it) prints l2c's report after the
parse: each compile-time word, immediate word and compile-time definition the
parse ran, with the tokens it read, the compile-time stack before and after
and the ops it added, then the root file's definitions as ops (labels numbered
as l2c's parser numbers them) and the output compile-time code made. The
`$( )` code of a quotation in a word compiled for the program is listed by
its tokens (a literal as its value), not compiled again, so a block inside it
is its words rather than l2c's labels and jumps.

`--annotate-asm` puts the source line of the code that follows in the assembly
as a comment, as l2c does (l2s's code is its own, so where l2c's optimizer
merges lines it has more of them); `--check-integrity` checks l2s's own tables
(each diagnostic code registered once and explained); `--clean` removes the
temp directory (`build`, or `--temp-dir`) as l2c does, its own files kept.

`--pie` builds a position-independent executable (C functions called through
the PLT, linked by `ld -pie` with the dynamic loader) and `--libc` one the C
library starts (a C `main` runs the L2 main, `cc` links it), as l2c does.

`--debug` builds the program with l2c's DWARF, written as data in the assembly
(the same text as l2c's) and assembled by the own assembler: `.debug_line` (the
L2 source line of each word's code; the code the compiler made has none),
`.debug_info` (a function per word, named as the word, `-O3`'s register body
and the plain one alike) and `.debug_frame`, so gdb's `bt`, `break WORD`,
`break FILE.sl:LINE`, `list`, `step` and `next` go by the words and the source
lines; an object's or a library's `--debug` build has them too (with the
relocations its link resolves). `--dbg` runs the program under gdb.
`--coverage` builds a program that records the source lines it reaches in
`l2cov.out` (its counters mapped over the file) and writes `OUTPUT.covmap`, the
points, for `tools/l2cov.sl`; code l2c's inliner copies into another word is
that word's lines there.
`--docs` lists the documented words of the stdlib beside l2s (l2c's: of its
source root), `--docs-query` those whose name or comment holds the query; a
file's private words (`__NAME`) only for a query starting with `__`.
`--ct-break NAME` reports the stack and the calls each time compile-time code
runs the word NAME (not a built-in), and `--ct-profile [PATH]` the calls and
time of each word it runs, as l2c does.

`--profile` builds a program that samples where it runs, and the words it was
called from, to `l2prof.out` (`tools/l2prof.sl` reports it), with the frame
table l2c's builds carry, made the same way; `--hot-words FILE` inlines the words it lists
(one a line) at their calls when up to 32 ops, as l2c does. `--watch` builds, then builds again each time a
`.sl` file under the source's directory or an `-I` directory changes. `--repl`
is an interactive prompt on compile-time code: definitions and the stack's
values stay between inputs, and l2c's commands (`:stack`, `:clear`, `:words`,
`:doc`, `:effect`, `:quit`) answer as l2c's. Each input runs in a child
process that carries on as the prompt; when the input fails, its parent (as
it was before it) carries on with the stack emptied.

## Tests

The test suite and the tools' tests run against l2s:

```bash
build/l2tests/l2test --compiler selfhost/l2s                 # the corpus, built by l2s
make matrix                                                  # every suite
tools/l2tests/run.sh tools/l2tests/test_c_frontend.sl        # one of the tools' suites
tools/l2tests/run.sh tools/l2tests/test_seed.sl              # the seed reaches selfhost/l2s
```

`build/l2matrix` (`make matrix`) builds l2s (from the seed when there is none)
and its library, runs the corpus through `selfhost/l2s` in each of its modes (the
default, `-O0`, `-O2`, `-O3`, `--ct-run-main`, `--script`, `--leak-check` and `-O3
--leak-check`, `L2_CHECK_RSTACK=1`, and the nasm and keystone backends), and the
L2 suites under `tools/l2tests/`, with `L2_TARGET=l2s`
(`tools/l2tests/support.sl`: the compiler `selfhost/l2s`, the libraries
`build/libl2s.so` and `build/libl2s.a`). A build that is missing fails the test
there instead of skipping it. `tools/l2tests/test_seed.sl` checks the seed, as
[Bootstrapping](#bootstrapping) says.

`tools/l2tests/test_selfhost.sl` checks the compilers of this directory, built by
the compiler under test (what it once compared with l2c's builds, it compares with
what the tests expect and with the texts recorded in
`tools/goldens/test_selfhost.json`):
- the fixed point of both compilers, and that every stage-0 build (at `-O0` to
  `-O3`) writes the same text;
- that `selfhost/tests/features.sl` built by l2s prints what it should;
- the error messages, `hello.sl`, and l2s reading its source on stdin;
- the programs of `tests/`, `extra_tests/` and `examples/` and the documentation
  examples with an output, and the `*.asm.require` lines of the tests;
- the suite's programs that must not compile: l2s's report is their
  `.compile.expected`;
- what l2s builds with nasm, ld and ar (a program, an object, libraries, `--run`),
  `--pie` and `--libc`, and l2s built as a PIE;
- `--backend`: programs built with the own assembler run as nasm's, their
  objects have nasm's sections and relocations, the cases that go to nasm say
  why, and l2s builds itself with it;
- the library (`test_eval_library`): `stdlib/eval.sl`'s words in a program l2s
  links `libl2s.a` into, eval'd code optimized with the results of the code as
  written, the library's words those its entries reach (no `main`, smaller than
  l2s), and libl2's C API in `libl2s.so` (contexts, the sandbox, threads);
- the optimizer: the asm snapshots of the peephole's tests, the switches and
  `L2_OPT_DISABLE`, `--emit-ir` and `--dump-cfg`, dead code (`test_dce`, and
  `dce.eliminate`), the stack cache (the optimizer's and other tests' programs,
  with each option that turns it off), and `-O3`'s SSA form (its tests'
  programs, under its testing switches too);
- the options l2s took from l2c: `--emit-tokens`, `--explain` and
  `--diagnostics-format`, the limits, the stacks' sizes, `--check`, `--script`,
  `--ct-run-main`, `--ct-argv`, `--strip`, `--leak-check`, `--check-integrity`,
  `--clean`, `--annotate-asm`, `--docs`;
- the lints and the stack checks, in each format;
- `--debug`, `--coverage`, `--profile` and `--hot-words`, `--watch`, `--repl`,
  `--ct-break` and `--ct-profile`, `--macro-preview` and `--macro-profile`,
  `--preview` and `--events-stream`;
- compile-time code: `:asm` words assembled by the own assembler, the C-call
  helper built once and kept in the cache, the tables' slots and their guard
  pages.
