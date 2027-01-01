# meta/compiler_options.sl - the options of the compiler: what each is called,
# what comes after it, what it does and what it does not go with.  The command
# line is read by this, and --help is printed from it (see meta/options.sl for
# the words).

import options.sl

[*] -> [*]
word __options-what-is-built
    "What is built" options_heading
    "-o" option_new
        OPT_VALUE "OUTPUT" option_value
        "output path: a.out, or libSTEM.so, libSTEM.a or STEM.o
for --artifact shared, static and obj, or STEM.asm with
--emit-asm; - writes the assembly to stdout" option_short
        "the program (a.out)" option_everyday
        "-o OUTPUT
The path of what is built.  Without it: a.out for a program, libSTEM.so
for --artifact shared, libSTEM.a for static, STEM.o for obj and module,
STEM.asm with --emit-asm (STEM: the source's name without .sl).
Refused with --check and --repl.
examples:
  %c hello.sl -o hello
  %c lib.sl --artifact shared -o build/libmine.so" option_long
    "--artifact" option_new
        OPT_VALUE "KIND" option_value
        "exe shared static obj module" option_values
        "exe (default), shared, static, obj or module" option_short
        "exe (default), shared, static, obj or module" option_everyday
        "--artifact {exe,shared,static,obj,module}
What is built: exe, a program (the default); shared, a shared library
(libSTEM.so); static, a static library (libSTEM.a); obj, an object file
(STEM.o); module, an object and a NAME.l2i interface that programs import.
--run, --dbg, --ct-run-main, --script, --coverage, --profile and --pie need
exe; --c-abi, --library-dce and --extern-runtime need another kind.  obj,
static and module are not linked: -l, -L, -Wl, --strip and link files are
refused with them.
examples:
  %c lib.sl --artifact shared
  %c util.sl --artifact module -o util.o
  %c lib.sl --artifact static --c-abi" option_long
    "--c-abi --sysv-wrappers" option_new
        "SysV C wrappers for the words and a C header beside the
output (with --artifact shared, static, obj or module)" option_short
        "exe"
            "--c-abi requires --artifact shared, static, obj or module" option_refuses
        "--c-abi, --sysv-wrappers
A library whose words C calls: a SysV C ABI wrapper for each word, int64_t
l2_NAME(size_t argc, ...), and a C header beside the output.  Needs
--artifact shared, static, obj or module.  --emit-header gives C functions
with types.
examples:
  %c mathlib.sl --artifact shared --c-abi
  cc main.c -L. -lmathlib" option_long
    "--emit-header" option_new
        OPT_NONE "[=FILE]" option_value
        "with --c-abi: the program's own words as C functions of
their names, with the types of their effects' kinds" option_short
        "--c-abi"
            "--emit-header needs --c-abi (a library whose words C calls)" option_needs
        "module"
            "a module's words run on the stacks of the program that loads it" option_excludes
        "--extern-runtime"
            "its functions need stacks of the library's own" option_excludes
        "--emit-header[=FILE]
With --c-abi: the words the program itself defines are C functions of their
own names, with the C types of the kinds in their effects
(double area(double w, double h);), declared in FILE or in the header beside
the output with the structs and enums they use.  The top output is the
result, the others are written where pointer parameters say.  A word whose
effect is not known is left out.  Any thread may call them.  Refused with
--artifact module and --extern-runtime.
examples:
  %c geo.sl --artifact shared --c-abi --emit-header
  %c geo.sl --artifact static --c-abi --emit-header=include/geo.h" option_long
    "--emit-header-prefix" option_new
        OPT_VALUE "P" option_value
        "put P before their C names" option_short
        "--emit-header"
            "--emit-header-prefix needs --emit-header" option_needs
        "--emit-header-prefix P
Puts P before every C name --emit-header gives: functions, types and enum
constants (for words named as something of C is).
examples:
  %c geo.sl --artifact shared --c-abi --emit-header --emit-header-prefix geo_" option_long
    "-D" option_new
        OPT_VALUE "NAME" option_value
        "define NAME for ifdef/ifndef (repeatable)" option_short
        "define NAME for ifdef/ifndef" option_everyday
        "-D NAME
Defines NAME for `ifdef NAME ... endif` and `ifndef` (repeatable; also
-DNAME).
examples:
  %c app.sl -D DEBUG
  %c app.sl -DLINUX -DFAST" option_long
    "-I --include" option_new
        OPT_VALUE "DIR" option_value
        "add an import search path (repeatable)" option_short
        "look for imports in DIR too" option_everyday
        "-I DIR, --include DIR
Adds DIR to where imports are looked for (repeatable, in order).  An
`import NAME` is looked for in the importing file's directory, ., ./stdlib,
the -I directories, then the compiler's own root and its stdlib.  --docs
FILE looks there too.  Also -IDIR and --include=DIR.
examples:
  %c app.sl -I lib -I vendor/l2
  %c app.sl --include=../shared" option_long
    "-l" option_new
        OPT_VALUE "LIB" option_value
        "link a library: -l m, -l libfoo.so, or a path
('NAME|NAME2': the first one installed)" option_short
        "link a library (-l m, -l libfoo.so)" option_everyday
        "static obj module"
            "an object or a static library is not linked" option_excludes
        "-l LIB
Links the library: -l m is libm, -l libc.so.6 is the file of that name, a
name with a / is a path.  With alternatives, 'NAME|NAME2|...', the first one
installed is linked.  Repeatable; also -lLIB.  Refused with
--artifact obj, static and module, which are not linked.
examples:
  %c app.sl -l m
  %c app.sl -l sqlite3 -l z
  %c app.sl -l 'libssl.so.3|libssl.so.4'" option_long
    "-L" option_new
        OPT_VALUE "DIR" option_value
        "a directory with libraries, for the linker" option_short
        "static obj module"
            "an object or a static library is not linked" option_excludes
        "-L DIR
DIR is searched for -l's libraries.  Repeatable; also -LDIR.
Refused with --artifact obj, static and module.
examples:
  %c app.sl -L /opt/lib -l mine" option_long
    "-Wl" option_new
        OPT_NONE ",OPT" option_value
        "OPT for the linker, as ld's; FILE.o, FILE.a and FILE.so
are linked" option_short
        "static obj module"
            "an object or a static library is not linked" option_excludes
        "-Wl,OPT[,OPT...]
Passes the comma-separated options to the linker, as ld's: what l2s's own
linker does not know, ld or cc links (see --linker).  Refused with --artifact obj,
static and module.
examples:
  %c app.sl -Wl,-rpath,/opt/lib" option_long
    "--linker" option_new
        OPT_VALUE "NAME" option_value
        "own ld cc" option_values
        "own (the default), ld or cc; L2_LINKER when not given.
own: l2s's own linker writes executables, shared
libraries and archives; ld or cc link what it cannot
(with a line saying why at -v), unless own was asked for" option_short
        "--linker {own,ld,cc}
What links the program or the library: own, the compiler's own linker (the
default), which writes executables, PIEs, shared libraries and the archives
of --artifact static itself, dynamically linked to the shared libraries
given (-l, files, libc for C functions); ld, ld (cc with --libc, ar for an
archive); cc, the C compiler (ar for an archive).  What the own linker
cannot link (an ld option it does not know, a thin archive, a linker
script command beyond libc.so's) goes to ld or cc, unless own was asked
for.  L2_LINKER sets the default.
examples:
  %c app.sl --linker ld
  L2_LINKER=own %c lib.sl --artifact shared" option_long
    "--backend" option_new
        OPT_VALUE "NAME" option_value
        "native nasm" option_values
        "native (the default) or nasm; L2_BACKEND when not given.
native: l2s's own assembler writes a static executable
itself, any other build an object the linker takes; what
it cannot assemble goes to nasm (with a line saying why
when native was asked for)" option_short
        "--backend {native,nasm}
How the assembly becomes machine code: native, the compiler's own
assembler (the default); nasm.  The own assembler writes a static
executable itself; its object, or nasm's, is linked for the rest (see
--linker).  L2_BACKEND sets the default.
examples:
  %c app.sl --backend nasm
  L2_BACKEND=nasm %c app.sl" option_long
    "--libc" option_new
        "the C library starts the program (its main calls the L2
