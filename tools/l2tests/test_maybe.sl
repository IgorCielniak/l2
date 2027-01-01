# -W maybe: a result that may be 0 or an error, as the word's effect says it, used
# without a test; what counts as a test, and what the check is silent about.
#
#   selfhost/l2s tools/l2tests/test_maybe.sl -o build/l2tests/test_maybe
#   build/l2tests/test_maybe

import ./support.sl

const MB_LIB "import stdlib.sl
import hma.sl
import str.sl
import lang/match_name.sl
import lang/is.sl
import lang/short_circuit.sl
import test.sl
struct Node
    field x int
    field next Node*
end
[* | int] -> [* | ptr|0]
word look dup 0 == if drop 0 else halloc end end
[* | int] -> [* | Node|0]
word node look as Node end
[* | int] -> [* | int|Err]
word num dup 0 < if ret end 1 + end
[* | int] -> [*, ptr|0 | int]
word text look 5 end
[* | ptr] -> [*]
word want 0 ! end
[* | ptr|0] -> [*]
word may drop end
[* | ptr|0] -> [*]
word asks dup if as int puti else drop end end
"

# What the compiler says of the words with -W OPTION: "LINE:COLUMN MESSAGE" each.
[*, option:ptr, option_len:int, text:ptr | text_len:int] -> [*, addr:ptr | len:int]
word told
    let o on a n in
        "lib.sl" MB_LIB write-scratch 2drop
        "import lib.sl\n" a n str_cat "\nword main 0 end\n" str_cat let t tn in
            "maybe.sl" t tn write-scratch 2drop
        end
        scratch l2s-in "maybe.sl --no-cache --check -W " o on str_cat args run
    end
    256 strbuf_new err lines let sb sl in
        sl strlist_len for i in
            sl i strlist_get let a n in
                a n "[warning-maybe]: " index_of let k in
                    k 0 >= if
                        sl i 1 + strlist_get ':' split_char let at in
                            sb at 1 strlist_get strbuf_append ":" strbuf_append at 2 strlist_get strbuf_append
                            " " strbuf_append a k 17 + + n k 17 + - strbuf_append "\n" strbuf_append drop
                        end
                    end
                end
            end
        end
        sb strbuf_detach
    end
end

[*, text:ptr | text_len:int] -> [*]
word silent "maybe" 2swap told "" assert-str= code 0 assert= end

test "a result that may be 0, used without a test"
    "maybe" "[*] -> [*]\nword a 1 look @ puti end" told
    "3:15 `look` may leave 0 (nothing found) here: test it before `@`\n" assert-str=
    "maybe" "[*] -> [*]\nword a 1 look let p in p @ puti p @ puti end end" told
    "3:26 `look` may leave 0 (nothing found) here: test it before `@`\n" assert-str=
    "maybe" "[*] -> [*]\nword a 1 node let n:Node in\n n.x@ puti end end" told
    "4:2 `node` (line 3) may leave 0 (nothing found) here: test it before `Node.x@`\n" assert-str=
    "maybe" "[*] -> [*]\nword a 1 look 5 ! end" told "test it before `!`" assert-contains
    "maybe" "[*] -> [*]\nword a 1 look want end" told "test it before `want`" assert-contains
end

test "a result that may be an error, used without a test"
    "maybe" "[*] -> [*]\nword a 1 num 3 + puti end" told
    "3:16 `num` may leave an error (a negative number) here: test it before `+`\n" assert-str=
    "maybe" "[*] -> [*]\nword a 1 num halloc hfree end" told "test it before `halloc`" assert-contains
end

test "tested on one way only, and used where it is 0"
    "maybe" "[* | int] -> [*]\nword a let c in 1 look let p in c if p 0 == if ret end end p @ puti end end end" told "3:62 " assert-starts-with
    "maybe" "[*] -> [*]\nword a 1 look dup 0 == if @ puti else drop end end" told "3:27 " assert-starts-with
end

test "a value returned: the word's own effect says so"
    "maybe" "[*] -> [* | ptr]\nword a 1 look end" told
    "`look` may leave 0 (nothing found), and `a` returns it: write `T|0` in its effect, or test it before" assert-contains
    "maybe" "[*] -> [* | int]\nword a 1 num dup 0 < if ret end 4 + end" told
    "`num` may leave an error (a negative number), and `a` returns it: write `T|Err` in its effect, or test it before" assert-contains
    "[*] -> [* | ptr|0]\nword a 1 look end\n[*] -> [* | int|Err]\nword b 1 num dup 0 < if ret end 4 + end\n[*] -> [*, int | err:Err]\nword c 1 num checked ?ret 4 + 0 as Err end" silent
