# The forms of struct fields beyond a width: structs in structs, pointers
# to structs, fields of a kind, arrays, and the words made of them when they
# are first used.
#
#   tools/l2tests/run.sh tools/l2tests/test_structs.sl

import ./support.sl

# Writes the source (after an import of the stdlib) to NAME.sl in the
# scratch directory and compiles it there to NAME with the arguments (split
# at spaces): code, out and err are the compiler's.
[*, name:ptr, name_len:int, src:ptr, src_len:int, args:ptr | args_len:int] -> [*]
word build
    let n nn s sn a an in
        n nn ".sl" str_cat "import stdlib.sl\n" s sn str_cat write-scratch
        let p pn in
            scratch l2s-in p pn cmd_arg a an args "--no-cache" cmd_arg "-o" cmd_arg n nn cmd_arg run
        end
    end
end

# The source compiles without a word on stderr, and its program writes that.
[*, name:ptr, name_len:int, src:ptr, src_len:int, args:ptr, args_len:int, want:ptr | want_len:int] -> [*]
word runs
    let n nn s sn a an w wn in
        n nn s sn a an build
        err "" assert-str= code 0 assert=
        n nn scratch-path scratch 2swap _sup_command run
        code 0 assert=
        out w wn assert-str=
    end
end

# The source does not compile; its errors have the message.
[*, src:ptr, src_len:int, message:ptr | message_len:int] -> [*]
word fails
    let s sn m mn in
        "bad" s sn "" build
        code 1 assert=
        err m mn assert-contains
    end
end

const SHAPES "import float.sl
struct Point field x i32 field y i32 end
type Fd int
type Meters float
struct Shape
    field id    u8
    field pos   Point
    field tags  u32 16
    field pts   Point 4
    field next  Shape*
    field fd    Fd
    field len   Meters
    field w     f32
    field raw   40
    field raws  3 5
end
struct Deep field a 1 field s Shape field b i16 end
"

const NESTED "
[* | d:Deep] -> [* | v:int]
word early Deep.s.pos.y@ end
word show puti 32 putc end
word main
    Deep.size alloc
    let d in
        d 0xaa Deep.a!
        d 77 Deep.s.pos.x!
        d -78 Deep.s.pos.y!
        d d Deep.s.addr Deep.s.next!
        d 5 as Fd Deep.s.fd!
        d 1.5 Deep.s.w!
        d 2.5 as Meters Deep.s.len!
        d -3 Deep.b!
        d early show d Deep.s.pos.x@ show d Deep.s.next@ Shape.pos.y@ show
        d 1 + 4 + u8@ 0 == show d 6 + i32@ show cr
        d Deep.s.fd@ show d Deep.b@ show d Deep.a@ show cr
        d Deep.s.w@ d Deep.s.len@ as float f* 100.0 f* float>int show cr
        d Deep.s.pos.y.addr d - show d Deep.s.addr d - show d Deep.s.raw.addr d - show
        d Deep.s.raws.addr d - show d Deep.s.pts.addr d - show cr
        Deep.s.pos.y.offset show Deep.s.size show Deep.s.tags.count show Deep.s.tags.size show
        Deep.s.pts.count show Deep.s.pts.size show Deep.s.raws.offset show cr
        Shape.size show Deep.size show Shape.pos.size show Shape.next.size show Shape.next.offset show cr
        d &Deep.s.pos.x@ call show cr
        d Deep.size free
    end
    0
end
"

test-each "structs in structs, pointers, kinds and arrays: their words" ( "-O0" ) ( "-O1" ) ( "-O2" ) ( "-O3" ) ( "--debug" )
    let a an in
        "nested" SHAPES NESTED str_cat a an "-78 77 -78 1 -78 
5 -3 170 
375 
6 1 134 174 74 
6 188 16 64 4 32 174 
188 191 8 8 105 
77 
" runs
    end
end

test-each "a field's word made when used is the code written by hand" ( "-O1" ) ( "-O2" ) ( "-O3" )
    let a an in
        SHAPES "[* | d:any] -> [* | v:any]
word by-word let d in defer 1 drop end d Deep.s.pos.y@ end end
word set-word Deep.s.pos.y! end
word main 0 end
" str_cat
        SHAPES "[* | d:any] -> [* | v:any]
word by-word let d in defer 1 drop end d 6 + i32@ end end
word set-word swap 6 + swap u32! end
word main 0 end
" str_cat
        let w wn h hn in
            "word" w wn a an " --emit-asm --no-dce" str_cat build code 0 assert=
            "word" read-scratch "w_main:" index_of
            "hand" h hn a an " --emit-asm --no-dce" str_cat build code 0 assert=
            "hand" read-scratch "w_main:" index_of
            let i j in
                i 0 > 1 assert=
                "word" read-scratch drop i "hand" read-scratch drop j assert-str=
            end
        end
    end
end

test "the words of a struct in blocks, macros, inline words, quotations and defers"
    "blocks" "import lang/quot.sl
struct Point field x i32 field y i32 end
struct S field p Point field n S* field t u16 3 end
[* | s:S] -> [* | n:int]
word f let s in defer s S.p.y@ puti cr end s S.p.x@ end end
[* | s:S] -> [* | n:int]
word g let s in 0 3 for i in i + s S.p.x@ + end end end
macro mm ` S.p.x@ ` emit ;
word h dup 3 S.p.x! mm end
inline word il S.p.y@ end
word main
    S.size alloc
    let s in
        s 4 S.p.x! s 9 S.p.y! s f puti cr s g puti cr s h puti cr s il puti cr
        q( S.p.y@ ) let c in s c qcall puti cr end
        s S.size free
    end
    0
end
" "--check-rstack" "9\n4\n15\n3\n9\n9\n" runs
end

test "a struct may come after the words that use it, and a word of the name is the one called"
    "after" "word f S.p.x@ end
word use S.p.y@ S.t.size + end
[* | s:any] -> [* | n:int]
word S.p.y@ drop 100 end
struct Point field x i32 field y i32 end
struct S field p Point field t u16 3 end
word main S.size alloc dup 7 S.p.x! dup f puti cr dup use puti cr S.size free 0 end
" "" "7\n106\n" runs
end

const CT "struct Point field x i32 field y i32 end
struct Shape field id u8 field pos Point field next Shape* end
word mk
    Shape.size alloc
    let p in
        p 5 Shape.pos.x! p -6 Shape.pos.y! p p Shape.next!
        p Shape.next@ Shape.pos.y@ p &Shape.pos.x@ call p Shape.pos.addr p -
        p Shape.size free
    end
end
word imm mk + + puti cr Shape.pos.y.offset puti cr ` 7 ` emit end immediate compile-only
word later 16 alloc dup 9 Late.b.x! dup Late.b.x@ swap 16 free end
struct Late field a 1 field b Point end
word now later puti cr end compile-only
compile-time now
word main imm puti cr mk puti puti puti cr later puti cr 0 end
"

