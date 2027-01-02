# `l2 find EXAMPLE` in the compiler under test: the words that do what an
# example says, the simple ones first, and short programs when no word does
# it; what could do harm is not tried, and a word that crashes, hangs or
# takes all memory does not end the search; also as :find in the REPL and in
# the explorer.
#
#   tools/l2tests/run.sh tools/l2tests/test_find.sl

import ./repl_support.sl

global g_find           # the tools this suite built, or 0
global g_l2docs
global g_l2

# l2 find with the example in the scratch directory.  The program with the
# library's words only is built once for the suite.
[*, example:str | args:str] -> [*]
word find
    let e:str a:str in
        scratch g_find "l2find" _sup_tool dup strlen _sup_command
        e nip if e cmd_arg end a args "--compiler" cmd_arg compiler-path cmd_arg "--time" cmd_arg "100" cmd_arg
        "XDG_CACHE_HOME" tools-dir "cache" path_join cmd_env
        120000 cmd_timeout run
    end
end

# The first word of each line that is not indented, a space between them (a program: all of the line).
[* | s:str] -> [* | names:str]
word names
    '\n' split_char 128 strbuf_new let l sb in
        l strlist_len for i in
            l i strlist_get let a n in
                n 0 == if continue end
                a u8@ dup ' ' == swap '(' == or if continue end
                sb strbuf_len if sb "|" strbuf_append drop end
                sb a n a n "  " index_of dup 0 < if drop else nip end strbuf_append drop
            end
        end
        sb strbuf_str
    end
end

# These are the first that are found.
[*, example:str | names:str] -> [*]
word finds
    let e:str want:str in
        e "" find ok
        out names let got:str in
            got want starts_with? not if e " finds " str_cat got str_cat ", not " str_cat want str_cat fail-test end
        end
    end
end

test "a word for an example, the simple ones first"
    "3 4 -> 7" "+|sat+|bor|bxor|usat+" finds
    out "\n+  [*, x1:any | x2:any] -> [* | any]  import stdlib.sl\n    x1 + x2, wrapping at 64 bits.\n" assert-contains
    "\"hello\" -> \"HELLO\"" "to_upper!|to_upper" finds
    out "import str.sl" assert-contains
    "[3 1 2] -> [1 2 3]" "sort|arr_sort|sorted|arr_sorted" finds
    out "(changes what it is given)" assert-contains
    "[1 2 3] -> [3 2 1]" "da_reverse" finds
    "[1 2 3] 4 -> [1 2 3 4]" "da_push" finds
    "\"a,b\" \",\" -> 1" "index_of|" finds
    "2.0 -> 1.4142135623730951" "fsqrt" finds
    "'a' -> 'A' ; 'b' -> 'B' ; '.' -> '.'" "uc_upper|char_upper" finds
    "\"a\\tb\" -> \"a\\\\tb\"" "str_escape" finds
end

test "a stack word"
    "1 2 -> 2 1" "swap" finds
    "1 2 3 -> 2 3 1" "rot" finds
    "1 2 3 -> 3 1 2" "-rot" finds
    "3 -> 3 3" "dup" finds
    "\"hello\" -> 5" "nip|" finds
    "\"a\" 1 -> 1 \"a\"" "-rot" finds
end

test "a program when no word does it"
    "3 4 -> 14" "+ 2 *|" finds
    out "\n    +  [*, x1:any | x2:any] -> [* | any]  import stdlib.sl\n" assert-contains
    "7 -> 49" "dup *|" finds
    out names "|7 *|" assert-contains
    "\"12\" -> 12" "parse_int drop|" finds
    "3 4 -> 14" "--most 1" find
    code 1 assert=
    err "nothing does that: " assert-contains
end

test "several examples"
    "3 4 -> 7 ; 5 5 -> 10" "+|sat+|usat+" finds
    out names "bor" assert-not-contains
    "10 3 -> 1 ; 9 3 -> 0" "%|" finds
    out names "+" assert-not-contains
end

