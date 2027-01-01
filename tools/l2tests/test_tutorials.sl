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
# "exercises" checks those of each page (tools/learn/lessons.sl says how one is
# written) with `l2 learn --verify`: each has its task, two hints and more,
# its start fails and its solution passes; from control_flow on one of a page
# has only the effect of the word to write.
#
# "projects" does both for the pages of docs/projects; the last step's program
# has the definitions of examples/NAME.sl (`--verify` compares them).
#
# "parts" checks that each block marked "docs:skip-check (a part of FILE)"
# is text of that file.
#
#   selfhost/l2s tools/l2tests/test_tutorials.sl -o build/l2tests/test_tutorials
#   build/l2tests/test_tutorials

import ./tools_support.sl
import lang/short_circuit.sl

# ---------------------------------------------------------------------------
#  The documents
# ---------------------------------------------------------------------------

# The text of docs/tutorials/NAME (the test fails when it cannot be read).
[*, name:ptr | name_len:int] -> [*, addr:ptr | len:int]
word doc
    "docs/tutorials/" 2swap str_cat root-path file_read if
        2drop "cannot read a tutorial" fail-test "" ret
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
    field kind
    field tag ptr       # a fence's language, or the note
    field tag_len
    field text ptr      # a fence's text
    field text_len
end

[*, tag:ptr, tag_len:int, text:ptr, text_len:int | kind:int] -> [* | piece:ptr]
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

[* | piece:Piece] -> [*, addr:ptr | len:int]
word tag-of dup Piece.tag@ swap Piece.tag_len@ end

[* | piece:Piece] -> [*, addr:ptr | len:int]
word text-of dup Piece.text@ swap Piece.text_len@ end

# The tutorial's pieces, in order.
[*, text:ptr | text_len:int] -> [* | da:ptr]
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

# The rest of the note "NAME: ..." (or "NAME") when the piece i is one.
[*, da:ptr, i:int, name:ptr | name_len:int] -> [*, addr:ptr|0, len:int | found:int]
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

# Whether the piece i is a fenced block in the language.
[*, da:ptr, i:int, lang:ptr | lang_len:int] -> [* | bool]
word fence?
    let da i lang:str in
        i da da_len >= if 0 ret end
        da i da_get
        let p in p Piece.kind@ K_FENCE == and-if p tag-of lang streq end end
    end
end

# The text's lines but those holding one of the substrings (separated by
# " | "; none when empty).
[*, text:ptr, text_len:int, varies:ptr | varies_len:int] -> [*, addr:ptr | len:int]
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

global g_mux_dir            # where the servers of `l2 mux` have their sockets, for "mux"
global g_mux_dir_len

# Makes the scratch directory a reader's: examples/, bindings/, build/, and l2
# and l2s.
[*] -> [*]
word tutorial-dir
    "/bin/sh" cmd_new scratch cmd_cwd "-c" cmd_arg
    "mkdir -p bin cache && ln -sfn '" root str_cat "/examples' examples && ln -sfn '" str_cat
    root str_cat "/bindings' bindings && ln -sfn '" str_cat root str_cat "/build' build && ln -sfn '" str_cat
    compiler-path str_cat "' bin/l2s && ln -sfn '" str_cat root str_cat "/l2' bin/l2" str_cat cmd_arg run
    code 0 assert=
end

# Runs the text as a shell script in the scratch directory: out is what it
# prints (stderr too), code its status.
[*, addr:ptr | len:int] -> [*]
word commands
    let text:str in
        "/bin/sh" cmd_new scratch cmd_cwd "-c" cmd_arg "exec 2>&1\n" text str_cat cmd_arg
        "PATH" scratch "/bin:" str_cat "PATH" getenv drop str_cat cmd_env
        "L2_COMPILER" compiler-path cmd_env
        "XDG_CACHE_HOME" "cache" scratch-path cmd_env
        "L2_CACHE_DIR" "cache/l2" scratch-path cmd_env
        g_mux_dir_len @ if "L2MUX_TMPDIR" g_mux_dir @ g_mux_dir_len @ cmd_env end
        run
    end
end

# The tutorial's files written and its commands run (see the top).
[*, name:ptr | name_len:int] -> [*]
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
                            # (`l2 reduce` says so in a container, where it cannot run)
                            out "a user namespace with its own mounts is refused" contains? if continue end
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

# Each block marked as a part of a file is text of the file.
[*, name:ptr | name_len:int] -> [*]
word check-parts
    doc pieces
    let da in
        da da_len for i in
            da i da_get text-of
            let text:str in
                text "# docs:skip-check (a part of " starts_with? not if continue end
                text 10 str_cut drop
                let first:str rest:str in
                    first drop 29 + first.len 30 - root-path file_read if first fail-test end
                    rest rtrim assert-contains
                end
            end
        end
    end