test-each "compile-time code uses the words of a struct" ( "" ) ( "--check-references --check-rstack" ) ( "--Werror -W all" ) ( "--no-dce" )
    let a an in
        "ct" CT a an build
        code 0 assert= err "" assert-str=
        out "9\n0\n5\n" assert-contains
        "ct" scratch-path scratch 2swap _sup_command run
        out "7\n15-6\n9\n" assert-str=
    end
end

test "the words of a struct in the interpreter"
    scratch l2s-in "--repl" cmd_arg "struct Point field x i32 field y i32 end
struct S field p Point field n S* field t u16 3 end
S.size alloc let s in s 7 S.p.x! s s S.n! s S.n@ S.p.x@ puti cr end
S.t.count puti S.t.offset puti cr
word f S.p.y.addr end
4 f puti cr
S.zz@
5 S.t.addr puti cr
:quit
" cmd_stdin run
    out "7\n" assert-contains out "316\n" assert-contains out "8\n" assert-contains out "21\n" assert-contains
    err "unknown word 'S.zz@'" assert-contains
end

test "--emit-structs: fields of the new types"
    "sts" SHAPES "word main 0 end\n" str_cat "--emit-structs" build
    code 0 assert=
    out "struct Point 8 1 struct
field Point.x 0 4 - i32
field Point.y 4 4 - i32
struct Shape 188 1 struct
field Shape.id 0 1 - u8
field Shape.pos 1 8 - Point
field Shape.tags 9 64 16 u32
field Shape.pts 73 32 4 Point
field Shape.next 105 8 - Shape*
field Shape.fd 113 8 - Fd
field Shape.len 121 8 - Meters
field Shape.w 129 4 - f32
field Shape.raw 133 40 - 40
field Shape.raws 173 15 5 3
struct Deep 191 1 struct
field Deep.a 0 1 - 1
field Deep.s 1 188 - Shape
field Deep.b 189 2 - i16
" assert-str=
end

test "structs of files imported under a name, by name and private"
    "geo.sl" "struct Point field x i32 field y i32 end
type Id int
struct __Own field a 3 field p Point field id Id field next __Own* end
struct Box field a Point field o __Own field up Box* end
word box-size Box.size Box.o.p.y.offset end
" write-scratch 2drop
    "names" "import geo.sl as geo
struct Two field p geo.Point field b geo.Box end
[* | t:Two] -> [* | b:geo.Box]
word f Two.b.up@ end
word main box-size-of 0 Two.b.o.p.y.addr as int puti cr Two.size puti cr 0 end
word box-size-of geo.box-size puti cr puti cr end
" "" "15\n43\n23\n51\n" runs
end

test-each "a field that is none, or has not that form" (
    "Shape.z@" "help: the struct 'Shape' has no field 'z' (it has id, pos, tags, pts, next, fd, len, w, raw, raws)"
) ( "Shape.pos@" "help: 'Shape.pos' is a Point inside 'Shape': use 'Shape.pos.x@' or 'Shape.pos.addr'"
) ( "Deep.s.pos!" "help: 'Deep.s.pos' is a Point inside 'Shape': use 'Deep.s.pos.x!' or 'Deep.s.pos.addr'"
) ( "Shape.tags@" "help: 'Shape.tags' is an array: its elements are 'Shape.tags@[]'"
) ( "Shape.pts!" "help: 'Shape.pts' is an array: its elements are 'Shape.pts[]'"
) ( "Shape.tags[]@" "help: an element of the array is 'Shape.tags@[]'"
) ( "Shape.tags[]!" "help: an element of the array is 'Shape.tags![]'"
) ( "Shape.pts.x@" "help: 'Shape.pts' is an array of structs: 'Shape.pts[]' is an element's address"
) ( "Shape.raw@" "help: the field 'Shape.raw' has no @ or ! (its width is not 1, 2, 4 or 8 bytes): 'Shape.raw.addr' is its address"
) ( "Shape.pos.z@" "help: the struct 'Point' has no field 'z' (it has x, y)"
) ( "Shape.pos.x.q@" "help: 'Shape.pos.x' is no struct: it has no fields"
) ( "Shape.next.count" "help: 'Shape.next' is no array"
) ( "Shape.fd" "help: 'Shape.fd' is a field of 'Shape': use 'Shape.fd@', 'Shape.fd!' or 'Shape.fd.addr'"
) ( "&Shape.nxt@" "help: the struct 'Shape' has no field 'nxt'" )
    let w wn h hn in
        SHAPES "word main 0 " str_cat w wn str_cat " 0 end\n" str_cat h hn fails
        err "error[emission-unknown-word]: unknown word '" assert-contains
    end
end

test-each "a field's type and count that are wrong" (
    "struct S field a poin end" "[parser-struct-invalid]: invalid type 'poin' of the field 'a' in struct 'S': a number of bytes, a type (i8 u8 i16 u16 i32 u32 i64 u64 ptr f32 f64), a struct, NAME* or a kind"
) ( "struct Point field x 1 end\nstruct S field a Poin end" "or a kind; did you mean 'Point'?"
) ( "struct S field a S end" "invalid type 'S' of the field 'a' in struct 'S'"
) ( "struct S field a str end" "[parser-struct-invalid]: the field 'a' of 'S' cannot be a 'str': it takes 2 cells: import str.sl, which has the words for it"
) ( "struct S field a 4 0 end" "[parser-struct-invalid]: the field 'a' of 'S' needs a positive count, got 0"
) ( "const N 0\nstruct S field a 4 N end" "the field 'a' of 'S' needs a positive count, got N"
) ( "const N N\nstruct S field a 4 N end" "the field 'a' of 'S' needs a positive count, got N"
) ( "word N 3 end\nstruct S field a 4 N end" "[parser-struct-invalid]: expected `field` or `end`, got 'N'"
) ( "struct S field a 4 field b 1 field a end" "[parser-struct-invalid]: the field 'a' is in struct 'S' twice" )
    let s sn m mn in s sn "\nword main 0 end\n" str_cat m mn fails end
end

test-each "a field's type with a name in its brackets that is none" (
    "field m Map(str A*)" "invalid type 'Map(str A*)' of the field 'm': in the brackets of a type a struct's address is the struct's name, without `*`"
) ( "field m List(A*)" "invalid type 'List(A*)' of the field 'm': in the brackets"
) ( "field next Nope*" "invalid type 'Nope*' of the field 'next': there is no type of that name"
) ( "field next Nope**" "invalid type 'Nope**' of the field 'next': there is no type of that name"
) ( "field m Map(str nope)" "invalid type 'Map(str nope)' of the field 'm': a name in its brackets is no type"
) ( "field a int field m List(Map(str nope)) field c int" "invalid type 'List(Map(str nope))' of the field 'm': a name in its brackets is no type"
) ( "field m Map(str A)" "" ) ( "field m List(Later)" "" ) ( "field m Map(str List(Later))" "" ) ( "field m List(S)" "" ) ( "field m Map(str ptr)" "" )
    let f fn m mn in
        "import stdlib.sl\nimport smap.sl\nimport dyn_arr.sl\nstruct A field x int end\nstruct S " f fn str_cat " end\nstruct Later field y int end\nword main 0 end\n" str_cat
        mn if m mn fails else "brackets" 2swap "" build code 0 assert= end
    end
