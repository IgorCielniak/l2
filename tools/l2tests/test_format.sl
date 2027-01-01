# format.sl: the errors of a format, the kinds of its fields' words, what a
# fixed one costs, and ELF files read as stdlib/elf.sl reads them.
#
#   tools/l2tests/run.sh tools/l2tests/test_format.sl

import ./support.sl
import regex.sl

const HEAD "import stdlib.sl
import hash.sl
import lang/enum.sl
import format.sl
enum C a b end
format P field x u8 field c u8:C end
const K 7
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

test-each "the errors of a format"
    ( "format A end" "format A has no fields" "8:8" )
    ( "format A field end" "the field 'field' needs a type" "8:10" )
    ( "format A field x end" "the field 'x' needs a type" "8:16" )
    ( "format A field x u9 end" "'u9' is no type: u8 to u64, i8 to i64, f32, f64, bytes N, text N, cstr, str8 to str32, or a format defined before this one" "8:18" )
    ( "format A field x u16:Nope end" "'Nope' is no kind" "8:16" )
    ( "format A field x u8 field x u8 end" "the field 'x' is there already" "8:27" )
    ( "format A field x u8 y end" "the count of 'x' is a number, a field before this one, `rest` or code in parentheses, not 'y'" "8:21" )
    ( "format A field d bytes n end" "the length of 'd' is a number, a field before this one, `rest` or code in parentheses, not 'n'" "8:24" )
    ( "format A field d bytes end" "the length of 'd' is a number, a field before this one, `rest` or code in parentheses, and is missing" "8:18" )
    ( "format A field d bytes rest field e u8 end" "nothing is left for 'e': 'd' takes the rest (`rest` is for the last field, or `( left 4 - )`)" "8:35" )
    ( "format A field n u8 field d bytes ( n end" "the length of 'd' has no )" "8:37" )
    ( "format A field n u16 ( a 1 b 4 ) end" "the parts of 'n' have 5 bits, and it has 16" "8:16" )
    ( "format A field n u16 ( a 1 b 4 c 12 ) end" "the parts of 'n' have 17 bits, and it has 16" "8:16" )
    ( "format A field n u16 ( a 1 a 15 ) end" "the part 'a' is there already" "8:28" )
    ( "format A field d u8 = \"x\" end" "an integer is always a number, `bytes` and `text` always a text or a number in hex" "8:21" )
    ( "format A field d bytes 4 = 0x12 end" "'d' is 4 bytes: write a text, or 0x and 8 digits, the first byte first" "8:16" )
    ( "format A field d bytes 2 = \"abc\" end" "'d' has 2 bytes, and the text 3" "8:26" )
    ( "format A field d cstr sum crc32 self end" "a sum is an integer" "8:23" )
    ( "format A field a u8 sum end" "the sum's word 'sum' is not defined before this" "8:21" )
    ( "format A field a u8 sum nope self end" "the sum's word 'nope' is not defined before this" "8:25" )
    ( "format A field a u32 sum crc32 z .. a end" "'a' starts no line of a format: field, pad, align, if, match or check" "8:37" )
    ( "format A field k u8 match k [1] => field a u8 [2] field b u8 end end" "here a => is needed" "8:51" )
    ( "format A field k u8 else end" "'else' without an if or match" "8:21" )
    ( "format A field k u8 if k field a u8 at 4 end end" "`at` stands outside of if and match: give the field a count of 0 when it is not there" "8:37" )
    ( "format A field k u8 check k end" "a check needs what to say: check ( size 4 >= ) \"message\"" "8:27" )
    ( "format A align 3 field k u8 end" "an alignment is 2, 4, 8, ..." "8:10" )
    ( "format A align k field k u8 end" "an alignment is a number, a field before this one, `rest` or code in parentheses, not 'k'" "8:16" )
    ( "format A field x u8 -4 end" "'x' has a length below 0" "8:16" )
    ( "format A field x P -4 end" "'x' has a length below 0" "8:16" )
    ( "format A field x bytes 300 = 5 end" "'x' is 300 bytes: write a text, or 0x and 600 digits, the first byte first" "8:16" )
    ( "format A field Q P rest field z u8 end" "nothing is left for 'z': 'Q' takes the rest (`rest` is for the last field, or `( left 4 - )`)" "8:31" )
    ( "format A field x u8 field x u16 if x field x cstr end end" "the field 'x' is there already" "8:27" )
    ( "word w format A field x u8 end end" "format stands at the top level, not in the definition of 'w'" "8:8" )
    ( "format A field x u8 junk z end" "the count of 'x' is a number, a field before this one, `rest` or code in parentheses, not 'junk'" "8:21" )
    ( "format A foo x u8 end" "'foo' starts no line of a format: field, pad, align, if, match or check" "8:10" )
    ( "format A field x bytes rest field crc u32 sum crc32 x end" "nothing is left for 'crc': 'x' takes the rest (`rest` is for the last field, or `( left 4 - )`)" "8:35" )
    ( "format A field x u32le = 1 field y u16:C field z f32 = 1 end" "an integer is always a number, `bytes` and `text` always a text or a number in hex" "8:54" )
    ( "format A field a u32 field b u8 field s u32 sum crc32 b .. a end" "a sum's last field comes after its first: 'a' is before 'b'" "8:" )
    ( "format A field a u8 sum crc32 b end" "a sum is over fields: 'b' is none" "8:" )
    ( "format A field a u8 if ( here u8@ ) field b u8 end end" "`here` and `left` are for the length of bytes, texts and arrays, and for `at` of a single one" "8:" )
    ( "format A field a u8 at ( left 4 - ) end" "`here` and `left` are for the length of bytes, texts and arrays, and for `at` of a single one" "8:" )
    ( "format A field k u8 match k [_] => field a u8 [1] => field b u8 end end" "[_] is the last clause of a match" "8:" )
    ( "format A field k u8 match k [1] => field a u8 [2 1] => field b u8 end end" "the match has 1 already" "8:" )
    ( "format A field k u8 = 256 end" "256 does not fit in the 8 bits of 'k'" "8:" )
    ( "format A field k i16 = -32769 end" "-32769 does not fit in the 16 bits of 'k'" "8:" )
    ( "format A field k u8 match k end end" "a match needs clauses: [1] => field ..." "8:" )
    let s sn m mn p pn in
        "bad" s sn "\nword main 0 end\n" str_cat "--check" compile-src
        code 1 assert=
        err "error[format-invalid]: " m mn str_cat "\n" str_cat assert-contains
        # (at the format's line, not in format.sl)
        err "bad.sl:" p pn str_cat assert-contains
    end
