# Separate compilation with the compiler under test (support.sl's
# l2c-path): --artifact module writes an object and a NAME.l2i interface;
# a program that imports the interface calls the module's words and links
# the object, with either backend (nasm, native).  The interface is the one
# recorded in tools/goldens/test_modules.json (the scratch directory
# written as <dir>).
#
#   build/l2c tools/l2tests/test_modules.sl -o build/l2tests/test_modules
#   build/l2tests/test_modules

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
    with src srcn in
        l2c src @ srcn @ cmd_arg "--artifact" cmd_arg "module" cmd_arg
        "-o" cmd_arg "geom.o" scratch-path cmd_arg "--no-cache" cmd_arg run
        code 0 != if "the module does not compile:\n" err str_cat fail-test end
        l2c src @ srcn @ cmd_arg "--artifact" cmd_arg "module" cmd_arg "--emit-asm" cmd_arg
        "-o" cmd_arg "geom.asm" scratch-path cmd_arg "--no-cache" cmd_arg run
        code 0 != if "the module's assembly is not written:\n" err str_cat fail-test end
    end
end

test "the interface"
    build-module
    "geom.l2i" read-scratch
    with t tn in
        t @ tn @ "flags \"" assert-contains
        t @ tn @ ":asm hyp2 {" assert-contains
        # (compile-only: not in the object)
        t @ tn @ "helper" assert-not-contains
        "test_modules" "geom.l2i" t @ tn @ scratch "<dir>" replace golden
    end
    "geom.asm" read-scratch
    2dup "extern print_buf" assert-contains
    "dstack: resb" assert-not-contains
end

test-each "a program linking the module" ( "nasm" ) ( "native" )
    build-module
    with b bn in
        b @ bn @ "app.sl" program-source write-scratch "app_" b @ bn @ str_cat scratch-path
    end
    with b bn src srcn exe exen in
        l2c src @ srcn @ cmd_arg "-o" cmd_arg exe @ exen @ cmd_arg "--no-cache" cmd_arg
        "--backend" cmd_arg b @ bn @ cmd_arg run
        code 0 != if "exit " code int>s str_cat ":\n" str_cat out+err str_cat "" assert-str= end
        err "warning" assert-not-contains
        exe @ exen @ cmd_new run
        out "25\n49\nhello from geom\n" assert-str=
    end
end