end

test "a field without a type is a cell"
    "cells" "struct Node
    field value         # a cell
    field next Node*
    field end
    field field
end
struct P field x field y i32 field z end
word main
    Node.size puti ' ' putc Node.next.offset puti ' ' putc Node.field.offset puti ' ' putc P.z.offset puti cr
    P.size alloc let p:P in 5 p.x! 6 p.y! -7 p.z! 1 p.x+! p.x@ puti p.y@ puti p.z@ puti cr p P.size free end
    0
end
" "" "32 8 24 12\n66-7\n" runs
    "cells2" "struct P field x field y i32 field z end\nword main 0 end\n" "--emit-structs" build
    code 0 assert=
    out "struct P 20 1 struct\nfield P.x 0 8 - 8\nfield P.y 8 4 - i32\nfield P.z 12 8 - 8\n" assert-contains
end

test "a const is a field's count"
    "counts" "const SIDE 3
const ROOM SIDE
struct Grid field cells u16 ROOM field pairs i32 0x2 field n i64 end
word main
    Grid.size puti cr Grid.cells.count puti cr Grid.pairs.offset puti cr
    Grid.size alloc let g:Grid in g 2 7 Grid.cells![] g 2 Grid.cells@[] puti cr g Grid.size free end
    0
end
" "" "22\n3\n6\n7\n" runs
end

test "the kinds of the words of a struct"
    "kinds" "struct Point field x i32 field y f32 end
type Fd int
struct Line field a Point field b Point field fd Fd field next Line* field n u32 3 end
struct Other field q end
[* | l:Line] -> [* | p:Point]
word a Line.a.addr end
[* | l:Line] -> [* | p:Other]
word b Line.a.addr end
[* | l:Line] -> [* | n:Line]
word c Line.next@ Line.next@ end
[* | l:Line] -> [* | n:Other]
word d Line.next@ end
[* | l:Line] -> [* | n:Fd]
word e Line.fd@ end
[* | p:Point] -> [* | n:Fd]
word f Line.fd@ end
[* | l:Line] -> [* | r:float]
word g dup Line.a.y@ swap Line.b.y@ + end
[*, l:Line | o:Other] -> [*]
word h Line.next! end
word main 0 a drop 0 b drop 0 c drop 0 d drop 0 e drop 0 f drop 0 g drop 0 0 h 0 end
" "import float.sl\n" 2swap str_cat "" build
    code 1 assert=
    err "'b' leaves a Point for its output p:Other" assert-contains
    err "'d' leaves a Line for its output n:Other" assert-contains
    err "'Line.fd@' takes p:Line, but gets a Point" assert-contains
    err "'Line.next!' takes next:Line, but gets an Other" assert-contains
    err "4 error(s) emitted" assert-contains
end

const ARRAYS "import float.sl
struct Point field x i32 field y i16 end
struct All
    field a u8 3 field b i8 3 field c u16 3 field d i16 3 field e u32 3 field f i32 3
    field g i64 3 field h f32 3 field i f64 3 field j ptr 3 field k 1 3 field l 2 3
    field m 4 3 field n 8 3 field p Point 3 field q All* 3 field r 5 3 field z u8
end
struct Outer field first 1 field in All end
"

const ELEMENTS "
word show puti 32 putc end
# Every element but i's of the arrays is what it was before (0x55 bytes).
[*, base:any | i:int] -> [*]
word guard
    let d i in
        3 for j in
            j i != if
                d j Outer.in.a@[] 0x55 == d j Outer.in.d@[] 0x5555 == and d j Outer.in.f@[] 0x55555555 == and
                d j Outer.in.g@[] 0x5555555555555555 == and d j Outer.in.p[] Point.y@ 0x5555 == and
                d j Outer.in.k@[] 0x55 == and d j Outer.in.m@[] 0x55555555 == and not if \"changed \" puts j puti cr end
            end
        end
        d Outer.in.z@ 0x55 == d Outer.first@ 0x55 == and not if \"changed\" puts end
    end
end
word main
    Outer.size alloc
    let d in
        3 for i in
            d Outer.size 0x55 memset
            d i -1 Outer.in.a![] d i -1 Outer.in.b![] d i -1 Outer.in.c![] d i -1 Outer.in.d![]
            d i -1 Outer.in.e![] d i -1 Outer.in.f![] d i -1 Outer.in.g![] d i 1.5 Outer.in.h![]
            d i 2.5 Outer.in.i![] d i d Outer.in.j![] d i -1 Outer.in.k![] d i -1 Outer.in.l![]
            d i -1 Outer.in.m![] d i -1 Outer.in.n![] d i d Outer.in.q![]
            d i Outer.in.p[] i 7 - Point.x! d i Outer.in.p[] i 9 - Point.y!
            d i Outer.in.a@[] show d i Outer.in.b@[] show d i Outer.in.c@[] show d i Outer.in.d@[] show
            d i Outer.in.e@[] show d i Outer.in.f@[] show d i Outer.in.g@[] show
            d i Outer.in.h@[] d i Outer.in.i@[] + float>int show
            d i Outer.in.j@[] d == show d i Outer.in.q@[] d == show
            d i Outer.in.k@[] show d i Outer.in.l@[] show d i Outer.in.m@[] show d i Outer.in.n@[] show
            d i Outer.in.p[] Point.x@ show d i Outer.in.p[] Point.y@ show
            d i Outer.in.r[] d Outer.in.r.addr - show d i Outer.[] d - Outer.size i * == show cr
            d i guard
        end
        d Outer.size free
    end
    0
end
"

test-each "the elements of arrays: each width and sign, their neighbours kept" ( "-O0" ) ( "-O1" ) ( "-O2" ) ( "-O3" ) ( "--debug" )
    let a an in
        "elems" ARRAYS ELEMENTS str_cat a an "255 -1 65535 -1 4294967295 -1 -1 4 1 1 255 65535 4294967295 -1 -7 -9 0 1 
255 -1 65535 -1 4294967295 -1 -1 4 1 1 255 65535 4294967295 -1 -6 -8 5 1 
255 -1 65535 -1 4294967295 -1 -1 4 1 1 255 65535 4294967295 -1 -5 -7 10 1 
" runs
    end
end

test "an array's elements in compile-time code, macros and a file imported under a name"
    "shapes.sl" "struct P field x i32 field y i32 end
