# Kinds: `kind` declarations, `as`, let names of a kind, the cells an
# effect comment's items stand for, --emit-kinds, their errors.
#
#   tools/l2tests/run.sh tools/l2tests/test_kinds.sl

import ./support.sl

#build [*, name, name_len, src, src_len, args | args_len] -> [*]
# Writes the source (after an import of the stdlib) to NAME.sl in the
# scratch directory and compiles it there to NAME with the arguments (split
# at spaces): code, out and err are the compiler's.
word build
    let n nn s sn a an in
        n nn ".sl" str_cat "import stdlib.sl\n" s sn str_cat write-scratch
        let p pn in
            scratch l2s-in p pn cmd_arg a an args "-o" cmd_arg n nn cmd_arg run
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

#file-kinds [*, name | name_len] -> [*, addr | len]
# What --emit-kinds writes for the file of the scratch directory.
word file-kinds
    let n nn in scratch l2s-in n nn cmd_arg "--emit-kinds" cmd_arg run end
    code 0 assert=
    out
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

const KINDS "kind Fd int
kind Span (ptr int)
kind Both (Span Fd)
kind Fd int
struct Point field x 8 field y 8 end
cstruct CP cfield a int end
kind Origin Point
kind Path str
#show [*, s:Span | n:int] -> [*]
word show puti puts end
#fd-puts [*, fd:Fd | s:str] -> [*]
word fd-puts puts drop end
#both [*] -> [* | b:Both]
word both \"b\" 9 as Both end
#path [*] -> [* | p:Path]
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

test "--emit-kinds"
    "kinds" KINDS "--emit-kinds" build
    code 0 assert=
    out "any any any 1 -
int int int 1 -
ptr ptr ptr 1 -
flag int int 1 -
float float float 1 -
byte int int 1 -
str tuple str 2 ptr,int
WordAddr pointer ptr 1 -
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
    "count" "kind Three (int int int)
#a [* | s:str] -> [*]
word a drop end
#b [*] -> [*, x | t:Three]
word b 1 2 3 4 end
#c [* | t:Three] -> [* | n:Later]
word c drop drop end
kind Later (int int int)
#d [* | t:Nope] -> [*]
word d drop end
word main 0 end
" "" build
    code 0 assert=
    err "word 'a' has the comment [2 in] -> [0 out] (net -2) but its net effect is -1" assert-contains
    err "'b'" assert-not-contains
    err "word 'c' has the comment [3 in] -> [3 out] (net +0) but its net effect is -2" assert-contains
    err "the effect of 'd' names the kind 'Nope', which is not defined" assert-contains
end

test "kinds of an imported file: as, only and private"
    "m.sl" "import stdlib.sl
kind Fd int
kind Span (ptr int)
struct Pt field x 8 end
private
    kind Loc (int int)
    #two [*] -> [* | l:Loc]
    word two 1 2 end
end
#take [*, s:Span | fd:Fd] -> [*]
word take as int puti puts end
#pub [* | p:Pt] -> [*]
word pub two let p:Pt l:Loc in l as int puti as int puti p as int puti end end
" write-scratch 2drop
    "as" "import ./m.sl as M
kind Loc int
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
    "ct" "kind Fd int
word f \"literal\" 3 as Fd let s n:Fd in s n 1 + ct-op-emit end end
immediate compile-only
word main f puti cr 0 end
" "" "4
" runs
    scratch l2s-in "--repl" cmd_arg "kind A int\n3 as A puti\nkind B A\n5 as B puti\n6 as C\n:quit\n" cmd_stdin run
    out "3" assert-contains out "5" assert-contains
    err "unknown kind 'C'" assert-contains
end

test "enum.sl's types and compile-time code's kinds"
    "types" "import enum.sl
import ct_store.sl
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
#pair [*] -> [* | p:Pair]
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
    "kind Color int\nimport enum.sl\nenum Color a b end" "kind 'Color' is already defined as int" fails
end

test "errors"
    "kind" "error[parser-kind-invalid]: 'kind' needs a name and a kind: kind NAME BASE or kind NAME (K1 K2 ...)" fails
    "kind X" "'kind' needs a name and a kind" fails
    err "bad.sl:2:1" assert-contains
    "kind X ()" "'kind' needs a name and a kind" fails
    "kind X (int" "'kind' needs a name and a kind" fails
    "kind 9x int" "'kind' needs a name and a kind" fails
    "kind X Fod" "error[parser-kind-invalid]: unknown kind 'Fod'" fails
    err "bad.sl:2:8" assert-contains
    "kind Food int\nkind X (int Fod)" "unknown kind 'Fod'; did you mean 'Food'?" fails
    "kind int ptr" "kind 'int' is already defined as a built-in kind" fails
    "kind A int\nkind A ptr" "kind 'A' is already defined as int" fails
    err "bad.sl:3:6" assert-contains
    "kind A (int ptr)\nkind A (int int)" "kind 'A' is already defined as (int ptr)" fails
    "struct P field x 8 end\nkind P int" "kind 'P' is already defined as a pointer kind" fails
    "word m 3 as end" "error[parser-kind-invalid]: 'as' needs a kind after it" fails
    "word m 3 as Itn end" "unknown kind 'Itn'" fails
    "struct Point field x 8 end\nword m let a:Piont in a end end" "unknown kind 'Piont'; did you mean 'Point'?" fails
    err "bad.sl:3:14" assert-contains
    "kind Two (int int)\nstruct S field a Two end" "the field 'a' of 'S' cannot be a 'Two': it takes 2 cells, and there are no words Two@ and Two!" fails
    "kind Z (int int int)\nword m let q:Z in end end" "a local holds one or two cells; a Z takes 3" fails
