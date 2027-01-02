# soa.sl: the errors of a make, the kinds of the fields' words, and that they
# compile to the code of the same access written out.
#
#   tools/l2tests/run.sh tools/l2tests/test_soa.sl

import ./support.sl
import regex.sl

const HEAD "import stdlib.sl
import lang/enum.sl
import soa.sl
import relptr.sl
type Fd int
struct Point field x f32 field y i32 field fd Fd field pos i64 2 end
make Points Soa(Point)
"

# Compiles HEAD (7 lines) and the source with the arguments (split at spaces).
[*, name:ptr, name_len:int, src:ptr, src_len:int, args:ptr | args_len:int] -> [*]
word compile-src
    let n nn s sn a an in
        n nn ".sl" str_cat HEAD s sn str_cat write-scratch
        let p pn in
            scratch l2s-in p pn cmd_arg "--no-cache" cmd_arg a an args run
        end
    end
end

test-each "the errors of a Soa"
    ( "make A Soa(int)" "Soa(int): int is no struct" )
    ( "enum C a b end make A Soa(C)" "Soa(C): C is no struct" )
    ( "cunion U cfield a char cfield b long end make A Soa(U)" "Soa(U): a cunion's fields lie on each other, so they cannot be apart" )
    ( "struct E end make A Soa(E)" "Soa(E): the struct has no fields" )
    ( "cstruct F cfield a int cfield b char 0 end make A Soa(F)" "Soa(F): the field b has no size" )
    ( "relative struct R field r rel R end make A Soa(R)" "Soa(R): R has relative pointers, which cannot be moved" )
    ( "relative struct R field r rel R end struct S field in R end make A Soa(S)" "Soa(S): S has relative pointers, which cannot be moved" )
    let s sn m mn in
        "bad" s sn "\nword main 0 end\n" str_cat "--check" compile-src
        code 1 assert=
        err "error[soa-invalid]: " m mn str_cat "\n" str_cat assert-contains
        # (at the make, not in soa.sl)
        err "bad.sl:8:" assert-contains
    end
end

test "a word of the Soa itself written as a field of a let name"
    "bad" "word main 1 Points.new let ps:Points in ps.len drop end 0 end\n" "--check" compile-src
    code 1 assert= err "it has no field word 'Points.len' (write `ps Points.len`)" assert-contains
end

test-each "what is no field of a let name"
    ( "0 ps.z@" "z@" ) ( "0 ps.pos.q@" "pos.q@" )
    let s sn m mn in
        "bad" "word main 1 Points.new let ps:Points in " s sn str_cat " drop end 0 end\n" str_cat "--check" compile-src
        code 1 assert=
        err "error[soa-invalid]: 'ps' is a Points: it has no field word 'Points." m mn str_cat "'\n" str_cat assert-contains
        err "bad.sl:8:" assert-contains
    end
end

test "the kinds of the fields' words"
    "k" "import float.sl
word main
  2 Points.new Points.add let s i in
    s i 3 Points.x! s i 2.5 Points.fd! s i 3 as Fd Points.y! s 2.0 Points.y@ drop
    s i Points.x@ s i Points.x@ + f>str puts s Points.free
  end 0 end\n" "-o k" compile-src
    code 1 assert=
    err "'Points.x!' takes v:float, but gets an int" assert-contains
    err "'Points.fd!' takes v:Fd, but gets a float" assert-contains
    err "'Points.y!' takes v:int, but gets a Fd" assert-contains
    err "'Points.y@' takes i:int, but gets a float" assert-contains
end

const LOOP "
[* | s:Points] -> [* | n:int]
word sum 0 let s n in s Points.len for i in s i GET n+! end n end end noinline
[*, s:Points, i:int | v:int] -> [*]
word put PUT end noinline
[*, s:Points | i:int] -> [* | v:int]
word get GET end noinline
word main
  2 Points.new Points.add drop let s in s 0 7 put s 0 get puti s sum puti cr s Points.free end
  0
end
"

# The assembly without the numbers of its labels.
[*, name:ptr | name_len:int] -> [*, text:ptr | text_len:int]
word unnumbered read-scratch let s:str in "L_[0-9]+|_inl[0-9]+(_[0-9]+)?|_ir[0-9]+" 0 regex_compile s "L" regex_replace end end

test-each "a field costs what the same access written out does"
    ( "-O1" ) ( "" ) ( "-O2" ) ( "-O3" )
    let o on in
        "u" LOOP "GET" "Points.y@" replace "PUT" "Points.y!" replace o on " --emit-asm -o u.asm" str_cat compile-src
        code 0 assert=
        "u" LOOP "GET" "swap 56 + @ swap 4 * + i32@" replace "PUT" "-rot swap 56 + @ swap 4 * + swap u32!" replace
        o on " --emit-asm -o v.asm" str_cat compile-src
        code 0 assert=
        "u.asm" unnumbered "v.asm" unnumbered assert-str=
        # (and by the name)
        "u" LOOP "GET" "let s:Points i in i s.y@ end" replace "PUT" "let s:Points i v in v i s.y! end" replace
        o on " --emit-asm -o u.asm" str_cat compile-src
        code 0 assert=
        "v" LOOP "GET" "let s:Points i in s i Points.y@ end" replace "PUT" "let s:Points i v in s i v Points.y! end" replace
        o on " --emit-asm -o v.asm" str_cat compile-src
        code 0 assert=
        "u.asm" unnumbered "v.asm" unnumbered assert-str=
    end
end

test "in the REPL"
    l2s "--repl" cmd_arg "import soa.sl
struct Pt field x i32 field y i32 end
make Pts Soa(Pt)
4 Pts.new Pts.add
2dup 9 Pts.y!
Pts.y@ puti
:doc Pts.y@
" cmd_stdin run
    out "l2> 9l2> The field of element i." assert-contains
end
