# template.sl: the errors of template and make, the warnings and errors of the
# words made, their documentation, the REPL, private and aliased names.
#
#   tools/l2tests/run.sh tools/l2tests/test_template.sl

import ./support.sl
import smap.sl
import lang/short_circuit.sl

const HEAD "import stdlib.sl
import lang/derive.sl
import lang/template.sl
struct Point field x i32 end
template Box(T)
    struct Box field v end
    # The T in a Box.
    [* | b:Box] -> [* | v:T]
    word Box.get Box.v@ end
end
"

# Compiles HEAD (11 lines) and the source with the arguments (split at spaces).
[*, name:ptr, name_len:int, src:ptr, src_len:int, args:ptr | args_len:int] -> [*]
word compile-src
    let n nn s sn a an in
        n nn ".sl" str_cat HEAD s sn str_cat write-scratch
        let p pn in
            scratch l2s-in p pn cmd_arg "--no-cache" cmd_arg a an args run
        end
    end
end

# Compiles it and runs it (code, out and err are the compiler's when that fails
# or says something).
[*, name:ptr, name_len:int, src:ptr | src_len:int] -> [*]
word run-src
    "-o prog" compile-src
    code err nip or if ret end
    "prog" scratch-path cmd_new run
end

test-each "the errors of template"
    ( "template" "template needs a name after it" "11:1" )
    ( "template 5(T) end" "template needs a name after it, not '5'" "11:10" )
    ( "template Q word Q.x 1 end end" "template Q needs ( after it, not 'word'" "11:12" )
    ( "template Q() word Q.x 1 end end" "template Q has no parameters" "11:12" )
    ( "template Q(T T) end" "template Q: the parameter 'T' is there twice" "11:14" )
    ( "template Q(T, U) end" "template Q: a space goes between the names in ( ), not a comma" "11:13" )
    ( "template Q(T) needs Q.eq end" "template Q: `needs` takes words of the parameters, as T.hash, not 'Q.eq'" "11:21" )
    ( "template Q(T) needs\nend" "template Q: `needs` names no word" "11:15" )
    ( "template Q(T)\n    word helper 1 end\nend" "template Q: 'helper' has not the template's name, so every make would define it again: call it Q.helper, or define it outside" "12:10" )
    ( "template Q(T)\n    word Q.a 1 if 2 end end" "template Q has no end" "11:1" )
    ( "template Box(T) end" "template Box is there already (bad.sl:5)" "11:10" )
    ( "word w template Q(T) end end" "template stands at the top level, not in the definition of 'w'" "11:8" )
    let s sn m mn w wn in
        "bad" s sn "\nword main 0 end\n" str_cat s sn "template" streq if 2drop s sn end "--check" compile-src
        code 1 assert=
        err "error[template-invalid]: " m mn str_cat "\n" str_cat assert-contains
        err "bad.sl:" w wn str_cat "\n" str_cat assert-contains
    end
end

test-each "the errors of make"
    ( "make" "make needs a name and a template: make Points Stack(Point)" "11:1" )
    ( "make 5 Box(int)" "make: '5' is no name (make needs a name and a template: make Points Stack(Point))" "11:6" )
    ( "make A Bx(int)" "make: there is no template 'Bx' before it" "11:8" )
    ( "make A Box int" "make: Box needs ( after it, not 'int'" "11:12" )
    ( "make A Box(int ptr)" "template Box takes (T), not 2 arguments" "11:8" )
    ( "make A Box(int, ptr)" "make: Box: a space goes between the names in ( ), not a comma" "11:15" )
    ( "make A Box(Box(int))" "make: Box: an argument is one name; give an inner one a name first (make Rows Vec(int), then make Table Vec(Rows))" "11:15" )
    ( "make A Box(Poin)" "'Poin' is no kind (a struct, enum, variant or `kind` before the make, int, ptr ...)" "11:12" )
    ( "make A Box(str)" "'str' is 2 cells, and an argument is a kind of one (a string's address is a ptr)" "11:12" )
    ( "make A Box(12)" "template Box: T is a kind there, and '12' is a number" "11:12" )
    ( "make Point Box(int)" "'Point' is taken: a kind, type or word has the name" "11:6" )
    ( "make puti Box(int)" "'puti' is taken: a kind, type or word has the name" "11:6" )
    ( "make A Box(int)\nmake A Box(ptr)" "'A' is Box(int) already (bad.sl:11)" "12:6" )
    ( "word w make A Box(int) end" "make stands at the top level, not in the definition of 'w'" "11:8" )
    ( "template Q(T)\n    make Q.x Q(T)\nend\nmake A Q(int)" "make: the templates make one another without end (32 deep): Q -> Q -> Q -> ..." "12:5" )
    ( "template Q(T) needs T.hash T.less end\nmake A Q(Point)" "template Q needs Point.hash, which is not defined: `derive hash for Point` makes it (import lang/derive.sl), or define it (as int.hash [* | v:any] -> [* | hash:int])" "12:1" )
    ( "template Q(T) needs T.less end\nmake A Q(Point)" "template Q needs Point.less, which is not defined: define it (as int.less [*, a:any | b:any] -> [* | bool])" "12:1" )
    ( "template Q(T) needs T.foo end\nmake A Q(int)" "template Q needs int.foo, which is not defined: define it" "12:1" )
    ( "type Fd int\ntemplate Q(T) needs T.eq end\nmake A Q(Fd)\nword Fd.eq == end" "Fd.eq is defined after this make, which took int.eq in its place: define it before" "13:1" )
    let s sn m mn w wn in
        "bad" s sn "\nword main 0 end\n" str_cat s sn "make" streq if 2drop s sn end "--check" compile-src
        code 1 assert=
        err "error[template-invalid]: " m mn str_cat "\n" str_cat assert-contains
        err "bad.sl:" w wn str_cat "\n" str_cat assert-contains
    end
