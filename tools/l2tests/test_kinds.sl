# Kinds: `kind` declarations, `as`, let names of a kind, the cells an
# effect's items stand for, --emit-kinds, their errors.
#
#   tools/l2tests/run.sh tools/l2tests/test_kinds.sl

import ./support.sl

# Writes the source (after an import of the stdlib) to NAME.sl in the
# scratch directory and compiles it there to NAME with the arguments (split
# at spaces): code, out and err are the compiler's.
[*, name:ptr, name_len:int, src:ptr, src_len:int, args:ptr | args_len:int] -> [*]
word build
    let n nn s sn a an in
        n nn ".sl" str_cat "import stdlib.sl\n" s sn str_cat write-scratch
        let p pn in
            scratch l2s-in p pn cmd_arg "-W no-suspicious" args a an args "-o" cmd_arg n nn cmd_arg run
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

# What --emit-kinds writes for the file of the scratch directory.
[*, name:ptr | name_len:int] -> [*, addr:ptr | len:int]
word file-kinds
    let n nn in scratch l2s-in n nn cmd_arg "--emit-kinds" cmd_arg run end
    code 0 assert=
    out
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

const KINDS "type Fd int
type Span (ptr int)
type Both (Span Fd)
type Fd int
struct Point field x field y end
cstruct CP cfield a int end
type Origin Point
type Path str
[*, s:Span | n:int] -> [*]
word show puti puts end
[*, fd:Fd | s:str] -> [*]
word fd-puts puts drop end
[*] -> [* | b:Both]
word both \"b\" 9 as Both end
[*] -> [* | p:Path]
word path \"/tmp\" as Path end
word main
    \"abc\" as Span 3 show
    3 as Fd \"hi\" fd-puts
    \"xyz\" 4 as Fd 5 as Point
    let s:Span n:Fd p:Point in
        s puts s.len puti s.ptr u8@ puti n as int puti p as int puti cr
        \"q\" s! s puts 8 n! n as int puti cr
    end
    both let sp:str fd in sp puts fd as int puti cr end
    path let p:Path in p puts end
    0
end
"

const PRINTED "import decimal.sl
import process.sl
import str.sl
import strbuf.sl
word main
    1.5 PRINT
    3 dec_from_int PRINT
    8 alloc PRINT
    \"abc\" drop PRINT
    getpid PRINT
    0
end
"

test-each "the words that print an int do not take a float, a Dec, an address or a Pid"
    ( "puti" ) ( "int>str" ) ( "strbuf_append_int" )
    let w wn in
        "printed" PRINTED "PRINT" w wn "strbuf_append_int" streq if "let x in 64 strbuf_new x " else "" end
        # (the value under the buffer, by a let name)
        w wn str_cat w wn "strbuf_append_int" streq if " drop end" elif w wn "int>str" streq if " puts" else "" end str_cat
        replace "" build
        err "' takes n:int, but gets a float" assert-contains
        err "gets a Dec" assert-contains err "gets a ptr" assert-contains err "gets a Pid" assert-contains
    end
end

test-each "kinds make no code" ( "-O0" ) ( "-O2" ) ( "-O3" ) ( "--debug" )
    let a an in
        "kinds" KINDS a an "3abc
hi
xyz
312045
q
8
b
9
/tmp
" runs
    end
end

# A list and a map as a library declares them.
[*] -> [* | str]
word ROWS "import hma.sl
import float.sl
type Row(a) ptr
type Table(k v) ptr
struct Person field friends Row(Person) field age int end
struct Dog field legs int end
[* | cap:int] -> [* | own xs:Row(a)]
word row-new 8 * 8 + halloc dup 0 ! end
[*, xs:Row(a) | x:a] -> [* | xs:Row(a)]
word row-push let xs x in xs 8 + xs @ 8 * + x ! xs dup @ 1 + over swap ! end end
[*, xs:Row(a) | i:int] -> [* | a]
word row-get 8 * + 8 + @ end
[*, t:Table(str v), key:str | value:v] -> [* | t:Table(str v)]
word table-set over drop drop 2drop end
[* | t:Table(str v)] -> [* | v]
word table-first drop 7 end
" end

test-each "types in brackets: what fits"
    ( "4 row-new let xs:Row(Person) in xs Person.size halloc as Person row-push drop xs 0 row-get let p:Person in 41 p.age! xs p.friends! p.age@ 1 + p.friends@ xs == + puti end end" "43" )
    ( "4 row-new 1.5 row-push 2.5 row-push as Row(float) dup 0 row-get swap 1 row-get * float>int puti" "3" )
    # (what is in it is not said, or anything)
    ( "4 row-new 1.5 row-push 2 row-push let xs:Row in xs \"a\" drop row-push drop xs 1 row-get puti end" "2" )
    ( "4 row-new let xs:Row(any) in xs 1.5 row-push 3 row-push drop xs 1 row-get as int puti end" "3" )
    ( "8 halloc as Table(str int) \"a\" 3 table-set table-first 1 + puti" "8" )
    ( "8 halloc as Table(str Row(int)) \"a\" 4 row-new as Row(int) table-set table-first drop 1 puti" "1" )
    # (a pointer moved keeps what it points to)
    ( "24 halloc as ptr(float) let f in 3 for i in i 1 + int>float f i 8 * + swap ! end f @ f 8 + @ * f 16 + @ + float>int puti end" "5" )
    let a an want wn in
        "rows" ROWS "word main " str_cat a an str_cat " 0 end\n" str_cat "" want wn runs
    end
end

test-each "types in brackets: what does not"
    ( "4 row-new let xs:Row(Person) in xs Dog.size halloc as Dog row-push drop end" "'row-push' puts a Dog where Person belongs" )
    ( "4 row-new as Row(Person) 5 row-push drop" "'row-push' puts an int where Person belongs" )
    ( "8 halloc as Table(str int) \"a\" 3.5 table-set drop" "'table-set' puts a float where int belongs" )
    ( "8 halloc as Table(str int) 0 row-get drop" "'row-get' takes xs:Row(a), but gets a Table(str int)" )
    ( "8 halloc as Table(int int) \"a\" 3 table-set drop" "'table-set' takes t:Table(str v), but gets a Table(int int)" )
    ( "8 halloc as Row(str) 0 row-get drop" "elements of one cell, and a 'str' is 2 cells" )
    ( "8 halloc as ptr(float) let f in f 8 + 7 ! end" "'!' puts an int where float belongs (it is given a ptr(float))" )
    ( "8 halloc as Row(Foo) drop" "unknown type 'Foo'" )
    ( "8 halloc as Row(int int) drop" "the type 'Row' takes 1 type in brackets, not 2" )
    ( "8 halloc let d:Dog(int) in d drop end" "the type 'Dog' takes no types in brackets" )
    let a an want wn in
        "rows" ROWS "word main " str_cat a an str_cat " 0 end\n" str_cat "" build
        code 0 != assert-true
        err want wn assert-contains
    end
end

test "--emit-kinds"
    "kinds" KINDS "--emit-kinds" build
    code 0 assert=
    out "any any any 1 -
int int int 1 -
ptr ptr ptr 1 -
bool int int 1 -
float float float 1 -
str tuple str 2 ptr,int
Err distinct int 1 -
Fd distinct int 1 -
Pid distinct int 1 -
Span tuple Span 2 ptr,int
Both tuple Both 3 ptr,int,Fd
Point pointer ptr 1 -
CP pointer ptr 1 -
Origin pointer Point 1 -
Path tuple str 2 ptr,int
" assert-str=
end

test "an item of a kind of more cells counts them"
    "count" "type Three (int int int)
[* | s:str] -> [*]
word a drop end
[*] -> [*, any | t:Three]
word b 1 2 3 4 end
[* | t:Three] -> [* | n:Later]
word c drop drop end
type Later (int int int)
[* | t:Nope] -> [*]
word d drop end
word main 0 end
" "" build
    code 1 assert=
    err "'a' leaves 1 cell, [* | ptr], but its effect says 0, [*]" assert-contains
    err "'b'" assert-not-contains
    err "'c' leaves 1 cell, [* | int], but its effect says 3, [* | n:Later]" assert-contains
    err "'Nope' is no type" assert-contains
end

test "kinds of an imported file: as, only and private"
    "m.sl" "import stdlib.sl
type Fd int
type Span (ptr int)
struct Pt field x end
private
    type Loc (int int)
    [*] -> [* | l:Loc]
    word two 1 2 end
end
[*, s:Span | fd:Fd] -> [*]
word take as int puti puts end
[* | p:Pt] -> [*]
word pub two let p:Pt l:Loc in l as int puti as int puti p as int puti end end
" write-scratch 2drop
    "as" "import ./m.sl as M
type Loc int
word main 7 as Loc drop \"x\" as M.Span 5 as M.Fd M.take 6 as M.Pt M.pub cr 0 end
" "" "5x
216
" runs
    "only" "import ./m.sl only take Span Fd
word main \"x\" as Span 5 as Fd take 0 end
" "" "5x
" runs
end

test "a program's own words kind and as"
    "own" "word kind puti end
word as puti cr end
word twice let kind as in kind as + puti cr end end
word main 1 kind 2 as 3 4 twice 0 end
" "" "12
7
" runs
end

test "as and kinds in compile-time code and in the REPL"
    "ct" "type Fd int
word f \"literal\" 3 as Fd let s n:Fd in s n 1 + ct-op-emit end end
immediate compile-only
word main f puti cr 0 end
" "" "4
" runs
    scratch l2s-in "--repl" cmd_arg "type A int\n3 as A puti\ntype B A\n5 as B puti\n6 as C\n:quit\n" cmd_stdin run
    out "3" assert-contains out "5" assert-contains
    err "unknown type 'C'" assert-contains
end

test "enum.sl's types and compile-time code's kinds"
    "types" "import lang/enum.sl
import lang/ct_store.sl
enum Color red green end
bits Perm r w end
variant Shape case dot case line a:Color b:Shape end
word made
    \"Handle\" \"distinct\" list-new \"int\" list-append ct-kind-define
    \"Handle\" \"distinct\" list-new \"int\" list-append ct-kind-define
    \"Pair\" \"tuple\" list-new \"Color\" list-append \"Handle\" list-append ct-kind-define
