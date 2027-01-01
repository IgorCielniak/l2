# Language features of l2s, in the compiler
# under test: struct fields of a size or a type (their
# @ and ! read and write that width, a field of another width has an
# address word), and the warning on a word made compile-only by a
# compile-only word it calls (-W implicit-compile-only), with the place
# of a compile-only word an immediate word emitted; :asm words that declare
# their operands.
#
#   selfhost/l2s tools/l2tests/test_language.sl -o build/l2tests/test_language
#   build/l2tests/test_language

import ./support.sl


# Writes the source to NAME.sl in the scratch directory and compiles it
# there with the arguments (split at spaces) and --no-cache: code, out
# and err are the compiler's.
[*, name:ptr, name_len:int, src:ptr, src_len:int, args:ptr | args_len:int] -> [*]
word build
    let n nn s sn a an in
        n nn ".sl" str_cat s sn write-scratch
        let p pn in
            scratch l2s-in p pn cmd_arg a an args "--no-cache" cmd_arg run
        end
    end
end

# Runs the program NAME of the scratch directory: code, out and err are
# its.
[*, name:ptr | name_len:int] -> [*]
word exe
    scratch-path scratch 2swap _sup_command run
end

# How many lines of the text contain the part.
[*, text:ptr, text_len:int, part:ptr | part_len:int] -> [* | n:int]
word count-lines-with
    let t tn p pn in
        t tn lines
        let sl in
            0
            sl strlist_len for
                sl sl strlist_len r@ - strlist_get p pn contains? if 1 + end
            end
        end
    end
end

# The implicit compile-only warnings in the last run's stderr.
[*] -> [* | n:int]
word warn-count err "warning[warning-implicit-compile-only]" count-lines-with end

# ---------------------------------------------------------------------------
#  Struct fields of a size or a type
# ---------------------------------------------------------------------------

# A struct with a field of each width and type: each written with a value
# wider than it and read back (zero-extended, sign-extended, an f32 as a
# double), the sizes and offsets, and the address words of the fields of
# another width.
[*] -> [*, addr:ptr | len:int]
word widths-prog
    "import stdlib.sl
import float.sl

struct S
  field a 1
  field b 2
  field c 4
  field d
  field e i8
  field f u8
  field g i16
  field h u16
  field i i32
  field j u32
  field k i64
  field l u64
  field m ptr
  field n f32
  field o f64
  field p 3
  field q 16
end

[* | n:int] -> [*]
word show 32 putc puti end

word main
  S.size puti cr
  S.p.offset puti S.q.offset show S.p.size show S.q.size show S.n.size show S.e.size show cr
  S.size alloc
  let s in
    s S.size 255 memset
    s 0x1ff S.a! s S.a@ puti
    s 0x1ffff S.b! s S.b@ show
    s 0x1ffffffff S.c! s S.c@ show
    s -5 S.d! s S.d@ show cr
    s -1 S.e! s S.e@ puti
    s 200 S.e! s S.e@ show
    s -1 S.f! s S.f@ show
    s -2 S.g! s S.g@ show
    s 65535 S.h! s S.h@ show
    s -3 S.i! s S.i@ show
    s 0xffffffff S.i! s S.i@ show
    s -1 S.j! s S.j@ show cr
    s -7 S.k! s S.k@ puti
    s -7 S.l! s S.l@ show
    s s S.m! s S.m@ s == show cr
    s 1 int>float 4 int>float f/ S.n! s S.n@ 1000 int>float f* float>int puti
    s 3 int>float S.o! s S.o@ float>int show cr
    s S.p.addr s - puti s S.q.addr s - show cr
    s S.size free
  end
  0
end
"
end

[*] -> [*, addr:ptr | len:int]
word widths-out
    "84
65 68 3 16 4 1
255 65535 4294967295 -5
-1 -56 255 -2 65535 -3 -1 4294967295
-7 -7 1
250 3
65 68
"
end

# The program built at the -O level and run: it prints what is expected.
[*, name:ptr, name_len:int, src:ptr, src_len:int, expected:ptr, expected_len:int, level:ptr | level_len:int] -> [*]
word run-at
    let n nn s sn e en l ln in
        n nn s sn "-o " n nn str_cat " " str_cat l ln str_cat build
        code 0 assert=
        n nn exe
        code 0 assert=
        out e en assert-str=
    end
end

test "a struct field's @ and ! read and write its width or type"
    "widths" widths-prog widths-out "-O0" run-at
    "widths" widths-prog widths-out "-O1" run-at
    "widths" widths-prog widths-out "-O2" run-at
    "widths" widths-prog widths-out "-O3" run-at
end

# Each field written at the end of a page whose next page is not
# accessible (a write past the field faults), the 16 bytes before the
# struct and the field's neighbours before it checked unchanged; the
# field read back; a 3-byte field reached through its address word.
[*] -> [*, addr:ptr | len:int]
word bounds-prog
    "import stdlib.sl
import float.sl

struct T
  field a u8
  field b i16
  field c u32
  field d
  field e i8
  field f 3
  field g f32
  field h 1
  field i 2
  field j 4
  field k u16
  field l i32
end

# The struct's address that puts the field (off, size) at the end of the
# page at base, the bytes before the field's end (and 16 more) 0xaa.
[*, base:any, off:any | size:any] -> [* | p:any]
word place
  let base off size in
    base 4096 + off - size -
    dup 16 - off 16 + size + 0xaa memset
  end
end

# The bytes from p - 16 to the field's start that are not 0xaa.
[*, p:any, off:any | size:any] -> [* | n:int]
word outside
  let p off size in
    0
    off 16 + for
      p off + r@ - u8@ 0xaa != if 1 + end
    end
  end
end

[*, p:any, off:any, size:any | value:any] -> [*]
word show puti 32 putc outside puti cr end

word main
  8192 alloc
  let base in
    base 4096 + 4096 0 3 10 syscall puti cr
    base T.a.offset T.a.size place
    let p in p 0x1ff T.a! p T.a.offset T.a.size p T.a@ show end
    base T.b.offset T.b.size place
    let p in p 0x18000 T.b! p T.b.offset T.b.size p T.b@ show end
    base T.c.offset T.c.size place
    let p in p -1 T.c! p T.c.offset T.c.size p T.c@ show end
    base T.d.offset T.d.size place
    let p in p -2 T.d! p T.d.offset T.d.size p T.d@ show end
    base T.e.offset T.e.size place
    let p in p 0x180 T.e! p T.e.offset T.e.size p T.e@ show end
    base T.g.offset T.g.size place
    let p in p 3 int>float 2 int>float f/ T.g! p T.g.offset T.g.size p T.g@ 4 int>float f* float>int show end
    base T.h.offset T.h.size place
    let p in p 0x1ff T.h! p T.h.offset T.h.size p T.h@ show end
    base T.i.offset T.i.size place
    let p in p -1 T.i! p T.i.offset T.i.size p T.i@ show end
    base T.j.offset T.j.size place
    let p in p -1 T.j! p T.j.offset T.j.size p T.j@ show end
    base T.k.offset T.k.size place
    let p in p -1 T.k! p T.k.offset T.k.size p T.k@ show end
    base T.l.offset T.l.size place
    let p in p 0x80000000 T.l! p T.l.offset T.l.size p T.l@ show end
    base T.f.offset T.f.size place
    let p in
      p T.f.addr p - puti 32 putc
      p T.f.addr 3 0 memset
      p T.f.offset T.f.size p T.f.addr u8@ p T.f.addr 2 + u8@ + show
    end
    T.size puti cr
    base 8192 free
  end
  0
