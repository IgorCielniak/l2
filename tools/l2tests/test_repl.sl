# The REPL of the compiler under test (support.sl's compiler-path) on a
# terminal: line editing (the cursor keys, Backspace, Ctrl-A/E/U/W), the
# history (Up, and the file it is kept in), Tab completion (one candidate
# put in, several listed), Ctrl-C dropping a definition being typed,
# Ctrl-D ending the session, output without a newline kept before the next
# prompt.  The REPL runs on a pseudo-terminal this test
# opens (/dev/ptmx), in the scratch directory; a key is sent, then the
# output read until it has been quiet a while.
#
#   selfhost/l2s tools/l2tests/test_repl.sl -o build/l2tests/test_repl
#   build/l2tests/test_repl

import ./tools_support.sl
import ./repl_support.sl

test "editing a line and the history"
    "--repl" pty-start
    let p in
        p "2 3 +\r" pty-send
        # (Up twice brings back "2 3 +"; the 3 replaced by a 4)
        p "\e[A\e[D\e[D" pty-send
        p 127 pty-key
        p "4\r" pty-send
        p ":stack\r" pty-send
        p pty-text "<2> 5:int 6:int\n" assert-contains
        # (Ctrl-A goes to the start, Ctrl-E to the end, Ctrl-U deletes to
        # the start, Ctrl-W the word before the cursor)
        p "10 20" pty-send p 1 pty-key p "7 " pty-send p 5 pty-key p " +\r" pty-send
        p ":stack\r" pty-send
        p pty-text "<4> 5:int 6:int 7:int 30:int\n" assert-contains
        p "junk" pty-send p 21 pty-key p "1 2 junk" pty-send p 23 pty-key p "+\r" pty-send
        p ":stack\r" pty-send
        p pty-text "<5> 5:int 6:int 7:int 30:int 3:int\n" assert-contains
        p pty-end 0 assert=
    end
    "build/repl_history" scratch-path exists? assert-true
    "build/repl_history" read-scratch "2 3 +\n2 4 +\n:stack\n" assert-contains
end

test "output without a newline stays before the next prompt"
    # (`2 puti` leaves the cursor after the 2: the prompt's line editor
    # redraws its line from its start, so it first writes a line of spaces
    # (the terminal's width, 80 when it gives none) and a carriage return,
    # which wrap past the 2 to a line of their own)
    "--repl" pty-start
    let p in
        p "1 1 + puti\r" pty-send
        p 16 + @ dup strbuf_data swap strbuf_len
        "2" "                                                                                \r" str_cat
        assert-contains
        p "\"hi\" puts\r" pty-send
        p pty-text "hi\n" assert-contains
        p pty-end 0 assert=
    end
end

test "a block word's definition over more lines and its blocks in the REPL"
    "import core/control.sl
block-word xif   branch_zero if_false
    => label if_false ;
block-word xif after xelif   branch_zero if_false
    => label if_false label if_end ;
block-word xelif after xif then xif   jump if_end label if_false ;
block-word xbegin loop begin again_end then xagain   label begin ;
block-word xagain after xbegin   jump begin label again_end ;
0 xif 1 puti cr
xelif 1 xif
22 puti cr
end
0 xbegin
1 + dup 33 == xif break end
xagain puti cr
" piped
    out "22\n" assert-contains out "33\n" assert-contains out+err "error" count_of 0 assert=
end

test "the stack after each line (:autostack)"
    "--repl" pty-start
    let p in
        p ":autostack\r" pty-send
        p pty-text "the stack after each line: on" assert-contains
        p "2 3\r" pty-send
        p pty-text "<2> 2:int 3:int\n" assert-contains
        p "word sq dup * end\r" pty-send
        p "+ sq\r" pty-send
        p pty-text "<1> 25\n" assert-contains
        p ":autostack off\r" pty-send
        p pty-text "the stack after each line: off" assert-contains
        p pty-end 0 assert=
    end
end

