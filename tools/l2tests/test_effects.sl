# Stack effects written above a word, `[*, int | int] -> [* | int]`
# (docs/reference/definitions.md, "Stack effects"): what they say to the
# checks, wrong ones, and what they cannot be.
#
#   tools/l2tests/run.sh tools/l2tests/test_effects.sl

import ./tools_support.sl
import fmt.sl

const HEAD "import stdlib.sl\nimport lang/quot.sl\n"

# HEAD and the text as p.sl, compiled with the options.
[*, text:str | args:str] -> [*]
word compiled
    let t tn a an in
        "p.sl" HEAD t tn str_cat write-scratch 2drop
        256 strbuf_new "p.sl --no-cache -o p " strbuf_append a an strbuf_append strbuf_detach comp
    end
end

# It compiles without a word but the last line, and prints that.
[*, text:str | want:str] -> [*]
word prints
    let t tn w wn in
        t tn "" compiled ok
        err "" assert-str=
        "p" exe-out w wn assert-str=
    end
end

# It does not compile, and the message has the text.
[*, text:str | want:str] -> [*]
word says
    let t tn w wn in
        t tn "--no-artifact" compiled
        code 0 == if "it compiled" fail-test end
        err w wn assert-contains
    end
end

test "types, names with a type, letters, marks, comments between"
    "# Adds.
[*, int | int] -> [* | int]
word add2 + end

[*, own p:ptr
  | n:int]      # the bytes
 -> [*, a:ptr
      | int]
word both end

[* | a] -> [*, a | a]
word twice dup end

[* | s:str] -> [* | bool]
word any? nip 0 > end

[*] -> [*]
word nothing end

word main
    1 2 add2 puti 5 twice + puti \"a\" any? puti nothing
    0 7 both puti drop 0
end
" "31017" prints
end

test "code with its effect, checked where it is given"
    "[*, xs:ptr, n:int | cmp:(int int -> int)] -> [* | int]
word fold let xs n f in 0 n for i in xs i 8 * + @ f qcall end end end
word main 0 0 q( + ) fold puti 0 end
" "0" prints
    "[*, xs:ptr, n:int | cmp:(int int -> int)] -> [* | int]
word fold let xs n f in 0 n for i in xs i 8 * + @ f qcall end end end
word main 0 0 q( drop drop ) fold puti 0 end
" "--no-artifact --Werror" compiled
    err "'fold' calls its `cmp` as (int int -> int)" assert-contains
end

test "the return stack's effect, with a number of cells an input says"
    "[* | n:int] -> [* | any]  R: [*, n ... | any] -> [*, n ... | any]
word under rpick end
word main 7 >r 8 >r 1 under puti r> r> + puti 0 end
" "715" prints
end

test "the registers of an :asm word"
    "[*, src:ptr:rsi | int:rcx] -> [* | int:rax]
:asm byte-at { movzx rax, byte [rsi + rcx] } ;
word main \"ABC\" drop 1 byte-at puti 0 end
" "66" prints
end

test "a template's word, a private word, a word with modifiers"
    "import lang/template.sl
template Box(T)
    struct Box field v T end
    [* | T] -> [* | Box]
    word Box.new Box.size alloc as Box let v b in b v Box.v! b end end
    [* | b:Box] -> [* | T]
    word Box.get Box.v@ end
end
make Ints Box(int)
private
    [* | int] -> [* | int]
    word up 1 + end
end
[* | int] -> [* | int]
inline preserve
word kept up end
word main 5 Ints.new Ints.get kept puti 0 end
" "6" prints
end

test-each "a wrong effect is an error"
    ( "[* | int] -> [* | int]\nword w dup end\n" "'w' leaves 2 cells, [*, int | int], but its effect says 1, [* | int]" )
    ( "[* | int] -> [*]\nword w drop drop end\n" "'w' takes 2 cells, but its effect says 1" )
    ( "[* | int] -> [*]\nword w\n  puti\n  3 dup\n  puti\nend\n" "'w' leaves 1 cell, [* | int], but its effect says 0, [*]; line 6 leaves it\n" )
    ( "[* | float] -> [* | ptr]\nword w end\n" "'w' leaves a float for its output ptr" )
    ( "[* | int] -> [* | nosuch]\nword w end\n" "'nosuch' is no type (a name needs one: nosuch:int)" )
    ( "[* | count] -> [* | int]\nword w end\n" "'count' is no type (a name needs one: count:int)" )
    let t tn w wn in
        2048 strbuf_new t tn strbuf_append "word main 0 end\n" strbuf_append strbuf_detach w wn says
    end
end

test "a type there is not, of an :asm word nobody calls too"
    "[* | n:foo] -> [*]\nword w drop end\nword main 0 end\n" "error[effect-wrong]: 'foo' is no type\n" says
    "[* | int:foo] -> [*]\n:asm w { } ;\nword main 0 end\n" "error[effect-wrong]: 'foo' is no type\n" says
    "[* | n:foo:rax] -> [*]\n:asm w { } ;\nword main 0 end\n" "error[effect-wrong]: 'foo' is no type\n" says
end

