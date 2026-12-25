# template.sl: the errors of template and make, the warnings and errors of the
# words made, their documentation, the REPL, private and aliased names.
#
#   tools/l2tests/run.sh tools/l2tests/test_template.sl

import ./support.sl

const HEAD "import stdlib.sl
import derive.sl
import template.sl
struct Point field x i32 end
template Box(T)
    struct Box field v 8 end
    #Box.get [* | b:Box] -> [* | v:T]
    # The T in a Box.
    word Box.get Box.v@ end
end
"

#compile-src [*, name, name_len, src, src_len, args | args_len] -> [*]
# Compiles HEAD (11 lines) and the source with the arguments (split at spaces).
word compile-src
    let n nn s sn a an in
        n nn ".sl" str_cat HEAD s sn str_cat write-scratch
        let p pn in
            scratch l2s-in p pn cmd_arg "--no-cache" cmd_arg a an args run
        end
    end
end

#run-src [*, name, name_len, src | src_len] -> [*]
# Compiles it and runs it (code, out and err are the compiler's when that fails
# or says something).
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
    ( "template Q(T) needs T.hash T.less end\nmake A Q(Point)" "template Q needs Point.hash, which is not defined: `derive hash for Point` makes it (import derive.sl), or define it (as int.hash [* | v] -> [* | hash:int])" "12:1" )
    ( "template Q(T) needs T.less end\nmake A Q(Point)" "template Q needs Point.less, which is not defined: define it (as int.less [*, a | b] -> [* | flag:flag])" "12:1" )
    ( "template Q(T) needs T.foo end\nmake A Q(int)" "template Q needs int.foo, which is not defined: define it" "12:1" )
    ( "kind Fd int\ntemplate Q(T) needs T.eq end\nmake A Q(Fd)\nword Fd.eq == end" "Fd.eq is defined after this make, which took int.eq in its place: define it before" "13:1" )
    let s sn m mn w wn in
        "bad" s sn "\nword main 0 end\n" str_cat s sn "make" streq if 2drop s sn end "--check" compile-src
        code 1 assert=
        err "error[template-invalid]: " m mn str_cat "\n" str_cat assert-contains
        err "bad.sl:" w wn str_cat "\n" str_cat assert-contains
    end
end

test "errors in the words made name the template and the make"
    "bad" "template Q(T)
    struct Q field v 8 end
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
    err ": unknown kind 'Zz'\n" assert-contains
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
    "w" "struct Vec field x 8 end
kind Metres int
template Q(T)
    struct Q field v T end
    #Q.set [*, q:Q | v:T] -> [*]
    word Q.set swap Q.v! end
    #Q.get [* | q:Q] -> [* | v:T]
    word Q.get Q.v@ as float end
    #Q.more [* | q:Q] -> [*]
    word Q.more 1 end
end
make A Q(Metres)
make B Q(Vec)
word main 8 alloc let q:A in q q A.set q A.get drop q A.more 2drop end 0 end
" "" compile-src
    code 0 assert=
    err "'A.get' leaves a float for its output v:Metres\n" assert-contains
    err "in template 'Q' at " assert-contains
    err "word 'A.more' has the comment [1 in] -> [0 out] (net -1) but its net effect is +1 (template 'Q' at " assert-contains
    err "'A.set' takes v:Metres, but gets an A" assert-contains
end

test "in the REPL"
    l2s "--repl" cmd_arg "import template.sl
template Box(T)
    struct Box field v 8 end
    #Box.get [* | b:Box] -> [* | v:T]
    # The T in a Box.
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
    field x 8
end
make PU U(Pt)
word Pt.hash drop 7 end
make PU U(Pt)
0 PU.h puti cr
" cmd_stdin run
    out "l2> 42\n" assert-contains
    out "l2> The int in a IB.\nl2> [* | b:IB] -> [* | v:int]\n" assert-contains
    out "l2> 7\n" assert-contains
    err "'IB' is Box(int) already (<repl>:1)\n" assert-contains
    err "template U needs Pt.hash, which is not defined: `derive hash for Pt` makes it (import derive.sl), or define it" assert-contains
    err "error[" count_of 2 assert=
end