main) and is linked in: C functions, stdio buffers and
atexit work as in a C program" option_short
        "--leak-check --ct-run-main --script"
            "--libc cannot be combined with --leak-check or --ct-run-main (they run the program from its own entry point)" option_refuses
        "--libc
The C library starts the program (its main calls the L2 main) and is
linked in: C functions, stdio buffers and atexit work as in a C program.
Refused with --leak-check, --ct-run-main and --script.
examples:
  %c app.sl --libc -l m" option_long
    "--pie" option_new
        "a position-independent executable (loaded at a random
address by the dynamic loader)" option_short
        "shared static obj module"
            "only a program (--artifact exe) is linked position-independent by it" option_excludes
        "--pie
A position-independent executable: the dynamic loader loads it at a random
address.  Needs --artifact exe.
examples:
  %c app.sl --pie" option_long
    "--strip" option_new
        "drop the symbol table from the executable" option_short
        "--debug"
            "--strip drops the debug information --debug adds" option_excludes
        "static obj module"
            "an object or a static library is not linked" option_excludes
        "--strip
Drops the symbol table from the executable or the shared library.  Refused with --debug,
and with --artifact obj, static and module, which are not linked.
examples:
  %c app.sl --strip" option_long
    "--small" option_new
        "--strip, and the executable's headers in its code's
segment" option_short
        "--debug"
            "--small drops the debug information --debug adds" option_excludes
        "static obj module"
            "an object or a static library is not linked" option_excludes
        "--small
The smallest executable: --strip, and the ELF headers share the code's
segment.  Refused with --debug.
examples:
  %c hello.sl --small -o hello" option_long
    "--align" option_new
        "start words and loop heads at 16-byte boundaries" option_short
        "--align
Starts words and loop heads at 16-byte boundaries (larger code, sometimes
faster).
examples:
  %c app.sl -O2 --align" option_long
    "--stack-size" option_new
        OPT_VALUE "BYTES" option_value
        "the data stack's size (default: 65536)" option_short
        "--stack-size BYTES
The data stack's size (default 65536): a multiple of 16, at least 4096.
examples:
  %c deep.sl --stack-size 1048576" option_long
    "--rstack-size" option_new
        OPT_VALUE "BYTES" option_value
        "the return stack's size (default: 65536)" option_short
        "--rstack-size BYTES
The return stack's size (default 65536): a multiple of 16, at least 4096.
examples:
  %c recurse.sl --rstack-size 1048576" option_long
    "--source-embed" option_new
        "embed the source in the program" option_short
        "--source-embed
Embeds the expanded source in the artifact, for eval in the program to
read (l2_source_embed).
examples:
  %c app.sl --source-embed --word-table" option_long
    "--word-table" option_new
        "emit l2_word_table (for libl2's eval)" option_short
        "--word-table
Emits l2_word_table, each word's name and native address, so eval in
libl2 calls the program's own words natively.  Usually with --no-dce.
examples:
  %c app.sl --word-table --no-dce" option_long
    "--type-info" option_new
        "the types of the program's own files are in it as data,
for typeinfo.sl (its type-info names single ones)" option_short
        "--type-info
The structs, enums, bits types and variants of the program's own files, and
those they hold, are in the program as data (l2_type_info): their fields,
offsets, sizes and names.  typeinfo.sl reads them, and `type-info NAME` asks
for one type without the option.  stdlib/lang/typetable.sl has the format.
examples:
  %c app.sl --type-info -o app" option_long
    "--live" option_new
        "a program that takes new definitions of its words while
it runs (l2 live, the REPL's :attach, lev's :patch)" option_short
        "--check-threads=order --check-threads --build --repl --ct-run-main --script --leak-check --strip --small --coverage --profile --check-memory=full"
            "a program built to be changed while it runs has no such build" option_excludes
        "shared static obj module"
            "only a program (--artifact exe) can be changed while it runs" option_excludes
        "-O2 -O3"
            "the code of -O2 and -O3 relies on what the words it calls are" option_excludes
        "--live
For development: the program takes new definitions of its words while it
runs, from its own user only, through the socket $XDG_RUNTIME_DIR/l2-live-PID
(mode 0600).  `l2 live PID FILE` sends a file's words, :attach PID in the
REPL what is typed, :patch in lev the definition at the cursor.  A call of a
replaced word runs the new code from then on, one that is running ends in
the old; globals keep their values.  A word with another stack effect, or a
struct laid out otherwise, is refused.  Implies --word-table --no-dce
--no-auto-inline and links l2s's library (4 MB); not with -O2, -O3, --strip,
--coverage, --profile, --leak-check or a library.
examples:
  %c app.sl --live -o app" option_long
    "--no-dce" option_new
        "emit every word, even ones main never reaches" option_short
        "--no-dce
Every word is emitted, even the ones main never reaches; eval needs them
for the words only named in eval'd source (with --word-table).
examples:
  %c app.sl --no-dce --word-table" option_long
    "--library-dce" option_new
        "a library: emit only the words its preserve words reach" option_short
        "exe"
            "it is for a library (--artifact shared, static, obj or module)" option_excludes
        "--library-dce
A library holds only the words its preserve words reach (all its words by
default).  Needs --artifact shared, static, obj or module.
examples:
  %c lib.sl --artifact shared --library-dce" option_long
    "--extern-runtime" option_new
        "a library's runtime labels (stacks, print_buf, ...) are
the program's that links it (extern), not its own" option_short
        "exe"
            "it is for a library (--artifact shared, static, obj or module)" option_excludes
        "--extern-runtime
A library's runtime labels (the stacks, print_buf, ...) are the program's
that links it (extern), not its own, so a program and its L2 libraries
share one runtime.  Needs --artifact shared, static, obj or module.
examples:
  %c plugin.sl --artifact obj --extern-runtime" option_long
    "--temp-dir" option_new
        OPT_VALUE "DIR" option_value
        "where a copy of the assembly and --dump-cfg's graph go
(default: build)" option_short
        "--temp-dir DIR
Where the compiler keeps its files: the build cache (.l2cache), a copy of
the assembly, the object files, --dump-cfg's graph, the REPL's session
(default: build).  --clean removes the compiler's files from it.
examples:
  %c app.sl --temp-dir /tmp/l2build
  %c --clean --temp-dir /tmp/l2build" option_long
    "--no-cache" option_new
        "build without the build cache (L2_CACHE_DIR)" option_short
        "--no-cache
No build cache (the source graph and assembly cache in the temp
directory): everything is compiled again and nothing is stored.
examples:
  %c app.sl --no-cache" option_long
    "--force" option_new
        "build again, even when the cache has the output" option_short
        "--force
Builds again even when the cache has the output: compile, assemble and
link; implies --no-cache.
examples:
  %c app.sl --force" option_long
end

[*] -> [*]
word __options-build-and-run
    "Build and run" options_heading
    "--run" option_new
        "run the program once built, with the arguments after --
(l2s exits with its status)" option_short
        "run the program once built, with the arguments after --" option_everyday
        "--emit-asm"
            "--emit-asm writes the assembly instead of a program" option_excludes
        "--emit-ir"
            "--emit-ir prints the IR instead of building a program" option_excludes
        "--emit-tokens"
            "--emit-tokens prints the tokens instead of building a program" option_excludes
        "--leak-check"
            "--leak-check runs the program itself, traced" option_excludes
        "shared static obj module"
            "--run/--dbg are only available when --artifact exe is selected" option_refuses
        "--no-artifact --check --script"
            "--run/--dbg are not available with --no-artifact" option_refuses
        "--run [-- ARGS]
Builds the program, then runs it with the arguments after --; the compiler
exits with its status.  Needs --artifact exe; refused with --emit-asm,
--emit-ir, --emit-tokens, --leak-check, --dbg, --check, --no-artifact and
--script.
examples:
  %c hello.sl --run
  %c grep.sl --run -- pattern file.txt" option_long
    "--build" option_new
        OPT_NONE "[DIR|FILE]" option_value
        "compile and run a build script (DIR/build.sl, FILE, else
