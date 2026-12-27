# `l2 extract` (tools/l2extract.sl, built by selfhost/l2s): code made a word
# from the terminal, and whether the words it touched do what they did: the
# findings of the lint `repeated`, a change shown and written, and the check's
# answers (the same code, no difference found, different, not checked).  What
# can be extracted is test_extract.sl's, what is found test_lints.sl's.

import ./tools_support.sl

global g_tool       # the tool (a path), built by before-all
global g_tool_n

word tool-path "l2extract" scratch-path end

before-all
    "selfhost/l2s" root-path exists? not if ret end
    tool-path str_copy g_tool_n! g_tool!
    root "selfhost/l2s" root-path _sup_command "tools/l2extract.sl" root-path cmd_arg "--no-cache" cmd_arg
    "-o" cmd_arg g_tool @ g_tool_n @ cmd_arg 300000 cmd_timeout run
    code if "building tools/l2extract.sl failed:\n" err str_cat eputs end
end

#extract [*, arguments | arguments_len] -> [*]
# The tool in the scratch directory.
word extract
    let a n in
        "selfhost/l2s" root-path "the compiler the tool is built by" require
        scratch g_tool @ g_tool_n @ _sup_command a n args "--compiler" cmd_arg "selfhost/l2s" root-path cmd_arg
        "--l2" cmd_arg "l2" root-path cmd_arg "L2_ROOT" root cmd_env 240000 cmd_timeout run
        # (nothing stays beside the file)
        scratch listdir
        let d in
            d dl_len for i in d i dl_name ".l2extract" starts_with? if "a copy was left there" fail-test end end
            d dl_free
        end
    end
end

const PRICES "import stdlib.sl

#area [*, x:int | y:int] -> [* | n:int]
word area
    let x y in
        x y > if x 3 * y 5 * + dup 9 < if drop 9 end dup 100 > if drop 100 end else 0 end
    end
end

#price [*, x:int | y:int] -> [* | n:int]
word price
    let x y in
        x 3 * y 5 * + dup 9 < if drop 9 end dup 100 > if drop 100 end 7 +
    end
end

#limit [* | n:int] -> [* | n:int]
word limit 0 max 50 min dup 25 == if drop 0 end dup 13 == if drop 1 end end

#third [*, x:int | y:int] -> [* | n:int]
word third
    let x y in
        x y + 0 max 50 min dup 25 == if drop 0 end dup 13 == if drop 1 end
        x 3 * y 5 * + dup 9 < if drop 9 end dup 100 > if drop 100 end *
    end
end

word main 5 3 area puti 1 2 price puti 4 5 third puti cr 0 end
"

#prices [*] -> [*]
word prices "p.sl" PRICES write-scratch 2drop end

test "the findings, numbered, with their places"
    prices "--repeated p.sl" extract ok
    out "1. 21 tokens that are here 3 times: a word `[*, x | y] -> [* | y]` saves 25\n     p.sl:6:18  x y > if x 3 *" assert-contains
    out "\n     p.sl:13:9\n     p.sl:24:9\n2. 18 tokens that are the body of 'limit': call it (17 tokens fewer)\n     p.sl:23:15" assert-contains
    "q.sl" "import stdlib.sl\nword main 0 end\n" write-scratch 2drop
    "--repeated q.sl" extract ok out "nothing is repeated\n" assert-str=
    # (a file of a stdlib too, of which the lint alone tells nothing)
    "stdlib" mkdir-scratch 2drop "stdlib/own.sl" PRICES write-scratch 2drop
    "--repeated stdlib/own.sl" extract ok out "\n     stdlib/own.sl:13:9\n" assert-contains
end

@timeout 300000
test "one made a word: the diff, the same code, and written only when asked"
    prices "--repeated p.sl 1 cost" extract ok
    out "3 places in p.sl\n" starts_with? assert-true
    out "+ [*, x:int | y:int] -> [* | x2:int]\n+ word cost\n" assert-contains
    out "-         x 3 * y 5 * + dup 9 < if drop 9 end dup 100 > if drop 100 end 7 +\n+         x y cost 7 +\n" assert-contains
    out "\nsame code: area, price, third compile to what they were, with cost inlined\n" assert-contains
    "p.sl" read-scratch PRICES assert-str=
    "--repeated p.sl 1 cost --write --inline" extract ok out "\nwritten\n" assert-contains
    "p.sl" read-scratch "\ninline word cost\n    let x y in\n" assert-contains
    # (the other finding is number 1 now: the body of a word there is)
    "--repeated p.sl 1 --write" extract ok out "\nsame code: third compiles to what it was, with limit inlined\n" assert-contains
    "p.sl" read-scratch "        x y + limit\n        x y cost *\n" assert-contains
    "p.sl" read-scratch "word limit 0 max 50 min dup" assert-contains
    "--repeated p.sl" extract ok out "nothing is repeated\n" assert-str=
