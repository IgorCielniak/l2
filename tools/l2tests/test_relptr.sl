# relptr.sl: the errors of a relative struct, the kinds of its words, layouts,
# and the ends of a program that overfills a block or points too far.
#
#   tools/l2tests/run.sh tools/l2tests/test_relptr.sl

import ./support.sl

const HEAD "import stdlib.sl
import relptr.sl
struct Plain field q i8 end
struct Addr field q Addr* end
relative struct Node field v i64 field next rel Node end
struct Holder field n Node end
"

# Compiles HEAD (6 lines) and the source with the arguments (split at spaces).
[*, name:ptr, name_len:int, src:ptr, src_len:int, args:ptr | args_len:int] -> [*]
word compile-src
    let n nn s sn a an in
        n nn ".sl" str_cat HEAD s sn str_cat write-scratch
        let p pn in
            scratch l2s-in p pn cmd_arg "--no-cache" cmd_arg a an args run
        end
    end
end

test-each "the errors of a relative struct"
    ( "relative word" "relative goes before a struct: relative struct Node ... end" "7:1" )
    ( "relative struct A field p rel end" "rel needs what it points to: rel Node" "7:25" )
    ( "relative struct A field p rel int end" "a relative pointer leads to a struct, a number type (i8 ... f64) or str, not to 'int'" "7:31" )
    ( "relative struct A field p rel Nope end" "'Nope' is no struct" "7:31" )
    ( "relative struct A field p rel P end struct P field a 8 end" "'P' is no struct defined before this one, and no `relative struct`" "7:31" )
    ( "relative struct A field p rels str end" "`rels str`: make a relative struct with a `rel str` in it, and `rels` of that" "7:32" )
    ( "relative struct A field p rel64 str end" "a string is `rel str`, with an address of 8 bytes" "7:33" )
    ( "relative struct A field x 8 field p ptr end" "A.p is an address, which means nothing in a file: make it `rel T`" "7:35" )
    ( "relative struct A field p A* end" "A.p is an address, which means nothing in a file: make it `rel T`" "7:25" )
    ( "relative struct A field p Addr end" "A.p.q is an address, which means nothing in a file: make it `rel T` (of a relative struct)" "7:25" )
    ( "relative struct A field p rel Addr end" "Addr.q is an address, which means nothing in a file: make it `rel T` (of a relative struct)" "7:31" )
    ( "relative struct A field p rel Holder end" "Holder.n has relative pointers, so the struct it is in must be a `relative struct` too" "7:31" )
    ( "word w relative struct A field p 8 end end" "relative stands at the top level, not in the definition of 'w'" "7:8" )
    let s sn m mn w wn in
        "bad" s sn "\nword main 0 end\n" str_cat "--check" compile-src
        code 1 assert=
        err "error[relptr-invalid]: " m mn str_cat "\n" str_cat assert-contains
        err "bad.sl:" w wn str_cat "\n" str_cat assert-contains
    end
end

test "the kinds of the fields' words"
    "k" "relative struct Other field n rel Node field m rels Plain end
[*, o:Other | n:Node] -> [*]
word w let o:Other n:Node in
    o o.n!  o.n@ Other.n@ drop  o.m@ drop Node.v@ drop  n n.next@ Node.next!  n o.n!
end end
word main 0 end
" "-o k" compile-src
    code 1 assert=
    err "'Other.n!' takes p:Node, but gets an Other" assert-contains
    err "'Other.n@' takes s:Other, but gets a Node" assert-contains
    err "'Node.v@' takes p:Node, but gets a Plain" assert-contains
    err "3 error(s)" assert-contains
end

# The hash of A's layout, given the definitions.
[*, src:ptr | src_len:int] -> [* | hash:int]
word layout-of
    "word main A.layout puti 0 end\n" str_cat "l" 2swap "--script" compile-src
    code 0 assert=
    out parse_int 1 assert=
end

test "what changes a layout"
    "relative struct A field x i32 field b rel Plain end\n" layout-of let one in
        "relative struct A field x i32 field b rel Plain end\nrelative struct B field a rel A end\n" layout-of one assert=
        "relative struct A field y i32 field b rel Plain end\n" layout-of one assert!=
        "relative struct A field x u32 field b rel Plain end\n" layout-of one assert!=
        "relative struct A field b rel Plain field x i32 end\n" layout-of one assert!=
        "relative struct A field x i32 field b rel Node end\n" layout-of one assert!=
        "relative struct A field x i32 field b rel i8 end\n" layout-of one assert!=
    end
    # (of what its pointers lead to, at any distance)
    "relative struct A field b rel B end\nrelative struct B field c rel C end\nrelative struct C field a rel A field v i8 end\n" layout-of
    "relative struct A field b rel B end\nrelative struct B field c rel C end\nrelative struct C field a rel A field v u8 end\n" layout-of
    assert!=
end

test-each "a block that is full, pointers too far apart"
    ( "4096 rel_new 5000 rel_alloc drop" "error: rel_alloc: the block is full (rel_new gave it at most 4096 bytes)\n" )
    ( "4096 rel_new -8 rel_alloc drop" "error: rel_alloc: the block is full (rel_new gave it at most 4096 bytes)\n" )
    ( "4096 rel_new Node.new_in dup as int 1 40 shl + as Node Node.next!" "error: rel!: the pointer and what it points to are 2 GiB or more apart (are both in the block?)\n" )
    let s sn m mn in
        "f" "word main " s sn str_cat " 0 end\n" str_cat "-o f" compile-src
        code 0 assert=
        "f" scratch-path cmd_new run
        rc 1 assert=
        err m mn assert-str=
    end
end

test "in the REPL"
    l2s "--repl" cmd_arg "import relptr.sl
relative struct Pt field x i32 field y rel Pt end
65536 rel_new Pt.new_in dup dup Pt.y! dup Pt.y@ == puti
" cmd_stdin run
    out "l2> 1" assert-contains
end
