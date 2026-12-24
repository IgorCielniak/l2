# What the tutorials show and tools/l2test.sl does not run (it takes the
# ```l2 blocks alone, with the ```output block after one).  The compiler is
# the one under test (support.sl's compiler-path).
#
# "transcripts" runs the commands of every tutorial, in order, in a scratch
# directory of its own (examples/ is there, l2 and l2s are on the PATH):
#
#   <!-- file: NAME -->      the fenced block after it is written to NAME
#   ```bash then ```text     the commands are run by sh, and what they print
#                            (stdout and stderr, as they come) is the text
#                            (the directory's path shown as /home/you)
#   <!-- varies: A | B -->   (between the two) lines holding A or B are not
#                            compared: addresses, times
#   <!-- run -->             the ```bash block after it is run, whatever it
#                            prints; it must succeed
#   <!-- not run: WHY -->    the block after it is neither run nor written
#
# "parts" checks that each block marked "docs:skip-check (a part of FILE)"
# is text of that file.
#
# The other tests build a tutorial's example with the options it gives, run
# it, and check what it prints against the text shown, line by line (lines
# with addresses or times left out).
#
#   docs/tutorials/debugging.md   the stack-effect warnings, --check-dstack,
#                                 --stack-guard with --crash-handler,
#                                 --check-rstack, the crash report,
#                                 --leak-check, --ir-report and --dump-ir
#   docs/tutorials/embedding.md   a host program linking libl2, eval.sl,
#                                 eval-file, compile-word and l2build.sl
#   docs/tutorials/testing.md     the test runner's reports
#
#   selfhost/l2s tools/l2tests/test_tutorials.sl -o build/l2tests/test_tutorials
#   build/l2tests/test_tutorials

import ./support.sl

# ---------------------------------------------------------------------------
#  The documents
# ---------------------------------------------------------------------------

#doc [*, name | name_len] -> [*, addr | len]
# The text of docs/tutorials/NAME (the test fails when it cannot be read).
word doc
    "docs/tutorials/" 2swap str_cat root-path file_read not if
        2drop "cannot read a tutorial" fail-test "" ret
    end
end

#marker-at [*, text, text_len, marker | marker_len] -> [* | index]
# Where the marker is in the text (the test fails when it is not there:
# the tutorial changed).
word marker-at
    let t tn m mn in
        t tn m mn index_of
        dup 0 < if
            drop "the tutorial no longer has " m mn str_cat fail-test 0
        end
    end
end

#example [*, doc, doc_len, marker | marker_len] -> [*, addr | len]
# The source of the ```l2 block of the tutorial that holds the marker.
word example
    let d dn m mn in
        d dn doc
        let t tn in
            t tn m mn marker-at
            # (the block starts after the last "```l2\n" before the marker)
            t over "```l2\n" last-before 6 +
            let at from in
                t from + tn from - "```" index_of
                t from + swap
            end
        end
    end
end

#last-before [*, text, end, pattern | pattern_len] -> [* | index]
# The index of the last occurrence of the pattern in the text's first end
# bytes (the test fails when there is none).
word last-before
    last_index_of dup 0 < if drop "no ```l2 block before the marker" fail-test 0 end
end

#shown [*, doc, doc_len, marker, marker_len | k] -> [*, addr | len]
# The k-th ```text block (from 1) after the one holding the marker: the
# output the tutorial shows.
word shown
    let d dn m mn k in
        d dn doc
        let t tn in
            t tn m mn marker-at
            k for
                t over + tn 2 pick - "```text\n" index_of
                dup 0 < if drop "no ```text block after the marker" fail-test end
                + 8 +
            end
            t over + tn 2 pick - "```" index_of
            swap t + swap
        end
    end
end

#shows [*, actual, actual_len, shown, shown_len, skip | skip_len] -> [*]
# Each line of the shown text, except empty ones and those containing SKIP
# (when not empty), is a line of the actual text.
word shows
    let a an s sn k kn in
        "\n" a an str_cat "\n" str_cat
        s sn lines
        let t tn sl in
            sl strlist_len for
                sl sl strlist_len r@ - strlist_get
                let l ln in
                    ln 0 == kn if l ln k kn contains? or end not if
                        t tn "\n" l ln str_cat "\n" str_cat assert-contains
                    end
                end
            end
        end
    end
