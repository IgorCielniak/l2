# Separate compilation with the compiler under test (support.sl's
# compiler-path): --artifact module writes an object and a NAME.l2i interface;
# a program that imports the interface calls the module's words and links
# the object, with either backend (nasm, native).  The interface is the one
# recorded in tools/l2tests/data/goldens/test_modules.json (the scratch directory
# written as <dir>).
#
#   selfhost/l2s tools/l2tests/test_modules.sl -o build/l2tests/test_modules
#   build/l2tests/test_modules
#
# A --debug module has its own DWARF information, with every backend.

import ./support.sl

# geom.sl: a module of words other programs link in compiled form.
[*] -> [*, addr:ptr | len:int]
word module-source
    "import stdlib.sl

# A module of words other programs link in compiled form.

[* | any] -> [* | y:any]
word square dup * end

[*, a:any | b:any] -> [* | c:any]
word hyp2 square swap square + end

word greet \"hello from geom\" puts end

word helper 1 end compile-only
"
end

# app.sl: a program calling the module's words through its interface.
[*] -> [*, addr:ptr | len:int]
word program-source
    "import stdlib.sl
import geom.l2i

word main 3 4 hyp2 puti cr 7 square puti cr greet 0 end
"
end

# Writes geom.sl to the scratch directory and compiles it as a module
# (from the root, without the cache): geom.o and geom.l2i, then its
# assembly, geom.asm.  The test fails when a compile does.
[*] -> [*]
word build-module
    "geom.sl" module-source write-scratch
    let src srcn in
        l2s src srcn cmd_arg "--artifact" cmd_arg "module" cmd_arg
        "-o" cmd_arg "geom.o" scratch-path cmd_arg "--no-cache" cmd_arg run
        code 0 != if "the module does not compile:\n" err str_cat fail-test end
        l2s src srcn cmd_arg "--artifact" cmd_arg "module" cmd_arg "--emit-asm" cmd_arg
        "-o" cmd_arg "geom.asm" scratch-path cmd_arg "--no-cache" cmd_arg run
        code 0 != if "the module's assembly is not written:\n" err str_cat fail-test end
    end
end

test "effects above the module's words: in the interface without its types and registers"
    "plain.sl" "import stdlib.sl
import core/linux.sl
type Pair (int int)
type Err int error
struct Node field n int end
[*, a:int | b:int] -> [* | int]
word add2 + end
[*, fd:Fd, p:Pair | own q:Node]
    -> [* | Err] || [* | bool]
word odd 2drop drop as int as Err end
[*, f:(int -> int), xs:Node ...] -> [*, ... | ptr|0]
word many 0 end
[*, a:int:rax | int:rbx] -> [* | int:rax]
:asm sub2 {
    sub rax, rbx
} ;
" write-scratch
    let p pn in
        l2s p pn cmd_arg "--artifact" cmd_arg "module" cmd_arg "-o" cmd_arg "plain.o" scratch-path cmd_arg "--no-cache" cmd_arg run
        err "" assert-str= code 0 assert=
    end
    "plain.l2i" read-scratch let i:str in
        i "\n[*, a:int | b:int] -> [* | int]\n:asm add2 {\n" assert-contains
        i "\n[*, fd:any, p:any, any | own q:ptr] -> [* | any] || [* | bool]\n:asm odd {\n" assert-contains
        i "\n[*, a:int | int] -> [* | int]\n:asm sub2 {\n" assert-contains
        i "\n[*, f:(int -> int), ...] -> [*, ... | ptr|0]\n:asm many {\n" assert-contains
    end
    "use.sl" "import stdlib.sl\nimport plain.l2i\nword main 3 4 add2 9 sub2 puti cr 1.5 3 add2 end\n" write-scratch
    l2s -rot cmd_arg "-o" cmd_arg "use" scratch-path cmd_arg "--no-cache" cmd_arg run
    err "'add2' takes a:int, but gets a float" assert-contains
end

test "the interface"
    build-module
    "geom.l2i" read-scratch
    let t tn in
        t tn "flags \"" assert-contains
        t tn ":asm hyp2 {" assert-contains
        # (compile-only: not in the object)
        t tn "helper" assert-not-contains
        "test_modules" "geom.l2i" t tn scratch "<dir>" replace golden
    end
    "geom.asm" read-scratch
    2dup "extern list_capture_sp" assert-contains
    "dstack: resb" assert-not-contains
end