struct S field n i64 field tags u16 4 field ps P 3 end
struct __H field a u8 4 end
word priv __H.size alloc let h in h 2 7 __H.a![] h 2 __H.a@[] h __H.size free end end
" write-scratch 2drop
    "arr2" "import shapes.sl as geo
import shapes.sl only S priv
[* | s:geo.S] -> [*]
word under
    let s in
        s 1 9 geo.S.tags![] s 1 geo.S.tags@[] puti s 1 geo.S.tags[] s - puti
        s 1 geo.S.[] s - puti s 2 geo.S.ps[] s - puti geo.priv puti cr
    end
end
macro third (t) ` 2 $t[] ` emit ;
word by-name
    let s in
        s 1 8 S.tags![] s 1 S.tags@[] puti s third S.ps s - puti s 1 S.[] s - puti priv puti cr
    end
end
word calc geo.S.size alloc let s in 4 for i in s i i 3 * geo.S.tags![] end 0 4 for i in s i geo.S.tags@[] + end s geo.S.size free end end
word now calc puti cr end
compile-time now
word main geo.S.size 2 * alloc let s in s under s by-name s geo.S.size 2 * free end 0 end
" "" build
    code 0 assert= err "" assert-str= out "18\n" assert-contains
    "arr2" scratch-path scratch 2swap _sup_command run
    out "91040327\n832407\n" assert-str=
end

test "a [] right after a word is a part of it, elsewhere two tokens"
    "tok.sl" "word main 0 foo[] foo [ ] S.t@[] &x[] f[1] ] 0 end\n" write-scratch
    let p pn in scratch l2s-in p pn cmd_arg "--emit-tokens" cmd_arg run end
    code 0 assert=
    out "1:1\tword\n1:6\tmain\n1:11\t0\n1:13\tfoo[]\n1:19\tfoo\n1:23\t[\n1:25\t]\n1:27\tS.t@[]\n1:34\t&x[]\n1:39\tf\n1:40\t[\n1:41\t1\n1:42\t]\n1:44\t]\n1:46\t0\n1:48\tend\n" assert-str=
    "word main 0 foo[] drop 0 end\n" "unknown word 'foo[]'" fails
    "struct S field t u8 3 field n u8 end\nword main 0 0 S.n[] drop 0 end\n" "help: 'S.n' is no array" fails
    "struct S field t 5 3 end\nword main 0 0 S.t@[] drop 0 end\n" "help: the field 'S.t' has no @ or ! (its width is not 1, 2, 4 or 8 bytes): 'S.t[]' is its address" fails
end

test "the kinds of an array's words"
    "akinds" "struct Point field x i32 end
type Fd int
struct S field ps Point 3 field fds Fd 4 field next S* 2 end
[* | s:S] -> [* | p:Point]
word a 1 S.ps[] end
[* | s:S] -> [* | p:S]
word b 1 S.ps[] end
[* | s:S] -> [* | f:Point]
word c 1 S.fds@[] end
[*, s:S | p:Point] -> [*]
word d 1 swap S.next![] end
[* | s:S] -> [* | s:S]
word e 1 S.[] 1 S.next@[] end
word main 0 a drop 0 b drop 0 c drop 0 0 d 0 e drop 0 end
" "" build
    code 1 assert=
    err "'b' leaves a Point for its output p:S" assert-contains
    err "'c' leaves a Fd for its output f:Point" assert-contains
    err "'S.next![]' takes next:S, but gets a Point" assert-contains
    err "3 error(s) emitted" assert-contains
end

# The C compiler: cc, gcc or clang (the test fails without one).
[*] -> [*, addr:ptr | len:int]
word cc
    "cc" have? if "cc" ret end
    "gcc" have? if "gcc" ret end
    "clang" have? if "clang" ret end
    "no C compiler found (expected one of: cc, gcc, clang)" fail-test ""
end

const C_TYPES "#include <stdint.h>
#include <stddef.h>
struct Pt { int x; short y; };
typedef struct Mix {
    signed char sc; unsigned char uc; char c; short s; unsigned short us;
    int i; unsigned int ui; long l; unsigned long ul; float f; double d; _Bool b;
    void *p; struct Pt pt; struct Pt pts[3]; unsigned short tags[5]; int8_t bytes[3];
    struct Mix *next; float fs[2]; double ds[2]; void *ps[2];
    unsigned lo : 3; unsigned hi : 5; int after;
} Mix;
union Num { int i; unsigned char bytes[4]; float f; struct Pt pt; };
"

const C_CODE "#include \"mix.h\"
void mix_fill(Mix *m) {
    m->sc = -1; m->uc = 200; m->c = -2; m->s = -300; m->us = 60000; m->i = -70000; m->ui = 4000000000u;
    m->l = -5; m->ul = 5; m->f = 1.5f; m->d = 2.5; m->b = 1; m->p = m; m->pt.x = -8; m->pt.y = 9;
    for (int k = 0; k < 3; k++) { m->pts[k].x = 10 + k; m->pts[k].y = -k; m->bytes[k] = -k; }
    for (int k = 0; k < 5; k++) m->tags[k] = 65000 + k;
    m->next = m; m->fs[0] = 0.5f; m->fs[1] = 1.0f; m->ds[0] = 3.0; m->ds[1] = 4.0; m->ps[0] = 0; m->ps[1] = m;
    m->lo = 5; m->hi = 17; m->after = -77;
}
long mix_sum(Mix *m) {
    return m->sc + m->uc + m->c + m->s + m->us + m->i + (long)m->ui + m->l + m->ul + (long)(m->f * 4) +
        (long)(m->d * 4) + m->b + (m->p == m) + m->pt.x * 3 + m->pt.y * 5 + m->pts[2].x * 7 + m->pts[1].y * 11 +
        m->tags[4] + m->bytes[2] * 13 + (m->next == m) + (long)(m->fs[1] * 8) + (long)(m->ds[1] * 8) + (m->ps[1] == m) +
        m->lo + m->hi + m->after;
}
long mix_off(int k) {
    size_t at[] = { sizeof(Mix), offsetof(Mix, pt), offsetof(Mix, pts), offsetof(Mix, tags), offsetof(Mix, fs), offsetof(Mix, after), sizeof(union Num) };
    return at[k];
}
"

const C_USE "import float.sl
cimport \"mix.h\"
extern void mix_fill(void *m)
extern long mix_sum(void *m)
extern long mix_off(int k)
word show puti 32 putc end
[* | m:Mix] -> [*]
word all
    let m in
        m Mix.sc@ show m Mix.uc@ show m Mix.c@ show m Mix.s@ show m Mix.us@ show m Mix.i@ show m Mix.ui@ show
        m Mix.l@ show m Mix.ul@ show m Mix.f@ m Mix.d@ + float>int show m Mix.b@ show m Mix.p@ m == show cr
        m Mix.pt.x@ show m Mix.pt.y@ show m 2 Mix.pts[] Pt.x@ show m 1 Mix.pts[] Pt.y@ show m 4 Mix.tags@[] show
        m 2 Mix.bytes@[] show m Mix.next@ Mix.pt.x@ show m 1 Mix.fs@[] m 1 Mix.ds@[] + float>int show
        m 1 Mix.ps@[] m == show m Mix.after@ show cr
    end
