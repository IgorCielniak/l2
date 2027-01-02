# The command-line flags of the compiler under test (support.sl's
# compiler-path), with its diagnostics and output compared with the text
# recorded in tools/l2tests/data/goldens/test_c_flags.json (the scratch directory and
# the root's path written as <dir> and <root>):
#
# * commented-out options (a / after the dashes) are ignored with their
#   values, and a program gets them as they are after `--`;
# * --check-references: the recorded errors and exit status;
# * --dump-cfg: the recorded Graphviz text (generated label numbers aside);
# * --macro-expansion-limit: the recorded error at the recorded place;
# * --ct-argv: main sees its argc under --script;
# * --check-rstack: a compile-time word that leaves the return stack
#   changed stops the compile with the recorded error; L2_CHECK_RSTACK's
#   value is trimmed, and 0, no and empty mean off;
# * a program without main is an error (emission-main-missing), and so
#   are two words of one label (emission-symbol-collision);
# * --artifact obj with -o naming the object the build writes;
# * --no-string-dedup, --no-extern-type-check, --word-table, --no-dce,
#   --source-embed: what they change in the assembly or the report;
# * --help: every option it lists is one the compiler takes, and has a
#   --help OPTION text;
# * --run runs the program and exits with its status, `--` passes it
#   arguments (--script too); --dbg, --run with --no-artifact are refused;
#   --check-integrity, --docs and --check work; --docs-serve and the
#   daemon's options are unknown;
# * -v alone is level 1, -vv to -vvvv the levels 2 to 4, a level above 4
#   is refused; --docs-query alone is --docs; --docs FILE lists the words
#   of FILE and what it imports; the options that print something and
#   exit win, in a fixed order, over the others; the last -O counts; an
#   inline word's ret returns from its caller at -O3 as at -O2;
#   --fast-build with an optimization level and --hot-words where nothing
#   is inlined are refused; --check checks every definition's words and the
#   return stack too, and refuses the options that build or run;
# * --clean removes the compiler's files from the temp directory (a
#   source's only, when one is given), nothing else, and the directory
#   when it ends up empty;
# * options that contradict each other, or mean nothing with the artifact
#   asked for, are refused (exit status 2, with a message), and the
#   combinations that stay allowed build.
#
# Each compile runs from the root with --temp-dir SCRATCH/build (before a
# `--`), as the Python test (tools/test_c_flags.py) ran it.
#
#   selfhost/l2s tools/l2tests/test_c_flags.sl -o build/l2tests/test_c_flags
#   build/l2tests/test_c_flags

import ./parity_support.sl

# The compiler under test, run in the root, with a time limit of 120
# seconds.
[*] -> [* | cmd:ptr]
word compile l2s 120000 cmd_timeout end

# Adds --temp-dir SCRATCH/build.
[* | cmd:ptr] -> [* | cmd:ptr]
word temp-dir "--temp-dir" cmd_arg "build" scratch-path cmd_arg end

# The last run's stdout as text (py-text).
[*] -> [*, addr:ptr | len:int]
word tout out py-text end

# The last run's stderr as text (py-text).
[*] -> [*, addr:ptr | len:int]
word terr err py-text end

# A file's contents as text (py-text; "" when it cannot be read).
[*, path:ptr | path_len:int] -> [*, addr:ptr | len:int]
word tfile file_read if 2drop "" ret end py-text end

# The text, with the scratch directory and the root written as <dir> and
# <root>, is the one recorded under KEY.
[*, key:ptr, key_len:int, text:ptr | text_len:int] -> [*]
word recorded
    let k kn t tn in
        "test_c_flags" k kn t tn scratch "<dir>" replace rel-root golden
    end
end

# The last n lines of the text (fewer when it has fewer).
[*, addr:ptr, len:int | n:int] -> [* | sl:List(str)]
word last-lines
    let a an n in
        a an py-splitlines
        let sl in
            strlist_new
            sl strlist_len n - 0 max sl strlist_len
            let from to in
                to from - for j in j from + sl swap strlist_get strlist_push end
            end
        end
    end
end

# How many lines of the text are the line.
[*, addr:ptr, len:int, line:ptr | line_len:int] -> [* | n:int]
word line-count
    let a an l ln in
        0
        a an py-splitlines
        let sl in
            sl strlist_len for j in j sl swap strlist_get l ln streq if 1 + end end
        end
    end
end

# The text's first line ("" when it has none).
[*, addr:ptr | len:int] -> [*, addr:ptr | len:int]
word first-line
    py-splitlines dup strlist_len if 0 strlist_get else drop "" end
end

# A check: the last run's exit status is 0 (a failure shows the status and
# stderr).
[*] -> [*]
word assert-ok
    rc 0 == if ret end
    "exit " rc int>s str_cat ":\n" str_cat terr str_cat "" assert-str=
end

# Whether the file starts as an ELF file does (\x7fELF).
[*, path:ptr | path_len:int] -> [* | bool]
word elf?
    file_read if 2drop 0 ret end
    let a n in
        n 4 >=
        a u8@ 127 == and a 1 + u8@ 69 == and a 2 + u8@ 76 == and a 3 + u8@ 70 == and
    end
end

# A program printing its arguments, a line each.
[*] -> [*, addr:ptr | len:int]
word args-program
    "import stdlib.sl\nword main 1 while dup argc < do dup arg puts 1 + end drop 0 end\n"
end

