# Of l2s.sl, the compiler, which imports this file in its place: --help.

# BEGIN OPTION HELP
# --help OPTION's text of each option, after a line "~~~ NAMES" (the names
# it goes by, space-separated; %c in the text: the compiler's name).
[*] -> [*, addr:ptr | n:int]
word oh-texts
    "~~~ -h --help\n-h, --help [OPTION]\nPrints the options and exits 0.  With another option on the command line\n(before or after it), prints that option's help instead: what it does,\nwhat it is used with, and examples.  --help wins over every other option;\nnothing is built.\nexamples:\n  %c --help\n  %c --help --check\n  %c -O3 --help\n~~~ -o\n-o OUTPUT\nThe path of what is built.  Without it: a.out for a program, libSTEM.so\nfor --artifact shared, libSTEM.a for static, STEM.o for obj and module,\nSTEM.asm with --emit-asm (STEM: the source's name without .sl).\nRefused with --check and --repl.\nexamples:\n  %c hello.sl -o hello\n  %c lib.sl --artifact shared -o build/libmine.so\n~~~ -I --include\n-I DIR, --include DIR\nAdds DIR to where imports are looked for (repeatable, in order).  An\n`import NAME` is looked for in the importing file's directory, ., ./stdlib,\nthe -I directories, then the compiler's own root and its stdlib.  --docs\nFILE looks there too.  Also -IDIR and --include=DIR.\nexamples:\n  %c app.sl -I libs -I vendor/l2\n  %c app.sl --include=../shared\n~~~ --artifact\n--artifact {exe,shared,static,obj,module}\nWhat is built: exe, a program (the default); shared, a shared library\n(libSTEM.so); static, a static library (libSTEM.a); obj, an object file\n(STEM.o); module, an object and a NAME.l2i interface that programs import.\n--run, --dbg, --ct-run-main, --script, --coverage, --profile and --pie need\nexe; --c-abi, --library-dce and --extern-runtime need another kind.  obj,\nstatic and module are not linked: -l, -L, -Wl, --strip and link files are\nrefused with them.\nexamples:\n  %c lib.sl --artifact shared\n  %c util.sl --artifact module -o util.o\n  %c lib.sl --artifact static --c-abi\n~~~ --c-abi --sysv-wrappers\n--c-abi, --sysv-wrappers\nA library whose words C calls: a SysV C ABI wrapper for each word, int64_t\nl2_NAME(size_t argc, ...), and a C header beside the output.  Needs\n--artifact shared, static, obj or module.  --emit-header gives C functions\nwith types.\nexamples:\n  %c mathlib.sl --artifact shared --c-abi\n  cc main.c -L. -lmathlib\n~~~ --emit-header\n--emit-header[=FILE]\nWith --c-abi: the words the program itself defines are C functions of their\nown names, with the C types of the kinds in their effects\n(double area(double w, double h);), declared in FILE or in the header beside\nthe output with the structs and enums they use.  The top output is the\nresult, the others are written where pointer parameters say.  A word whose\neffect is not known is left out.  Any thread may call them.  Refused with\n--artifact module and --extern-runtime.\nexamples:\n  %c geo.sl --artifact shared --c-abi --emit-header\n  %c geo.sl --artifact static --c-abi --emit-header=include/geo.h\n~~~ --emit-header-prefix\n--emit-header-prefix P\nPuts P before every C name --emit-header gives: functions, types and enum\nconstants (for words named as something of C is).\nexamples:\n  %c geo.sl --artifact shared --c-abi --emit-header --emit-header-prefix geo_\n~~~ --emit-asm\n--emit-asm\nWrites the assembly (OUTPUT, or STEM.asm) instead of building: no\nassembler, no linker.  Refused with --run, --dbg and --repl.\nexamples:\n  %c hello.sl --emit-asm\n  %c hello.sl --emit-asm -O3 -o hello.asm\n~~~ --events-stream\n--events-stream PATH\nWrites the compiler's events (compile.begin, definition.*, compiler.error,\nthe ones compile-time code emits, ...) to PATH as JSON lines, one object\neach, as they happen.  A source, or a file with something else in it, is\nnot written over.  --events-filter limits which.  Refused with\n--no-events and --no-events-json.\nexamples:\n  %c app.sl --events-stream events.jsonl\n  %c app.sl --events-stream ev.jsonl --events-filter 'compiler.error*'\n~~~ --events-filter\n--events-filter PATTERNS\nComma-separated glob patterns (fnmatch) of the event names --events-stream\nwrites; the others are not written.  Needs --events-stream.\nexamples:\n  %c app.sl --events-stream ev.jsonl --events-filter 'compiler.error*,definition.*'\n~~~ --no-events\n--no-events\nNo compiler events at all: no event file, no compile-time handlers, no\nerror recovery through them.  Refused with --events-stream.\nexamples:\n  %c app.sl --no-events\n~~~ --no-events-json\n--no-events-json\nNo event file (--events-stream is refused with it); compile-time handlers\nand error recovery stay on.\nexamples:\n  %c app.sl --no-events-json\n~~~ --temp-dir\n--temp-dir DIR\nWhere the compiler keeps its files: the build cache (.l2cache), a copy of\nthe assembly, the object files, --dump-cfg's graph, the REPL's session\n(default: build).  --clean removes the compiler's files from it.\nexamples:\n  %c app.sl --temp-dir /tmp/l2build\n  %c --clean --temp-dir /tmp/l2build\n~~~ --debug\n--debug\nDebug information: DWARF source lines for each word's code, a function per\nword named as the word, and the call frame information gdb and perf unwind\nwith.  No optimizations, as -O0, whatever -O is given.  Turns on\n--stack-guard, --crash-handler and --check-dstack.  Refused with --strip and\n--small, which drop it.\nexamples:\n  %c app.sl --debug -o app && gdb ./app\n  %c app.sl --debug --dbg\n~~~ --build\n--build [DIR|FILE] [-- ARGS]\nCompiles a build script (DIR/build.sl, FILE, else ./build.sl) and runs it in\nits directory with the arguments after --, L2S set to this compiler; the\ncompiler exits with its status.  The program is kept in the user's cache\n($XDG_CACHE_HOME/l2s, else ~/.cache/l2s; --temp-dir names another place) and\nused again until what it is made from changes.  Refused with the options that\nname, run or skip an output (-o, --artifact, --run, --script, --check, ...).\nSee stdlib/build.sl for what a build script does.\nexamples:\n  %c --build\n  %c --build examples/build_demo -- test -j 4\n~~~ --metaprogram\n--metaprogram FILE\nCompiles the program FILE (into the user's cache, as --build does) and runs it\nin place of the compiler, with all the other arguments and L2S set to this\ncompiler; its status is the command's.  It decides what is compiled, with the\nwords of stdlib/build.sl.  FILE with a / or ending in .sl is a path; else it\nis meta/FILE.sl, looked for where imports are: default compiles what its\narguments say, as l2s without the option does.\nexamples:\n  %c --metaprogram ./tools/checks.sl app.sl -o app\n  %c --metaprogram default app.sl --run\n~~~ --run\n--run [-- ARGS]\nBuilds the program, then runs it with the arguments after --; the compiler\nexits with its status.  Needs --artifact exe; refused with --emit-asm,\n--emit-ir, --emit-tokens, --leak-check, --dbg, --check, --no-artifact and\n--script.\nexamples:\n  %c hello.sl --run\n  %c grep.sl --run -- pattern file.txt\n~~~ --dbg\n--dbg [-- ARGS]\nBuilds the program, then runs it under gdb (with the arguments after --).\nUse with --debug for source lines.  Needs --artifact exe; refused with\n--run and with the options --run is refused with.\nexamples:\n  %c app.sl --debug --dbg\n~~~ --clean\n--clean [SOURCE]\nRemoves the files the compiler writes in the temp directory (--temp-dir,\ndefault build): the build cache, repl.sl, and per source the .asm, .lock,\n.ctrun*, .cfg.dot, .link_src, the parallel assembly's parts and the .o\nbeside its .asm; only SOURCE's when given.  The directory goes too when it\nends up empty.  Other files stay.  Prints what it did and exits; build\noptions given with it are ignored.\nexamples:\n  %c --clean\n  %c --clean app.sl --temp-dir out\n~~~ --repl\n--repl [SOURCE]\nAn interactive prompt: each line is compiled and run, definitions and the\nvalues left on the stack stay between lines (:help lists its commands).\nSOURCE, when given, is loaded first; a session that :save wrote goes on (only\nopen one you trust: it is code).  Refused with the options that build\nor run (-o, --emit-*, --run, --dbg, --artifact, --watch, --check,\n--no-artifact, --ct-run-main, --script, --leak-check).\nexamples:\n  %c --repl\n  %c --repl mylib.sl\n~~~ -l\n-l LIB\nLinks the library: -l m is libm, -l libc.so.6 is the file of that name, a\nname with a / is a path.  With alternatives, 'NAME|NAME2|...', the first one\ninstalled is linked.  Repeatable; also -lLIB.  Refused with\n--artifact obj, static and module, which are not linked.\nexamples:\n  %c app.sl -l m\n  %c app.sl -l sqlite3 -l z\n  %c app.sl -l 'libssl.so.3|libssl.so.4'\n~~~ -L\n-L DIR\nDIR is searched for -l's libraries.  Repeatable; also -LDIR.\nRefused with --artifact obj, static and module.\nexamples:\n  %c app.sl -L /opt/lib -l mine\n~~~ -Wl\n-Wl,OPT[,OPT...]\nPasses the comma-separated options to the linker, as ld's: what l2s's own\nlinker does not know, ld or cc links (see --linker).  Refused with --artifact obj,\nstatic and module.\nexamples:\n  %c app.sl -Wl,-rpath,/opt/lib\n~~~ --no-folding\n--no-folding\nNo constant folding: `2 3 +` stays two pushes and an add.\nexamples:\n  %c app.sl --no-folding --emit-asm\n~~~ --no-peephole\n--no-peephole\nNo peephole rewrites of the op lists (`swap drop` to `nip` and the like).\nexamples:\n  %c app.sl --no-peephole\n~~~ --no-loop-unroll\n--no-loop-unroll\nNo unrolling of counted loops with a small constant count.\nexamples:\n  %c app.sl --no-loop-unroll\n~~~ --no-auto-inline\n--no-auto-inline\nNo word is copied into its callers (small words are, by default; larger\nones at -O2).  Refused with --hot-words, whose words would be.\nexamples:\n  %c app.sl --no-auto-inline --emit-asm\n~~~ --no-dce\n--no-dce\nEvery word is emitted, even the ones main never reaches; eval needs them\nfor the words only named in eval'd source (with --word-table).\nexamples:\n  %c app.sl --no-dce --word-table\n~~~ --word-table\n--word-table\nEmits l2_word_table, each word's name and native address, so eval in\nlibl2 calls the program's own words natively.  Usually with --no-dce.\nexamples:\n  %c app.sl --word-table --no-dce\n~~~ --live\n--live\nFor development: the program takes new definitions of its words while it\nruns, from its own user only, through the socket $XDG_RUNTIME_DIR/l2-live-PID\n(mode 0600).  `l2 live PID FILE` sends a file's words, :attach PID in the\nREPL what is typed, :patch in lev the definition at the cursor.  A call of a\nreplaced word runs the new code from then on, one that is running ends in\nthe old; globals keep their values.  A word with another stack effect, or a\nstruct laid out otherwise, is refused.  Implies --word-table --no-dce\n--no-auto-inline and links l2s's library (4 MB); not with -O2, -O3, --strip,\n--coverage, --profile, --leak-check or a library.\nexamples:\n  %c app.sl --live -o app\n~~~ --no-string-dedup\n--no-string-dedup\nEach string literal gets its own copy in the data section (equal ones share\none by default).\nexamples:\n  %c app.sl --no-string-dedup\n~~~ --no-asm-opt\n--no-asm-opt\nNo optimization of the emitted assembly (the pass after code generation).\nexamples:\n  %c app.sl --no-asm-opt --emit-asm\n~~~ --no-gs\n--no-gs\nThe program does not set GS at its start.  By default an executable with a\n`defer` or arena-scope a throw may leave does (one system call), and finds\nthe chain of such scopes through it: linking one takes 3 instructions in\nplace of 7, leaving it 2 in place of 6.  For a program whose process uses GS\nitself, or that loads (dlopen) an L2 library that starts threads.\nexamples:\n  %c app.sl --no-gs\n~~~ -O0\n-O0\nNo optimizations: no folding, peephole, unrolling, inlining or assembly\npass, as with --debug.  The last -O given counts.  Refused with\n--hot-words.\nexamples:\n  %c app.sl -O0 --emit-asm\n~~~ -O1\n-O1\nThe optimizations of every level: folding, peephole, unrolling, small\nwords inlined, the assembly pass.  With no -O given, and at -O2, the words\nwith loops also go through -O3's SSA form.  The last -O given counts.  Refused with\n--fast-build.\nexamples:\n  %c app.sl -O3 -O1\n~~~ -O2\n-O2\n-O1, and larger words inlined, more so where a call has a constant on top,\nand the words with loops compiled through -O3's SSA form, more of them\nthan with no -O given (slower to compile, larger code).  The last -O given counts.  Refused with\n--fast-build.\nexamples:\n  %c app.sl -O2\n~~~ -O3\n-O3\n-O2, and words compiled through an SSA form: stack values and `let`\nlocals in registers, calls of words whose effect gives their cells\npassing them in registers.  --dump-ir and --ir-report show what it did.\nThe last -O given counts.  Refused with --fast-build.\nexamples:\n  %c app.sl -O3\n  %c app.sl -O3 --ir-report --no-artifact\n~~~ --dump-ir\n--dump-ir\nWith -O3: prints each word's SSA form, with the registers given to its\nvalues, to stderr.\nexamples:\n  %c app.sl -O3 --dump-ir --no-artifact\n~~~ --o3-fallbacks\n--o3-fallbacks\nWith -O3: lists the words its SSA form does not take, which are compiled\nas at -O2 (correct, but slower): where each is defined and why, on stderr,\nand how many there are.  Needs -O3.\nexamples:\n  %c app.sl -O3 --o3-fallbacks -o app\n~~~ --ir-report\n--ir-report\nWith -O3: says for each word whether it went through the SSA form, or why\nnot, on stderr.\nexamples:\n  %c app.sl -O3 --ir-report --no-artifact\n~~~ --backend\n--backend {native,nasm}\nHow the assembly becomes machine code: native, the compiler's own\nassembler (the default); nasm.  The own assembler writes a static\nexecutable itself; its object, or nasm's, is linked for the rest (see\n--linker).  L2_BACKEND sets the default.\nexamples:\n  %c app.sl --backend nasm\n  L2_BACKEND=nasm %c app.sl\n~~~ --emit-ir\n--emit-ir\nPrints the op lists of the program's own definitions, as parsed, and exits\nwithout building.  Refused with --run, --dbg and --repl.\nexamples:\n  %c app.sl --emit-ir | less\n~~~ --emit-tokens\n--emit-tokens\nPrints the tokens of the source file, one a line (LINE:COLUMN TOKEN), and\nexits without building.  Refused with --run, --dbg and --repl.\nexamples:\n  %c app.sl --emit-tokens\n~~~ --emit-effects\n--emit-effects\nPrints each word's stack effect as the stack check finds it, a line each\n(NAME INPUTS OUTPUTS FILE:LINE, then commented when an effect is\nabove the word), and exits without building; a ? is a count not known.\nl2 effects writes the missing effects from it.\nexamples:\n  %c app.sl --emit-effects\n~~~ --emit-types\n--emit-types\nPrints the types of what each word takes and leaves, as they are found in its\ncode, in what is called and in its callers, a line each (FILE:LINE NAME INPUTS\nOUTPUTS, a tab between them), and exits without building.  + is the second cell\nof a text or a number of two cells, =N the N-th input again, ?int a number by\nits callers only, |0 an address that is 0 on some way, ? not known.\nexamples:\n  %c app.sl --emit-types\n~~~ --emit-kinds\n--emit-kinds\nPrints the program's kinds, a line each (NAME FORM BASE CELLS PARTS), and\nexits without building.\nexamples:\n  %c app.sl --emit-kinds\n~~~ --emit-structs\n--emit-structs\nPrints the program's structs, a line each (struct NAME SIZE ALIGN FORM),\nand a line for each field (field NAME.FIELD OFFSET SIZE COUNT TYPE), and\nexits without building.\nexamples:\n  %c app.sl --emit-structs\n~~~ --annotate-asm\n--annotate-asm\nPuts the source line of the code that follows in the assembly, as a\ncomment (`; file.sl:12 dup *`); at -O3 the line of the op each value of\nthe SSA form was made for.\nexamples:\n  %c app.sl --emit-asm --annotate-asm\n~~~ --pie\n--pie\nA position-independent executable: the dynamic loader loads it at a random\naddress.  Needs --artifact exe.\nexamples:\n  %c app.sl --pie\n~~~ --libc\n--libc\nThe C library starts the program (its main calls the L2 main) and is\nlinked in: C functions, stdio buffers and atexit work as in a C program.\nRefused with --leak-check, --ct-run-main and --script.\nexamples:\n  %c app.sl --libc -l m\n~~~ --stack-size\n--stack-size BYTES\nThe data stack's size (default 65536): a multiple of 16, at least 4096.\nexamples:\n  %c deep.sl --stack-size 1048576\n~~~ --rstack-size\n--rstack-size BYTES\nThe return stack's size (default 65536): a multiple of 16, at least 4096.\nexamples:\n  %c recurse.sl --rstack-size 1048576\n~~~ --stack-guard\n--stack-guard\nAn inaccessible page below each stack: overflowing one stops the program\nwith a fault and a line that names the stack.  Every program has it, asked\nfor or not; an :asm _start sets nothing up.\nexamples:\n  %c app.sl --stack-guard --crash-handler\n~~~ --crash-handler\n--crash-handler\nOn a crash, the program prints what happened (the address read or written, a\ndivision by zero, a stack that ran over), the word and its line, the words\nthat called it and the data stack's depth.  The program has a frame table, DWARF call\nframe information (.debug_frame: gdb, perf, valgrind) and a function per\nword (.debug_info).  --debug turns it on.\nexamples:\n  %c app.sl --crash-handler\n~~~ --coverage\n--coverage\nThe program records the source lines it reaches in l2cov.out; OUTPUT.covmap\nlists the lines there are.  tools/l2cov.sl (l2 cov) reports them.  Needs\n--artifact exe.\nexamples:\n  %c app.sl --coverage -o app && ./app && build/l2cov app\n~~~ --type-info\n--type-info\nThe structs, enums, bits types and variants of the program's own files, and\nthose they hold, are in the program as data (l2_type_info): their fields,\noffsets, sizes and names.  typeinfo.sl reads them, and `type-info NAME` asks\nfor one type without the option.  stdlib/typetable.sl has the format.\nexamples:\n  %c app.sl --type-info -o app\n~~~ --profile\n--profile\nThe program samples where it runs every millisecond of CPU time into\nl2prof.out; tools/l2prof.sl (l2 prof) reports it, and its --hot writes a\n--hot-words file.  Needs --artifact exe.\nexamples:\n  %c app.sl --profile -o app && ./app && build/l2prof app\n~~~ --heap-profile\n--heap-profile\nThe program records what it allocates into l2heap.out: how much and how\noften, by the calls that led there, and what is still in use.  The file can\nbe read while the program runs, and is whole however it ends.  build/l2prof\n--heap (l2 prof --heap) reports it by source line.  Needs --artifact exe.\nexamples:\n  %c app.sl --heap-profile -o app && ./app && build/l2prof --heap app\n~~~ --profile-use\n--profile-use FILE\nSteers -O3 by the profile FILE, the l2prof.out a program built with\n-O3 --profile wrote: larger words are inlined where the program was found\nin them, the loops it was found in are unrolled.  The profile goes by the\nsource lines' text, so it stays good for the lines not changed since.\n--profile-layout too: the code it never ran goes last.  Needs -O3.\nexamples:\n  %c app.sl -O3 --profile -o app && ./app\n  %c app.sl -O3 --profile-use l2prof.out -o app\n~~~ --profile-layout\n--profile-layout\nWith --profile-use: in the words the program was found in, the code it never\nran is written after the rest.  Measure it: some programs gain, others lose.\nexamples:\n  %c app.sl -O3 --profile-use l2prof.out --profile-layout -o app\n~~~ --hot-words\n--hot-words FILE\nThe words FILE lists (one a line; # starts a comment; l2prof --hot writes\nit) are inlined at their calls when up to 32 ops, as words called with a\nconstant at -O2.  Refused with --fast-build, -O0 and --no-auto-inline,\nwhere nothing is inlined.\nexamples:\n  build/l2prof app --hot hot.txt\n  %c app.sl --hot-words hot.txt\n~~~ --check-dstack\n--check-dstack\nEach word whose effect takes cells checks, where it starts, that\nthe data stack holds them; such a word is not inlined.  --debug turns it on.\nexamples:\n  %c app.sl --check-dstack\n~~~ --check-overflow\n--check-overflow\nThe stdlib's signed arithmetic (+ - * neg abs inc dec shl sal +!) stops the\nprogram when the result does not fit in 64 bits: exit status 134, with the\nword, the line and the values.  A shl may reach the sign bit, but not lose\nbits.  Words marked `wrapping` are not checked, nor is compile-time code.\nexamples:\n  %c app.sl --check-overflow\n  %c app.sl -O3 --check-overflow --run\n~~~ --align\n--align\nStarts words and loop heads at 16-byte boundaries (larger code, sometimes\nfaster).\nexamples:\n  %c app.sl -O2 --align\n~~~ --strip\n--strip\nDrops the symbol table from the executable or the shared library.  Refused with --debug,\nand with --artifact obj, static and module, which are not linked.\nexamples:\n  %c app.sl --strip\n~~~ --small\n--small\nThe smallest executable: --strip, and the ELF headers share the code's\nsegment.  Refused with --debug.\nexamples:\n  %c hello.sl --small -o hello\n~~~ --fast-build\n--fast-build\nCompiles as fast as possible: no optimizations and no checks.  Refused\nwith -O1, -O2 and -O3, --hot-words and --check.\nexamples:\n  %c app.sl --fast-build --run\n~~~ -v --verbose\n-v [LEVEL], --verbose LEVEL, -vv ... -vvvv\nHow much the compiler says on stderr: 1, a summary and the timings (-v\nalone); 2, each definition and pass, and what dead-code elimination dropped;\n3, the ops emitted; 4, the passes' diffs.  -vv to -vvvv are 2 to 4; -v N takes\nN only when it is a number; a level outside 0 to 4 is refused.\nexamples:\n  %c app.sl -v\n  %c app.sl -v 3\n  %c app.sl -vvvv --no-artifact\n~~~ --no-extern-type-check\n--no-extern-type-check\nNo check of the arguments C functions are called with (a warning when the\nstack holds fewer values than an extern takes).  Refused with --check.\nexamples:\n  %c app.sl --no-extern-type-check\n~~~ --no-stack-check\n--no-stack-check\nNo stack-effect checker: no warnings of words' and call sites' stack\neffects against their effects.  Refused with --check.\nexamples:\n  %c app.sl --no-stack-check\n~~~ --no-effects\n--no-effects\nNo warning of the words without an effect above them (effect-missing).\nEffects that are there are checked.  The line `no-effects` in a file does\nit for that file.\nexamples:\n  %c app.sl --no-effects\n~~~ --check-rstack\n--check-rstack\nEvery word checks that it returns with the return stack as it found it;\nthe program exits 134 naming the word otherwise.  Words that change it say\nso with an R: effect.  Also L2_CHECK_RSTACK=1.  --check does the\ncompile-time half of it.\nexamples:\n  %c app.sl --check-rstack --run\n~~~ --no-cache\n--no-cache\nNo build cache (the source graph and assembly cache in the temp\ndirectory): everything is compiled again and nothing is stored.\nexamples:\n  %c app.sl --no-cache\n~~~ --force\n--force\nBuilds again even when the cache has the output: compile, assemble and\nlink; implies --no-cache.\nexamples:\n  %c app.sl --force\n~~~ --check-references\n--check-references\nReports every unknown word in all definitions and macro bodies, including\nthe ones main never reaches (by default only the reached ones are\ncompiled).  --check implies it.\nexamples:\n  %c lib.sl --check-references --no-artifact\n~~~ --ct-run-main\n--ct-run-main\nBuilds the program after parsing and runs it at compile time (CT is 1 in\nit); the compiler exits with its status.  The arguments come from\n--ct-argv.  Needs --artifact exe; refused with --libc.\nexamples:\n  %c tool.sl --ct-run-main --ct-argv input.txt\n~~~ --ct-argv\n--ct-argv ARG\nAn argument of the program --ct-run-main, --script or --leak-check runs\n(repeatable, in order).  The arguments of a program --run runs go after --\ninstead.\nexamples:\n  %c tool.sl --script --ct-argv a.txt --ct-argv b.txt\n~~~ --check-memory --check-memory=full\n--check-memory, --check-memory=full\nThe blocks of halloc, salloc, blk_alloc and arena_alloc get guard bytes\non both sides; a freed block is filled with 0xfd and kept from reuse for\na while.  An overrun, an underrun, a write after a free, a double free\nand a free of what is no block are reported on standard error, with the\nwords that allocated and freed the block, at the free and at exit; the\nprogram then exits 1 (or its own status, when it is not 0).  In a program\nthat calls C functions, malloc's blocks too.  =full also\nchecks every @, !, u8@, u8! and +! that touches a guard or a freed block,\nas it happens, what memcpy, memeq, strlen and the like use, and the\nmemory each system call reads or fills (the program is built as -O0).  Turns on --crash-handler.\nOnly a program is checked: for another artifact it does nothing.  Normal\nbuilds are unchanged.\nexamples:\n  %c app.sl --check-memory && ./app\n  %c app.sl --check-memory=full --run\n~~~ --leak-check\n--leak-check\nRuns main as native code traced with ptrace and fails on the memory\nmappings and file descriptors it leaves open, or releases without owning\nthem (as --ct-run-main; no executable is written).  Refused with --run,\n--dbg, --libc and --repl.\nexamples:\n  %c app.sl --leak-check\n  %c app.sl --leak-check --ct-argv input.txt\n~~~ --source-embed\n--source-embed\nEmbeds the expanded source in the artifact, for eval in the program to\nread (l2_source_embed).\nexamples:\n  %c app.sl --source-embed --word-table\n~~~ --no-artifact\n--no-artifact\nCompiles the source and writes no artifact.  Refused with --run and --dbg.\nexamples:\n  %c app.sl --no-artifact -W all\n~~~ --docs\n--docs [FILE]\nLists the documented words (with an effect above them) of the\nstdlib, or of FILE and the files it imports, with their effect and\nplace, then their count, and exits; a file's private words (__NAME) only\nfor a --docs-query starting with __.  --docs-query filters them.\nbuild/l2docs is the interactive browser.\nexamples:\n  %c --docs\n  %c app.sl --docs\n  %c --docs --docs-query split\n~~~ --docs-query\n--docs-query QUERY\nOnly the documented words whose name or comment holds QUERY; --docs-query\nalone is --docs (the last query given counts).\nexamples:\n  %c --docs-query str_\n  %c app.sl --docs-query parse\n~~~ --script\n--script\n--no-artifact --ct-run-main: the source runs as a script; the compiler\nexits with its status.  Its arguments come from --ct-argv.\nexamples:\n  %c tool.sl --script --ct-argv input.txt\n~~~ --dump-cfg\n--dump-cfg [PATH]\nWrites each word's control flow graph as Graphviz DOT (default:\nTEMP-DIR/STEM.cfg.dot).  The next argument is PATH only when it does not\nstart with -.\nexamples:\n  %c app.sl --dump-cfg cfg.dot --no-artifact && dot -Tsvg cfg.dot > cfg.svg\n~~~ --macro-expansion-limit\n--macro-expansion-limit N\nThe deepest macro expansions may nest (default 256).\nexamples:\n  %c app.sl --macro-expansion-limit 1024\n~~~ --macro-preview\n--macro-preview\nPrints each macro expansion and rewrite as it is applied, to stderr, during\nparsing.\nexamples:\n  %c app.sl --macro-preview --no-artifact\n~~~ --preview\n--preview\nPrints the source as it is after macro expansion and compile-time\nexecution, and the compile-time code that ran.\nexamples:\n  %c app.sl --preview --no-artifact\n~~~ --macro-profile\n--macro-profile [PATH]\nPrints how often each macro expanded and how long it took, to stderr, or\nto PATH (- or stdout: stdout).  The next argument is PATH only when it does\nnot start with -.  A view of --time-report's call tree: the macros' rows\nthere, added up by macro (constants count as macros).\nexamples:\n  %c app.sl --macro-profile --no-artifact\n  %c app.sl --macro-profile macros.txt\n~~~ -D\n-D NAME\nDefines NAME for `ifdef NAME ... endif` and `ifndef` (repeatable; also\n-DNAME).\nexamples:\n  %c app.sl -D DEBUG\n  %c app.sl -DLINUX -DFAST\n~~~ --check-threads --check-threads=order\n--check-threads, --check-threads=order\nFor a program with threads (threads.sl): each access of memory that threads\nshare is noted, with what orders the threads (mutexes, channels, atomics,\njoins, ...).  Two accesses of the same bytes by two threads, one of them a\nwrite, with nothing that makes one wait for the other, are reported on\nstandard error, as are locks taken in different orders by two threads, a\nmutex locked twice by its thread, and one unlocked by another; the\nprogram then exits 1 (or its own status, when it is not 0).  It needs no\nbad luck in the run: the accesses need not meet.  The program runs 2 to\n20 times slower.  :asm code with orders of its own says so with the\nthread_note_ words.  Only a program is checked, and one that imports\nthreads.sl: for others it does nothing.  Normal builds are unchanged.\n\nWith =order nothing is checked: the program gets places before each load and\nstore where the debugger can change from one thread to another, so that\n`record order SEED:N` of l2 db finds what two threads do wrong between them\n(n @ 1 + n!), in a run one can go back in.  Without the debugger the program\ndoes what it always does.\nexamples:\n  %c app.sl --check-threads --run\n  %c app.sl --check-threads=order --debug -o app && l2 db app\n  %c app.sl --check-threads -O3 && ./app\n~~~ --check\n--check\nChecks the source without running it and writes nothing: parsing, every\ndefinition's words (as --check-references), stack effects, the return\nstack (as --check-rstack's checks) and C functions' arguments.  Errors exit\n1; warnings exit 0 unless --Werror.  A file without main is checked as a\nlibrary, and a line says so.  Refused with -o, --emit-*, --run,\n--dbg, --ct-run-main, --script, --leak-check, --watch, --repl,\n--no-stack-check, --no-extern-type-check and --fast-build.\nexamples:\n  %c app.sl --check\n  %c app.sl --check --Werror\n  %c lib.sl --check\n~~~ --check-integrity\n--check-integrity\nChecks the compiler's own table of diagnostic codes (each registered once and\nknown to --explain), prints ok or what is wrong, and exits.\nexamples:\n  %c --check-integrity\n~~~ -W\n-W NAME\nTurns on a warning: redefine, or a lint: self-recursion, unreachable,\nidiom, exit-code, main-effect, unused, unused-import, syscall-names,\nstack-juggling, else-if, must-use, or one of your own, NAME being\nplugins/lint/NAME.sl here, in an -I directory or in the stdlib; all turns\non every one of l2s's (as --lint).  memory finds memory that is never freed,\nfreed twice or used after that (memory=all more of it); maybe finds a result\nthat may be 0 or an error (`T|0`, `T|Errno` in its word's effect) and is used\nwithout a test.  -W no-NAME turns one off: must-use (a\ndropped result of a word marked so, or that may be an error), kinds (a value of another kind than the\nword called takes) and implicit-compile-only are on by default.  Repeatable;\nalso -WNAME.\nexamples:\n  %c app.sl -W no-must-use\n  %c app.sl -W unused -W unreachable\n  %c app.sl -W all --Werror --no-artifact\n~~~ --Werror\n--Werror\nWarnings are errors: a compile with a warning fails (exit 1).\nexamples:\n  %c app.sl --check --Werror\n~~~ --version\n--version\nPrints the compiler's version and exits.  Wins over every option but\n--help.\nexamples:\n  %c --version\n~~~ --watch\n--watch\nBuilds, then builds again each time the source or an .sl file next to it\n(or under an -I directory) changes; Ctrl-C stops.  Refused with --check and\n--repl.\nexamples:\n  %c app.sl --watch --run\n~~~ --ct-profile\n--ct-profile [PATH]\nTimes each word compile-time code runs (its calls included, a recursive\ncall's time once) and prints the 50 slowest to stderr, or to PATH (stdout:\nstdout): a view of --time-report's compile-time calls.  The next argument is\nPATH only when it does not start with - and is no .sl file.\nexamples:\n  %c app.sl --ct-profile --no-artifact\n~~~ --time-report\n--time-report [PATH]\nWhere the compile's time went, written to stderr after it (or to PATH; -:\nstdout): the phases as a tree, each with its time, its share of the whole\nand its own time (startup; the parse, each file with the imports it\npulled in, and in each its lexing, compile-time code and macros; the\nchecks; each optimizer pass; the emission, the SSA form at -O3; the\nbackend's encoding, layout and writing, or nasm and ld); the 20\ndefinitions that took the most time to parse and emit; the compile-time\nwords by the time in their own code, with their calls, their total time\nand their callers (the source line for the ones the parser ran).\nMacros and immediate words are charged to the line that used them.  The\nnext argument is PATH only when it does not start with - and is no .sl\nfile; also --time-report=PATH.  Without it the compile reads no clock\nfor it.\nexamples:\n  %c app.sl --time-report --no-artifact\n  %c app.sl --time-report report.json --time-report-format json\n~~~ --time-report-format\n--time-report-format {text,json}\nThe time report as text (the default) or one JSON object: total_ms, phases\n(name, ms, self_ms, share, count, children), definitions (name, place,\nms, parse_ms, emit_ms), compile_time (name, macro, calls, self_ms,\ntotal_ms, callers) and stacks.  Turns the report on.\nexamples:\n  %c app.sl --time-report-format json --no-artifact\n~~~ -p --plugin\n-p NAME[=ARG], --plugin NAME[=ARG]\nLoads a plugin, a file whose compile-time code watches or changes the\ncompile, before the program is read (repeatable, in order).  NAME with a /\nor ending in .sl is a path; else it is plugins/NAME.sl, looked for where\nimports are.  Its words are NAME.w, and its plugin-init runs, given ARG by\nct-plugin-arg.  The stdlib has test (runs the program's tests instead of\nits main) and registry (a table of commands).\nexamples:\n  %c -p test program.sl --run -- --format tap\n  %c -p ./tools/house_rules.sl=strict program.sl\n~~~ --emit-model\n--emit-model FILE\nWrites what the program is made of to FILE as one JSON object, {\"defs\":\n[...], \"types\": [...], \"imports\": [...]}, once its checks are done.  A\ndefinition has its name, kind, file, line, whether the file is one of the\nprogram's own, the cells it takes and leaves (in, out), its effect,\nand made_by when compile-time code, a struct or a macro made it: what, at\nwhich file, line and column.  With --check nothing else is written.\nexamples:\n  %c program.sl --check --emit-model model.json\n~~~ --time-report-stacks\n--time-report-stacks PATH\nWrites compile-time code's calls as collapsed stacks to PATH, one line\neach: the source line, the words called from it, and the microseconds\nspent in the last word's own code (FILE:LINE;WORD;WORD 123), the format\nl2 prof --collapsed writes and flame graph tools (flamegraph.pl,\nspeedscope) read.  Turns the report on.\nexamples:\n  %c gen.sl --time-report-stacks ct.folded --no-artifact\n~~~ --ct-break\n--ct-break NAME\nEach time compile-time code runs NAME, prints the stack and the calls\n(repeatable).\nexamples:\n  %c app.sl --ct-break my-macro-helper --no-artifact\n~~~ --ct-control\n--ct-control IN,OUT\nCompile-time code run by a debugger: the commands are read from the open\ndescriptor IN and the stops written to OUT, a line of JSON each\n(selfhost/l2s_ctdebug.sl lists them).  l2 db --ct is that debugger, with a\nprompt.\nexamples:\n  l2 db --ct app.sl\n~~~ --ct-time-limit\n--ct-time-limit SECONDS\nThe CPU time compile-time code may take (default 60; 0: no limit): the\nprograms it starts and the parse of text it compiles do not count.  At\nthe limit, the error names the word running and the words that called it.\nexamples:\n  %c gen.sl --ct-time-limit 0\n~~~ --ct-memory-limit\n--ct-memory-limit MB\nThe memory parsing and compile-time code may use (default 8192; 0: no\nlimit).\nexamples:\n  %c gen.sl --ct-memory-limit 16384\n~~~ --max-expansions\n--max-expansions N\nThe macro expansions a compile may do in all (default 1000000).\nexamples:\n  %c dsl.sl --max-expansions 5000000\n~~~ --ct-max-depth\n--ct-max-depth N\nHow deep compile-time calls may nest (default 1000).\nexamples:\n  %c ctheavy.sl --ct-max-depth 10000\n~~~ --explain\n--explain CODE\nPrints what a diagnostic code (as in error[CODE]) means and how to fix it,\nand exits; an unknown code names the closest one.\nexamples:\n  %c --explain reference-unknown\n~~~ --diagnostics-format\n--diagnostics-format {text,json,sarif}\nHow errors and warnings are reported on stderr: text (the default); json,\none object per line, with fix-its; sarif, one SARIF 2.1.0 log at exit.\nexamples:\n  %c app.sl --check --diagnostics-format json\n~~~ --error-limit\n--error-limit N\nStops after N errors (default 20).\nexamples:\n  %c app.sl --check --error-limit 100\n~~~ --lint\n--lint\nTurns on every warning and lint of l2s's own (as -W all): self-recursion,\nunreachable, idiom, exit-code, main-effect, unused, unused-import,\nsyscall-names, stack-juggling, else-if, must-use.\nexamples:\n  %c app.sl --lint --no-artifact\n~~~ --library-dce\n--library-dce\nA library holds only the words its preserve words reach (all its words by\ndefault).  Needs --artifact shared, static, obj or module.\nexamples:\n  %c lib.sl --artifact shared --library-dce\n~~~ --extern-runtime\n--extern-runtime\nA library's runtime labels (the stacks, print_buf, ...) are the program's\nthat links it (extern), not its own, so a program and its L2 libraries\nshare one runtime.  Needs --artifact shared, static, obj or module.\nexamples:\n  %c plugin.sl --artifact obj --extern-runtime\n"