test-each "the error marks the type, or the side that is wrong"
    # (the column and what is under it)
    ( "[* | int] -> [* | strng]\nword w end\n" "3:19" "3 | [* | int] -> [* | strng]\n    |                   ^^^^^\n" )
    ( "[*, a:int | b:strng] -> [* | int]\nword w drop end\n" "3:15" "^^^^^\n" )
    ( "[* | int] -> [* | str]\nword w 1 end\n" "3:19" "^^^\n" )
    ( "[* | int] -> [* | name:str]\nword w 1 end\n" "3:24" "^^^\n" )
    ( "[* | int] -> [*, int | ptr]\nword w dup end\n" "3:24" "^^^\n" )
    ( "[* | (int -> strng)] -> [* | int]\nword w drop 1 end\n" "3:14" "^^^^^\n" )
    ( "[*, int # one\n | int]\n -> [*, int | int]\nword w drop end\n" "5:5" "^^^^^^^^^^^^^^\n" )
    ( "[*, a:int | b:int] -> [* | int]\nword w + + end\n" "3:1" "^^^^^^^^^^^^^^^^^\n" )
    ( "[* | int] -> [*]\nword w end\n" "3:14" "^^^\n" )
    let t tn at atn mark markn in
        2048 strbuf_new t tn strbuf_append "word main 0 end\n" strbuf_append strbuf_detach "error[effect-wrong]" says
        err "p.sl:" at atn str_cat "\n" str_cat assert-contains
        err mark markn assert-contains
    end
end

test-each "a loop of any number of rounds that leaves cells: the effect cannot say how many"
    ( "for i in 7 end" ) ( "for 7 end" ) ( "let n in while n 0 > do 7 -1 n+! end end" )
    ( "for i in i match [1] => 5 puti [_] => end 7 end" )
    let b bn in
        2048 strbuf_new "[* | int] -> [* | int]\nword w " strbuf_append b bn strbuf_append " end\nword main 0 end\n" strbuf_append strbuf_detach
        "'w' has a loop at line 4 that leaves 1 cell a round, so what the word leaves depends on how often it runs, but its effect says [* | int] -> [* | int] (`...` in it is any number of cells)" says
        2048 strbuf_new "[* | int] -> [*, ...]\nword w " strbuf_append b bn strbuf_append " end\nword main 0 end\n" strbuf_append strbuf_detach
        "--no-artifact" compiled ok err "" assert-str=
    end
end

test "a loop whose rounds are known, and one that takes what another left"
    "[* | int] -> [* | int]\nword a 3 for dup end + + + end\n[* | n:int] -> [* | int]\nword b let n in 0 n for i in i end n for + end end end\nword main 1 a puti 4 b puti 0 end\n" "46" prints
end

test "the errors are told in the order of the words"
    "[* | int] -> [* | int]\nword z dup end\n[* | int] -> [* | str]\nword y 1.5 swap end\n[* | int] -> [* | int]\nword b drop 1.5 end\n[* | int] -> [* | int]\nword a dup end\nword main 0 end\n" "4 error(s)" says
    err "'z' leaves" index_of err "'y' leaves" index_of err "'b' leaves" index_of err "'a' leaves" index_of
    let z y b a in z y < y b < and b a < and assert-true z 0 >= assert-true end
end

test "a body that compile-time code sets keeps the effect above the word"
    "[*] -> [* | int]\nword v 1 end\n[*] -> [* | int]\nword w 1 end\nword fix \"v\" `1 2` ct-def-set-body \"w\" `3` ct-def-set-body end\ncompile-only\ncompile-time fix\nword main v w + end\n"
    "error[effect-wrong]: 'v' leaves 2 cells, [*, int | int], but its effect says 1, [* | int]" says
    err "'w'" assert-not-contains
end

test "a word of the library whose callee the program made anew is a warning"
    "import stdlib.sl\nword nip drop end\nword main 0 end\n" "--no-artifact" compiled
    code 0 assert=
    err "error[" assert-not-contains
end

test-each "what is no effect"
    ( "[*, int | int]" "an effect is written [*, int | int] -> [* | int]" )
    ( "[*, int | int -> int" "an effect is written [*, int | int] -> [* | int]" )
    ( "[* | int] -> [* | int] -> [* | int]" "a second -> in the effect" )
    ( "[* | f:(int -> int -> int)] -> [* | int]" "a second -> in the effect" )
    ( "[* | f:(int, int -> int)] -> [* | int]" "code in an effect has only types, a blank between them: (int int -> int)" )
    ( "[* | x:] -> [* | int]" "a name and a type: NAME:TYPE" )
    ( "[* | count] -> [* | int]" "'count' is no type (a name needs one: count:int)" )
    ( "[* | int] -> [* | int] R: 5" "R: is followed by the return stack's effect" )
    ( "[* | f(int -> int)] -> [* | int]" "an effect in brackets stands behind nothing, NAME: or ptr" )
    ( "[* | int] -> [* | int]\n[* | int] -> [* | int]" "the effect stands above no word" )
    ( "[* | int] -> [* | int]\nconst x 1" "the effect stands above no word" )
    ( "[*] -> [* | 0]" "a number is no type" )
    let t tn w wn in
        2048 strbuf_new t tn strbuf_append "\nword w end\nword main 0 end\n" strbuf_append strbuf_detach w wn says
    end
end