end compile-only
compile-time made
word told
    \"Pair\" ct-kind-info let m in
        m \"form\" map-get drop \"tuple\" string-equal? static-assert
        m \"cells\" map-get drop 2 == static-assert
        m \"parts\" map-get drop 1 list-get \"Handle\" string-equal? static-assert
    end
    \"Nope\" ct-kind-info nil? static-assert
end compile-only
compile-time told
[*] -> [* | p:Pair]
word pair Color.green as Color 3 end
word main
    pair let p:Pair in p as int puti as int puti end
    Color.red Perm.w let c:Color p:Perm in c Color.name puts p Perm.name puts end
    Color.green 0 Shape.line let s:Shape in
        s match [Shape.dot] => 0 puti [Shape.line a b] => a as int puti b as int puti end cr
    end
    0
end
" "" "31red
w
10
" runs
    "types.sl" file-kinds "Color enum int 1 -
Perm bits int 1 -
Shape pointer ptr 1 -
Handle distinct int 1 -
Pair tuple Pair 2 Color,Handle
" assert-contains
    "type Color int\nimport lang/enum.sl\nenum Color a b end" "type 'Color' is already defined as int" fails
end

test "errors"
    "type" "error[parser-kind-invalid]: 'type' needs a name and a type: type NAME BASE or type NAME (T1 T2 ...)" fails
    "type X" "'type' needs a name and a type" fails
    err "bad.sl:2:1" assert-contains
    "type X ()" "'type' needs a name and a type" fails
    "type X (int" "'type' needs a name and a type" fails
    "type 9x int" "'type' needs a name and a type" fails
    "type X Fod" "error[parser-kind-invalid]: unknown type 'Fod'" fails
    err "bad.sl:2:8" assert-contains
    "type Food int\ntype X (int Fod)" "unknown type 'Fod'; did you mean 'Food'?" fails
    "type int ptr" "type 'int' is already defined as a built-in type" fails
    "type A int\ntype A ptr" "type 'A' is already defined as int" fails
    err "bad.sl:3:6" assert-contains
    "type A (int ptr)\ntype A (int int)" "type 'A' is already defined as (int ptr)" fails
    "struct P field x end\ntype P int" "type 'P' is already defined as a pointer type" fails
    "word m 3 as end" "error[parser-kind-invalid]: 'as' needs a type after it" fails
    "word m 3 as Itn end" "unknown type 'Itn'" fails
    "struct P field x end\nword m 0 as P let p:P|0 in p drop end end" "unknown type 'P|0': only an effect says `|0`, that there may be nothing; write `P`" fails
    "word m 0 as ptr let f:ptr(int -> int) in f drop end end" "unknown type 'ptr(int -> int)': code says what it takes and leaves in an effect and in a struct's field; write `ptr`" fails
    "struct P field next P|0 end" "invalid type 'P|0' of the field 'next' in struct 'P': only an effect says `|0`" fails
    "struct Point field x end\nword m let a:Piont in a end end" "unknown type 'Piont'; did you mean 'Point'?" fails
    err "bad.sl:3:14" assert-contains
    "type Two (int int)\nstruct S field a Two end" "the field 'a' of 'S' cannot be a 'Two': it takes 2 cells, and there are no words Two@ and Two!" fails
    "type Z (int int int)\nword m let q:Z in end end" "a local holds one or two cells; a Z takes 3" fails
end

# ---- The check ---------------------------------------------------------------

# Compiles a word w of that body, after words with kinds.
[*, body:ptr, body_len:int, args:ptr | args_len:int] -> [*]
word checker
    let b bn a an in
        "chk" "import float.sl
type Fd int
type Seq (ptr int)
struct Point field x field r f64 field b u8 field next ptr end
struct Other field o i64 end
[*, fd:Fd | s:str] -> [* | n:int]
word fd_w drop 2drop 1 end
[*] -> [* | p:Point]
word mk 0 as Point end
[* | p:Point] -> [*]
word point drop end
[* | o:Other] -> [*]
word other drop end
[* | n:int] -> [*]
word num drop end
[* | a:ptr] -> [*]
word addr drop end
[*, a | b] -> [*, b | a]
word same swap end
[* | q:Seq] -> [*]
word seq 2drop end
[* | any] -> [* | y:any]
word untold 1 + end
const Eleven 11
const Same_eleven Eleven
word main 0 end
word w " b bn str_cat "\nend\n" str_cat a an build
    end
end

test-each "what fits" ( "1 \"hi\" fd_w drop" ) ( "3 let n in n \"hi\" fd_w drop end" )
    ( "3 as Fd \"hi\" fd_w drop" ) ( "mk point 0 point mk addr" ) ( "mk Point.x@ point" )
    ( "mk 8 + point" ) ( "mk mk - num mk mk == num mk 0 == num" ) ( "mk same swap 2drop 5 num" )
    ( "mk if 1 drop end 3 as Fd if 1 drop end mk not num" ) ( "\"ab\" seq \"ab\" as Seq seq" )
    ( "\"ab\" let s:str in s as Seq seq s.ptr addr s.len num end" ) ( "0 mk Point.next@ point drop" )
    ( "0 let p in mk p! p point end" ) ( "0 let p in &p mk ! p point end" )
    ( "1 if mk else 0 end point" ) ( "1 2 < if 1 else mk end drop" )
    ( "0 let i in while i 9 < do i num 1 i+! end end" ) ( "mk 5 for dup point 8 + end addr" )
    ( "1.5 2.5 f+ 0.0 f< num" ) ( "mk Point.r@ let r in r r f* f>s 2drop end" ) ( "5 untold point" )
    ( "&main addr 'a' num" ) ( "1.5 2.5 * 0.5 < num" ) ( "\"abc\" for dup u8@ num 1 + end drop" )
    ( "mk 4 shr 7 % num mk 16 % num mk -16 band addr mk 15 band num 15 mk band num mk 1 bor addr" )
    ( "Same_eleven 1 + num Eleven num" )
    ( "3 as Fd dup 3 == swap dup == 2drop" ) ( "mk as int num mk as Other other" )
    ( "0 let p in 8 for p if p 8 + @ p! else mk p! end end end" )
    ( "mk let a in a a! 3 let a in a num end end" ) ( "0 0 let a b in &a mk ! &a b! b @ point end" )
    let b bn in
        b bn "-O0" checker
        err "" assert-str=
        code 0 assert=
    end
end

# How many lines of the last compile's stderr have the text.
[*, what:ptr | what_len:int] -> [* | n:int]
word told
    err lines
    let a n sl in
        0
        sl strlist_len for i in sl i strlist_get a n contains? if 1 + end end
    end
end

# The message is about what a word or a local with a type is given: an error. (Two
# values that do not go together are a warning.)
[* | m:str] -> [* | bool]
word wrong-call?
    # (a number's word given a text gets its length: it may be meant so)
    let m:str in m " takes " contains? m " stored in it" contains? or m "and this is a text" contains? not and end
end

# The findings about types there.
[*] -> [* | n:int]
word kinds-told "[warning-kinds]" told end

const CHILDREN "import stdlib.sl
type Fd int
type Socket Fd
type File Fd
type Tcp Socket
type Path str
type Dir Path
type Name str
struct Point field x end
type Corner Point
[* | f:Fd] -> [*]
word fd drop end
[* | s:Socket] -> [*]
word so drop end
[* | n:int] -> [*]
word num drop end
[* | p:Path] -> [*]
word path 2drop end
[* | d:Dir] -> [*]
word dir 2drop end
[* | p:Point] -> [*]
word point drop end
[* | c:Corner] -> [*]
word corner drop end
word main
    "

test-each "a kind fits where the one it is made over is asked, not the other way round"
    ( "3 as Socket fd" "" ) ( "3 as Tcp dup so fd" "" ) ( "3 as Tcp let f:Fd in f fd end" "" ) ( "3 so" "" )
    ( "1 2 < if 3 as Socket else 3 as File end fd" "" ) ( "3 as Socket 3 as Fd == drop" "" ) ( "3 as File as Socket so" "" )
    ( "\"a\" as Dir path \"a\" as Dir puts" "" ) ( "0 as Corner point" "" )
    ( "3 as Fd so" "'so' takes s:Socket, but gets a Fd" ) ( "3 as Fd let t:Tcp in t so end" "'t' is a Tcp; a Fd is stored in it" )
    ( "3 as File so" "'so' takes s:Socket, but gets a File" ) ( "3 as Socket 3 as File == drop" "'==' has a Socket and a File" )
    ( "1 2 < if 3 as Socket else 3 as File end so" "'so' takes s:Socket, but gets a Fd" )
    ( "\"a\" as Path dir" "'dir' takes d:Dir (ptr int), but gets a Path" )
    ( "\"a\" as Name path" "'path' takes p:Path (ptr int), but gets a Name" )
    ( "0 as Point corner" "'corner' takes c:Corner, but gets a Point" ) ( "3 as Socket num" "'num' takes n:int, but gets a Socket" )
    let b bn m mn in
        "children" CHILDREN b bn str_cat "\n    0\nend\n" str_cat "-O0" build
        m mn "" streq if err "" assert-str= else err m mn assert-contains end
        code m mn wrong-call? assert=
    end
end

test "a word without an effect is told of what a call leaves in the place of its input"
    "kept" "[* | n:int] -> [* | p:ptr]
word mk 8 * as ptr end
[* | n:int] -> [* | r:int]
word num end
word t mk num end
word main 0 t drop 0 end
" "-O0" build
    err "'num' takes n:int, but gets a ptr" assert-contains
    code 1 assert=
end

test-each "an address tested against 0 is none in one branch" ( "dup 0 == if ret end drop 1" "" ) ( "dup 0 < if ret end drop 1" "" )
    ( "dup if drop 1 else ret end" "" ) ( "dup not if ret end drop 2" "" ) ( "dup 0 != if drop 3 end" "" )
    ( "dup 0 >= if drop 1 end" "" ) ( "dup 0 == if drop 5 end drop 1" "" )
    ( "dup 0 == if drop 1 ret end" "'t' leaves a ptr for its output r:int" )
    ( "dup if ret end drop 1" "'t' leaves a ptr for its output r:int" )
    ( "dup 8 == if ret end drop 1" "'t' leaves a ptr for its output r:int" )
    let b bn m mn in
        "null" "[* | p:ptr] -> [* | r:int]