end

# ---------------------------------------------------------------------------
#  Every tutorial: its commands and its parts of programs
# ---------------------------------------------------------------------------

# The kinds of piece a tutorial is read as.
const K_FENCE 1     # a fenced block: its language and its text
const K_NOTE 2      # a line <!-- ... -->: its text
const K_TEXT 3      # any other line that is not empty

struct Piece
    field kind 8
    field tag ptr       # a fence's language, or the note
    field tag_len 8
    field text ptr      # a fence's text
    field text_len 8
end

#piece-new [*, tag, tag_len, text, text_len | kind] -> [* | piece]
word piece-new
    let tag:str text:str kind in
        Piece.size alloc
        let p in
            p kind Piece.kind!
            p tag drop Piece.tag! p tag.len Piece.tag_len!
            p text drop Piece.text! p text.len Piece.text_len!
            p
        end
    end
end

#tag-of [* | piece] -> [*, addr | len]
word tag-of dup Piece.tag@ swap Piece.tag_len@ end

#text-of [* | piece] -> [*, addr | len]
word text-of dup Piece.text@ swap Piece.text_len@ end

#pieces [*, text | text_len] -> [* | da]
# The tutorial's pieces, in order.
word pieces
    64 da_new
    let t tn da in
        while tn 0 > do
            t tn 10 index_of_byte dup 0 < if drop tn end
            let n in
                t n
                t n 1 + tn min + tn n 1 + tn min -
                tn! t!
            end
            let line:str in
                line "```" starts_with? if
                    # (the block runs to the next line that starts with ```)
                    0 t tn "```" starts_with? not if
                        drop t tn "\n```" index_of
                        dup 0 < if "a fenced block without an end" fail-test end
                        1 +
                    end
                    let end_ in
                        line drop 3 + line.len 3 - t end_ K_FENCE piece-new da swap da_push da!
                        t end_ + tn end_ -
                        2dup 10 index_of_byte dup 0 < if drop dup 1 - end 1 +
                        let skip in skip - tn! skip + t! end
                    end
                elif line "<!-- " starts_with? line " -->" ends_with? and if
                    line drop 5 + line.len 9 - trim "" K_NOTE piece-new da swap da_push da!
                elif line trim nip 0 > if
                    line "" K_TEXT piece-new da swap da_push da!
                end
            end
        end
        da
    end
end

#note [*, da, i, name | name_len] -> [*, addr, len | found]
# The rest of the note "NAME: ..." (or "NAME") when the piece i is one.
word note
    let da i name:str in
        i 0 < i da da_len >= or if 0 0 0 ret end
        da i da_get
        let p in
            p Piece.kind@ K_NOTE != if 0 0 0 ret end
            p tag-of name starts_with? not if 0 0 0 ret end
            p tag-of name.len - swap name.len + swap
            2dup ":" starts_with? if 1 - swap 1 + swap end trim 1
        end
    end
end

#fence? [*, da, i, lang | lang_len] -> [* | flag]
# Whether the piece i is a fenced block in the language.
word fence?
    let da i lang:str in
        i da da_len >= if 0 ret end
        da i da_get
        let p in p Piece.kind@ K_FENCE == if p tag-of lang streq else 0 end end
    end
end

#without [*, text, text_len, varies | varies_len] -> [*, addr | len]
# The text's lines but those holding one of the substrings (separated by
# " | "; none when empty).
word without
    let text:str varies:str in
        varies.len 0 == if text ret end
        text lines varies " | " split 256 strbuf_new
        let ls vs sb in
            ls strlist_len for i in
                ls i strlist_get
                let line:str in
                    0 vs strlist_len for k in line vs k strlist_get trim contains? or end
                    not if sb line strbuf_append "\n" strbuf_append sb! end
                end
            end
            sb strbuf_detach
        end
    end
end