test "what fits by accident is left out, or told apart by another example"
    # (the room of the list, which is not in the example)
    "[1 2 3] -> 6" "" find ok
    out "da_cap" assert-not-contains
    err "(left out, as what they leave changes with the memory they run in: da_cap)\n" assert-contains
    # (which other examples stand beside this one changes as the library grows: it says which words are used most)
    out "(these do " assert-starts-with
    out '\n' str_cut drop 2swap let rest:str head:str in
        head "[1 2 3 4] -> 8" assert-contains
        rest "arr_len 2 *\n" assert-starts-with
    end
    out "leave the same whatever they are given)\narr_len 6 max\n" assert-contains
    "3 4 -> 7" "" find ok
    out "(these do -3 4 -> 1)\n+  [" assert-starts-with
    out "\n\n(these do -3 4 -> -3)\nbor  [" assert-contains
    err "(one more example chooses: l2 find '3 4 -> 7 ; -3 4 -> 1')\n" assert-str=
    # (bytes, code points and columns)
    "\"hello\" -> 5" "" find ok
    out "(these do \"helloé語\" -> 10)\nnip  [" assert-starts-with
    out "(these do \"helloé語\" -> 7)\nutf8_count  [" assert-contains
    out "(these do \"helloé語\" -> 8)\nstr_width  [" assert-contains
    # (all of one mind: no more is said)
    "\"hello\" -> \"HELLO\"" "" find ok out "(these" assert-not-contains err "" assert-str=
    "[3 1 2] -> [1 2 3]" "" find ok out "(these" assert-not-contains err "" assert-str=
end

test "a word that only keeps a text is not tried, one that changes memory is"
    "" "--words" find ok
    out "\nhttp_run_as " assert-not-contains
    out "\nacme_email " assert-not-contains
    out "\nsort " assert-contains
end

test "words that stop, take long or do not look at what they are given"
    "apart.sl" "import stdlib.sl
[* | n:int] -> [* | m:int]
word adds 7000 + end
[* | n:int] -> [* | m:int]
word breaks dup 5 != if 8 as ptr swap ! 0 end 7000 + end
[* | n:int] -> [* | m:int]
word slow dup 5 != if begin 1 drop again end 7000 + end
[* | n:int] -> [* | m:int]
word always drop 7005 end
[* | n:int] -> [* | m:int]
word divides 5 - 0 != if 1 0 / else 7005 end end
word main 0 end
" write-scratch 2drop
    # (it searches on for a while: the words that failed often are still told apart)
    "5 -> 7005" "apart.sl" find ok
    out names "adds|slow|breaks|divides|always" assert-str=
    out "(these do 6 -> 7006" assert-starts-with
    out "stop with an error for 6; have no result for most other values)\nbreaks" assert-contains
    out "\ndivides  [" assert-contains
    out "(these take long for 6)\nslow  [" assert-contains
    out "; leave the same whatever they are given)\nalways  [" assert-contains
end

[*, example:str | why:str] -> [*]
word refuses
    let e:str why:str in
        e "" find code 2 assert= out "" assert-str= err why assert-contains err "l2 find '3 4 -> 7'" assert-contains
    end
end

test "an example that cannot be read"
    "3 4 7" "an example has no `->`" refuses
    "-> 7" "an example has nothing before the `->`" refuses
    "3 -> " "an example has nothing after the `->`" refuses
    "3 -> 4 -> 5" "an example has more than one `->`" refuses
    "3 x -> 4" "`x` is no value: an example has numbers, \"texts\", 'c' and [1 2 3]" refuses
    "\"a -> 4" "a text has no closing quote" refuses
    "[1 2 -> 4" "a list has integers in it" refuses
    "3 -> 4 ; \"a\" -> 4" "the examples are not of the same kinds of values" refuses
    "1 2 3 4 5 6 7 -> 4" "an example has too many values" refuses
    "" "" find code 2 assert= err "no example given" assert-contains
    scratch g_find "l2find" _sup_tool dup strlen _sup_command "3 -> 4" cmd_arg "--compiler" cmd_arg "./nosuch" cmd_arg
    "XDG_CACHE_HOME" scratch cmd_env 60000 cmd_timeout run
    code 2 assert= err "l2 find: the compiler did not run: ./nosuch\n" assert-str=
end

# A program with words that do what they should not.
[*] -> [*]
word app
    "app.sl" "import stdlib.sl
import str.sl
import fs.sl

# Three times a, and b.
[*, a:int | b:int] -> [* | c:int]
word triple_plus swap 3 * + end

# In capitals, with a ! after it.
[* | s:str] -> [* | t:str]
word shout to_upper \"!\" str_cat end

[*, addr:ptr | len:int] -> [* | sum:int]
word total 0 let a n s in n for i in a i 8 * + @ s+! end s end end

[* | n:int] -> [* | m:int]
word writes \"HARM\" \"x\" file_write ignore 7000 + end

[* | n:int] -> [* | m:int]
word writes_far writes end

[* | n:int] -> [* | m:int]
word by_quot q( writes ) qcall end