end
# END OPTION HELP

# How much of the option (a C string) --help OPTION looks it up by:
# --NAME=VALUE's --NAME, -Wl's, -O0 to -O3 as they are, -v's levels -v,
# another short option's first two characters.
[* | opt:ptr] -> [* | n:int]
word help-name-len
    dup strlen
    let o n in
        o 1 + u8@ '-' == if
            0 while dup n < and-if o over + u8@ '=' != end do 1 + end ret
        end
        n 3 >= if o 3 "-Wl" s= if 3 ret end end
        n 3 == o 1 + u8@ 'O' == and if
            o 2 + u8@ is? ['0'..'3'] if 3 ret end
        end
        n 2 min
    end
end

# --help OPTION: the option's text (oh-texts), %c as l2s, and exit 0; an
# option it has none of is an error (exit 2).
[* | opt:ptr] -> [*]
word option-help
    dup help-name-len
    oh-texts-all 0
    let na nn ta tn i in
        while i tn < do
            # (a line "~~~ NAMES": its names, space-separated)
            ta i + 4 + 0
            let la ll in
                while la ll + u8@ '\n' != do 1 ll+! end
                0 0
                let k found in
                    while k ll < found not and do
                        k
                        while dup ll < and-if la over + u8@ 32 != end do 1 + end
                        let e in
                            e k - nn == if la k + nn na nn s= if 1 found! end end
                            e 1 + k!
                        end
                    end
                    # (the text: up to the next "~~~ " line)
                    la ll + 1 +
                    0
                    let tx tl in
                        while tx tl + ta tn + < and-if
                            tl 0 > if tx tl + 1 - u8@ '\n' == if tx tl + 4 "~~~ " s= not else 1 end else 1 end
                        end do
                            1 tl+!
                        end
                        found if
                            ct-tb-n @ 0
                            let s j in
                                while j tl < do
                                    tx j + u8@ '%' == j 1 + tl < and if
                                        tx j + 1 + u8@ 'c' == if "l2s" tb-append 2 j+! continue end
                                    end
                                    tx j + u8@ tb-byte
                                    1 j+!
                                end
                                1 ct-tb s + ct-tb-n @ s - write-all
                            end
                            0 exit
                        end
                        tx tl + ta - i!
                    end
                end
            end
        end
        ct-tb-n @
        let s in
            "[error] --help: no option " tb-append na nn tb-append " (--help lists them)\n" tb-append
            2 ct-tb s + ct-tb-n @ s - write-all
        end
        2 exit
    end