end

test "a format with no end"
    "bad" "format A field x u8\nword main 0 end\n" "--check" compile-src
    code 1 assert=
    err "(is an `end` missing before it?)" assert-contains
end

test-each "what is no field of a let name"
    ( "p.z@" "z@" ) ( "p.x.q@" "x.q@" ) ( "p.lenn" "lenn" )
    let s sn m mn in
        "bad" "word main P.new let p:P in " s sn str_cat " drop end 0 end\n" str_cat "--check" compile-src
        code 1 assert=
        err "error[format-invalid]: 'p' is a P: it has no word 'P." m mn str_cat "'\n" str_cat assert-contains
        err "bad.sl:8:" assert-contains
    end
end

test "the kinds of the fields' words"
    "k" "format R field n u8 field t text n field f f32 field r u16 ( hi:C 8 lo 8 ) end
word main
  R.new let r:R in
    r 3 R.f! r 1 R.r.hi! r C.a R.n! r C.b R.r.hi! 1.5 r.f! C.a r.r.hi! r R.free
    P.new R.free
  end 0 end\n" "-o k" compile-src
    code 1 assert=
    err "'R.f!' takes f:float, but gets an int" assert-contains
    err "'R.r.hi!' takes hi:C, but gets an int" assert-contains
    err "'R.free' takes v:R, but gets a P" assert-contains
end

const PAIR "import float.sl
struct S field a u32 field b u16 field c i16 field d f64 field e u64 field f f32 end
format F field a u32 field b u16 field c i16 field d f64 field e u64 field f f32 end
word sum 0 let s n x in n for i in x EACH T.a@ + EACH T.b@ + EACH T.c@ + EACH T.e@ + x! end x end end noinline
word put let s n in n for i in EACH let q in q i T.b! q i T.c! q 2.0 T.d! q i T.e! q 0.5 T.f! end end end end noinline
word main 1000 halloc let p in p 9 put p 9 sum puti p hfree end 0 end
"

