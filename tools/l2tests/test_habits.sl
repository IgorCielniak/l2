# What the messages say of the words of Forth and C, of a `for` without a
# counter, of NAME@, and of names that are nearly right
# (selfhost/l2s_habits.sl): the help, and the fix they carry.
import stdlib.sl
import ./support.sl
import fs.sl
import json.sl
import arr.sl
import ../../selfhost/l2s_habit_names.sl

global g_text               # the program
global g_text_n

# The program checked: `out` its messages, a line each.
[*, text:str | options:str] -> [*]
word check-with
    let t n o on in
        t g_text! n g_text_n!
        "p.sl" t n write-scratch 2drop
        scratch l2s-in "p.sl --check --no-cache --diagnostics-format json" args o on args run
    end
end

[* | text:str] -> [*]
word check "" check-with end

# The first error of the messages.
[*] -> [* | record:ptr]
word first-error
    out+err 10 split_char let ls in
        ls strlist_len for i in
            ls i strlist_get let a n in
                a n "{\"severity\":\"error\"" starts_with? if a n json_parse ret end
            end
        end
    end
    0
end

# Where in the program that is (the texts here are ASCII).
[*, line:int | col:int] -> [* | at:int]
word place-of
    let line col in
        0 while line 1 > do
            dup g_text @ + u8@ 10 == if -1 line+! end 1 +
        end
        col + 1 -
    end
end

[* | fix:ptr] -> [* | at:int]
word fix-at let f in f "line" json_get json_int f "column" json_get json_int place-of end end

# The program with the fixes of the first error made (those that are certain, or
# all).
[* | sure:bool] -> [* | text:str]
word fixed
    first-error "fixes" json_get 0 strbuf_new let sure fx sb in
        # (from the start on; of two at a place the first first)
        0 begin
            0 0 let from best at in
                fx json_len for i in
                    fx i json_at let f in
                        f "certain" json_get dup if json_bool end sure not or if
                            f "taken" json_get 0 == best 0 == f fix-at at < or and if f best! f fix-at at! end
                        end
                    end
                end
                best 0 == if from break end
                best "taken" 1 json_new_int json_set drop
                sb g_text @ from + at from - strbuf_append best "replacement" json_get json_str strbuf_append drop
                at best "length" json_get json_int +
            end
        again
        sb g_text @ 2 pick + g_text_n @ 3 pick - strbuf_append drop drop
        sb strbuf_str
    end
end

# The first error's helps are the one, and the program's own fix is certain or
# there is none.
[*, text:str | help:str] -> [*]
word says
    let t n h m in
        t n check
        first-error "helps" json_get let hs in
            hs json_len 1 assert=
            hs 0 json_at json_str h m assert-str=
        end
    end
end

# ... and with its certain fixes made the program is the other, which is right.
[*, text:str, help:str | right:str] -> [*]
word becomes
    let t n h m r k in
        t n h m says
        1 fixed r k assert-str=
        r k check code 0 assert=
    end
end

# The fix is given, but not as certain.
[*, text:str, help:str | right:str] -> [*]
word guesses
    let t n h m r k in
        t n h m says
        1 fixed t n assert-str=
        0 fixed r k assert-str=
    end
end

[* | code:str] -> [* | text:str]
word in-main "import stdlib.sl\nword main " 2swap str_cat " 0 end\n" str_cat end

# The code in main; the help is "write `RIGHT`" of the one word that differs.
[*, code:str | right:str] -> [*]
word main-becomes
    let a n b m in
        a n in-main check
        1 fixed b m in-main assert-str=
        b m in-main check code 0 assert=
    end
end

test "i, j and k in a `for` without a counter"
    "3 for i puti end" in-main "the `for` at 2:13 has no counter: write `for i in`" "3 for i in i puti end" in-main becomes
    "2 for x in 3 for i j + puti end end" in-main check
    first-error "helps" json_get 0 json_at json_str "the `for` at 2:24 has no counter: write `for i in`" assert-str=
    "2 for 3 for i in j puti i drop end end" in-main "the `for` at 2:13 has no counter: write `for j in`"
    "2 for j in 3 for i in j puti i drop end end" in-main becomes
    # (no `for` there, or all have names: nothing to say of one)
    "i puti" in-main check out+err "has no counter" assert-not-contains
    "2 for x in x i + puti end" in-main check out+err "has no counter" assert-not-contains
    # (compile-time code)
    "import stdlib.sl\nword f 3 for i drop end end compile-only\ncompile-time f\nword main 0 end\n"
    "the `for` at 2:10 has no counter: write `for i in`" says
end

test "comparisons and operators"
    "3 4 = puti" "3 4 == puti" main-becomes
    "3 4 <> puti" "3 4 != puti" main-becomes
    "3 4 /= puti" "3 4 != puti" main-becomes
    "3 4 && drop" "3 4 and drop" main-becomes
    "3 4 || puti" "3 4 or puti" main-becomes
    "8 1 >> puti" "8 1 shr puti" main-becomes
    "8 1 << puti" "8 1 shl puti" main-becomes
    "3 4 & puti" "3 4 band puti" main-becomes
    "3 4 | puti" "3 4 bor puti" main-becomes
    "3 4 ^ puti" "3 4 bxor puti" main-becomes
    "3 ~ puti" "3 bnot puti" main-becomes
    "3 0= puti" "3 0 == puti" main-becomes
    "3 0< puti" "3 0 < puti" main-becomes
    "3 1+ puti" "3 1 + puti" main-becomes
    "3 1- puti" "3 1 - puti" main-becomes
    "3 2* puti" "3 2 * puti" main-becomes
    "7 3 mod puti" "7 3 % puti" main-becomes
    "3 negate puti" "3 neg puti" main-becomes
    "3 puti 0 return" "3 puti 0 ret" main-becomes
    "3 4 = puti" in-main "`==` compares two values; a local or a global is set with its name and a `!`: `5 n!`" says
end

test "words that write"
    "3 . cr" in-main "`puti` writes a number, `cr` a new line" "3 puti cr" in-main becomes
    "65 emit" in-main "`putc` writes a character" "65 putc" in-main becomes
    "\"a\" type" in-main "`write_buf` writes a text" "\"a\" write_buf" in-main becomes
    "\"a\" print" in-main "`\"text\" puts` writes a text and ends the line, `5 puti cr` a number" says
    ".\" hello\" cr" in-main "write `\"hello\" write_buf`" "\"hello\" write_buf cr" in-main becomes