end

# ---- The check ---------------------------------------------------------------

#checked [*, body, body_len, args | args_len] -> [*]
# Compiles a word w of that body, after words with kinds.
word checked
    let b bn a an in
        "chk" "import float.sl
kind Fd int
kind Seq (ptr int)
struct Point field x 8 field r f64 field b u8 field next ptr end
struct Other field o i64 end
#fd_w [*, fd:Fd | s:str] -> [* | n:int]
word fd_w drop 2drop 1 end
#mk [*] -> [* | p:Point]
word mk 0 as Point end
#point [* | p:Point] -> [*]
word point drop end
#other [* | o:Other] -> [*]
word other drop end
#num [* | n:int] -> [*]
word num drop end
#addr [* | a:ptr] -> [*]
word addr drop end
#same [*, a | b] -> [*, b | a]
word same swap end
#seq [* | q:Seq] -> [*]
word seq 2drop end
#untold [* | x] -> [* | y]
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
    ( "0 let p in mk p! p point end" ) ( "0 with p in p mk ! p @ point end" )
    ( "1 if mk else 0 end point" ) ( "1 2 < if 1 else mk end drop" )
    ( "0 let i in while i 9 < do i num i 1 + i! end end" ) ( "mk 5 for dup point 8 + end addr" )
    ( "1.5 2.5 f+ 0.0 f< num" ) ( "mk Point.r@ let r in r r f* f>s 2drop end" ) ( "5 untold point" )
    ( "&main addr 'a' num" ) ( "1.5 2.5 * 0.5 < num" ) ( "\"abc\" for dup u8@ num 1 + end drop" )
    ( "mk 4 shr 7 % num mk 16 % num mk -16 band addr mk 15 band num 15 mk band num mk 1 bor addr" )
    ( "Same_eleven 1 + num Eleven num" )
    ( "3 as Fd dup 3 == swap dup == 2drop" ) ( "mk as int num mk as Other other" )
    ( "0 let p in 8 for p if p 8 + @ p! else mk p! end end end" )
    ( "mk let a in a a! 3 let a in a num end end" ) ( "0 0 with a b in a mk ! b a ! b @ @ point end" )
    let b bn in
        b bn "-O0" checked
        err "" assert-str=
        code 0 assert=
    end
end

#told [*, what | what_len] -> [* | n]
# How many lines of the last compile's stderr have the text.
word told
    err lines
    let a n sl in
        0
        sl strlist_len for i in sl i strlist_get a n contains? if 1 + end end
    end
end

#kinds-told [*] -> [* | n]
# The kind warnings there.
word kinds-told "warning[warning-kinds]" told end

const CHILDREN "import stdlib.sl
kind Fd int
kind Socket Fd
kind File Fd
kind Tcp Socket
kind Path str
kind Dir Path
kind Name str
struct Point field x 8 end
kind Corner Point
#fd [* | f:Fd] -> [*]
word fd drop end
#so [* | s:Socket] -> [*]
word so drop end
#num [* | n:int] -> [*]
word num drop end
#path [* | p:Path] -> [*]
word path 2drop end
#dir [* | d:Dir] -> [*]
word dir 2drop end
#point [* | p:Point] -> [*]
word point drop end
#corner [* | c:Corner] -> [*]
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
        code 0 assert=
    end
end

test "a word without an effect comment is told of what a call leaves in the place of its input"
    "kept" "#mk [* | n:int] -> [* | p:ptr]
word mk 8 * as ptr end
#num [* | n:int] -> [* | r:int]
word num end
word t mk num end
word main 0 t drop 0 end
" "-O0" build
    err "'num' takes n:int, but gets a ptr" assert-contains
    code 0 assert=
end

test-each "an address tested against 0 is none in one branch" ( "dup 0 == if ret end drop 1" "" ) ( "dup 0 < if ret end drop 1" "" )
    ( "dup if drop 1 else ret end" "" ) ( "dup not if ret end drop 2" "" ) ( "dup 0 != if drop 3 end" "" )
    ( "dup 0 >= if drop 1 end" "" ) ( "dup 0 == if drop 5 end drop 1" "" )
    ( "dup 0 == if drop 1 ret end" "'t' leaves a ptr for its output r:int" )
    ( "dup if ret end drop 1" "'t' leaves a ptr for its output r:int" )
    ( "dup 8 == if ret end drop 1" "'t' leaves a ptr for its output r:int" )
    let b bn m mn in
        "null" "#t [* | p:ptr] -> [* | r:int]
word t " b bn str_cat "\nend\nword main 0 end\n" str_cat "-O0" build
        m mn "" streq if err "" assert-str= else err m mn assert-contains end
        code 0 assert=
    end
end