test "commented-out options"
    # A / after an option's dashes comments it out, with the value it
    # takes; after `--` the program gets the argument as it is.
    "args.sl" args-program write-scratch
    "prog" scratch-path "other" scratch-path
    let src srcn prog progn other othern in
        compile src srcn cmd_arg "--/help" cmd_arg "-/o" cmd_arg other othern cmd_arg
        "--/emit-asm" cmd_arg "--/temp-dir" cmd_arg "zz" scratch-path cmd_arg "--/bogus" cmd_arg
        "--/dump-cfg" cmd_arg "c.dot" scratch-path cmd_arg "-o" cmd_arg prog progn cmd_arg
        "--run" cmd_arg temp-dir "--" cmd_arg "--/x" cmd_arg "y" cmd_arg run
        assert-ok
        tout 2 last-lines "\n" join "--/x\ny" assert-str=
        prog progn exists? assert-true
        other othern exists? assert-false
        "zz" scratch-path exists? assert-false
        "c.dot" scratch-path exists? assert-false
        tout "usage:" assert-not-contains
        # (an option's value is never a comment: --ct-argv --/x gives "--/x")
        compile src srcn cmd_arg "--ct-run-main" cmd_arg "--no-artifact" cmd_arg
        "--ct-argv" cmd_arg "--/x" cmd_arg "--/ct-argv" cmd_arg "z" cmd_arg temp-dir run
        assert-ok
        tout first-line "--/x" assert-str=
        tout "z" line-count 0 assert=
        # (a value given with = goes with its option; an attached one too)
        compile src srcn cmd_arg "--/temp-dir=x" cmd_arg "-/o" other othern str_cat cmd_arg
        "-o" cmd_arg prog progn cmd_arg temp-dir run
        assert-ok
        other othern exists? assert-false
    end
end

test "--check-references"
    "refs.sl" "import stdlib.sl\nword unused_typo misspelled_word end\nword main 0 end\n" write-scratch
    compile -rot cmd_arg "--no-artifact" cmd_arg "--check-references" cmd_arg temp-dir run
    rc 1 assert=
    "check_references" terr recorded
    terr "reference-unknown" assert-contains
    "clean.sl" "import stdlib.sl\nword main 0 end\n" write-scratch
    compile -rot cmd_arg "--no-artifact" cmd_arg "--check-references" cmd_arg temp-dir run
    rc 0 assert=
end

test "--dump-cfg"
    "cfg.sl" "import stdlib.sl
word helper 3 0 for 1 + end end
word loopy begin dup 0 == if drop break end 1 - again end
word main 5 helper puti cr 0 if \"yes\" puts else \"no\" puts end 3 loopy 0 end
" write-scratch
    "c.dot" scratch-path
    let src srcn dot dotn in
        compile src srcn cmd_arg "--no-artifact" cmd_arg "--dump-cfg" cmd_arg dot dotn cmd_arg
        temp-dir run
        tout "[info] wrote " dot dotn str_cat assert-contains
        "dump_cfg" dot dotn tfile labels recorded
    end
end

test "--dump-cfg=FILE"
    "cfg.sl" "import stdlib.sl\nword main 0 if 1 else 2 end drop 0 end\n" write-scratch
    "c.dot" scratch-path
    let src srcn dot dotn in
        compile src srcn cmd_arg "--no-artifact" cmd_arg "--dump-cfg=" dot dotn str_cat cmd_arg
        temp-dir run
        assert-ok
        dot dotn file_read 0 assert= "digraph" assert-contains
    end
end

test "--macro-expansion-limit"
    "limit.sl" "import stdlib.sl
macro a () `b` emit ;
macro b () `c` emit ;
macro c () `1` emit ;
word main a puti cr 0 end
" write-scratch
    let src srcn in
        compile src srcn cmd_arg "--no-artifact" cmd_arg "--macro-expansion-limit" cmd_arg "2" cmd_arg
        temp-dir run
        rc 0 assert!=
        "macro_expansion_limit" terr recorded
        compile src srcn cmd_arg "--no-artifact" cmd_arg "--macro-expansion-limit" cmd_arg "3" cmd_arg
        temp-dir run
        rc 0 assert=
        compile src srcn cmd_arg "--macro-expansion-limit" cmd_arg "0" cmd_arg temp-dir run
        terr ">= 1" assert-contains
    end
end

test "--ct-argv"
    "argv.sl" "import stdlib.sl\nword main argc puti cr 0 end\n" write-scratch
    compile -rot cmd_arg "--script" cmd_arg "--ct-argv" cmd_arg "a" cmd_arg "--ct-argv=b" cmd_arg
    temp-dir run
    tout first-line "3" assert-str=
end

test "--check-rstack at compile time"
    compile "tests/ct/ct_rstack_check.sl" cmd_arg "--no-artifact" cmd_arg "--check-rstack" cmd_arg
    temp-dir run
    rc 0 assert!=
    "check_rstack" terr recorded
end

# L2_CHECK_RSTACK's value is trimmed; 0, no and empty mean off.
test-each "L2_CHECK_RSTACK" ( " 0" 0 ) ( "no " 0 ) ( "" 0 ) ( "   " 0 ) ( "1" 1 ) ( " yes " 1 )
    let v vn on in
        l2s 300000 cmd_timeout "L2_CHECK_RSTACK" v vn cmd_env
        "tests/general/hello.sl" root-path cmd_arg "--no-cache --emit-asm -o -" args run
        tout "__rstack_fail" contains? on assert=
    end
end

test "a program without main"
    "nomain.sl" "import stdlib.sl\nword helper 1 end\n" write-scratch
    let src srcn in
        compile src srcn cmd_arg "--no-artifact" cmd_arg temp-dir run
        rc 0 assert!=
        "missing_main" terr recorded
        compile src srcn cmd_arg "--no-artifact" cmd_arg "--artifact" cmd_arg "shared" cmd_arg
        temp-dir run
        rc 0 assert=
    end
end

