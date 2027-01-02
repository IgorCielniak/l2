# The compiler under test's (support.sl's compiler-path) build cache and
# incremental steps:
#
# * The whole assembly of a compile is kept in <temp>/.l2cache/l2s.  It is used again only for the same options (-D, -I,
#   code generation switches), while every file the compile read is
#   unchanged (an edit that keeps the size and modification time counts)
#   and no file was created where an import looked for one (a file
#   shadowing an import, a retargeted symlink).  A header a cimport'd
#   header includes is an input too.
# * A compile that ran compile-time code with effects (`compile-time`) or
#   reported warnings is not cached.
# * The .asm is rewritten only when its text changes, nasm runs only when
#   it did, and the linker only when its inputs changed ("is up to date").
#   --force rebuilds everything, --no-cache skips the cache, --clean removes
#   the temp directory.
#
# Each test builds in its scratch directory (prog.sl importing
# inc/helper.sl, the build directory build/), from the root.
#
#   selfhost/l2s tools/l2tests/test_c_build_cache.sl -o build/l2tests/test_c_build_cache
#   build/l2tests/test_c_build_cache

import ./tools_support.sl

# Writes prog.sl, which takes its helper from inc/helper.sl unless FOO is
# defined, and inc/helper.sl.
[*] -> [*]
word setup
    "inc" mkdir-scratch 2drop
    "inc/helper.sl" "word helper \"inc helper\" puts end\n" write-scratch 2drop
    "prog.sl" "import stdlib.sl
import helper.sl
ifdef FOO
word msg \"with FOO\" puts end
elsedef
word msg helper end
endif
word main msg 0 end
" write-scratch 2drop
end

# The compiler, in the root, building SOURCE (in the scratch directory)
# into prog with build/ as its temp directory, INC (a directory of the
# scratch directory) on the include path, -v 1 and the EXTRA arguments
# (split at spaces).
[*, source:ptr, source_len:int, inc:ptr, inc_len:int, extra:ptr | extra_len:int] -> [* | cmd:ptr]
word build-cmd
    let s sn d dn e en in
        l2s s sn scratch-path cmd_arg
        "-o" cmd_arg "prog" scratch-path cmd_arg
        "--temp-dir" cmd_arg "build" scratch-path cmd_arg
        "-I" cmd_arg d dn scratch-path cmd_arg
        "-v 1" args e en args
    end
end

# Builds SOURCE with inc/ on the include path and the EXTRA arguments; it
# must succeed.
[*, source:ptr, source_len:int, extra:ptr | extra_len:int] -> [*]
word build-of
    let s sn e en in s sn "inc" e en build-cmd run ok end
end

# Builds prog.sl with the EXTRA arguments; it must succeed.
[*, extra:ptr | extra_len:int] -> [*]
word build "prog.sl" 2swap build-of end

# What the program built prints.
[*] -> [*, addr:ptr | len:int]
word prog-out "prog" exe-out end

# The assembly the last build wrote (build/prog.asm).
[*] -> [*, addr:ptr | len:int]
word build-asm "build/prog.asm" read-scratch end

test "an identical compile hits and matches a forced one"
    setup
    "" build v1-hit? assert-false
    "" build v1-hit? assert-true
    out "is up to date" assert-contains
    prog-out "inc helper\n" assert-str=
    build-asm
    let cached cn in
        "--force" build v1-hit? assert-false
        out "[info] built" assert-contains
        build-asm cached cn assert-str=
    end
end

test "the options are part of the key"
    setup
    "" build
    "-D FOO" build v1-hit? assert-false
    prog-out "with FOO\n" assert-str=
    # each option set keeps its own entry: going back hits
    "" build v1-hit? assert-true
    prog-out "inc helper\n" assert-str=
    "-O0" build v1-hit? assert-false
    "--no-stack-check" build v1-hit? assert-false
    # another include directory
    "other" mkdir-scratch 2drop
    "other/helper.sl" "word helper \"other helper\" puts end\n" write-scratch 2drop
    "prog.sl" "other" "" build-cmd run
    v1-hit? assert-false
    prog-out "other helper\n" assert-str=
end

test "an edit keeping the size and modification time is noticed"
    setup
    "" build
    # (cp -p keeps the times; touch -r gives them back after the edit)
    "cp -p inc/helper.sl times" sh-ok
    "inc/helper.sl" "word helper \"INC helper\" puts end\n" write-scratch 2drop
    "touch -r times inc/helper.sl" sh-ok
    "" build v1-hit? assert-false
    prog-out "INC helper\n" assert-str=
end

test "a touched but unchanged file still hits"
    setup
    "" build
    "touch inc/helper.sl" sh-ok
    "" build v1-hit? assert-true