test-each "a descriptor below 0 is an errno in one branch, a local too"
    ( "dup 0 < if ret end drop 1" "" ) ( "dup 0 >= if drop 1 end" "" ) ( "0 over 0 < if drop ret end 2drop 1" "" )
    ( "let f in f 0 < if f ret end 1 end" "" ) ( "let f in f 0 >= if 1 else f end end" "" )
    ( "let f:Fd in f 0 < if f ret end 1 end" "" ) ( "with f in f @ 0 < if f @ ret end 1 end" "" )
    ( "&main let f p in p 0 == if p ret end 1 end" "" )
    ( "dup 0 == if ret end drop 1" "'t' leaves a Fd for its output r:int" )
    ( "let f in f 0 < if 1 else f end end" "'t' leaves a Fd for its output r:int" )
    ( "let f in f 0 < if 1 ret end f end" "'t' leaves a Fd for its output r:int" )
    ( "let f in f 0 < if 3 as Fd f! f ret end 1 end" "'t' leaves a Fd for its output r:int" )
    let b bn m mn in
        "below" "kind Fd int
word main 0 end
#t [* | f:Fd] -> [* | r:int]
word t " b bn str_cat "\nend\n" str_cat "-O0" build
        m mn "" streq if err "" assert-str= else err m mn assert-contains end
        code 0 assert=
    end
end

test-each "a C function's integer parameter takes a kind over int, an L2 word's int does not"
    ( "3 as Fd labs drop 3 as Sock labs drop" "" ) ( "3 as Fd wctob drop" "" ) ( "3 as Fd 1 calloc drop" "" )
    ( "3 labs num" "" )
    ( "3 as Fd num" "'num' takes n:int, but gets a Fd" ) ( "0 as Addr labs drop" "'labs' takes long x, but gets an Addr" )
    ( "1.5 as Angle labs drop" "'labs' takes long x, but gets an Angle" ) ( "3 as Fd fabs drop" "'fabs' takes double x, but gets a Fd" )
    ( "3 as Fd atoi drop" "'atoi' takes const char *s, but gets a Fd" ) ( "&main labs drop" "'labs' takes long x, but gets a ptr" )
    let b bn m mn in
        "cint" "kind Fd int
kind Sock Fd
kind Addr ptr
kind Angle float
extern long labs(long x)
extern int wctob(unsigned int c)
extern void *calloc(size_t n, size_t size)
extern int atoi(const char *s)
extern double fabs(double x)
#num [* | n:int] -> [*]
word num drop end
word main " b bn str_cat " 0 end\n" str_cat "-O0" build
        m mn "" streq if err "" assert-str= else err m mn assert-contains end
        code 0 assert=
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
kind Fd int
extern double (*mix)(int n, double x)
extern double ( * unused ) (double x)
extern char *(*name-of)(const char *s)
extern int (*pf)(const char *f, ...)
extern void (*bare)(void)
#fp [*] -> [* | p:ptr]
word fp &main end
word main " b bn str_cat " 0 end\n" str_cat "-O0 --no-artifact" build
        m mn "" streq if err "" assert-str= else err m mn assert-contains end
        code 0 assert=
    end
end

test-each "a C function's integer result fits a kind over int, and is an int elsewhere"
    ( "3 labs fdin 3 labs sockin 3 labs num" "" ) ( "3 labs let f in f fdin f num end" "" )
    ( "3 labs with f in f @ fdin end" "" ) ( "3 labs let f:Fd in f fdin end" "" ) ( "0 let f:Fd in 3 labs f! end" "" )
    ( "0 let f in 3 labs f! f fdin end" "" ) ( "1 2 < if 3 labs else -1 end fdin" "" )
    ( "1 2 < if 3 labs else 3 as Fd end fdin" "" ) ( "3 labs 3 as Fd == drop 3 as Fd 3 labs != drop" "" )
    ( "3 labs dup 0 < if drop ret end fdin" "" ) ( "3 labs same fdin" "" ) ( "\"%d\" drop 1 printf fdin" "" )
    ( "2 for 3 labs fdin end" "" ) ( "0 as Paint paint_next paintin" "" )
    ( "3 labs addrin" "'addrin' takes a:Addr, but gets an int" ) ( "3 labs ptrin" "'ptrin' takes p:ptr, but gets an int" )
    ( "3 labs angin" "'angin' takes a:Angle, but gets an int" ) ( "3 labs floatin" "'floatin' takes x:float, but gets an int" )
    ( "3 labs as int fdin" "'fdin' takes f:Fd, but gets an int; write `as Fd` if it is one" )
    ( "3 labs 1 + fdin" "'fdin' takes f:Fd, but gets an int; write `as Fd` if it is one" )
    ( "1 2 < if 3 labs else 2 same end fdin" "'fdin' takes f:Fd, but gets an int; write `as Fd` if it is one" )
    ( "1 let n in 3 labs n! n 1 + n! n fdin end" "'fdin' takes f:Fd, but gets an int; write `as Fd` if it is one" )
    ( "3 labs let n:int in n fdin end" "'fdin' takes f:Fd, but gets an int; write `as Fd` if it is one" )
    ( "0 as Paint paint_next fdin" "'fdin' takes f:Fd, but gets a Paint" )
    ( "\"1\" drop strdup fdin" "'fdin' takes f:Fd, but gets a ptr" )
    let b bn m mn in
        "cres" "import enum.sl