# Two words whose labels are the same (`a-` and `a_2d`: both w_a_2d) are an
# error naming both (their code would be one block, the other's calls going
# to it); an :asm word's label is checked too.
test "two words of one label"
    "clash.sl" "import stdlib.sl\nword a- 1 end noinline\nword a_2d 2 end noinline\nword main a- puti a_2d puti cr 0 end\n" write-scratch
    let src srcn in
        compile src srcn cmd_arg "--no-artifact" cmd_arg "--no-cache" cmd_arg temp-dir run
        rc 0 assert!=
        terr "error[emission-symbol-collision]: words 'a-' and 'a_2d' have the same label w_a_2d; rename one" assert-contains
    end
    "clash2.sl" "import stdlib.sl\n:asm b? { sub r12, 8\n mov qword [r12], 3 } ;\nword b_3f 4 end noinline\nword main b? puti b_3f puti cr 0 end\n" write-scratch
    let src srcn in
        compile src srcn cmd_arg "--no-artifact" cmd_arg "--no-cache" cmd_arg temp-dir run
        rc 0 assert!=
        terr "words 'b?' and 'b_3f' have the same label w_b_3f" assert-contains
    end
end

# (-o naming the object the build writes, TEMP_DIR/STEM.o: it is the output
# already, nothing is copied onto itself)
test-each "an object into its temp dir" ( "build/obj.o" ) ( "other.o" )
    scratch-path
    "obj.sl" "import stdlib.sl\nword f 1 end\n" write-scratch
    let o on src srcn in
        compile src srcn cmd_arg "--artifact" cmd_arg "obj" cmd_arg "-o" cmd_arg o on cmd_arg
        temp-dir run
        assert-ok
        o on elf? assert-true
    end
end

test "codegen switches"
    "gen.sl" "import stdlib.sl
extern long labs(long x)
word unused 7 end
word main \"hi\" puts \"hi\" puts 0 end
" write-scratch
    "out.asm" scratch-path
    let src srcn asm asmn in
        # the assembly of the program compiled with the flag ("" for none)
        "" "--no-string-dedup" "--no-dce" "--word-table" "--source-embed"
        5 for
            let f fn in
                compile src srcn cmd_arg "--emit-asm" cmd_arg "-o" cmd_arg asm asmn cmd_arg
                fn if f fn cmd_arg end
                temp-dir run
                assert-ok
                asm asmn tfile
                let t tn in
                    f fn match
                        [""] =>
                            t tn ": db 104, 105, 0" count_of 1 assert=
                            t tn "w_unused:" assert-not-contains
                        ["--no-string-dedup"] =>
                            t tn ": db 104, 105, 0" count_of 2 assert=
                        ["--no-dce"] =>
                            t tn "w_unused:" assert-contains
                        ["--word-table"] =>
                            t tn "l2_word_table:" assert-contains
                        [_] =>
                            t tn "l2_source_embed:" assert-contains
                            t tn "l2_source_catalog:" assert-contains
                    end
                end
            end
        end
    end
    "ext.sl" "import stdlib.sl\nextern long labs(long x)\nword main labs drop 0 end\n" write-scratch
    let bad badn in
        compile bad badn cmd_arg "--no-artifact" cmd_arg temp-dir run
        terr "[warning-extern-type-check]" assert-contains
        compile bad badn cmd_arg "--no-artifact" cmd_arg "--no-extern-type-check" cmd_arg temp-dir run
        terr "[warning-extern-type-check]" assert-not-contains
    end
end

# The options --help's text lists (r"(?:^  |, )(-{1,2}[A-Za-z][A-Za-z0-9-]*)"
# at any line), each once, sorted.
[*, addr:ptr | len:int] -> [* | sl:List(str)]
word help-options
    "(?m)(?:^  |, )(-{1,2}[A-Za-z][A-Za-z0-9-]*)" 0 regex_compile
    strlist_new 0
    let t tn re sl at in
        begin
            re t tn at regex_search_from not if break end
            re 0 regex_group nip at!
            re 1 regex_group over - swap t + swap
            2dup sl -rot strlist_contains? if 2drop else sl -rot strlist_push sl! end
        again
        re regex_free
        sl strlist_sort
    end
end

# `compile`, with no option of its own: --help is about the other one there is.
[*] -> [* | cmd:ptr]
word plain-compile root compiler-path _sup_command end

@timeout 600000
test "--help"
    # (no other option: one would be what --help is about)
    plain-compile "--help" cmd_arg run
    assert-ok
    tout "\n" count_of 50 assert<
    tout "--help-all" assert-contains
    plain-compile "--help-all" cmd_arg run
    assert-ok
    tout "usage: " "l2s" str_cat assert-contains
    # Every option it lists is one the compiler takes.
    "help.sl" "import stdlib.sl\nword main 0 end\n" write-scratch
    tout help-options
    let src srcn sl in
        sl strlist_len 0 assert>
        sl strlist_len for j in
            j sl swap strlist_get
            let o on in
                # (--repl and --watch run until stopped)
                o on "-h" streq o on "--help" streq or
                o on "--help-all" streq or o on "--repl" streq or o on "--watch" streq or not if
                    # In the scratch directory: an option taking a path
                    # writes "1" there.
                    scratch l2s-in 120000 cmd_timeout src srcn cmd_arg o on cmd_arg
                    "1" cmd_arg "--no-artifact" cmd_arg temp-dir run
                    terr "unknown option" contains? if
                        o on ": " str_cat terr str_cat "" assert-str=
                    end
                end
            end
        end
    end
end

# Adds the parts of the text between semicolons as arguments.
[*, cmd:ptr, addr:ptr | len:int] -> [* | cmd:ptr]
word semi-args
    59 split_char
    let cmd sl in
        sl strlist_len for
            sl sl strlist_len r@ - strlist_get
            dup if cmd -rot cmd_arg drop else 2drop end
        end
        cmd
    end
end