#tutorial-dir [*] -> [*]
# Makes the scratch directory a reader's: examples/, and l2 and l2s.
word tutorial-dir
    "/bin/sh" cmd_new scratch cmd_cwd "-c" cmd_arg
    "mkdir -p bin cache && ln -sfn '" root str_cat "/examples' examples && ln -sfn '" str_cat
    compiler-path str_cat "' bin/l2s && ln -sfn '" str_cat root str_cat "/l2' bin/l2" str_cat cmd_arg run
    code 0 assert=
end

#commands [*, addr | len] -> [*]
# Runs the text as a shell script in the scratch directory: out is what it
# prints (stderr too), code its status.
word commands
    let text:str in
        "/bin/sh" cmd_new scratch cmd_cwd "-c" cmd_arg "exec 2>&1\n" text str_cat cmd_arg
        "PATH" scratch "/bin:" str_cat "PATH" getenv drop str_cat cmd_env
        "L2_COMPILER" compiler-path cmd_env
        "XDG_CACHE_HOME" "cache" scratch-path cmd_env
        "L2_CACHE_DIR" "cache/l2" scratch-path cmd_env
        run
    end
end

#run-transcripts [*, name | name_len] -> [*]
# The tutorial's files written and its commands run (see the top).
word run-transcripts
    doc pieces tutorial-dir
    let da in
        da da_len for i in
            da i da_get
            let p in
                p Piece.kind@ K_FENCE != if continue end
                da i 1 - "not run" note nip nip if continue end
                da i 1 - "file" note if p text-of write-scratch 2drop continue end
                2drop
                p tag-of "bash" streq not if continue end
                da i 1 + "varies" note
                let varies:str noted in
                    i 1 + noted +
                    let j in
                        da j "text" fence? if
                            p text-of commands
                            out scratch "/home/you" replace varies without da j da_get text-of varies without assert-str=
                        elif da i 1 - "run" note nip nip if
                            p text-of commands
                            code 0 != if p text-of out str_cat fail-test end
                        end
                    end
                end
            end
        end
    end
end

#check-parts [*, name | name_len] -> [*]
# Each block marked as a part of a file is text of the file.
word check-parts
    doc pieces
    let da in
        da da_len for i in
            da i da_get text-of
            let text:str in
                text "# docs:skip-check (a part of " starts_with? not if continue end
                text 10 str_cut drop
                let first:str rest:str in
                    first drop 29 + first.len 30 - root-path file_read not if first fail-test end
                    rest rtrim assert-contains
                end
            end
        end
    end
end

test-each "transcripts"
    ( "getting_started.md" ) ( "data.md" ) ( "control_flow.md" ) ( "memory.md" ) ( "strings.md" ) ( "containers.md" ) ( "errors.md" ) ( "files.md" ) ( "networking.md" ) ( "threads.md" ) ( "kinds.md" ) ( "structs.md" ) ( "modifiers_and_plugins.md" ) ( "performance.md" ) ( "terminal_app.md" )
    run-transcripts
end

test-each "parts"
    ( "getting_started.md" ) ( "data.md" ) ( "control_flow.md" ) ( "memory.md" ) ( "strings.md" ) ( "containers.md" ) ( "errors.md" ) ( "files.md" ) ( "networking.md" ) ( "threads.md" ) ( "kinds.md" ) ( "structs.md" ) ( "modifiers_and_plugins.md" ) ( "performance.md" ) ( "terminal_app.md" )
    check-parts
end

# ---------------------------------------------------------------------------
#  Building and running
# ---------------------------------------------------------------------------

#build [*, name, name_len, src, src_len, args | args_len] -> [*]
# Writes the source to NAME.sl in the scratch directory and compiles it
# there with the arguments (split at spaces): code, out and err are the
# compiler's.
word build
    let n nn s sn a an in
        n nn ".sl" str_cat s sn write-scratch 2drop
        scratch l2s-in n nn ".sl" str_cat cmd_arg a an args "--no-cache" cmd_arg run
    end
end

#exe [*, name, name_len, args | args_len] -> [*]
# Runs ./NAME in the scratch directory with the arguments: code, out and
# err are the program's.
word exe
    let n nn a an in
        scratch "./" n nn str_cat _sup_command a an args run
    end
end