test "an effect above a word, over lines; a list is no effect"
    "--repl" pty-start
    let p in
        p "[* | a:int  # one\r]\r -> [* | int]\r" pty-send
        p "word i3 3 + end\r" pty-send
        p "4 i3 puti cr\r" pty-send
        p pty-text "7\n" assert-contains
        p ":effect i3\r" pty-send
        p pty-text "[* | a:int] -> [* | int]\n" assert-contains
        p "[ 7 8 ] 16 + @ puti cr\r" pty-send
        p pty-text "8\n" assert-contains
        p pty-end 0 assert=
    end
end

test "a let block over lines"
    "--repl" pty-start
    let p in
        p "3 4 let a b in\r" pty-send
        p "a b * puti\r" pty-send
        p "end\r" pty-send
        p pty-text "12" assert-contains
        p "word lsq let n in n n * end end 6 lsq puti\r" pty-send
        p pty-text "36" assert-contains
        p pty-end 0 assert=
    end
end

test "text in a definition's body, up to its `end` line"
    "--repl" pty-start
    let p in
        p "import tests/general/import_helpers/text_def.sl\r" pty-send
        p "page note()\r" pty-send
        p "  it's \"so\" {6 7 * puti} # if\r" pty-send
        p "end\r" pty-send
        p "note\r" pty-send
        p pty-text "it's \"so\" \n42 # if" assert-contains
        p pty-end 0 assert=
    end
end

test "the history kept between sessions"
    "--repl" pty-start
    let p in
        p "40 2 +\r" pty-send
        p pty-end 0 assert=
    end
    "--repl" pty-start
    let p in
        p "\e[A\r" pty-send
        p ":stack\r" pty-send
        p pty-text "<1> 42:int\n" assert-contains
        p pty-end 0 assert=
    end
end

test "Tab completion"
    "--repl" pty-start
    let p in
        p "word zzalpha 1 end\r" pty-send
        p "word zzbeta 2 end\r" pty-send
        # (two candidates: listed; then one: put in, a space after it)
        p "zz\t" pty-send
        p pty-text "zzalpha  zzbeta" assert-contains
        p "b\t\r" pty-send
        p ":sta\t\r" pty-send
        p pty-text "<1> 2:int\n" assert-contains
        p pty-end 0 assert=
    end
end

test "Ctrl-C drops what is being typed"
    "--repl" pty-start
    let p in
        p "word half\r" pty-send
        p "  2 /\r" pty-send
        p 3 pty-key
        p "7\r" pty-send
        p ":stack\r" pty-send
        p pty-text "^C\n" assert-contains
        p pty-text "<1> 7:int\n" assert-contains
        p ":words half\r" pty-send
        p pty-text "no matching words" assert-contains
        p pty-end 0 assert=
    end
end

test "a line's code after its definitions, compile-time lines, '#' and :type and :effect"
    "--repl" pty-start
    let p in
        # (the code after a definition on its line runs, as a line of code)
        p "word sq dup * end 3 sq\r" pty-send
        p "word five 5 end five five +\r" pty-send
        p ":stack\r" pty-send
        p pty-text "<2> 9 10:int\n" assert-contains
        # (a compile-time line; :effect then shows the effect it declared, as it was given)
        p "word decl \"sq\" 1 1 ct-def-set-effect end\r" pty-send
        p "compile-time decl\r" pty-send
        p ":effect sq\r" pty-send
        p pty-text "1 in -> 1 out\n" assert-contains
        p "word given \"sq\" \"[* | int] -> [* | n:int]\" ct-def-set-kinds drop end\r" pty-send
        p "compile-time given\r" pty-send
        p ":effect sq\r" pty-send
        p pty-text "[* | int] -> [* | n:int]\n" assert-contains
        # ('#' and '"' are characters, not a comment or a string: the
        # definition ends on its line)
        p "word hash '#' '\"' + end\r" pty-send
        p "hash\r" pty-send
        p ":stack\r" pty-send
        p pty-text "<3> 9 10:int 69:int\n" assert-contains
        # (nor a # after an escaped quote in a string)
        p "word qq \"a\\\"#\" 2drop 1 end qq\r" pty-send
        p ":stack\r" pty-send
        p pty-text "<4> 9 10:int 69:int 1:int\n" assert-contains
        p ":type ct-def-set-effect\r" pty-send
        p pty-text "ct-def-set-effect  builtin\n" assert-contains
        p "extern long (*lp)(long a, const char *b)\r" pty-send
        p ":effect lp\r" pty-send
        p pty-text "[long a, const char *b] -> [long]  (C function)\n" assert-contains
        p ":type syscall\r" pty-send
        p pty-text "syscall  asm\n" assert-contains
        p pty-end 0 assert=
    end