end

test "`then` and the others, where they stand"
    "1 if 2 puti then" in-main "an `if` ends with `end`" "1 if 2 puti end" in-main becomes
    first-error 0 assert=
    "1 if 2 else 3 then puti" in-main "an `if` ends with `end`" "1 if 2 else 3 end puti" in-main becomes
    "import stdlib.sl\nword f 1 if 2 puti then end\nword g 3 then end\nword main f g 0 end\n" "an `if` ends with `end`" says
    first-error "line" json_get json_int 2 assert=
    first-error "message" json_get json_str "unknown word 'then'" assert-str=
    "3 begin dup while 1 - repeat drop" in-main "`begin ... while ... repeat` is `while CONDITION do ... end`" says
    "3 begin 1 - dup 0 == until drop" in-main "a `begin` loop ends with `again`, and `if break end` leaves it" says
    "10 0 do 1 puti loop" in-main "`do` follows a `while`; a loop that counts is `N for i in ... end`" says
end

test "a word, a variable, a constant made as elsewhere"
    "import stdlib.sl\n: sq dup * ;\nword main 3 sq puti 0 end\n" "a word is written `word NAME ... end`"
    "import stdlib.sl\nword sq dup * end\nword main 3 sq puti 0 end\n" becomes
    "import stdlib.sl\nword sq dup * ;\nword main 3 sq puti 0 end\n" "a word ends with `end`"
    "import stdlib.sl\nword sq dup * end\nword main 3 sq puti 0 end\n" becomes
    "import stdlib.sl\nvariable x\nword main 0 end\n" "a variable is written `global NAME`: add `import lang/gvars.sl`"
    "import stdlib.sl\nimport lang/gvars.sl\nglobal x\nword main 0 end\n" becomes
    "import stdlib.sl\nimport lang/gvars.sl\nvariable x\nword main 0 end\n" "write `global`"
    "import stdlib.sl\nimport lang/gvars.sl\nglobal x\nword main 0 end\n" becomes
    "import stdlib.sl\n5 constant five\nword main five puti 0 end\n" "write `const five 5`"
    "import stdlib.sl\nconst five 5\nword main five puti 0 end\n" becomes
    "import stdlib.sl\ncompile-time \"x\" puts\nword main 0 end\n"
    "`compile-time` runs one word: put the code in a word, `word NAME ... end`, and write `compile-time NAME`" says
end

# A program with those names, and what is said of each.
test-each "a name of another language"
    ( "toUpperCase" "`to_upper` gives a new text in upper case, `char_upper` one letter (`import str.sl`)" )
    ( "Math.max" "`max` gives the larger of two numbers" )
    ( "os.path.join" "`path_join` joins two parts of a path (`import fs.sl`)" )
    ( "array_push" "`da_push` puts a value at the end of a growing list: `l 5 da_push l!` (`import dyn_arr.sl`)" )
    ( "unless" "`TEST not if ... end`" )
    let name:str help:str in
        "names.sl" "import stdlib.sl\nword main " name str_cat " 0 end\n" str_cat write-scratch 2drop
        scratch l2s-in "names.sl --no-cache --no-artifact" args run
        code 1 assert=
        err "= help: " help str_cat "\n" str_cat assert-contains
    end
end

# What is said of a whole small program.
test-each "a first program"
    ( "word main 5 puts 0 end" "`puti` writes a number" )
    ( "import fmt.sl\nword main \"x=%d\" 5 printf 0 end" "the text with the % stands last, after its values: `5 \"n=%d\" printf`" )
    ( "word start 0 end" "= help: a program starts at its word `main`" )
    ( "word main \"hello\" strlen puti 0 end" "a text has its length on the stack already: `\"hello\" nip` is 5" )
    ( "import str.sl\nword main \"n=\" 5 str_cat puts 0 end" "a number becomes a text by `int>str` (str.sl)" )
    ( "struct Point field x int end\nword main 8 alloc let p in p.x@ puti end 0 end" "= help: 'p' has no type here, and so no fields: `let p:Point in` makes it a Point" )
    ( "import lang/foreach.sl\nword main foreach x in [ 1 2 ] x puti end 0 end" "(and that stands before it: `xs foreach let x in ... end end`)" )
    let text:str said:str in
        "first.sl" "import stdlib.sl\n" text str_cat "\n" str_cat write-scratch 2drop
        scratch l2s-in "first.sl --no-cache --no-artifact" args run
        code 1 assert=
        err said assert-contains
    end
end

test "the file is not named when it is imported"
    "names.sl" "import stdlib.sl\nimport str.sl\nword main \"a\" lowercase puts 0 end\n" write-scratch 2drop
    scratch l2s-in "names.sl --no-cache --no-artifact" args run
    err "one letter\n" assert-contains
end

# (`assert=` and `foreach` run at compile time: no address.)
# Each word the table names is there, in its file, and no name is in it twice or is a word itself.
test "the table of other languages' names"
    strlist_new strlist_new strlist_new strlist_new let files calls core seen in
        habit-names lines let ls in
            ls strlist_len for i in
                ls i strlist_get let a n in
                    n 0 == if continue end
                    a n "|" split let parts in
                        parts strlist_len 4 assert>=
                        parts 1 strlist_get parts 2 strlist_get let w:str f:str in
                            w nip 0 > and-if w drop u8@ is_digit? not end and-if w is? ["assert=" | "foreach"] not end if
                                f nip if
                                    files f strlist_contains? not if files f strlist_push files! end
                                    calls w strlist_contains? not if calls w strlist_push calls! end
                                elif core w strlist_contains? not if core w strlist_push core! end
                            end
                        end
                        parts 0 strlist_get " " split let ns in
                            ns strlist_len for k in
                                seen ns k strlist_get strlist_contains? if "twice: " ns k strlist_get str_cat fail-test end
                                seen ns k strlist_get strlist_push seen!
                            end
                        end
                    end
                end
            end
        end
        seen strlist_len 700 assert>
        2 for pass in
            pass if core else calls end "import stdlib.sl\n" let ws src:str in
                pass not if files strlist_len for i in src "import " str_cat files i strlist_get str_cat "\n" str_cat src! end end
                src "[*] -> [* | int]\nword main\n" str_cat src!
                ws strlist_len for i in src "    &" str_cat ws i strlist_get str_cat " drop\n" str_cat src! end
                "words.sl" src "    0\nend\n" str_cat write-scratch 2drop
            end
            scratch l2s-in "words.sl --no-cache --no-artifact -W no-kinds" args run
            code 0 assert= err "error" contains? assert-false
        end
    end