./build.sl) in its directory, with the arguments after
--" option_short
        "run a build script (./build.sl)" option_everyday
        "-o --emit-asm --emit-ir --emit-tokens --run --dbg --artifact --watch --no-artifact --ct-run-main --script --leak-check --check"
            "--build builds the script into the cache and runs it" option_excludes
        "--build [DIR|FILE] [-- ARGS]
Compiles a build script (DIR/build.sl, FILE, else ./build.sl) and runs it in
its directory with the arguments after --, L2S set to this compiler; the
compiler exits with its status.  The program is kept in the user's cache
($XDG_CACHE_HOME/l2s, else ~/.cache/l2s; --temp-dir names another place) and
used again until what it is made from changes.  Refused with the options that
name, run or skip an output (-o, --artifact, --run, --script, --check, ...).
See stdlib/build.sl for what a build script does.
examples:
  %c --build
  %c --build examples/build_demo -- test -j 4" option_long
    "--script" option_new
        "--no-artifact --ct-run-main" option_short
        "run it at once, without writing a program" option_everyday
        "shared static obj module"
            "--ct-run-main requires --artifact exe" option_refuses
        "--script
--no-artifact --ct-run-main: the source runs as a script; the compiler
exits with its status.  Its arguments come from --ct-argv.
examples:
  %c tool.sl --script --ct-argv input.txt" option_long
    "--watch" option_new
        "build, then build again each time a .sl file under the
source's directory or an -I directory changes" option_short
        "build again whenever a source file changes" option_everyday
        "--watch
Builds, then builds again each time the source or an .sl file next to it
(or under an -I directory) changes; Ctrl-C stops.  Refused with --check and
--repl.
examples:
  %c app.sl --watch --run" option_long
    "--repl" option_new
        "an interactive prompt (the source file, when one is
given, loaded first): definitions and the values left on
the stack stay between inputs (:help in it)" option_short
        "an interactive prompt" option_everyday
        "-o --emit-asm --emit-ir --emit-tokens --run --dbg --artifact --watch --check --no-artifact --ct-run-main --script --leak-check"
            "--repl builds no program" option_excludes
        "--repl [SOURCE]
An interactive prompt: each line is compiled and run, definitions and the
values left on the stack stay between lines (:help lists its commands).
SOURCE, when given, is loaded first; a session that :save wrote goes on (only
open one you trust: it is code).  Refused with the options that build
or run (-o, --emit-*, --run, --dbg, --artifact, --watch, --check,
--no-artifact, --ct-run-main, --script, --leak-check).
examples:
  %c --repl
  %c --repl mylib.sl" option_long
    "--metaprogram" option_new
        OPT_VALUE "FILE" option_value
        "run the program FILE in place of this one, with the
other arguments: it decides what is compiled" option_short
        "--metaprogram FILE
Compiles the program FILE (into the user's cache, as --build does) and runs it
in place of the compiler, with all the other arguments and L2S set to this
compiler; its status is the command's.  It decides what is compiled, with the
words of stdlib/build.sl.  FILE with a / or ending in .sl is a path; else it
is meta/FILE.sl, looked for where imports are: default compiles what its
arguments say, as l2s without the option does.
examples:
  %c --metaprogram ./tools/checks.sl app.sl -o app
  %c --metaprogram default app.sl --run" option_long
    "-p --plugin" option_new
        OPT_VALUE "NAME[=ARG]" option_value
        "test" option_values
        "load a plugin before the program: plugins/NAME.sl in the
include directories, or a path (test: run the program's
tests)" option_short
        "-p NAME[=ARG], --plugin NAME[=ARG]
Loads a plugin, a file whose compile-time code watches or changes the
compile, before the program is read (repeatable, in order).  NAME with a /
or ending in .sl is a path; else it is plugins/NAME.sl, looked for where
imports are.  Its words are NAME.w, and its plugin-init runs, given ARG by
ct-plugin-arg.  The stdlib has test (runs the program's tests instead of
its main) and registry (a table of commands).
examples:
  %c -p test program.sl --run -- --format tap
  %c -p ./tools/house_rules.sl=strict program.sl" option_long
    "--ct-run-main" option_new
        "build and run the program, l2s's exit status its own" option_short
        "shared static obj module"
            "--ct-run-main requires --artifact exe" option_refuses
        "--ct-run-main
Builds the program after parsing and runs it at compile time (CT is 1 in
it); the compiler exits with its status.  The arguments come from
--ct-argv.  Needs --artifact exe; refused with --libc.
examples:
  %c tool.sl --ct-run-main --ct-argv input.txt" option_long
    "--ct-argv" option_new
        OPT_VALUE "ARG" option_value
        "an argument for the program --ct-run-main runs
(repeatable)" option_short
        "--ct-run-main --script --leak-check"
            "--ct-argv needs --ct-run-main, --script or --leak-check (the arguments of a program --run runs go after --)" option_needs
        "--ct-argv ARG
An argument of the program --ct-run-main, --script or --leak-check runs
(repeatable, in order).  The arguments of a program --run runs go after --
instead.
examples:
  %c tool.sl --script --ct-argv a.txt --ct-argv b.txt" option_long
    "--no-artifact" option_new
        "compile only: write nothing" option_short
        "--no-artifact
Compiles the source and writes no artifact.  Refused with --run and --dbg.
examples:
  %c app.sl --no-artifact -W all" option_long
    "--clean" option_new
        OPT_NONE "[SOURCE]" option_value
        "remove the files l2s wrote in the temp directory
(--temp-dir, build), SOURCE's only when given, and exit" option_short
        "--clean [SOURCE]
Removes the files the compiler writes in the temp directory (--temp-dir,
default build): the build cache, repl.sl, and per source the .asm, .lock,
.ctrun*, .cfg.dot, .link_src, the parallel assembly's parts and the .o
beside its .asm; only SOURCE's when given.  The directory goes too when it
ends up empty.  Other files stay.  Prints what it did and exits; build
options given with it are ignored.
examples:
  %c --clean
  %c --clean app.sl --temp-dir out" option_long
end

[*] -> [*]
word __options-how-fast-it-gets
    "How fast it gets" options_heading
    "-O0" option_new
        "no optimizations" option_short
        "no optimizations" option_everyday
        "-O0
No optimizations: no folding, peephole, unrolling, inlining or assembly
pass, as with --debug.  The last -O given counts.  Refused with
--hot-words.
examples:
  %c app.sl -O0 --emit-asm" option_long
    "-O1" option_new
        "folding, peephole, unrolling, small words inlined, the
assembly pass" option_short
        "-O1
The optimizations of every level: folding, peephole, unrolling, small
words inlined, the assembly pass.  With no -O given, and at -O2, the words
with loops also go through -O3's SSA form.  The last -O given counts.  Refused with
--fast-build.
examples:
  %c app.sl -O3 -O1" option_long
    "-O2" option_new
        "-O1, and larger words inlined, more of the words with
loops through the SSA form" option_short
        "-O2
-O1, and larger words inlined, more so where a call has a constant on top,
and the words with loops compiled through -O3's SSA form, more of them
than with no -O given (slower to compile, larger code).  The last -O given counts.  Refused with
--fast-build.
examples:
  %c app.sl -O2" option_long
    "-O3" option_new
        "-O2, and words through the SSA form: values and locals
in registers (the last -O given counts)" option_short
        "the fastest code (-O1 and -O2 are between)" option_everyday
        "-O3
-O2, and words compiled through an SSA form: stack values and `let`
locals in registers, calls of words whose effect gives their cells
passing them in registers.  --dump-ir and --ir-report show what it did.
The last -O given counts.  Refused with --fast-build.
examples:
  %c app.sl -O3
  %c app.sl -O3 --ir-report --no-artifact" option_long
    "--fast-build" option_new
        "no optimizations and no checks" option_short
        "-O1 -O2 -O3"
            "--fast-build compiles without optimizations" option_excludes
        "--fast-build
Compiles as fast as possible: no optimizations and no checks.  Refused
with -O1, -O2 and -O3, --hot-words and --check.
examples:
  %c app.sl --fast-build --run" option_long
    "--no-auto-inline" option_new
        "no word copied into its callers" option_short
        "--no-auto-inline
No word is copied into its callers (small words are, by default; larger
ones at -O2).  Refused with --hot-words, whose words would be.
examples:
  %c app.sl --no-auto-inline --emit-asm" option_long
    "--no-peephole" option_new
        "no peephole rewrites (`swap drop` to `nip` and the like)" option_short
        "--no-peephole
No peephole rewrites of the op lists (`swap drop` to `nip` and the like).
examples:
  %c app.sl --no-peephole" option_long
    "--no-folding" option_new
        "no constant folding (`2 3 +` stays an add)" option_short
        "--no-folding
No constant folding: `2 3 +` stays two pushes and an add.
examples:
  %c app.sl --no-folding --emit-asm" option_long
    "--no-loop-unroll" option_new
        "no unrolling of loops with a small constant count" option_short
        "--no-loop-unroll
No unrolling of counted loops with a small constant count.
examples:
  %c app.sl --no-loop-unroll" option_long
    "--no-string-dedup" option_new
        "each string literal gets its own copy" option_short
        "--no-string-dedup
Each string literal gets its own copy in the data section (equal ones share
one by default).
examples:
  %c app.sl --no-string-dedup" option_long
    "--no-asm-opt" option_new
        "no optimization of the emitted assembly" option_short
        "--no-asm-opt
No optimization of the emitted assembly (the pass after code generation).
examples:
  %c app.sl --no-asm-opt --emit-asm" option_long
    "--no-gs" option_new
        "the program does not set GS at its start" option_short
        "--no-gs
The program does not set GS at its start.  By default an executable with a
`defer` or arena-scope a throw may leave does (one system call), and finds
the chain of such scopes through it: linking one takes 3 instructions in
place of 7, leaving it 2 in place of 6.  For a program whose process uses GS
itself, or that loads (dlopen) an L2 library that starts threads.
examples:
  %c app.sl --no-gs" option_long
    "--hot-words" option_new
        OPT_VALUE "FILE" option_value
        "the words FILE lists (one per line; l2prof --hot writes
it) are inlined at their calls when up to 32 ops, as
words called with a constant at -O2" option_short
        "--fast-build"
            "--fast-build does no inlining" option_excludes
        "-O0"
            "-O0 does no inlining" option_excludes
        "--no-auto-inline"
            "--no-auto-inline turns inlining off" option_excludes
        "--hot-words FILE