end

test "an error at the input's own line; :doc and :effect of a built-in"
    "--repl" pty-start
    let p in
        # (a location, where the compiler gives one, is the input's line 1,
        # nothing put before it)
        p "7 drop\r" pty-send
        p "0 0 /\r" pty-send
        p pty-text "division by zero" assert-contains
        p pty-text "<repl>:2:" assert-not-contains
        p pty-text "<repl>:" contains? if p pty-text "<repl>:1:5" assert-contains end
        p ":doc ct-def-set-effect\r" pty-send
        p pty-text "no documentation comment for 'ct-def-set-effect'" assert-contains
        p ":effect ct-def-set-effect\r" pty-send
        p pty-text "no effect for 'ct-def-set-effect'" assert-contains
        p pty-end 0 assert=
    end
end

test "an error names no word the compiler made for the input's code"
    "--repl" pty-start
    let p in
        # (l2s runs a line's code as a word of its own, __l2s_top_N: not a
        # definition of the user's, nor a word of the compile-time stack)
        p "nosuchword 1 +\r" pty-send
        p "word hh nosuchword end immediate\r" pty-send
        p "hh\r" pty-send
        p "1 drop\r" pty-send
        p pty-text "unknown word 'nosuchword'" assert-contains
        p pty-text "__l2s_top_" assert-not-contains
        p pty-text "_repl_" assert-not-contains
        p pty-end 0 assert=
    end
end

test "immediate words at a line's top level run once, their strings as values"
    l2s "--repl" cmd_arg "word h \"a\" \"b\" string-append puts end immediate compile-only\nh\nh 7 puti cr\nimport lang/enum.sl\nenum C x y end\nC.y puti cr\n" cmd_stdin run
    out "l2> l2> ab\nl2> ab\n7\nl2> l2> l2> 1\nl2> " assert-contains
    err "error" assert-not-contains
end

test "a body read later has its definition's token hook"
    "word hk dup token-lexeme \"zz\" string-equal? if drop \"literal\" 5 ct-op-emit 1 else drop 0 end end compile-only
word hk9 dup token-lexeme \"zz\" string-equal? if drop \"literal\" 9 ct-op-emit 1 else drop 0 end end compile-only
word hooked
    let h in
        h ct-lang-exists? not if h ct-lang-create drop h h ct-lang-add-token-hook drop end
        h ct-lang-activate drop
    end
end compile-only
word unhook dup ct-lang-exists? if ct-lang-deactivate drop else drop end end compile-only
word on \"hk\" hooked end compile-only
word on9 \"hk\" unhook \"hk9\" hooked end compile-only
word off \"hk\" unhook \"hk9\" unhook end compile-only
compile-time on
inline word f zz 1 + end
word g zz 2 + end
compile-time on9
f puti cr
g puti cr
inline word f9 zz f + end
compile-time off
f puti cr
f9 puti cr
"
    let s sn in l2s "--repl" cmd_arg s sn cmd_stdin run end
    err "error" assert-not-contains
    out "l2> 6\nl2> 7\nl2> l2> l2> 6\nl2> 15\nl2> " assert-contains
end

# The process and those below it, counted.
[* | pid:int] -> [* | n:int]
word proc-tree
    1
    let pid n in
        "/proc/" pid int>s str_cat "/task/" str_cat pid int>s str_cat "/children" str_cat file_read if 2drop 1 ret end
        ' ' split_char
        let kids in
            kids strlist_len for i in
                kids i strlist_get parse_int if dup 0 > if proc-tree n+! else drop end else drop end
            end
        end
        n
    end
end