test-each "a program linking the module" ( "nasm" ) ( "native" )
    build-module
    let b bn in
        b bn "app.sl" program-source write-scratch "app_" b bn str_cat scratch-path
    end
    let b bn src srcn exe exen in
        l2s src srcn cmd_arg "-o" cmd_arg exe exen cmd_arg "--no-cache" cmd_arg
        "--backend" cmd_arg b bn cmd_arg run
        code 0 != if "exit " code int>s str_cat ":\n" str_cat out+err str_cat "" assert-str= end
        err "warning" assert-not-contains
        exe exen cmd_new run
        out "25\n49\nhello from geom\n" assert-str=
    end
end

# A --debug module carries its DWARF information (the own assembler's, or
# nasm's -g): the program linking it has the module's source lines.  (Each
# backend in a directory of its own, its temp directory there: the variants
# run at once.)
@timeout 300000
test-each "a --debug module: its source lines in the program" ( "nasm" ) ( "native" )
    "gdb" have? not if "gdb is not installed" skip-test end
    "dbg_" 2swap str_cat
    let d dn in
        d dn scratch-path mkdir_p ignore
        d dn "geom.sl" path_join module-source write-scratch
        d dn "app.sl" path_join program-source write-scratch
        d dn "app" path_join scratch-path
        d dn "t" path_join scratch-path
        d 4 + dn 4 -
        let ms msn as asn exe exen t tn b bn in
            l2s ms msn cmd_arg "--artifact" cmd_arg "module" cmd_arg "--debug" cmd_arg
            "-o" cmd_arg d dn "geom.o" path_join scratch-path cmd_arg "--no-cache" cmd_arg
            "--backend" cmd_arg b bn cmd_arg "--temp-dir" cmd_arg t tn cmd_arg run
            code 0 != if "the module does not compile:\n" err str_cat fail-test end
            out "using nasm" assert-not-contains
            l2s as asn cmd_arg "--debug" cmd_arg "-o" cmd_arg exe exen cmd_arg "--no-cache" cmd_arg
            "--backend" cmd_arg b bn cmd_arg "--temp-dir" cmd_arg t tn cmd_arg run
            code 0 != if "exit " code int>s str_cat ":\n" str_cat out+err str_cat "" assert-str= end
            exe exen cmd_new run
            out "25\n49\nhello from geom\n" assert-str=
            "gdb" cmd_new "-batch" cmd_arg "-ex" cmd_arg "info line l2m_geom_w_square" cmd_arg
            exe exen cmd_arg run
            out "Line 6 of \"" assert-contains
            out "geom.sl\"" assert-contains
        end
    end
end

# long.sl: a module of 60 words with 200-byte names (each one's global
# line and second label outgrow room sized by the words' count alone), and
# an inline word, whose code is only in its callers (not in the object
# nor the interface).
[*] -> [*, addr:ptr | len:int]
word long-source
    "import stdlib.sl\ninline word bump 1 + end\nword user 41 bump end\n"
    "x-" 100 str_repeat
    let pre pren in
        60 for i in
            "word " pre pren str_cat i int>s str_cat " " str_cat i int>s str_cat " end\n" str_cat
            str_cat
        end
    end
end

test "a module of long names, with an inline word"
    "long.sl" long-source write-scratch
    let src srcn in
        l2s src srcn cmd_arg "--artifact module -o" args "long.o" scratch-path cmd_arg "--no-cache" cmd_arg run
        code 0 != if "the module does not compile:\n" err str_cat fail-test end
    end
    "long.l2i" read-scratch
    2dup "user" assert-contains
    "bump" assert-not-contains
    "app.sl" "import stdlib.sl\nimport long.l2i\nword main user puti cr " "x-" 100 str_repeat str_cat
    "59 puti cr 0 end\n" str_cat write-scratch
    let src srcn in
        l2s src srcn cmd_arg "-o" cmd_arg "app" scratch-path cmd_arg "--no-cache" cmd_arg run
        code 0 != if "exit " code int>s str_cat ":\n" str_cat out+err str_cat "" assert-str= end
        "app" scratch-path cmd_new run
        out "42\n59\n" assert-str=
    end
end

test "a file whose name begins with a dot or a digit: its private callback"
    # (an editor's or a tool's copy of a file is .NAME.sl)
    2 for i in
        i if ".part.sl" else "3d.sl" end
        "import stdlib.sl\ncallback void __on_sig(int sig)\nword __on_sig puti cr end\nword main &__on_sig drop 7 __on_sig 0 end\n" write-scratch
        let src srcn in
            l2s src srcn cmd_arg "-o" cmd_arg "app" scratch-path cmd_arg "--no-cache" cmd_arg run
            code 0 != if "exit " code int>s str_cat ":\n" str_cat out+err str_cat "" assert-str= end
        end
        "app" scratch-path cmd_new run
        out "7\n" assert-str=
    end