end

test "a program as other languages have it"
    "what a program does stands in a word, and it starts in `main`: `word main ... end`" let in_a_word:str in
        "import stdlib.sl\nprint \"hi\"\n" in_a_word says
        "import stdlib.sl\n\"hi\" puts\n" in_a_word says
    end
    "import stdlib.sl\nfn main() { puts(\"hi\") }\n" check
    out+err "got 'puts' (code stands between words: `word main ... end`, `x 0 == if ... end`)" assert-contains
    # (a word before its values)
    "puts \"hi\"" in-main check out+err "'puts' needs 2 values, but only 0 on the stack: values stand before the word that takes them" assert-contains
    "drop" in-main check out+err "'drop' needs 1 value, but only 0 on the stack\"" assert-contains
    "for i in 10 i puti end" in-main check out+err "'main' takes 1 cell that nothing has put there" assert-contains
end

test "an effect after the word's name"
    "import stdlib.sl\nword get [*, a:any | b:any] -> [* | c:any] + end\nword main 1 2 get end\n"
    "an effect stands on the line above the word: `[*, a:int | b:int] -> [* | int]`" says
    "import stdlib.sl\nword get [* | p:any] -> [* | n:int] @ end\nword main 1 get end\n"
    "an effect stands on the line above the word: `[*, a:int | b:int] -> [* | int]`" says
    "import stdlib.sl\nword get [*, a:int | b:int] -> [* | int] + end\nword main 1 2 get end\n"
    "an effect stands on the line above the word: `[*, a:int | b:int] -> [* | int]`" says
    "import stdlib.sl\nword get [* | ptr] -> [* | int] @ end\nword main 1 get end\n"
    "an effect stands on the line above the word: `[*, a:int | b:int] -> [* | int]`" says
    "6 3 | puti" in-main "write `bor`" says
end

test "NAME@, NAME! and NAME+! of what has none"
    "8 alloc let p in p@ puti end" in-main "write `p @`" "8 alloc let p in p @ puti end" in-main becomes
    # (what a word gives may be no address)
    "import stdlib.sl\nword spot 8 alloc end\nword main spot@ puti 0 end\n" "write `spot @`"
    "import stdlib.sl\nword spot 8 alloc end\nword main spot @ puti 0 end\n" guesses
    # (by its effect it leaves a number: there is nothing to read)
    "argc@ puti" in-main "'argc' leaves an int, not an address: write `argc`" "argc puti" in-main guesses
    "import stdlib.sl\nstruct P field x int end\n[*] -> [* | p:P]\nword at 8 alloc as P end\nword main at@ puti 0 end\n" "write `at @`"
    "import stdlib.sl\nstruct P field x int end\n[*] -> [* | p:P]\nword at 8 alloc as P end\nword main at @ puti 0 end\n" guesses
    "import stdlib.sl\nconst size 4\nword main size@ puti 0 end\n" "'size' is a const: write `size`"
    "import stdlib.sl\nconst size 4\nword main size puti 0 end\n" becomes
end

test "a program's own words of these names are its own"
    "import stdlib.sl
word = == end
word then drop end
word i 7 end
word mod % end
word return 1 end
word variable 2 end
inline word . puti cr end
word main 3 4 = . 5 then 2 for i . end 7 3 mod . return . variable . 0 end
" check code 0 assert= out+err "" assert-str=
    scratch l2s-in "p.sl --no-cache -o p" args run code 0 assert=
    "p" scratch-path cmd_new run out "0\n7\n7\n1\n1\n2\n" assert-str=
end

# The forms that `let`, `for` and `foreach` took the place of.
test "with, upto and foreachwith are gone: what to write, wherever they stand"
    "write `let NAMES in ... end`: `NAME` is the value (`NAME @` before), `V NAME!` sets it (`NAME V !` before), `&NAME` is its address; `l2 migrate` rewrites a file"
    "write `N for NAME in ... end`, NAME the index; `l2 migrate` rewrites a file"
    "write `LIST foreach let NAME in ... end end`"
    let with_ withn upto_ upton each_ eachn in
        "5 with n in n @ puti end" in-main with_ withn says
        first-error "column" json_get json_int 13 assert=
        first-error "message" json_get json_str "there is no 'with' any more" assert-str=
        "3 upto puti end" in-main upto_ upton says
        "[ 1 2 ] foreachwith x x @ puti end" in-main each_ eachn says
        # compile-time code and a macro
        "word f 5 with n in n @ drop end end compile-only\nword main 0 end\n" with_ withn says
        "import stdlib.sl\nmacro m 5 with n in n @ puti end ;\nword main m 0 end\n" with_ withn says
    end
end

test "a program's own words with and upto"
    "import stdlib.sl\nword main 1 with 2 upto 0 end\nword with 4 + puti cr end\nword upto 5 + puti cr end\n" check code 0 assert= out+err "" assert-str=
    scratch l2s-in "p.sl --no-cache -o p" args run code 0 assert=
    "p" scratch-path cmd_new run out "5\n7\n" assert-str=
end

test "range without a name"
    "import stdlib.sl\nimport arr.sl\nword main 1 3 range puti end 0 end\n" check
    first-error "message" json_get json_str "'range' needs a name for its index: `lo hi range NAME in ... end`" assert-contains
end

test "an import that is not found: the nearest file, where it stands"
    "import jsn.sl\nword main 0 end\n" "did you mean 'json.sl'?" "import json.sl\nword main 0 end\n" guesses
    first-error "column" json_get json_int 8 assert=
    "import stdlb.sl\nword main 3 puti 0 end\n" "did you mean 'stdlib.sl'?" "import stdlib.sl\nword main 3 puti 0 end\n" becomes
    # (a file of the program's own; the directory stays as it is)
    "parts" scratch-path mkdir ignore
    "parts/shapes.sl" "word side 4 end\n" write-scratch 2drop
    "import stdlib.sl\nimport parts/shaeps.sl\nword main side puti 0 end\n" "did you mean 'parts/shapes.sl'?"
    "import stdlib.sl\nimport parts/shapes.sl\nword main side puti 0 end\n" becomes
    # (the ending forgotten)
    "import json\nword main 0 end\n" "did you mean 'json.sl'?" "import json.sl\nword main 0 end\n" becomes
    "import nothing_like_it.sl\nword main 0 end\n" check
    first-error "helps" json_get json_len 0 assert=