end

test "a new file shadowing an import is noticed"
    setup
    "" build
    "helper.sl" "word helper \"local helper\" puts end\n" write-scratch 2drop
    "" build v1-hit? assert-false
    prog-out "local helper\n" assert-str=
end

test "a retargeted symlink is noticed"
    setup
    "inc/a.sl" "word helper \"from a\" puts end\n" write-scratch 2drop
    "inc/b.sl" "word helper \"from b\" puts end\n" write-scratch 2drop
    "a.sl" "inc/helper.sl" symlink
    "" build
    prog-out "from a\n" assert-str=
    "b.sl" "inc/helper.sl" symlink
    "" build v1-hit? assert-false
    prog-out "from b\n" assert-str=
end

test "a header a cimport'd header includes is an input"
    "cc" have? not if "needs cc for cimport" skip-test end
    setup
    "inner.h" "int inner_one(int x);\n" write-scratch 2drop
    "outer.h" "#include \"inner.h\"\n" write-scratch 2drop
    "c.sl" "import stdlib.sl\ncimport \"outer.h\"\nword main 0 end\n" write-scratch 2drop
    "c.sl" "" build-of
    "c.sl" "" build-of v1-hit? assert-true
    "inner.h" "int inner_one(int x);\nint inner_two(int x);\n" write-scratch 2drop
    "c.sl" "" build-of v1-hit? assert-false
end

test "compile-time effects are not cached"
    setup
    "ct.sl" "import stdlib.sl\nword hello \"compile time\" puts end\ncompile-time hello\nword main 0 end\n"
    write-scratch 2drop
    "ct.sl" "" build-of
    out "compile time" assert-contains
    "ct.sl" "" build-of
    v1-hit? assert-false
    out "compile time" assert-contains
end

test "warnings are reported again"
    setup
    "w.sl" "import stdlib.sl\nword twice 1 drop end\nword twice 2 drop end\nword main 0 end\n"
    write-scratch 2drop
    "w.sl" "-W redefine" build-of
    err "redefining word twice" assert-contains
    "w.sl" "-W redefine" build-of
    err "redefining word twice" assert-contains
    v1-hit? assert-true
end

test "--force keeps no cache"
    setup
    "--force" build v1-hit? assert-false
    "build/.l2cache" scratch-path exists? assert-false
    "" build v1-hit? assert-false
end

test "--no-cache and --clean"
    setup
    "" build
    "--no-cache" build v1-hit? assert-false
    "build/.l2cache/" "l2s" str_cat scratch-path is_dir? assert-true
    l2s "--clean" cmd_arg "--temp-dir" cmd_arg "build" scratch-path cmd_arg run
    code 0 assert=
    out "the build cache from " "build" scratch-path str_cat assert-contains
    "build" scratch-path exists? assert-false
    l2s "--clean" cmd_arg "--temp-dir" cmd_arg "build" scratch-path cmd_arg run
    out "does not exist" assert-contains
end

# The modification times (in ns) of build/prog.o and prog, those that
# exist (the object nasm writes: l2s's own assembler makes the executable
# without one), as a string.
[*] -> [*, addr:ptr | len:int]
word mtimes
    ""
    "build/prog.o" scratch-path 2dup exists? if file_mtime_ns 0 assert= int>s str_cat " " str_cat else 2drop end
    "prog" scratch-path 2dup exists? if file_mtime_ns 0 assert= int>s str_cat else 2drop end
end

test "an unchanged build skips nasm and the linker"
    setup
    "" build
    mtimes
    let before bn in
        # compiles again: the same assembly
        "--no-cache" build
        out "is up to date" assert-contains
        mtimes before bn assert-str=
    end
    "prog" scratch-path unlink ignore
    "" build
    out "[info] built" assert-contains
end

# A hit does not read the source: its flags line's -L, -l and -o apply
# all the same.
test "another file in the output's place is replaced"
    setup
    "prog.sl" "" build-of
    "prog" "#!/bin/sh\necho another\n" write-scratch 2drop
    "prog.sl" "--no-cache" build-of
    out "[info] built" assert-contains
    "prog" scratch-path cmd_new run
    out "inc helper\n" assert-str=
    "prog.sl" "" build-of
    out "is up to date" assert-contains
end