end

@timeout 300000
test "any code of the file: its lines, or places"
    prices "p.sl 23:9-23:13 sum" extract ok
    out "+         x y sum 0 max 50 min" assert-contains
    prices "p.sl 13:9-13:21 part --no-check" extract ok
    out "3 places in p.sl\n" starts_with? assert-true
    prices "p.sl 13:9-13:21 part --no-check --here --write" extract ok
    out "1 place in p.sl\n" starts_with? assert-true
    "p.sl" read-scratch "x y > if x 3 * y 5 * + dup 9" assert-contains
end

@timeout 300000
test "the new word stands above the effect of the word it is taken from"
    "p.sl" "import stdlib.sl

# Doc of f.
[*, a:int | b:int] -> [* | int]
word f
    let a b in a b * 1 + end
end
word main 1 2 f puti 0 end
" write-scratch 2drop
    "p.sl 6:16-6:25 part --write" extract ok
    "p.sl" read-scratch "import stdlib.sl\n\n[*, a:int | b:int] -> [* | x:int]\nword part * 1 + end\n\n# Doc of f.\n[*, a:int | b:int] -> [* | int]\nword f\n" assert-starts-with
end

@timeout 300000
test "code with the name a match clause gives the value"
    "m.sl" "import stdlib.sl
import match_name.sl

#worth [* | c:int] -> [* | n:int]
word worth
    match
        ['0'..'9' c] => c '0' - 3 * 7 + c bxor
        [* c] when c 200 > c 300 < and => c 9 +
        [_] => -1
    end
end