test-each "an effect written otherwise is answered with how it is written"
    ( "[int int -> int]" "[*, int | int] -> [* | int]" )
    ( "[ -> ]" "[*] -> [*]" )
    ( "[a:int xs:ptr -> own ptr int]" "[*, a:int | xs:ptr] -> [*, own ptr | int]" )
    ( "[* a:int b:int] -> [* c:int]" "[*, a:int | b:int] -> [* | c:int]" )
    ( "[*, a:int, b:int] -> [*, c:int]" "[*, a:int | b:int] -> [* | c:int]" )
    ( "[a:int | b:int] -> [int]" "[*, a:int | b:int] -> [* | int]" )
    ( "[* | a:int | b:int] -> [*]" "[*, a:int | b:int] -> [*]" )
    ( "[*, n:int ,] -> [*]" "[* | n:int] -> [*]" )
    ( "[* | xs ...] -> [*]" "[*, xs ...] -> [*]" )
    ( "[n:int f:(int -> int)   # two\n -> int]" "[*, n:int | f:(int -> int)] -> [* | int]" )
    ( "[int -> int || int ptr] R:[n... int -> ?]" "[* | int] -> [* | int] || [*, int | ptr]  R: [*, n... | int] -> [* | ?]" )
    ( "[int -> ] R:?" "[* | int] -> [*]  R: ?" )
    let t tn w wn in
        2048 strbuf_new t tn strbuf_append "\nword w end\nword main 0 end\n" strbuf_append strbuf_detach
        "an effect is written " w wn str_cat "\n" str_cat says
        err "p.sl:3:1" assert-contains
    end
end

test-each "`T|0` has no blanks"
    ( "[* | int] -> [* | ptr | 0]" "[* | int] -> [* | ptr|0]" )
    ( "[* | int] -> [*, n:int | p:ptr | 0]" "[* | int] -> [*, n:int | p:ptr|0]" )
    ( "[* | int] -> [* | n:int | Err]" "[* | int] -> [* | n:int|Err]" )
    let t tn w wn in
        t tn "\nword w end\nword main 0 end\n" str_cat
        "`T|0` has no blanks around its `|` (with blanks it stands before the top of the stack): " w wn str_cat says
    end
end

test "any number of cells: one a ..., with a name, or with a type"
    "[*, cells ... | n:int] -> [*, ...]
word some drop end
[*, xs:float ...] -> [*]
word many end
[*, n... | n:int] -> [*]
word gone for drop end end
word main 1 2 3 3 gone 5 1 some puti many 0 end
" "5" prints
    # (what code leaves any number of is the code's, not the word's)
    "
[*, n:int | f:(... x:int -> ...)] -> [*]
word each 2drop end
[* | w:ptr(... -> ...)] -> [*]
word run drop end
word main 1 q( puti ) each &each run 7 puti 0 end
" "7" prints
    "[*, xs:flat ... | int] -> [*, ...]\nword w end\nword main 0 end\n" "'flat' is no type" says
end

test "in a text that compile-time code registers"
    "word made
    \"# Twice n.\\n[* | n:int] -> [* | int]\\nword twice dup + end [*, int:rbx | int:rax] -> [* | int:rax] :asm less { sub rbx, rax\\n mov rax, rbx } ;\"
    ct-def-register-source drop
end
compile-only
compile-time made
word main 4 twice 3 less puti 0 end
" "5" prints
    "word made \"[* | n:int] -> [*]\\nword twice dup + end\" ct-def-register-source drop end
compile-only
compile-time made
word main 4 twice 0 end
" "'twice' leaves 1 cell, [* | int], but its effect says 0, [*]" says
end

test "how many cells a word takes"
    "[* | a:int] -> [*]\nword w drop drop drop end\nword main 0 end\n" "'w' takes 3 cells, but its effect says 1" says
end

test "an effect at the end of the file"
    "word main 0 end\n[* | int] -> [* | int]\n" "the effect stands above no word" says
end

[*] -> [*, ptr | int]
word missing
"import lang/gvars.sl
[* | int] -> [* | int]
word has 1 + end
# (a comment that says nothing of it)
word hasnt 1 end
#old [*] -> [* | n]
word old 1 end
word __hasnt2 1 end
# (these are not written with word)
const ROOM 5
global count
word main 0 end
"
end

test "words without an effect, a line a file"
    missing "--no-artifact -W effect-missing" compiled ok
    err "3 words have no effect above them, the first is 'hasnt'" assert-contains
    err "help: effects in comments are not read: `l2 migrate --rule effects FILE` writes them above the words" assert-contains
    missing "--no-artifact --no-effects" compiled ok
    err "" assert-str=
    "no-effects\n" missing str_cat "--no-artifact" compiled ok
    err "" assert-str=
end

test-each "-W bare-types: the types that do not say of what, a line a file"
    ( "[*, xs:List | ptr:ptr(int)] -> [* | ptr]" "2 types in effects do not say what they hold or point to, the first is 'List': `List(int)`, or `List(any)` when that is meant" )
    ( "[* | xs:List(ptr)] -> [* | ptr(int)]" "a type in an effect does not say what it holds or points to: 'ptr'" )
    ( "[* | p:ptr(int -> int)] -> [* | xs:List(any)]" "" )
    let form:str want:str in
        "import dyn_arr.sl\n" form str_cat "\nword f drop 0 as ptr end\nword main 0 end\n" str_cat let src:str in
            src "--no-artifact -W bare-types" compiled
            want.len if err want assert-contains else err "bare-types" assert-not-contains end
            src "--no-artifact -W no-bare-types" compiled
            err "bare-types" assert-not-contains
        end
    end