kind Fd int
kind Sock Fd
kind Addr ptr
kind Angle float
enum Paint red green end
extern long labs(long x)
extern char *strdup(const char *name)
extern int printf(const char *f, ...)
extern Paint paint_next(Paint p)
#num [* | n:int] -> [*]
word num drop end
#fdin [* | f:Fd] -> [*]
word fdin drop end
#sockin [* | s:Sock] -> [*]
word sockin drop end
#addrin [* | a:Addr] -> [*]
word addrin drop end
#ptrin [* | p:ptr] -> [*]
word ptrin drop end
#angin [* | a:Angle] -> [*]
word angin drop end
#floatin [* | x:float] -> [*]
word floatin drop end
#paintin [* | p:Paint] -> [*]
word paintin drop end
#same [* | n:int] -> [* | n]
word same end
word go " b bn str_cat "\nend\nword main 0 end\n" str_cat "-O0 --no-artifact" build
        m mn "" streq if err "" assert-str= else err m mn assert-contains end
        code 0 assert=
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
    ( "0 with p in p mk ! p @ num end" "'num' takes n:int, but gets a Point" )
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
    ( "3 as Fd \"ab\" nip +" "'+' has a Fd and an int" ) ( "\"ab\" nip @" "'@' takes an address, but gets an int" )
    ( "5 6 !" "'!' takes an address, but gets an int" ) ( "mk neg" "'neg' takes a number, but gets a Point" )
    ( "mk Point.b@ @" "'@' takes an address, but gets a byte" )
    ( "mk let p:Point in &p Point.b@ drop end" "'Point.b@' takes p:Point, but gets the address of a local that holds one (write its name without the '&')" )
    ( "mk let p in &p @ num end" "'num' takes n:int, but gets a Point" ) ( "mk let p:Point in &p @ point &p addr end" "" )
    ( "5 let n in &n num end" "'num' takes n:int, but gets a ptr" ) ( "5 let n in &n addr &n @ num end" "" )
    ( "mk Other.o@ drop" "'Other.o@' takes p:Other, but gets a Point" )
    ( "mk \"x\" drop Point.x! mk 5.0 Point.x!" "" ) ( "mk 5 Point.r!" "'Point.r!' takes r:float, but gets an int" )
    let b bn m mn in
        b bn "-O0" checked
        code 0 assert=
        mn if
            err m mn assert-contains
            kinds-told 1 assert=
        else err "" assert-str= end
    end
end

test-each "the address of a local left behind"
    ( "5 let n in &n end addr" 1 ) ( "5 let n in &n end drop" 1 ) ( "5 with n in n end addr" 1 )
    ( "5 let n in &n let p in p end end addr" 1 ) ( "5 let n in &n ret end 0" 1 )
    ( "5 let n in &n &n end 2drop" 2 ) ( "5 let n in 1 2 < if &n else 0 end end drop" 0 )
    ( "0 let q in 5 let n in &n q! end q addr end" 0 ) ( "3 for i in i let n in &n end drop end" 1 )
    ( "begin 5 let n in &n break end again drop" 1 )
    # (used in the block, or only its value is left)
    ( "5 let n in &n addr &n @ end num" 0 ) ( "5 let n in 6 let m in &n end addr end" 0 )
    ( "5 let n in &n 0 != end drop" 0 ) ( "5 6 let a b in &a &b - end drop" 0 )
    let b bn times in
        b bn "-O0" checked
        code 0 assert=
        err "warning[warning-local-address]: the address of a local is left on the stack where its block ends" times
        if assert-contains else assert-not-contains end
        "warning[warning-local-address]" told times assert=
        b bn "-O0 -W no-kinds" checked
        err "" assert-str=
    end
end

test-each "the vectors of simd.sl do not mix"
    ( "v4i_zero v4f_zero v4f+ drop drop" "'v4f+' takes x:v4f (_v4f _v4f), but gets a v4i" )
    ( "1 argc over + v2f_zero v2f+ drop drop" "'v2f+' takes x:v2f (_v2f _v2f), but gets (int int)" )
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
        code 0 assert=
        mn if err m mn assert-contains else err "" assert-str= end
    end
end

#told-by [*, args | args_len] -> [*]
# A compile, with those arguments, of a word that has one misfit.
word told-by let a an in "mk num" a an checked end end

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
    "an" "kind User int
kind Upper int
kind Item int
#num [* | n:int] -> [*]
word num drop end
word main 1 as User num 1 as Upper num 1 as Item num 0 end
" "" build
    err "gets a User" assert-contains
    err "gets an Upper" assert-contains
    err "gets an Item" assert-contains
end

test "outputs, quotations and unknown kinds"
    "chk" "import quot.sl
kind Fd int
#good [* | n:int] -> [* | fd:Fd]
word good as Fd end
#bad [* | n:int] -> [* | p:ptr]
word bad 1 + end
#early [* | n:int] -> [* | p:ptr]
word early if 5 ret end 0 end
#run [* | n:int] -> [* | m]
word run &good quot qcall end
#lost [* | n:Fdd] -> [*]
word lost drop end
#nul [*] -> [* | fd:Fd]
word nul 0 as Fd end
#same [* | fd:Fd] -> [* | n:int]
word same as int end
#pair [*] -> [* | p:ptr]
word pair 0 end
word main nul same drop pair drop 1 good drop 1 bad drop 1 early drop 1 run drop 1 lost 0 end
" "-O0" build
    code 0 assert=
    err "'bad' leaves an int for its output p:ptr" assert-contains
    err "'early' leaves an int for its output p:ptr" assert-contains
    err "the effect of 'lost' names the kind 'Fdd', which is not defined; did you mean 'Fd'?" assert-contains
    kinds-told 3 assert=
end

# ---- Checkpoints -------------------------------------------------------------

#stack-at [*, body, body_len, args | args_len] -> [*]
# Compiles a word w [*, a | n:int] -> [* | r] of that body, its checkpoints
# after `@:` for `#:`.
word stack-at
    let b bn a an in
        "cp" "kind Fd int