word t " b bn str_cat "\nend\nword main 0 end\n" str_cat "-O0" build
        m mn "" streq if err "" assert-str= else err m mn assert-contains end
        code mn if 1 else 0 end assert=
    end
end

test-each "a descriptor below 0 is an errno in one branch, a local too"
    ( "dup 0 < if ret end drop 1" "" ) ( "dup 0 >= if drop 1 end" "" ) ( "0 over 0 < if drop ret end 2drop 1" "" )
    ( "let f in f 0 < if f ret end 1 end" "" ) ( "let f in f 0 >= if 1 else f end end" "" )
    ( "let f:Fd in f 0 < if f ret end 1 end" "" ) ( "let f in f 0 < if f ret end 1 end" "" )
    ( "&main let f p in p 0 == if p ret end 1 end" "" )
    ( "dup 0 == if ret end drop 1" "'t' leaves a Fd for its output r:int" )
    ( "let f in f 0 < if 1 else f end end" "'t' leaves a Fd for its output r:int" )
    ( "let f in f 0 < if 1 ret end f end" "'t' leaves a Fd for its output r:int" )
    ( "let f in f 0 < if 3 as Fd f! f ret end 1 end" "'t' leaves a Fd for its output r:int" )
    let b bn m mn in
        "below" "type Fd int
word main 0 end
[* | f:Fd] -> [* | r:int]
word t " b bn str_cat "\nend\n" str_cat "-O0" build
        m mn "" streq if err "" assert-str= else err m mn assert-contains end
        code mn if 1 else 0 end assert=
    end
end

test-each "a C function's integer parameter takes a kind over int, an L2 word's int does not"
    ( "3 as Fd labs drop 3 as Sock labs drop" "" ) ( "3 as Fd wctob drop" "" ) ( "3 as Fd 1 calloc drop" "" )
    ( "3 labs num" "" )
    ( "3 as Fd num" "'num' takes n:int, but gets a Fd" ) ( "0 as Addr labs drop" "'labs' takes long x, but gets an Addr" )
    ( "1.5 as Angle labs drop" "'labs' takes long x, but gets an Angle" ) ( "3 as Fd fabs drop" "'fabs' takes double x, but gets a Fd" )
    ( "3 as Fd atoi drop" "'atoi' takes const char *s, but gets a Fd" ) ( "&main labs drop" "'labs' takes long x, but gets a ptr" )
    let b bn m mn in
        "cint" "type Fd int
type Sock Fd
type Addr ptr
type Angle float
extern long labs(long x)
extern int wctob(unsigned int c)
extern void *calloc(size_t n, size_t size)
extern int atoi(const char *s)
extern double fabs(double x)
[* | n:int] -> [*]
word num drop end
word main " b bn str_cat " 0 end\n" str_cat "-O0" build
        m mn "" streq if err "" assert-str= else err m mn assert-contains end
        code m mn wrong-call? assert=
    end
end

test-each "a function pointer's word: the parameters, the result and the address"
    ( "7 1.5 fp mix 2.0 f+ drop" "" ) ( "7 as Fd 1.5 0 mix drop" "" ) ( "\"a\" drop fp name-of 1 + drop" "" )
    ( "\"%d\" drop 7 fp 1 pf drop" "" ) ( "fp bare" "" )
    ( "1.5 7 fp mix drop" "'mix' takes int n, but gets a float" ) ( "7 8 fp mix drop" "'mix' takes double x, but gets an int" )
    ( "7 1.5 2.5 mix drop" "'mix' takes ptr, but gets a float" ) ( "7 1.5 fp mix 1 + drop" "'+' has a float and an int" )
    ( "3 fp name-of drop" "'name-of' takes const char *s, but gets an int" )
    let b bn m mn in
        "cptr" "import float.sl
type Fd int
extern double (*mix)(int n, double x)
extern double ( * unused ) (double x)
extern char *(*name-of)(const char *s)
extern int (*pf)(const char *f, ...)
extern void (*bare)(void)
[*] -> [* | p:ptr]
word fp &main end
word main " b bn str_cat " 0 end\n" str_cat "-O0 --no-artifact" build
        m mn "" streq if err "" assert-str= else err m mn assert-contains end
        code m mn wrong-call? assert=
    end
end

test-each "a C function's integer result fits a kind over int, and is an int elsewhere"
    ( "3 labs fdin 3 labs sockin 3 labs num" "" ) ( "3 labs let f in f fdin f num end" "" )
    ( "3 labs let f in f fdin end" "" ) ( "3 labs let f:Fd in f fdin end" "" ) ( "0 let f:Fd in 3 labs f! end" "" )
    ( "0 let f in 3 labs f! f fdin end" "" ) ( "1 2 < if 3 labs else -1 end fdin" "" )
    ( "1 2 < if 3 labs else 3 as Fd end fdin" "" ) ( "3 labs 3 as Fd == drop 3 as Fd 3 labs != drop" "" )
    ( "3 labs dup 0 < if drop ret end fdin" "" ) ( "\"%d\" drop 1 printf fdin" "" )
    ( "2 for 3 labs fdin end" "" ) ( "0 as Paint paint_next paintin" "" )
    ( "3 labs addrin" "'addrin' takes a:Addr, but gets an int" ) ( "3 labs ptrin" "'ptrin' takes p:ptr, but gets an int" )
    ( "3 labs angin" "'angin' takes a:Angle, but gets an int" ) ( "3 labs floatin" "'floatin' takes float, but gets an int" )
    ( "3 labs as int fdin" "'fdin' takes f:Fd, but gets an int; write `as Fd` if it is one" )
    ( "3 labs same fdin" "'fdin' takes f:Fd, but gets an int; write `as Fd` if it is one" )
    ( "3 labs 1 + fdin" "'fdin' takes f:Fd, but gets an int; write `as Fd` if it is one" )
    ( "1 2 < if 3 labs else 2 same end fdin" "'fdin' takes f:Fd, but gets an int; write `as Fd` if it is one" )
    ( "1 let n in 3 labs n! 1 n+! n fdin end" "'fdin' takes f:Fd, but gets an int; write `as Fd` if it is one" )
    ( "3 labs let n:int in n fdin end" "'fdin' takes f:Fd, but gets an int; write `as Fd` if it is one" )
    ( "0 as Paint paint_next fdin" "'fdin' takes f:Fd, but gets a Paint" )
    ( "\"1\" drop strdup fdin" "'fdin' takes f:Fd, but gets a ptr" )
    let b bn m mn in
        "cres" "import lang/enum.sl
type Fd int
type Sock Fd
type Addr ptr
type Angle float
enum Paint red green end
extern long labs(long x)
extern char *strdup(const char *name)
extern int printf(const char *f, ...)
extern Paint paint_next(Paint p)
[* | n:int] -> [*]
word num drop end
[* | f:Fd] -> [*]
word fdin drop end
[* | s:Sock] -> [*]
word sockin drop end
[* | a:Addr] -> [*]
word addrin drop end
[* | p:ptr] -> [*]
word ptrin drop end
[* | a:Angle] -> [*]
word angin drop end
[* | float] -> [*]
word floatin drop end
[* | p:Paint] -> [*]
word paintin drop end
[* | n:int] -> [* | n:int]
word same end
word go " b bn str_cat "\nend\nword main 0 end\n" str_cat "-O0 --no-artifact" build
        m mn "" streq if err "" assert-str= else err m mn assert-contains end
        code m mn wrong-call? assert=
    end
end

test-each "what does not fit"
    ( "3 let n:int in n \"hi\" fd_w drop end" "'fd_w' takes fd:Fd, but gets an int; write `as Fd` if it is one" )
    ( "\"hi\" drop \"hi\" fd_w drop" "'fd_w' takes fd:Fd, but gets a ptr" )
    ( "3 \"hi\" swap fd_w drop" "'fd_w' takes s:str (ptr int), but gets (int ptr)" )
    ( "mk other" "'other' takes o:Other, but gets a Point" )
    ( "mk num" "'num' takes n:int, but gets a Point" )
    ( "5 addr" "'addr' takes a:ptr, but gets an int" )
    ( "5 as any addr 5 1 + as any let p:any in p addr 7 p! p addr end" "" )
    ( "mk 1 same num drop" "'num' takes n:int, but gets a Point" )
    ( "mk 0 pick 2drop mk dup point num" "'num' takes n:int, but gets a Point" )
    ( "\"ab\" as Seq let q:Seq in 1 q fd_w drop end" "'fd_w' takes s:str (ptr int), but gets a Seq" )
    ( "0 let p in mk p! p num end" "'num' takes n:int, but gets a Point" )
    ( "0 let p in &p mk ! p num end" "'num' takes n:int, but gets a Point" )
    ( "5 let p:Point in p drop end" "'p' is a Point; an int is stored in it" )
    ( "0 let p:Point in 7 p! end" "'p' is a Point; an int is stored in it" )
    ( "\"ab\" let s:str in 5 6 s! end" "'s' is a str; an int is stored in it" )
    ( "1 2 < if mk else mk 8 + end num" "'num' takes n:int, but gets a ptr" )
    ( "1 2 < if 3 as Fd else 4 end addr" "'addr' takes a:ptr, but gets a Fd" )
    ( "mk 5 for dup num end drop" "'num' takes n:int, but gets a Point" )
    ( "0 let p in 5 for p num mk p! end end" "'num' takes n:int, but gets a Point" )
    ( "mk mk +" "'+' has two addresses" ) ( "mk 2 *" "'*' has a Point and an int" )
    ( "1.5 2 +" "'+' has a float and an int: convert the int with int>float" )
    ( "1.5 5 untold +" "'+' works on integers, and one side is a float" )
    ( "1.5 if 1 drop end" "a float is tested" ) ( "1.5 for end" "a float is tested" )
    ( "1.5 1 and" "a float is tested" ) ( "mk 5 ==" "" ) ( "mk \"ab\" nip ==" "'==' has a Point and an int" )
    ( "3 as Fd \"ab\" nip +" "'+' has a Fd and an int" ) ( "\"ab\" nip @" "'@' takes an address, but gets an int (`as ptr` when it is one)" )
    ( "5 6 !" "'!' takes an address, but gets an int" ) ( "mk neg" "'neg' takes a number, but gets a Point" )
    ( "mk Point.b@ @" "'@' takes an address, but gets an int" )
    ( "mk let p:Point in &p Point.b@ drop end" "'Point.b@' takes p:Point, but gets the address of a local that holds one (write its name without the '&')" )
    ( "mk let p in &p @ num end" "'num' takes n:int, but gets a Point" ) ( "mk let p:Point in &p @ point &p addr end" "" )
    ( "5 let n in &n num end" "'num' takes n:int, but gets a ptr" ) ( "5 let n in &n addr &n @ num end" "" )
    ( "mk Other.o@ drop" "'Other.o@' takes p:Other, but gets a Point" )
    ( "mk \"x\" drop Point.x! mk 5.0 Point.x!" "" ) ( "mk 5 Point.r!" "'Point.r!' takes r:float, but gets an int" )
    let b bn m mn in
        b bn "-O0" checker
        code m mn wrong-call? assert=
        mn if
            err m mn assert-contains
            kinds-told 1 assert=
        else err "" assert-str= end
    end