test "a long session keeps no process for each input, and an error leaves the state before it"
    "--repl" pty-start
    let p in
        "word n0 0 end\r"
        20 for i in
            "word n" str_cat i 1 + int>s str_cat " n" str_cat i int>s str_cat " 1 + end\r" str_cat
        end
        let keys nkeys in p keys nkeys pty-send end
        p 8 + @ proc-tree 3 <= assert-true
        p "word n20 0 0 / end nosuchword\r" pty-send
        p "n20 1000 + puti cr\r" pty-send
        p pty-text "\n1020\n" assert-contains
        p "0 0 /\r" pty-send
        p "n19 2000 + puti cr\r" pty-send
        p pty-text "\n2019\n" assert-contains
        p 8 + @ proc-tree 3 <= assert-true
        p pty-end 0 assert=
    end
end

test "the stack has structs, enums, bits, variants, floats and texts by their kinds"
    "import lang/enum.sl
import float.sl
enum Color red green 5 blue end
bits Perm r w x end
struct Vec field x f64 field y f32 end
variant Shape case dot case rect w:int c:Color v:Vec end
struct Thing field name ptr field name_len int field c Color field tags u8 3 field sh Shape field pay 5 end
Color.green 7 1.5 \"a\\n\" Perm.r Perm.x bor as Perm
:stack
2drop 2drop drop drop
Thing.size alloc as Thing dup Thing.size memzero
dup \"bob\" let t a n in t a Thing.name! t n Thing.name_len! end
2 Color.red Vec.size alloc as Vec dup 0.5 Vec.x! Shape.rect over swap Thing.sh!
:stack
drop 0 as Thing 16 as Vec 9 as Color
:stack
swap drop
:stack
word pick if Color.blue else Color.red end end
word picks dup pick swap not pick end
drop drop 1 picks 3
:stack
"
    let s sn in l2s "--repl" cmd_arg s sn cmd_stdin run end
    err "" assert-str=
    out "<6> Color.green 7:int 1.5:float \"a\\n\":str Perm.r|Perm.x\n" assert-contains
    out "<1> Thing(name: \"bob\", name_len: 3, c: Color.red, tags: [0, 0, 0], sh: Shape.rect(w: 2, c: Color.red, v: Vec(x: 0.5, y: 0.0)), pay: <5 bytes>)\n" assert-contains
    out "<3> Thing(nil) Vec(<cannot read 0x10>) Color(9)\n" assert-contains
    out "<2> Thing(nil) Color(9)\n" assert-contains
    out "<3> Color.blue Color.red 3:int\n" assert-contains
end

test ":mark and :forget: definitions, values, the stack, imports, kinds"
    "import lang/gvars.sl
global g
word sq dup * end
word twice sq 2 * end
5 g!
1 2
:mark a
word sq 0 end
word cube dup dup * * end
import lang/enum.sl
enum C x y end
type Meter int
priority 9 word sq 77 end
&cube g!
7 8 &cube
:mark
:marks
drop drop drop drop drop
:forget
:stack
:forget a
:stack
g @ puti cr
4 sq puti cr
4 twice puti cr
:words cube
3 cube
C.y
enum
3 as Meter
import lang/enum.sl
enum C z y x end
C.x puti cr
:show
" piped
    out "[repl] mark a set; :forget goes back to it\n" assert-contains
    out "l2>   2\n  a  5 definitions, 1 import since\n" assert-contains
    out "[repl] back at mark 2: nothing was defined since\nl2> <5> 1:int 2:int 7:int 8:int " assert-contains
    out "[repl] back at mark a: 5 definitions, 1 import forgotten\nl2> <2> 1:int 2:int\nl2> 5\nl2> 16\nl2> 32\nl2> no matching words\n" assert-contains
    err "unknown word 'cube'" assert-contains
    err "unknown word 'C.y'" assert-contains
    out "l2> 2\nl2> import stdlib.sl\nimport lang/gvars.sl\nimport lang/enum.sl\nglobal g\nword sq dup * end\nword twice sq 2 * end\nenum C z y x end\n" assert-contains
end

test ":forget NAME drops the newer marks; wrong names"
    ":forget