#transcript [*] -> [*, addr | len]
# The last run's stdout and stderr, then "exit CODE", as the tutorials
# show a command line ending in `; echo "exit $?"`.
word transcript out+err "exit " str_cat code int>s str_cat "\n" str_cat end

global __tt_compiled
global __tt_compiledn

#keep-compiler-output [*] -> [*]
# Keeps the compiler's stdout and stderr, for a transcript of a build and
# a run.
word keep-compiler-output out+err __tt_compiledn! __tt_compiled! end

#compiled [*] -> [*, addr | len]
# The output kept by keep-compiler-output.
word compiled __tt_compiled @ __tt_compiledn @ end

# ---------------------------------------------------------------------------
#  debugging.md
# ---------------------------------------------------------------------------

test "debugging: the stack-effect warnings"
    "stack" "debugging.md" "word clamp-to-byte" example "-o stack" build
    code 0 assert=
    out+err "debugging.md" "word clamp-to-byte" 1 shown "" shows
end

test "debugging: a word that takes too much"
    "underflow" "debugging.md" "100 add3" example "-o underflow" build
    keep-compiler-output
    "underflow" "" exe
    compiled out+err str_cat "debugging.md" "100 add3" 1 shown "" shows
    "underflow" "debugging.md" "100 add3" example "--check-dstack -o underflow" build
    code 0 assert=
    "underflow" "" exe
    transcript "debugging.md" "100 add3" 2 shown "" shows
end

test "debugging: a stack that overflows"
    "overflow" "debugging.md" "100000 count-down" example "--stack-guard --crash-handler -o overflow" build
    code 0 assert=
    "overflow" "" exe
    code 139 assert=
    # (the depth at the fault depends on where the guard page falls in the
    # stack's first page: the tutorial's is a little over 8192)
    err "debugging.md" "100000 count-down" 1 shown "data stack: " shows
    err "\ndata stack: 82" assert-contains
end

test "debugging: --check-rstack"
    "returns" "debugging.md" "word has-zero?" example "-o returns" build
    "returns" "" exe
    out "1\n" assert-str=
    "returns" "debugging.md" "word has-zero?" example "--check-rstack -o returns" build
    keep-compiler-output
    "returns" "" exe
    compiled transcript str_cat "debugging.md" "word has-zero?" 1 shown "" shows
end

test "debugging: the crash report"
    "crash" "debugging.md" "word sum-list" example "-o crash" build
    "crash" "" exe
    code 139 assert=
    out "small: 6\n" assert-str=
    "crash" "debugging.md" "word sum-list" example "--crash-handler -o crash" build
    "crash" "" exe
    transcript "debugging.md" "word sum-list" 1 shown "" shows
end

test "debugging: --leak-check"
    "/etc/hostname" is_file? not if "the example reads /etc/hostname" skip-test end
    "leaky" "debugging.md" "word scratch 4096 alloc end" example "--leak-check" build
    # (the address of the mapping is left out)
    transcript "debugging.md" "word scratch 4096 alloc end" 1 shown "bytes at 0x" shows
    err "4096 bytes at 0x" assert-contains
    err "still mapped, mapped in mmap <- alloc <- scratch <- main" assert-contains
end

test "debugging: --ir-report, --dump-ir and --o3-fallbacks"
    "ir" "debugging.md" "word raw-write" example "-O3 --ir-report -o ir" build
    code 0 assert=
    out+err "debugging.md" "word raw-write" 1 shown "" shows
    "ir" "debugging.md" "word raw-write" example "-O3 --dump-ir -o ir" build
    out+err "debugging.md" "word raw-write" 2 shown "" shows
    "ir" "debugging.md" "word raw-write" example "-O3 --o3-fallbacks -o ir" build
    err "debugging.md" "word raw-write" 3 shown "" shows
end

# ---------------------------------------------------------------------------
#  embedding.md
# ---------------------------------------------------------------------------

#with-libl2s [*, args | args_len] -> [*, addr | len]
# The arguments (l2s links the library an eval.sl program needs itself).
word with-libl2s end