end

test-each "the address of a local left behind"
    ( "5 let n in &n end addr" 1 ) ( "5 let n in &n end drop" 1 ) ( "5 let n in &n end addr" 1 )
    ( "5 let n in &n let p in p end end addr" 1 ) ( "5 let n in &n ret end 0" 1 )
    ( "5 let n in &n &n end 2drop" 2 ) ( "5 let n in 1 2 < if &n else 0 end end drop" 0 )
    ( "0 let q in 5 let n in &n q! end q addr end" 0 ) ( "3 for i in i let n in &n end drop end" 1 )
    ( "begin 5 let n in &n break end again drop" 1 )
    # (used in the block, or only its value is left)
    ( "5 let n in &n addr &n @ end num" 0 ) ( "5 let n in 6 let m in &n end addr end" 0 )
    ( "5 let n in &n 0 != end drop" 0 ) ( "5 6 let a b in &a &b - end drop" 0 )
    let b bn times in
        b bn "-O0" checker
        code 0 assert=
        err "warning[warning-local-address]: the address of a local is left on the stack where its block ends" times
        if assert-contains else assert-not-contains end
        "warning[warning-local-address]" told times assert=
        b bn "-O0 -W no-kinds" checker
        err "" assert-str=
    end
end

test-each "the vectors of simd.sl do not mix"
    ( "v4i_zero v4f_zero v4f+ drop drop" "'v4f+' takes v4f (_v4f _v4f), but gets a v4i" )
    ( "1 argc over + v2f_zero v2f+ drop drop" "'v2f+' takes v2f (_v2f _v2f), but gets (int int)" )
    ( "v2f_zero argc v2f+ drop drop drop" "'v2f+' takes y:v2f (_v2f _v2f), but gets (_v2f int)" )
    ( "v4i_zero as v4f v4f_zero v4f+ drop drop" "" )
    ( "v4f_zero v4f_zero v4f< v4f_mask drop" "" )
    ( "v4f_zero let v:v4f in v2f_zero v! end" "'v' is a v4f; a _v2f is stored in it" )
    ( "0 as Ball v2f_zero Ball.at!" "'Ball.at!' takes at:v4f (_v4f _v4f), but gets a v2f" )
    ( "0 as Ball let b:Ball in b.at@ b.at! 1 b.all@[] v4i_neg 0 let v:v4i i in b i v Ball.all![] end end" "" )
    let b bn m mn in
        "simd" "import simd.sl
struct Ball field at v4f field all v4i 3 end
word go " b bn str_cat "\nend\nword main 0 end\n" str_cat "-O0 --no-artifact" build
        code m mn wrong-call? assert=
        mn if err m mn assert-contains else err "" assert-str= end
    end
end

# A compile, with those arguments, of a word that has one misfit.
[*, args:ptr | args_len:int] -> [*]
word told-by let a an in "mk num" a an checker end end

test "the kind warnings' options"
    "-O0 -W no-kinds" told-by
    err "" assert-str=
    "-O0 -W no-typed-effects" told-by
    err "" assert-str=
    "-O0 -W no-kinds -W typed-effects" told-by
    kinds-told 1 assert=
    "-O0 --no-stack-check" told-by
    kinds-told 0 assert=
    "-O0 --Werror" told-by
    code 1 assert=
    err "error[warning-kinds]: 'num' takes n:int, but gets a Point" assert-contains
    scratch l2s-in "chk.sl --check" args run
    code 1 assert=
    err "error[warning-kinds]: 'num' takes n:int, but gets a Point" assert-contains
    "-O0 --diagnostics-format json" told-by
    err "\"code\":\"warning-kinds\"" assert-contains
end

test "a kind's name after a or an"
    "an" "type User int
type Upper int
type Item int
[* | n:int] -> [*]
word num drop end
word main 1 as User num 1 as Upper num 1 as Item num 0 end
" "" build
    err "gets a User" assert-contains
    err "gets an Upper" assert-contains
    err "gets an Item" assert-contains
end

test "outputs, quotations and unknown kinds"
    "chk" "import lang/quot.sl
type Fd int
[* | n:int] -> [* | fd:Fd]
word good as Fd end
[* | n:int] -> [* | p:ptr]
word bad 1 + end
[* | n:int] -> [* | p:ptr]
word early if 5 ret end 0 end
[* | n:int] -> [* | m:any]
word run &good quot qcall end
[* | n:Fdd] -> [*]
word lost drop end
[*] -> [* | fd:Fd]
word nul 0 as Fd end
[* | fd:Fd] -> [* | n:int]
word same as int end
[*] -> [* | p:ptr]
word pair 0 end
word main nul same drop pair drop 1 good drop 1 bad drop 1 early drop 1 run drop 1 lost 0 end
" "-O0" build
    code 1 assert=
    err "'bad' leaves an int for its output p:ptr" assert-contains
    err "'early' leaves an int for its output p:ptr" assert-contains
    err "'Fdd' is no type; did you mean 'Fd'?" assert-contains
    err "error[effect-wrong]" count_of 3 assert=
end

# ---- Checkpoints -------------------------------------------------------------

# Compiles a word w [*, a:any | n:int] -> [* | r:any] of that body, its checkpoints
# after `@:` for `#:`.
[*, body:ptr, body_len:int, args:ptr | args_len:int] -> [*]
word stack-at
    let b bn a an in
        "cp" "type Fd int
struct Point field x end
[*, a:any | n:int] -> [* | r:any]
word w " b bn "@:" "#:" replace str_cat "\nend\nword main 1 2 w drop 0 end\n" str_cat a an build
        code 0 assert=
    end
end

test-each "checkpoints that hold"
    ( "@: [*, any | n:int]\n over @: [*, ptr:ptr, any | any]\n 2drop" ) ( "\"abc\" @: [*, any, any | s:str]\n 2drop drop" )
    ( "nip match [1] => 2 @: [* | any]\n [_] => 4 end" ) ( "@: just words\n drop" ) ( "\"x\" @: [*, ... | l:int]\n 2drop nip" ) ( "nip @: [* | any]" )
    ( "dup if 1 + @: [*, any | n:int]\n else 2 + end nip" ) ( "while dup 10 < do 1 + @: [*, any | any]\n end nip" )
    ( "1 2 + @: [*, any, any | c:Fd]\n 2drop" ) ( "drop drop 1 ret @: [*, any, any, any | any]\n" )
    ( "drop drop 0 as Point @: [* | p:Point]\n @: [* | p:ptr]\n" ) ( "2drop \"@: [* | any]\" nip" )
    ( "let a b in @: [*]\n a b + @: [* | any]\n end" )
    ( "nip as Fd @: [* | f:Fd]\n as int @: [* | n:int]\n as Fd as int @: [* | n:int]\n" )
    let b bn in b bn "-O0" stack-at err "" assert-str= end
end

test-each "checkpoints that do not"
    ( "dup @: [*, any | any]\n 2drop" "the stack has 3 cells here, not 2: [*, ?, int | int]" "cp.sl:5:12" )
    ( "nip @: [*, any | any]\n" "the stack has 1 cell here, not 2: [* | int]" "cp.sl:5:12" )
    ( "nip @: [* | p:ptr]\n" "'p' is an int here, not a ptr" "cp.sl:5:20" )
    ( "nip dup if 5 @: [* | any]\n drop end" "the stack has 2 cells here, not 1" "" )
    ( "nip 3 for 1 @: [* | any]\n drop end" "the stack has 2 cells here, not 1" "" )
    ( "@: [*, a:Fd | any]\n nip @: [* | n:float]\n" "'n' is an int here, not a float" "cp.sl:6" )
    ( "nip 1 2 3 @: [*, ... | s:str]\n 2drop drop" "'s' is an int here, not a ptr" "" )
    ( "nip @: [* | ptr]\n" "the top cell is an int here, not a ptr" "cp.sl:5" )
    ( "0 @: [*, any, ptr | int]\n drop nip" "cell 2 from the top is an int here, not a ptr" "cp.sl:5:22" )
    ( "nip @: [* | count]\n" "the checkpoint names the type 'count', which is not defined" "cp.sl:5:12" )
    ( "nip @: [* | n:]\n" "a checkpoint has types: `#: [*, int | name:ptr]`" "cp.sl:5:12" )
    ( "nip as Fd as int @: [* | n:Fd]\n as Fd" "'n' is an int here, not a Fd" "cp.sl:5" )
    ( "nip @: [* | any\n" "the checkpoint has no closing ']' on its line" "" )
    ( "nip as ptr dup @ call @: [* | any]\n" "the checkpoint cannot be checked: the stack's depth is not known here" "" )
    let b bn m mn p pn in
        b bn "-O0" stack-at
        err "warning[warning-stack-checkpoint]: " assert-contains
        err m mn assert-contains
        err p pn assert-contains
        err lines strlist_len 7 <= assert-true
        b bn "-O0 -W no-kinds" stack-at
        err m mn assert-contains
        b bn "-O0 --no-stack-check" stack-at
        err "" assert-str=
    end