:marks
:mark one
word a 1 end
:mark two
word b 2 end
:mark
:mark two
:forget three
:forget one
:marks
:words zz
a
:mark 1
:mark
:marks
nosuch
:forget
:forget
:marks
" piped
    out "l2> [repl] no mark to go back to (:mark sets one)\nl2> [repl] no marks (:mark sets one)\n" assert-contains
    out "[repl] mark 3 set" assert-contains
    out "[repl] there is a mark 'two' already" assert-contains
    out "[repl] no mark 'three' (:marks lists them)\nl2> [repl] back at mark one: 2 definitions forgotten\nl2> [repl] no marks" assert-contains
    err "unknown word 'a'" assert-contains
    # (no name twice: 1 is taken)
    out "l2> [repl] mark 1 set; :forget goes back to it\nl2> [repl] mark 2 set; :forget goes back to it\nl2>   2\n  1\n" assert-contains
    out "[repl] back at mark 2: nothing was defined since\nl2> [repl] back at mark 1: nothing was defined since\nl2> [repl] no marks" assert-contains
end

test ":reset, :edit, an exit and the end with marks: no process stays"
    "ed.sh" "printf 'word tw 2 * end\\n' >> \"$1\"\n" write-scratch 2drop
    ":seteditor sh ed.sh\n:mark\nword a 1 end\n:mark\n:edit\n:marks\na 4 tw puti cr\n:mark\n:mark\n:reset\n:marks\n:words tw\n:mark\n:mark\n:quit\n5 puti cr\n"
    let s sn in compiler-path cmd_new scratch cmd_cwd "L2_ROOT" root cmd_env "--repl" cmd_arg s sn cmd_stdin "NO_COLOR" "1" cmd_env 60000 cmd_timeout run end
    code 0 assert=
    out "[repl] no marks (:mark sets one)\nl2> 8\n" assert-contains
    out "[repl] session reset" assert-contains
    out "l2> [repl] no marks (:mark sets one)\nl2> no matching words\n" assert-contains
    out "5\n" assert-not-contains
end

test "the history and :autostack stay when the session goes back; no process is left"
    "--repl" pty-start
    let p in
        p "word n0 0 end\r" pty-send
        p 8 + @ proc-tree
        let before in
            p ":mark\r" pty-send
            p "40 2 +\r" pty-send
            p ":autostack on\r" pty-send
            p ":mark\r" pty-send
            p "word up 1 end\r" pty-send
            p ":forget 1\r" pty-send
            p 8 + @ proc-tree before <= assert-true
        end
        # (Up: :forget, the word, :mark, :autostack, the sum)
        p "\e[A\e[A\e[A\e[A\e[A\r" pty-send
        p pty-text "<1> 42:int\n" assert-contains
        p pty-end 0 assert=
    end
    "build/repl_history" read-scratch "40 2 +\n:autostack on\n:mark\nword up 1 end\n:forget 1\n40 2 +\n" assert-contains
end

# The last child's last child, and so on: the prompt.
[* | pid:a] -> [* | pid:a]
word last-process
    let pid in
        begin
            "/proc/" pid int>s str_cat "/task/" str_cat pid int>s str_cat "/children" str_cat file_read if 2drop pid ret end
            ' ' split_char
            0
            let kids next in
                kids strlist_len for i in kids i strlist_get parse_int if next! else drop end end
                next 0 == if pid ret end
                next pid!
            end
        again
    end
end

test "the session's process killed: back at the mark"
    "--repl" pty-start
    let p in
        p "word n0 7 end\r" pty-send
        p ":mark k\r" pty-send
        p 8 + @ last-process 9 syscall.kill 0 assert=
        p 400 pty-wait-quiet
        p pty-text "[repl] the session ended; back at mark k (its process: signal 9)\n" assert-contains
        # (a key typed at once might have gone to the one killed)
        p "\r" pty-send
        p "n0 1000 + puti cr\r" pty-send
        p pty-text "\n1007\n" assert-contains
        p pty-end 0 assert=
    end
end

# The number in the line after the one of "l2> " and the mark.
[*, mark:ptr | mark_len:int] -> [* | n:int]
word kb-after
    "l2> " 2swap str_cat "\n" str_cat out-after lines 0 strlist_get parse_int not if drop -1 end
end