# The error of the options, and `kept.sl`, `kept` and `note.txt` as they were.
test-each "an option does not write over a source"
    ( "--events-stream;kept.sl" "[error] --events-stream writes to the file it is given, and 'kept.sl' is a source: l2s SOURCE.sl --events-stream FILE\n" )
    ( "--events-stream;kept.sl;kept.sl" "'kept.sl' is a source: l2s SOURCE.sl --events-stream FILE\n" )
    ( "kept.sl;--events-stream=kept.sl" "'kept.sl' is a source" )
    ( "kept.sl;--events-stream;note.txt" "'note.txt' is there already, with something else in it: l2s SOURCE.sl --events-stream FILE\n" )
    ( "kept.sl;--emit-model;kept.sl" "[error] --emit-model writes to the file it is given, and 'kept.sl' is a source" )
    ( "kept.sl;--emit-model;note.txt" "'note.txt' is there already" )
    ( "-o;kept.sl" "[error] -o writes to the file it is given, and 'kept.sl' is a source: l2s SOURCE.sl -o FILE\n" )
    ( "kept.sl;-okept.sl" "'kept.sl' is a source" )
    ( "kept;-o;./kept" "[error] -o writes to the file it is given, and './kept' is the source: l2s SOURCE.sl -o FILE\n" )
    ( "flags.sl" "'kept.sl' is a source" )
    ( "kept.sl;--time-report=kept.sl" "'kept.sl' is a source: l2s SOURCE.sl --time-report=FILE\n" )
    ( "kept.sl;--dump-cfg=kept.sl" "'kept.sl' is a source: l2s SOURCE.sl --dump-cfg=FILE\n" )
    ( "kept.sl;--artifact;shared;--c-abi;--emit-header=kept.sl" "'kept.sl' is a source: l2s SOURCE.sl --emit-header=FILE\n" )
    let aa an ma mn in
        "word main 0 end\n" let k kn in
            "kept.sl" k kn write-scratch 2drop "kept" k kn write-scratch 2drop "note.txt" "a note\n" write-scratch 2drop
            "flags.sl" "flags \"-o kept.sl\"\nword main 0 end\n" write-scratch 2drop
            scratch l2s-in aa an semi-args run
            rc 2 assert=
            terr ma mn assert-contains
            "kept.sl" read-scratch k kn assert-str=
            "kept" read-scratch k kn assert-str=
            "note.txt" read-scratch "a note\n" assert-str=
        end
    end
end

test "an events file is written again, and an empty or special one"
    "a.sl" "word main 0 end\n" write-scratch 2drop
    "e.jsonl" "" write-scratch 2drop
    2 for
        scratch l2s-in "a.sl --events-stream e.jsonl --emit-model m.json -o a.out" args run
        rc 0 assert=
        "e.jsonl" read-scratch "compile.begin" assert-contains
        "m.json" read-scratch "{\"defs\":" starts_with? assert-true
    end
    scratch l2s-in "a.sl --events-stream /dev/null -o a.out" args run
    rc 0 assert=
end

test "--completion bash"
    compiler-path cmd_new "--completion" cmd_arg "bash" cmd_arg run
    code 0 assert= out "complete -o filenames -F _l2s l2s\n" assert-ends-with
    out " --artifact) COMPREPLY=($(compgen -W \"exe shared static obj module\"" assert-contains
    out " --emit-asm " assert-contains
    compiler-path cmd_new "--completion" cmd_arg "fish" cmd_arg run
    code 2 assert= err "[error] argument --completion: invalid choice: 'fish' (choose from 'bash')\n" assert-str=
end

@timeout 300000
test-each "options that cannot be used together"
    ( "--strip;--debug" "[error] --strip cannot be used with --debug: --strip drops the debug information --debug adds" )
    ( "--small;--debug" "[error] --small cannot be used with --debug: --small drops the debug information --debug adds" )
    ( "--dbg;--run" "[error] --dbg cannot be used with --run: --dbg runs the program itself, under gdb" )
    ( "--run;--emit-asm" "[error] --run cannot be used with --emit-asm: --emit-asm writes the assembly instead of a program" )
    ( "--dbg;--emit-ir" "[error] --dbg cannot be used with --emit-ir: --emit-ir prints the IR instead of building a program" )
    ( "--run;--emit-tokens" "[error] --run cannot be used with --emit-tokens: --emit-tokens prints the tokens instead of building a program" )
    ( "--run;--leak-check" "[error] --run cannot be used with --leak-check: --leak-check runs the program itself, traced" )
    ( "--run;--artifact;shared" "[error] --run/--dbg are only available when --artifact exe is selected" )
    ( "--dbg;--check" "[error] --run/--dbg are not available with --no-artifact" )
    ( "--libc;--script" "[error] --libc cannot be combined with --leak-check or --ct-run-main" )
    ( "--ct-run-main;--artifact;shared" "[error] --ct-run-main requires --artifact exe" )
    ( "--script;--artifact;obj" "[error] --ct-run-main requires --artifact exe" )
    ( "--coverage;--artifact;static" "[error] --coverage requires --artifact exe" )
    ( "--profile;--artifact;shared" "[error] --profile cannot be used with --artifact shared: only a program (--artifact exe) is profiled" )
    ( "--heap-profile;--artifact;shared" "[error] --heap-profile cannot be used with --artifact shared: only a program (--artifact exe) is profiled" )
    ( "--pie;--artifact;obj" "[error] --pie cannot be used with --artifact obj: only a program (--artifact exe) is linked position-independent by it" )
    ( "--strip;--artifact;static" "[error] --strip cannot be used with --artifact static: an object or a static library is not linked" )
    ( "-lm;--artifact;obj" "[error] -l cannot be used with --artifact obj: an object or a static library is not linked" )
    ( "-L;/tmp;--artifact;module" "[error] -L cannot be used with --artifact module: an object or a static library is not linked" )
    ( "-Wl,-z,now;--artifact;static" "[error] -Wl, cannot be used with --artifact static: an object or a static library is not linked" )
    ( "extra.o;--artifact;obj" "[error] extra.o cannot be used with --artifact obj: an object or a static library is not linked" )
    ( "--repl;-o;x" "[error] --repl cannot be used with -o: --repl builds no program" )
    ( "--repl;--watch" "[error] --repl cannot be used with --watch: --repl builds no program" )
    ( "--ct-argv;a" "[error] --ct-argv needs --ct-run-main, --script or --leak-check" )
    ( "--c-abi" "[error] --c-abi requires --artifact shared, static, obj or module" )
    ( "--events-filter;x" "[error] --events-filter needs --events-stream" )
    ( "--check;-o;x" "[error] --check cannot be used with -o: --check builds and runs nothing" )
    ( "--check;--emit-asm" "[error] --check cannot be used with --emit-asm: --check builds and runs nothing" )
    ( "--check;--no-stack-check" "[error] --check cannot be used with --no-stack-check: --no-stack-check turns off the stack-effect checks" )
    ( "--check;--fast-build" "[error] --check cannot be used with --fast-build: --fast-build turns the checks off" )
    ( "--fast-build;-O2" "[error] --fast-build cannot be used with -O2: --fast-build compiles without optimizations" )
    ( "-O3;--fast-build" "[error] --fast-build cannot be used with -O3: --fast-build compiles without optimizations" )
    ( "--fast-build;-O0;-O1" "[error] --fast-build cannot be used with -O1: --fast-build compiles without optimizations" )
    let aa an ma mn in
        "run.sl" "import stdlib.sl\nword main 42 puti cr 0 end\n" write-scratch
        let src srcn in
            compile src srcn cmd_arg aa an semi-args temp-dir run
            rc 2 assert=
            terr ma mn assert-contains
        end
    end