end

# ---- Floats ------------------------------------------------------------------

# Words with operators on floats; `+.` and the like are the float words
# when written out.
[*] -> [*, addr:ptr | len:int]
word floats
    "import float.sl
type Meters float
struct P field x field r f64 end
[*, float | y:float] -> [* | r:float]
word norm let x y in x x *. y y *. +. fsqrt end end
[* | float] -> [* | r:float]
inline word half 0.5 *. end
macro sq (x) `$x $x *.` emit ;
[*, a:Meters | b:Meters] -> [* | m:Meters]
word far +. end
[*, a:float | b:float] -> [* | n:int]
word cmp let a b in a b <. a b ==. or a b !=. and a b >. a b <=. or and a b >=. or end end
[* | n:int] -> [* | r:float]
word acc 0.0 let n s in n for &s s 1.5 +. ! end s 2.0 /. end end
word clause match [1] => 1.5 [2] => 2.5 [_] => 3.5 end 1.0 +. end
word under 1.5 swap match [1] => 2.0 +. [2] => 3.0 *. end 1.0 +. end
word either if 1.5 else 2.5 end 0.5 -. end
word chain 1.5 over 1 == if 2.0 +. elif over 2 == if 3.0 *. end nip 1.0 -. end
word turns 1.0 swap while dup 0 > do 1 - swap 2.0 *. swap end drop 1.0 +. end
word items [ 1.5 2.5 +. 1 ] drop 1.5 2.0 +. end
word late defer 1.0 2.0 +. fputln end 5.0 fputln end
const PI 3.25
word field 16 alloc as P let p in p 1.25 P.r! p P.r@ p P.r@ +. p 16 free end end
word given 1 shl 1 shr as float 1.0 +. end
word main
    3.0 4.0 norm fputln 3.0 half fputln sq 1.5 fputln
    1.5 as Meters 2.5 as Meters far as float fputln
    1.0 2.0 cmp puti cr 4 acc fputln
    1 clause fputln 3 clause fputln 2 under fputln 7 under fputln
    1 either fputln 0 either fputln 1 chain fputln 2 chain fputln 5 turns fputln
    items fputln late PI 2.0 *. fputln field fputln 1.5 given fputln
    1 2 + 3 * puti cr
    0
end
"
end

# The program with `+` for `+.`, or with `f+`.
[*, addr:ptr, len:int | dotted:int] -> [*, addr:ptr | len:int]
word spelled
    let s sn dotted in
        s sn
        "+-*/<>" let ops n in
            n for i in
                ops i + 1 let o on in
                    o on "." str_cat dotted if "f" o on str_cat else o on end replace
                end
            end
        end
        "==." dotted if "f==" else "==" end replace
        "!=." dotted if "f!=" else "!=" end replace
        "<=." dotted if "f<=" else "<=" end replace
        ">=." dotted if "f>=" else ">=" end replace
    end
end

[*] -> [*, ptr | int]
word floats-out
    "5.000000\n1.500000\n2.250000\n4.000000\n1\n3.000000\n2.500000\n4.500000\n5.500000\n2.500000\n1.000000\n2.000000\n2.500000\n3.500000\n33.000000\n3.500000\n5.000000\n3.000000\n6.500000\n2.500000\n2.500000\n9\n"
end

test-each "operators on floats are the float words" ( "-O0" ) ( "-O2" ) ( "-O3" ) ( "--debug" ) ( "-O2 --no-stack-check" )
    let a an in
        "f" floats 0 spelled a an floats-out runs
        scratch l2s-in "f.sl --emit-asm -o a.asm" args a an args run
        "f" floats 1 spelled a an floats-out runs
        scratch l2s-in "f.sl --emit-asm -o b.asm" args a an args run
        "a.asm" scratch-path file_read ignore "b.asm" scratch-path file_read ignore assert-str=
    end
end

test "operators on floats in compile-time code"
    "f.sl" "import stdlib.sl\n" floats 0 spelled str_cat write-scratch 2drop
    scratch l2s-in "f.sl --script" args run
    out floats-out assert-contains
    "ct" "import float.sl
[*, float | y:float] -> [* | r:float]
word hyp let x y in x x * y y * + end end
word told 3.0 4.0 hyp f>str puts 1.5 2.0 * f>str puts
    0x3ff8000000000000 0x4000000000000000 let a:float b:float in a b + f>str puts end
    1.5 1 shl 1 shr as float 0.5 - f>str puts end immediate compile-only
word main told 0 end
" "-O0" build
    err "" assert-str=
    out "25.000000\n3.000000\n3.500000\n1.000000\n" assert-contains
end

# ---- C declarations ----------------------------------------------------------

[*] -> [*]
word c-header
    "h.h" "typedef double real;
typedef enum color { RED, GREEN = 5, BLUE } Color;
enum shape { SQUARE = 3, ROUND };
struct Point { int x; int y; };
typedef struct Point Point;
typedef struct Point Pt;
typedef struct size_tag { int w; } Size;
int area(const struct size_tag *s, Pt *p);
Size *size_of(Pt *p);
real twice(real x);
Color next_color(Color c);
enum shape next_shape(enum shape);
int px(const struct Point *p);
int py(Point *p);
_Bool is_red(Color c);
char *name_of(Color c);
double sum(int n, ...);
int log_to(const char *f, ...);
unsigned long len(const char *s);
" write-scratch 2drop
end

# The body in a word of a program that reads the header.
[*, body:ptr | body_len:int] -> [*]
word c-body
    let b bn in
        c-header
        "chk" "import float.sl
cimport \"h.h\"
struct Other field a i32 end
[*] -> [* | p:Point]
word mk 8 alloc as Point end
[* | c:Color] -> [* | n:int]
word hue as int end
word w " b bn str_cat "\nend\nword main 0 end\n" str_cat "-O0 --no-artifact" build
    end
end

test-each "what fits a C function"
    ( "1.5 twice 2.0 * fputln" ) ( "RED next_color hue drop" ) ( "7 next_color GREEN == drop" )
    ( "5 1 + next_color 3 + drop" ) ( "SQUARE next_shape ROUND == drop" ) ( "RED GREEN bor next_color drop" )
    ( "RED SQUARE == drop" ) ( "mk px mk py + drop" ) ( "mk 8 + px drop" ) ( "0 px drop" ) ( "\"abc\" drop len 1 - drop" )
    ( "RED is_red if RED name_of u8@ drop end" ) ( "8 alloc as Size mk area drop" ) ( "mk size_of mk area drop" ) ( "1 1.5 1 sum 1.0 + fputln" ) ( "\"a\" drop 1 2 2 log_to 1 + drop" ) ( "1 2 1.5 \"a\" 4 sum fputln drop" )
    let b bn in
        b bn c-body
        err "" assert-str=
        code 0 assert=
    end
end

test-each "what does not fit a C function"
    ( "3 let n:int in n twice drop end" "'twice' takes double x, but gets an int" )
    ( "1.5 next_color drop" "'next_color' takes enum Color c, but gets a float" )
    ( "SQUARE next_color drop" "'next_color' takes enum Color c, but gets a shape" )
    ( "8 alloc as Other px drop" "'px' takes const struct Point *p, but gets an Other" )
    ( "5 py drop" "'py' takes Point *p, but gets an int" ) ( "\"abc\" len 2drop" "'len' takes const char *s, but gets an int" )
    ( "1.5 1.5 1 sum drop" "'sum' takes int n, but gets a float" ) ( "mk mk area drop" "'area' takes const struct size_tag *s, but gets a Point" )
    ( "8 alloc as Size dup area drop" "'area' takes Pt *p, but gets a Size" )
    ( "ROUND hue drop" "'hue' takes c:Color, but gets a shape" )
    ( "3 name_of hue drop" "'hue' takes c:Color, but gets a ptr" ) ( "1.5 twice hue drop" "'hue' takes c:Color, but gets a float" )
    ( "1 mk py +  1.5 swap drop hue drop" "'hue' takes c:Color, but gets a float" )
    let b bn m mn in
        b bn c-body
        err m mn assert-contains
        kinds-told 1 assert=
        code 1 assert=
    end
end

test "a cimport's kinds under a name"
    c-header
    "chk" "import float.sl
cimport \"h.h\" as H
[* | c:H.Color] -> [* | n:int]
word hue drop 1 end
word w H.RED hue drop H.SQUARE hue drop 1.5 H.twice 2.0 * fputln 5 H.px drop end
word main 0 end
" "-O0 --no-artifact" build
    err "'hue' takes c:H.Color, but gets a shape" assert-contains
    err "'H.px' takes const struct H.Point *p, but gets an int" assert-contains
    kinds-told 2 assert=
end

test "a const or struct parameter of an extern of an aliased module"
    "m.sl" "extern double floor(const double x)\nextern long labs(const long x)\nword both 2 * end\n" write-scratch 2drop
    "al" "import float.sl\nimport m.sl as M\nword main 1.0 drop 2.5 M.floor 0.5 + fputln -3 M.labs M.both puti cr 0 end\n" "-O2" "2.500000\n6\n" runs
end

# ---- Kinds given by compile-time code ----------------------------------------

test-each "the words of enum.sl's types have kinds"
    ( "Color.red Color.name 2drop" "" ) ( "Perm.r Perm.w bor Perm.name 2drop" "" ) ( "Perm.all Perm.r band Perm.name 2drop" "" )
    ( "1 Perm.bit 2drop Perm.w == drop" "" ) ( "Shape.dot Shape.tag drop" "" ) ( "1 Color.red Shape.line dup Shape.line.b@ Color.name 2drop Shape.free" "" )
    ( "2.5 Shape.pin 3.5 Shape.pin.f!" "" )
    ( "1 2 + Color.name 2drop" "'Color.name' takes v:Color, but gets an int" )
    ( "Perm.r Color.name 2drop" "'Color.name' takes v:Color, but gets a Perm" )
    ( "Color.red Perm.name 2drop" "'Perm.name' takes v:Perm, but gets a Color" )
    ( "1 Perm.r Shape.line drop" "'Shape.line' takes b:Color, but gets a Perm" )
    ( "8 Shape.tag drop" "'Shape.tag' takes s:Shape, but gets an int" )
    ( "2.5 Shape.pin 2 Shape.pin.f!" "'Shape.pin.f!' takes x:float, but gets an int" )
    let b bn m mn in
        "en" "import lang/enum.sl