end

test "a fix is certain when one name is a letter off, an import when it is the only one"
    "3 putti" "3 puti" main-becomes
    "5 hallok drop" in-main check 1 fixed "5 hallok drop" in-main assert-str=
    "5 halloc drop" in-main check 1 fixed "import stdlib.sl\nimport hma.sl\nword main 5 halloc drop 0 end\n" assert-str=
end

# l2s refuses the options with the message.
[*, options:str | text:str] -> [*]
word refused let o n t m in scratch l2s-in o n args "p.sl" cmd_arg run code 2 assert= err t m assert-contains end end

test "mistyped options"
    "--chek-memory" "unknown option: --chek-memory (did you mean --check-memory?)" refused
    "--chek-memory=full" "unknown option: --chek-memory=full (did you mean --check-memory?)" refused
    "--emit-assm" "(did you mean --emit-asm?)" refused
    # (two as near)
    "--dbug" "unknown option: --dbug (l2s --help-all lists them)" refused
    "--no-such-thing" "unknown option: --no-such-thing (l2s --help-all lists them)" refused
end

# ---- A pointer read beside its own test (warning-null-read)

# The code as a word's, in a program that needs no import more.
[* | code:str] -> [* | text:str]
word reads
    "import stdlib.sl\nimport lang/gvars.sl\nimport lang/short_circuit.sl\nstruct Node field v int field next Node* end\nglobal head\nword f " 2swap str_cat
    " end\nword main 0 f drop 0 end\n" str_cat
end

# The code, its column, what is told, and the code its fix makes (certain: the
# fix is; no code: there is none).
test-each "a pointer tested and read by the two sides of an `and` or `or`"
    ( "let p:Node in p 0 != p.v@ 5 == and end" 29 "`p` is read here also when it is 0: `and`" "let p:Node in p 0 != and-if p.v@ 5 == end end" 1 )
    ( "let p:Node in p p Node.next@ 0 != and end" 24 "`p` is" "let p:Node in p and-if p Node.next@ 0 != end end" 1 )
    ( "let p in p 0 == p @ 5 == or end" 24 "`A or-if B end`" "let p in p 0 == or-if p @ 5 == end end" 1 )
    ( "let p in p not p 8 + @ 5 == or end" 23 "`p` is" "let p in p not or-if p 8 + @ 5 == end end" 1 )
    ( "let p:Node in p 0 != head @ 3 == and p.v@ 5 == and end" 45 "`p` is" "let p:Node in p 0 != head @ 3 == and and-if p.v@ 5 == end end" 1 )
    ( "drop head @ 0 != head @ Node.v@ 5 == and" 25 "`head` is" "drop head @ 0 != and-if head @ Node.v@ 5 == end" 1 )
    ( "drop head@ 0 != head@ Node.v@ and if 1 else 2 end" 24 "`head` is" "drop head@ 0 != and-if head@ Node.v@ end if 1 else 2 end" 1 )
    ( "let p in p 0 != p u8@ 5 == and end" 24 "`p` is" "let p in p 0 != and-if p u8@ 5 == end end" 1 )
    ( "let p in p not p 4 + u32@ 5 == or end" 23 "`p` is" "let p in p not or-if p 4 + u32@ 5 == end end" 1 )
    # (`and` makes a 1 of what is read)
    ( "let p in p 0 != p @ and end" 24 "`p` is" "let p in p 0 != and-if p @ end end" 0 )
    # (read first, tested then; the pointer below both sides)
    ( "let p in p @ 5 == p 0 != and end" 17 "Test it first" "" 0 )
    ( "dup 0 != over @ 5 == and nip" 17 "the pointer is read here" "" 0 )
    let b bn at m mn r rn sure in
        b bn reads "--Werror" check-with
        code 1 assert=
        first-error let e in
            e "code" json_get json_str "warning-null-read" assert-str=
            e "line" json_get json_int 6 assert=
            e "column" json_get json_int at assert=
            e "message" json_get json_str m mn assert-contains
        end
        rn if
            1 fixed sure if r rn reads else b bn reads end assert-str=
            0 fixed r rn reads assert-str=
            r rn reads "--Werror" check-with code 0 assert=
        else 0 fixed b bn reads assert-str= end
        b bn reads "--Werror -W no-null-read" check-with code 0 assert=
    end
end

test-each "no pointer read beside its own test"
    ( "let p in p 0 != head @ 5 == and end" )
    ( "let p in p 0 == p @ 5 == and end" )
    ( "let p in p 0 != p @ 5 == or end" )
    ( "let p in p 0 != p if p @ else 0 end and end" )
    ( "let p in p 0 != and-if p @ 5 == end end" )
    ( "let p in p 0 != p 5 > and end" )
    ( "let p in p @ 0 != p 8 + @ and end" )
    let b bn in b bn reads "--Werror" check-with code 0 assert= end
end

test "the fix of a pointer read beside its test imports short_circuit.sl"
    "8 alloc let p in p 0 != p @ 5 == and if 1 else 2 end end drop" in-main "--Werror" check-with
    1 fixed
    "import stdlib.sl\nimport lang/short_circuit.sl\nword main 8 alloc let p in p 0 != and-if p @ 5 == end if 1 else 2 end end drop 0 end\n" assert-str=
end

# ---- Words of the library that have another name now

const CONTAINERS_USED "import stdlib.sl
import arr.sl
import dyn_arr.sl
import deque.sl
import simd.sl
import containers.sl
import soa.sl
import hashmap.sl
import smap.sl
import sortedmap.sl
import set.sl
import intern.sl
import bitset.sl
import ring.sl
import strs.sl
struct Point field x int field y int end
make Ints Vec(int)
make Ages Map(int int)
make Names StrMap(int)
make Nums Set(int)
make Line Queue(int)
make Points Soa(Point)
"

# The text with the name for its NAME.
[*, text:str | name:str] -> [* | text:str]
word put-name let t n a m in t n "NAME" a m replace end end

# A program with these definitions is refused, with the help; the fix (if one
# is given) leaves no older name.
[*, text:str, name:str, new:str, said:str | turned:bool] -> [*]
word old-refused
    let t tn a n b m h hn turned in
        CONTAINERS_USED t tn a n put-name str_cat check
        code 1 assert=
        first-error let e in
            e "message" json_get json_str 256 strbuf_new "unknown word '" strbuf_append a n strbuf_append "'" strbuf_append strbuf_str assert-contains
            e "helps" json_get let hs in hs json_len 1 assert= hs 0 json_at json_str h hn assert-contains end
        end
    end