end
word main
    Mix.size alloc
    let m in
        m Mix.size 0 memset m mix_fill m all m mix_sum show
        m Mix.size 0 memset
        m -1 Mix.sc! m 200 Mix.uc! m -2 Mix.c! m -300 Mix.s! m 60000 Mix.us! m -70000 Mix.i! m 4000000000 Mix.ui!
        m -5 Mix.l! m 5 Mix.ul! m 1.5 Mix.f! m 2.5 Mix.d! m 1 Mix.b! m m Mix.p! m -8 Mix.pt.x! m 9 Mix.pt.y!
        m 2 Mix.pts[] 12 Pt.x! m 1 Mix.pts[] -1 Pt.y! m 4 65004 Mix.tags![] m 2 -2 Mix.bytes![] m m Mix.next!
        m 1 1.0 Mix.fs![] m 1 4.0 Mix.ds![] m 1 m Mix.ps![] m -77 Mix.after!
        m mix_sum 22 + show cr
        m Mix.size free
    end
    Mix.size 0 mix_off == Mix.pt.offset 1 mix_off == and Mix.pts.offset 2 mix_off == and Mix.tags.offset 3 mix_off == and
    Mix.fs.offset 4 mix_off == and Mix.after.offset 5 mix_off == and Num.size 6 mix_off == and show
    Mix.pts.count show Mix.tags.size show cr
    Num.size alloc
    let u in
        u 1.0 Num.f! u Num.i@ show u 3 Num.bytes@[] show u 3 0xc0 Num.bytes![] u Num.f@ 0.0 < show
        u -1 Num.pt.x! u 2 Num.bytes@[] show cr u Num.size free
    end
    0
end
"

test-each "the words of C's structs and unions agree with a C compiler's" ( "" ) ( "-O3" ) ( "-O0" )
    let a an in
        cc 2drop
        "mix.h" C_TYPES write-scratch 2drop "mix.c" C_CODE write-scratch
        let s sn in cc cmd_new "-c" cmd_arg "-g0" cmd_arg "-O1" cmd_arg s sn cmd_arg "-o" cmd_arg "mix.o" scratch-path cmd_arg run code 0 assert= end
        "cmix" C_USE a an " mix.o" str_cat build
        code 0 assert= err "" assert-str=
        "cmix" scratch-path scratch 2swap _sup_command run
        code 0 assert=
        out "-1 200 -2 -300 60000 -70000 4000000000 -5 5 4 1 1 
-8 9 12 -1 65004 -2 -8 5 1 -77 
4000054974 4000054974 
1 3 10 
1065353216 63 1 255 
" assert-str=
    end
end

test "a bit-field has no word, and a program's own word of a C field's name stays"
    "bitf" "cstruct B cfield a int end
cstruct Pt cfield x int cfield y short 3 end
cunion U cfield i int cfield p struct Pt cfield d double end
word Pt.x@ drop 42 end
word main 0 as ptr Pt.x@ puti Pt.x.offset puti Pt.y.count puti U.p.y.offset puti U.p.size puti cr 0 end
" "" "4203412\n" runs
    "cstruct Pt cfield x int cfield y short 3 end\nword main 0 as ptr Pt.y@ drop 0 end\n" "help: 'Pt.y' is an array: its elements are 'Pt.y@[]'" fails
end

const TYPED "import float.sl
struct Point field x i32 field y i32 end
type Fd int
struct Shape
    field pos Point field tags u32 16 field pts Point 4 field next Shape* field fd Fd
    field w f32 field raw 40 field c u8
end
"

const LOCALS "
word show puti 32 putc end
[* | p:Shape] -> [* | n:int]
word sum let p:Shape in 0 16 for i in i p.tags@[] + end p.pos.x@ + p.pos.y@ + end end
word tail let p:Shape in defer p.pos.x@ puti cr end 5 p.pos.x! p.pos.y@ end end
word main
    Shape.size 2 * alloc
    let p:Shape in
        3 p.pos.x!  -4 p.pos.y!  p p.next!  7 as Fd p.fd!  1.5 p.w!  200 p.c!
        16 for i in i i dup * p.tags![] end
        p.pos.x@ show p.pos.y@ show p.next@ p == show p.fd@ show p.w@ p.w@ + float>int show p.c@ show cr
        p.tags.count show p.tags.size show p.raw.offset show p.raw.addr p - show 2 p.pts[] p - show
        1 p.[] p - Shape.size == show 3 p.tags[] p - show cr
        2 p.pts[] let q:Point in
            9 q.y! q.y@ show
            # (an inner name hides the outer one)
            p.next@ let p:Shape in 11 p.pos.x! end
            2 p.pts[] let p:Point in 12 p.x! p.x@ show end
            p.pos.x@ show q.x@ show cr
        end
        0 let i in while i 3 < do 1 p.pos.x+! 1 i+! end end
        p.pos.x@ show p sum show cr
        p tail puti cr
        p Shape.size 2 * free
    end
    0
end
"

test-each "the fields of a let name with a struct's kind" ( "-O0" ) ( "-O1" ) ( "-O2" ) ( "-O3" ) ( "--debug" ) ( "--check-rstack" )
    let a an in
        "locals" TYPED LOCALS str_cat a an "3 -4 1 7 3 200 
16 64 124 124 88 1 20 
9 12 11 12 
14 1250 
5
-4
" runs
    end
end

test "a let name's field compiles to the code of the struct's word"
    TYPED "word get let p:Shape in p.pos.y@ p.c@ + end end
word elem let p:Shape i in i p.tags@[] end end
word put let p:Shape i v in i v p.tags![] end end
word main 0 end
" str_cat
    TYPED "word get let p in p Shape.pos.y@ p Shape.c@ + end end
word elem let p i in p i Shape.tags@[] end end
word put let p i v in p i v Shape.tags![] end end
word main 0 end
" str_cat
    let w wn h hn in
        "word" w wn "-O3 --emit-asm --no-dce" build code 0 assert=
        "word" read-scratch "w_main:" index_of
        "hand" h hn "-O3 --emit-asm --no-dce" build code 0 assert=
        "hand" read-scratch "w_main:" index_of
        let i j in
            i 0 > 1 assert=
            i j assert=
        end
    end
end