end

# ARGS (between semicolons), the exit status and the error.
test-each "values an option refuses"
    ( "--error-limit;0" 2 "[error] argument --error-limit: expected a positive count, got '0'" )
    ( "--error-limit;x" 2 "[error] argument --error-limit: expected a positive count, got 'x'" )
    ( "--diagnostics-format;xml" 2 "[error] argument --diagnostics-format: invalid choice: 'xml' (choose from 'text', 'json', 'sarif')" )
    ( "--artifact;foo" 2 "[error] --artifact must be exe, shared, static, obj or module (got 'foo')" )
    ( "--stack-size;4100" 2 "[error] a stack size must be a multiple of 16 of at least 4096 (got 4100)" )
    ( "--bogus" 2 "[error] unknown option: --bogus (l2s --help-all lists them)" )
    ( "-Q" 2 "[error] unknown option: -Q (l2s --help-all lists them)" )
    ( "more.sl" 2 "[error] more than one input file" )
    let aa an st ma mn in
        "run.sl" "import stdlib.sl\nword main 42 puti cr 0 end\n" write-scratch
        let src srcn in
            compile src srcn cmd_arg "--no-artifact" cmd_arg aa an semi-args temp-dir run
            rc st assert=
            terr ma mn assert-contains
        end
    end
end

test "a file that cannot be written or read is an error"
    "run.sl" "import stdlib.sl\n[*] -> [* | int]\nword main 42 puti cr 0 end\n" write-scratch 2drop
    "a_folder" scratch-path mkdir_p ignore
    scratch l2s-in "run.sl --no-cache -o a_folder" args run
    code 1 assert=
    err "cannot write a_folder" assert-contains
    "a_folder.tmp" scratch-path exists? assert-false
    scratch l2s-in "a_folder" args run
    code 1 assert=
    err "failed to read a_folder: it is a directory" assert-contains
    # (a disk that is full, or a limit: the program that was there stays)
    "prog" "old" write-scratch 2drop
    "sh" cmd_new "-c" cmd_arg "ulimit -f 1; trap '' XFSZ; exec \"$0\" run.sl -O0 --no-cache -o prog -l c" cmd_arg compiler-path cmd_arg scratch cmd_cwd run
    code 1 assert=
    err "cannot be written: it is larger than a file may be" assert-contains
    "prog" scratch-path tfile "old" assert-str=
end

# (a program comes from a file, never from stdin)
test "without arguments the help is printed"
    # (by itself: l2s gives it an option)
    compiler-path cmd_new "word main 0 end\n" cmd_stdin run
    code 0 assert=
    out "usage: l2s [options] SOURCE.sl" starts_with? assert-true
    err "" assert-str=
    l2s "-O2" cmd_arg "word main 0 end\n" cmd_stdin run
    code 2 assert=
    out "" assert-str=
    err "[error] no source file: l2s FILE.sl builds one" assert-contains
end

test "a source may start with a byte-order mark"
    "mark.sl" "\xef\xbb\xbfimport stdlib.sl\n[*] -> [* | int]\nword main 42 puti cr 0 end\n" write-scratch 2drop
    scratch l2s-in "mark.sl --no-cache --script" args run
    code 0 assert=
    out "42\n" assert-str=
end

test-each "options that can be used together" ( "--script;--no-artifact" ) ( "--strip;--artifact;shared;--no-artifact" ) ( "-lm;--artifact;shared;--no-artifact" ) ( "--debug;--artifact;obj;--no-artifact" ) ( "--force;--no-cache;--no-artifact" ) ( "--c-abi;--artifact;module;--no-artifact" )
    let aa an in
        "run.sl" "import stdlib.sl\nword main 42 puti cr 0 end\n" write-scratch
        let src srcn in
            compile src srcn cmd_arg aa an semi-args temp-dir run
            assert-ok
        end
    end