end

test-each "a word's older name is refused wherever it stands, with the new one"
    # name, what it takes, the new name, 1: its inputs' order has changed
    ( "da_set" "0 1 2" "da_set_at" 1 )
    ( "arr_set" "0 1 2" "arr_set_at" 1 )
    ( "arr_item_ptr" "1 0" "arr_addr" 1 )
    ( "v2f_set" "0 v2i_splat as v2f 1.0 1" "v2f_set_lane" 1 )
    ( "v4f_set" "0 v2i_splat as v4f 1.0 1" "v4f_set_lane" 1 )
    ( "v2i_set" "0 v2i_splat 1 1" "v2i_set_lane" 1 )
    ( "v4i_set" "0 v4i_splat 1 1" "v4i_set_lane" 1 )
    ( "v16b_set" "0 v16b_splat 1 1" "v16b_set_lane" 1 )
    ( "Ints.set" "0 as Ints 1 2" "Ints.set_at" 1 )
    ( "Points.set" "0 as Points 0 as Point 2" "Points.set_at" 1 )
    ( "dq_set" "0 1 2" "dq_set_at" 0 )
    ( "Line.set" "0 as Line 1 2" "Line.set_at" 0 )
    let a n takes takesn b m turned in
        256 strbuf_new "`" strbuf_append a n strbuf_append "` is now called `" strbuf_append b m strbuf_append "`" strbuf_append
        turned if ", and its last two inputs have changed places: [*, " strbuf_append end strbuf_str
        let h hn in
            # a call; with its fix the program is right
            "word main " takes takesn str_cat " NAME 0 end\n" str_cat a n b m h hn turned old-refused
            1 fixed 256 strbuf_new CONTAINERS_USED strbuf_append "word main " strbuf_append takes takesn strbuf_append
            turned if " swap " else " " end strbuf_append b m strbuf_append " 0 end\n" strbuf_append strbuf_str assert-str=
            1 fixed check code 0 assert=
            # its address, in a quotation, a template and a macro, and run by the compiler
            [ "word main &NAME drop 0 end\n"
              "word main q( NAME ) drop 0 end\n"
              "word old `NAME` emit end immediate\nword f old end\nword main 0 end\n"
              "macro old `NAME` emit ;\nword f old end\nword main 0 end\n"
              "word old NAME end immediate\nword f old end\nword main 0 end\n" ] let ts in
                ts @ 2 / for i in
                    ts i 2 * arr_get ts i 2 * 1 + arr_get a n b m h hn turned old-refused
                end
                ts arr_free
            end
        end
    end
end

test-each "a word that took its container, or left it, is refused by its older name, with a call that does as it did"
    # name, what it takes, the new name, what the fix has before and after it, what is said of it
    ( "hm_get" "0 1" "hm_find" "over swap " "" "takes" )
    ( "hm_has?" "0 1" "hm_contains?" "over swap " "" "takes" )
    ( "sm_get" "0 1" "sm_find" "over swap " "" "takes" )
    ( "sm_has?" "0 1" "sm_contains?" "over swap " "" "takes" )
    ( "iset_has?" "0 1" "iset_contains?" "over swap " "" "takes" )
    ( "smap_get" "0 \"a\"" "smap_find" "2 pick -rot " "" "takes" )
    ( "smap_has?" "0 \"a\"" "smap_contains?" "2 pick -rot " "" "takes" )
    ( "sset_has?" "0 \"a\"" "sset_contains?" "2 pick -rot " "" "takes" )
    ( "sset_find" "0 \"a\"" "sset_slot" "2 pick -rot " "" "takes" )
    ( "intern_find" "0 \"a\"" "intern_id" "2 pick -rot " "" "takes" )
    ( "Ages.get" "0 as Ages 1" "Ages.find" "over swap " "" "takes" )
    ( "Ages.has?" "0 as Ages 1" "Ages.contains?" "over swap " "" "takes" )
    ( "Nums.has?" "0 as Nums 1" "Nums.contains?" "over swap " "" "takes" )
    ( "Names.get" "0 as Names \"a\"" "Names.find" "2 pick -rot " "" "takes" )
    ( "Names.has?" "0 as Names \"a\"" "Names.contains?" "2 pick -rot " "" "takes" )
    ( "bitset_set" "0 1" "bitset_add" "" " drop" "leaves" )
    ( "bitset_clear" "0 1" "bitset_remove" "" " drop" "leaves" )
    ( "bitset_flip" "0 1" "bitset_toggle" "" " drop" "leaves" )
    ( "ring_push" "0 as Ring 1" "ring_add" "" " drop" "leaves" )
    ( "ring_clear" "0 as Ring" "ring_reset" "" " drop" "leaves" )
    ( "strs_clear" "0" "strs_reset" "" " drop" "leaves" )
    ( "strs_remove" "0 1" "strs_remove_at" "" " drop" "leaves" )
    ( "strs_take" "0 1" "strs_take_at" "" " rot drop" "leaves" )
    ( "bitset_has?" "0 1" "bitset_contains?" "" "" "" )
    ( "strlist_has?" "0 \"a\"" "strlist_contains?" "" "" "" )
    let a n takes takesn b m be ben af afn how hown in
        256 strbuf_new "`" strbuf_append a n strbuf_append "` is now called `" strbuf_append b m strbuf_append "`" strbuf_append
        hown if ", and " strbuf_append how hown strbuf_append " its container (`" strbuf_append be ben strbuf_append b m strbuf_append af afn strbuf_append "` " strbuf_append end strbuf_str
        let h hn in
            "word main " takes takesn str_cat " NAME 0 end\n" str_cat a n b m h hn 0 old-refused
            1 fixed 256 strbuf_new CONTAINERS_USED strbuf_append "word main " strbuf_append takes takesn strbuf_append " " strbuf_append
            be ben strbuf_append b m strbuf_append af afn strbuf_append " 0 end\n" strbuf_append strbuf_str assert-str=
            1 fixed check code 0 assert=
            # its address: said, and no fix where another effect needs another code
            "word main &NAME drop 0 end\n" a n b m h h hn '`' last_index_of_byte hown if drop h hn "(" index_of 1 - end 0 old-refused
        end
    end
end