test "the flags line applies on a hit"
    "cc" have? not if "needs cc for the library" skip-test end
    "twice.c" "long twice(long x) { return 2 * x; }\n" write-scratch 2drop
    "cc -shared -fPIC -o libtwice.so twice.c" sh-ok
    "f.sl"
    "import stdlib.sl\nflags \"-L " scratch str_cat " -l twice -o " str_cat "flagged" scratch-path str_cat
    "\"\nextern long twice(long x)\nword main 21 twice puti cr 0 end\n" str_cat
    write-scratch
    let src sn in
        ""
        2 for
            l2s src sn cmd_arg "--temp-dir" cmd_arg "build" scratch-path cmd_arg "-v 1" args run ok
            v1-hit? +flag
            "flagged" prog "LD_LIBRARY_PATH" scratch cmd_env run
            out "42\n" assert-str=
            "flagged" scratch-path unlink ignore
        end
        "01" assert-str=
    end
end

# A library a flags line's -l names by its path is among the output's
# inputs: changed, the program is linked again.
test "a library the flags line links changed: linked again"
    "cc" have? not if "needs cc for the library" skip-test end
    "ar" have? not if "needs ar for the library" skip-test end
    "lib.sl"
    "import stdlib.sl\nflags \"-l ./libk.a -o " "lprog" scratch-path str_cat
    "\"\nextern long k(long x)\nword main 21 k puti cr 0 end\n" str_cat
    write-scratch
    let src sn in
        "k.c" "long k(long x) { return 2 * x; }\n" write-scratch 2drop
        "cc -c -o k.o k.c && ar rcs libk.a k.o" sh-ok
        l2s src sn cmd_arg "--temp-dir" cmd_arg "build" scratch-path cmd_arg run ok
        "lprog" prog run out "42\n" assert-str=
        l2s src sn cmd_arg "--temp-dir" cmd_arg "build" scratch-path cmd_arg "--no-cache" cmd_arg run ok
        out "is up to date" assert-contains
        "k.c" "long k(long x) { return 3 * x; }\n" write-scratch 2drop
        "sleep 0.01; cc -c -o k.o k.c && rm -f libk.a && ar rcs libk.a k.o" sh-ok
        l2s src sn cmd_arg "--temp-dir" cmd_arg "build" scratch-path cmd_arg "--no-cache" cmd_arg run ok
        out "is up to date" assert-not-contains
        "lprog" prog run out "63\n" assert-str=
    end
end

# Builds geo.sl with -lgeom, looked for in one/ and then two/.
[*] -> [*]
word geo-build
    l2s "geo.sl" scratch-path cmd_arg "-o" cmd_arg "geo" scratch-path cmd_arg
    "--temp-dir" cmd_arg "build" scratch-path cmd_arg
    "-L" cmd_arg "one" scratch-path cmd_arg "-L" cmd_arg "two" scratch-path cmd_arg "-lgeom" cmd_arg
    "-Wl,-rpath," "one" scratch-path str_cat ":" str_cat "two" scratch-path str_cat cmd_arg
    run ok
end

# A -l's library is found in directories: the output is linked again when
# the name stands for another file, or its file changed.
test "a -l that stands for another file now, or a changed one: linked again"
    "cc" have? not if "needs cc for the library" skip-test end
    "ar" have? not if "needs ar for the library" skip-test end
    "geo.sl" "import stdlib.sl\nextern long geo()\nword main geo puti cr 0 end\n" write-scratch 2drop
    "geo.c" "long geo(void) { return VALUE; }\n" write-scratch 2drop
    "mkdir one two && cc -DVALUE=1 -c -o one.o geo.c && ar rcs two/libgeom.a one.o" sh-ok
    geo-build out "is up to date" assert-not-contains
    "geo" exe-out "1\n" assert-str=
    geo-build out "is up to date" assert-contains
    # the archive made again, with another function
    "sleep 0.01; cc -DVALUE=2 -c -o two.o geo.c && rm -f two/libgeom.a && ar rcs two/libgeom.a two.o" sh-ok
    geo-build out "is up to date" assert-not-contains
    "geo" exe-out "2\n" assert-str=
    geo-build out "is up to date" assert-contains
    # a shared library beside it, which the linker takes first
    "cc -DVALUE=3 -shared -fPIC -o two/libgeom.so geo.c" sh-ok
    geo-build out "is up to date" assert-not-contains
    "geo" exe-out "3\n" assert-str=
    geo-build out "is up to date" assert-contains
    # one in a directory looked in before
    "cc -DVALUE=4 -shared -fPIC -o one/libgeom.so geo.c" sh-ok
    geo-build out "is up to date" assert-not-contains
    "geo" exe-out "4\n" assert-str=
    geo-build out "is up to date" assert-contains
end

test "runs are not cached"
    setup
    "" build
    l2s "prog.sl" scratch-path cmd_arg "--script --temp-dir" args "build" scratch-path cmd_arg
    "-I" cmd_arg "inc" scratch-path cmd_arg "-v 1" args run
    code 0 assert=
    v1-hit? assert-false
    out "inc helper" assert-contains
end
