# typeinfo.sl: a table only where it is asked for (the same program without),
# --type-info, the format read from the file, the errors, the REPL.
#
#   tools/l2tests/run.sh tools/l2tests/test_typeinfo.sl

import ./support.sl
import ../../stdlib/lang/typetable.sl

const HEAD "import stdlib.sl
import lang/enum.sl
import strbuf.sl
import str.sl
import float.sl
"
const TYPES "struct Point field x i32 field y i32 end
enum Color red green 5 blue end
struct Line field from Point field to Point field c Color field next Line* end
"
const MAIN "word main 0 end\n"

# Compiles HEAD (5 lines) and the source with the arguments (split at
# spaces) to the scratch file `name`.
[*, name:ptr, name_len:int, src:ptr, src_len:int, args:ptr | args_len:int] -> [*]
word compile-src
    let n nn s sn a an in
        "p.sl" HEAD s sn str_cat write-scratch
        let p pn in
            scratch l2s-in p pn cmd_arg "--no-cache" cmd_arg "-o" cmd_arg n nn cmd_arg a an args run
        end
    end
end

[*, name:ptr, name_len:int, src:ptr, src_len:int, args:ptr | args_len:int] -> [*]
word compile-ok compile-src err "" assert-str= code 0 assert= end

test-each "the program is the same without type info" ( "" ) ( "-O2" ) ( "-O3" ) ( "--pie" )
    let a an in
        "plain" TYPES MAIN str_cat a an compile-ok
        "imported" "import lang/typeinfo.sl\n" TYPES str_cat MAIN str_cat a an compile-ok
        "plain" read-scratch "imported" read-scratch streq 1 assert=
        "asked" "import lang/typeinfo.sl\n" TYPES str_cat "type-info Line\n" str_cat MAIN str_cat a an compile-ok
        "plain" read-scratch "asked" read-scratch streq 0 assert=
        "asked" read-scratch "L2TI" contains? 1 assert=
        "plain" read-scratch "L2TI" contains? 0 assert=
    end
end

# The table in the program's file.
[*, name:ptr | name_len:int] -> [* | table:TypeTable]
word table-of
    read-scratch tt_in_bytes dup 0 != 1 assert=
end

# Its types' names, a space after each.
[* | table:TypeTable] -> [*, addr:ptr | len:int]
word names-of
    64 strbuf_new let t sb in
        t tt_count for i in t i tt_at type_name let a n in sb a n strbuf_append 32 strbuf_append_char sb! end end
        sb strbuf_detach
    end
end

test-each "the types asked for and those they hold" ( "type-info Point" "Point " ) ( "type-info Line" "Line Point Color " )
        ( "type-info Color Point" "Color Point " ) ( "type-info Point\ntype-info Point Color" "Point Color " )
        ( "struct Q field p Line* end type-info" "Q " )
    let a an want wn in
        "t" "import lang/typeinfo.sl\n" TYPES str_cat a an str_cat "\n" str_cat MAIN str_cat "" compile-ok
        "t" table-of names-of want wn assert-str=
    end
end

test "--type-info: all types of the program's files, and typetable.sl reads them in the file"
    "t" TYPES MAIN str_cat "--type-info" compile-ok
    "t" table-of let t:TypeTable in
        t names-of "Point Line Color " assert-str=
        t.magic@ TT_MAGIC assert= t.version@ TT_VERSION assert=
        t "Line" tt_find let l in
            l type_form TF_STRUCT assert= l type_size 32 assert= l type_len 4 assert=
            l "to" type_member_find let m in
                m member_offset 8 assert= m member_size 8 assert= m member_what TM_STRUCT assert= m member_count -1 assert=
                m member_type type_name "Point" assert-str=
            end
            l "c" type_member_find member_kind "Color" assert-str=
            l "next" type_member_find let m in
                m member_what TM_PTR assert= m member_kind "Line*" assert-str= m member_type l assert=
            end
        end
        t "Color" tt_find 5 type_member_of member_name "green" assert-str=
        t "Pt" tt_find 0 assert= t 3 tt_at 0 assert= t -1 tt_at 0 assert=
    end