enum Color red green end
bits Perm r w end
variant Shape case dot case line a:int b:Color case pin f:float end
word w " b bn str_cat "\nend\nword main 0 end\n" str_cat "-O0" build
        code m mn wrong-call? assert=
        mn if err m mn assert-contains kinds-told 1 assert= else err "" assert-str= end
    end
end

test-each "a const without a kind stays a literal, also beside an enum's" ( "" ) ( "enum Color red green end\n" )
    let decl:str in
        "enc" "import lang/enum.sl\nconst BITS 0x7ff0000000000000\n" decl str_cat
        "[* | float] -> [* | yes:bool]\nword top? BITS == end\nword main 1.0 top? puti cr 0 end\n" str_cat "-O0" build
        code 0 assert= err "" assert-str=
    end
end

test "effects given by compile-time code"
    "sets" "import float.sl
type Fd int
word set
    \"three\" \"[*] -> [* | fd:Fd]\" ct-def-set-kinds puti cr
    \"LIMIT\" \"[*] -> [* | n:Fd]\" ct-def-set-kinds puti cr
    \"half\" \"[* | float] -> [* | r:float]\" ct-def-set-kinds puti cr
    \"half\" \"no effect\" ct-def-set-kinds puti cr
end immediate compile-only
set
word three 3 end
const LIMIT 9
word half 0.5 * end
[* | n:int] -> [*]
word num drop end
[*, path:str, n:int | fd:Fd] -> [* | n:int]
word open 2drop 2drop 1 end
extern int area(struct Point *p, double scale)
word told
    \"open\" ct-def-kinds puts \"area\" ct-def-kinds puts
    \"three\" ct-def-kinds puts \"LIMIT\" ct-def-kinds puts
    \"none\" ct-def-kinds nil? puti cr
end immediate compile-only
told
word main three num LIMIT num 3.0 half fputln 0 end
" "-O0" build
    err "'num' takes n:int, but gets a Fd" assert-contains
    kinds-told 2 assert=
    out "1\n1\n1\n0\n[*, path:str, n:int | fd:Fd] -> [* | n:int]\n[*, p:ptr | scale:float] -> [* | x:int]\n[*] -> [* | fd:Fd]\n[*] -> [* | x:Fd]\n1\n" assert-contains
end

# The body in a word of a program with quotations.
[*, body:ptr | body_len:int] -> [*]
word quot-body
    let b bn in
        "qk" "import lang/quot.sl
import taskgroup.sl
import threads.sl
struct Opts
    field cb ptr
    field own Quot*
end
word w 1 puti end
[* | f:Quot] -> [*]
word apply drop end
[*, any | f:Quot] -> [*]
word store 2drop end
[* | any] -> [*]
word raw drop end
[*] -> [* | q:any]
word made q( w ) end
word t " b bn str_cat "\nend\nword main 0 end\n" str_cat "-O0" build
    end
end

test-each "what fits where a quotation or a word's address is asked"
    ( "q( w ) apply" ) ( "&w quot apply" ) ( "1 q( drop w ) curry apply" ) ( "q( w ) q( w ) compose dup apply qfree" )
    ( "&w quot dup qcall qfree" ) ( "1 q( drop w ) curry qcall" ) ( "q( w ) task_start" ) ( "3 q( w ) store" )
    ( "0 apply" ) ( "made apply" ) ( "made qcall" ) ( "&w raw" ) ( "5 raw" ) ( "&w call" ) ( "0 dup if qcall else drop end" )
    ( "&w 0 thread_spawn ignore drop" ) ( "Opts.size alloc let o:Opts in &w o.cb! o.cb@ call q( w ) o.cb! o.cb@ qcall q( w ) o.own! o.own@ apply end" )
    ( "1 if &w quot else q( w ) end apply" ) ( "\"w\" word_addr dup 0 != if call else drop end" )
    let b bn in
        b bn quot-body
        code 0 assert=
        err "" assert-str=
    end
end

test-each "a word's address or a number is no quotation, nor the other way round"
    ( "&w task_start" "'task_start' takes q:Quot, but gets the address of the word 'w'; write `q( w )` or `&w quot`" )
    ( "&w task_call drop" "'task_call' takes q:Quot, but gets the address of the word 'w'" )
    ( "5 task_start" "'task_start' takes q:Quot, but gets an int; a quotation is `q( CODE )` or `&WORD quot`" )
    ( "3 &w store" "'store' takes f:Quot, but gets the address of the word 'w'" )
    ( "&w dup drop apply" "'apply' takes f:Quot, but gets the address of the word 'w'" )
    ( "&w qcall" "'qcall' takes q:Quot, but gets the address of the word 'w'; write `q( w )` or `&w quot`" )
    ( "7 qcall" "'qcall' takes q:Quot, but gets an int" ) ( "&w qfree" "'qfree' takes q:Quot, but gets the address" )
    ( "1 &w curry drop" "'curry' takes q:Quot, but gets the address" ) ( "q( w ) quot drop" "'quot' takes word_ptr:ptr, but gets a Quot" )
    ( "&w let f:Quot in f apply end" "'f' is a Quot; a word's address is stored in it; a quotation is" )
    ( "q( w ) call" "'call' takes addr:ptr, but gets a Quot; it wants a word's address (`&WORD`), and qcall runs a quotation" )
    ( "9 call" "'call' takes addr:ptr, but gets an int" )
    ( "q( w ) 0 thread_spawn ignore drop" "'thread_spawn' takes fn:ptr, but gets a Quot" )
    ( "&w quot 0 thread_spawn ignore drop" "'thread_spawn' takes fn:ptr, but gets a Quot" )
    let b bn m mn in
        b bn quot-body
        # (what is stored is a warning)
        code m mn wrong-call? assert=
        err m mn assert-contains
        kinds-told 1 assert=
    end
end

# The body in a word of a program whose words say how they call their code.
[*, body:ptr | body_len:int] -> [*]
word code-body
    let b bn in
        "cg" "import lang/quot.sl
type Row int
struct Grid
    field cells (sb:ptr row:Row -> sb:ptr)
    field key Quot*      # called as
                         # it says
    field other Quot*
end
# Sorts.  cmp says which goes first.
[* | cmp:(a:int b:int -> order:int)] -> [*]
word sorted drop end
# Calls fn twice.
[*, ... | fn:(... x:int y:int -> ...)] -> [*, ...]
word each_ let fn in 1 2 fn qcall 3 4 fn qcall end end
# Runs it; w.
[* | w:ptr(row:Row -> n:int)] -> [*]
word thr drop end
# f is not told, and the f (or two f) is no effect.
[* | f:Quot] -> [*]
word free_ drop end
[*] -> [*]
word none end
[*] -> [* | n:int]
word nil_ 0 end
[* | s:ptr] -> [* | n:int]
word text drop 1 end
[* | r:Row] -> [* | r:Row]
word same end
[*, a | b:any] -> [* | a]
word two drop end
word bare drop 7 end
import lang/enum.sl
enum Side left right end
[*, r:Row | s:Side] -> [* | n:int]
word side 2drop 1 end
[*, a:int | s:Side] -> [* | n:int]
word with_side 2drop 1 end
[*, n:int | g:Grid] -> [*]
word t let n g:Grid in " b bn str_cat " end end
word main 0 0 t 0 end
" str_cat "-O0 --no-artifact" build
    end
end

test-each "code that fits what the word calls it as"
    ( "q( - ) sorted q( drop drop 0 ) sorted q( 2drop 1 ) sorted &two quot sorted" )
    ( "q( + drop ) each_ 0 q( + + ) each_ drop 0 0 q( let x y in swap x + swap y + end ) each_ 2drop" )
    ( "&bare thr &same drop" )
    ( "q( with_side ) sorted &with_side quot sorted &side quot sorted" )
    ( "5 q( + + ) curry sorted n q( drop drop drop 1 ) curry sorted q( n | - n + ) sorted" )
    ( "q( 1 2 3 ) free_ q( ) free_" )
    ( "q( drop ) g.cells! q( n | drop ) g.cells! q( nip ) q( swap ) compose drop q( 1 2 ) g.key! q( 1 2 ) g.other!" )
    ( "0 sorted 0 g.cells! g.cells@ sorted" )
    ( "n if q( - ) else q( + ) end sorted" )
    ( "q( n | n if drop else nip end ) sorted q( dup if + ret end 2drop 0 ) sorted" )
    let b bn in
        b bn code-body
        code 0 assert=
        err "" assert-str=
    end
end

test-each "code that does not fit it"
    ( "q( drop drop ) sorted" "stack-effect" "the quotation takes 2 cells and leaves 0, but 'sorted' calls its `cmp` as (a:int b:int -> order:int)" )
    ( "n q( drop ) curry sorted" "stack-effect" "the quotation takes 2 cells and leaves 2," )
    ( "q( ) sorted" "stack-effect" "the quotation takes 2 cells and leaves 2, but 'sorted' calls" )
    ( "q( + + ) sorted" "stack-effect" "the quotation takes 3 cells and leaves 1, but 'sorted' calls" )
    ( "&two quot 1 drop sorted &none quot sorted" "stack-effect" "'none' takes 0 cells and leaves 0, but 'sorted' calls" )
    ( "5 q( - ) curry sorted" "stack-effect" "the quotation takes 2 cells and leaves 2, but 'sorted' calls" )
    ( "q( n | drop drop ) sorted" "stack-effect" "the quotation takes 2 cells and leaves 0, but 'sorted' calls" )
    ( "q( drop ) each_" "stack-effect" "the quotation takes 2 cells and leaves 1, but 'each_' calls its `fn` as (... x:int y:int -> ...)" )
    ( "&nil_ thr" "stack-effect" "'nil_' takes 0 cells and leaves 1, but 'thr' calls its `w` as (row:Row -> n:int)" )
    ( "q( ) g.cells!" "stack-effect" "the quotation takes 2 cells and leaves 2, but the field `cells` of Grid is called as (sb:ptr row:Row -> sb:ptr)" )
    ( "&text thr" "kinds" "'text' takes s:ptr, but gets a Row: 'thr' calls its `w` as (row:Row -> n:int)" )
    ( "&same thr" "kinds" "'same' leaves r:Row, but an int is asked: 'thr' calls its `w` as" )
    ( "q( text + ) g.cells!" "kinds" "'text' takes s:ptr, but gets a Row" )
    let b bn k kn m mn in
        b bn code-body
        err "[warning-" k kn str_cat "]: " str_cat m mn str_cat assert-contains
        kinds-told k kn "kinds" streq assert=
    end
