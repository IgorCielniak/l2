# Language features l2s has and the frozen l2c does not, in the compiler
# under test (skipped for l2c): struct fields of a size or a type (their
# @ and ! read and write that width, a field of another width has an
# address word).
#
#   build/l2c tools/l2tests/test_language.sl -o build/l2tests/test_language
#   L2_TARGET=l2s build/l2tests/test_language

import ./support.sl

#need-l2s [*] -> [*]
# Skips the test unless the compiler under test is l2s.
word need-l2s l2s? not if "an l2s feature (l2c is frozen)" skip-test end end

#build [*, name, name_len, src, src_len, args | args_len] -> [*]
# Writes the source to NAME.sl in the scratch directory and compiles it
# there with the arguments (split at spaces) and --no-cache: code, out
# and err are the compiler's.
word build
    with n nn s sn a an in
        n @ nn @ ".sl" str_cat s @ sn @ write-scratch
        with p pn in
            scratch l2c-in p @ pn @ cmd_arg a @ an @ args "--no-cache" cmd_arg run
        end
    end
end

#exe [*, name | name_len] -> [*]
# Runs the program NAME of the scratch directory: code, out and err are
# its.
word exe
    scratch-path scratch 2swap _sup_command run
end

# ---------------------------------------------------------------------------
#  Struct fields of a size or a type
# ---------------------------------------------------------------------------

#widths-prog [*] -> [*, addr | len]
# A struct with a field of each width and type: each written with a value
# wider than it and read back (zero-extended, sign-extended, an f32 as a
# double), the sizes and offsets, and the address words of the fields of
# another width.
word widths-prog
    "import stdlib.sl
import float.sl

struct S
  field a 1
  field b 2
  field c 4
  field d 8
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

#show [* | n] -> [*]
word show 32 putc puti end

word main
  S.size puti cr
  S.p.offset puti S.q.offset show S.p.size show S.q.size show S.n.size show S.e.size show cr
  S.size alloc
  with s in
    s @ S.size 255 memset
    s @ 0x1ff S.a! s @ S.a@ puti
    s @ 0x1ffff S.b! s @ S.b@ show
    s @ 0x1ffffffff S.c! s @ S.c@ show
    s @ -5 S.d! s @ S.d@ show cr
    s @ -1 S.e! s @ S.e@ puti
    s @ 200 S.e! s @ S.e@ show
    s @ -1 S.f! s @ S.f@ show
    s @ -2 S.g! s @ S.g@ show
    s @ 65535 S.h! s @ S.h@ show
    s @ -3 S.i! s @ S.i@ show
    s @ 0xffffffff S.i! s @ S.i@ show
    s @ -1 S.j! s @ S.j@ show cr
    s @ -7 S.k! s @ S.k@ puti
    s @ -7 S.l! s @ S.l@ show
    s @ s @ S.m! s @ S.m@ s @ == show cr
    s @ 1 int>float 4 int>float f/ S.n! s @ S.n@ 1000 int>float f* float>int puti
    s @ 3 int>float S.o! s @ S.o@ float>int show cr
    s @ S.p.addr s @ - puti s @ S.q.addr s @ - show cr
    s @ S.size free
  end
  0
end
"
end

#widths-out [*] -> [*, addr | len]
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

#run-at [*, name, name_len, src, src_len, expected, expected_len, level | level_len] -> [*]
# The program built at the -O level and run: it prints what is expected.
word run-at
    with n nn s sn e en l ln in
        n @ nn @ s @ sn @ "-o " n @ nn @ str_cat " " str_cat l @ ln @ str_cat build
        code 0 assert=
        n @ nn @ exe
        code 0 assert=
        out e @ en @ assert-str=
    end
end

test "a struct field's @ and ! read and write its width or type"
    need-l2s
    "widths" widths-prog widths-out "-O0" run-at
    "widths" widths-prog widths-out "-O1" run-at
    "widths" widths-prog widths-out "-O2" run-at
    "widths" widths-prog widths-out "-O3" run-at
end

#bounds-prog [*] -> [*, addr | len]
# Each field written at the end of a page whose next page is not
# accessible (a write past the field faults), the 16 bytes before the
# struct and the field's neighbours before it checked unchanged; the
# field read back; a 3-byte field reached through its address word.
word bounds-prog
    "import stdlib.sl
import float.sl

struct T
  field a u8
  field b i16
  field c u32
  field d 8
  field e i8
  field f 3
  field g f32
  field h 1
  field i 2
  field j 4
  field k u16
  field l i32