end
"
end

[*] -> [*, addr:ptr | len:int]
word bounds-out
    "0
255 0
-32768 0
4294967295 0
-2 0
-128 0
6 0
255 0
65535 0
4294967295 0
65535 0
-2147483648 0
16 0 0
36
"
end

test "a field's store writes its width only, its neighbours kept"
    "bounds" bounds-prog bounds-out "-O0" run-at
    "bounds" bounds-prog bounds-out "-O1" run-at
    "bounds" bounds-prog bounds-out "-O2" run-at
    "bounds" bounds-prog bounds-out "-O3" run-at
end

test "a field of another width has its address word, not @ or !"
    "odd" "import stdlib.sl
struct P
  field x 3
end
word main 0 P.x@ drop 0 end
" "-o odd" build
    code 1 assert=
    err "error[emission-unknown-word]: unknown word 'P.x@'" assert-contains
    err "help: the field 'P.x' has no @ or ! (its width is not 1, 2, 4 or 8 bytes): 'P.x.addr' is its address" assert-contains
    "odd" "import stdlib.sl
struct P
  field x 3
end
word main 7 9 P.x! 0 end
" "-o odd" build
    code 1 assert=
    err "unknown word 'P.x!'" assert-contains
    err "'P.x.addr' is its address" assert-contains
    "odd" "import stdlib.sl
struct P
  field w
  field x 3
  field y 0
end
word main 100 as P P.x.addr as int puti cr 100 as P P.y.addr as int puti cr P.size puti cr 0 end
" "-o odd" build
    code 0 assert=
    "odd" exe
    out "108\n111\n11\n" assert-str=
end

test "a field's width is a number of bytes or a type"
    "badtype" "import stdlib.sl
struct P
  field x u17
end
word main 0 end
" "-o badtype" build
    code 1 assert=
    err "error[parser-struct-invalid]: invalid type 'u17' of the field 'x' in struct 'P': a number of bytes, a type (i8 u8 i16 u16 i32 u32 i64 u64 ptr f32 f64), a struct, NAME* or a kind" assert-contains
    # (a struct in a definition: its own error, the field's type read)
    "badtype" "import stdlib.sl
word w
  struct P field x u16 field y f32 end
end
word main 0 end
" "-o badtype" build
    code 1 assert=
    err "error[parser-nested-definition]: 'struct' inside the definition of 'w'" assert-contains
    err "parser-struct-invalid" assert-not-contains
end

# A program using two fields of the types given.
[*, field-type:ptr, field-type_len:int, field-type2:ptr | field-type2_len:int] -> [*, addr:ptr | len:int]
word eight-prog
    let a an b bn in
        "import stdlib.sl
struct P
  field x " a an str_cat "
  field y " str_cat b bn str_cat "
end
word main 16 alloc dup 5 P.x! dup 6 as any P.y! dup P.x@ as any over P.y@ as any + as int puti cr 16 free 0 end
" str_cat
    end
end

test "8-byte types are 8-byte fields, compiled the same"
    "eight" "8" "8" eight-prog "--emit-asm -o eight8.asm" build
    code 0 assert=
    "eight" "i64" "ptr" eight-prog "--emit-asm -o eighti.asm" build
    code 0 assert=
    "eight" "u64" "f64" eight-prog "--emit-asm -o eightu.asm" build
    code 0 assert=
    "eight8.asm" read-scratch "eighti.asm" read-scratch assert-str=
    "eight8.asm" read-scratch "eightu.asm" read-scratch assert-str=
    "eight" "i64" "f64" eight-prog "-o eight" build
    code 0 assert=
    "eight" exe
    out "11\n" assert-str=
end

# ---------------------------------------------------------------------------
#  -W implicit-compile-only
# ---------------------------------------------------------------------------

# Words made compile-only by what they call (a declared compile-only
# word, a word made so, a compile-time built-in) that the program does
# not reach, next to words that are not reported: marked compile-only,
# immediate or runtime-only, a macro, one using an immediate word that
# emits runtime code.
[*] -> [*, addr:ptr | len:int]
word ico-prog
    "import stdlib.sl

word ctw 1 end
compile-only

word b ctw drop end
word c b end
word lst list-new drop end
word marked ctw drop end
compile-only
word marked2 ctw drop end compile-only
word imm ctw drop end
immediate compile-only
word imm2 ctw drop end
immediate
macro mac 0 ctw ;
word twice `2 *` emit end
immediate compile-only
word uses-imm 3 twice drop end
word rto ctw drop end runtime-only

word main 21 twice puti cr 0 end
"
end

test "a word made compile-only by what it calls is reported"
    "ico" ico-prog "-o ico" build
    code 0 assert=
    warn-count 3 assert=
    err "warning[warning-implicit-compile-only]: word 'b' is compile-only only because it calls 'ctw', which is compile-time only" assert-contains
    err "ico.sl:6:8" assert-contains
    err "help: mark 'b' compile-only, or remove the call" assert-contains
    err "word 'c' is compile-only only because it calls 'b', which is compile-time only" assert-contains
    err "ico.sl:7:8" assert-contains
    err "word 'lst' is compile-only only because it calls 'list-new', which is compile-time only" assert-contains
    err "ico.sl:8:10" assert-contains
    err "'marked" assert-not-contains
    err "'imm" assert-not-contains
    err "'uses-imm'" assert-not-contains
    err "'rto'" assert-not-contains
    err "3 warning(s) emitted" assert-contains
    "ico" exe
    out "42\n" assert-str=
end

test "-W no-implicit-compile-only turns the warning off, --Werror makes it an error"
    "ico" ico-prog "-W no-implicit-compile-only -o ico" build
    code 0 assert=
    err "warning" assert-not-contains
    "ico" ico-prog "-Wno-implicit-compile-only -W implicit-compile-only -o ico" build
    code 0 assert=
    warn-count 3 assert=
    "ico" ico-prog "-W no-all -o ico" build
    code 0 assert=
    warn-count 0 assert=
    "ico" ico-prog "--Werror -o ico" build
    code 1 assert=
    err "error[warning-implicit-compile-only]: word 'b' is compile-only only because it calls 'ctw'" assert-contains
end

test "the warning in JSON and --explain"
    "ico" ico-prog "--diagnostics-format json -o ico" build
    code 0 assert=
    err "\"code\":\"warning-implicit-compile-only\"" count-lines-with 3 assert=
    l2s "--explain" cmd_arg "warning-implicit-compile-only" cmd_arg run
    code 0 assert=
    out "kind: warning, on by default (-W no-implicit-compile-only turns it off)" assert-contains
end

# A word using an immediate word that emits a compile-only word's call,
# and one using an immediate word whose text runs another that does; main
# calls the first when main-calls is 1.
[* | main-calls:int] -> [*, addr:ptr | len:int]
word emit-prog
    let m in
        "import stdlib.sl
import lang/meta.sl

word ctw 1 end
compile-only
word emits-ct \"ctw\" meta-inject-lexeme end
immediate compile-only
word outer \"emits-ct\" meta-inject-lexeme end
immediate compile-only

word b emits-ct drop end
word d    outer drop end
word main " m if "b " str_cat end "0 end
" str_cat
    end
end

