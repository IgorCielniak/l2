# derive.sl: show, eq, hash and json made for structs, enums, bits types,
# variants and kinds, names added with derive-register, and their errors.
#
#   tools/l2tests/run.sh tools/l2tests/test_derive.sl

import ./support.sl

# Compiles the source, after imports of stdlib.sl, enum.sl, derive.sl and
# json.sl, with the arguments (split
# at spaces) and runs it: code, out and err are the program's,
# those of the compiler when it fails or says something.
[*, name:ptr, name_len:int, src:ptr, src_len:int, args:ptr | args_len:int] -> [*]
word run-src
    let a an in "-o prog " a an str_cat end compile-src
    code err nip or if ret end
    "prog" scratch-path cmd_new run
end

[*, name:ptr, name_len:int, src:ptr, src_len:int, args:ptr | args_len:int] -> [*]
word compile-src
    let n nn s sn a an in
        n nn ".sl" str_cat "import stdlib.sl\nimport lang/enum.sl\nimport lang/derive.sl\nimport json.sl\n" s sn str_cat write-scratch
        let p pn in
            scratch l2s-in p pn cmd_arg "--no-cache" cmd_arg a an args run
        end
    end
end

const EVERY "struct Vec field x i32 field y i32 end derive show eq hash json
enum Color red green 5 blue end derive show json eq hash
bits Perm r w x end derive show json
type Fd int
type Meters float
variant Shape
    case dot
    case circle at:Vec r:float
    case rect w:int h:Color
end derive show eq hash json
struct Thing
    field pos Vec
    field c Color
    field p Perm
    field fd Fd
    field m Meters
    field f f32
    field tags u8 3
    field ps Vec 2
    field cs Color 2
    field s Shape
    field raw u16
end
cstruct CV cfield x int cfield y int end
derive show eq hash json
cstruct Cee
  cfield a char
  cfield b double
  cfield v struct CV
  cfield ok bool
  cfield arr short 3
  cfield u uint64_t
end
derive show eq hash json for Thing
derive show eq hash json for Cee
struct Node field next Node* field pay 5 field n ptr end derive show eq hash

word say let sb in sb strbuf_str puts sb strbuf_reset drop end end
word main
    256 strbuf_new Thing.size alloc Thing.size alloc let sb a b in
        a 3 Thing.pos.x!  a -4 Thing.pos.y! a Color.blue Thing.c! a Perm.r Perm.x bor as Perm Thing.p!
        a 7 as Fd Thing.fd! a 2.5 as Meters Thing.m! a 0.5 Thing.f!
        3 for i in a i i 10 * Thing.tags![] end
        2 for i in a i Thing.ps[] i 1 + Vec.x! a i i 5 * as Color Thing.cs![] end
        Vec.size alloc as Vec let v in v 8 Vec.x! v 9 Vec.y! a v 1.25 Shape.circle Thing.s! end
        a 65535 Thing.raw!
        sb a Thing.show say
        b a Thing.size memcpy 2drop
        a b Thing.eq puti a Thing.hash b Thing.hash == puti
        b 11 Thing.raw! a b Thing.eq puti a Thing.hash b Thing.hash == puti cr
        a Thing.json let j in
            j json_to_str puts
            j Thing.from-json let c ok in ok puti cr c a Thing.eq puti cr sb c Thing.show say end
            j \"raw\" json_get drop
            j \"raw\" 65536 json_new_int json_set Thing.from-json . . cr
        end
        sb Color.red Color.show say sb 77 as Color Color.show say sb 0 as Perm Perm.show say sb 13 as Perm Perm.show say
        Color.blue Color.json json_to_str puts 13 as Perm Perm.json dup json_to_str puts Perm.from-json . . cr
        \"purple\" json_new_str Color.from-json . . cr
        Shape.dot 0 Shape.dot let d z e in sb d Shape.show say sb z as Shape Shape.show say d e Shape.eq puti d z as Shape Shape.eq puti d Shape.json json_to_str puts z as Shape Shape.json json_to_str puts
          d Shape.json Shape.from-json puti sb swap Shape.show say end
        Color.red Color.blue Color.eq puti Color.red Color.hash puti cr
        Cee.size alloc as Cee let c in c 65 Cee.a! c 0.1 Cee.b! c -2 Cee.v.x! c 1 Cee.ok! c 1 -7 Cee.arr![] c -1 Cee.u! sb c Cee.show say c Cee.json json_to_str puts
          c 5 Cee.u! c Cee.json Cee.from-json puti c Cee.eq puti cr end
        Node.size alloc as Node let n in n 0x1234 as ptr Node.n! sb n Node.show say n n Node.eq puti n Node.hash puti cr end
    end
    0