struct Point field x 8 end
#w [*, a | n:int] -> [* | r]
word w " b bn "@:" "#:" replace str_cat "\nend\nword main 1 2 w drop 0 end\n" str_cat a an build
        code 0 assert=
    end
end

test-each "checkpoints that hold"
    ( "@: [*, a | n:int]\n over @: [*, ptr:ptr, n | a]\n 2drop" ) ( "\"abc\" @: [*, a, n | s:str]\n 2drop drop" )
    ( "nip match [1] => 2 @: [* | n]\n [_] => 4 end" ) ( "@: just words\n drop" ) ( "\"x\" @: [*, ... | l:int]\n 2drop nip" ) ( "nip @: [* | n]" )
    ( "dup if 1 + @: [*, a | n:int]\n else 2 + end nip" ) ( "while dup 10 < do 1 + @: [*, a | n]\n end nip" )
    ( "1 2 + @: [*, a, b | c:Fd]\n 2drop" ) ( "drop drop 1 ret @: [*, a, b, c | d]\n" )
    ( "drop drop 0 as Point @: [* | p:Point]\n @: [* | p:ptr]\n" ) ( "2drop \"@: [* | n]\" nip" )
    ( "let a b in @: [*]\n a b + @: [* | c]\n end" )
    ( "nip as Fd @: [* | f:Fd]\n as int @: [* | n:int]\n as Fd as int @: [* | n:int]\n" )
    let b bn in b bn "-O0" stack-at err "" assert-str= end
end

test-each "checkpoints that do not"
    ( "dup @: [*, a | n]\n 2drop" "the stack has 3 cells here, not 2: [*, ?, int | int]" "cp.sl:5:12" )
    ( "nip @: [*, a | b]\n" "the stack has 1 cell here, not 2: [* | int]" "cp.sl:5:12" )
    ( "nip @: [* | p:ptr]\n" "'p' is an int here, not a ptr" "cp.sl:5:20" )
    ( "nip dup if 5 @: [* | n]\n drop end" "the stack has 2 cells here, not 1" "" )
    ( "nip 3 for 1 @: [* | n]\n drop end" "the stack has 2 cells here, not 1" "" )
    ( "@: [*, a:Fd | n]\n nip @: [* | n:float]\n" "'n' is an int here, not a float" "cp.sl:6" )
    ( "nip 1 2 3 @: [*, ... | s:str]\n 2drop drop" "'s' is an int here, not a ptr" "" )
    ( "nip as Fd as int @: [* | n:Fd]\n as Fd" "'n' is an int here, not a Fd" "cp.sl:5" )
    ( "nip @: [* | n\n" "the checkpoint has no closing ']' on its line" "" )
    ( "nip dup call @: [* | n]\n" "the checkpoint cannot be checked: the stack's depth is not known here" "" )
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

#floats [*] -> [*, addr | len]
# Words with operators on floats; `+.` and the like are the float words
# when written out.
word floats
    "import float.sl
kind Meters float
struct P field x 8 field r f64 end
#norm [*, x:float | y:float] -> [* | r:float]
word norm let x y in x x *. y y *. +. fsqrt end end
#half [* | x:float] -> [* | r:float]
inline word half 0.5 *. end
macro sq (x) `$x $x *.` emit ;
#far [*, a:Meters | b:Meters] -> [* | m:Meters]
word far +. end
#cmp [*, a:float | b:float] -> [* | n]
word cmp let a b in a b <. a b ==. or a b !=. and a b >. a b <=. or and a b >=. or end end
#acc [* | n] -> [* | r:float]
word acc 0.0 with n s in n @ for s s @ 1.5 +. ! end s @ 2.0 /. end end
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

#spelled [*, addr, len | dotted] -> [*, addr' | len']
# The program with `+` for `+.`, or with `f+`.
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

word floats-out
    "5.000000\n1.500000\n2.250000\n4.000000\n1\n3.000000\n2.500000\n4.500000\n5.500000\n2.500000\n1.000000\n2.000000\n2.500000\n3.500000\n33.000000\n3.500000\n5.000000\n3.000000\n6.500000\n2.500000\n2.500000\n9\n"
end

test-each "operators on floats are the float words" ( "-O0" ) ( "-O2" ) ( "-O3" ) ( "--debug" ) ( "-O2 --no-stack-check" )
    let a an in
        "f" floats 0 spelled a an floats-out runs
        scratch l2s-in "f.sl --emit-asm -o a.asm" args a an args run
        "f" floats 1 spelled a an floats-out runs
        scratch l2s-in "f.sl --emit-asm -o b.asm" args a an args run
        "a.asm" scratch-path file_read drop "b.asm" scratch-path file_read drop assert-str=
    end
end

test "operators on floats in compile-time code"
    "f.sl" "import stdlib.sl\n" floats 0 spelled str_cat write-scratch 2drop
    scratch l2s-in "f.sl --script" args run
    out floats-out assert-contains
    "ct" "import float.sl
#hyp [*, x:float | y:float] -> [* | r:float]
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

#c-header [*] -> [*]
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

#c-body [*, body | body_len] -> [*]
# The body in a word of a program that reads the header.
word c-body
    let b bn in
        c-header
        "chk" "import float.sl
cimport \"h.h\"
struct Other field a i32 end
#mk [*] -> [* | p:Point]
word mk 8 alloc as Point end
#hue [* | c:Color] -> [* | n:int]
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
        code 0 assert=
    end
end