test "a compile-only word an immediate word emits: reported at the immediate word"
    "emit" 0 emit-prog "-o emit" build
    code 0 assert=
    warn-count 2 assert=
    err "word 'b' is compile-only only because it calls 'ctw', which is compile-time only\n  --> " assert-contains
    err "emit.sl:11:8\n" assert-contains
    err "  11 | word b emits-ct drop end\n     |        ^^^^^^^^\n" assert-contains
    err "note: the call of 'ctw' is emitted by the immediate word 'emits-ct'\n" assert-contains
    err "emit.sl:12:11\n" assert-contains
    err "note: the call of 'ctw' is emitted by the immediate word 'emits-ct', which the immediate word 'outer' emitted" assert-contains
end

test "the error of a compile-only word an immediate word emits is at the immediate word"
    "emit" 1 emit-prog "-o emit" build
    code 1 assert=
    # (b is reached: its use of ctw is the error, not a warning; d is not)
    warn-count 1 assert=
    err "error[emission-compile-only-word]: word 'ctw' is compile-time only and cannot be used at runtime\n  --> " assert-contains
    err "emit.sl:11:8\n     |\n  11 | word b emits-ct drop end\n     |        ^^^^^^^^\n     | = note: compile-time-only words cannot be emitted into runtime code\n     | = note: the call of 'ctw' is emitted by the immediate word 'emits-ct'\n     | = note: while emitting 'b'\n" assert-contains
end

test "a word the program reaches is not reported: its use is the error"
    "reach" "import stdlib.sl
word ctw 1 end
compile-only
word helper ctw end
word main helper drop 0 end
" "-o reach" build
    code 1 assert=
    warn-count 0 assert=
    err "error[emission-compile-only-word]: word 'ctw' is compile-time only" assert-contains
end

# ---------------------------------------------------------------------------
#  let blocks
# ---------------------------------------------------------------------------

# let blocks: names pushing their values, NAME! setting them, kinds
# recorded, a str's two cells, nesting with other blocks and loops (their
# index and names seen inside), ret, break and ?ret out of them.
[*] -> [*, addr:ptr | len:int]
word let-prog
    "import stdlib.sl
word show 32 putc puti end
word arith let a b in a b + a * puti a b - show cr end end
word store 5 let n in 1 n+! n 10 * n! n puti cr end end
type Point int
word kinds 3 4 let p:Point n:int in p n * puti cr end end
word strs
    \"hello\" 42
    let s:str n in
        s puts s.len show n show cr
        \"bye\" s! s.ptr s.len puts s.len show cr
        -1 s.len+! s puts
    end
end
word nest
    7 let a in
        8 let b in
            a b + puti
            9 a! a b * show
            100 let a in a b + show end
            a show cr
        end
    end
end
word loops
    10 let base in
        3 for row in
            row let r in
                2 for
                    0 loop-index r * base + show
                    1 base+!
                end
            end
            row show
        end
    end
    cr
end
word early let a in a 3 > if a 100 + ret end a end end
word leave
    0 let acc in
        10 for i in
            i let x in x 5 == if break end x acc+! end
        end
        acc puti cr
    end
end
[* | a:int] -> [* | any]
word qret let a in a checked ?ret 1 + end end
word main
    3 4 arith store kinds strs nest loops
    2 early puti 9 early show cr
    leave
    5 qret puti -5 qret show cr
    1 2 3 let x y z in z y x end puti puti puti cr
    0
end
"
end

[*] -> [*, addr:ptr | len:int]
word let-out
    "21 -1
60
12
hello
 5 42
bye
 3
by
15 72 108 9
 10 11 0 12 14 1 14 17 2
2 109
10
6 -5
123
"
end

test "let: names push their values, NAME! sets them, a str is two cells"
    "lets" let-prog let-out "-O0" run-at
    "lets" let-prog let-out "-O1" run-at
    "lets" let-prog let-out "-O2" run-at
    "lets" let-prog let-out "-O3" run-at
end

test "let in compile-time code"
    "ctlet" "import stdlib.sl
word ctf let a b in a b + a * end end compile-only
word ctg
    100 200 5
    let s:str n:int in
        s.len n+!
        n
        1 2 s! s.len + s + +
        7 let w in w let v in v w * + end end
    end
end compile-only
word ctl 0 let acc in 4 for i in i acc+! end acc end end compile-only
word cv1 \"literal\" 3 4 ctf ct-op-emit end immediate compile-only
word cv2 \"literal\" ctg ct-op-emit end immediate compile-only
word cv3 \"literal\" ctl ct-op-emit end immediate compile-only
word main cv1 puti cr cv2 puti cr cv3 puti cr 0 end
" "-o ctlet" build
    code 0 assert=
    "ctlet" exe
    out "21\n259\n6\n" assert-str=
end

test "NAME+! in compile-time code"
    "ctadd" "import stdlib.sl
import float.sl
import lang/gvars.sl
struct P field x i32 field f f32 field n int end
word cta let a b in a b+! b dup a+! a * end end compile-only
word ctl 0 let acc in 4 for i in i acc+! end -1 acc+! acc end end compile-only
word cts 10 20 let s:str in 1 s.ptr+! -2 s.len+! s * end end compile-only
word ctp
    P.size alloc as P let p:P in
        5 p.x! -8 p.x+! 1.5 p.f! 1.0 p.f+! 40 p.n! 2 p.n+!
        p.x@ p.n@ + p.f@ float>int +
        p P.size free
    end
end compile-only
word cv1 \"literal\" 3 4 cta ct-op-emit end immediate compile-only
word cv2 \"literal\" ctl ct-op-emit end immediate compile-only
word cv3 \"literal\" ctp ct-op-emit end immediate compile-only
word cv4 \"literal\" cts ct-op-emit end immediate compile-only
word main cv1 puti cr cv2 puti cr cv3 puti cr cv4 puti cr 0 end
" "-o ctadd" build
    code 0 assert=
    "ctadd" exe
    out "70\n5\n41\n198\n" assert-str=
end

# The assembly of a program with the word of that body.
[*, body:ptr, len:int, opt:ptr | len:int] -> [*, asm:ptr | len:int]
word add-asm
    let b bn o on in
        "same" "import stdlib.sl
import float.sl
struct P field x i32 field f f32 field n int end
word w let p:P n in " b bn str_cat " end end
word main P.size alloc as P 5 w 0 end
" str_cat "--no-dce --emit-asm -o same.asm " o on str_cat build
        code 0 assert=
        "same.asm" read-scratch
    end
end

test-each "NAME+! is the code of NAME, + and NAME!, and NAME-! that with -" ( "-O0" ) ( "-O1" ) ( "-O2" ) ( "-O3" )
    let o on in
        "3 n+! n puti 7 p.n+!" o on add-asm "n 3 + n! n puti p.n@ 7 + p.n!" o on add-asm assert-str=
        "n p.x+! 2.0 p.f+!" o on add-asm "n p.x@ + p.x! 2.0 p.f@ + p.f!" o on add-asm assert-str=
        "3 n-! n puti 7 p.n-!" o on add-asm "n 3 - n! n puti p.n@ 7 - p.n!" o on add-asm assert-str=
        # (code before the name: -O3 has it as `n CODE + n!`, the others name
        # their registers otherwise)
        o on "-O3" streq if
            "p.x@ 2 * n+! n puti n p.n+!" o on add-asm "n p.x@ 2 * + n! n puti p.n@ n + p.n!" o on add-asm assert-str=
            "p.x@ 2 * n-! n puti n p.n-!" o on add-asm "n p.x@ 2 * - n! n puti p.n@ n - p.n!" o on add-asm assert-str=
        end
    end