The words FILE lists (one a line; # starts a comment; l2prof --hot writes
it) are inlined at their calls when up to 32 ops, as words called with a
constant at -O2.  Refused with --fast-build, -O0 and --no-auto-inline,
where nothing is inlined.
examples:
  build/l2prof app --hot hot.txt
  %c app.sl --hot-words hot.txt" option_long
    "--profile-use" option_new
        OPT_VALUE "FILE" option_value
        "-O3: inlining and unrolling steered by the l2prof.out of
a program built with -O3 --profile" option_short
        "-O3"
            "--profile-use needs -O3, whose code it steers" option_needs
        "--debug"
            "--profile-use needs -O3, whose code it steers" option_refuses
        "--profile-use FILE
Steers -O3 by the profile FILE, the l2prof.out a program built with
-O3 --profile wrote: larger words are inlined where the program was found
in them, the loops it was found in are unrolled.  The profile goes by the
source lines' text, so it stays good for the lines not changed since.
--profile-layout too: the code it never ran goes last.  Needs -O3.
examples:
  %c app.sl -O3 --profile -o app && ./app
  %c app.sl -O3 --profile-use l2prof.out -o app" option_long
    "--profile-layout" option_new
        "with --profile-use: the code never run last" option_short
        "--profile-use"
            "--profile-layout needs --profile-use, whose profile it goes by" option_needs
        "--profile-layout
With --profile-use: in the words the program was found in, the code it never
ran is written after the rest.  Measure it: some programs gain, others lose.
examples:
  %c app.sl -O3 --profile-use l2prof.out --profile-layout -o app" option_long
end

[*] -> [*]
word __options-checked-while-compiling
    "Checked while compiling" options_heading
    "--check" option_new
        "validate the source: parse and compile, write nothing" option_short
        "only look for mistakes, write nothing" option_everyday
        "-o --emit-asm --emit-ir --emit-tokens --ct-run-main --script --leak-check --watch"
            "--check builds and runs nothing" option_excludes
        "--no-stack-check"
            "--no-stack-check turns off the stack-effect checks" option_excludes
        "--no-extern-type-check"
            "--no-extern-type-check turns off the C argument checks" option_excludes
        "--fast-build"
            "--fast-build turns the checks off" option_excludes
        "--check
Checks the source without running it and writes nothing: parsing, every
definition's words (as --check-references), stack effects, the return
stack (as --check-rstack's checks) and C functions' arguments.  Errors exit
1; warnings exit 0 unless --Werror.  A file without main is checked as a
library, and a line says so.  Refused with -o, --emit-*, --run,
--dbg, --ct-run-main, --script, --leak-check, --watch, --repl,
--no-stack-check, --no-extern-type-check and --fast-build.
examples:
  %c app.sl --check
  %c app.sl --check --Werror
  %c lib.sl --check" option_long
    "--lint" option_new
        "every warning and lint (as -W all)" option_short
        "with every warning" option_everyday
        "--lint
Turns on every warning and lint of l2s's own (as -W all): self-recursion,
unreachable, idiom, exit-code, main-effect, unused, unused-import,
syscall-names, stack-juggling, else-if, must-use.
examples:
  %c app.sl --lint --no-artifact" option_long
    "-W" option_new
        OPT_VALUE "NAME" option_value
        "all redefine self-recursion unreachable idiom exit-code main-effect unused unused-import syscall-names stack-juggling else-if elif-condition must-use effect-missing bare-types memory maybe" option_values
        "enable a warning: redefine, a lint (self-recursion,
unreachable, idiom, exit-code, main-effect, unused,
unused-import, syscall-names, stack-juggling, else-if,
elif-condition, must-use, effect-missing, or a file
plugins/lint/NAME.sl), or all; bare-types: also each ptr
in an effect that does not say of what; memory: also what
a loop never frees (memory=all: more of it; neither is in
all); -W no-NAME turns one off (bare-types: a List or
Map that does not say of what, memory: freed twice or
used after, maybe: a result that may be 0 or an error,
used without a test, must-use, null-read, suspicious,
kinds, implicit-compile-only, skipped-else and local-hides-word
are on by default)" option_short
        "turn a warning on, or off with -W no-NAME" option_everyday
        "-W NAME
Turns on a warning: redefine, or a lint: self-recursion, unreachable,
idiom, exit-code, main-effect, unused, unused-import, syscall-names,
stack-juggling, else-if, must-use, or one of your own, NAME being
plugins/lint/NAME.sl here, in an -I directory or in the stdlib; all turns
on every one of l2s's (as --lint).  memory adds the memory that a loop makes
in each round and never frees (memory=all more of it).  -W no-NAME turns one
off: memory (memory freed twice, used after it was freed, or not freed on one
way through a word), maybe (a result that may be 0 or an error, `T|0` or
`T|Err` in its word's effect, used without a test), must-use (a dropped
result of a word marked so, or that may be an error), kinds (a value of another
kind than the word called takes), suspicious (a test that is always true, a
loop that cannot end, a read past the end of a block and more that cannot be
meant) and implicit-compile-only are on by default.
Repeatable; also -WNAME.
examples:
  %c app.sl -W no-must-use
  %c app.sl -W unused -W unreachable
  %c app.sl -W all --Werror --no-artifact" option_long
    "--Werror" option_new
        "treat all warnings as errors" option_short
        "warnings are errors" option_everyday
        "--Werror
Warnings are errors: a compile with a warning fails (exit 1).
examples:
  %c app.sl --check --Werror" option_long
    "--check-references" option_new
        "report every unknown word in all definitions" option_short
        "--check-references
Reports every unknown word in all definitions and macro bodies, including
the ones main never reaches (by default only the reached ones are
compiled).  --check implies it.
examples:
  %c lib.sl --check-references --no-artifact" option_long
    "--no-effects" option_new
        "no warning of words without an effect above them" option_short
        "--no-effects