end

test "errors in the words made name the template and the make"
    "bad" "template Q(T)
    struct Q field v end
    word Q.a Q.zork end
    word Q.b 1 let x:Zz in x end end
    word Q.c
        1 if 2 again
    end
end
template R(T)
    make R.Q Q(T)
end
make A R(int)
word main A.Q.a 0 end
" "--check" compile-src
    code 1 assert=
    err ": unknown type 'Zz'\n" assert-contains
    err "bad.sl:14:22\n" assert-contains
    err "14 |     word Q.b 1 let x:Zz in x end end\n     |                      ^^\n" assert-contains
    err "while parsing definition 'A.Q.b'\n" assert-contains
    err "in template 'Q' at " assert-contains
    err "bad.sl:20\n" assert-contains
    err "in template 'R' at " assert-contains
    err "bad.sl:22\n" assert-contains
    err "the innermost open block is 'if' (opened at 16:11)\n" assert-contains
    "bad2" "template Q(T)
    word Q.a Q.zork end
    zork
end
make A Q(int)
word main A.a 0 end
" "--check" compile-src
    err "unknown word 'zork' outside a definition\n" assert-contains
    err "bad2.sl:13:5\n" assert-contains
    "bad3" "template Q(T)
    word Q.a Q.zork end
end
make A Q(int)
word main A.a 0 end
" "" compile-src
    err "unknown word 'A.zork'\n" assert-contains
    err "bad3.sl:12:14\n" assert-contains
    err "in template 'Q' at " assert-contains
end

test "warnings of the words made"
    "w" "struct Vec field x end
type Metres int
template Q(T)
    struct Q field v T end
    [*, q:Q | v:T] -> [*]
    word Q.set Q.v! end
    [* | q:Q] -> [* | v:T]
    word Q.get Q.v@ as float end
    [* | q:Q] -> [*]
    word Q.more 1 end
end
make A Q(Metres)
make B Q(Vec)
word main 8 alloc let q:A in q q A.set q A.get drop q A.more 2drop end 0 end
" "" compile-src
    code 1 assert=
    err "'A.get' leaves a float for its output v:Metres\n" assert-contains
    err "in template 'Q' at " assert-contains
    err "'A.more' leaves 2 cells, [*, A | int], but its effect says 0, [*] (template 'Q' at " assert-contains
    err "'A.set' takes v:Metres, but gets an A" assert-contains
end

test "warnings of the containers"
    "w" "import containers.sl
type Fd int
make Points Vec(Point)
make Ages Map(int int)
make Names StrMap(int)
word main
    4 Points.new 5 as Fd Points.push drop
    8 Ages.new 5 Ages.find drop Point.x@ drop
    8 Ages.new \"k\" 6 Names.set drop
    0
end
" "" compile-src
    code 1 assert=
    err "'Points.push' takes x:Point, but gets a Fd" assert-contains
    err "'Point.x@' takes p:Point, but gets an int" assert-contains
    err "'Names.set' takes m:Names, but gets an Ages" assert-contains
end

# ---- What the containers cost

# A typed word and the word of the module it stands on, a pair a line.
const PAIRS "Ints.new|da_new
Ints.free|da_free
Ints.len|da_len
Ints.empty?|da_len 0 ==
Ints.data|da_data
Ints.push|da_push
Ints.pop|da_pop
Ints.get|da_get
Ints.get_or|da_get_or
Ints.set_at|da_set_at
Ints.last|da_last
Ints.insert|da_insert
Ints.remove|da_remove
Ints.swap_remove|da_swap_remove
Ints.reserve|da_reserve
Ints.truncate|da_truncate
Ints.clear|da_clear
Ints.reverse|da_reverse
Ints.clone|da_clone
Ints.slice|da_slice
Ints.sort_by|da_sort_by
Ints.filter|da_filter
Ints.each|da_each
as Ints foreach puti end|as List foreach puti end
Jobs.new|dq_new
Jobs.free|dq_free
Jobs.len|dq_len
Jobs.empty?|dq_len 0 ==
Jobs.push|dq_push_back
Jobs.pop|dq_pop_front
Jobs.push_front|dq_push_front
Jobs.pop_back|dq_pop_back
Jobs.front|dq_front
Jobs.back|dq_back
Jobs.get|dq_get
Jobs.set_at|dq_set_at
Jobs.clear|dq_clear
Jobs.each|dq_each
Ages.new|hm_new
Ages.free|hm_free
Ages.len|hm_len
Ages.empty?|hm_len 0 ==
Ages.set|hm_set
Ages.find|hm_find
Ages.contains?|hm_contains?
Ages.remove|hm_remove
Ages.clear|hm_clear
Ages.each|hm_each
Names.new|smap_new
Names.free|smap_free
Names.len|smap_len
Names.empty?|smap_len 0 ==
Names.set|smap_set
Names.find|smap_find
Names.contains?|smap_contains?
Names.remove|smap_remove
Names.clear|smap_clear
Names.each|smap_each
Nums.new|iset_new
Nums.free|iset_free
Nums.len|iset_len
Nums.empty?|iset_len 0 ==
Nums.add|iset_add
Nums.contains?|iset_contains?
Nums.remove|iset_remove
Nums.clear|iset_clear
Nums.each|iset_each
Least.new|pq_new
Least.free|pq_free
Least.len|pq_len
Least.empty?|pq_empty?
Least.push|dup pq_push
Least.peek|pq_peek nip
Least.pop|pq_pop nip
Least.clear|pq_clear"

