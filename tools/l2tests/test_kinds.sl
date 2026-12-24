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
    \"abc\" as str 3 show
    3 as Fd \"hi\" fd-puts
    \"xyz\" 4 as Fd 5
    let s:Span n:Fd p:Point in
        s puts s.len puti s.ptr c@ puti n puti p puti cr
        \"q\" s! s puts 8 n! n puti cr
    end
    both let sp:str fd in sp puts fd puti cr end
    path let p:Path in p puts end
    0
end
"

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
Fd distinct int 1 -
Span tuple Span 2 ptr,int
Both tuple Both 3 ptr,int,Fd
Point pointer ptr 1 -
CP pointer ptr 1 -
Origin pointer Point 1 -
Path tuple Path 2 ptr,int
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
    err "'d'" assert-not-contains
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
word take puti puts end
#pub [* | p:Pt] -> [*]
word pub two let p:Pt l:Loc in l puti puti p puti end end
" write-scratch 2drop
    "as" "import ./m.sl as M
kind Loc int
word main 7 as Loc drop \"x\" as M.Span 5 as M.Fd M.take 6 M.pub cr 0 end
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
word pair Color.green 3 end
word main
    pair let p:Pair in p puti puti end
    Color.red Perm.w let c:Color p:Perm in c Color.name puts p Perm.name puts end
    Color.green 0 Shape.line let s:Shape in
        s match [Shape.dot] => 0 puti [Shape.line a b] => a puti b puti end cr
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
    "kind Z (int int int)\nword m let q:Z in end end" "a local holds one or two cells; a Z takes 3" fails
end