test-each "what a first program often has is told how it is written"
    ( "word main let x = 5 in x puti end 0 end" "the value stands before the `let`: `5 let x in ... end`" )
    ( "word main 5 let x x puti end 0 end" "a `let`'s names end with `in`" )
    ( "[* | n:int] -> [* | int]\nword f n 2 * end\nword main 3 f puti 0 end" "'n' is a name of the effect above the word, which says what is on the stack: `let n in ... end` takes it from there" )
    ( "[*, s:str | n:int] -> [* | int]\nword f n 2 * end\nword main \"a\" 3 f puti 0 end" "`let s n in ... end` takes it from there" )
    ( "word main 5 let x in 6 x ! end 0 end" "'!' takes an address, but gets an int; the local is set by `x!`" )
    ( "word main 'hello' puts 0 end" "a text stands in double quotes" )
    ( "struct P { x int; y int }\nword main 0 end" "a struct is written `struct NAME field x int field y int end`" )
    ( "word main [1, 2] drop 0 end" "values stand beside each other with a blank between them" )
    ( "( hello )\nword main 0 end" "a comment goes from `#` to the end of its line" )
    ( "/* hello */\nword main 0 end" "a comment goes from `#` to the end of its line" )
    ( "word main puts(\"hi\") 0 end" "what a word takes stands before it, without brackets" )
    ( "word main 0..10 for i in i puti end 0 end" "`10 for i in ... end` counts from 0 to 9" )
    ( "word main True if 1 puti end 0 end" "true is 1, any number but 0" )
    ( "word main 5 let n in n 1 + n = end 0 end" "a local or a global is set with its name and a `!`: `5 n!`" )
    let code:str said:str in
        "a.sl" "import stdlib.sl\n" code str_cat "\n" str_cat write-scratch 2drop
        scratch l2s-in "a.sl --no-artifact" args run
        err said assert-contains
    end
end

# What is wrong is named at its place, not at the start of the block that it is in.
test-each "the word that is wrong is marked"
    ( "word main\n    1 puti cr\n    5 +\n    drop 0\nend" "error[warning-stack-check]: in 'main': '+' needs 2 values, but only 1 on the stack" ":4:7" )
    ( "struct Box\n    field x int\n    y int\nend\nword main 0 end" "error[parser-struct-invalid]: expected `field` or `end`, got 'y'" ":4:5" )
    ( "word main\n    1 match\n        [1] 5\n        [_] => 6\n    end drop 0\nend" "error[match-pattern-invalid]: expected `=>` or `when` after the pattern, got '5'" ":4:13" )
    ( "word main\n    1 match\n        [1] => 5\n        [_] 6\n    end drop 0\nend" "in a `match`, a clause is `[_] => CODE`" ":5:10" )
    ( "extern int puts(const char* s\nword main 0 end" "error[parser-extern-invalid]: the declaration of a C function does not end" ":2:1" )
    let code:str told:str at:str in
        "at.sl" "import stdlib.sl\n" code str_cat "\n" str_cat write-scratch 2drop
        scratch l2s-in "at.sl --no-cache --no-artifact" args run
        err told assert-contains
        err "at.sl" at str_cat assert-contains
    end
end

# An `end` too few or too many: which one it may be, by where each stands.
test-each "the `end` that is missing, or one too many, is named"
    ( "word main\n    5 for i in\n        i 2 % if\n            i puti\n    end\n    0\nend" "the `end` at 6:5 closes the `if` at 4:15, and stands further left than it: is that one's own `end` missing?" )
    ( "word f\n    1 if 2 puti\n    0\nend\nword main 0 end" "the `end` at 5:1 closes the `if` at 3:7" )
    ( "word main\n    1 if\n        5 puti\n        end\n    end\n    0\nend" "'main' (line 2) ended at the `end` at 6:5: is there an `end` too many in it?" )
    ( "word f\n    1 if 2 puti end end\n    0\nend\nword main 0 end" "'f' (line 2) ended at the `end` at 3:21" )
    let code:str said:str in
        "ends.sl" "import stdlib.sl\n" code str_cat "\n" str_cat write-scratch 2drop
        scratch l2s-in "ends.sl --no-cache --no-artifact" args run
        err said assert-contains
    end
end

test-each "two texts with a +, own in a let, a list's element and more are answered"
    ( "import lang/gvars.sl\nglobal G\nword main 5 G! G puti 0 end" "'puti' takes n:int, but gets a ptr; `G@` is what the global holds" )
    ( "word sq ( n -- n ) dup * end\nword main 4 sq puti 0 end" "what a word takes and leaves stands above it: `[* | n:int] -> [* | int]`" )
    ( "word main 5 let x:string in x puts end 0 end" "unknown type 'string'; a text's type is `str`" )
    ( "import lang/fill.sl\nstruct P\n    field x int\nend\nword main P{ x: 3 } let p:P in p.x@ puti end 0 end" "`P{ ... }` writes into the memory before it: `P.size alloc P{ ... }`" )
    ( "word main 10 for let i in i puti end end 0 end" "a `for` names its counter itself: `10 for i in ... end`" )
    ( "word main \"abc\" len puti 0 end" "a text has its length on top (`\"abc\" nip`); `arr_len` is a list's" )
    ( "word main \"a\" read_file puts 0 end" "`\"a.txt\" file_read` gives the text and an error (`import fs.sl`)" )
    ( "import fs.sl\nword main \"a\" file_read puts 0 end" "'puts' takes len:int, but gets an Err; a word that can fail leaves an error on top: `?ret` or `?fail`" )
    ( "import arr.sl\nword main [ 1 2 ] let l in l 0 [] puti end 0 end" "`[ ]` is a new list with nothing in it: `l 0 arr_get` reads an element" )
    ( "word main \"a\" + \"b\" puts 0 end" "'+' has the address and the length of one text: two texts are joined by `\"a\" \"b\" str_cat`" )
    ( "word main for i in 10 i puti end 0 end" "the stack is empty when the program starts; the count stands before the `for`: `10 for i in ... end`" )
    ( "word main \"a\" \"b\" + puts 0 end" "`+` adds numbers, two texts are joined by `str_cat`" )
    ( "word main 5 let own x in x puti end 0 end" "`own` is a local of its own in a `let`" )
    ( "[* | n:int] -> [*]\nword show\n    let own n in\n        n puti\n    end\nend\nword main 3 show 0 end" "'show' takes 2 cells, but its effect says 1; `own` is a local" )
    let code:str said:str in
        "hints.sl" "import stdlib.sl\n" code str_cat "\n" str_cat write-scratch 2drop
        scratch l2s-in "hints.sl --no-cache --no-artifact" args run
        err said assert-contains
    end