No warning of the words without an effect above them (effect-missing).
Effects that are there are checked.  The line `no-effects` in a file does
it for that file.
examples:
  %c app.sl --no-effects" option_long
    "--no-stack-check" option_new
        "no stack effect check (its warnings of words' and call
sites' stack effects)" option_short
        "--no-stack-check
No stack-effect checker: no warnings of words' and call sites' stack
effects against their effects.  Refused with --check.
examples:
  %c app.sl --no-stack-check" option_long
    "--no-extern-type-check" option_new
        "no check of the arguments C functions are given" option_short
        "--no-extern-type-check
No check of the arguments C functions are called with (a warning when the
stack holds fewer values than an extern takes).  Refused with --check.
examples:
  %c app.sl --no-extern-type-check" option_long
end

[*] -> [*]
word __options-checked-while-the-program-runs
    "Checked while the program runs" options_heading
    "--check-memory" option_new
        "guard and quarantine the allocators' blocks: report
overruns, double frees and writes after a free" option_short
        "stop at overruns, double frees and use after free
(--check-memory=full: at every load and store)" option_everyday
        "--check-memory, --check-memory=full
The blocks of halloc, salloc, blk_alloc and arena_alloc get guard bytes
on both sides; a freed block is filled with 0xfd and kept from reuse for
a while.  An overrun, an underrun, a write after a free, a double free
and a free of what is no block are reported on standard error, with the
words that allocated and freed the block, at the free and at exit; the
program then exits 1 (or its own status, when it is not 0).  In a program
that calls C functions, malloc's blocks too.  =full also
checks every @, !, u8@, u8! and +! that touches a guard or a freed block,
as it happens, what memcpy, memeq, strlen and the like use, and the
memory each system call reads or fills (the program is built as -O0).  Turns on --crash-handler.
Only a program is checked: for another artifact it does nothing.  Normal
builds are unchanged.
examples:
  %c app.sl --check-memory && ./app
  %c app.sl --check-memory=full --run" option_long
    "--check-memory=full" option_new
        "the same, also at every @, ! and system call (-O0)" option_short
        "--check-memory, --check-memory=full
The blocks of halloc, salloc, blk_alloc and arena_alloc get guard bytes
on both sides; a freed block is filled with 0xfd and kept from reuse for
a while.  An overrun, an underrun, a write after a free, a double free
and a free of what is no block are reported on standard error, with the
words that allocated and freed the block, at the free and at exit; the
program then exits 1 (or its own status, when it is not 0).  In a program
that calls C functions, malloc's blocks too.  =full also
checks every @, !, u8@, u8! and +! that touches a guard or a freed block,
as it happens, what memcpy, memeq, strlen and the like use, and the
memory each system call reads or fills (the program is built as -O0).  Turns on --crash-handler.
Only a program is checked: for another artifact it does nothing.  Normal
builds are unchanged.
examples:
  %c app.sl --check-memory && ./app
  %c app.sl --check-memory=full --run" option_long
    "--check-threads" option_new
        "report data races and locks taken in different orders" option_short
        "report data races" option_everyday
        "--check-threads, --check-threads=order
For a program with threads (threads.sl): each access of memory that threads
share is noted, with what orders the threads (mutexes, channels, atomics,
joins, ...).  Two accesses of the same bytes by two threads, one of them a
write, with nothing that makes one wait for the other, are reported on
standard error, as are locks taken in different orders by two threads, a
mutex locked twice by its thread, and one unlocked by another; the
program then exits 1 (or its own status, when it is not 0).  It needs no
bad luck in the run: the accesses need not meet.  The program runs 2 to
20 times slower.  :asm code with orders of its own says so with the
thread_note_ words.  Only a program is checked, and one that imports
threads.sl: for others it does nothing.  Normal builds are unchanged.

With =order nothing is checked: the program gets places before each load and
store where the debugger can change from one thread to another, so that
`record order SEED:N` of l2 db finds what two threads do wrong between them
(n @ 1 + n!), in a run one can go back in.  Without the debugger the program
does what it always does.
examples:
  %c app.sl --check-threads --run
  %c app.sl --check-threads=order --debug -o app && l2 db app
  %c app.sl --check-threads -O3 && ./app" option_long
    "--check-threads=order" option_new
        "for l2 db's record order: threads change at any load and
store" option_short
        "--check-threads, --check-threads=order
For a program with threads (threads.sl): each access of memory that threads
share is noted, with what orders the threads (mutexes, channels, atomics,
joins, ...).  Two accesses of the same bytes by two threads, one of them a
write, with nothing that makes one wait for the other, are reported on
standard error, as are locks taken in different orders by two threads, a
mutex locked twice by its thread, and one unlocked by another; the
program then exits 1 (or its own status, when it is not 0).  It needs no
bad luck in the run: the accesses need not meet.  The program runs 2 to
20 times slower.  :asm code with orders of its own says so with the
thread_note_ words.  Only a program is checked, and one that imports
threads.sl: for others it does nothing.  Normal builds are unchanged.

With =order nothing is checked: the program gets places before each load and
store where the debugger can change from one thread to another, so that
`record order SEED:N` of l2 db finds what two threads do wrong between them
(n @ 1 + n!), in a run one can go back in.  Without the debugger the program
does what it always does.
examples:
  %c app.sl --check-threads --run
  %c app.sl --check-threads=order --debug -o app && l2 db app
  %c app.sl --check-threads -O3 && ./app" option_long
    "--check-overflow" option_new
        "stop at a signed + - * neg abs inc dec shl or +! whose
result does not fit (not in words marked wrapping)" option_short
        "stop where a number does not fit" option_everyday
        "--check-overflow
The stdlib's signed arithmetic (+ - * neg abs inc dec shl sal +!) stops the
program when the result does not fit in 64 bits: exit status 134, with the
word, the line and the values.  A shl may reach the sign bit, but not lose
bits.  Words marked `wrapping` are not checked, nor is compile-time code.
examples:
  %c app.sl --check-overflow
  %c app.sl -O3 --check-overflow --run" option_long
    "--check-dstack" option_new
        "check each word's data stack inputs at run time" option_short
        "--check-dstack
Each word whose effect takes cells checks, where it starts, that
the data stack holds them; such a word is not inlined.  --debug turns it on.
examples:
  %c app.sl --check-dstack" option_long
    "--check-rstack" option_new
        "check each word's return stack (at run and compile time)" option_short
        "--check-rstack
Every word checks that it returns with the return stack as it found it;
the program exits 134 naming the word otherwise.  Words that change it say
so with an R: effect.  Also L2_CHECK_RSTACK=1.  --check does the
compile-time half of it.
examples:
  %c app.sl --check-rstack --run" option_long
    "--leak-check" option_new
        "run the program under ptrace and report the memory it
leaves mapped and the descriptors it leaves open" option_short
        "--leak-check
Runs main as native code traced with ptrace and fails on the memory
mappings and file descriptors it leaves open, or releases without owning
them (as --ct-run-main; no executable is written).  Refused with --run,
--dbg, --libc and --repl.
examples:
  %c app.sl --leak-check
  %c app.sl --leak-check --ct-argv input.txt" option_long
    "--stack-guard" option_new
        "a guard page below each stack (every program has it)" option_short
        "--stack-guard
An inaccessible page below each stack: overflowing one stops the program
with a fault and a line that names the stack.  Every program has it, asked
for or not; an :asm _start sets nothing up.
examples:
  %c app.sl --stack-guard --crash-handler" option_long
    "--crash-handler" option_new
        "report a crash with its cause, its word, its line and
its callers; the program has a frame table and DWARF
call frame information (.debug_frame: gdb, perf,
valgrind) and a function per word (.debug_info)" option_short
        "a crash tells its cause, its line and its callers" option_everyday
        "--crash-handler
On a crash, the program prints what happened (the address read or written, a
division by zero, a stack that ran over), the word and its line, the words
that called it and the data stack's depth.  The program has a frame table, DWARF call
frame information (.debug_frame: gdb, perf, valgrind) and a function per
word (.debug_info).  --debug turns it on.
examples:
  %c app.sl --crash-handler" option_long