end

test-each "transcripts"
    ( "getting_started.md" ) ( "data.md" ) ( "control_flow.md" ) ( "mending.md" ) ( "memory.md" ) ( "strings.md" ) ( "containers.md" ) ( "errors.md" ) ( "files.md" ) ( "database.md" ) ( "systems.md" ) ( "networking.md" ) ( "threads.md" ) ( "kinds.md" ) ( "structs.md" ) ( "macros.md" ) ( "ct_dsl.md" ) ( "calling_c.md" ) ( "testing.md" ) ( "debugging.md" ) ( "build.md" ) ( "modifiers_and_plugins.md" ) ( "performance.md" ) ( "terminal_app.md" ) ( "c_library.md" )
    run-transcripts
end

test-each "parts"
    ( "getting_started.md" ) ( "data.md" ) ( "control_flow.md" ) ( "mending.md" ) ( "memory.md" ) ( "strings.md" ) ( "containers.md" ) ( "errors.md" ) ( "files.md" ) ( "database.md" ) ( "systems.md" ) ( "networking.md" ) ( "threads.md" ) ( "kinds.md" ) ( "structs.md" ) ( "macros.md" ) ( "ct_dsl.md" ) ( "calling_c.md" ) ( "testing.md" ) ( "debugging.md" ) ( "build.md" ) ( "modifiers_and_plugins.md" ) ( "performance.md" ) ( "terminal_app.md" ) ( "c_library.md" ) ( "mux.md" )
    check-parts
end

global g_learn_tool         # tools/learn/main.sl as this test built it (a path), or 0

# `l2 learn --verify` of the page finds nothing wrong.
[*, page:ptr | len:int] -> [*]
word verify-page
    let page:str in
        g_learn_tool "l2learn" _sup_tool dup strlen cmd_new "--verify" cmd_arg page cmd_arg
        "--compiler" cmd_arg compiler-path cmd_arg "--docs" cmd_arg "docs" root-path cmd_arg "XDG_DATA_HOME" "data" scratch-path cmd_env run
        code 0 != if report fail-test end
    end
end

test-each "projects"
    ( "wordfreq" ) ( "state_machine" ) ( "mandelbrot" ) ( "game_of_life" ) ( "minigrep" ) ( "calc" ) ( "bf" )
    ( "json_query" ) ( "snake" ) ( "kvstore" ) ( "primes" ) ( "grammars" ) ( "mapped_dict" ) ( "http_server" )
    let name:str in
        name verify-page
        "../projects/" name str_cat ".md" str_cat run-transcripts
        "examples/" name str_cat ".sl" str_cat root-path file_read 0 assert=
        let example:str in example "docs/projects/" name str_cat ".md builds" str_cat assert-contains end
    end
end

test-each "exercises"
    ( "getting_started" ) ( "control_flow" ) ( "mending" ) ( "strings" ) ( "memory" ) ( "structs" ) ( "containers" ) ( "errors" )
    ( "kinds" ) ( "data" ) ( "files" ) ( "database" ) ( "threads" ) ( "systems" ) ( "networking" ) ( "terminal_app" ) ( "mux" ) ( "testing" )
    ( "debugging" ) ( "performance" ) ( "build" ) ( "calling_c" ) ( "c_library" ) ( "embedding" )
    ( "macros" ) ( "ct_dsl" ) ( "modifiers_and_plugins" )
    let page:str in
        page verify-page
        # (in one of them a word is written from nothing: its effect, or a macro's comment, is the start's last line)
        page "getting_started" streq "docs/tutorials/" page str_cat ".md" str_cat root-path file_read ignore "```l2 start\n" split
        let first starts in
            starts strlist_len 1 - for i in
                starts i 1 + strlist_get "```" index_of let k in starts i 1 + strlist_get drop k rtrim end
                let start:str in start "\n" last_index_of let at in start "\n[*" last_index_of at == start "\n#" last_index_of at == or if 1 first! end end end
            end
            first assert-true
        end
    end
end

test "mux"
    # (a socket's path has a limit; the server ends, whatever happened)
    "l2t" mkdtemp 0 assert= g_mux_dir_len! g_mux_dir!
    defer "l2 mux -L demo kill-server; rm -rf \"$L2MUX_TMPDIR\"" commands end
    "mux.md" run-transcripts
end

# ---------------------------------------------------------------------------
#  embedding.md
# ---------------------------------------------------------------------------

test "embedding"
    "build/libl2.so" root-path "libl2 (./build.sh libs)" require
    "build/libl2s.a" root-path "l2s's library (./build.sh libs)" require
    "embedding.md" run-transcripts
end