end

# The options, on stdout, and exit 0.
[*] -> [*]
word usage
    obuf errbuf ! on 0 !
    "usage: l2s [options] [SOURCE.sl] [-- program arguments]" say
    nl
    "selfhost/l2s.sl: L2's compiler written in L2. It compiles SOURCE.sl (stdin" say
    "without one) to NASM assembly and builds the program with its own" say
    "assembler and linker (others: --backend, --linker)." say
    nl
    "An option with a / after its dashes (--/help, -/o FILE) is commented out:" say
    "ignored, with the value it takes (before --)." say
    nl
ifdef L2S_FULL_EVAL
    "Built with L2S_FULL_EVAL: compile-time code calls l2s's own words as" say
    "l2s.NAME and compiles text into the program with l2s-eval." say
    nl
endif
    "options:" say
    "  -h, --help          show this help and exit" say
    "  -o OUTPUT           output path: a.out, or libSTEM.so, libSTEM.a or STEM.o" say
    "                      for --artifact shared, static and obj, or STEM.asm with" say
    "                      --emit-asm; - writes the assembly to stdout" say
    "  -I, --include DIR   add an import search path (repeatable)" say
    "  -D NAME             define NAME for ifdef/ifndef (repeatable)" say
    "  -l LIB              link a library: -l m, -l libfoo.so, or a path" say
    "                      ('NAME|NAME2': the first one installed)" say
    "  -L DIR, -Wl,OPT     for the linker, as ld's; FILE.o, FILE.a and FILE.so" say
    "                      are linked" say
    "  --artifact KIND     exe (default), shared, static, obj or module" say
    "  --c-abi, --sysv-wrappers" say
    "                      SysV C wrappers for the words and a C header beside the" say
    "                      output (with --artifact shared, static, obj or module)" say
    "  --emit-header[=FILE] with --c-abi: the program's own words as C functions of" say
    "                      their names, with the types of their effects' kinds" say
    "  --emit-header-prefix P  put P before their C names" say
    "  --emit-asm          write the assembly and stop" say
    "  --run               run the program once built, with the arguments after --" say
    "                      (l2s exits with its status)" say
    "  --build [DIR|FILE]  compile and run a build script (DIR/build.sl, FILE, else" say
    "                      ./build.sl) in its directory, with the arguments after --" say
    "  --no-artifact       compile only: write nothing" say
    "  --ct-run-main       build and run the program, l2s's exit status its own" say
    "  --ct-argv ARG       an argument for the program --ct-run-main runs" say
    "                      (repeatable)" say
    "  --script            --no-artifact --ct-run-main" say
    "  --leak-check        run the program under ptrace and report the memory it" say
    "                      leaves mapped and the descriptors it leaves open" say
    "  --check-memory      guard and quarantine the allocators' blocks: report" say
    "                      overruns, double frees and writes after a free" say
    "  --check-memory=full the same, also at every @, ! and system call (-O0)" say
    "  --check-rstack      check each word's return stack (at run and compile time)" say
    "  --check-dstack      check each word's data stack inputs at run time" say
    "  --check-threads     report data races and locks taken in different orders" say
    "  --check-threads=order for l2 db's record order: threads change at any load" say
    "                      and store" say
    "  --check-overflow    stop at a signed + - * neg abs inc dec shl or +! whose" say
    "                      result does not fit (not in words marked wrapping)" say
    "  --stack-guard       a guard page below each stack (every program has it)" say
    "  --crash-handler     report a crash with its cause, its word, its line and its" say
    "                      callers; the program has a frame table and DWARF call" say
    "                      frame information (.debug_frame: gdb, perf, valgrind)" say
    "                      and a function per word (.debug_info)" say
    "  --word-table       emit l2_word_table (for libl2's eval)" say
    "  --live              a program that takes new definitions of its words while" say
    "                      it runs (l2 live, the REPL's :attach, lev's :patch)" say
    "  --source-embed      embed the source in the program" say
    "  --check             validate the source: parse and compile, write nothing" say
    "  -W NAME             enable a warning: redefine, a lint (self-recursion," say
    "                      unreachable, idiom, exit-code," say
    "                      main-effect, unused, unused-import, syscall-names," say
    "                      stack-juggling, else-if, elif-condition," say
    "                      must-use, effect-missing, or a file" say
    "                      plugins/lint/NAME.sl), or all;" say
    "                      bare-types: List, Map and ptr in effects" say
    "                      that do not say of what;" say
    "                      memory: what is not freed, or used after" say
    "                      (memory=all: more of it); maybe: a result that" say
    "                      may be 0 or an error, used without a test" say
    "                      (memory and maybe are not in all);" say
    "                      -W no-NAME turns one off (must-use, null-read," say
    "                      kinds, implicit-compile-only, skipped-else and" say
    "                      local-hides-word are on by default)" say
    "  --lint              every warning and lint (as -W all)" say
    "  --Werror            treat all warnings as errors" say
    "  --docs [FILE]       list the documented words (a `#name [...] -> [...]`" say
    "                      comment above them) of the stdlib, or of FILE and what it" say
    "                      imports, and exit (build/l2docs browses them)" say
    "  --docs-query Q      only those whose name or comment holds Q" say
    "  --check-integrity   check l2s's own tables (its diagnostic codes) and exit" say
    "  --clean [SOURCE]    remove the files l2s wrote in the temp directory" say
    "                      (--temp-dir, build), SOURCE's only when given, and exit" say
    "  --debug             compile with debug information (DWARF: the source line" say
    "                      of each word's code, a function per word named as the" say
    "                      word, and the call frame information gdb and perf" say
    "                      unwind with), with no optimizations (as -O0), and turn on" say
    "                      --stack-guard, --crash-handler and --check-dstack" say
    "  --dbg               launch gdb on the built program after the build" say
    "  --coverage          the program records the source lines it reaches in" say
    "                      l2cov.out; OUTPUT.covmap lists them (tools/l2cov.sl," say
    "                      l2 cov report it)" say
    "  --profile           the program samples where it runs each millisecond of" say
    "                      its CPU time to l2prof.out (tools/l2prof.sl reports it)" say
    "  --heap-profile      the program records what it allocates, and what of it" say
    "                      is in use, to l2heap.out (l2prof --heap reports it)" say
    "  --repl              an interactive prompt (the source file, when one is" say
    "                      given, loaded first): definitions and the values left" say
    "                      on the stack stay between inputs (:help in it)" say
    "  --watch             build, then build again each time a .sl file under the" say
    "                      source's directory or an -I directory changes" say
    "  --backend NAME      native (the default) or nasm; L2_BACKEND" say
    "                      when not given.  native: l2s's own assembler" say
    "                      writes a static executable itself, any" say
    "                      other build an object the linker takes; what it" say
    "                      cannot assemble goes to nasm (with a line saying why" say
    "                      when native was asked for)" say
    "  --linker NAME       own (the default), ld or cc; L2_LINKER when not given." say
    "                      own: l2s's own linker writes executables, shared" say
    "                      libraries and archives; ld or cc link what it cannot" say
    "                      (with a line saying why at -v), unless own was asked for" say
    "  --hot-words FILE    the words FILE lists (one per line; l2prof --hot" say
    "                      writes it) are inlined at their calls when up to 32" say
    "                      ops, as words called with a constant at -O2" say
    "  --profile-use FILE  -O3: inlining and unrolling steered by the l2prof.out" say
    "                      of a program built with -O3 --profile" say
    "  --profile-layout    with --profile-use: the code never run last" say
    "  --pie               a position-independent executable (loaded at a random" say
    "                      address by the dynamic loader)" say
    "  --libc              the C library starts the program (its main calls the" say
    "                      L2 main) and is linked in: C functions, stdio buffers" say
    "                      and atexit work as in a C program" say
    "  --annotate-asm      put the source line of the code that follows in the" say
    "                      assembly, as a comment (`; file.sl:12 dup *`)" say
    "  --check-references  report every unknown word in all definitions" say
    "  --no-effects        no warning of words without an effect above them" say
    "  --no-stack-check    no stack effect check (its warnings of words' and" say
    "                      call sites' stack effects)" say
    "  --no-extern-type-check" say
    "                      no check of the arguments C functions are given" say
    "  --error-limit N     stop after N errors (default: 20)" say
    "  --ct-max-depth N    nested compile-time calls (default: 1000)" say
    "  --macro-expansion-limit N" say
    "                      nested macro expansion depth (default: 256)" say
    "  --stack-size BYTES, --rstack-size BYTES" say
    "                      the data and return stacks' sizes (default: 65536)" say
    "  --strip, --small    drop the symbol table from the executable; --small: and" say
    "                      put its headers in the code's segment" say
    "  --no-events         no compiler events: no handlers, no error recovery" say
    "  --events-stream PATH" say
    "                      write the compiler's events as JSON lines to PATH" say
    "  --events-filter PATTERNS" say
    "                      comma-separated event name patterns limiting what" say
    "                      --events-stream writes" say
    "  --no-events-json    no event stream (handlers and recovery stay on)" say
    "  --macro-preview     each macro expansion printed to stderr as it is read" say
    "  --preview           the compile-time code run and the source it left, as" say
    "                      ops, printed to stdout after the compile" say
    "  --ct-profile [PATH] time each word compile-time code runs (calls included)" say
    "                      and print the 50 slowest to stderr, stdout or a file" say
    "  --metaprogram FILE  run the program FILE, compiled into the cache, with the" say
    "                      other arguments: it decides what is compiled (default:" say
    "                      what l2s does with them)" say
    "  -p NAME[=ARG], --plugin NAME[=ARG]" say
    "                      load a plugin before the program: plugins/NAME.sl in" say
    "                      the include directories, or a path (test: run the" say
    "                      program's tests)" say
    "  --type-info         the types of the program's own files are in it as data," say
    "                      for typeinfo.sl (its type-info names single ones)" say
    "  --emit-model FILE   write the program's definitions (those compile-time" say
    "                      code made too), types and imports to FILE as JSON" say
    "  --time-report [PATH]" say
    "                      where the compile's time went: the phases (each file" say
    "                      and its imports, checks, passes, emission, backend)," say
    "                      the slowest definitions and compile-time words, to" say
    "                      stderr or PATH (- : stdout)" say
    "  --time-report-format text|json" say
    "                      the report as text (the default) or JSON" say
    "  --time-report-stacks PATH" say
    "                      compile-time code's collapsed stacks (LINE;WORD;..." say
    "                      MICROSECONDS) to PATH, for flame graph tools" say
    "  --ct-break NAME     each time compile-time code runs NAME, print the stack" say
    "                      and the calls (repeatable)" say
    "  --ct-control IN,OUT step through compile-time code: commands from the" say
    "                      descriptor IN, stops to OUT (l2 db --ct uses it)" say
    "  --macro-profile [PATH]" say
    "                      each macro's expansions, tokens and time after the" say
    "                      compile, to stderr (the default), stdout (- or" say
    "                      stdout) or a file" say
    "  --version           print the version and exit" say
    "  --diagnostics-format text|json|sarif" say
    "                      how errors and warnings are reported on stderr: text," say
    "                      json (one object per line, with fix-its) or sarif (one" say
    "                      SARIF 2.1.0 log at exit)" say
    "  --explain CODE      print what a diagnostic code means (as in error[CODE])" say
    "                      and exit" say
    "  --emit-tokens       print the tokens of the source file (LINE:COLUMN TOKEN)" say
    "                      and exit" say
    "  --emit-effects, --emit-types, --emit-kinds, --emit-structs" say
    "                      print the words' stack effects, the types of what they" say
    "                      take and leave, the kinds or the structs of the program," say
    "                      a line each, and exit" say
    "  --no-dce            emit every word, even ones main never reaches" say
    "  --library-dce       a library: emit only the words its preserve words reach" say
    "  --extern-runtime    a library's runtime labels (stacks, print_buf, ...) are" say
    "                      the program's that links it (extern), not its own" say
    "  --fast-build        no optimizations and no checks" say
    "  --emit-ir           print the ops of the program's definitions and exit" say
    "  -O0, -O1, -O2, -O3, --no-auto-inline, --no-peephole, --no-folding," say
    "  --no-loop-unroll, --no-string-dedup, --no-asm-opt, --no-gs" say
    "                      the optimizer's level and passes (-O3: its SSA form too;" say
    "                      the last -O given counts)" say
    "  --dump-ir           -O3: print each word's SSA form, with the registers given" say
    "                      to its values" say
    "  --o3-fallbacks      -O3: list the words compiled as at -O2, where each is" say
    "                      defined and why" say
    "  --ir-report         -O3: say for each word whether it went through the SSA" say
    "                      form, or why not" say
    "  --align             start words and loop heads at 16-byte boundaries" say
    "  --dump-cfg [PATH]   write each word's control flow graph as Graphviz DOT" say
    "                      (default: TEMP_DIR/SOURCE.cfg.dot)" say
    "  --temp-dir DIR      where a copy of the assembly and --dump-cfg's graph go" say
    "                      (default: build)" say
    "  --ct-time-limit SECONDS, --ct-memory-limit MB" say
    "                      CPU time and memory compile-time code may take" say
    "  --max-expansions N  macro expansions a compile may do (default: 1000000)" say
    "  -v, --verbose [N]   on stderr: 1 the steps' times and counts (-v" say
    "                      alone), 2 each definition and pass, 3 the ops emitted, 4" say
    "                      the passes' diffs; -vv to -vvvv are 2 to 4" say
    "  --no-cache          build without the build cache (L2_CACHE_DIR)" say
    "  --force             build again, even when the cache has the output" say
    nl
    1 errbuf on @ write-all
    0 exit
end