end

[*] -> [*]
word __options-to-find-a-mistake-or-what-is-slow
    "To find a mistake, or what is slow" options_heading
    "--debug" option_new
        "compile with debug information (DWARF: the source line
of each word's code, a function per word named as the
word, and the call frame information gdb and perf unwind
with), with no optimizations (as -O0), and turn on
--stack-guard, --crash-handler and --check-dstack" option_short
        "for a debugger, and checked while it runs" option_everyday
        "--debug
Debug information: DWARF source lines for each word's code, a function per
word named as the word, and the call frame information gdb and perf unwind
with.  No optimizations, as -O0, whatever -O is given.  Turns on
--stack-guard, --crash-handler and --check-dstack.  Refused with --strip and
--small, which drop it.
examples:
  %c app.sl --debug -o app && gdb ./app
  %c app.sl --debug --dbg" option_long
    "--dbg" option_new
        "launch gdb on the built program after the build" option_short
        "--run"
            "--dbg runs the program itself, under gdb" option_excludes
        "--emit-asm"
            "--emit-asm writes the assembly instead of a program" option_excludes
        "--emit-ir"
            "--emit-ir prints the IR instead of building a program" option_excludes
        "--emit-tokens"
            "--emit-tokens prints the tokens instead of building a program" option_excludes
        "--leak-check"
            "--leak-check runs the program itself, traced" option_excludes
        "shared static obj module"
            "--run/--dbg are only available when --artifact exe is selected" option_refuses
        "--no-artifact --check --script"
            "--run/--dbg are not available with --no-artifact" option_refuses
        "--dbg [-- ARGS]
Builds the program, then runs it under gdb (with the arguments after --).
Use with --debug for source lines.  Needs --artifact exe; refused with
--run and with the options --run is refused with.
examples:
  %c app.sl --debug --dbg" option_long
    "--coverage" option_new
        "the program records the source lines it reaches in
l2cov.out; OUTPUT.covmap lists them (tools/cov/main.sl, l2
cov report it)" option_short
        "which lines ran (l2 cov)" option_everyday
        "shared static obj module"
            "--coverage requires --artifact exe (a program's start maps the counters to l2cov.out)" option_refuses
        "--leak-check"
            "the counters mapped to l2cov.out would be the program's leak: build it once with each" option_excludes
        "--coverage
The program records the source lines it reaches in l2cov.out; OUTPUT.covmap
lists the lines there are.  tools/cov/main.sl (l2 cov) reports them.  Needs
--artifact exe.
examples:
  %c app.sl --coverage -o app && ./app && build/l2cov app" option_long
    "--profile" option_new
        "the program samples where it runs each millisecond of
its CPU time to l2prof.out (tools/prof/main.sl reports it)" option_short
        "where the program spends its time (l2 prof)" option_everyday
        "shared static obj module"
            "only a program (--artifact exe) is profiled" option_excludes
        "--leak-check"
            "l2prof.out, open while the program runs, would be its leak: build it once with each" option_excludes
        "--profile
The program samples where it runs every millisecond of CPU time into
l2prof.out; tools/prof/main.sl (l2 prof) reports it, and its --hot writes a
--hot-words file.  Needs --artifact exe.
examples:
  %c app.sl --profile -o app && ./app && build/l2prof app" option_long
    "--heap-profile" option_new
        "the program records what it allocates, and what of it is
in use, to l2heap.out (l2prof --heap reports it)" option_short
        "shared static obj module"
            "only a program (--artifact exe) is profiled" option_excludes
        "--profile"
            "each needs the program to itself: build it once with each" option_excludes
        "--check-memory --check-memory=full"
            "each has the allocators to itself: build it once with each" option_excludes
        "--leak-check"
            "the profile's own memory would be its leak (l2prof --heap --leaks reports what was not freed)" option_excludes
        "--heap-profile
The program records what it allocates into l2heap.out: how much and how
often, by the calls that led there, and what is still in use.  The file can
be read while the program runs, and is whole however it ends.  build/l2prof
--heap (l2 prof --heap) reports it by source line.  Needs --artifact exe.
examples:
  %c app.sl --heap-profile -o app && ./app && build/l2prof --heap app" option_long
end

[*] -> [*]
word __options-what-the-compiler-says
    "What the compiler says" options_heading
    "-v --verbose" option_new
        OPT_NUMBER "[N]" option_value
        "on stderr: 1 the steps' times and counts (-v alone), 2
each definition and pass, 3 the ops emitted, 4 the
passes' diffs; -vv to -vvvv are 2 to 4" option_short
        "what the compiler does, and how long it takes" option_everyday
        "-v [LEVEL], --verbose LEVEL, -vv ... -vvvv
How much the compiler says on stderr: 1, a summary and the timings (-v
alone); 2, each definition and pass, and what dead-code elimination dropped;
3, the ops emitted; 4, the passes' diffs.  -vv to -vvvv are 2 to 4; -v N takes
N only when it is a number; a level outside 0 to 4 is refused.
examples:
  %c app.sl -v
  %c app.sl -v 3
  %c app.sl -vvvv --no-artifact" option_long
    "--diagnostics-format" option_new
        OPT_VALUE "text|json|sarif" option_value
        "text json sarif" option_values
        "how errors and warnings are reported on stderr: text,
json (one object per line, with fix-its) or sarif (one
SARIF 2.1.0 log at exit)" option_short
        "--diagnostics-format {text,json,sarif}
How errors and warnings are reported on stderr: text (the default); json,
one object per line, with fix-its; sarif, one SARIF 2.1.0 log at exit.
examples:
  %c app.sl --check --diagnostics-format json" option_long
    "--error-limit" option_new
        OPT_VALUE "N" option_value
        "stop after N errors (default: 20)" option_short
        "--error-limit N
Stops after N errors (default 20).
examples:
  %c app.sl --check --error-limit 100" option_long
    "--explain" option_new
        OPT_VALUE "CODE" option_value
        "print what a diagnostic code means (as in error[CODE])
and exit" option_short
        "what an error code means" option_everyday
        "--explain CODE
Prints what a diagnostic code (as in error[CODE]) means and how to fix it,
and exits; an unknown code names the closest one.
examples:
  %c --explain reference-unknown" option_long
    "--time-report" option_new
        OPT_FILE "[PATH]" option_value
        "where the compile's time went: the phases (each file and
its imports, checks, passes, emission, backend), the
slowest definitions and compile-time words, to stderr or
PATH (- : stdout)" option_short
        "--time-report [PATH]
Where the compile's time went, written to stderr after it (or to PATH; -:
stdout): the phases as a tree, each with its time, its share of the whole
and its own time (startup; the parse, each file with the imports it
pulled in, and in each its lexing, compile-time code and macros; the
checks; each optimizer pass; the emission, the SSA form at -O3; the
backend's encoding, layout and writing, or nasm and ld); the 20
definitions that took the most time to parse and emit; the compile-time
words by the time in their own code, with their calls, their total time
and their callers (the source line for the ones the parser ran).
Macros and immediate words are charged to the line that used them.  The
next argument is PATH only when it does not start with - and is no .sl
file; also --time-report=PATH.  Without it the compile reads no clock
for it.
examples:
  %c app.sl --time-report --no-artifact
  %c app.sl --time-report report.json --time-report-format json" option_long
    "--time-report-format" option_new
        OPT_VALUE "text|json" option_value
        "text json" option_values
        "the report as text (the default) or JSON" option_short
        "--time-report-format {text,json}
The time report as text (the default) or one JSON object: total_ms, phases
(name, ms, self_ms, share, count, children), definitions (name, place,
ms, parse_ms, emit_ms), compile_time (name, macro, calls, self_ms,
total_ms, callers) and stacks.  Turns the report on.
examples:
  %c app.sl --time-report-format json --no-artifact" option_long
    "--time-report-stacks" option_new
        OPT_VALUE "PATH" option_value
        "compile-time code's collapsed stacks (LINE;WORD;...
MICROSECONDS) to PATH, for flame graph tools" option_short
        "--time-report-stacks PATH