# n random inputs with marks between them, and those that a session has that
# never ran what is forgotten.
[*, seed:int | n:int] -> [*, all:ptr, all_len:int, kept:ptr | kept_len:int]
word rand-session
    swap rand-state!
    "import lang/gvars.sl\nglobal g\nglobal h\n"
    4096 strbuf_new 4096 strbuf_new 0
    let n s sn all kept marks in
        # (at each mark, how long the kept text was)
        64 8 * alloc
        let at in
            all s sn strbuf_append all! kept s sn strbuf_append kept!
            n for
                8 rand-of match
                    [1] => marks 20 < if
                        at marks 8 * + kept strbuf_len ! 1 marks+!
                        all ":mark m" strbuf_append marks int>s strbuf_append "\n" strbuf_append all!
                    end
                    [2] => marks if
                        # (one of the newest three)
                        3 marks min rand-of marks swap - marks!
                        all ":forget m" strbuf_append marks 1 + int>s strbuf_append "\n" strbuf_append all!
                        kept at marks 8 * + @ strbuf_truncate kept!
                    end
                    [_] => rand-line
                        let l ln in
                            all l ln strbuf_append "\n" strbuf_append all!
                            kept l ln strbuf_append "\n" strbuf_append kept!
                        end
                end
            end
            at 64 8 * free
        end
        all strbuf_str kept strbuf_str
    end
end

@timeout 300000
test "random sessions with marks are, at the end, those that never ran the forgotten part"
    10 for seed in
        seed 1 + 60 rand-session
        let a an k kn in
            "\"@@\" puts cr\n:stack\ng @ puti cr\nh @ 0 != puti cr\nw1 puti cr\nw2 puti cr\nw3 puti cr\nw4 puti cr\nw5 puti cr\nw6 puti cr\nzz puti cr\nh @ if h @ call puti cr end\nE.f puti cr\nS.size puti cr\nword w1 5 end\nw1 w2 + puti cr\n:stack\n:show\n:words w\n"
            let q qn in
                a an q qn str_cat piped "@@\n" out-after str_copy
                let x xn in
                    k kn q qn str_cat piped "@@\n" out-after
                    let y yn in
                        x xn y yn streq not if "seed " seed 1 + int>s str_cat "\n" str_cat a an str_cat fail-test end
                    end
                end
            end
        end
    end
end

test "marks set and gone back to over and over keep no memory and no process"
    "import fs.sl
import str.sl
word field-of let key kn in \"/proc/self/status\" file_read ignore let text:str in text lines let sl in -1 sl strlist_len for i in sl i strlist_get key kn starts_with? if drop sl i strlist_get split_ws let w in w 1 strlist_get parse_int drop w strlist_free end end end sl strlist_free text str_free end end end end
\"RssAnon:\" field-of puti cr
"
    ":mark
word b \"xyz\" 2drop 2 end
:mark q
word b 3 end 1 2
:forget 1
"
    let s sn r rn in
        65536 strbuf_new s sn strbuf_append
        50 for r rn strbuf_append end
        # (what reading the file takes the first few times is not a round's)
        8 for "\"RssAnon:\" field-of puti cr\n" strbuf_append end
        "\"a\" puts \"RssAnon:\" field-of puti cr\n" strbuf_append
        400 for r rn strbuf_append end
        "\"b\" puts \"RssAnon:\" field-of puti cr\n:stack\n" strbuf_append
        strbuf_str piped
    end
    "a" kb-after "b" kb-after
    let a b in
        a 0 > assert-true
        # (kB: less than 100 bytes a round; it grows by some pages at a time)
        b a - 40 < assert-true
    end
    out "<empty stack>" assert-contains
end

test "quotations: in a line's code, as its last words, in a definition a line runs"
    "import lang/quot.sl
q( 1 2 + )
:stack
qcall
5 let x in q( x | x ) end
qcall
word f q( 9 ) qcall end
f f
:stack
q( 3 )
q( 4 )
compose qcall
:stack
" piped
    out "<1> Quot(code: " assert-contains
    out "<4> 3 5 9 9\n" assert-contains
    out "<6> 3 5 9 9 3 4\n" assert-contains
end

test "a struct typed again: compile-time code has its fields' new places"
    "--repl" pty-start
    let p in
        p "import hma.sl\r" pty-send
        p "struct Pq field a int field b int end\r" pty-send
        p "word look 24 halloc let p in p 5 ! p 8 + 7 ! p 16 + 9 ! \"at \" puts p Pq.b@ puti cr p hfree end end immediate compile-only\r" pty-send
        p "look\r" pty-send
        p pty-text "at \n7\n" assert-contains
        p "struct Pq field b int field a int end\r" pty-send
        p "look\r" pty-send
        p pty-text "at \n5\n" assert-contains
        # (one that a wrong line took back again)
        p "struct Pq field a int field c int field b int end nosuch\r" pty-send
        p "look\r" pty-send
        p pty-text "at \n5\n" count_of 2 assert=
        p pty-end 0 assert=
    end