end

test-each "a field after the name of what is no let name"
    ( "global here:P\nword main here.x@ puti 0 end" "only a `let` name has its fields after a dot: write `here@ P.x@`" )
    ( "global here:P\nword main 5 here.y! 0 end" "write `here@ P.y!`" )
    ( "const ORIGIN P{ x: 3  y: 4 }\nword main ORIGIN.x@ puti 0 end" "write `ORIGIN P.x@`" )
    ( "[* | i:int] -> [* | p:P]\nword nth drop P.size alloc as P end\nword main 1 2 nth.y+! 0 end" "write `nth P.y+!`" )
    ( "global here:P\nword main here.zz@ puti 0 end" "the struct 'P' has no field 'zz' (it has x, y)" )
    ( "global here\nword main here.x@ puti 0 end" "check spelling" )
    let code:str said:str in
        "dots.sl" "import stdlib.sl\nimport lang/gvars.sl\nimport lang/fill.sl\nstruct P field x int field y int end\n" code str_cat "\n" str_cat write-scratch 2drop
        scratch l2s-in "dots.sl --no-cache --no-artifact" args run
        err said assert-contains
    end
end

# The words that are not defined are told in one go, each at its first use.
test "every unknown word is told"
    "many.sl" "import stdlib.sl\nword f foo end\nword g foo 1 baz 2 if \"x\" putts end end\nword unused never end\nword main f g foo 0 end\n" write-scratch 2drop
    scratch l2s-in "many.sl --no-cache --no-artifact --no-effects" args run
    code 1 assert=
    err "unknown word 'foo'\n  --> " assert-contains  err "many.sl:2:8" assert-contains
    err "many.sl:3:14" assert-contains  err "many.sl:3:27" assert-contains
    err "did you mean 'puts'?" assert-contains
    err "never" assert-not-contains  err "many.sl:3:8" assert-not-contains
    err "3 error(s) emitted" assert-contains
    scratch l2s-in "many.sl --no-cache --no-artifact --no-effects --error-limit 2" args run
    err "2 error(s) emitted" assert-contains
    # (an import that is missing once, not at every word of it)
    "lacks.sl" "word f 1 puti cr end\nword main 2 puti \"x\" puts nosuch f 0 end\n" write-scratch 2drop
    scratch l2s-in "lacks.sl --no-cache --no-artifact --no-effects" args run
    err "add `import stdlib.sl`" assert-contains  err "unknown word 'nosuch'" assert-contains
    err "2 error(s) emitted" assert-contains
end

test-each "a name past its end, a struct as a word, then, const N = 5 and a clause without brackets are answered"
    ( "word main\n    3 for i in i puti end\n    i puti 0\nend" "'i' is a name of the `for` at 3:7, known up to that one's `end`" )
    ( "word main\n    3 let n m:int in n puti end\n    # let m in\n    \"let m in\" puts m puti 0\nend" "'m' is a name of the `let` at 3:7" )
    ( "struct P\n    field x int\nend\nword main P drop 0 end" "'P' is a struct, and no word: `P.size alloc` gives the memory for one" )
    ( "word main 5 3 > then 1 puti else 2 puti end 0 end" "`then` is no word here, what an `if` asks stands before it" )
    ( "word main 5 let x in x++ x puti end 0 end" "`1 x+!` adds one to x" )
    ( "word main 1.5 putf 0 end" "`fput` writes a float (`import float.sl`)" )
    ( "word main 5 to_string puts 0 end" "`int>str` makes a text of a number (`import str.sl`)" )
    ( "word main 5 switch drop 0 end" "a choice by a value is `5 match [1] => CODE [_] => CODE end`" )
    ( "word main\n    2 switch\n        case 1 \"one\" puts\n        default \"many\" puts\n    end\n    0\nend" "a choice by a value is `5 match [1] => CODE [_] => CODE end`" )
    ( "word main\n    x = 5\n    x puti 0\nend" "a value gets a name by a `let`, and stands before it: `5 let x in ... end`" )
    ( "word main readline puts 0 end" "a reader of bufio.sl gives the lines of the input" )
    ( "word main argv 1 get puts 0 end" "`1 arg` the program's first argument" )
    ( "word main\n    while 1 2 <\n        \"x\" puts break\n    end\n    0\nend" "the `while` has no `do`" )
    ( "word main try 1 drop except \"bad\" puts end 0 end" "stands after the `catch` of a `try`" )
    ( "word main import math.sl 0 end" "an import stands outside the words" )
    ( "word add a b\n    a b +\nend\nword main 1 2 add end" "`let a b in ... end` names it" )
    ( "[*] -> [* | int]\nword main\n    5 let x in x puts end\n    0\nend" "`5 puti cr` writes a number" )
    ( "[*] -> [* | int]\nword main\n    5 let x in x + 1 puti end\n    0\nend" "both values stand before it" )
    ( "const N = 5\nword main N puti 0 end" "a constant is written without a `=`: `const N 5`" )
    ( "word main\n    5 match\n        1 => 2 puti\n    end\n    0\nend" "a clause is `[1] => CODE`, and `[_] => CODE` is for the rest" )
    let code:str said:str in
        "late.sl" "import stdlib.sl\n" code str_cat "\n" str_cat write-scratch 2drop
        scratch l2s-in "late.sl --no-cache --no-artifact" args run
        err said assert-contains
    end
end

test-each "a wrong effect names the loop or the word it comes from"
    ( "[*] -> [* | int]\nword main\n    0 let sum in\n        10 for i in sum i + sum end\n        sum puti\n    end\n    0\nend" "'main' leaves 21 cells, but its effect says 1; the `for` at line 5 leaves 2 more each time round" )
    ( "[*] -> [* | int]\nword main\n    5 let x:int in x puts end\n    0\nend" "'main' takes 1 cell, but its effect says 0; `puts` at line 4 takes more than there is" )
    ( "[*] -> [* | int]\nword main\n    5 -> x\n    0\nend" "a value gets a name by a `let`: `5 let x in ... end`" )
    ( "import string.sl\nword main 0 end" "the library has that in 'str.sl': `import str.sl`" )
    let code:str said:str in
        "from.sl" "import stdlib.sl\n" code str_cat "\n" str_cat write-scratch 2drop
        scratch l2s-in "from.sl --no-cache --no-artifact" args run
        err said assert-contains
    end