test "a cimport's kinds under a name"
    c-header
    "chk" "import float.sl
cimport \"h.h\" as H
#hue [* | c:H.Color] -> [* | n]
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
        "en" "import enum.sl
enum Color red green end
bits Perm r w end
variant Shape case dot case line a:int b:Color case pin f:float end
word w " b bn str_cat "\nend\nword main 0 end\n" str_cat "-O0" build
        code 0 assert=
        mn if err m mn assert-contains kinds-told 1 assert= else err "" assert-str= end
    end
end

test-each "a const without a kind stays a literal, also beside an enum's" ( "" ) ( "enum Color red green end\n" )
    let decl:str in
        "enc" "import enum.sl\nconst BITS 0x7ff0000000000000\n" decl str_cat
        "#top? [* | x:float] -> [* | yes:flag]\nword top? BITS == end\nword main 1.0 top? puti cr 0 end\n" str_cat "-O0" build
        code 0 assert= err "" assert-str=
    end
end

test "effects given by compile-time code"
    "sets" "import float.sl
kind Fd int
word set
    \"three\" \"[*] -> [* | fd:Fd]\" ct-definition-set-kinds puti cr
    \"LIMIT\" \"[*] -> [* | n:Fd]\" ct-definition-set-kinds puti cr
    \"half\" \"[* | x:float] -> [* | r:float]\" ct-definition-set-kinds puti cr
    \"half\" \"no effect\" ct-definition-set-kinds puti cr
end immediate compile-only
set
word three 3 end
const LIMIT 9
word half 0.5 * end
#num [* | n:int] -> [*]
word num drop end
#open [*, path:str, n | fd:Fd] -> [* | n]
word open 2drop 2drop 1 end
extern int area(struct Point *p, double scale)
word told
    \"open\" ct-definition-kinds puts \"area\" ct-definition-kinds puts
    \"three\" ct-definition-kinds puts \"LIMIT\" ct-definition-kinds puts
    \"none\" ct-definition-kinds nil? puti cr
end immediate compile-only
told
word main three num LIMIT num 3.0 half fputln 0 end
" "-O0" build
    err "'num' takes n:int, but gets a Fd" assert-contains
    kinds-told 2 assert=
    out "1\n1\n1\n0\n[*, path:str, n | fd:Fd] -> [* | n]\n[*, p:ptr | scale:float] -> [* | x:int]\n[*] -> [* | fd:Fd]\n[*] -> [* | x:Fd]\n1\n" assert-contains
end

#quot-body [*, body | body_len] -> [*]
# The body in a word of a program with quotations.
word quot-body
    let b bn in
        "qk" "import quot.sl
import taskgroup.sl
import threads.sl
struct Opts
    field cb ptr
    field own Quot*
end
word w 1 puti end
#apply [* | f:Quot] -> [*]
word apply drop end
#store [*, x | f:Quot] -> [*]
word store 2drop end
#raw [* | x] -> [*]
word raw drop end
#made [*] -> [* | q]
word made q( w ) end
word t " b bn str_cat "\nend\nword main 0 end\n" str_cat "-O0" build
        code 0 assert=
    end
end

test-each "what fits where a quotation or a word's address is asked"
    ( "q( w ) apply" ) ( "&w quot apply" ) ( "1 q( drop w ) curry apply" ) ( "q( w ) q( w ) compose dup apply qfree" )
    ( "&w quot dup qcall qfree" ) ( "1 q( drop w ) curry qcall" ) ( "q( w ) task_start" ) ( "3 q( w ) store" )
    ( "0 apply" ) ( "made apply" ) ( "made qcall" ) ( "&w raw" ) ( "5 raw" ) ( "&w call" ) ( "0 dup if qcall else drop end" )
    ( "&w 0 thread_spawn ignore" ) ( "Opts.size alloc let o:Opts in &w o.cb! o.cb@ call q( w ) o.cb! o.cb@ qcall q( w ) o.own! o.own@ apply end" )
    ( "1 if &w quot else q( w ) end apply" ) ( "\"w\" word_addr dup 0 != if call else drop end" )
    let b bn in
        b bn quot-body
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
    ( "1 &w curry drop" "'curry' takes q:Quot, but gets the address" ) ( "q( w ) quot drop" "'quot' takes word_ptr:WordAddr, but gets a Quot" )
    ( "&w let f:Quot in f apply end" "'f' is a Quot; a word's address is stored in it; a quotation is" )
    ( "q( w ) call" "'call' takes addr:WordAddr, but gets a Quot; it wants a word's address (`&WORD`), and qcall runs a quotation" )
    ( "9 call" "'call' takes addr:WordAddr, but gets an int" )
    ( "q( w ) 0 thread_spawn ignore" "'thread_spawn' takes fn:WordAddr, but gets a Quot" )
    ( "&w quot 0 thread_spawn ignore" "'thread_spawn' takes fn:WordAddr, but gets a Quot" )
    let b bn m mn in
        b bn quot-body
        err m mn assert-contains
        kinds-told 1 assert=
    end
end

#code-body [*, body | body_len] -> [*]
# The body in a word of a program whose words say how they call their code.
word code-body
    let b bn in
        "cg" "import quot.sl
kind Row int
struct Grid
    field cells Quot*    # [*, sb:ptr | row:Row] -> [* | sb:ptr]
    field key Quot*      # called as
                         # it says
    field other Quot*