end

# The program does not compile: its error is the message.
[*, src:ptr, src_len:int, message:ptr | message_len:int] -> [*]
word let-error
    let s sn m mn in
        "bad" "import stdlib.sl\n" s sn str_cat "\nword main w 0 end\n" str_cat "-o bad" build
        code 1 assert=
        err m mn assert-contains
    end
end

test "let's errors"
    "bad" "import stdlib.sl\nword w 1 let a" "-o bad" build
    code 1 assert=
    err "error[parser-let-invalid]: 'let' without 'in'" assert-contains
    "word w let in end" "error[parser-let-invalid]: 'let' without names" let-error
    "word w 1 let 9x in end end" "error[parser-let-invalid]: invalid variable name in 'let'" let-error
    "word w 1 2 let a a in end end" "error[parser-let-invalid]: duplicate variable name in 'let'" let-error
    "word w 1 2 let a b: in end end" "error[parser-let-invalid]: a 'let' name's kind is missing" let-error
    "word w 1 let a: in end end" "error[parser-let-invalid]: a 'let' name's kind is missing" let-error
    "word w 1 let end in end end" "error[parser-let-invalid]: invalid variable name in 'let'" let-error
    # (NAME! only inside the block)
    "word w 1 let a in end 2 a! end" "unknown word 'a!'" let-error
    "word w 1 let a in end 2 a+! end" "unknown word 'a+!'" let-error
    "word w \"a\" let s:str in 1 s+! end end"
    "error[parser-let-invalid]: a local of two cells takes no '+!': add to its cells, 's.ptr+!' and 's.len+!'" let-error
    "word w \"a\" let s:str in 1 s+! end end compile-only" "a local of two cells takes no '+!'" let-error
    # (a field of a name without a type, which holds another struct later)
    "struct A field x int end struct B field y int field x int end [*, a:A | b:B] -> [*] word w let a b:B in a let q in 2 for q.x@ drop b q! end end end end"
    "error[parser-let-invalid]: 'q' holds a A where a field of it is named, and may hold another here: write `let q:A`" let-error
    "struct A field x int end [* | a:ptr] -> [*] word w let a in a.x@ drop end end" "unknown word 'a.x@'" let-error
    # (at the name)
    "word w 1 2 let a a in end end" "bad.sl:2:18" let-error
    # (an address: of a cell the name has for itself, and only in the block)
    "word w \"a\" let s:str in &s drop end end"
    "error[parser-let-invalid]: a local of two cells has no address of its own: &s.ptr and &s.len are its cells'" let-error
    "word w 3 for i in &i drop end end" "error[parser-loop-index-invalid]: a for loop's index has no address" let-error
    "word w 3 for i in &i drop end end immediate" "error[parser-loop-index-invalid]: a for loop's index has no address" let-error
    "word w 1 let a in end &a drop end" "unknown word 'a'" let-error
end

# ---- defer blocks -----------------------------------------------------------

# defer in each scope (a word's body, a let block, a for and a while loop's
# body), left by its end, ret, ?ret, break and continue, and inside an if.
[*] -> [*, addr:ptr | len:int]
word defer-prog
    "import stdlib.sl
word a
    \"start\" puts
    defer \"a-1\" puts end
    defer \"a-2\" puts end
    \"body\" puts
end
word b
    defer \"b-end\" puts end
    dup 0 < if drop \"neg\" puts ret end
    \"pos\" puts drop
end
word c
    3 for
        defer \"iter-end\" puts end
        r@ puti cr
    end
    5 0 let n i in
        while i n < do
            defer \"w\" puts end
            i 2 == if 1 i+! continue end
            i 3 == if break end
            i puti cr
            1 i+!
        end
    end
end
word d
    defer \"d-outer\" puts end
    7 let x in
        defer \"d-let \" write_buf x puti cr end
        x 7 == if ret end
        \"unreached\" puts
    end
end
word e
    defer \"e-always\" puts end
    dup if defer \"e-cond\" puts end end
    drop \"e-body\" puts
end
word main a -1 b 1 b c d 1 e 0 e 0 end
"
end

# A throw leaving scopes with defers: those that ran run, the latest first.
[*] -> [*, addr:ptr | len:int]
word defer-throw-prog
    "import stdlib.sl
import except.sl
word risky dup 3 == if \"boom\" throw_msg end end
word inner
    defer \"inner-a\" puts end
    risky
    defer \"inner-b\" puts end
    \"inner-done\" puts
end
word outer
    5 let k in
        defer \"outer-let \" write_buf k puti cr end
        5 for i in
            defer \"iter \" write_buf i puti cr end
            i inner drop
        end
    end
end
word main
    try outer catch err_msg puts end
    \"after\" puts
    try 1 inner drop \"ok1\" puts finally \"fin\" puts end
    0
end
"
end

test "defer: the latest first at each way out of its scope"
    "defers" defer-prog "start
body
a-2
a-1
neg
b-end
pos
b-end
3
iter-end
2
iter-end
1
iter-end
0
w
1
w
w
w
d-let 7
d-outer
e-body
e-cond
e-always
e-body
e-always
" "-O0" run-at
    "defers" defer-prog "start
body
a-2
a-1
neg
b-end
pos
b-end
3
iter-end
2
iter-end
1
iter-end
0
w
1
w
w
w
d-let 7
d-outer
e-body
e-cond
e-always
e-body
e-always
" "-O2" run-at
    "defers" defer-prog "start
body
a-2
a-1
neg
b-end
pos
b-end
3
iter-end
2
iter-end
1
iter-end
0
w
1
w
w
w
d-let 7
d-outer
e-body
e-cond
e-always
e-body
e-always
" "-O3" run-at
end

test "defer: a throw runs the defers of the scopes it leaves"
    "dthrow" defer-throw-prog "inner-done
inner-b
inner-a
iter 0
inner-done
inner-b
inner-a
iter 1
inner-done
inner-b
inner-a
iter 2
inner-a
iter 3
outer-let 5
boom
after
inner-done
inner-b
inner-a
ok1
fin
" "-O0" run-at
    "dthrow" defer-throw-prog "inner-done
inner-b
inner-a
iter 0
inner-done
inner-b
inner-a
iter 1
inner-done
inner-b
inner-a
iter 2
inner-a
iter 3
outer-let 5
boom
after
inner-done
inner-b
inner-a
ok1
fin
" "-O2" run-at
    "dthrow" defer-throw-prog "inner-done
inner-b
inner-a
iter 0
inner-done
inner-b
inner-a
iter 1
inner-done
inner-b
inner-a
iter 2
inner-a
iter 3
outer-let 5
boom
after
inner-done
inner-b
inner-a
ok1
fin
" "-O3" run-at
end

# let-error with quot.sl and on_failure.sl.
[*, src:ptr, src_len:int, message:ptr | message_len:int] -> [*]
word failure-error
    let s sn m mn in "import lang/quot.sl\nimport lang/on_failure.sl\n" s sn str_cat m mn let-error end
end

test "defer on-failure's errors"
    "word w on-failure 1 drop end" "error[on-failure-invalid]: 'on-failure' outside a defer's body: write 'defer on-failure CODE end'" failure-error
    "word w defer q( on-failure 1 drop ) drop end end" "error[on-failure-invalid]" failure-error
    "inline word i on-failure 1 drop end word w defer i end end" "error[on-failure-invalid]" failure-error
    # (at the first way out where the code is compiled)
    "word w defer on-failure 5 end -1 as Err ?ret end" "error[parser-defer-effect]: a defer's body must leave the stack as it found it" failure-error