test-each "a field a let name does not have" (
    "p.z@" "'p' is a Shape: the struct 'Shape' has no field 'z' (it has pos, tags, pts, next, fd, w, raw, c)"
) ( "p.pos@" "'p.pos' is a Point inside 'Shape': use 'p.pos.x@' or 'p.pos.addr'"
) ( "p.tags@" "'p.tags' is an array: its elements are 'p.tags@[]'"
) ( "p.pos.x@[]" "'p.pos.x' is no array"
) ( "p.c" "'p.c' is a field of 'Shape': use 'p.c@', 'p.c!' or 'p.c.addr'"
) ( "p.raw!" "the field 'p.raw' has no @ or ! (its width is not 1, 2, 4 or 8 bytes): 'p.raw.addr' is its address"
) ( "p.pts@[]" "'p.pts' is an array of structs: use 'p.pts[]'"
) ( "p.pos.q!" "the struct 'Point' has no field 'q' (it has x, y)"
) ( "p.pos.q+!" "the struct 'Point' has no field 'q' (it has x, y)"
) ( "p.tags+!" "'p.tags' is an array: its elements are 'p.tags![]'"
) ( "p.pos+!" "'p.pos' is a Point inside 'Shape'" )
    let w wn m mn in
        TYPED "word main 0 let p:Shape in " str_cat w wn str_cat " end 0 end\n" str_cat m mn fails
        err "error[let-field-unknown]: " assert-contains
    end
end

test "a dot in a word that is no field of a let name"
    "dots" "struct S field a u8 end
word p.area 7 end
word s.a@ 1 end
word main 0 0 let p:S s in p.area puti s.a@ puti cr end 0 end
" "--Werror -W unused" "71\n" runs
    "struct S field a u8 end\nword main 0 let p in p.a@ end 0 end\n" "unknown word 'p.a@'" fails
    "struct S field a u8 end\nword main 0 let p in p.a@ end 0 end\n" "unknown word 'p.a@'" fails
end

test "the kinds of a let name's fields"
    "lkinds" "struct Point field x i32 end
struct S field p Point field n S* end
[* | s:S] -> [* | p:Point]
word f let s:S in s.p.addr s.n@ s.n! end end
[* | s:S] -> [* | p:Point]
word g let s:S in s.n@ end end
[* | s:S] -> [*]
word h let s:S in s.p.addr s.n! end end
word main 0 f drop 0 g drop 0 h 0 end
" "" build
    code 1 assert=
    err "'g' leaves a S for its output p:Point" assert-contains
    err "'S.n!' takes n:S, but gets a Point" assert-contains
    err "2 error(s) emitted" assert-contains
end

const CT_TYPED "struct Point field x i32 field y i32 end
struct Shape field pos Point field tags u32 16 field c u8 field next Shape* end
word calc
    Shape.size alloc
    let p:Shape in
        3 p.pos.x! 200 p.c! p p.next!
        16 for i in i i dup * p.tags![] end
        0 16 for i in i p.tags@[] + end
        p.next@ let q:Shape in q.pos.x@ + q.c@ + q.tags.count + end
        p.pos.y.addr p - + 2 p.tags[] p - +
        p Shape.size free
    end
end
struct Later field a 3 field b Point end
word imm calc puti cr 0 let p:Later in p.b.offset puti cr end ` 7 ` emit end immediate compile-only
word now calc puti cr end
compile-time now
word main calc puti cr 0 end
"

test-each "a let name's fields in compile-time code" ( "" ) ( "--check-references --check-rstack" ) ( "--Werror -W all" ) ( "--ct-run-main" )
    let a an in
        "ctl" CT_TYPED a an build
        code 0 assert= err "" assert-str=
        out "1479\n" assert-contains
        "ctl" scratch-path scratch 2swap _sup_command run
        out "1479\n" assert-str=
    end
end

test "a field a let name does not have in compile-time code"
    "struct S field a u8 end\nword f 0 let p:S in p.b@ end end immediate compile-only\nword main 0 end\n"
    "the struct 'S' has no field 'b' (it has a)" fails
    err "error[let-field-unknown]: " assert-contains
end

test "a let name's fields in the interpreter"
    scratch l2s-in "--repl" cmd_arg "struct S field a i32 field t u16 3 end
S.size alloc let s:S in -7 s.a! 2 40 s.t![] s.a@ 2 s.t@[] + puti cr end
0 let s:S in s.b@ end
S.size alloc let s:S in 1 s.a! s.a@ puti cr end
:quit
" cmd_stdin run
    out "33\n" assert-contains out "1\n" assert-contains
    err "the struct 'S' has no field 'b' (it has a, t)" assert-contains
end

const VARIANT "import lang/enum.sl
struct Pt field x i32 field y i32 end
variant Shape case dot case rect w h:int case at p:Pt next:Shape end
word main
    7 9 Shape.rect let s:Shape in
        s.rect.w@ puti 5 s.rect.h! s.rect.h@ puti s.rect.h.addr s - puti cr
        s Shape.free
    end
    Pt.size halloc 0 Shape.at let s:Shape in
        8 s.at.p@ let p:Pt in p.y! p.y@ puti end
        s s.at.next! s.at.next@ s == puti cr
        s.at.p@ hfree s Shape.free
    end
    0
end
"

test-each "a variant's fields through a let name" ( "" ) ( "-O3 --Werror" ) ( "--ct-run-main" )
    let a an in
        "vari" VARIANT a an build
        code 0 assert= err "" assert-str=
        "vari" scratch-path scratch 2swap _sup_command run
        out "7516\n81\n" assert-str=
    end
end

test "the kinds of a variant's fields"
    VARIANT "\nword f 0 let s:Shape in s.at.next@ let p:Pt in p drop end s s.at.p! end end\n" str_cat
    "varik" 2swap "" build
    code 1 assert=
    err "'p' is a Pt; a Shape is stored in it" assert-contains
    err "'Shape.at.p!' takes " assert-contains
    err "2 error(s) emitted" assert-contains
    "import lang/enum.sl\nvariant S case a x end\nword main 0 let s:S in s.a.y@ end 0 end\n"
    "'s' is a S: the struct 'S' has no field 'a.y' (it has a.x)" fails
end

test "a field of a variant's kind is its address"
    "varf" "import lang/enum.sl
variant Shape case dot case rect w:int h:int end
struct Box field s Shape field n u8 field two Shape 2 end
word main
    Box.size puti cr
    3 4 Shape.rect Box.size alloc let s:Shape b:Box in
        b s Box.s! b 1 s Box.two![] b.s@ s == puti b 1 Box.two@[] Shape.rect.h@ puti cr
    end
    0
end
" "--Werror" "25\n14\n" runs
end

const RECORD "word field-map let name off type in map-new \"name\" name map-set \"offset\" off map-set \"type\" type map-set end end compile-only
word mk
    \"Rec\" 24 list-new
    \"head.kind\" 0 \"u16\" field-map list-append \"head.pos\" 4 \"Point\" field-map list-append
    \"next\" 16 \"Rec*\" field-map list-append
    ct-struct-record