end

# A word with an instruction's or a register's name, hidden by `only`, an alias
# or `private`: the assembly that has it is as it was.
test "hidden words named as an instruction"
    "asmops.sl" "word r12 3 end
[* | n:int:rax] -> [* | n:int:rax]
:asm add {
    add rax, 1
} ;
" write-scratch 2drop
    "asmnames.sl" "import stdlib.sl
import math.sl only next_pow2 isqrt
import asmops.sl as o
private
word mov 5 end
word byte 6 end
[* | n:int] -> [* | n:int]
:asm __twice { mov rax, [r12]       ; add, mov
  add [r12], rax } ;
end
word main 5 next_pow2 puti 50 isqrt puti 4 o.add puti o.r12 puti 4 __twice puti mov puti byte puti cr 0 end
" write-scratch
    let src srcn in
        l2s src srcn cmd_arg "--no-cache" cmd_arg "-o" cmd_arg "asmnames" scratch-path cmd_arg run code 0 assert=
        "asmnames" scratch-path cmd_new run code 0 assert=
        out "8753856\n" assert-str=
    end
end

# A quotation's word is read at the input's end: a token hook that goes back in
# it stays in that text.
test "a hook that goes back in quotations"
    "hooked.sl" "import stdlib.sl
import lang/quot.sl
word f q( 5 match [0] => 8 [_] => 9 end puti ) qcall q( 6 match [0] => 8 [_] => 7 end puti cr ) qcall end
" write-scratch 2drop
    "hooks.sl" "import lang/match_name.sl
import hooked.sl
word main f 0 end
" write-scratch
    let src srcn in
        l2s src srcn cmd_arg "--no-cache" cmd_arg "-o" cmd_arg "hooks" scratch-path cmd_arg run code 0 assert=
        "hooks" scratch-path cmd_new run code 0 assert=
        out "97\n" assert-str=
    end
end

# A match's own patterns are names of the library that makes them: a prefix, an
# `only` and a private block hold for them, and for the module itself.
test "patterns of a match through every kind of import"
    "patlib.sl" "import lang/match_pattern.sl
[* | n:int] -> [* | bool]
word odd? 2 % 0 != end
match-pattern odd int odd?
[* | n:int] -> [*]
word show match [odd] => 1 puti [_] => 0 puti end end
private
match-pattern three int three?
[* | n:int] -> [* | bool]
word three? 3 == end
end
" write-scratch 2drop
    "patmain.sl" "import stdlib.sl
import patlib.sl as M
import lang/match_pattern.sl as P
import lang/match_name.sl as N
[* | n:int] -> [*]
word w match [M.odd] => 2 puti [P.above 7 c] => c puti [_] => 3 puti end end
word main 9 w 2 w 8 w 3 M.show 4 M.show cr 0 end
" write-scratch
    "patonly.sl" "import stdlib.sl
import patlib.sl only odd show
[* | n:int] -> [*]
word w match [odd] => 2 puti [_] => 3 puti end end
word main 9 w 2 w 3 show cr 0 end
" write-scratch
    "pathidden.sl" "import stdlib.sl
import patlib.sl
[* | n:int] -> [*]
word w match [three] => 2 puti [_] => 3 puti end end
word main 9 w 0 end
" write-scratch
    let main:str only_:str hidden:str in
        l2s main cmd_arg "--no-cache" cmd_arg "-o" cmd_arg "patmain" scratch-path cmd_arg run code 0 assert=
        "patmain" scratch-path cmd_new run out "23810\n" assert-str=
        l2s only_ cmd_arg "--no-cache" cmd_arg "-o" cmd_arg "patonly" scratch-path cmd_arg run code 0 assert=
        "patonly" scratch-path cmd_new run out "231\n" assert-str=
        l2s hidden cmd_arg "--no-cache" cmd_arg "-o" cmd_arg "pathidden" scratch-path cmd_arg run code 1 assert=
        err "'three' is not a value" assert-contains
    end
end

# A file's own word `q` and a local `q` in it, a struct's field named `word`: a prefix (and a
# private name's) goes to the word alone.
test "locals and fields with the names of a prefixed file's words"
    "loclib.sl" "import stdlib.sl