end

test "defer on-failure costs nothing at the normal ways out"
    # (the same assembly as with no such defer)
    "on-f" "import stdlib.sl\nimport lang/on_failure.sl\nword w 1 let x in defer on-failure \"no\" puts end x puti end end\nword main w 0 end\n" "--emit-asm -o on.asm" build
    code 0 assert=
    "no-f" "import stdlib.sl\nword w 1 let x in x puti end end\nword main w 0 end\n" "--emit-asm -o no.asm" build
    code 0 assert=
    "on.asm" scratch-path file_read ignore "no.asm" scratch-path file_read ignore assert-str=
end

test "defer's errors"
    "word w defer ret end end" "error[parser-defer-invalid]: 'ret' in a defer's body" let-error
    "word w 3 for defer break end end end" "error[parser-defer-invalid]: 'break' in a defer's body" let-error
    "word w 3 for defer 1 if continue end end end end" "error[parser-defer-invalid]: 'continue' in a defer's body" let-error
    "word w defer defer 1 drop end end end" "error[parser-defer-invalid]: 'defer' in a defer's body" let-error
    "defer 1 drop end" "unknown word 'defer' outside a definition" let-error
    "bad" "import stdlib.sl\nword w defer 1 drop" "-o bad" build
    code 1 assert=
    err "error[parser-defer-invalid]: 'defer' without 'end'" assert-contains
    "word w 1 let defer in end end" "invalid variable name" let-error
    "word w defer 1 end end" "error[parser-defer-effect]: a defer's body must leave the stack as it found it ([*] -> [*]): this one changes it by +1" let-error
    "word w defer dup if 1 drop end drop end end" "this one takes 1 value from below it" let-error
    "ok" "import stdlib.sl\nword w 5 let x in defer x drop end end end\nword main w 0 end\n" "-o ok" build
    code 0 assert=
end

# ---- arena-scope blocks -----------------------------------------------------

# arena-scope left by its end, ret, continue, break and a throw; nested
# scopes; alloc, free and realloc taken by the arena; arena_quot.
[*] -> [*, addr:ptr | len:int]
word arena-prog
"import stdlib.sl
import except.sl
import arena.sl

[*] -> [* | n:int]
word nscopes
    0 tls 32 + @ while dup 0 != do @ swap 1 + swap end drop
end

[* | n:int] -> [* | sum:any]
word fill
    arena-scope
        let n in
            arena_current n 8 * arena_alloc
            n for i in dup i 8 * + i ! end
            0 n for i in over i 8 * + @ + end nip
        end
    end
end

[* | a] -> [* | a]
word early
    arena-scope
        arena_current 16 arena_alloc drop
        nscopes puti cr
        dup 0 < if ret end
        1 +
    end
end

[*] -> [*]
word looped
    4 for i in
        arena-scope
            arena_current 100 arena_alloc drop
            i 1 == if continue end
            i 3 == if break end
            nscopes puti \" \" puts
        end
    end
    cr
end

[* | any] -> [*]
word risky
    arena-scope
        defer \"  risky's defer\" puts cr end
        arena-scope
            nscopes puti cr
            dup 0 < if throw end
            drop
        end
    end
end

[*] -> [*]
word redirect
    arena-scope
        1 arena_redirect
        4096 alloc
        dup arena_owns? puti cr
        dup 7 !
        dup 4096 8192 realloc
        dup @ puti cr
        dup arena_owns? puti cr
        8192 free
        drop
        arena-scope
            64 alloc arena_owns? puti cr
        end
    end
    64 alloc dup arena_owns? puti cr 64 free
end

word main
    10 fill puti cr
    5 early puti cr
    -5 early puti cr
    looped
    nscopes puti cr
    try 1 risky catch err? drop end
    try -3 risky catch \"caught \" puts puti cr end
    nscopes puti cr
    redirect
    nscopes puti cr
    q( 2 3 + arena_current 0 != puti cr ) arena_quot puti cr
    nscopes puti cr
    0
end
"
end

test "arena-scope: an arena of its own, freed at each way out"
    "arena" arena-prog "45
1
6
1
-5
1 
1 

0
2
  risky's defer

2
  risky's defer

caught 
-3
0
1
7
1
1
0
0
1
5
0
" "-O0" run-at
    "arena" arena-prog "45
1
6
1
-5
1 
1 

0
2
  risky's defer

2
  risky's defer

caught 
-3
0
1
7
1
1
0
0
1
5
0
" "-O2" run-at
    "arena" arena-prog "45
1
6
1
-5
1 
1 

0
2
  risky's defer

2
  risky's defer

caught 
-3
0
1
7
1
1
0
0
1
5
0
" "-O3" run-at
end

test "arena-scope's errors"
    "word w arena-scope end end" "'arena-scope' is defined in arena.sl: add `import arena.sl`" let-error
    "bad" "import stdlib.sl\nimport arena.sl\narena-scope end\nword main 0 end" "-o bad" build
    code 1 assert=
    err "unknown word 'arena-scope' outside a definition" assert-contains
end

# ---------------------------------------------------------------------------
#  :asm words that declare their operands
# ---------------------------------------------------------------------------

# Declared :asm words of each kind: an xmm one, a swap, a dup, a store, an
# input left in its cell, three pushed, three summed, an input dropped
# unloaded, an inline one, bodies with labels (-O3 calls their wr_ entry),
# one of them on xmm registers.
[*] -> [*, addr:ptr | len:int]
word ops-prog
    "import stdlib.sl
import float.sl
[*, a:any:xmm1 | b:any:xmm0] -> [* | c:any:xmm1]
:asm fadd { addsd xmm1, xmm0 } ;
[*, a:rbx | b:rax] -> [*, b | a]
:asm swp { } ;
[* | a:rax] -> [*, a | a]
:asm dp { } ;
[*, v:any:rax | p:any:rbx] -> [*]
:asm st { mov [rbx], al } ;
[*, a | y:any:rax] -> [*, a | z:any:rax]
:asm keep { inc rax } ;
[*] -> [*, a:any:rax, b:any:rcx | c:any:rdx]
:asm three {
    mov eax, 1
    mov ecx, 2
    mov edx, 3
} ;
[*, a:any:rax, b:any:rcx | c:any:rdx] -> [* | s:any:rax]
:asm sum3 {
    add rax, rcx    ; a comment
    add rax, rdx
} ;
[*, a:any, b:any | c:rsi] -> [* | c]
:asm nip2 { } ;
[* | any:rdi] -> [* | y:any:rdi]
inline :asm twice { add rdi, rdi } ;
[* | n:int:rax] -> [* | n:int:rax]
:asm next { inc rax } ;
[* | any:rax] -> [* | y:any:rax]
:asm clamp0 {
    test rax, rax
    jns .ok
    xor eax, eax
.ok:
} ;
[*, a:any:xmm0 | b:any:xmm1] -> [* | c:any:xmm0]
:asm fbig {
    ucomisd xmm0, xmm1
    ja .keep
    movapd xmm0, xmm1
.keep:
} ;
[* | n:int] -> [*]
word show puti 32 putc end
word main
    1.5 2.25 fadd 4.0 fadd float>int show
    1 2 swp show show
    7 dp show show
    8 alloc dup 65 swap st dup u8@ show 8 free
    10 20 keep show show
    three show show show
    1 2 3 sum3 show
    4 5 6 nip2 show
    20 next twice show
    5 clamp0 -3 clamp0 + show
    2.0 3.5 fbig float>int show
    3.0 -1.0 fbig float>int show cr
    0