end
# Sorts.  cmp [*, a:int |
# b:int] -> [* | order:int] says which goes first.
#sorted [* | cmp:Quot] -> [*]
word sorted drop end
#each_ [*, ... | fn:Quot] -> [*, ...]
# Calls fn [*, ..., x:int | y:int] -> [*, ...] twice.
word each_ let fn in 1 2 fn qcall 3 4 fn qcall end end
#thr [* | w:WordAddr] -> [*]
# Runs it; w [* | row:Row] -> [* | n:int].
word thr drop end
#free_ [* | f:Quot] -> [*]
# f is not told, and the f (or two f) is no effect.
word free_ drop end
#none [*] -> [*]
word none end
#nil_ [*] -> [* | n]
word nil_ 0 end
#text [* | s:ptr] -> [* | n:int]
word text drop 1 end
#same [* | r:Row] -> [* | r]
word same end
#two [*, a | b] -> [* | a]
word two drop end
word bare drop 7 end
import enum.sl
enum Side left right end
#side [*, r:Row | s:Side] -> [* | n:int]
word side 2drop 1 end
#with_side [*, a:int | s:Side] -> [* | n:int]
word with_side 2drop 1 end
#t [*, n:int | g:Grid] -> [*]
word t let n g:Grid in " b bn str_cat " end end
word main 0 0 t 0 end
" str_cat "-O0 --no-artifact" build
        code 0 assert=
    end
end

test-each "code that fits what the word calls it as"
    ( "q( - ) sorted q( drop drop 0 ) sorted q( 2drop 1 ) sorted &two quot sorted" )
    ( "q( + drop ) each_ 0 q( + + ) each_ drop 0 0 q( let x y in swap x + swap y + end ) each_ 2drop" )
    ( "&bare thr &same drop" )
    ( "q( with_side ) sorted &with_side quot sorted &side quot sorted" )
    ( "5 q( + + ) curry sorted n q( drop drop drop 1 ) curry sorted q( n | - n @ + ) sorted" )
    ( "q( 1 2 3 ) free_ q( ) free_" )
    ( "q( drop ) g.cells! q( n | drop ) g.cells! q( nip ) q( swap ) compose drop q( 1 2 ) g.key! q( 1 2 ) g.other!" )
    ( "0 sorted 0 g.cells! g.cells@ sorted" )
    ( "n if q( - ) else q( + ) end sorted" )
    ( "q( n | n @ if drop else nip end ) sorted q( dup if + ret end 2drop 0 ) sorted" )
    let b bn in
        b bn code-body
        err "" assert-str=
    end
end

test-each "code that does not fit it"
    ( "q( drop drop ) sorted" "stack-effect" "the quotation takes 2 cells and leaves 0, but 'sorted' calls its `cmp` as [*, a:int | b:int] -> [* | order:int] (cg.sl:10)" )
    ( "n q( drop ) curry sorted" "stack-effect" "the quotation takes 2 cells and leaves 2," )
    ( "q( ) sorted" "stack-effect" "the quotation takes 2 cells and leaves 2, but 'sorted' calls" )
    ( "q( + + ) sorted" "stack-effect" "the quotation takes 3 cells and leaves 1, but 'sorted' calls" )
    ( "&two quot 1 drop sorted &none quot sorted" "stack-effect" "'none' takes 0 cells and leaves 0, but 'sorted' calls" )
    ( "5 q( - ) curry sorted" "stack-effect" "the quotation takes 2 cells and leaves 2, but 'sorted' calls" )
    ( "q( n | drop drop ) sorted" "stack-effect" "the quotation takes 2 cells and leaves 0, but 'sorted' calls" )
    ( "q( drop ) each_" "stack-effect" "the quotation takes 2 cells and leaves 1, but 'each_' calls its `fn` as [*, ..., x:int | y:int] -> [*, ...] (cg.sl:15)" )
    ( "&nil_ thr" "stack-effect" "'nil_' takes 0 cells and leaves 1, but 'thr' calls its `w` as [* | row:Row] -> [* | n:int] (cg.sl:18)" )
    ( "q( ) g.cells!" "stack-effect" "the quotation takes 2 cells and leaves 2, but the field `cells` of Grid is called as [*, sb:ptr | row:Row] -> [* | sb:ptr] (cg.sl:5)" )
    ( "&text thr" "kinds" "'text' takes s:ptr, but gets a Row: 'thr' calls its `w` as [* | row:Row] -> [* | n:int] (cg.sl:18)" )
    ( "&same thr" "kinds" "'same' leaves r (a Row), but an int is asked: 'thr' calls its `w` as" )
    ( "q( text + ) g.cells!" "kinds" "'text' takes s:ptr, but gets a Row" )
    let b bn k kn m mn in
        b bn code-body
        err "warning[warning-" k kn str_cat "]: " str_cat m mn str_cat assert-contains
        kinds-told k kn "kinds" streq assert=
    end
end

test "where the warning about code points to"
    "q( - ) sorted q( drop drop ) sorted" code-body
    err "let n g:Grid in q( - ) sorted q( drop drop ) sorted end end\n" assert-contains
    err "|                                      ^^\n" assert-contains
end