end
word . puti \" \" write_buf end
"

test-each "every kind of field" ( "--Werror -W all" ) ( "-O3" ) ( "--check-overflow --check-memory" )
    let a an in
        "every" EVERY a an run-src
        err "" assert-str= code 0 assert=
        out "Thing(pos: Vec(x: 3, y: -4), c: Color.blue, p: Perm.r|Perm.x, fd: 7, m: 2.5, f: 0.5, tags: [0, 10, 20], ps: [Vec(x: 1, y: 0), Vec(x: 2, y: 0)], cs: [Color.red, Color.green], s: Shape.circle(at: Vec(x: 8, y: 9), r: 1.25), raw: 65535)
1100
{\"pos\":{\"x\":3,\"y\":-4},\"c\":\"blue\",\"p\":[\"r\",\"x\"],\"fd\":7,\"m\":2.5,\"f\":0.5,\"tags\":[0,10,20],\"ps\":[{\"x\":1,\"y\":0},{\"x\":2,\"y\":0}],\"cs\":[\"red\",\"green\"],\"s\":{\"case\":\"circle\",\"at\":{\"x\":8,\"y\":9},\"r\":1.25},\"raw\":65535}
1
1
Thing(pos: Vec(x: 3, y: -4), c: Color.blue, p: Perm.r|Perm.x, fd: 7, m: 2.5, f: 0.5, tags: [0, 10, 20], ps: [Vec(x: 1, y: 0), Vec(x: 2, y: 0)], cs: [Color.red, Color.green], s: Shape.circle(at: Vec(x: 8, y: 9), r: 1.25), raw: 65535)
0 0 
Color.red
Color(77)
Perm(0)
Perm.r|Perm.x|Perm(0x8)
\"blue\"
[\"r\",\"x\",8]
1 13 
0 0 
Shape.dot
Shape(nil)
10{\"case\":\"dot\"}
null
1Shape.dot
05720624087036988051
Cee(a: 65, b: 0.1, v: CV(x: -2, y: 0), ok: 1, arr: [0, -7, 0], u: 18446744073709551615)
{\"a\":65,\"b\":0.1,\"v\":{\"x\":-2,\"y\":0},\"ok\":true,\"arr\":[0,-7,0],\"u\":18446744073709551615}
11
Node(next: 0x0, pay: <5 bytes>, n: 0x1234)
13953414412121225592
" assert-str=
    end
end

test "values read from JSON are checked; a name of one's own"
    "own" "struct U field u u64 field b u8 end derive json eq show
struct P field x i32 end derive show eq
word P.show let sb:ptr p:P in sb \"<P>\" strbuf_append end end
word sizer \"name\" map-get drop let n in \"word \" n string-append \".cells \" string-append n string-append \".size 8 / end\" string-append end end compile-only
derive-register cells sizer
derive cells for U
struct Q field p P field q P* end derive cells show
word try let s:str in s json_parse U.from-json let u ok in ok puti ok if \" \" write_buf 32 strbuf_new u U.show strbuf_str write_buf end cr end end end
word main
    \"{\\\"u\\\":18446744073709551615,\\\"b\\\":255}\" try
    \"{\\\"u\\\":18446744073709551616,\\\"b\\\":255}\" try
    \"{\\\"u\\\":-1,\\\"b\\\":255}\" try
    \"{\\\"u\\\":1,\\\"b\\\":256}\" try
    \"{\\\"u\\\":1}\" try
    \"null\" try \"[]\" try \"x\" try
    U.cells puti Q.cells puti cr
    32 strbuf_new Q.size alloc as Q Q.show strbuf_str puts
    0
end
" "-o prog" compile-src
    code 0 assert=
    err "note[derive-kept]: 'P.show' is written by hand (" assert-contains
    err "own.sl:7); derive leaves it\n" assert-contains
    err "own.sl:6:33\n" assert-contains
    "prog" scratch-path cmd_new run
    out "1 U(u: 18446744073709551615, b: 255)
0
0
0
0
1 U(nil)
0
0
11
Q(p: <P>, q: 0x0)
" assert-str=
end

test-each "an error is at the name"
    ( "struct V field x end\nstruct T field v V end derive show" "derive show: 'T.v' is a V, which has no V.show (derive show for V, or write it)" "6:31" )
    ( "struct T field v 3 end derive json" "derive json: 'T.v' is bytes without a type, which JSON has no form for" "5:31" )
    ( "struct T field v T* end derive json" "derive json: 'T.v' is a pointer, which JSON has no form for" "5:32" )
    ( "derive show" "derive: no type of this file before it; name one with `for TYPE`" "5:1" )
    ( "struct T field v end derive nope" "derive: 'nope' is not show, eq, hash or json, or a name derive-register added" "5:29" )
    ( "struct T field v end derive" "derive needs names: show, eq, hash, json" "5:22" )
    ( "struct T field v end derive show for" "derive: `for` needs one type after it" "5:34" )
    ( "derive show for Tt" "derive: 'Tt' is no struct, enum, bits type, variant or kind" "5:1" )
    ( "derive show for int" "derive: 'int' is a built-in type or a tuple, which has no words of its own" "5:1" )
    ( "cunion T cfield v int end\nderive eq" "derive eq: 'T' is a cunion: nothing says which field it holds" "6:8" )
    ( "derive-register show foo" "derive-register: 'show' cannot be a name of a derive" "5:17" )
    ( "derive-register x" "derive-register needs a name and a compile-time word" "5:1" )
    ( "derive-register x nofoo" "derive-register: no word 'nofoo' is defined before it" "5:19" )
    let s sn m mn w wn in
        "bad" s sn "\nword main 0 end\n" str_cat "--check" compile-src
        code 1 assert=
        err "error[derive-invalid]: " m mn str_cat "\n" str_cat assert-contains
        err "bad.sl:" w wn str_cat "\n" str_cat assert-contains
    end
end

test "types of a module, and private ones"
    "shp.sl" "import stdlib.sl
import lang/enum.sl
import lang/derive.sl
struct P field x i32 end derive show eq hash json
enum C a b end derive show json
struct R field p P field c C end derive show eq hash json
struct __H field x i32 end derive show
word h-show 16 strbuf_new swap __H.show strbuf_str puts end
private
    struct Priv field x i32 field c C end derive show eq hash json
    word use Priv.size alloc as Priv let p in 32 strbuf_new p Priv.show strbuf_str puts p Priv.json Priv.from-json puti p Priv.eq puti end end
end
word pubuse use end
" write-scratch 2drop
    "mod" "import ./shp.sl as S
word main S.R.size alloc as S.R let r in 64 strbuf_new r S.R.show strbuf_str puts r S.R.json json_to_str puts r S.R.json S.R.from-json puti r S.R.eq puti cr r S.h-show S.pubuse cr end 0 end
" "" run-src
    err "" assert-str=
    out "S.R(p: S.P(x: 0), c: S.C.a)\n{\"p\":{\"x\":0},\"c\":\"a\"}\n11\n__H(x: 0)\nPriv(x: 0, c: S.C.a)\n11\n" assert-str=
end

test "derived words in the REPL"
    l2s "--repl" cmd_arg
    "import lang/derive.sl\nimport lang/enum.sl\nenum C a b end\nC.b puti cr
struct P field x i32 end derive show json eq
P.size alloc as P let p in p 5 P.x! 32 strbuf_new p P.show strbuf_str puts p P.json P.from-json puti p P.eq puti cr end\n" cmd_stdin run
    out "P(x: 5)\n11\n" assert-contains
    out "l2> 1\n" assert-contains
    err "error" assert-not-contains
end

test "the model tells what made them"
    "mo" "struct P field x i32 end derive show\nword main 0 end\n" "--check --emit-model m.json" compile-src
    code 0 assert=
    "m.json" scratch-path file_read 1 assert= let a n in
        a n "\"name\":\"P.show\",\"out\":1" contains? 1 assert=
        a n "\"array?\":0" contains? 1 assert=
    end
end