end
"
end

test ":asm words that declare their operands: loads and stores written"
    "ops" ops-prog "7 1 2 7 7 65 21 10 3 2 1 6 6 42 5 3 3 \n" "-O0" run-at
    "ops" ops-prog "7 1 2 7 7 65 21 10 3 2 1 6 6 42 5 3 3 \n" "-O1" run-at
    "ops" ops-prog "7 1 2 7 7 65 21 10 3 2 1 6 6 42 5 3 3 \n" "-O2" run-at
    "ops" ops-prog "7 1 2 7 7 65 21 10 3 2 1 6 6 42 5 3 3 \n" "-O3" run-at
end

test ":asm words that declare their operands: the code is the hand-written one's"
    "ops" ops-prog "-O1 --emit-asm --no-dce -o ops.asm" build
    code 0 assert=
    "ops.asm" read-scratch
    let a n in
        a n "w_fadd:\n    movq xmm0, [r12]\n    add r12, 8\n    movq xmm1, [r12]\n    addsd xmm1, xmm0\n    movq [r12], xmm1\n    ret\n" assert-contains
        a n "w_swp:\n    mov rax, [r12]\n    mov rbx, [r12 + 8]\n    mov [r12], rbx\n    mov [r12 + 8], rax\n    ret\n" assert-contains
        a n "w_dp:\n    mov rax, [r12]\n    sub r12, 8\n    mov [r12], rax\n    ret\n" assert-contains
        a n "w_st:\n    mov rbx, [r12]\n    mov rax, [r12 + 8]\n    add r12, 16\n    mov [rbx], al\n    ret\n" assert-contains
        a n "w_keep:\n    mov rax, [r12]\n    inc rax\n    mov [r12], rax\n    ret\n" assert-contains
        a n "    mov edx, 3\n    sub r12, 24\n    mov [r12], rdx\n    mov [r12 + 8], rcx\n    mov [r12 + 16], rax\n    ret\n" assert-contains
        a n "w_sum3:\n    mov rdx, [r12]\n    mov rcx, [r12 + 8]\n    mov rax, [r12 + 16]\n    add r12, 16\n    add rax, rcx    ; a comment\n    add rax, rdx\n    mov [r12], rax\n    ret\n" assert-contains
        a n "w_nip2:\n    mov rsi, [r12]\n    add r12, 16\n    mov [r12], rsi\n    ret\n" assert-contains
        a n "wr_" assert-not-contains
    end
end

test ":asm words that declare their operands at -O3: in their registers"
    "ops" ops-prog "-O3 --emit-asm -o ops3.asm" build
    code 0 assert=
    "ops3.asm" read-scratch
    let a n in
        # (the bodies with labels called at wr_NAME, the operands in their
        # registers: an xmm one in a general register moved in and out)
        a n "wr_clamp0:\n;@\n    test rax, rax\n    jns .ok\n    xor eax, eax\n.ok:\n    ret\n" assert-contains
        a n "    call wr_clamp0\n" assert-contains
        # (nothing calls the word's own code: not written)
        a n "\nw_clamp0:" assert-not-contains
        a n "    call wr_fbig\n" assert-contains
        a n "wr_fbig:\n    movq xmm1, " assert-contains
        # (fadd copied in on registers: no load of an xmm register from the
        # data stack in main)
        a n "w_main:" index_of
        let m in
            a m + n m - "\n    addsd xmm0, [rel " assert-contains
            a m + n m - "movq xmm0, [r12]" assert-not-contains
        end
    end
end

test ":asm words that declare their operands: kinds beside the registers"
    # (NAME:KIND:REG, either left out: the code is the one without the kinds)
    "ks" "import stdlib.sl\nimport float.sl\n[*, a:float:xmm1 | b:float:xmm0] -> [* | c:float:xmm1]\n:asm fadd { addsd xmm1, xmm0 } ;\n[*, p:int | n:int:rax] -> [*, p:int | m:int:rax]\n:asm keep { inc rax } ;\n[* | ptr] -> [*]\n:asm dr { } ;\n[*, a:rbx | b:bool:rax] -> [*, b:bool | a:rbx]\n:asm swp { } ;\nword main 1.5 2.5 fadd float>int puti 7 8 keep puti puti 9 as ptr dr 1 2 swp puti puti cr 0 end\n" "49712\n"
    let n nn s sn o on in
        n nn s sn o on "-O0" run-at
        n nn s sn o on "-O3" run-at
    end
end

# The definition fails to compile with the message.
[*, src:ptr, src_len:int, message:ptr | message_len:int] -> [*]
word ops-error
    let s sn m mn in
        "bad" "import stdlib.sl\n" s sn str_cat "\nword main 0 end\n" str_cat "-o bad" build
        code 1 assert=
        err m mn assert-contains
    end
end

test ":asm declared operands' errors"
    "[*] -> [*]\n:asm w [* | x:int:rax] -> [*] { } ;" "the effect of an ':asm' word goes on the line above it" ops-error
    "[* | x:int:foo] -> [*]\n:asm w { } ;" "error[parser-asm-operand-register]: unknown register 'foo' for operand 'x' of ':asm w' (an operand is NAME:TYPE:REG" ops-error
    # (one part is a register when it names one, or looks like it; else a kind)
    "[* | any:eax] -> [*]\n:asm w { } ;" "error[parser-asm-operand-register]: unknown register 'eax' for operand 'any'" ops-error
    "[* | any:xmm16] -> [*]\n:asm w { } ;" "error[parser-asm-operand-register]: unknown register 'xmm16' for operand 'any'" ops-error
    "[* | x:] -> [*]\n:asm w { } ;" "a name and a type: NAME:TYPE" ops-error
    "[* | a:any:rax] -> [* | b:foo]\n:asm w { } ;" "error[parser-asm-operand-register]: output 'b' of ':asm w' has no register ('foo' is not a register: it is read as its kind)" ops-error
    "[* | x:int:r12] -> [*]\n:asm w { } ;" "error[parser-asm-operand-register]: register 'r12' of operand 'x' of ':asm w' is the compiler's" ops-error
    "[* | a:any:rax] -> [* | b:any]\n:asm w { } ;" "error[parser-asm-operand-register]: output 'b' of ':asm w' has no register" ops-error
    "[*, a | b:rax] -> [*, b | a]\n:asm w { } ;" "error[parser-asm-operand-register]: output 'a' of ':asm w' has no register: its input has none" ops-error
    "[*, a:any:rax | b:any:rax] -> [*]\n:asm w { } ;" "error[parser-asm-operand-clash]: inputs 'b' and 'a' of ':asm w' are both in rax" ops-error
    "[* | a:any:rax] -> [*, b:any:rcx | c:any:rcx]\n:asm w { } ;" "error[parser-asm-operand-clash]: outputs 'c' and 'b' of ':asm w' are both in rcx" ops-error
    "[*, a:rax | b:rbx] -> [*, b | a]\n:asm w { mov ebx, 1 } ;" "error[parser-asm-operand-clash]: output 'b' of ':asm w' is its input's value unchanged, but the body changes rbx" ops-error
    "[*, a:rcx | b:rdi] -> [*, b | a]\n:asm w { rep stosb } ;" "error[parser-asm-operand-clash]: output 'a' of ':asm w' is its input's value unchanged, but the body changes rcx" ops-error
    "[*, a:any:rax | a:any:rbx] -> [*]\n:asm w { } ;" "error[parser-asm-operand-clash]: two inputs of ':asm w' are named 'a'" ops-error
    "[* | a:any:rax] -> [* | b:any:rax]\n:asm w { ret } ;" "error[parser-asm-invalid]: the body of ':asm w' has a ret" ops-error
    "[* | a:int:rax]\n:asm w { } ;" "an effect is written [*, int | int] -> [* | int]" ops-error
    "[* | a:any:rax] -> [*, ... | b:any:rax]\n:asm w { } ;" "error[parser-asm-invalid]: a declaration of operands has no '...'" ops-error
    "[* | a:any:rax] -> [* | b:any:rax] || [*]\n:asm w { } ;" "error[parser-asm-invalid]: a declaration of operands has one set of outputs" ops-error
