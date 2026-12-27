# Separate compilation with the compiler under test (support.sl's
# compiler-path): --artifact module writes an object and a NAME.l2i interface;
# a program that imports the interface calls the module's words and links
# the object, with either backend (nasm, native).  The interface is the one
# recorded in tools/goldens/test_modules.json (the scratch directory
# written as <dir>).
#
#   selfhost/l2s tools/l2tests/test_modules.sl -o build/l2tests/test_modules
#   build/l2tests/test_modules
#
# A --debug module has its own DWARF information, with every backend.

import ./support.sl

#module-source [*] -> [*, addr | len]
# geom.sl: a module of words other programs link in compiled form.
word module-source
    "import stdlib.sl

# A module of words other programs link in compiled form.

#square [* | x] -> [* | y]
word square dup * end

#hyp2 [*, a | b] -> [* | c]
word hyp2 square swap square + end

word greet \"hello from geom\" puts end

word helper 1 end compile-only
"
end

#program-source [*] -> [*, addr | len]
# app.sl: a program calling the module's words through its interface.
word program-source
    "import stdlib.sl
import geom.l2i

word main 3 4 hyp2 puti cr 7 square puti cr greet 0 end
"
end

#build-module [*] -> [*]
# Writes geom.sl to the scratch directory and compiles it as a module
# (from the root, without the cache): geom.o and geom.l2i, then its
# assembly, geom.asm.  The test fails when a compile does.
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
import linux.sl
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
        d dn scratch-path mkdir_p drop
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

#long-source [*] -> [*, addr | len]
# long.sl: a module of 60 words with 200-byte names (each one's global
# line and second label outgrow room sized by the words' count alone), and
# an inline word, whose code is only in its callers (not in the object
# nor the interface).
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
#add [* | n:int] -> [* | n]
:asm add [* | n:int:rax] -> [* | n:rax] {
    add rax, 1
} ;
" write-scratch 2drop
    "asmnames.sl" "import stdlib.sl
import math.sl only next_pow2 isqrt
import asmops.sl as o
private
word mov 5 end
word byte 6 end
#__twice [* | n:int] -> [* | n]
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
import quot.sl
word f q( 5 match [0] => 8 [_] => 9 end puti ) qcall q( 6 match [0] => 8 [_] => 7 end puti cr ) qcall end
" write-scratch 2drop
    "hooks.sl" "import match_name.sl
import hooked.sl
word main f 0 end
" write-scratch
    let src srcn in
        l2s src srcn cmd_arg "--no-cache" cmd_arg "-o" cmd_arg "hooks" scratch-path cmd_arg run code 0 assert=
        "hooks" scratch-path cmd_new run code 0 assert=
        out "97\n" assert-str=
    end
end