end

test-each "a word that takes the place of the library's: what follows from it, and its name is marked"
    ( "import lang/gvars.sl\nglobal over:bool" "over" ":3:8" )
    ( "[* | n:int] -> [* | int]\nword nip 1 + end" "nip" ":3:6" )
    ( "const over 5" "over" ":2:7" )
    let code:str name:str at:str in
        "takes.sl" "import stdlib.sl\n" code str_cat "\nword main 0 end\n" str_cat write-scratch 2drop
        scratch l2s-in "takes.sl --no-cache --no-artifact -W redefine" args run
        err "redefining word " name str_cat " (priority 0): the library's own code calls this one now; another name, or `private`" str_cat assert-contains
        err "takes.sl" at str_cat "\n" str_cat assert-contains
        # one of the program's own words is no such
        "takes.sl" "import stdlib.sl\nword a 1 end\nword a 2 end\nword main 0 end\n" write-scratch 2drop
        scratch l2s-in "takes.sl --no-cache --no-artifact" args run
        err "redefining word a (priority 0) at takes.sl:3\n" assert-contains
    end
end

test "a word that takes the place of the library's is told once, where it stands"
    "import stdlib.sl\n[*, a:int, b:int | c:int] -> [* | n:int]\nword strlen + + end\nword main 1 2 3 strlen puti 0 end\n" check
    out+err let all:str in
        all "'strlen' takes the place of the library's word in the whole program" contains? assert-true
        all "'arg' and 'env_lookup' go wrong with it" contains? assert-true
        all "\"line\":3" contains? assert-true
        all "mem.sl" contains? assert-false
        all "io.sl" contains? assert-false
    end
    "import stdlib.sl\nprivate\n[*, a:int, b:int | c:int] -> [* | n:int]\nword strlen + + end\nend\nword main 1 2 3 strlen puti 0 end\n" check
    out+err "takes the place" contains? assert-false
end

test-each "what newcomers write is told how it is written here"
    ( "struct P\n    x int\n    y int\nend\nword main 0 end" "a field is written `field NAME TYPE`" )
    ( "const SIZE 5\nword main 6 SIZE ! 0 end" "'SIZE' is a constant; a value that changes is a `global`" )
    ( "import lang/enum.sl\nenum Color red green 5 blue end\nword main Color.pink puti 0 end" "'Color' has no 'pink': it has red, green, blue" )
    ( "import arr.sl\n[*] -> [* | int]\nword main [ 1 2 ] foreach x in x puti end 0 end" "`foreach x in` names the place, `foreach let x in` the element" )
    ( "word main 5 1 ! 0 end" "takes an address, but gets an int (`as ptr` when it is one)" )
    ( "word main 0x1G puti 0 end" "a name begins with no digit" )
    ( "word main 5 qqz ! 0 end" "there is no variable 'qqz': a local gets its name by a `let`" )
    ( "word main 1 qqz +! 0 end" "there is no variable 'qqz'" )
    ( "word main [ 1 2 3 ] let a in a[0] puti end 0 end" "this `[` begins a new list: an element is `a 0 arr_get`" )
    ( "create buf 10 cells allot\nword main 0 end" "room for bytes is `sized_global NAME BYTES`" )
    ( "word main $fF puti 0 end" "write `0xfF`" )
    ( "word main 7 2 /mod drop drop 0 end" "`2dup / -rot %` leaves the quotient" )
    ( "word main \"abc\" let s:str in s.length puti end 0 end" "`s.len` is a text's length" )
    ( "const N: 5\nword main N puti 0 end" "the name is defined as 'N:': a name goes up to the next blank" )
    ( "import lang/gvars.sl\nglobal n = 5\nword main n @ puti 0 end" "is set in a word: `5 n!`" )
    ( "word main 5 let x in x & @ puti end 0 end" "the address of a local is `&x`, written together" )
    ( "word main 1 ? 2 : 3 puti 0 end" "`COND if A else B end` leaves one of two values" )
    ( "word main { puts } 0 end" "code stands between words" )
    ( "word main { 5 puti } 0 end" "braces hold a list of numbers, and no code" )
    ( "word main 1+2 puti 0 end" "what one takes stands before it: `1 2 +`" )
    ( "word main 3 let x in x*2 puti end 0 end" "`x 2 *`" )
    ( "word main 3 let x in x>=2 if 1 puti end end 0 end" "`x 2 >=`" )
    ( "word main 3 let x in 1<<x puti end 0 end" "`1 x shl`" )
    ( "word main 3 let x in x=4 x puti end 0 end" "`4 x!`" )
    ( "word main 1 let x in !x puti end 0 end" "write `x not`" )
    ( "word main \u{201c}hi\u{201d} puts 0 end" "a text stands in plain quotes: `\"text\"`" )
    ( "WORD main 0 END" "L2's words are written in small letters" )
    ( "word main 1 IF 2 puti END 0 end" "L2's words are written in small letters" )
    ( "use str.sl\nword main 0 end" "write `import`" )
    ( "import str.sl;\nword main 0 end" "end with their line: no `;` there" )
    ( "word main 5 let x in &x 3 -! end 0 end" "`ADDR n neg +!` takes from it" )
    ( "word main 5 let x in x 3 -= end 0 end" "is taken from by its name and `-!`: `1 n-!`" )
    ( "word main 5 let x in x ++ end 0 end" "goes up by one with `1 n+!`" )
    ( "word main 5 let x in x 3 *= end 0 end" "is read, changed and set again: `n 2 * n!`" )
    ( "word main 5 let x in x 3 /= end 0 end" "`!=` asks whether two values differ; a local or a global is divided by `n 2 / n!`" )
    ( "[* | n:integer] -> [* | int]\nword f 1 + end\nword main 1 f puti 0 end" "'integer' is no type; it is `int`" )
    ( "[* | n:boolean] -> [* | int]\nword f 1 + end\nword main 1 f puti 0 end" "'boolean' is no type; it is `bool`" )
    ( "[* | n:string] -> [* | int]\nword f 1 + end\nword main 1 f puti 0 end" "'string' is no type; it is `str`" )
    let code:str said:str in
        "from.sl" "import stdlib.sl\n" code str_cat "\n" str_cat write-scratch 2drop
        scratch l2s-in "from.sl --no-cache --no-artifact" args run
        err said assert-contains
    end
end