# The assembly without the numbers of its labels.
[*, name:ptr | name_len:int] -> [*, text:ptr | text_len:int]
word unnumbered read-scratch let s:str in "_(ir|inl)?[0-9]+" 0 regex_compile s "" regex_replace end end

test-each "a fixed format's field costs what a struct's does"
    ( "-O1" ) ( "" ) ( "-O2" ) ( "-O3" )
    let o on in
        "u" PAIR "EACH" "s i 32 * +" replace "T." "F." replace o on " --emit-asm -o u.asm" str_cat compile-src
        code 0 assert=
        "u" PAIR "EACH" "s i 32 * +" replace "T." "S." replace o on " --emit-asm -o v.asm" str_cat compile-src
        code 0 assert=
        "u.asm" unnumbered "v.asm" unnumbered assert-str=
    end
end

test "ELF files as stdlib/elf.sl reads them"
    "e" "import fs.sl
import \"" "stdlib/elf.sl" root-path str_cat "\"\nimport \"" str_cat "stdlib/formats.sl" root-path str_cat "\"
# How many sections and symbols are the same in both.
[*, elf:ptr, a:ptr | f:ElfFile] -> [*]
word same
  0 let e a f n in
    f ElfFile.sections@ let s ns in
      ns for i in
        s i ElfSection.[] s f ElfFile.shstrndx@ ElfSection.[] let x names in
          a names ElfSection.offset@ + x ElfSection.name@ + dup strlen let nm nl in
            e nm nl elf_section let off size addr found in
              nl if off x ElfSection.offset@ == size x ElfSection.size@ == and addr x ElfSection.address@ == and found and if 1 n+! end end
            end
            nm nl \".symtab\" streq if
              a x ElfSection.offset@ + as ElfSymbol let syms in
                x ElfSection.size@ ElfSymbol.size / let k in
                  k e elf_sym_count != if \"count\" puts end
                  k for j in
                    syms j ElfSymbol.[] let y in
                      e j elf_sym_value y ElfSymbol.value@ == e j elf_sym_size y ElfSymbol.size@ == and if n 1000 + n! end
                    end
                  end
                  k 0 > n 1000 / k == and if \"symbols the same\" puts end
                end
              end
            end
          end
        end
      end
      n 1000 % ns 1 - == if \"sections the same\" puts end
    end
    e elf_entry f ElfFile.entry@ == if \"entry the same\" puts end
  end
end
word main
  1 argv@ dup strlen file_read ignore let a len in
    a len ElfFile.parse let f in
      f 0 == if format_error puts 1 ret end
      1 argv@ dup strlen elf_open let e in e a f same e elf_free end
      f ElfFile.free
    end
    a len str_free
  end 0 end
" str_cat "-o e" compile-src
    code 0 assert=
    "e" scratch-path cmd_new "e" scratch-path cmd_arg run
    code 0 assert=
    out "symbols the same\nsections the same\nentry the same\n" assert-str=
end

test-each "with every check on, as recorded"
    ( "--check-memory --check-overflow" )
    ( "--check-memory=full" )
    ( "-O3 --check-overflow" )
    let f fn in
        "format_test" "format_hostile_test" "formats_test" 3 for
            let n nn in
                l2s "tests/general/" n nn str_cat ".sl" str_cat cmd_arg "-o" cmd_arg "t" scratch-path cmd_arg f fn args run
                err "error" assert-not-contains code 0 assert=
                "t" scratch-path root 2swap _sup_command run
                err "" assert-str= code 0 assert=
                out "tests/general/" n nn str_cat ".expected" str_cat file_read ignore assert-str=
            end
        end
    end
end

test-each "a length that cannot be over 64 bits costs no check of it"
    ( "u32" "( n 4 - m * 3 shl )" "" )
    ( "u32" "( n 8 / m 3 * + )" "" )
    ( "u64" "( n 4 - )" "seto" )
    ( "u32" "( n n * m * )" "seto" )
    let t tn e en want wantn in
        "a" "format A field n " t tn str_cat " field m u8 field b bytes " str_cat e en str_cat " end\nword main \"\" A.parse drop 0 end" str_cat "--emit-asm -o a.asm" compile-src
        code 0 assert=
        "a.asm" read-scratch wantn if want wantn assert-contains else "seto" assert-not-contains end
    end
end