const MAKES "import stdlib.sl
import containers.sl
make Ints Vec(int)
make Jobs Queue(int)
make Ages Map(int int)
make Names StrMap(int)
make Nums Set(int)
make Least PriorityQueue(int)
"

# The pair's typed word (0) or the plain one (1).
[*, line:ptr, line_len:int | side:int] -> [*, addr:ptr | len:int]
word pair-side
    let a n side in
        a n "|" index_of let at in
            side if a at + 1 + n at - 1 - else a at end
        end
    end
end

# Writes pairs.sl: a program with a word tN for each pair's side, all kept.
[* | side:int] -> [*]
word pairs-src
    let side in
        PAIRS lines let sl in
            256 strbuf_new MAKES strbuf_append
            sl strlist_len for i in
                "word t" strbuf_append i strbuf_append_int " " strbuf_append
                sl i strlist_get side pair-side strbuf_append " end\nnoinline\n" strbuf_append
            end
            "word main" strbuf_append
            sl strlist_len for i in " &t" strbuf_append i strbuf_append_int " as int puti" strbuf_append end
            " 0 end\n" strbuf_append
            let sb in "pairs.sl" sb strbuf_data sb strbuf_len write-scratch 2drop end
        end
    end
end

# The end of the name at at.
[*, text:ptr, len:int | at:int] -> [* | end:int]
word label-end
    let a n i in
        while i n < and-if a i + u8@ dup is_alnum? swap '_' == or end do 1 i+! end
        i
    end
end

# The assembly, each label of the compiler's (L_ir12_3) as the number of its
# first use: what is left is the code and its constants.
[*, asm:ptr | len:int] -> [*, addr:ptr | len:int]
word labels-numbered
    64 smap_new 256 strbuf_new 0 let a n seen sb i in
        while i n < do
            i 0 > if a i 1 - + u8@ dup is_alnum? swap '_' == or not else 1 end
            a i + n i - "L_" starts_with? and if
                a n i label-end let e in
                    seen a i + e i - smap_contains? not if
                        seen a i + e i - seen smap_len smap_set seen!
                    end
                    seen a i + e i - smap_find drop sb "L#" strbuf_append swap strbuf_append_int drop
                    e i!
                end
            else
                sb a i + u8@ strbuf_append_char drop
                1 i+!
            end
        end
        seen smap_free
        sb strbuf_data sb strbuf_len
    end
end

test-each "a container's word is the code of the word it stands on"
    ( "-O2" ) ( "-O3" )
    let o on in
        2 for side in
            side pairs-src
            scratch l2s-in "pairs.sl" cmd_arg o on cmd_arg "--no-cache --emit-asm -o -" args run
            code 0 assert=
            out "w_t74:" assert-contains
            out labels-numbered
        end
        assert-str=
    end
end

test "in the REPL"
    l2s "--repl" cmd_arg "import lang/template.sl
template Box(T)
    struct Box field v end
    # The T in a Box.
    [* | b:Box] -> [* | v:T]
    word Box.get Box.v@ end
end
make IB Box(int)
8 alloc dup 42 IB.v! IB.get puti cr
make IB Box(int)
make IB Box(ptr)
:doc IB.get
:effect IB.get
template U(T) needs T.hash
    word U.h T.hash end
end
struct Pt
    field x
end
make PU U(Pt)
word Pt.hash drop 7 end
make PU U(Pt)
0 PU.h puti cr
" cmd_stdin run
    out "l2> 42\n" assert-contains
    out "l2> IB.get [* | b:IB] -> [* | v:int]\nThe int in a IB.\nl2> [* | b:IB] -> [* | v:int]\n" assert-contains
    out "l2> 7\n" assert-contains
    err "'IB' is Box(int) already (<repl>:1)\n" assert-contains
    err "template U needs Pt.hash, which is not defined: `derive hash for Pt` makes it (import lang/derive.sl), or define it" assert-contains
    err "error[" count_of 2 assert=
end
