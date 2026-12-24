# The forms of struct fields beyond a width: structs in structs, pointers
# to structs, fields of a kind, arrays, and the words made of them when they
# are first used.
#
#   tools/l2tests/run.sh tools/l2tests/test_structs.sl

import ./support.sl

#build [*, name, name_len, src, src_len, args | args_len] -> [*]
# Writes the source (after an import of the stdlib) to NAME.sl in the
# scratch directory and compiles it there to NAME with the arguments (split
# at spaces): code, out and err are the compiler's.
word build
    let n nn s sn a an in
        n nn ".sl" str_cat "import stdlib.sl\n" s sn str_cat write-scratch
        let p pn in
            scratch l2s-in p pn cmd_arg a an args "--no-cache" cmd_arg "-o" cmd_arg n nn cmd_arg run
        end
    end
end

#runs [*, name, name_len, src, src_len, args, args_len, want | want_len] -> [*]
# The source compiles without a word on stderr, and its program writes that.
word runs
    let n nn s sn a an w wn in
        n nn s sn a an build
        err "" assert-str= code 0 assert=
        n nn scratch-path scratch 2swap _sup_command run
        code 0 assert=
        out w wn assert-str=
    end
end

#fails [*, src, src_len, message | message_len] -> [*]
# The source does not compile; its errors have the message.
word fails
    let s sn m mn in
        "bad" s sn "" build
        code 1 assert=
        err m mn assert-contains
    end
end

const SHAPES "import float.sl
struct Point field x i32 field y i32 end
kind Fd int
kind Meters float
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
#early [* | d:Deep] -> [* | v:int]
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
        d 1 + 4 + c@ 0 == show d 6 + i32@ show cr
        d Deep.s.fd@ show d Deep.b@ show d Deep.a@ show cr
        d Deep.s.w@ d Deep.s.len@ f* 100.0 f* float>int show cr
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
        SHAPES "#by-word [* | d] -> [* | v]
word by-word with d in defer 1 drop end d @ Deep.s.pos.y@ end end
word set-word Deep.s.pos.y! end
word main 0 end
" str_cat
        SHAPES "#by-word [* | d] -> [* | v]
word by-word with d in defer 1 drop end d @ 6 + i32@ end end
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
    "blocks" "import quot.sl
struct Point field x i32 field y i32 end
struct S field p Point field n S* field t u16 3 end
#f [* | s:S] -> [* | n]
word f with s in defer s @ S.p.y@ puti cr end s @ S.p.x@ end end
#g [* | s:S] -> [* | n]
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
#S.p.y@ [* | s] -> [* | n]
word use S.p.y@ S.t.size + end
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
kind Id int
struct __Own field a 3 field p Point field id Id field next __Own* end
struct Box field a Point field o __Own field up Box* end
word box-size Box.size Box.o.p.y.offset end
" write-scratch 2drop
    "names" "import geo.sl as geo
struct Two field p geo.Point field b geo.Box end
#f [* | t:Two] -> [* | b:geo.Box]
word f Two.b.up@ end
word main box-size-of 0 Two.b.o.p.y.addr puti cr Two.size puti cr 0 end
word box-size-of geo.box-size puti cr puti cr end
" "" "15\n43\n23\n51\n" runs
end

test-each "a field that is none, or has not that form" (
    "Shape.z@" "help: the struct 'Shape' has no field 'z' (it has id, pos, tags, pts, next, fd, len, w, raw, raws)"
) ( "Shape.pos@" "help: 'Shape.pos' is a Point inside 'Shape': use 'Shape.pos.x@' or 'Shape.pos.addr'"
) ( "Deep.s.pos!" "help: 'Deep.s.pos' is a Point inside 'Shape': use 'Deep.s.pos.x!' or 'Deep.s.pos.addr'"
) ( "Shape.tags@" "help: 'Shape.tags' is an array: its elements are 'Shape.tags@[]'"
) ( "Shape.pts!" "help: 'Shape.pts' is an array: its elements are 'Shape.pts[]'"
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
) ( "struct S field a str end" "[parser-struct-invalid]: the field 'a' of 'S' cannot be a 'str': it takes 2 cells; use a ptr and an i64"
) ( "struct S field a 4 0 end" "[parser-struct-invalid]: the field 'a' of 'S' needs a positive count, got 0"
) ( "struct S field a 4 field b 1 field a 8 end" "[parser-struct-invalid]: the field 'a' is in struct 'S' twice" )
    let s sn m mn in s sn "\nword main 0 end\n" str_cat m mn fails end
end

test "the kinds of the words of a struct"
    "kinds" "struct Point field x i32 field y f32 end
kind Fd int
struct Line field a Point field b Point field fd Fd field next Line* field n u32 3 end
struct Other field q 8 end
#a [* | l:Line] -> [* | p:Point]
word a Line.a.addr end
#b [* | l:Line] -> [* | p:Other]
word b Line.a.addr end
#c [* | l:Line] -> [* | n:Line]
word c Line.next@ Line.next@ end
#d [* | l:Line] -> [* | n:Other]
word d Line.next@ end
#e [* | l:Line] -> [* | n:Fd]
word e Line.fd@ end
#f [* | p:Point] -> [* | n:Fd]
word f Line.fd@ end
#g [* | l:Line] -> [* | r:float]
word g dup Line.a.y@ swap Line.b.y@ + end
#h [*, l:Line | o:Other] -> [*]
word h Line.next! end
word main 0 a drop 0 b drop 0 c drop 0 d drop 0 e drop 0 f drop 0 g drop 0 0 h 0 end
" "import float.sl\n" 2swap str_cat "" build
    code 0 assert=
    err "'b' leaves a Point for its output p:Other" assert-contains
    err "'d' leaves a Line for its output n:Other" assert-contains
    err "'Line.fd@' takes p:Line, but gets a Point" assert-contains
    err "'Line.next!' takes next:Line, but gets an Other" assert-contains
    err "4 warning(s) emitted" assert-contains
end