end

test ":asm words that declare their operands: a segment's address and an unknown instruction at -O3"
    # (block: a [gs:8] is no label, the word called on registers; ext: what
    # extern does is not known, so it is called as any word, no wr_ written)
    "gs.sl" "import stdlib.sl\n[*] -> [* | p:any:rax]\n:asm block {\n    xor eax, eax\n    cmp qword [rel l2_tls_on], 0\n    je .off\n    mov rax, [gs:8]\n.off:\n} ;\n[*] -> [* | n:int:rax]\n:asm ext {\n    extern sys_argc\n    mov rax, [rel sys_argc]\n    cmp rax, 9\n    jl .ok\n    mov eax, 9\n.ok:\n} ;\nword main block block + ext + puti cr 0 end\n" write-scratch
    let s sn in
        "gs" s sn file_read ignore "1\n" "-O3" run-at
        "gs" s sn file_read ignore "-O3 --emit-asm -o gs.asm" build
    end
    code 0 assert=
    "gs.asm" read-scratch
    let a n in
        a n "    call wr_block\n" assert-contains
        a n "\nw_block:" assert-not-contains
        a n "    call w_ext\n" assert-contains
        a n "wr_ext" assert-not-contains
    end
end

test ":asm declared operands: the return stack's effect is the comment's, or the declaration's"
    "rs" "import stdlib.sl\n[* | any:rax] -> [*]  R: [*] -> [* | any]\n:asm push2 {\n    sub r13, 8\n    mov [r13], rax\n} ;\n[*] -> [* | any:rax]  R: [* | any] -> [*]\n:asm pop2 {\n    mov rax, [r13]\n    add r13, 8\n} ;\nword main 5 push2 pop2 puti cr 0 end\n" "--check-rstack -o rs" build
    code 0 assert=
    err "push2" assert-not-contains
    err "pop2" assert-not-contains
end

test ":asm declared operands: the declaration is the effect"
    "fx" "import stdlib.sl\n[*, a:any:rax, b:any:rcx | c:any:rdx] -> [* | s:any:rax]\n:asm sum3 { add rax, rcx\nadd rax, rdx } ;\n[*] -> [*]\nword g 1 2 3 sum3 end\nword main g drop 0 end\n" "-o fx" build
    code 1 assert=
    err "'g' leaves 1 cell, but its effect says 0" assert-contains
end

# ---------------------------------------------------------------------------
#  static-assert CODE "message" end
# ---------------------------------------------------------------------------

# A program, with its top-level static-asserts or without them.
[* | full:int] -> [*, addr:ptr | len:int]
word assert-prog
    let full in
        "import stdlib.sl
struct Pair
    field a
    field b
end
const N 5
word sq dup * end
" full if
            "static-assert Pair.size 16 == \"two fields\" end
static-assert
    N sq 25 == if 1 else 0 end    # a block in it
    0 3 for 1 + end 3 == and
    \"sq works\"
end
static-assert N let a in a 5 == end \"let\" end
" str_cat end
        "word checks
    1 static-assert
    2 3 < static-assert
end compile-only
compile-time checks
word main N sq puti cr 0 end
" str_cat
        full if "static-assert 1 \"the last line\" end" str_cat end
    end
end

# The assembly NAME.asm of the scratch directory (a new string).
[*, name:ptr | name_len:int] -> [*, addr:ptr | len:int]
word asm-of
    ".asm" str_cat scratch-path file_read if "no assembly" fail-test end
end

test "static-assert at the top level checks and adds nothing"
    "sa" 1 assert-prog "25\n" "-O0" run-at
    "sa" 1 assert-prog "25\n" "-O3" run-at
    "sa1" 1 assert-prog "--emit-asm -o sa1.asm" build code 0 assert=
    "sa0" 0 assert-prog "--emit-asm -o sa0.asm" build code 0 assert=
    "sa1" asm-of "sa0" asm-of assert-str=
end

# The program (the source before main) does not compile: the message.
[*, src:ptr, src_len:int, message:ptr | message_len:int] -> [*]
word assert-error
    let s sn m mn in
        "bad" "import stdlib.sl\n" s sn str_cat "\nword main 0 end\n" str_cat "-o bad" build
        code 1 assert=
        err m mn assert-contains
    end
end

test "static-assert's errors"
    "word f 3 end\n  static-assert f 4 == \"f is four\" end"
    "error[static-assertion-failed]: static assertion failed: f is four" assert-error
    err "bad.sl:3:3" assert-contains
    # (the compilation goes on after one: each is told)
    "static-assert 0 \"first\" end\nstatic-assert 0 \"second\" end" "assertion failed: first" assert-error
    err "assertion failed: second" assert-contains
    "static-assert 1 end" "error[parser-directive-invalid]: static-assert needs a message before its 'end'" assert-error
    "static-assert end" "error[parser-directive-invalid]: static-assert needs a message before its 'end'" assert-error
    "static-assert \"m\" end" "the condition, before the message; it left 0" assert-error
    "static-assert 1 2 \"m\" end" "the condition, before the message; it left 2" assert-error
    "static-assert \"a\" \"m\" end" "error[ct-argument-type]: static-assert expects a boolean or integer condition, got string" assert-error
    "static-assert 1 \"m\"" "error[parser-directive-invalid]: static-assert has no 'end'" assert-error
    "static-assert nope \"m\" end" "error[ct-word-unavailable]: unknown word 'nope'" assert-error
    "static-assert drop \"m\" end" "error[ct-stack-underflow]" assert-error
    "static-assert 1 \"m\" end end" "error[parser-unexpected-end]" assert-error
    "bad" "word main 0 end\nstatic-assert 1 \"m\"" "-o bad" build
    code 1 assert=
    err "error[parser-directive-invalid]: static-assert has no 'end'" assert-contains
end

test "static-assert in the REPL"
    scratch l2s-in "--repl" cmd_arg "static-assert\n1 2 ==\n\"nope\"\nend\n5 6 == static-assert\nstatic-assert 1 \"q\" end 7 puti cr\n:quit\n" cmd_stdin run
    err "static assertion failed: nope" assert-contains
    err "static assertion failed at " assert-contains
    out "7\n" assert-contains
end

# The line n times over, each % in it the time's number (a new string).
[*, line:ptr, line_len:int | n:int] -> [*, addr:ptr | len:int]
word lines-of
    let a an n in
        an n * strbuf_new
        n for i in a an "%" i int>s replace strbuf_append end
        strbuf_detach
    end
end