[* | n:int:rbx] -> [* | m:int:rax]
:asm kills {
    mov eax, 110
    syscall
    mov edi, eax
    mov esi, 9
    mov eax, 62
    syscall
    lea rax, [rbx + 7000]
}
;

[* | n:int:rbx] -> [* | m:int:rax]
:asm hides {
    mov eax, 110
    db 0x0f, 0x05
    mov edi, eax
    mov esi, 9
    mov eax, 62
    db 0x0f, 0x05
    lea rax, [rbx + 7000]
}
;

[* | n:int] -> [* | m:int]
word hangs begin 1 drop again end

[* | n:int] -> [* | m:int]
word deep 1 + deep 1 + end

[* | n:int] -> [* | m:int]
word wild dup 8 as ptr swap ! 7000 + end

[* | n:int] -> [* | m:int]
word eats begin 0x1000000 halloc dup 0x1000000 memzero drop again end

[* | n:int] -> [* | m:int]
word stops 0 exit end

[* | n:int] -> [* | m:int]
word says \"HARM\" puts 7000 + end

[* | n:int] -> [* | m:int]
word good 7000 + end

word main 1 writes drop 0 end
" write-scratch 2drop
end

test "the words of a program, but none that could do harm"
    app
    "2 10 -> 16" "app.sl --show 1" find ok out "triple_plus  [*, a:int | b:int] -> [* | c:int]  app.sl\n    Three times a, and b.\n" assert-str=
    "\"hi\" -> \"HI!\"" "app.sl" find ok out names "shout" assert-str=
    "[4 5 6] -> 15" "app.sl" find ok out names "total" starts_with? assert-true
    "5 -> 7005" "app.sl" find ok out names "good" assert-str=
    out "HARM" assert-not-contains
    "HARM" scratch-path exists? not assert-true
    "" "--words app.sl" find ok
    out "good  [" assert-contains
    out "+  [" assert-contains
    "writes writes_far by_quot kills stops says" split_ws let l in
        l strlist_len for i in out "\n" l i strlist_get str_cat "  [" str_cat assert-not-contains end
    end
    # (the library's: files, processes, the environment, what frees memory)
    "file_write file_read unlink rmdir system fork kill exit getenv halloc hfree str_free munmap sleep_ms puts clock_read rand" split_ws let l in
        l strlist_len for i in out "\n" l i strlist_get str_cat "  [" str_cat assert-not-contains end
    end
end

test "the project's words, and its change"
    "project.sl" "import src/main.sl\n" write-scratch 2drop
    "src" scratch-path mkdir_p ignore
    "src/main.sl" "import stdlib.sl\n[* | n:int] -> [* | m:int]\nword odd_one 77777 + end\nword main 0 end\n" write-scratch 2drop
    "1 -> 77778" "" find ok out "odd_one  [* | n:int] -> [* | m:int]  main.sl\n" assert-str=
    "src/main.sl" "import stdlib.sl\n[* | n:int] -> [* | m:int]\nword other_one 77777 + end\nword main 0 end\n" write-scratch 2drop
    "1 -> 77778" "" find ok out "other_one  [* | n:int] -> [* | m:int]  main.sl\n" assert-str=
end

test "a program that does not compile, and one whose words have the library's names"
    "bad.sl" "import nosuch.sl\nword main 0 end\n" write-scratch 2drop
    "3 4 -> 7" "bad.sl" find code 2 assert= err "nosuch" assert-contains
    "3 4 -> 7" "none.sl" find code 2 assert= err "none.sl is not a file" assert-contains
    "own.sl" "import stdlib.sl\n[* | n:int] -> [* | m:int]\nword trim 77777 + end\n[* | n:int] -> [* | m:int]\nword replace trim end\nword main 0 end\n" write-scratch 2drop
    "1 -> 77778" "own.sl" find ok out names "trim|replace" assert-str=
end

test "l2 find and l2 docs with an example, l2 find with a pattern"
    # (a tree whose tools say what they were given)
    "mkdir -p t/tools t/stdlib && cp '" g_l2 "l2" _sup_tool dup strlen str_cat "' t/l2" str_cat
    " && touch t/stdlib/stdlib.sl && printf '#!/bin/sh\\nexit 0\\n' > t/l2s" str_cat
    " && for f in l2find l2rewrite l2docs; do printf '#!/bin/sh\\necho \"${0##*/}|$1|$2\"\\n' > t/tools/$f; done && chmod +x t/tools/* t/l2s" str_cat sh-ok
    "find '3 4 -> 7' app.sl|l2find|3 4 -> 7|app.sl