end

test "an effect above a word typed at the prompt, and its comment"
    "# Six times it.
[* | n:int] -> [* | m:int]
word sixfold 6 * end
:doc sixfold
[* | n:int] -> [* | m:int]
# Seven times it.
word sevenfold 7 * end
:effect sevenfold
6 sevenfold puti cr
" piped
    out "l2> sixfold [* | n:int] -> [* | m:int]\nSix times it.\nl2> " assert-contains
    out "l2> [* | n:int] -> [* | m:int]\nl2> 42\n" assert-contains
    err "error" assert-not-contains
end

test "what a word typed at the prompt does wrong is told there"
    "[* | int] -> [* | int]
word bad dup end
4 bad
[* | int] -> [* | int]
word up 1 + end
1.5 up drop
4 up puti
word down 1 - end 2.5 up drop 4 down puti
" piped
    err "error[effect-wrong]: 'bad' leaves 2 cells, [*, int | int], but its effect says 1, [* | int]\n" assert-contains
    err "unknown word 'bad'" assert-contains
    err "warning[warning-kinds]: 'up' takes int, but gets a float\n" count_of 2 assert=
    out "l2> 5" assert-contains
    out "l2> 3" assert-contains
end

test "the prompt's :asm is a definition when it has a body; a line starting with a macro"
    ":asm twice { mov rax, [r12]
 add rax, rax
 mov [r12], rax } ;
21 twice puti cr
:asm twice
syscall.getpid 0 > puti cr
macro three 0 ` 1 2 + ` emit ;
three puti cr
import lang/gvars.sl
global c
word im c @ 1 + c! end immediate compile-only
macro m ` 3 im drop ` emit ;
m
c @ puti cr
macro both ` word made 8 end 3 ` emit ;
both puti cr
both # (nothing after it)
puti cr
made puti cr
" piped
    out "42\n" assert-contains
    out "add rax, rax" assert-contains
    out "l2> 1\nl2> l2> 3\n" assert-contains
    # (an immediate word in the macro's text runs, as it is read and as it is compiled)
    out "l2> 2\n" assert-contains
    out "l2> 3\nl2> 8\n" assert-contains
    err "error[emission-top-level-form]: a macro that makes a definition and then code: its code cannot go on" assert-contains
end

test "a defer block over several lines; a modifier on the line after its definition"
    "word late
  1 if
    defer
      7 puti cr
    end
    3 puti cr
  end
end
word six
  \"literal\" 6 ct-op-emit
end
immediate
compile-only
word show six puti cr end
show
word five 5 end
five puti cr
immediate
" piped
    err "unclosed definition" assert-not-contains
    err "unexpected 'end'" assert-not-contains
    out "l2> 6\nl2> l2> 5\n" assert-contains
    # (a line of code came between)
    err "error[definition-modifier-invalid]: 'immediate' must follow a definition directly" assert-contains
end

test "help, quit and exit typed as at other prompts; where a value went is told once"
    "help\n?\n" piped
    out ":autostack [on|off]" count_of 2 assert= err "unknown word" assert-not-contains
    "bye\n1 puti\n" piped out "l2> " count_of 1 assert=
    "exit\n1 puti\n" piped code 0 assert= out "l2> " count_of 1 assert=
    # (a word of that name goes first)
    "word help 7 puti cr end\nhelp\n" piped out "7\n" assert-contains
    "1 2 +\n" piped out "the values stay there" assert-not-contains
    "--repl" pty-start
    let p in
        p "1 2 +\r" pty-send p pty-text "the values stay there for the next line" assert-contains
        p "4\r" pty-send p ":stack\r" pty-send p pty-text let all:str in all "<2> 3:int 4:int" assert-contains all "the values stay there" count_of 1 assert= end
        p pty-end 0 assert=
    end
end