test "tables that grow: 300 names after an import's only, a REPL input of 1.2 MB"
    "many.sl" "word n% % end\n" 300 lines-of write-scratch 2drop
    "only" "import stdlib.sl\nimport many.sl only" " n%" 300 lines-of str_cat
    let s sn in
        s sn "\nword main n299 puti cr 0 end\n" str_cat "-o only" build
        code 0 assert=
        "only" exe out "299\n" assert-str=
        "only" s sn " nope\nword main 0 end\n" str_cat "-o only" build
        code 1 assert=
        err "defines no public nope" assert-contains
    end
    scratch l2s-in "--repl" cmd_arg
    "word big 0\n" "1 + # " "x" 5990 str_repeat str_cat "\n" str_cat 200 lines-of str_cat
    "end\nbig puti cr\n:quit\n" str_cat cmd_stdin run
    out "200\n" assert-contains
end

test "tables that grow: the ?rets of a word, open blocks before a defer, the ops of a word"
    "rets" "import stdlib.sl\nimport lang/gvars.sl\nglobal G\nword f\n" "    G @ as Err ?ret\n" 100 lines-of str_cat
    "    7 G @ as Err ?ret drop\n    1\nend\nword main f puti cr 0 end\n" str_cat "-o rets" build
    code 1 assert=
    err "the return with an error in 'f' returns with the stack at +2" assert-contains
    "deep" "import stdlib.sl\nword main\n    1 let x in\n" "1 if\n" 4500 lines-of str_cat
    "defer \"bye\" puts end\n" str_cat "end\n" 4500 lines-of str_cat
    "    \"mid\" puts\n    end\n    \"out\" puts 0\nend\n" str_cat "-o deep" build
    code 0 assert=
    "deep" exe out "mid\nbye\nout\n" assert-str=
    "ops" "import stdlib.sl\n[*] -> [*]\nword f\n" "1 drop 1 drop 1 drop 1 drop\n" 110000 lines-of str_cat
    "5 end\nword main f 0 end\n" str_cat "-o ops" build
    err "'f' leaves 1 cell, but its effect says 0" assert-contains
end

test "tables that grow: ifdefs in one another"
    "two.sl" "word two 2 end\n" write-scratch 2drop
    "ifs" "import stdlib.sl\n" "ifndef A%\n" 4200 lines-of str_cat
    "ifdef NOPE\n1 2 3\nendif\n" str_cat "endif\n" 4200 lines-of str_cat
    "import two.sl\nword main two puti cr 0 end\n" str_cat "-o ifs --events-stream ifs.ev" build
    code 0 assert=
    "ifs" exe out "2\n" assert-str=
    "ifs.ev" read-scratch "/two.sl" assert-contains
end

test "tables that grow: the places of 67000 tokens compile-time code gave"
    "places" "import stdlib.sl\nimport arr.sl\n"
    "word w% let n in n for i in n for j in j i + drop end end end end\n" 1300 lines-of str_cat
    "word last\n    5 for i in i\n        nosuchword drop\n    end\nend\nword main last 0 end\n" str_cat
    "-o places" build
    code 1 assert=
    err "unknown word 'nosuchword'" assert-contains
    err ".sl:1305:9" assert-contains
end

# ---------------------------------------------------------------------------
#  --emit-structs
# ---------------------------------------------------------------------------

test "--emit-structs lists the structs and their fields"
    "geo.sl" "struct Point field x i32 field y i32 end
struct __Own field a 3 end
" write-scratch 2drop
    "sts.sl" "import geo.sl as geo
struct Node field id field w f32 field name 24 field prev ptr end
cstruct C cfield a int cfield s char* cfield arr int 4 cfield next struct C * end
cunion U
    cfield i int    # a comment
    cfield c struct C
    cfield e struct C 2
end
word main 0 end
" write-scratch 2drop
    scratch l2s-in "sts.sl" cmd_arg "--emit-structs" cmd_arg run
    err "" assert-str= code 0 assert=
    out "struct geo.Point 8 1 struct
field geo.Point.x 0 4 - i32
field geo.Point.y 4 4 - i32
struct geo.geo.sl:__Own 3 1 struct
field geo.geo.sl:__Own.a 0 3 - 3
struct Node 44 1 struct
field Node.id 0 8 - 8
field Node.w 8 4 - f32
field Node.name 12 24 - 24
field Node.prev 36 8 - ptr
struct C 40 8 cstruct
field C.a 0 4 - int
field C.s 8 8 - char*
field C.arr 16 16 4 int
field C.next 32 8 - struct C *
struct U 80 8 cunion
field U.i 0 4 - int
field U.c 0 40 - struct C
field U.e 0 80 2 struct C
" assert-str=
end

test-each "taskgroup.sl: wrong uses"
    ( "word main q( ) task_start 0 end" 1 "error: taskgroup.sl: a task is started outside a task-group" )
    ( "global c\nword main task-group q( c @ task_result ) task_call c! end 0 end" 1 "error: async.sl: every task left waits for another one: none of them can go on" )
    ( "word main task-group 5 &puti as any quot task_start drop end 0 end" 1 "error: taskgroup.sl: a task took a value from its stack, which is its own and empty at the start" )
    ( "word main task-group q( \"no\" throw_msg ) task_start end 0 end" 70 "uncaught error: no" )
    let b bn status msg mn in
        "tg" "import stdlib.sl\nimport taskgroup.sl\n" b bn str_cat "\n" str_cat "-o tg" build
        code 0 assert=
        "tg" exe
        code status assert=
        err msg mn assert-contains
    end
end

test "except.sl: 256 tries can be open in each other"
    "deep" "import stdlib.sl\nimport except.sl\nword deep dup if try 1 - deep end drop else drop end end\nword main 256 deep \"all\" puts 257 deep 0 end" "-o deep" build
    code 0 assert=
    "deep" exe
    code 1 assert= out "all\n" assert-str=
    err "error: try: more than 256 tries are open in each other" assert-contains
end

test "taskgroup.sl: a task-group in code that runs in the compiler is an error"
    "tg" "import stdlib.sl\nimport taskgroup.sl\nword now task-group end end\nimmediate\nword main now 0 end" "-o tg" build
    code 1 assert=
    err "a block with exits (as task-group) cannot be in code that runs in the compiler" assert-contains
end

test "taskgroup.sl: --debug names the word whose error a group hands on"
    "tg" "import stdlib.sl\nimport taskgroup.sl\nword bad yield 5 throw end\nword other try yield finally try 1 throw catch drop end end end\nword main task-group q( other ) task_start q( bad ) task_start end 0 end" "--debug -o tg" build
    code 0 assert=
    "tg" exe
    code 70 assert=
    err "  thrown in word bad\n" assert-contains
end

test-each "async.sl: what ends the program when a task is freed"
    ( "defer \"d\" puts yield end yield" "error: yield: no scheduler runs this code (nor can a task that is freed wait)" )
    ( "defer \"d\" puts 5 async_sleep_ms end yield" "error: async.sl: no scheduler runs this code (nor can a task that is freed wait)" )
    ( "\"d\" puts sched_current 0 sched_task task_free" "error: task_free: the task is running" )
    let b bn msg mn in
        "tf" "import stdlib.sl\nimport except.sl\nimport async.sl\nword a " b bn str_cat " end\nword k sched_current 0 sched_task task_free end\nword main 2 sched_new &a sched_spawn &k sched_spawn sched_run sched_free 0 end\n" str_cat
        "-o tf" build
        code 0 assert=
        "tf" exe
        code 1 assert=
        out "d\n" assert-str=
        err msg mn assert-contains
    end
end