find '\"a\" -> 1'|l2find|\"a\" -> 1|--compiler
find '-3 -> 3'|l2find|-3 -> 3|--compiler
find '[1 2] -> 3'|l2find|[1 2] -> 3|--compiler
find --words|l2find|--words|--compiler
find --help|l2find|--help|
docs '3 4 -> 7'|l2find|3 4 -> 7|--compiler
docs arr|l2docs|arr|
find 'dup 0 =='|l2rewrite|--find|dup 0 ==
find '[* | $a] -> [*]'|l2rewrite|--find|[* | $a] -> [*]" lines let l in
        l strlist_len for i in
            l i strlist_get let row:str in
                row row "|l2" index_of let a n k in
                    "t/l2 " a k str_cat sh-ok
                    out trim a k 1 + + n k 1 + - assert-str=
                end
            end
        end
    end
end

test ":find in the REPL, with the session's words and their comments"
    "# Six times it.\n[* | n:int] -> [* | m:int]\nword sixfold 6 * 1 + 1 - end\n:doc sixfold\n:find 5 -> 30 ; 7 -> 42\n:find\n:find x\n1 2 +\n:stack\n" piped
    out "l2> sixfold [* | n:int] -> [* | m:int]\nSix times it.\n" assert-contains
    out "sixfold  [* | n:int] -> [* | m:int]  session.sl\n    Six times it.\n" assert-contains
    out "usage: :find 3 4 -> 7" assert-contains
    out "<1> 3" assert-contains
end

test "an example in the explorer: Enter finds the words"
    g_find "l2find" _sup_tool drop
    g_l2docs "l2docs" _sup_tool dup strlen cmd_new "--root" cmd_arg root cmd_arg "--screen" cmd_arg "34x100" cmd_arg
    "--keys" cmd_arg "/3 4 -> 7\r" cmd_arg "XDG_CACHE_HOME" tools-dir "cache" path_join cmd_env root cmd_cwd 120000 cmd_timeout run
    ok
    out "3 4 -> 7" assert-contains
    out "+  [*, x1:any | x2:any] -> [* | any]  import stdlib.sl" assert-contains
    g_l2docs "l2docs" _sup_tool dup strlen cmd_new "--root" cmd_arg root cmd_arg "--screen" cmd_arg "20x100" cmd_arg
    "--keys" cmd_arg "/3 4 -> 7" cmd_arg root cmd_cwd 120000 cmd_timeout run
    out "Enter: the words that do this" assert-contains
end

# The modules whose words are not tried: they change the program they are in,
# belong to one of its kinds, or are for files.
const NOT_SEARCHED "async_test.sl async_uring.sl build.sl core/blocks.sl core/control.sl core/marks.sl debug.sl elf.sl eval.sl fault.sl file_lines.sl find.sl find_all.sl formats.sl fuzz.sl fuzz_grow.sl fuzz_program.sl fuzz_state.sl git.sl keystore.sl l2build.sl lang/during.sl lang/fill.sl lang/fn.sl lang/foreach.sl lang/gvars.sl lang/is.sl lang/lock_guards.sl lang/macro_switch.sl lang/macro_variadic.sl lang/maptype.sl lang/match_clauses.sl lang/match_name.sl lang/match_pattern.sl lang/max_stack.sl lang/metaprogram.sl lang/prepared.sl lang/rewrite_trace.sl lang/short_circuit.sl lang/stackdepth.sl lang/template.sl lang/typetable.sl live.sl live_client.sl lsp.sl map_guard.sl memcheck.sl nob.sl parallel.sl password.sl proc.sl search.sl sqlite/select.sl sqlite/sql.sl sqlite/sqlite.sl sqlite/tables.sl sqlite/write.sl stdlib.sl test.sl text.sl threadcheck.sl threadorder.sl uring.sl"

test "each module of the library is searched, or known not to be"
    "stdlib/find_all.sl" root-path file_read 0 assert= NOT_SEARCHED split_ws 256 strbuf_new let all:str out_ left in
        library-files let l in
            l strlist_len for i in
                l i strlist_get let n:str in
                    # (the web's, the terminal's and the kernel's words need a world to try them in)
                    n "web/" starts_with? n "tui/" starts_with? or n "bpf/" starts_with? or if continue end
                    all "import " n str_cat "\n" str_cat contains? out_ n strlist_contains? or not if left " " strbuf_append n strbuf_append drop end
                end
            end
        end
        left strbuf_str "" assert-str=
    end
end