end

# -v's forms: ARGS (between semicolons), the exit status, the highest
# level reported ([vN] on stderr; 0 for none) or the error.
test-each "-v levels"
    ( "-v" 0 "[v1]" ) ( "-v;--no-cache" 0 "[v1]" ) ( "-vv" 0 "[v2]" ) ( "-vvv" 0 "[v3]" ) ( "-v;3" 0 "[v3]" )
    ( "-v3" 0 "[v3]" ) ( "--verbose" 0 "[v1]" ) ( "--verbose=2" 0 "[v2]" ) ( "--verbose;0" 0 "" )
    ( "-v;9" 2 "[error] -v takes a level from 0 to 4 (got 9)" )
    ( "-vvvvv" 2 "[error] -v takes a level from 0 to 4 (got 5)" )
    ( "-vx" 2 "[error] argument -v/--verbose: invalid int value: 'x'" )
    ( "-/v;2" 0 "" )
    let aa an st ma mn in
        "run.sl" "import stdlib.sl\nword main 42 puti cr 0 end\n" write-scratch
        let src srcn in
            compile src srcn cmd_arg "--no-artifact" cmd_arg aa an semi-args temp-dir run
            rc st assert=
            mn if terr ma mn assert-contains else terr "[v1]" assert-not-contains end
            # (--no-cache's run: the levels' lines; -vN's level only, not one above it)
            st 0 == mn 0 > and if
                ma 2 + u8@ '0' -
                let lv in
                    "[v" lv 1 + int>s str_cat "]" str_cat
                    let xa xn in terr xa xn assert-not-contains end
                end
            end
        end
    end
end

test "--docs-query alone is --docs"
    compile "--docs-query" cmd_arg "str_cat" cmd_arg temp-dir run
    assert-ok
    tout "str_cat " assert-contains
    compile "--docs-query=str_cat" cmd_arg temp-dir run
    tout "str_cat " assert-contains
    # (the last query, before or after --docs)
    compile "--docs-query" cmd_arg "nosuchwordanywhere" cmd_arg "--docs" cmd_arg "--docs-query" cmd_arg "str_cat" cmd_arg
    temp-dir run
    tout "str_cat " assert-contains
end

# The names in the directory, sorted, a line each ("" when it is not there).
[*, path:ptr | path_len:int] -> [*, addr:ptr | len:int]
word dir-text
    2dup exists? not if 2drop "" ret end
    listdir ignore
    let dl in
        strlist_new
        dl dl_len for j in j dl swap dl_name strlist_push end
        strlist_sort "\n" join
        dl dl_free
    end
end

test "--clean"
    # (a compile's files for the stems p and q, and others: an object no
    # assembly is beside, a binary, a text, a directory)
    "cl/sub" scratch-path mkdir_p ignore
    "cl/.l2cache/l2s" scratch-path mkdir_p ignore
    "cl/.l2cache/l2s/k.manifest" "" write-scratch 2drop
    "p.asm" "p.o" "p.lock" "p.ctrun" "p.ctrun.asm" "p.ctrun.o" "p.cfg.dot" "a.out.link_src" "p.part0.asm"
    "p.part1.o" "p.part0.out" "other.o" "prog" "notes.txt" "repl.sl" "q.asm" "q.o"
    17 for "cl/" 2swap str_cat "" write-scratch 2drop end
    # (SOURCE: only its stem's)
    compile "--clean" cmd_arg "--temp-dir" cmd_arg "cl" scratch-path cmd_arg "x/q.sl" cmd_arg run
    assert-ok
    tout "[info] removed 2 files from " assert-contains
    "cl/q.asm" scratch-path exists? assert-false
    "cl/p.asm" scratch-path exists? assert-true
    compile "--clean" cmd_arg "--temp-dir" cmd_arg "cl" scratch-path cmd_arg run
    assert-ok
    tout "[info] removed 12 files and the build cache from " assert-contains
    "cl" scratch-path dir-text "notes.txt\nother.o\nprog\nsub" assert-str=
    # (nothing else in it: the directory goes too)
    "cl2" scratch-path mkdir_p ignore
    "cl2/r.asm" "" write-scratch 2drop
    "cl2/r.o" "" write-scratch 2drop
    compile "--clean" cmd_arg "--temp-dir" cmd_arg "cl2" scratch-path cmd_arg run
    "[info] removed 2 files from " "cl2" scratch-path str_cat ", and " str_cat "cl2" scratch-path str_cat
    ", left empty\n" str_cat tout 2swap assert-contains
    "cl2" scratch-path exists? assert-false
    compile "--clean" cmd_arg "--temp-dir" cmd_arg "cl2" scratch-path cmd_arg run
    tout "does not exist: nothing to remove" assert-contains
    # (nothing of a compile's)
    "cl3" scratch-path mkdir_p ignore
    "cl3/keep.txt" "" write-scratch 2drop
    compile "--clean" cmd_arg "--temp-dir" cmd_arg "cl3" scratch-path cmd_arg run
    tout "[info] nothing to remove in " assert-contains
end