end

test-each "what is a test"
    ( "1 look dup if @ puti else drop end" )
    ( "1 look let p in p 0 == if ret end p @ puti end" )
    ( "1 look let p in p not if 1 exit end p @ puti end" )
    ( "1 look let p in p 0 != and-if p @ end puti end" )
    ( "1 look let p in p 0 == or-if p @ end puti end" )
    ( "1 look match [0] => [_ q] => q @ puti end" )
    ( "1 look dup is? [0] if drop else @ puti end" )
    ( "1 look let p in while p do p @ p! end end" )
    ( "5 for i in i look let p in p 0 == if continue end p @ puti end end" )
    ( "1 look let p in p assert-true p @ puti end" )
    ( "1 look let p in p 0 assert!= p @ puti end" )
    ( "1 num dup 0 < if drop else 3 + puti end" )
    ( "1 num let r in r is? [0..9] if r 4 + puti end end" )
    ( "1 num let r in r 0 assert>= r 4 + puti end" )
    ( "1 num let r in r -2 == if ret end r 1 + puti end" )
    let a n in
        "[*] -> [*]\nword a " a n str_cat " end" str_cat silent
    end
end

test "what is no use, and `as T`: it is there"
    "[*] -> [*]\nword a 1 look may end" silent
    "[*] -> [*]\nword a 1 look asks end" silent
    "[*] -> [*]\nword a 1 look 0 != puti 1 look as int puti end" silent
    "global g\n[*] -> [*]\nword a 1 look g! end" silent
    # (the address of a text with its length: `0 0` is the empty one)
    "[*] -> [*]\nword a 1 text puts end" silent
    "[*] -> [*]\nword a 1 text let a n in n if a n puts end end end" silent
    # (tested on all ways that meet: a flag the check does not follow may say which it was)
    "[*] -> [*]\nword a 1 look let p in p if p @ else 0 end if p @ puti end end end" silent
    "[*] -> [*]\nword a 1 look let p in p if 1 puti end p @ puti end end" silent
    "[*] -> [*]\nword a 1 node as Node let n:Node in n.x@ puti end end" silent
end

test "an input that takes an error: `ptr|Err`"
    "[*] -> [* | ptr|Err]\nword opened -5 as ptr end\n[* | ptr|Err] -> [*]\nword shut drop end\n[*] -> [*]\nword a opened shut end" silent
    "maybe" "[* | ptr|Err] -> [*]\nword shut drop end\n[*] -> [*]\nword a 1 look shut end" told "`look` may leave 0" assert-contains
end

# (its effect is given by html.sl, not written above it)
test "a page's value that may be 0"
    "page.sl" "import web/html.sl\nstruct T field a int end\n[* | n:int] -> [* | t:T|0]\nword find let n in n if T.size halloc as T else 0 as T end end end\npage p(t:T|0)\n{t if}{t.a@}{end}\nend\npage q(t:T)\n{t.a@}\nend\n[*] -> [*]\nword main 64 strbuf_new let sb in 0 find sb p 1 find sb q sb strbuf_free end end\n" write-scratch 2drop
    scratch l2s-in "page.sl --no-cache --check" args run
    err "before `q`" assert-contains
    err "before `p`" assert-not-contains
end

test "on by itself, and turned off"
    "maybe" "[*] -> [*]\nword a 1 look @ puti end" told 2drop
    scratch l2s-in "maybe.sl --no-cache --check" args run err "warning-maybe" assert-contains
    scratch l2s-in "maybe.sl --no-cache --check -W no-maybe" args run err "" assert-str=
    scratch l2s-in "maybe.sl --no-cache --check -W no-all" args run err "" assert-str=
    scratch l2s-in "maybe.sl --no-cache --check -W no-maybe -W maybe" args run err "warning-maybe" assert-contains
    # (-W memory is another check: each goes off alone)
    scratch l2s-in "maybe.sl --no-cache --check -W memory -W no-maybe" args run err "" assert-str=
    scratch l2s-in "maybe.sl --no-cache --check -W no-memory" args run err "warning-maybe" assert-contains
    scratch l2s-in "maybe.sl --no-cache --check --Werror" args run code 1 assert= err "error[warning-maybe]" assert-contains
end