end

test-each "a list that does not say what it holds is told without an option, a ptr is not"
    ( "[*, xs:List | ptr:ptr] -> [* | ptr]" "a type in an effect does not say what it holds or points to: 'List'" )
    ( "[* | xs:List(ptr)] -> [* | ptr]" "" )
    let form:str want:str in
        "import dyn_arr.sl\n" form str_cat "\nword f drop 0 as ptr end\nword main 0 end\n" str_cat "--no-artifact" compiled
        want.len if err want assert-contains else err "bare-types" assert-not-contains end
    end
end

test "a missing effect is told by default, but not of words that compile-time code makes"
    "p.sl" "import stdlib.sl\nword twice 2 * end\nword main 2 twice drop 0 end\n" write-scratch 2drop
    # (l2s-in gives --no-effects)
    scratch compiler-path _sup_command "p.sl --no-cache --no-artifact" args run ok
    err "'twice' has no effect above it" assert-contains
    scratch compiler-path _sup_command "p.sl --no-cache --no-artifact -W no-all" args run ok
    err "" assert-str=
    "p.sl" "import stdlib.sl\n[*] -> [*]\nword maker `word made 2 * end` emit end immediate\nmaker\nword main 2 made puti 0 end\n" write-scratch 2drop
    scratch compiler-path _sup_command "p.sl --no-cache --no-artifact" args run ok
    err "" assert-str=
end

test "nothing is said of a missing effect at the prompt"
    scratch compiler-path _sup_command "--repl" args "word twice 2 * end\n4 twice puti cr\n" cmd_stdin run ok
    out "8" assert-contains
    out "no effect" assert-not-contains err "no effect" assert-not-contains
end

test "a hook takes the effect above it"
    "import lang/hook.sl
# Runs last.
[* | code:int]
 -> [*]
hook on-last
[* | int] -> [*]
word mine puti end
[* | int] -> [* | int]
hook on-more
[* | int] -> [* | int]
word more 1 + end
word main &mine is on-last &more is on-more 5 on-more on-last 0 end
" "6" prints
    "import lang/hook.sl
[* | int] -> [* | int]
hook on-one
word mine drop end
word main &mine is on-one 5 on-one puti 0 end
" "--no-artifact" compiled
    err "on-one" assert-contains
end

test "a list at the top level of an eval is no effect"
    "import eval.sl
word main \"import stdlib.sl\n[ 4 5 6 ] 16 + @ puti\" eval ignore \"[* | int] -> [* | int]\nword up 1 + end\n3 up puti\" eval ignore
    \"7 puti\n[*] -> [* | int]\nword eight 8 end\n[ 9 ] 8 + @ puti eight puti\" eval ignore 0 end
" "54798" prints
end

test "--docs shows the effect above a word, on one line"
    "p.sl" "# Adds two.
[*, a:int    # the first
  | b:int] -> [* | int]
inline word adds2 + end

    [*] -> [* | int]
    word zz_seven 7 end

[* | n:int]     # over more lines
  -> [* | ptr]
  || [*, ptr
       | int]
  R: ?
word zz_six drop 7 end

# (no effect's bracket: a character)
word opens?
    [ 1 2 ] free
    match
        ['['] => 1 [_] => 0
    end
end

#zz_eight [*] -> [* | n]
word zz_eight 8 end
" write-scratch 2drop
    "p.sl --docs adds2" comp
    out "adds2                    [*, a:int | b:int] -> [* | int]  [" assert-contains
    "p.sl --docs zz_seven" comp
    out "[*] -> [* | int]" assert-contains
    "p.sl --docs zz_six" comp
    out "[* | n:int] -> [* | ptr] || [*, ptr | int]  R: ?  [" assert-contains
    out "zz_eight" assert-not-contains
end

test "an effect in a comment is not read"
    "#wrong [* | n:int] -> [*, a | b]
word wrong drop end
# Runs cmp [*, a:int | b:int] -> [* | order:int].
[* | cmp:ptr] -> [*]
word given drop end
struct Old field done ptr end   # [* | n:int] -> [* | n:int]
word two 1 2 end
word main &two given 5 wrong 0 end
" "--no-artifact --no-effects" compiled
    code 0 assert=
    err "" assert-str=
end

test "compile-time code gives a word an effect in the new form"
    "word more 1 + end
word give \"more\" \"[* | n:int] -> [* | float]\" ct-def-set-kinds drop
    \"more\" ct-def-kinds puts
    \"more\" \"[* | int] -> \" ct-def-set-kinds puti cr end immediate compile-only
give
word main 0 end
" "--no-artifact" compiled ok
    out "[* | n:int] -> [* | float]" assert-contains
    out "\n0\n" assert-contains
end

test "a word with a printf is followed: its format says what it takes"
    "import fmt.sl
[* | n:int] -> [* | int]
word one dup \"n=%d\\n\" printf dup end
word main 1 one drop 0 end
" "'one' leaves 2 cells, [*, int | int], but its effect says 1, [* | int]" says
    "import fmt.sl