test "--docs FILE"
    "d" scratch-path mkdir_p ignore
    "d/lib.sl" "# Says goodbye.\n[*] -> [*]\nword bye end\n" write-scratch 2drop
    "d/main.sl" "import ./lib.sl\nimport str.sl\n# Says hello.\n[* | any] -> [* | y:any]\nword hello 1 + end\n# Its own.\n[*] -> [*]\nword __inner end\n"
    write-scratch
    let src srcn in
        compile src srcn cmd_arg "--docs" cmd_arg temp-dir run
        assert-ok
        tout "hello                    [* | any] -> [* | y:any]  [" assert-contains
        tout "bye " assert-contains
        tout "str_cat " assert-contains
        tout "/stdlib/str.sl:" assert-contains
        # (not imported: not listed; a file's private __ words neither)
        tout "json_parse" assert-not-contains
        tout "__inner" assert-not-contains
        tout "__" assert-not-contains
        compile src srcn cmd_arg "--docs-query" cmd_arg "goodbye" cmd_arg temp-dir run
        tout "bye " assert-contains
        tout "hello " assert-not-contains
        # (but for a query of them)
        compile src srcn cmd_arg "--docs-query" cmd_arg "__in" cmd_arg temp-dir run
        tout "__inner " assert-contains
    end
    compile "nosuch.sl" cmd_arg "--docs" cmd_arg temp-dir run
    rc 1 assert=
    terr "[error] --docs: cannot read nosuch.sl" assert-contains
end

# The options that print something and exit win, in a fixed order, over
# the others (not checked): ARGS, what stdout starts with.
test-each "print-and-exit options win"
    ( "--version;--artifact;bogus;--frobnicate" "l2 " )
    ( "--check;--help;--version" "--check\nChecks the source" )
    ( "--help;--version" "--version\n" )
    ( "--explain;lexer-invalid-escape;--version" "l2 " )
    ( "--check-integrity;--explain;lexer-invalid-escape" "lexer-invalid-escape\n" )
    ( "--docs-query;str_cat;--check-integrity" "ok\n" )
    ( "--clean;--docs-query;str_cat;-o;x" "str_cat " )
    let aa an ea en in
        plain-compile aa an semi-args temp-dir run
        assert-ok
        tout ea en assert-starts-with
    end
end

test "-O: the last one counts"
    "ol.sl" "import stdlib.sl\nword sq dup * end\nword main 3 sq puti cr 0 end\n" write-scratch
    let src srcn in
        compile src srcn cmd_arg "--no-artifact" cmd_arg "--no-cache" cmd_arg "-O0" cmd_arg "-O3" cmd_arg
        "--ir-report" cmd_arg temp-dir run
        assert-ok
        terr "[ir] sq: compiled" assert-contains
        compile src srcn cmd_arg "--no-artifact" cmd_arg "--no-cache" cmd_arg "-O3" cmd_arg "-O0" cmd_arg
        "--ir-report" cmd_arg temp-dir run
        assert-ok
        terr "[ir]" assert-not-contains
        compile src srcn cmd_arg "--no-artifact" cmd_arg "-O4" cmd_arg temp-dir run
        terr "unknown option: -O4" assert-contains
        # (--fast-build with -O0 after a level: no optimizations either way)
        compile src srcn cmd_arg "--no-artifact" cmd_arg "-O2" cmd_arg "-O0" cmd_arg "--fast-build" cmd_arg
        temp-dir run
        assert-ok
    end
end

# A `ret` in an inline word leaves that word alone, at every level (the SSA
# form takes its callers too), in a small word copied into its callers too.
test-each "an inline word's ret leaves that word only" ( "-O0" ) ( "-O1" ) ( "-O2" ) ( "-O3" )
    let oa on in
        "iret.sl" "import stdlib.sl\ninline word f let a in a 3 > if a ret end a 9 end end\nword small dup 1 > if f end puti end\nword main 5 f puti cr 0 2 f puti puti puti cr 6 small cr 0 end\n" write-scratch
        let src srcn in
            compile src srcn cmd_arg oa on cmd_arg "--no-cache" cmd_arg "--ir-report" cmd_arg
            "-o" cmd_arg "iret" on 1 - oa 1 + swap str_cat scratch-path cmd_arg temp-dir run
            assert-ok
            oa on "-O3" streq if terr "[ir] main: compiled" assert-contains end
            "iret" on 1 - oa 1 + swap str_cat scratch-path cmd_new 60000 cmd_timeout run
            rc 0 assert=
            tout "5\n920\n6\n" assert-str=
        end
    end
end

# --hot-words FILE with the options that turn inlining off: refused.
test-each "--hot-words without inlining"
    ( "--fast-build" "[error] --hot-words cannot be used with --fast-build: --fast-build does no inlining" )
    ( "-O0" "[error] --hot-words cannot be used with -O0: -O0 does no inlining" )
    ( "--no-auto-inline" "[error] --hot-words cannot be used with --no-auto-inline: --no-auto-inline turns inlining off" )
    ( "-O0;-O2" "" )
    let aa an ma mn in
        "ol.sl" "import stdlib.sl\nword sq dup * end\nword main 3 sq puti cr 0 end\n" write-scratch
        "hot.txt" "sq\n" write-scratch
        let src srcn hot hotn in
            compile src srcn cmd_arg "--no-artifact" cmd_arg "--hot-words" cmd_arg hot hotn cmd_arg
            aa an semi-args temp-dir run
            mn if rc 2 assert= terr ma mn assert-contains else assert-ok end
        end
    end
end

# --help OPTION: every option --help lists has a text with examples, its
# name on the first line.
@timeout 600000
test "--help OPTION"
    plain-compile "--help-all" cmd_arg run
    tout help-options
    let sl in
        sl strlist_len for j in
            j sl swap strlist_get
            let o on in
                plain-compile "--help" cmd_arg o on cmd_arg run
                o on ": " str_cat rc int>str str_cat o on ": 0" str_cat assert-str=
                tout "examples:\n" assert-contains
                tout 2dup "\n" index_of 0 max nip o on index_of 0 >= assert-true
            end
        end
    end
    # (--help --help: --help's own; an option there is none of: refused)
    plain-compile "--help" cmd_arg "--help" cmd_arg run
    tout "-h, --help [OPTION]" assert-starts-with
    plain-compile "-o" cmd_arg "x" cmd_arg "--help" cmd_arg run
    tout "-o OUTPUT\n" assert-starts-with
    plain-compile "--help" cmd_arg "-O3" cmd_arg run
    tout "-O3\n" assert-starts-with
    plain-compile "--help" cmd_arg "--frobnicate" cmd_arg run
    rc 2 assert=
    terr "[error] --help: no option --frobnicate (--help-all lists them)" assert-contains