end
compile-only
struct Point field x i32 field y i32 end
compile-time mk
"

test "ct-struct-record: a struct compile-time code describes"
    "recs" RECORD "[* | r:Rec] -> [* | p:Point]
word f let r:Rec in r.head.pos.addr end end
word main
    24 alloc let r:Rec in
        70001 r.head.kind! r.head.kind@ puti -3 r.head.pos.y! r f Point.y@ puti r r.next! r.next@ r == puti
        r Rec.next.offset + @ r == puti cr r 24 free
    end
    0
end
" str_cat "--Werror -W all" "4465-311\n" runs
    "recs" RECORD "word main 0 end\n" str_cat "--emit-structs" build
    out "struct Rec 24 8 record
field Rec.head.kind 0 2 - u16
field Rec.head.pos 4 8 - Point
field Rec.next 16 8 - Rec*
" assert-contains
    "word mk \"R\" 8 list-new \"x\" list-append ct-struct-record end compile-only\ncompile-time mk\nword main 0 end\n"
    "error[ct-argument-type]: ct-struct-record: a field is a map of a name, an offset and a type" fails
    "word mk \"R\" \"8\" list-new ct-struct-record end compile-only\ncompile-time mk\nword main 0 end\n"
    "error[ct-argument-type]: ct-struct-record: the size must be an integer" fails
    "word mk \"R\" 8 list-new map-new \"name\" \"a\" map-set \"offset\" 0 map-set \"type\" \"nope\" map-set list-append ct-struct-record end compile-only
compile-time mk\nword main 0 end\n"
    "error[parser-struct-invalid]: invalid type 'nope' of the field 'a' in struct 'R'" fails
end

test "ct-kind-fields: a library's word for the fields on a let name"
    "kf" "word cell ct-parser-current let name kind rest at in
    name \"c\" string-equal? static-assert kind \"Cell\" string-equal? static-assert rest \".a.b\" string-equal? static-assert
    list-new at name token-with-lexeme list-append at \"@\" token-with-lexeme list-append ct-parser-inject
end end immediate compile-only
type Cell ptr
word mk \"Cell\" \"cell\" ct-kind-fields end compile-only
compile-time mk
word c.own 5 end
word main 8 alloc as Cell let c:Cell in c 7 ! c.a.b puti c.own puti cr c 8 free end 0 end
" "" "75\n" runs
    "word mk \"Nope\" \"cell\" ct-kind-fields end compile-only\ncompile-time mk\nword main 0 end\n"
    "unknown type 'Nope'" fails
    "type Cell ptr\nword mk \"Cell\" \"cell\" ct-kind-fields end compile-only\ncompile-time mk\nword main 0 let c:Cell in c.x end drop 0 end\n"
    "error[let-field-unknown]: 'cell', the word for the fields of a Cell, is no immediate word" fails
end

const OPEN "struct Row field a i32 field b i64 end
struct Msg field len u32 field kind u16 field rows Row ... end
struct Text field n int field bytes u8 ... end
struct Cells field at Cells* field v float ... end
struct Raw field n u8 field parts 3 ... end
"

test-each "an array of open length: the size without it, with room for n, and its elements" ( "-O0" ) ( "" ) ( "-O3" ) ( "--check-memory" )
    let a an in
        "open" "import arena.sl\nimport float.sl\n" OPEN str_cat "word show puti 32 putc end
word main
    Msg.size show Msg.rows.offset show 0 Msg.size_for show 3 Msg.size_for show Text.size show 5 Text.size_for show 2 Cells.size_for show 4 Raw.size_for show cr
    3 Msg.size_for alloc as Msg let m:Msg in
        3 m.len! 7 m.kind!
        3 for i in m i Msg.rows[] i 1 + Row.a! i m.rows[] i 100 * Row.b! end
        m.len@ show m.kind@ show m 2 Msg.rows[] Row.a@ show 2 m.rows[] Row.b@ show m 1 Msg.rows[] m - show m.rows.addr m - show cr
        m 3 Msg.size_for free
    end
    4096 arena_new let arena in
        arena 5 Text.size_for arena_alloc as Text let t:Text in
            5 t.n! 5 for i in t i 'a' i + Text.bytes![] end
            t.bytes.addr t.n@ write_buf 32 putc 4 t.bytes@[] show cr
        end
        arena arena_free
    end
    2 Cells.size_for alloc as Cells let c:Cells in c 0 1.5 Cells.v![] 1 2.5 c.v![] 0 c.v@[] 1 c.v@[] + float>int show cr end
    0
end
" str_cat a an "6 6 6 42 8 13 24 13 
3 7 3 200 18 6 
abcde 101 
4 
" runs
    end
end

test "S.size_for is the code of the size by hand, and an array of structs' in the structs' words"
    OPEN "word room Msg.size_for end\nword nth Msg.rows[] end\nword main 0 end\n" str_cat
    OPEN "word room Row.size * Msg.size + end\nword nth let m i in m Msg.rows.addr i Row.[] end end\nword main 0 end\n" str_cat
    let w wn h hn in
        "oroom" w wn "-O3 --emit-asm --no-dce" build code 0 assert=
        "oroom" read-scratch "w_main:" index_of
        "ohand" h hn "-O3 --emit-asm --no-dce" build code 0 assert=
        "ohand" read-scratch "w_main:" index_of
        let i j in i 0 > assert-true i j assert= end
    end
end

const OPEN_C "#include <stddef.h>
#include <stdlib.h>
#include <stdint.h>
struct R { int a; long b; short c; };
struct A { unsigned n; char k; struct R rows[]; };
struct B { char k; double v[]; };
struct C { long n; char k; char text[]; };
struct D { short n; int k; short v[]; };
#define ROW(T, F) sizeof(struct T), _Alignof(struct T), offsetof(struct T, F), sizeof(((struct T *)0)->F[0])
long open_at(int k) {
    size_t at[] = { ROW(A, rows), ROW(B, v), ROW(C, text), ROW(D, v) };
    return at[k];
}
struct A *open_make(int n) {
    struct A *a = malloc(sizeof(struct A) + n * sizeof(struct R));
    a->n = n; a->k = -3;
    for (int i = 0; i < n; i++) { a->rows[i].a = i; a->rows[i].b = i * 1000L; a->rows[i].c = -i; }
    return a;
}
long open_sum(struct A *a) {
    long s = a->k;
    for (unsigned i = 0; i < a->n; i++) s += a->rows[i].a * 2 + a->rows[i].b * 3 + a->rows[i].c * 5;
    return s;
}
"