test "embedding: a host program calling eval_env"
    lib-a "the target's eval library (tools/build_l2_lib.sh, tools/build_libl2s.sh)" require
    "host" "embedding.md" "extern eval_env 3 0" example
    "-o host -l " lib-a str_cat " -lc" str_cat build
    code 0 assert=
    "host" "" exe
    code 0 assert=
    out "100\n1\n" assert-str=
    err "nosuchword" assert-contains
end

test "embedding: eval.sl"
    "build/libl2s.a" root-path "l2s's library (tools/build_libl2s.sh)" require
    "evals" "embedding.md" "\"1 2 +\" eval" example "-o evals" with-libl2s build
    code 0 assert=
    "evals" "" exe
    code 0 assert=
    out "3\n100\n0\n" assert-str=
end

test "embedding: l2build.sl"
    "build/libl2s.so" root-path "l2s's shared library (tools/build_libl2s.sh)" require
    "builds" "embedding.md" "import l2build.sl" example "-o builds" build
    code 0 assert=
    "builds" "" exe
    code 0 assert=
    out "1\n2: unknown word 'oops'\n" assert-str=
end

test "embedding: eval-file and compile-word"
    "build/libl2s.a" root-path "l2s's library (tools/build_libl2s.sh)" require
    # (rules.sl is the first text the tutorial shows after the example)
    "rules.sl" "embedding.md" "word tax 3 * 100 / end" 1 shown write-scratch 2drop
    "prices" "embedding.md" "word tax 3 * 100 / end" example "--source-embed -o prices" with-libl2s build
    code 0 assert=
    "prices" "" exe
    code 0 assert=
    out "embedding.md" "word tax 3 * 100 / end" 2 shown assert-str=
    # (without --source-embed, the program's own tax is unknown to eval)
    "prices" "embedding.md" "word tax 3 * 100 / end" example "-o prices" with-libl2s build
    "prices" "" exe
    out "140\n" assert-starts-with
    out "206" assert-not-contains
end

# ---------------------------------------------------------------------------
#  testing.md
# ---------------------------------------------------------------------------

#run-test-file [*, name, name_len, marker, marker_len, args | args_len] -> [*]
# Builds testing.md's example holding the marker as NAME.sl and runs it
# with the arguments, in the scratch directory.
word run-test-file
    let n nn m mn a an in
        n nn "testing.md" m mn example "-o " n nn str_cat build
        code 0 assert=
        n nn a an exe
    end
end

test "testing: a first test file"
    "double_test" "doubles zero" "" run-test-file
    code 0 assert=
    out "..\n2 passed in " assert-starts-with
end

test "testing: failed checks"
    "sum_test" "hello warld" "" run-test-file
    code 1 assert=
    # (the summary's time is left out)
    out "testing.md" "hello warld" 1 shown " in " shows
    out "0 passed, 2 failed in " assert-contains
end

test "testing: output, exits and crashes"
    "out_test" "captures what it wrote" "-v" run-test-file
    code 0 assert=
    out "3 passed" assert-contains
end

test "testing: a suite with fixtures"
    "suite_test" "suite \"buffers\"" "-v" run-test-file
    code 0 assert=
    out "buffers/appends" assert-contains
    out "buffers/starts empty" assert-contains
    out "2 passed" assert-contains
end

test "testing: test-each and properties"
    "rows_test" "test-each \"lengths\"" "-v" run-test-file
    code 0 assert=
    out "doubles (-3 -6)" assert-contains
    out "5 passed" assert-contains
    "props_test" "property \"short strings stay short\"" "" run-test-file
    code 0 assert=
    out "2 passed" assert-contains
end

test "testing: a worked example"
    "wc_test" "suite \"count-words\"" "--no-timing" run-test-file
    code 1 assert=
    # (the properties' seed is left out)
    out "testing.md" "suite \"count-words\"" 1 shown "(seed " shows
    out "5 passed, 1 failed (seed " assert-contains
end

test "testing: modifiers"
    "mod_test" "@todo \"the progress bar" "" run-test-file
    code 0 assert=
    out "sxt.\n" assert-starts-with
end

test "testing: a program with its own main"
    "main_test" "\"setting up\" puts" "" run-test-file
    code 0 assert=
    out "setting up\n." assert-starts-with
    out "1 passed" assert-contains
end