Writes compile-time code's calls as collapsed stacks to PATH, one line
each: the source line, the words called from it, and the microseconds
spent in the last word's own code (FILE:LINE;WORD;WORD 123), the format
l2 prof --collapsed writes and flame graph tools (flamegraph.pl,
speedscope) read.  Turns the report on.
examples:
  %c gen.sl --time-report-stacks ct.folded --no-artifact" option_long
    "--events-stream" option_new
        OPT_VALUE "PATH" option_value
        "write the compiler's events as JSON lines to PATH" option_short
        "--no-events"
            "--events-stream cannot be combined with --no-events" option_refuses
        "--no-events-json"
            "--events-stream cannot be combined with --no-events-json" option_refuses
        "--events-stream PATH
Writes the compiler's events (compile.begin, definition.*, compiler.error,
the ones compile-time code emits, ...) to PATH as JSON lines, one object
each, as they happen.  A source, or a file with something else in it, is
not written over.  --events-filter limits which.  Refused with
--no-events and --no-events-json.
examples:
  %c app.sl --events-stream events.jsonl
  %c app.sl --events-stream ev.jsonl --events-filter 'compiler.error*'" option_long
    "--events-filter" option_new
        OPT_VALUE "PATTERNS" option_value
        "comma-separated event name patterns limiting what
--events-stream writes" option_short
        "--events-stream"
            "--events-filter needs --events-stream" option_needs
        "--events-filter PATTERNS
Comma-separated glob patterns (fnmatch) of the event names --events-stream
writes; the others are not written.  Needs --events-stream.
examples:
  %c app.sl --events-stream ev.jsonl --events-filter 'compiler.error*,definition.*'" option_long
    "--no-events" option_new
        "no compiler events: no handlers, no error recovery" option_short
        "--no-events
No compiler events at all: no event file, no compile-time handlers, no
error recovery through them.  Refused with --events-stream.
examples:
  %c app.sl --no-events" option_long
    "--no-events-json" option_new
        "no event stream (handlers and recovery stay on)" option_short
        "--no-events-json
No event file (--events-stream is refused with it); compile-time handlers
and error recovery stay on.
examples:
  %c app.sl --no-events-json" option_long
end

[*] -> [*]
word __options-compile-time-code
    "Compile-time code" options_heading
    "--ct-profile" option_new
        OPT_FILE "[PATH]" option_value
        "time each word compile-time code runs (calls included)
and print the 50 slowest to stderr, stdout or a file" option_short
        "--ct-profile [PATH]
Times each word compile-time code runs (its calls included, a recursive
call's time once) and prints the 50 slowest to stderr, or to PATH (stdout:
stdout): a view of --time-report's compile-time calls.  The next argument is
PATH only when it does not start with - and is no .sl file.
examples:
  %c app.sl --ct-profile --no-artifact" option_long
    "--macro-profile" option_new
        OPT_PATH "[PATH]" option_value
        "each macro's expansions, tokens and time after the
compile, to stderr (the default), stdout (- or stdout)
or a file" option_short
        "--macro-profile [PATH]
Prints how often each macro expanded and how long it took, to stderr, or
to PATH (- or stdout: stdout).  The next argument is PATH only when it does
not start with -.  A view of --time-report's call tree: the macros' rows
there, added up by macro (constants count as macros).
examples:
  %c app.sl --macro-profile --no-artifact
  %c app.sl --macro-profile macros.txt" option_long
    "--macro-preview" option_new
        "each macro expansion printed to stderr as it is read" option_short
        "--macro-preview
Prints each macro expansion and rewrite as it is applied, to stderr, during
parsing.
examples:
  %c app.sl --macro-preview --no-artifact" option_long
    "--ct-break" option_new
        OPT_VALUE "NAME" option_value
        "each time compile-time code runs NAME, print the stack
and the calls (repeatable)" option_short
        "--ct-break NAME
Each time compile-time code runs NAME, prints the stack and the calls
(repeatable).
examples:
  %c app.sl --ct-break my-macro-helper --no-artifact" option_long
    "--ct-control" option_new
        OPT_VALUE "IN,OUT" option_value
        "step through compile-time code: commands from the
descriptor IN, stops to OUT (l2 db --ct uses it)" option_short
        "--ct-control IN,OUT
Compile-time code run by a debugger: the commands are read from the open
descriptor IN and the stops written to OUT, a line of JSON each
(selfhost/l2s_ctdebug.sl lists them).  l2 db --ct is that debugger, with a
prompt.
examples:
  l2 db --ct app.sl" option_long
    "--ct-time-limit" option_new
        OPT_VALUE "SECONDS" option_value
        "CPU time compile-time code may take" option_short
        "--ct-time-limit SECONDS
The CPU time compile-time code may take (default 60; 0: no limit): the
programs it starts and the parse of text it compiles do not count.  At
the limit, the error names the word running and the words that called it.
examples:
  %c gen.sl --ct-time-limit 0" option_long
    "--ct-memory-limit" option_new
        OPT_VALUE "MB" option_value
        "memory compile-time code may take" option_short
        "--ct-memory-limit MB
The memory parsing and compile-time code may use (default 8192; 0: no
limit).
examples:
  %c gen.sl --ct-memory-limit 16384" option_long
    "--ct-max-depth" option_new
        OPT_VALUE "N" option_value
        "nested compile-time calls (default: 1000)" option_short
        "--ct-max-depth N
How deep compile-time calls may nest (default 1000).
examples:
  %c ctheavy.sl --ct-max-depth 10000" option_long
    "--max-expansions" option_new
        OPT_VALUE "N" option_value
        "macro expansions a compile may do (default: 1000000)" option_short
        "--max-expansions N
The macro expansions a compile may do in all (default 1000000).
examples:
  %c dsl.sl --max-expansions 5000000" option_long
    "--macro-expansion-limit" option_new
        OPT_VALUE "N" option_value
        "nested macro expansion depth (default: 256)" option_short
        "--macro-expansion-limit N
The deepest macro expansions may nest (default 256).
examples:
  %c app.sl --macro-expansion-limit 1024" option_long
end

[*] -> [*]
word __options-what-the-compiler-sees
    "What the compiler sees" options_heading
    "--emit-asm" option_new
        "write the assembly and stop" option_short
        "--emit-asm
Writes the assembly (OUTPUT, or STEM.asm) instead of building: no
assembler, no linker.  Refused with --run, --dbg and --repl.
examples:
  %c hello.sl --emit-asm
  %c hello.sl --emit-asm -O3 -o hello.asm" option_long
    "--annotate-asm" option_new
        "put the source line of the code that follows in the
assembly, as a comment (`; file.sl:12 dup *`)" option_short
        "--annotate-asm
Puts the source line of the code that follows in the assembly, as a
comment (`; file.sl:12 dup *`); at -O3 the line of the op each value of
the SSA form was made for.
examples:
  %c app.sl --emit-asm --annotate-asm" option_long
    "--emit-tokens" option_new
        "print the tokens of the source file (LINE:COLUMN TOKEN)
and exit" option_short
        "--emit-tokens
Prints the tokens of the source file, one a line (LINE:COLUMN TOKEN), and
exits without building.  Refused with --run, --dbg and --repl.
examples:
  %c app.sl --emit-tokens" option_long
    "--emit-ir" option_new
        "print the ops of the program's definitions and exit" option_short
        "--emit-ir
Prints the op lists of the program's own definitions, as parsed, and exits
without building.  Refused with --run, --dbg and --repl.
examples:
  %c app.sl --emit-ir | less" option_long
    "--emit-effects" option_new
        "print the words' stack effects, a line each, and exit" option_short
        "--emit-effects
Prints each word's stack effect as the stack check finds it, a line each
(NAME INPUTS OUTPUTS FILE:LINE, then commented when an effect is
above the word), and exits without building; a ? is a count not known.
l2 effects writes the missing effects from it.
examples:
  %c app.sl --emit-effects" option_long
    "--emit-types" option_new
        "print the types of what the words take and leave, and
exit" option_short
        "--emit-types