end

test "--type-info and typeinfo.sl in one program"
    "t" "import lang/typeinfo.sl\nstruct P field x i32 end
word main
    P.size alloc as P let p in p 4 P.x! p type-of P print_any p P.size free end
    type_count puti cr 0
end
" "--type-info" compile-ok
    "t" scratch-path cmd_new run out "P(x: 4)\n1\n" assert-str=
end

test-each "errors" ( "word f type-of Point type_name puts end" "type-of: 'Point' has no type info: write `type-info Point` after it, or compile with --type-info" "10:16" )
        ( "type-info Point\nword f type-of Color type_name puts end" "type-of: 'Color' has no type info: write `type-info Color` after it, or compile with --type-info" "11:16" )
        ( "word f type-of Nope type_name puts end" "type-of: 'Nope' is no struct, enum, bits type or variant" "10:16" )
        ( "type-info int" "type-info: 'int' is no struct, enum, bits type or variant" "10:11" )
        ( "type-info Point Nope" "type-info: 'Nope' is no struct, enum, bits type or variant" "10:17" )
    let s sn m mn at atn in
        "t" "import lang/typeinfo.sl\n" TYPES str_cat s sn str_cat "\n" str_cat MAIN str_cat "" compile-src
        code 1 assert=
        err "error[type-info-invalid]: " m mn str_cat "\n" str_cat assert-contains
        err "p.sl:" at atn str_cat "\n" str_cat assert-contains
    end
end

test-each "the table read by a program that asked for none"
        ( "\"Point\" type_find" "type_find" "10:19" ) ( "type_count" "type_count" "10:11" ) ( "0 type_at" "type_at" "10:13" )
    let s sn w wn at atn in
        "t" "import lang/typeinfo.sl\n" TYPES str_cat "word main " str_cat s sn str_cat " end\n" str_cat "" compile-src
        code 1 assert=
        err "error[type-info-invalid]: " w wn str_cat ": no type has type info: write `type-info NAME` after a type, or compile with --type-info\n" str_cat assert-contains
        err "p.sl:" at atn str_cat "\n" str_cat assert-contains
    end
end

test-each "imported and not used: a table of no types where the words that read it are kept" ( "--no-dce" ) ( "--artifact obj" ) ( "--artifact shared" )
    let o on in
        "t" "import lang/typeinfo.sl\n" MAIN str_cat o on compile-ok
        "t" table-of names-of "" assert-str=
    end
end

test "type-info with no type before it"
    "t" "import lang/typeinfo.sl\ntype-info\nword main 0 end\n" "" compile-src
    code 1 assert= err "type-info: no type of this file before it; name one: type-info NAME\n" assert-contains
end

test "types a derive or a template makes later"
    "t" "import lang/typeinfo.sl
import lang/template.sl
template Pair(T) struct Pair field a T field b T end end
make Ints Pair(int)
type-info Ints
word main Ints.size alloc as Ints let p in p 1 Ints.a! p 2 Ints.b! p type-of Ints print_any p Ints.size free end 0 end
" "" compile-ok
    "t" scratch-path cmd_new run out "Ints(a: 1, b: 2)\n" assert-str=
end

test "in the REPL the table grows with each type-info"
    "in" "import lang/typeinfo.sl
import lang/enum.sl
struct Pt field x i32 field y i32 end type-info
Pt.size alloc
dup 5 Pt.y!
type-of Pt print_any
enum Col red blue end type-info
Col.blue type-of Col print_any
type_count
type-of Pt type_len
:stack
type-of Nope
" write-scratch let p pn in
        scratch l2s-in "--repl" cmd_arg p pn file_read ignore cmd_stdin run
    end
    out "Pt(x: 0, y: 5)\n" assert-contains out "Col.blue\n" assert-contains out "<2> 2:int 2:int" assert-contains
    out+err "'Nope' is no struct" assert-contains
end