[* | n:int] -> [*]
word two \"%d of %s\\n\" printf end
word main \"a\" 1 two 0 end
" "'two' takes 3 cells, but its effect says 1" says
    # (its values have types, and dief does not come back)
    "import fmt.sl
[*, n:int | s:str] -> [* | int]
word three
    let n s:str in
        n 0 < if n \"%d is below 0\" dief end
        n s \"%d%s \" printf n \"%5d\" sprintf let t:str in t.len t str_free end
    end
end
word main 7 \"th\" three puti cr 0 end
" "7th 5\n" prints
end

test "what is beside something of unknown effect is checked"
    # before it: a text chosen at run time, the code of a plain address
    "import fmt.sl
[*, f:str | n:int] -> [*]
word one let f:str n in n 3 > if 1 2 else 1 end drop n f sprintf str_free end end
word main \"%d\" 1 one 0 end
" "'one' leaves the stack -1 on one path and -2 on another where they meet (line 5)" says
    # after it, counted from there
    "[*, p:ptr | n:int] -> [*]
word two let p n in n p call n 3 > if 1 2 3 else 1 end end end
word main &puti 1 two 0 end
" "'two' leaves 2 cells more on one path than on another where they meet (line 4)" says
    # one path goes past it and the other does not, a loop has it, and `depth` is asked: nothing is said
    "import fmt.sl
import debug.sl
[*, p:ptr | n:int] -> [*]
word three let p n in n if n p call else 7 drop end n if n puti end cr end end
[*, p:ptr | n:int] -> [*]
word four let p n in n for i in i p call i 1 > if break end end cr end end
[* | p:ptr] -> [* | n:int]
word five let p in p call depth 0 > if else 0 end end end
word main &puti 1 three &puti 5 four 0 end
" "11\n012\n" prints
end

test "a word with a match is followed through each clause"
    "[* | n:int] -> [* | int]
word one match [1] => 5 [2] => 1 2 [_] => 0 end end
word main 1 one drop 0 end
" "'one' leaves the stack +0 on one path and +1 on another" says
    "[* | s:str] -> [* | int]