Prints the types of what each word takes and leaves, as they are found in its
code, in what is called and in its callers, a line each (FILE:LINE NAME INPUTS
OUTPUTS, a tab between them), and exits without building.  + is the second cell
of a text or a number of two cells, =N the N-th input again, ?int a number by
its callers only, |0 an address that is 0 on some way, ? not known.
examples:
  %c app.sl --emit-types" option_long
    "--emit-kinds" option_new
        "print the program's types, a line each, and exit" option_short
        "--emit-kinds
Prints the program's kinds, a line each (NAME FORM BASE CELLS PARTS), and
exits without building.
examples:
  %c app.sl --emit-kinds" option_long
    "--emit-structs" option_new
        "print the program's structs, a line each, and exit" option_short
        "--emit-structs
Prints the program's structs, a line each (struct NAME SIZE ALIGN FORM),
and a line for each field (field NAME.FIELD OFFSET SIZE COUNT TYPE), and
exits without building.
examples:
  %c app.sl --emit-structs" option_long
    "--emit-touches" option_new
        "print what the called :asm words do with memory, a line each, and exit" option_short
        "--emit-touches
Prints what is read off the text of each :asm word the program calls, and
exits without building: NAME, for each input (the lowest first) r, w and k
when what it points to is read or written or the input is kept in memory
(! where that surely happens), or -; after -> what each output is made of
(inputs by number, = the input itself, m loaded, p a place, c a number); `other` for memory no
input leads to (1 read, 2 written, 4 a system call).
examples:
  %c app.sl --emit-touches" option_long
    "--emit-model" option_new
        OPT_VALUE "FILE" option_value
        "write the program's definitions (those compile-time code
made too), types and imports to FILE as JSON" option_short
        "--emit-model FILE
Writes what the program is made of to FILE as one JSON object, {\"defs\":
[...], \"types\": [...], \"imports\": [...]}, once its checks are done.  A
definition has its name, kind, file, line, whether the file is one of the
program's own, the cells it takes and leaves (in, out), its effect,
and made_by when compile-time code, a struct or a macro made it: what, at
which file, line and column.  With --check nothing else is written.
examples:
  %c program.sl --check --emit-model model.json" option_long
    "--dump-ir" option_new
        "-O3: print each word's SSA form, with the registers
given to its values" option_short
        "--dump-ir
With -O3: prints each word's SSA form, with the registers given to its
values, to stderr.
examples:
  %c app.sl -O3 --dump-ir --no-artifact" option_long
    "--o3-fallbacks" option_new
        "-O3: list the words compiled as at -O2, where each is
defined and why" option_short
        "-O3"
            "--o3-fallbacks needs -O3, whose words it lists" option_needs
        "--debug"
            "--o3-fallbacks needs -O3, whose words it lists" option_refuses
        "--o3-fallbacks
With -O3: lists the words its SSA form does not take, which are compiled
as at -O2 (correct, but slower): where each is defined and why, on stderr,
and how many there are.  Needs -O3.
examples:
  %c app.sl -O3 --o3-fallbacks -o app" option_long
    "--opt-notes" option_new
        "-O3: say at each line of your files what the optimizer
did there, and what not and why" option_short
        "-O3"
            "--opt-notes needs -O3, whose work it tells" option_needs
        "--debug"
            "--opt-notes needs -O3, whose work it tells" option_refuses
        "--opt-notes
With -O3: a line on stderr for each thing the optimizer did at a line of
the program's own files, or did not do, `FILE:LINE: KIND: TEXT`:
  copied    a word's code is put in place of its call
  called    a call in a loop that stays one, and why
  vectors   how many rounds of a loop go at once, or why one after the other
  unrolled  rounds between two tests of a loop's end (--profile-use)
  once      a call of a pure word made before the loop
  same      a call of a pure word that was made already
  law       a law of the program was used (lang/law.sl)
  memory    values of a word with a loop that have no register
  slower    the word is compiled as at -O2, and why
lev shows them beside the code (:optimizer), and the language server too.
examples:
  %c app.sl -O3 --opt-notes --no-artifact" option_long
    "--ir-report" option_new
        "-O3: say for each word whether it went through the SSA
form, or why not" option_short
        "--ir-report
With -O3: says for each word whether it went through the SSA form, or why
not, on stderr.
examples:
  %c app.sl -O3 --ir-report --no-artifact" option_long
    "--dump-cfg" option_new
        OPT_PATH "[PATH]" option_value
        "write each word's control flow graph as Graphviz DOT
(default: TEMP_DIR/SOURCE.cfg.dot)" option_short
        "--dump-cfg [PATH]
Writes each word's control flow graph as Graphviz DOT (default:
TEMP-DIR/STEM.cfg.dot).  The next argument is PATH only when it does not
start with -.
examples:
  %c app.sl --dump-cfg cfg.dot --no-artifact && dot -Tsvg cfg.dot > cfg.svg" option_long
    "--preview" option_new
        "the compile-time code run and the source it left, as
ops, printed to stdout after the compile" option_short
        "--preview
Prints the source as it is after macro expansion and compile-time
execution, and the compile-time code that ran.
examples:
  %c app.sl --preview --no-artifact" option_long
end

[*] -> [*]
word __options-about-it
    "About it" options_heading
    "-h --help" option_new
        OPT_NONE "[OPTION]" option_value
        "the options of every day; with an option before or after
it, all about that one" option_short
        "these options; with an option, all about that one" option_everyday
        "-h, --help [OPTION]
Prints the options used most and exits 0 (--help-all: all of them).  With
another option on the command line (before or after it), prints that
option's help instead: what it does, what it is used with, and examples.
--help wins over every other option; nothing is built.
examples:
  %c --help
  %c --help --check
  %c -O3 --help" option_long
    "--help-all" option_new
        "every option there is" option_short
        "every option there is" option_everyday
        "--help-all
Prints every option with what it does, and exits 0.
examples:
  %c --help-all | less" option_long
    "--completion" option_new
        OPT_VALUE "SHELL" option_value
        "bash" option_values
        "print what makes the shell complete these options" option_short
        "--completion bash
Prints a script for bash, made from the options there are: a name that
starts with - is completed, and the value of an option that has a few
(--artifact, --linker, -W ...); anything else is a file.  With --metaprogram
FILE the options of that metaprogram are among them.
examples:
  eval \"$(%c --completion bash)\"
  %c --completion bash > ~/.local/share/bash-completion/completions/%c" option_long
    "--docs" option_new
        OPT_NONE "[FILE]" option_value
        "list the documented words (a `#name [...] -> [...]`
comment above them) of the stdlib, or of FILE and what
it imports, and exit (build/l2docs browses them)" option_short
        "--docs [FILE]
Lists the documented words (with an effect above them) of the
stdlib, or of FILE and the files it imports, with their effect and
place, then their count, and exits; a file's private words (__NAME) only
for a --docs-query starting with __.  --docs-query filters them.
build/l2docs is the interactive browser.
examples:
  %c --docs
  %c app.sl --docs
  %c --docs --docs-query split" option_long
    "--docs-query" option_new
        OPT_VALUE "Q" option_value
        "only those whose name or comment holds Q" option_short
        "--docs-query QUERY
Only the documented words whose name or comment holds QUERY; --docs-query
alone is --docs (the last query given counts).
examples:
  %c --docs-query str_
  %c app.sl --docs-query parse" option_long
    "--version" option_new
        "print the version and exit" option_short
        "--version
Prints the compiler's version and exits.  Wins over every option but
--help.
examples:
  %c --version" option_long
    "--check-integrity" option_new
        "check l2s's own tables (its diagnostic codes) and exit" option_short
        "--check-integrity
Checks the compiler's own table of diagnostic codes (each registered once and
known to --explain), prints ok or what is wrong, and exits.
examples:
  %c --check-integrity" option_long
end

# All of them, into the table.
[*] -> [*]
word compiler_options
    __options-what-is-built
    __options-build-and-run
    __options-how-fast-it-gets
    __options-checked-while-compiling
    __options-checked-while-the-program-runs
    __options-to-find-a-mistake-or-what-is-slow
    __options-what-the-compiler-says
    __options-compile-time-code
    __options-what-the-compiler-sees
    __options-about-it
end