struct Pt field word int field macro int end
[*] -> [* | int]
word q 100 end
[*] -> [* | int]
word n 200 end
[* | a:int] -> [* | int]
word f let q in q 1 + q! q end end
[* | a:int] -> [* | int]
word g
    let q:int in
        3 for n in n q+! end
        q
    end
    q +
    n +
end
[* | a:int] -> [* | int]
word h dup let a q in
    a if
        q 1 +
    else 0 end
end end
[*] -> [* | int]
word k q n + end
[* | a:Pt] -> [* | int]
word m let n:Pt in n.word@ n.macro@ + end end
[*] -> [* | int]
word __z 7 end
[*] -> [* | int]
word z 1 let __z in __z 1 + end __zz + end
[*] -> [* | int]
word __zz __z end
" write-scratch 2drop
    "locpre.sl" "import stdlib.sl
import loclib.sl as L
word main 5 L.f puti cr 5 L.g puti cr 5 L.h puti cr L.k puti cr L.z puti cr [ 0 0 0 ] dup 3 L.Pt.word! dup 4 L.Pt.macro! L.m puti cr 0 end
" write-scratch
    "locplain.sl" "import stdlib.sl
import loclib.sl
word main 5 f puti cr 5 g puti cr 5 h puti cr k puti cr z puti cr [ 0 0 0 ] dup 3 Pt.word! dup 4 Pt.macro! m puti cr 0 end
" write-scratch
    let pre:str plain:str in
        l2s pre cmd_arg "--no-cache" cmd_arg "-o" cmd_arg "locpre" scratch-path cmd_arg run code 0 assert=
        "locpre" scratch-path cmd_new run out let a:str in
            l2s plain cmd_arg "--no-cache" cmd_arg "-o" cmd_arg "locplain" scratch-path cmd_arg run code 0 assert=
            "locplain" scratch-path cmd_new run out a assert-str=
            a "6\n308\n6\n300\n9\n7\n" assert-str=
        end
    end
end

# (modifier_words.sl is the compiler's own text; the async ones take the place of other
# modules' words, which a prefix undoes; fn.sl reads the text itself, and the words NAME_bpf
# that packets.sl uses are in no text)
const NOT_PREFIXED "core/modifier_words.sl async_test.sl async_uring.sl lang/fn.sl bpf/packets.sl"

test "each module of the library under a prefix"
    library-files let l in
        256 strbuf_new let bad in
            l strlist_len for i in
                l i strlist_get let n:str in
                    NOT_PREFIXED split_ws n strlist_contains? if continue end
                    "underprefix.sl" "import stdlib.sl\nimport " n str_cat " as P
[* | n:int] -> [*]
word w let n in n match [5] => 1 puti [_] => 2 puti end n 3 > if 3 puti end end end
word main 5 w 0 end
" str_cat write-scratch let src:str in
                        l2s src cmd_arg "--no-cache" cmd_arg "--check" cmd_arg run
                        code 0 != if bad n strbuf_append " " strbuf_append bad! end
                    end
                end
            end
            bad strbuf_str "" assert-str=
        end
    end
end

# What such a word makes (a page's code, a routes' check) names the words of its own file.
test "a library whose words make code, under a prefix"
    "madeunder.sl" "import web/server.sl
import strbuf.sl
import web/html.sl as H
import web/routes.sl as W
H.page hi(n:int, s:str)
    <b title=\"{s}\">{n}</b>{n 3 > if} <i>x</i>{end}
end
[*, x:HttpExchange | n:int] -> [*]
word answer 2drop end
W.routes site
    GET /{n:int} answer
end
word main 100 strbuf_new let sb in 5 \"a<b\" sb hi sb strbuf_str puts end 0 end
" write-scratch let src:str in
        l2s src cmd_arg "--no-cache" cmd_arg "-o" cmd_arg "madeunder" scratch-path cmd_arg run code 0 assert=
        "madeunder" scratch-path cmd_new run out "<b title=\"a&lt;b\">5</b> <i>x</i>\n" assert-str=
    end
end

test "a line in a string that looks like a page opens none"
    "inquotes.sl" "import web/html.sl
word main \"import web/html.sl
page hi(n:int)
    <b>{n}</b>
end
\" puts 0 end
" write-scratch let src:str in
        l2s src cmd_arg "--no-cache" cmd_arg "-o" cmd_arg "inquotes" scratch-path cmd_arg run code 0 assert=
        "inquotes" scratch-path cmd_new run out "import web/html.sl\npage hi(n:int)\n    <b>{n}</b>\nend\n\n" assert-str=
    end
end