end

# --check: what is checked without running, nothing written; warnings
# fail it only with --Werror.
test "--check is strict"
    "cu.sl" "import stdlib.sl\nword g nosuch end\nword main 0 end\n" write-scratch
    let src srcn in
        compile src srcn cmd_arg "--check" cmd_arg temp-dir run
        rc 1 assert=
        terr "'g' refers to unknown word 'nosuch'" assert-contains
    end
    "cr.sl" "import stdlib.sl\nword g 1 >r end\nword main 0 end\n" write-scratch
    let src srcn in
        compile src srcn cmd_arg "--check" cmd_arg temp-dir run
        assert-ok
        terr "'g' leaves 1 extra cell on the return stack" assert-contains
        compile src srcn cmd_arg "--check" cmd_arg "--Werror" cmd_arg temp-dir run
        rc 1 assert=
    end
    "cs.sl" "import stdlib.sl\n[*, any | y:any] -> [*]\nword g drop end\nword main 0 end\n" write-scratch
    let src srcn in
        compile src srcn cmd_arg "--check" cmd_arg temp-dir run
        rc 1 assert=
        terr "'g' leaves 1 cell, but its effect says 0" assert-contains
    end
end

test "--run and refusals"
    "run.sl" "import stdlib.sl\nword main 42 puti cr 0 end\n" write-scratch
    let src srcn in
        compile src srcn cmd_arg "-o" cmd_arg "prog" scratch-path cmd_arg "--run" cmd_arg temp-dir run
        assert-ok
        tout "42" assert-contains
        compile src srcn cmd_arg "--no-artifact" cmd_arg "--run" cmd_arg temp-dir run
        terr "--no-artifact" assert-contains
        compile src srcn cmd_arg "--artifact" cmd_arg "shared" cmd_arg "--dbg" cmd_arg temp-dir run
        terr "--artifact exe" assert-contains
        # The program's exit status is the build's, and `--` passes it
        # arguments.
        "status.sl" "import stdlib.sl\nword main argc puti cr 7 end\n" write-scratch
        let st stn in
            compile st stn cmd_arg "-o" cmd_arg "status" scratch-path cmd_arg "--run" cmd_arg
            temp-dir "--" cmd_arg "a" cmd_arg "b" cmd_arg run
            rc 7 assert=
            tout trim 1 last-lines "" join "3" assert-str=
            compile st stn cmd_arg "--script" cmd_arg temp-dir "--" cmd_arg "x" cmd_arg run
            rc 7 assert=
            tout trim "2" assert-str=
        end
        # (the program's argv[0]: the output's real path under --run, as
        # --ct-run-main names it under --leak-check, never the build's
        # temporary file)
        "argv0.sl" "import stdlib.sl\nword main 0 arg puts 0 end\n" write-scratch
        let av avn in
            "sub" scratch-path mkdir_p ignore
            compile av avn cmd_arg "-o" cmd_arg "sub/../a0" scratch-path cmd_arg "--run" cmd_arg temp-dir run
            assert-ok
            tout trim 1 last-lines "" join "a0" scratch-path assert-str=
            compile av avn cmd_arg "-o" cmd_arg "a0" scratch-path cmd_arg "--leak-check" cmd_arg temp-dir run
            tout first-line "/a0" ends_with? assert-true
        end
        # --check-integrity, --docs, --check; --docs-serve (the Python
        # compiler's, which is gone) and its daemon's options are unknown.
        compile "--check-integrity" cmd_arg temp-dir run
        tout "ok\n" assert-str=
        compile "--docs" cmd_arg "--docs-query" cmd_arg "puts" cmd_arg temp-dir run
        tout "puts" assert-contains
        compile src srcn cmd_arg "--docs-serve" cmd_arg temp-dir run
        rc 0 assert!=
        terr "unknown option: --docs-serve" assert-contains
        compile src srcn cmd_arg "--check" cmd_arg temp-dir run
        rc 0 assert=
        "a.out" scratch-path exists? assert-false
        compile src srcn cmd_arg "--no-artifact" cmd_arg "--force-stdlib" cmd_arg temp-dir run
        rc 0 assert!=
        compile src srcn cmd_arg "--no-artifact" cmd_arg "--no-daemon" cmd_arg temp-dir run
        rc 0 assert!=
    end
end

# A check: the source built to the output (a path in the scratch
# directory) with the option and its value succeeds, the output there.
[*, src:ptr, src_len:int, out:ptr, out_len:int, opt:ptr, opt_len:int, value:ptr | value_len:int] -> [*]
word build-into
    let s sn o on f fn v vn in
        compile s sn cmd_arg "-o" cmd_arg o on scratch-path cmd_arg
        f fn cmd_arg v vn cmd_arg temp-dir run
        assert-ok
        o on scratch-path exists? assert-true
    end
end

test "an output in a directory that is not there"
    # The output's directory is made for every artifact and backend: ld,
    # ar and cp do not make it.
    "od.sl" "import stdlib.sl\nword main 0 end\n" write-scratch
    let s sn in
        s sn "od1/a/x" "--artifact" "exe" build-into
        s sn "od2/a/x.so" "--artifact" "shared" build-into
        s sn "od3/a/x.a" "--artifact" "static" build-into
        s sn "od4/a/x.o" "--artifact" "obj" build-into
        "nasm" have? if s sn "od6/a/x" "--backend" "nasm" build-into end
    end
end