const OPEN_C_USE "
extern long open_at(int k)
extern void *open_make(int n)
extern long open_sum(void *a)
word show puti 32 putc end
word main
    A.size 0 open_at == A.align 1 open_at == and A.rows.offset 2 open_at == and 5 A.size_for 5 3 open_at * 0 open_at + == and show
    B.size 4 open_at == B.align 5 open_at == and B.v.offset 6 open_at == and 5 B.size_for 5 7 open_at * 4 open_at + == and show
    C.size 8 open_at == C.align 9 open_at == and C.text.offset 10 open_at == and 5 C.size_for 5 11 open_at * 8 open_at + == and show
    D.size 12 open_at == D.align 13 open_at == and D.v.offset 14 open_at == and 5 D.size_for 5 15 open_at * 12 open_at + == and show cr
    4 open_make as A let a:A in
        a.n@ show a.k@ show 3 a.rows[] R.b@ show 3 a.rows[] R.c@ show a open_sum show cr
    end
    2 A.size_for alloc as A let a:A in
        2 a.n! 1 a.k!
        2 for i in i a.rows[] let r:R in 10 r.a! 20 r.b! 30 r.c! end end
        a open_sum show cr
    end
    0
end
"

const OPEN_CSTRUCTS "cstruct R cfield a int cfield b long cfield c short end
cstruct A cfield n uint32_t cfield k char cfield rows struct R ... end
cstruct B cfield k char cfield v double ... end
cstruct C cfield n long cfield k char cfield text char ... end
cstruct D cfield n short cfield k int cfield v short ... end
"

const OPEN_ZERO "cstruct R cfield a int cfield b long cfield c short end
cstruct A cfield n uint32_t cfield k char cfield rows struct R 0 end
cstruct B cfield k char cfield v double 0 end
cstruct C cfield n long cfield k char cfield text char 0 end
cstruct D cfield n short cfield k int cfield v short 0 end
"

test-each "a cstruct's array of open length lies where a C compiler has a flexible array member" (
    "..." OPEN_CSTRUCTS
) ( "a COUNT of 0" OPEN_ZERO
) ( "cimport" "cimport \"open.h\"\n" )
    let what what_len types types_len in
        cc 2drop
        OPEN_C "struct R {" index_of let from in
            "open.h" OPEN_C from - swap from + swap 2dup "#define" index_of nip write-scratch 2drop
        end
        "open.c" OPEN_C write-scratch
        let s sn in cc cmd_new "-c" cmd_arg "-g0" cmd_arg "-O1" cmd_arg s sn cmd_arg "-o" cmd_arg "open.o" scratch-path cmd_arg run code 0 assert= end
        "copen" types types_len OPEN_C_USE str_cat " open.o" build
        code 0 assert= err "" assert-str=
        "copen" scratch-path scratch 2swap _sup_command run
        code 0 assert=
        out "1 1 1 1 \n4 -3 3000 -3 17979 \n461 \n" assert-str=
    end
end

test-each "what an array of open length cannot be" (
    "struct A field x int ... field y int end" "the field 'y' of 'A' comes after 'x ...'; an array of open length is the last field"
) ( "cstruct A cfield x int ... cfield y int end" "the field 'y' of 'A' comes after 'x ...'; an array of open length is the last field"
) ( "struct A field m Msg end" "the field 'm' of 'A' cannot be a 'Msg': it ends in 'rows', an array of open length; keep its address (Msg*)"
) ( "struct A field m Msg 3 end" "the field 'm' of 'A' cannot be a 'Msg': it ends in 'rows', an array of open length; keep its address (Msg*)"
) ( "cstruct I cfield n int cfield v int ... end\ncstruct A cfield m struct I end" "the field 'm' of 'A' cannot be a 'I': it ends in 'v', an array of open length; keep its address (I*)"
) ( "cunion A cfield x int cfield y int ... end" "an array of open length cannot be in a cunion"
) ( "word main Msg.rows.count end" "help: 'Msg.rows' is an array of open length: the program knows how many there are; 'Msg.size_for' [* | count:int] -> [* | int] is the size with so many"
) ( "word main Msg.rows.size end" "help: 'Msg.rows' is an array of open length"
) ( "word main 0 3 Msg.[] end" "help: 'Msg' ends in 'rows', an array of open length: an array of them has no fixed step, keep their addresses"
) ( "word main let m:Msg in m.rows.count end end" "'m.rows' is an array of open length"
) ( "word main let m:Msg in 2 m.[] end end" "'m' is a Msg: 'Msg' ends in 'rows', an array of open length: an array of them has no fixed step"
) ( "word main 3 Row.size_for end" "unknown word 'Row.size_for'"
) ( "import soa.sl\nmake Msgs Soa(Msg)" "Soa(Msg): Msg ends in 'rows', an array of open length, so each one's size is its own"
) ( "import lang/derive.sl\nderive eq for Msg" "derive eq: 'Msg.rows' is an array of open length: nothing says how many there are; write the word yourself"
) ( "import lang/derive.sl\nderive hash for Msg" "derive hash: 'Msg.rows' is an array of open length"
) ( "import lang/derive.sl\nimport json.sl\nderive json for Msg" "derive json: 'Msg.rows' is an array of open length"
) ( "import relptr.sl\nrelative struct A field x i32 field k rel A ... end" "an array of open length has no count a file could be checked with: make the field `rels T`"
) ( "import relptr.sl\nrelative struct A field x i32 field k rel Msg end" "Msg.rows is an array of open length, which has no count a file could be checked with" )
    let s sn m mn in
        OPEN s sn str_cat s sn "word main" index_of 0 < if "\nword main 0 end\n" str_cat end m mn fails
    end
end

test "a struct that ends in an array of open length is shown with [...], pointed to and listed"
    "oshow" "import lang/derive.sl\nimport lang/typeinfo.sl\n" OPEN str_cat "derive show for Msg
type-info Msg
type-info Raw
struct Link field to Msg* end
word main
    2 Msg.size_for alloc as Msg let m:Msg in
        2 m.len!
        64 strbuf_new m Msg.show strbuf_str puts
        m type-of Msg print_any
        Link.size alloc as Link let l:Link in m l.to! l.to@ Msg.len@ puti cr end
    end
    1 Raw.size_for alloc as Raw type-of Raw print_any
    0
end
" str_cat "" "Msg(len: 2, kind: 0, rows: [...])\nMsg(len: 2, kind: 0, rows: [...])\n2\nRaw(n: 0, parts: [...])\n" runs
    "olist" OPEN "word main 0 end\n" str_cat "--emit-structs" build
    code 0 assert=
    out "field Msg.rows 6 12 ... Row\n" assert-contains
end

test "a private struct's words beside a local with the file's name"
    "node" "private
    struct Node field n int end
    word held let node:Node in 5 node.n! node Node.n@ node 1 Node.n! node.n@ + end end
    word early 8 alloc let node:Node in node 7 Node.n! node Node.n@ puti cr end end compile-only
end
compile-time early
word main 8 alloc held puti cr 0 end
" "" "6\n" runs
end