end

test "where the warning about code points to"
    "q( - ) sorted q( drop drop ) sorted" code-body
    err "let n g:Grid in q( - ) sorted q( drop drop ) sorted end end\n" assert-contains
    err "|                                      ^^\n" assert-contains
end

test-each "a comment's brackets say nothing of the code that is taken"
    ( "Calls f [a, -> [ twice." ) ( "Calls it with a [ -> thing, f being [ and ]." )
    let c cn in
        "un" "import lang/quot.sl\n# " c cn str_cat "\n[* | f:Quot] -> [*]\nword w drop end\nword main q( ) w 0 end\n" str_cat
        "-O0 --no-artifact" build
        code 0 assert=
        err "" assert-str=
    end
end

test "the locals of a word with an error are not the next word's"
    "hn" "import lang/gvars.sl\nglobal n\n[*] -> [*]\nword w 1 let n in n nosuch-type as nosuch end end\n[*] -> [*]\nword v 1 n+! end\nword main 0 end\n" "-O0 --no-artifact" build
    err "unknown type 'nosuch'" assert-contains
    err "adds to the local" contains? assert-false
end

test-each "a warning says where a store sets a local and not the word of its name"
    ( "[* | to:ptr] -> [*]\nword w let to in 0 let cell in to 65 cell! end end end" "leaves it (line 3: `cell!` sets the local `cell` here)\n" )
    ( "[* | to:ptr] -> [*]\nword w let to in 0 let cell in 1 cell! cell \"a\" drop + 1.0 + drop end to drop end end" "    | = note: line 3: `cell!` sets the local `cell` here\n" )
    ( "[* | to:ptr] -> [*]\nword w let to in 0 let d in to 65 d! end end end" "'w' leaves 1 cell, [* | ptr], but its effect says 0, [*]; line 3 leaves it\n" )
    ( "[* | to:ptr] -> [*]\nword w let to in 0 let cell in 1 cell! end end end" "" )
    let s sn m mn in
        "hs" s sn "\nword main 0 end\n" str_cat "-O0 --no-artifact -W no-local-hides-word" build
        code err "error[" contains? assert=
        mn 0 == if err "" assert-str= ret end
        err m mn assert-contains
    end
end

# ---- Address 0, division by 0, swapped stores and texts

# A word f with the body, n:int, x and a global gh; built.
[*, body:ptr | body_len:int] -> [*]
word small-program
    let b bn in
        "z" "import lang/gvars.sl
import core/mem.sl
struct P field a int field next P* end
const NUL 0
global gh
[* | n:int] -> [*]
word text-left drop end
[*, any | n:int] -> [*]
word f let x n in " b bn str_cat " end end
word main 0 end
" str_cat "-O0 --no-artifact --diagnostics-format json" build
        # (a text whose address stays on the stack is a wrong effect too)
        code err "\"severity\":\"error\"" contains? assert=
    end
end

test-each "address 0 and division by 0, where it is certain"
    ( "0 @ drop" "address-zero" "'@' at address 0, where nothing is: the program stops there (`0 as ptr` is not checked)" )
    ( "NUL @ drop" "address-zero" "'@' at address 0" )
    ( "0 0 !" "address-zero" "'!' at address 0" )
    ( "0 dup u8@ + drop" "address-zero" "'u8@' at address 0" )
    ( "0 let p in p @ drop end" "address-zero" "'@' at address 0" )
    ( "0 5 u8!" "address-zero" "'u8!' at address 0" )
    ( "0 5 +!" "address-zero" "'+!' at address 0" )
    ( "0 P.a@ drop" "address-zero" "'P.a@' at address 0" )
    ( "0 5 P.a!" "address-zero" "'P.a!' at address 0" )
    ( "0 gh 5 memcpy 2drop" "address-zero" "'memcpy' at address 0" )
    ( "0 8 n memset" "address-zero" "'memset' at address 0" )
    ( "0 strlen drop" "address-zero" "'strlen' at address 0" )
    ( "x as P let p:P in p 0 == if p.a@ puti end end" "address-zero" "'P.a@' at address 0" )
    ( "&gh @ drop" "global-code" "`&gh` is the address of the code of the word 'gh': `gh` alone is the address of the global's value" )
    ( "&gh 5 !" "global-code" "`&gh` is the address of the code" )
    ( "&gh u8@ drop" "global-code" "`&gh` is the address of the code" )
    ( "&gh let p in p @ drop end" "global-code" "`&gh` is the address of the code" )
    ( "n 0 / drop" "divide-by-zero" "'/' divides by 0: the program stops there (`0 as int` is not checked)" )
    ( "n NUL % drop" "divide-by-zero" "'%' divides by 0" )
    ( "n 0 u/ drop" "divide-by-zero" "'u/' divides by 0" )
    let b bn k kn m mn in
        b bn small-program
        err "\"warning-" k kn str_cat "\"" str_cat assert-contains
        err m mn assert-contains
    end
end

test-each "memset with the length 0: C's order"
    ( "gh 0 8 memset" 1 ) ( "gh 0 n memset" 1 ) ( "gh 0 8 memset_bytes" 1 ) ( "0 let z in gh z 8 memset end" 1 )
    ( "gh 8 0 memset" 0 ) ( "gh n 0 memset" 0 ) ( "gh 0 as int 8 memset" 0 ) ( "0 8 let k z in gh z k memset end" 0 )
    let b bn told in
        b bn small-program
        err "is given the length 0 and does nothing: it takes [addr len value]" contains? told assert=
    end
end

test-each "a 0 that is meant, only passed on, or not certain"
    ( "0 as ptr @ drop 0 as ptr 0 ! n 0 as int / drop" )
    ( "0 free 0 0 == drop x 0 == drop" )
    ( "0 gh 0 memcpy 2drop 0 0 5 memset gh 0 !" )
    ( "gh 0 P.next! 0 let p in n if gh p! end p @ drop end" )
    ( "0 let p in p if p @ drop end p 0 != if p u8@ drop end p 0 == if else p @ drop end end" )
    ( "0 dup if @ drop else drop end 0 dup 0 == if drop else @ drop end" )
    ( "0 let d in d if n d / drop end end n 0 - drop 0 n / drop" )
    ( "x as P let p:P in p 0 == if gh as P let o:P in p if o.a@ p.a@ > else 1 end if o p! end end end p.a@ drop end" )
    ( "1.0 0.0 f/ drop" )
    ( "&gh let p in gh p ! gh @ drop end &f @ drop" )
    let b bn in
        b bn small-program
        err "warning-address-zero" assert-not-contains
        err "warning-divide-by-zero" assert-not-contains
        err "warning-global-code" assert-not-contains
    end
end

test-each "a store with address and value swapped"
    ( "0 gh !" "!" "gets an int and a ptr: write `gh 0 !` or `0 gh!`" "\"replacement\":\"gh 0 !\",\"certain\":true" )
    ( "5 gh !" "!" "gets an int and a ptr: write `gh 5 !` or `5 gh!`" "\"replacement\":\"gh 5 !\"" )
    ( "n gh !" "!" "gets an int and a ptr: write `gh n !` or `n gh!`" "\"replacement\":\"gh n !\"" )
    ( "65 gh u8!" "u8!" "gets an int and a ptr: write `gh 65 u8!`" "\"replacement\":\"gh 65 u8!\"" )
    ( "n 1 + gh !" "!" "gets an int and a ptr\"" "\"fixes\":[]" )
    ( "0 \"abc\" drop !" "!" "gets an int and a ptr\"" "\"fixes\":[]" )
    let b bn w wn m mn f fn in
        b bn small-program
        err "address and value look swapped: '" w wn str_cat "' takes [addr value], but " str_cat m mn str_cat assert-contains
        err f fn assert-contains
        err "1 warning" assert-not-contains
    end
end

test-each "a text where a number is asked, texts compared with =="
    ( "\"abc\" puti" "'puti' takes a number, and this is a text: its length is taken, its address stays on the stack: use `puts`" "\"replacement\":\"puts\"}" )
    ( "\"abc\" putiln" "use `putsln`" "\"replacement\":\"putsln\"" )
    ( "\"abc\" text-left" "'text-left' takes a number, and this is a text: its length is taken, its address stays on the stack\"" "\"fixes\":[]" )
    ( "\"abc\" \"abd\" == 2drop drop" "'==' has the address and the length of one text: to compare texts use `streq`" "\"replacement\":\"streq\",\"certain\":true" )
    ( "\"abc\" \"abd\" != 2drop drop" "to compare texts use `streq not`" "\"replacement\":\"streq not\"" )
    ( "\"abc\" puti u8@ puti \"abc\" text-left drop \"abc\" nip puti" "" "" )
    let b bn m mn f fn in
        b bn small-program
        mn 0 == if err "warning-kinds" assert-not-contains ret end
        err m mn assert-contains
        err f fn assert-contains
    end
end