word two match [\"a\"] => 5 [_] => end end
word main \"a\" two drop 0 end
" "'two' leaves the stack -2 on one path and -1 on another" says
    # (past every clause: the value is gone and nothing is there for it)
    "[* | n:int] -> [* | int]
word three match [1] => 5 [2] => 6 end end
word main 1 three drop 0 end
" "'three' leaves the stack -1 on one path and +0 on another" says
    "import lang/enum.sl
enum Side left right end
[* | s:Side] -> [* | int]
word turn match [Side.left] => -1 [Side.right] => 1 end end
[* | n:int] -> [* | int]
word more
    match
        [1] => 5
        [2 | 3] => \"ab\" match [\"ab\"] => 7 [_] => 8 end
        [12..20] when 13 < => 3 ret
        [_] => 0
    end
    1 +
end
word main Side.left turn puti 1 more puti 3 more puti 12 more puti 14 more puti 0 end
" "-16831" prints
end

test "a field of a struct that is code says how it is called"
    "struct Table
    field rows int
    field cell (sb:ptr row:int -> ptr)
    field done ptr(Table -> )
end
[* | t:Table] -> [*]
word fin Table.rows@ puti end
word main
    Table.size alloc let t:Table in
        3 t.rows! q( + ) t.cell! &fin t.done!
        2 3 t.cell@ qcall puti t t.done@ call
    end
    0
end
" "53" prints
    "struct Table field done ptr(Table -> ) end
word main Table.size alloc let t:Table in &main t.done! end 0 end
" "but the field `done` of Table is called as ptr(Table -> )" says
    "struct Table field done (Table -> end
word main 0 end
" "closing `)`" says
end

test "an :asm word's output without a register is the input of its letter or name"
    "[*, a:rbx | b:rax] -> [*, b | a]
:asm turn { } ;
[*, p:ptr:rdi | int:rax] -> [*, p:ptr | int:rax]
:asm plus { inc rax } ;
[*, a:rbx | a:rax] -> [* | a:rax]
:asm later { } ;
word main 1 2 turn puti puti \"a\" plus puti u8@ puti 3 4 later puti 0 end
" "122974" prints
end

const LETTERED "import float.sl
type Metre int
[*, a | a] -> [* | bool]
word same == end
[*, a, b | a] -> [* | b]
word mid drop nip end
[* | a] -> [*, a | a]
word twice dup end
[*, x:any | y:any] -> [* | bool]
word loose == end
[*, a:rax | a:rcx] -> [* | bool:rax]
:asm eq {
    cmp rax, rcx
    sete al
    movzx rax, al
} ;
[* | int] -> [* | int]
word next 1 + end
word main CODE 0 end
"

# What the call of a word with letters says (empty: nothing).
[*, code:str | want:str] -> [*]
word lettered
    let c cn w wn in
        LETTERED "CODE" c cn replace
        wn if w wn says else "" compiled ok err "" assert-str= end
    end
end

test-each "one letter is one type, at a call"
    ( "1.5 3 same drop" "'same' takes values of one type for each 'a', but gets a float and an int" )
    ( "1 1.5 2.5 mid drop" "'mid' takes values of one type for each 'a', but gets an int and a float" )
    ( "1.5 3 eq drop" "'eq' takes values of one type for each 'a', but gets a float and an int" )
    ( "8 alloc argc same drop" "but gets a ptr and an int" )
    ( "argc 5 as Metre same drop" "but gets an int and a Metre" )
    ( "1.5 twice next 2drop" "'next' takes int, but gets a float" )
    ( "1 1.5 2 mid next drop" "'next' takes int, but gets a float" )
    # (a literal, 0 for an address, unknown, any)
    ( "5 as Metre 3 same drop 8 alloc 0 same drop 1.5 0 same drop" "" )
    ( "8 alloc @ 1.5 same drop" "" )
    ( "1.5 3 loose drop" "" )
    lettered
end

test "what leaves another type than its letter's"
    "[* | a] -> [* | a]\nword size drop 8 end\nword main 1 size drop 0 end\n"
    "error[effect-wrong]: 'size' leaves an int for its output 'a', the type of an input, whatever that is\n" says
    err "p.sl:3:17" assert-contains
end

test "a type with types in brackets"
    "import float.sl
type List(a) ptr
[* | p:ptr(float)] -> [* | float]
word first @ end
[*, xs:List(a) | i:int] -> [* | a|0]
word nth drop @ end
[*, xs:List(List(int))|0 | int] -> [* | n:int]
word deep nth as List(int) 1 nth as int end
word main 8 alloc let p in 1.5 p swap ! p first 2.0 * float>int puti p as List(int) 0 nth 0 != puti 0 end end
" "31" prints
end

test "a type of the program: type NAME BASE"
    "type Count int
type Range (ptr int)
type Oops int error
[* | Count] -> [* | int]
word shown as int end
[* | r:Range] -> [* | int]
word size nip end
word main 5 as Count shown puti \"abc\" size puti 0 end
" "53" prints
    "type Count int
[* | Count] -> [* | int]
word shown as int end
word main argc shown puti 0 end
" "'shown' takes Count, but gets an int" says
    # (a word of the program's own with that name stays one)
    "word type 3 end
word main type puti 0 end
" "3" prints
end

test "--emit-types: what a word takes and leaves, by its code"
    "import dyn_arr.sl
type Fd int
word sums let a n in 0 n for i in a i 8 * + @ + end end end
word shout puts end
word opens 0 as Fd end
word shows let fd:Fd in fd as int puti end end
word asks let fd in fd shows end end
word same end
word chosen if \"ab\" else \"c\" end end
word main 0 end
" "--emit-types" compiled ok
    out "\tsums\t[*, ptr | int] -> [" assert-contains
    out "\tshout\t[*, ptr | int] -> [*]\n" assert-contains
    out "\topens\t[*] -> [* | Fd]\n" assert-contains
    out "\tasks\t[* | Fd] -> [*]\n" assert-contains
    out "\tsame\t[*] -> [*]\n" assert-contains
    out "\tchosen\t[* | ?] -> [*, ptr | int]\n" assert-contains
end

test "--emit-types: the callers know better than arithmetic"
    "import stdlib.sl
import lang/gvars.sl
global room
word rest 7 band end
word inner + 1 + end
word through 8 inner end
word filled over + 1 - 7 u8! end
word count 7 band end
word main
    room rest puti room through ignore 16 alloc dup 16 filled drop 16 free 5 count puti
    0
end
" "--emit-types" compiled ok
    out "\trest\t[* | ptr] -> [" assert-contains
    out "\tthrough\t[* | ptr] -> [" assert-contains
    out "\tfilled\t[*, ptr | int] -> [* | ptr" assert-contains
    out "\tcount\t[* | int] -> [* | int" assert-contains
end

test-each "--emit-types: words whose effect is written alike have types of their own" ( "[* | any] -> [* | any]" ) ( "[* | a] -> [* | b]" )
    let e en in
        "import float.sl\nimport lang/gvars.sl\nglobal room\n" e en str_cat "\nword one @ end\n" str_cat
        e en str_cat "\nword two 1 + end\n" str_cat e en str_cat "\nword three 2.0 f+ end\n" str_cat
        "word main room one drop 5 two drop 1.0 three drop 0 end\n" str_cat
    end
    "--emit-types" compiled ok
    out "\tone\t[* | ptr] -> [" assert-contains
    out "\ttwo\t[* | int] -> [* | int]\n" assert-contains
    out "\tthree\t[* | float] -> [* | float]\n" assert-contains
end

test "an :asm word with an empty body has the operands of its effect"
    "[*, int | int] -> [*]
:asm none { } ;
[*, a | any] -> [* | a]
inline :asm first { } ;
[*] -> [* | f:int|Errno:rax]
:asm fails { mov rax, -2 } ;
type Errno int error
# (another name says what the cell is now)
[* | sb:int] -> [* | text:ptr]
:asm renamed { } ;
[* | int] -> [* | ptr]
:asm retyped { } ;
word main 5 1 2 none 6 first puti fails as int puti 7 retyped as int renamed as int puti 0 end
" "5-27" prints
end

test "the words compile-time code emits have effects too"
    "word maker
    `[*, int | int] -> [* | int] word plus4 + 4 + end [* | int:rbx] -> [* | int:rbx] :asm twice { add rbx, rbx } ;` emit
end immediate compile-only
maker
word main 1 2 plus4 twice puti cr 0 end
" "14\n" prints
end

test "compile-time code gives an effect as one token"
    "word maker
    ct-parser-consume let t in
        list-new
        \"[*, a:int:rbx | b:int:rax] -> [* | int:rbx]\" t swap token-with-lexeme list-append
        \":asm\" t swap token-with-lexeme list-append
        t list-append
        \"{\" t swap token-with-lexeme list-append
        \"add rbx, rax\" t swap token-with-lexeme list-append
        \"}\" t swap token-with-lexeme list-append
        \";\" t swap token-with-lexeme list-append
        ct-parser-inject
    end
end immediate compile-only
maker plus3
word main 1 2 plus3 puti cr 0 end
" "3\n" prints
end

# The program BODY, whose `back` tells the 14 tokens before `word w`.
[* | body:str] -> [* | own text:str]
word tokens-of
    let body:str in
        "word back
    ct-parser-get-pos \"\"
    let here s in
        14 for i in
            here 16 - i + ct-parser-set-pos drop s ct-parser-consume token-lexeme string-append \"|\" string-append s!
        end
        here ct-parser-set-pos drop
        s ct-parser-error
    end
end immediate compile-only
" body str_cat "\nword w back end\nword main 0 end\n" str_cat
    end
end

test "its tokens have positions, as any"
    "[* | int] -> [* | n:int]\nword one 1 + end" tokens-of "int|]|->|[|*|||n:int|]|word|one|1|+|end|word|" says
    "[* | int:rax] -> [* | n:int:rax]\n:asm one { inc rax } ;" tokens-of "]|->|[|*|||n:int:rax|]|:asm|one|{|inc rax |}|;|word|" says
end

test "a program with `...` in an effect: a crash names its places"
    "[*, ... | n:int] -> [*]\nword any-of drop end\n[* | p:ptr] -> [* | int]\nword look @ end\nword main 0 as ptr look 0 end\n" "--check-memory" compiled ok
    "p" exe-out 2drop
    err "word look at p.sl:6" assert-contains
end

test "a template's effect with a private type of the file that makes it"
    # (its full name, FILE.sl:NAME, is no NAME:TYPE; shapes.sl has one of that name)
    "shapes.sl" "import stdlib.sl\nimport lang/template.sl\nstruct Extra field n i32 end\ntemplate Pair(A B)\n    struct Pair field a A* field b B end\n    [*, A | y:B] -> [* | p:Pair]\n    word Pair.of Pair.size alloc let x:A y:B p:Pair in x p.a! y p.b! p end end\nend\n" write-scratch 2drop
    "import stdlib.sl\nimport shapes.sl as P\nimport lang/template.sl\nprivate\nstruct Extra field z i64 end\ntype Sec int\nmake SP P.Pair(Extra Sec)\nend\nword main Extra.size alloc 2 as Sec SP.of SP.b@ as int puti cr 0 end\n" "" compiled ok
    err "" assert-str=
    "p" exe-out "2\n" assert-str=
end

test "the REPL's :type and :doc show the effect above a word"
    scratch "selfhost/l2s" root-path _sup_command "--repl" cmd_arg
    "import core/linux.sl\n# One more.\n[* | n:int]\n  -> [* | int]\nword inc 1 + end\n:type inc\n:doc inc\n:effect inc\n:quit\n" cmd_stdin run
    out "\n    [* | n:int] -> [* | int]\n    word inc 1 + end\n" assert-contains
    out "inc [* | n:int] -> [* | int]\nOne more.\nl2> [* | n:int] -> [* | int]\n" assert-contains
end

test "ct-def-kinds writes code with its effect"
    "[*, cmp:(int int -> int) | f:ptr(int -> )] -> [* | (int -> int)]
word sorted 2drop q( 1 + ) end
word show \"sorted\" ct-def-kinds puts end compile-only
compile-time show
word main 0 end
" "--no-artifact" compiled ok
    out "[*, cmp:(int int -> int) | f:ptr(int -> )] -> [* | (int -> int)]\n" assert-contains
end

test "compile-time code with a `for i` is checked against its effect"
    "ct.sl" "import stdlib.sl\n[*, st:any | d:any] -> [* | why:any]\nword q\n    let st d in\n        4 for i in i 3 == if 5 6 ret end end\n    end\n    0\nend\ncompile-only\nword main 0 end\n" write-scratch 2drop
    scratch l2s-in "ct.sl --no-cache --check" args run code 1 assert=
    err "error[effect-wrong]: 'q' returns with different stack effects: -1 (at its end), +0 (at line " assert-contains
    # (right, with a string that a program's word takes as two cells)
    "ct.sl" "import stdlib.sl\n[* | name:any] -> [* | n:any]\nword q\n    0 let name n in\n        3 for i in name strlen_of i + n+! end\n        3 for i in \"  \" i int>string string-append ewrite_buf end\n        n\n    end\nend\ncompile-only\n[*, a:ptr | n:int] -> [* | n:int]\nword strlen_of nip end\nword main 0 end\n" write-scratch 2drop
    scratch l2s-in "ct.sl --no-cache --check" args run code 0 assert= err "" assert-str=
end

test "a foreach over what gives its elements one by one is checked"
    "fe.sl" "import stdlib.sl\nimport bufio.sl\n[* | r:BufReader] -> [* | n:int]\nword none let r:BufReader in r foreach let l:str in l puts end end end end\n[* | r:BufReader] -> [*]\nword each-one let r:BufReader in r foreach let l:str in l end end end end\nword main 0 end\n" write-scratch 2drop
    scratch l2s-in "fe.sl --no-cache --check" args run code 1 assert=
    err "error[effect-wrong]: 'none' leaves 0 cells, but its effect says 1" assert-contains
    err "error[effect-wrong]: 'each-one' has a loop at line 6 that leaves 2 cells a round" assert-contains
    # (right, with a `?ret` and a `ret` out of the loop)
    "fe.sl" "import stdlib.sl\nimport bufio.sl\nimport set.sl\nimport except.sl\n[* | l:str] -> [*, n:int | err:Err]\nword num let l:str in l.len 0 == if EINVAL fail-ret end l.len 0 end end\n[* | r:BufReader] -> [*, n:int | err:Err]\nword sum let r:BufReader in 0 let all in r foreach let l:str in l num ?ret all+! end end all 0 end end end\n[*, s:Set(int) | x:int] -> [* | bool]\nword in-it let s:Set(int) x in s foreach let m in m x == if 1 ret end end end 0 end end\nword main 0 end\n" write-scratch 2drop
    scratch l2s-in "fe.sl --no-cache --check" args run code 0 assert= err "" assert-str=
end

test "what always fails when it runs is an error"
    # (a local with a type, given another one; a main that takes what is not there)
    "se.sl" "import stdlib.sl\nimport dyn_arr.sl\n[*] -> [*]\nword a [ 1 2 ] let p:List(int) in p da_len puti end end\nword main a 0 end\n" write-scratch 2drop
    scratch l2s-in "se.sl --no-cache --no-artifact" args run code 1 assert=
    err "error[warning-kinds]: 'p' is a List(int); an Arr is stored in it" assert-contains
    "se.sl" "import stdlib.sl\nimport fmt.sl\nword main \"%d %s\\n\" printf 0 end\n" write-scratch 2drop
    scratch l2s-in "se.sl --no-cache --no-artifact" args run code 1 assert=
    err "error[warning-stack-effect]: 'main' takes 3 cells that nothing has put there" assert-contains err "se.sl:3:" assert-contains
end

test "the body of a test is checked as a word that takes and leaves nothing"
    "tb.sl" "import stdlib.sl\nimport test.sl\nimport str.sl\n[* | n:int] -> [* | ptr|0]\nword place let n in n if \"x\" drop else 0 as ptr end end end
test \"wrong\"\n    \"a b\" ' ' cut_char let name:str rest:str found in name puts end\nend
test \"what may be nothing\" 0 place u8@ puti end
suite \"with a value\"\nbefore-each 5 end\nafter-each drop end\ntest \"has it\" dup 5 assert= end\n" write-scratch 2drop
    scratch l2s-in "tb.sl --no-cache --no-artifact" args run code 1 assert=
    # (that it takes one too many is a warning: the word it tests may be unfinished)
    err "warning[effect-wrong]: the test takes 1 cell, and is to leave the stack as it was; line 7 takes more than there is\n" assert-contains err "tb.sl:6:1" assert-contains
    err "error[warning-kinds]: 'rest' is a str; an int is stored in it" assert-contains
    err "may leave 0" assert-not-contains
    "tb.sl" "import stdlib.sl\nimport test.sl\nimport str.sl\ntest \"right\" \"a b\" ' ' cut_char 2drop \"a\" assert-str= end\n" write-scratch 2drop
    scratch l2s-in "tb.sl --no-cache --no-artifact" args run code 0 assert= err "" assert-str=
end

test "a word defined again is checked as it is now"
    "tw.sl" "import stdlib.sl\n[*] -> [* | n:int]\nword q 1 end\n[*] -> [* | n:int]\nword q 1 2 end\nword main 0 end\n" write-scratch 2drop
    scratch l2s-in "tw.sl --no-cache" args run code 1 assert=
    err "error[effect-wrong]: 'q' leaves 2 cells" assert-contains
end

# Compile-time code that faults is an error at its place, also when it has put
# other addresses in the registers of the stacks.
test-each "a fault in asm code run at compile time"
    ( "ud2" "ct-memory-fault]: compile-time code ran what is no instruction" )
    ( "xor eax, eax\n xor ecx, ecx\n cqo\n idiv rcx" "ct-argument-invalid]: integer division overflow or division by zero" )
    ( "xor eax, eax\n mov rax, [rax]" "ct-memory-fault]: compile-time code read or wrote memory" )
    ( "mov r12, 5\n xor r13d, r13d\n xor esp, esp\n push rax" "ct-memory-fault]: compile-time code read or wrote memory" )
    let asm:str told:str in
        "fa.sl" asm "import stdlib.sl\n[*] -> [*]\n:asm low {\n %s\n} ;\n[*] -> [*]\nword go low end\ncompile-only\ncompile-time go\nword main 0 end\n" sprintf write-scratch 2drop
        scratch l2s-in "fa.sl --no-cache --no-artifact" args run code 1 assert=
        err told assert-contains
        err "fa.sl:" assert-contains
    end
end