test-each "an effect that cannot be read"
    ( "#w [* | f:Quot] -> [*]\n# Calls f [*, a -> [*] twice.\nword w drop end" "the comment names 'f' and then no effect: after the name of what is called stand its cells, `f [*, a | b] -> [* | c]`" "4:11" )
    ( "#w [* | f:Quot] -> [*]\n# Calls f [*, ... a | b] -> [*, ...] twice.\nword w drop end" "the comment names 'f' and then no effect" "4:11" )
    ( "struct S\nfield f Quot*  # [*, a] - [* | b]\nend\nword w q( ) S.size alloc as S let s:S in s.f! end end" "the comment of the field starts with a bracket and is no effect" "4:18" )
    ( "#w [* | f:Quot] -> [*]\n# Calls it, or f [*, a | b] -> [* | c] || [* | a] -> [* | c].\nword w drop end" "" "" )
    ( "#w [* | f:Quot] -> [*]\n# Calls it with a [*, a -> thing, f being [ and ].\nword w drop end" "" "" )
    let s sn m mn p pn in
        "un" "import quot.sl\n" s sn str_cat "\nword main 0 end\n" str_cat
        "-O0 --no-artifact" build
        code 0 assert=
        mn 0 == if err "" assert-str= ret end
        err "warning[warning-kinds]: " m mn str_cat assert-contains
        err "un.sl:" p pn str_cat "\n" str_cat assert-contains
    end
end

test-each "a warning says where a store sets a local and not the word of its name"
    ( "#w [* | to:ptr] -> [*]\nword w let to in 0 let cell in to 65 cell! end end end" "leaves it (line 3: `cell!` sets the local `cell` here)\n" )
    ( "#w [* | to:ptr] -> [*]\nword w let to in 0 let cell in 1 cell! cell \"a\" drop + 1.0 + drop end to drop end end" "    | = note: line 3: `cell!` sets the local `cell` here\n" )
    ( "#w [* | to:ptr] -> [*]\nword w let to in 0 let d in to 65 d! end end end" "its net effect is +0; line 3 leaves it\n" )
    ( "#w [* | to:ptr] -> [*]\nword w let to in 0 let cell in 1 cell! end end end" "" )
    let s sn m mn in
        "hs" s sn "\nword main 0 end\n" str_cat "-O0 --no-artifact -W no-local-hides-word" build
        code 0 assert=
        mn 0 == if err "" assert-str= ret end
        err m mn assert-contains
    end
end

# ---- Address 0, division by 0, swapped stores and texts

#small-program [*, body | body_len] -> [*]
# A word f with the body, n:int, x and a global gh; built.
word small-program
    let b bn in
        "z" "import gvars.sl
import mem.sl
struct P field a int field next P* end
const NUL 0
global gh
#text-left [* | n:int] -> [*]
word text-left drop end
#f [*, x | n:int] -> [*]
word f let x n in " b bn str_cat " end end
word main 0 end
" str_cat "-O0 --no-artifact --diagnostics-format json" build
        code 0 assert=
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
    ( "n 0 / drop" "divide-by-zero" "'/' divides by 0: the program stops there (`0 as int` is not checked)" )
    ( "n NUL % drop" "divide-by-zero" "'%' divides by 0" )
    ( "n 0 u/ drop" "divide-by-zero" "'u/' divides by 0" )
    let b bn k kn m mn in
        b bn small-program
        err "\"warning-" k kn str_cat "\"" str_cat assert-contains
        err m mn assert-contains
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
    let b bn in
        b bn small-program
        err "warning-address-zero" assert-not-contains
        err "warning-divide-by-zero" assert-not-contains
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
    ( "let a in a puti end 0" "word 'main' takes 1 cell that nothing has put there (line 2): the stack is empty when the program starts" )
    ( "with a b in end 0" "word 'main' takes 2 cells that nothing has put there" )
    ( "for i in end 0" "word 'main' takes 1 cell" )
    ( "drop 0" "in 'main': 'drop' needs 1 value, but only 0 on the stack" )
    ( "1 let a in a puti end 0" "" )
    let b bn m mn in
        "m" "word main " b bn str_cat " end\n" str_cat "-O0 --no-artifact" build
        code 0 assert=
        mn 0 == if err "" assert-str= ret end
        err m mn assert-contains
        err "\n" split strlist_len 2 assert=
    end
end

test-each "where a cell that is too many was left"
    ( "#w [*] -> [*]\nword w\n  1 puti\n  3 dup\n  puti\nend" "its net effect is +1; line 6 leaves it\n" )
    ( "#w [*] -> [*]\nword w\n  1 puti\n  argc\n  cr\nend" "its net effect is +1; `argc` at line 6 leaves it\n" )
    ( "#w [*] -> [*]\nword w\n  1 2\n cr\nend" "its net effect is +2; line 5 leaves the first of them\n" )
    ( "#w [* | n] -> [*]\nword w\n  if 1 else 2 end\nend" "its net effect is +0\n" )
    ( "#w [* | n:int] -> [*]\nword w\n  for i in\n i dup\n puti\n end\nend" " (line 6 leaves it), so what the word leaves" )
    ( "word w\n  q( puti\n 7\n cr ) each_\nend" "the quotation takes 1 cell and leaves 1 (from line 5), but 'each_'" )
    let s sn m mn in
        "lf" "import quot.sl\n" s sn str_cat "\nword main 0 end\n#each_ [* | f:Quot] -> [*]\n# Calls f [* | n:int] -> [*].\nword each_ drop end\n" str_cat
        "-O0 --no-artifact" build
        err m mn assert-contains
    end
end

test "q( is the quotation where a local is called q"
    "qq" "import quot.sl\nword f let q in q( 1 + ) let r in q r qcall end end end\nword main 2 f puti 0 end\n" "" "3" runs
end