test-each "a main that takes what nobody has put there"
    ( "let a in a puti end 0" "'main' takes 1 cell that nothing has put there: the stack is empty when the program starts" )
    ( "let a b in end 0" "'main' takes 2 cells that nothing has put there" )
    ( "for i in end 0" "'main' takes 1 cell" )
    ( "drop 0" "in 'main': 'drop' needs 1 value, but only 0 on the stack" )
    ( "1 let a in a puti end 0" "" )
    let b bn m mn in
        "m" "word main " b bn str_cat " end\n" str_cat "-O0 --no-artifact" build
        code mn 0 != assert=
        mn 0 == if err "" assert-str= ret end
        err m mn assert-contains
        err "1 error(s) emitted" assert-contains
    end
end

test-each "where a cell that is too many was left"
    ( "[*] -> [*]\nword w\n  1 puti\n  3 dup\n  puti\nend" "'w' leaves 1 cell, but its effect says 0; line 6 leaves it\n" )
    ( "[*] -> [*]\nword w\n  1 puti\n  argc\n  cr\nend" "'w' leaves 1 cell, but its effect says 0; `argc` at line 6 leaves it\n" )
    ( "[*] -> [*]\nword w\n  1 2\n cr\nend" "'w' leaves 2 cells, but its effect says 0; line 5 leaves the first of them\n" )
    ( "[* | n:int] -> [*]\nword w\n  if 1 else 2 end\nend" "'w' leaves 1 cell, [* | int], but its effect says 0, [*]\n" )
    ( "[* | n:int] -> [*]\nword w\n  for i in\n i dup\n puti\n end\nend" " (line 6 leaves it), so what the word leaves" )
    ( "word w\n  q( puti\n 7\n cr ) each_\nend" "the quotation takes 1 cell and leaves 1 (from line 5), but 'each_'" )
    let s sn m mn in
        "lf" "import lang/quot.sl\n" s sn str_cat "\nword main 0 end\n# Calls f.\n[* | f:(n:int -> )] -> [*]\nword each_ drop end\n" str_cat
        "-O0 --no-artifact" build
        err m mn assert-contains
    end
end

test-each "one of a text's two cells where a struct is asked for"
    ( "[* | s:str] -> [*]\nword w swap f drop end" )
    ( "[* | s:str] -> [*]\nword w let s:str in s swap f drop end end" )
    ( "[* | s:str] -> [*]\nword w drop T.a@ puti end" )
    ( "[*] -> [*]\nword w \"ab\" drop f end" )
    let s:str in
        "ta" "struct T field a int end\n[* | t:T] -> [*]\nword f T.a@ puti end\n" s str_cat "\nword main 0 end\n" str_cat "-O0 --no-artifact" build
        code 1 assert=
        err "but gets a text's address" assert-contains
    end
end

test "a text's address is one of a struct with `as`"
    "tb" "struct T field a int end\n[* | s:str] -> [*]\nword w drop as T T.a@ puti end\nword main \"A\\0\\0\\0\\0\\0\\0\\0\" w 0 end\n" "" "65" runs
end

test "q( is the quotation where a local is called q"
    "qq" "import lang/quot.sl\nword f let q in q( 1 + ) let r in q r qcall end end end\nword main 2 f puti 0 end\n" "" "3" runs
end

const GLOBALS "import lang/gvars.sl
import dyn_arr.sl
struct P field x int field y int end
global here:P
global n:int
global speed:float
global list:List(P)
global on:ptr(int -> int)|0
global plain
[* | n:int] -> [* | int]
word twice 2 * end
"

test-each "a global's type: what its words take and give"
    ( "5 here!" "'here!' takes value:P, but gets an int" )
    ( "here@ puti" "'puti' takes n:int, but gets a P" )
    ( "here@ n!" "'n!' takes value:int, but gets a P" )
    ( "1.5 n+!" "'n+!' takes n:int, but gets a float" )
    ( "1.5 speed-!" "'speed-!' takes n:int, but gets a float" )
    ( "5 speed!" "'speed!' takes value:float, but gets an int" )
    ( "&twice speed!" "'speed!' takes value:float, but gets a ptr" )
    ( "list@ 0 da_get puti" "'puti' takes n:int, but gets a P" )
    ( "3 on@ call puti 1.5 puti" "'puti' takes n:int, but gets a float" )
    ( "here@ let p in p.z@ puti end" "the struct 'P' has no field 'z'" )
    ( "0 here! 0 on! here@ plain! plain@ puti 5 plain! here@ let p in p.x@ puti end 1.5 speed! 2 n! 3 n+! 1 n-! &twice on!" "" )
    let body:str told:str in
        "tg" GLOBALS "[*] -> [* | code:int]\nword main " str_cat body str_cat " 0 end\n" str_cat "-O0 --no-artifact" build
        told.len if code 1 assert= err told assert-contains else err "" assert-str= code 0 assert= end
    end
end

test-each "a global's type that is none"
    ( "global a:Nope" "'Nope' is no type" )
    ( "global a:Nope\n\n" "tn.sl:4:8\n" )
    ( "global a:str" "a global holds one cell, and a `str` is two or more" )
    ( "global a:" "write the type right after the colon" )
    ( "global a:List(int" "a global's type has no `)`" )
    ( "sized_global a:int 8" "a sized_global has no type" )
    let form:str told:str in
        "tn" "import lang/gvars.sl\nimport dyn_arr.sl\n" form str_cat "\n[*] -> [* | code:int]\nword main 0 end\n" str_cat "-O0 --no-artifact" build
        code 1 assert= err told assert-contains
    end
end

test-each "what may be 0, in brackets and called"
    ( "[* | n:int] -> [* | l:List(int)|0]\nword w drop 0 end" "1 w da_len puti" "`w` may leave 0 (nothing found) here: test it before `da_len`" )
    ( "[* | n:int] -> [* | f:ptr(int -> int)|0]\nword w drop 0 end" "2 1 w call puti" "`w` may leave 0 (nothing found) here: test it before `call`" )
    ( "[* | n:int] -> [* | f:ptr(int -> int)|0]\nword w drop 0 end" "1 w dup if 2 swap call puti else drop end" "" )
    let def:str body:str told:str in
        "mz" "import dyn_arr.sl\n" def str_cat "\n[*] -> [* | code:int]\nword main " str_cat body str_cat " 0 end\n" str_cat "-O0 --no-artifact" build
        told.len if err told assert-contains else err "" assert-str= end
    end
end

# A literal format's percent signs: what is no placeholder, and what is one by mistake ("":
# nothing is said).
test-each "a percent sign of a format that is not written %% is told of"
    ( "1 \"%y\\n\" printf drop" "`%y` in the text of 'printf' is no placeholder it knows, and is printed as it stands" )
    ( "\"100%\\n\" printf" "`%` in the text of 'printf' is no placeholder it knows" )
    ( "\"100%\" eprintf" "`%` in the text of 'eprintf' is no placeholder it knows" )
    ( "\"50% off\\n\" printf" "`% o` in the text of 'printf' is a placeholder and takes a value: a percent sign is written `%%`" )
    ( "1 2 3 \"%5d%% % d|%-5x|100%%\\n\" printf" "" )
    ( "1 2 \"%ld %#x %%\" printf" "" )
    let body:str told:str in
        "percent.sl" "import stdlib.sl\nimport fmt.sl\n[*] -> [* | int]\nword main " body str_cat " 0 end\n" str_cat write-scratch 2drop
        scratch l2s-in "percent.sl --no-cache --no-artifact" args run
        told.len if err told assert-contains else err "" assert-str= end
    end
end

# Fewer values than the format, or a word whose effect varies, asks for.
test-each "a format with more placeholders than values is told how many it wants"
    ( "1 \"%d %d\" printf" "the text of `printf` at line 4 wants 2 values, and 1 is there" )
    ( "\"%d\" printf" "wants 1 value, and none is there" )
    ( "1 \"%s\" printf" "wants 2 cells (a `%s` takes two), and 1 is there" )
    ( "\"a\" \"%s %d\" sprintf 2drop" "the text of `sprintf` at line 4 wants 3 cells" )
    ( "printf" "'printf' takes 2 values at least, but none is there" )
    ( "5 printf" "'printf' takes 2 values at least, but 1 is there" )
    let body:str told:str in
        "few.sl" "import stdlib.sl\nimport fmt.sl\n[*] -> [* | int]\nword main " body str_cat " 0 end\n" str_cat write-scratch 2drop
        scratch l2s-in "few.sl --no-cache --no-artifact" args run
        code 1 assert=
        err told assert-contains
    end
end

# A call whose effect nobody knows (a format that is no literal): what comes before it is
# checked, and what the call takes at the top.
test-each "what stands before a call of an unknown effect is checked"
    ( "word main \"x\" 5 printf 0 end" "'printf' takes fmt_addr:ptr, but gets an int" )
    ( "word main 5 strlen drop 5 \"%d\" let s:str in s printf end 0 end" "'strlen' takes addr:ptr, but gets an int" )
    ( "[* | n:int] -> [*]\nword q let n in n if n strlen drop else n \"a\" let s:str in s printf end end end end\nword main 3 q 0 end" "'strlen' takes addr:ptr, but gets an int" )
    ( "[* | n:int] -> [*]\nword q let n in n strlen drop while n 0 > do 1 \"%d\" let s:str in s printf end 1 n-! end end end\nword main 3 q 0 end" "'strlen' takes addr:ptr, but gets an int" )
    let code:str told:str in
        "before.sl" "import stdlib.sl\nimport fmt.sl\n" code str_cat "\n" str_cat write-scratch 2drop
        scratch l2s-in "before.sl --no-cache --no-artifact" args run
        err told assert-contains
    end
end

test-each "what comes after it, or round again from there, is not told of"
    ( "word main 1 \"%d\" let s:str in s printf end 5 puti 0 end" )
    ( "[* | n:int] -> [*]\nword q 0 let n p in while n 0 > do p if p strlen drop end 1 \"%d\" let s:str in s printf end \"a\" drop p! 1 n-! end end end\nword main 3 q 0 end" )
    let text:str in
        "after.sl" "import stdlib.sl\nimport fmt.sl\n" text str_cat "\n" str_cat write-scratch 2drop
        scratch l2s-in "after.sl --no-cache --no-artifact" args run code 0 assert=
        err "[warning-kinds]" contains? 0 assert=
    end
end