#first [* | s:str] -> [* | n:int]
word first match [\"a\" s] => s.len [_ s] => s.ptr s.len + u8@ drop s.len 5 * 3 + end end

word main '7' worth puti \"abc\" first puti cr 0 end
" write-scratch 2drop
    "m.sl 7:25-7:47 code" extract ok
    out "['0'..'9' c] => c code\n" assert-contains
    out "\nsame code: worth compiles to what it was, with code inlined\n" assert-contains
    "m.sl 8:20-8:38 near" extract ok
    out "[* c] when c near => c 9 +\n" assert-contains
    # (a str: a match on strings)
    "m.sl 14:45-14:67 some" extract ok
    out "+     let s:str in\n" assert-contains
    out "\nsame code: first compiles to what it was, with some inlined\n" assert-contains
end

@timeout 300000
test "code before and in an and-if"
    "a.sl" "import stdlib.sl
import short_circuit.sl

#near [*, a:int | b:int] -> [* | r:int]
word near
    let a b in
        a b - 0 < or-if a b - a b * + 9 < end if 1 else 2 end
    end
end

word main 3 4 near puti 0 end
" write-scratch 2drop
    "a.sl 7:25-7:41 far" extract ok
    out "a b - 0 < or-if a b far end if 1" assert-contains
    out "\nsame code: near compiles to what it was, with far inlined\n" assert-contains
end

@timeout 300000
test "code with an is?, whose elements name a local"
    "a.sl" "import stdlib.sl
import is.sl

#ends [*, a:int | c:int] -> [* | r:int]
word ends
    let a c in
        c is? ['a'..'z' | '_' | a] c 9 == or if 1 else 2 end
    end
end

word main 3 4 ends puti 0 end
" write-scratch 2drop
    "a.sl 7:9-7:44 end?" extract ok
    out "[*, a:int | c:int] -> [* | flag:flag]" assert-contains
    out "\nsame code: ends compiles to what it was, with end? inlined\n" assert-contains
end

@timeout 300000
test "--check: each word is the same, alike, different, or not checked and why"
    "o.sl" "import stdlib.sl
import str.sl
import fs.sl

#total [* | n:int] -> [* | s:int]
word total let n in 0 n 0 max 200 min 1 + for i in i + end end end

#peek [* | p:ptr] -> [* | n:int]
word peek @ 1 + end

#saved [* | n:int] -> [* | n:int]
word saved \"/tmp/none\" 65 420 open_file close ignore 1 + end

#start [* | s:str] -> [* | c:int]
word start let a n in n if a u8@ else 0 end end end

#raw [* | s:str] -> [* | c:int]
word raw drop u8@ end

#dead [* | n:int] -> [* | n:int]
word dead drop 0 @ end

#__own [* | n:int] -> [* | n:int]
word __own 3 & 1 + end

word main 3 total puti 2 __own puti 0 end
" "3 & 1 +" "3 band 1 +" replace write-scratch 2drop
    "o.sl" read-scratch "word start let a n in n if a u8@ else 0" "word start let a n in n 0 != if a u8@ 1 + 1 - else 0 5 *" replace
    "n.sl" 2over write-scratch 2drop
    "--check o.sl n.sl" extract ok out "same code: start compiles to what it was\n" assert-str=
    "drop u8@ end" "drop u8@ 3 * 3 / end" replace
    "n.sl" 2over write-scratch 2drop
    "--check o.sl n.sl --time 2" extract ok
    out "no difference found: start, raw\n  start: the same code\n  raw: no difference in " starts_with? assert-true
    out " runs (with some inputs it fails, as before)\n" assert-contains
    "for i in i + end" "for i in 2 * i + i - end 0 !=" replace "@ 1 + end" "@ 2 + end" replace "ignore 1 +" "ignore 2 +" replace
    "drop 0 @" "drop 8 @" replace "3 band 1 +" "3 band 5 bxor" replace
    "n.sl" 2swap write-scratch 2drop
    "--check o.sl n.sl --time 6" extract code 1 assert=
    out "different: total, __own do something else now\n  total: total: does not do what total__before does\n" starts_with? assert-true
    out "\n        1 total\n" assert-contains
    out "\n  peek: cannot make values for `p` of peek: it is a plain ptr" assert-contains
    out "\n  saved: it does more than compute (open, for writing)\n" assert-contains
    out "\n  dead: it fails with every input tried (segmentation fault in word @)\n" assert-contains
    out "\n  __own: __own: does not do what __own__before does\n" assert-contains
    # (a difference: nothing is written)
    "--check o.sl o.sl" extract ok out "same code: no word differs\n" assert-str=
end

@timeout 300000
test "--check: a file that needs another"
    "part.sl" "#twice [* | n:int] -> [* | n:int]\nword twice helper dup + end\n" write-scratch 2drop
    "new.sl" "#twice [* | n:int] -> [* | n:int]\nword twice helper 2 * end\n" write-scratch 2drop
    "whole.sl" "import stdlib.sl\n#helper [* | n:int] -> [* | n:int]\nword helper 1 + end\nimport ./part.sl\nword main 3 twice puti 0 end\n" write-scratch 2drop
    "--check part.sl new.sl" extract code 2 assert=
    out "not checked: it does not compile by itself: unknown word 'helper'\n" assert-str=
    "--check part.sl new.sl --at part.sl --program whole.sl --time 1" extract ok
    out "twice" assert-contains out "not checked" contains? assert-false
    "other.sl" "word main 0 end\n" write-scratch 2drop
    "--check part.sl new.sl --at part.sl --program other.sl" extract code 2 assert=
    out "not checked: other.sl does not import the file itself\n" assert-str=
end

test "a local whose address is taken"
    "a.sl" "import stdlib.sl
#set [* | p:ptr] -> [*]
word set 9 ! end
word go
    5 6 let n m in
        &n set
        n m + puti cr
        7 let k in
            &k set
            k puti cr
        end
    end
end
word main go 0 end
" write-scratch 2drop
    "a.sl 6 part" extract code 2 assert= err "the address of 'n' is taken (&n): the new word would have a copy of it" assert-contains
    "a.sl 7 part" extract code 2 assert= err "the address of 'n' is taken" assert-contains
    # (one of the code moved is no matter)
    "a.sl 8-11 part" extract ok out "&k set" assert-contains
end

test "a local of the word that NAME+! adds to"
    "a.sl" "import stdlib.sl
word go
    0 5 let sum n in
        n for i in
            i 1 + sum+!
            i dup * sum+!
        end
        sum puti cr
    end
end
word main go 0 end
" write-scratch 2drop
    "a.sl 5-6 bump" extract ok
    out "+     let sum i in\n+         i 1 + sum+!\n+         i dup * sum+!\n+         sum\n" assert-contains
    out "+             sum i bump sum!" assert-contains
end

@timeout 300000
test "what cannot be done is said"
    prices "--repeated p.sl 7 x" extract code 2 assert= err "there is no number 7" assert-contains
    "--repeated p.sl 1 dup" extract code 2 assert= err "there is a word 'dup' already" assert-contains
    "--repeated p.sl 1" extract code 2 assert= err "a new word needs a name" assert-contains
    "--repeated none.sl" extract code 2 assert= err "none.sl: " assert-contains
    "p.sl 2 part" extract code 2 assert= err "no code is selected" assert-contains
    "p.sl 1x part" extract code 2 assert= err "LINES is 12, 12-15 or 12:5-14:20" assert-contains
    "--what" extract code 2 assert= err "there is no option --what" assert-contains
    "--help" extract ok out "l2 extract --repeated FILE" assert-contains
end