end

#place [*, base, off | size] -> [* | p]
# The struct's address that puts the field (off, size) at the end of the
# page at base, the bytes before the field's end (and 16 more) 0xaa.
word place
  with base off size in
    base @ 4096 + off @ - size @ -
    dup 16 - off @ 16 + size @ + 0xaa memset
  end
end

#outside [*, p, off | size] -> [* | n]
# The bytes from p - 16 to the field's start that are not 0xaa.
word outside
  with p off size in
    0
    off @ 16 + for
      p @ off @ + r@ - c@ 0xaa != if 1 + end
    end
  end
end

#show [*, p, off, size | value] -> [*]
word show puti 32 putc outside puti cr end

word main
  8192 alloc
  with base in
    base @ 4096 + 4096 0 3 10 syscall puti cr
    base @ T.a.offset T.a.size place
    with p in p @ 0x1ff T.a! p @ T.a.offset T.a.size p @ T.a@ show end
    base @ T.b.offset T.b.size place
    with p in p @ 0x18000 T.b! p @ T.b.offset T.b.size p @ T.b@ show end
    base @ T.c.offset T.c.size place
    with p in p @ -1 T.c! p @ T.c.offset T.c.size p @ T.c@ show end
    base @ T.d.offset T.d.size place
    with p in p @ -2 T.d! p @ T.d.offset T.d.size p @ T.d@ show end
    base @ T.e.offset T.e.size place
    with p in p @ 0x180 T.e! p @ T.e.offset T.e.size p @ T.e@ show end
    base @ T.g.offset T.g.size place
    with p in p @ 3 int>float 2 int>float f/ T.g! p @ T.g.offset T.g.size p @ T.g@ 4 int>float f* float>int show end
    base @ T.h.offset T.h.size place
    with p in p @ 0x1ff T.h! p @ T.h.offset T.h.size p @ T.h@ show end
    base @ T.i.offset T.i.size place
    with p in p @ -1 T.i! p @ T.i.offset T.i.size p @ T.i@ show end
    base @ T.j.offset T.j.size place
    with p in p @ -1 T.j! p @ T.j.offset T.j.size p @ T.j@ show end
    base @ T.k.offset T.k.size place
    with p in p @ -1 T.k! p @ T.k.offset T.k.size p @ T.k@ show end
    base @ T.l.offset T.l.size place
    with p in p @ 0x80000000 T.l! p @ T.l.offset T.l.size p @ T.l@ show end
    base @ T.f.offset T.f.size place
    with p in
      p @ T.f.addr p @ - puti 32 putc
      p @ T.f.addr 3 0 memset
      p @ T.f.offset T.f.size p @ T.f.addr c@ p @ T.f.addr 2 + c@ + show
    end
    T.size puti cr
    base @ 8192 free
  end
  0
end
"
end

#bounds-out [*] -> [*, addr | len]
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
    need-l2s
    "bounds" bounds-prog bounds-out "-O0" run-at
    "bounds" bounds-prog bounds-out "-O1" run-at
    "bounds" bounds-prog bounds-out "-O2" run-at
    "bounds" bounds-prog bounds-out "-O3" run-at
end

test "a field of another width has its address word, not @ or !"
    need-l2s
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
  field w 8
  field x 3
  field y 0
end
word main 100 P.x.addr puti cr 100 P.y.addr puti cr P.size puti cr 0 end
" "-o odd" build
    code 0 assert=
    "odd" exe
    out "108\n111\n11\n" assert-str=
end

test "a field's width is a number of bytes or a type"
    need-l2s
    "badtype" "import stdlib.sl
struct P
  field x u17
end
word main 0 end
" "-o badtype" build
    code 1 assert=
    err "error[parser-struct-invalid]: invalid field size 'u17' in struct 'P': a number of bytes or a type (i8 u8 i16 u16 i32 u32 i64 u64 ptr f32 f64)" assert-contains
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

#eight-prog [*, field-type, field-type_len, field-type2 | field-type2_len] -> [*, addr | len]
# A program using two fields of the types given.
word eight-prog
    with a an b bn in
        "import stdlib.sl
struct P
  field x " a @ an @ str_cat "
  field y " str_cat b @ bn @ str_cat "
end
word main 16 alloc dup 5 P.x! dup 6 P.y! dup P.x@ over P.y@ + puti cr 16 free 0 end
" str_cat
    end
end

test "8-byte types are 8-byte fields, compiled the same"
    need-l2s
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
