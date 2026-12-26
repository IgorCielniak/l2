# The compiler's build cache, in the compiler under test (support.sl's
# compiler-path): one entry per option set (switching options back and forth
# hits), L2_CACHE_DIR (a shared cache), the size limit (L2_CACHE_MAX_MB,
# least recently used first), and reproducible builds: the same program
# gives byte-identical executables whatever the build directory or output
# name, with either backend.  Also what compile-time code reads of the
# environment.  Each test builds in its scratch directory,
# with its cache there.
#
#   selfhost/l2s tools/l2tests/test_build_cache.sl -o build/l2tests/test_build_cache
#   build/l2tests/test_build_cache

import ./tools_support.sl

#program [*] -> [*]
# Writes p.sl, the program the tests build, to the scratch directory.
word program
    "p.sl" "import stdlib.sl\nword sq dup * end\nword main 7 sq puti cr 0 end\n" write-scratch 2drop
end

#build [*, args | args_len] -> [*]
# Builds p.sl in the scratch directory with the arguments, without
# L2_CACHE_DIR (the cache is the build directory's own); it must succeed.
word build
    "p.sl " 2swap str_cat comp-cmd "L2_CACHE_DIR" cmd_unset_env run ok
end

#build-shared [*, args, args_len, cache | cache_len] -> [*]
# Builds p.sl with the arguments and L2_CACHE_DIR set to CACHE (in the
# scratch directory); it must succeed.
word build-shared
    let a an c cn in
        "p.sl " a an str_cat comp-cmd "L2_CACHE_DIR" c cn scratch-path cmd_env run ok
    end
end

test "one entry per option set"
    program
    "--temp-dir t -v 1 -o x" let t tn in
        ""
        t tn build hit? +flag
        t tn " -O0" str_cat build hit? +flag
        t tn build hit? +flag
        t tn " -O0" str_cat build hit? +flag
        "0011" assert-str=
    end
end

global asm-count

#asm-in? [*, path, path_len | type] -> [*]
# A walk's visitor: counts the .asm files (in the global asm-count).
word asm-in?
    drop ".asm" ends_with? if asm-count 1 +! end
end

test "a shared cache directory"
    program
    "--temp-dir a -v 1 -o x" "shared" build-shared hit? assert-false
    # another build directory, the same shared cache
    "--temp-dir b -v 1 -o x" "shared" build-shared hit? assert-true
    0 asm-count!
    "shared" scratch-path q( asm-in? ) walk drop
    asm-count @ 0 assert>
    "b/.l2cache" scratch-path exists? assert-false
end

test "the size limit drops the least recently used first"
    program
    # three old 1 MB entries in the target's directory of the cache
    "lru/" "l2s" str_cat mkdir-scratch
    let sub subn in
        3 upto
            let i in
                sub subn "old" i int>s str_cat ".asm" str_cat path_join
                2dup 1048576 alloc 1048576 2dup 120 memset file_write drop
                1000000 i + set-mtime
            end
        end
        "p.sl --temp-dir c -o x" comp-cmd
        "L2_CACHE_DIR" "lru" scratch-path cmd_env "L2_CACHE_MAX_MB" "1" cmd_env run ok
        sub subn listdir
        let dl in
            0 0
            dl dl_len upto
                dl swap dl_name
                let nm nmn in
                    nm nmn "old" starts_with? if swap 1 + swap end
                    nm nmn ".asm" ends_with? if 1 + end
                end
            end
            # (no old entry is left, and the new one is there)
            0 assert>
            0 assert=
        end
    end
end

# The executables of two builds (each in a build directory of its own)
# are the same bytes, with each backend.
test-each "reproducible executables" ( "nasm" ) ( "native" )
    let b bn in
        program
        2 upto
            let i in
                "--no-cache --backend " b bn str_cat
                " --temp-dir r" str_cat i int>s str_cat
                " -o bin" str_cat i int>s str_cat build
            end
        end
        "bin0" read-scratch "bin1" read-scratch
        let x xn y yn in
            xn 0 assert>
            xn yn assert=
            x xn y yn streq assert-true
        end
    end
end

#source [*, name, name_len, text | text_len] -> [*]
# Writes the text to NAME in the scratch directory.
word source write-scratch 2drop end

#build-in-cache [*, args | args_len] -> [*]
# Builds with the arguments (split at spaces, the source among them) and
# L2_CACHE_DIR the scratch directory's cache/.
word build-in-cache comp-cmd "L2_CACHE_DIR" "cache" scratch-path cmd_env run end

# A hit does not read the source: its entry's flags line is taken then.  A
# compile of a changed source gives its own (the old -o and -l are not
# taken with it).
test "a flags line changed or gone: not the old one's"
    "f.sl" "import stdlib.sl\nflags \"-o first\"\nword main 7 puti cr 0 end\n" source
    "f.sl --temp-dir t" build-in-cache ok
    "f.sl" "import stdlib.sl\nflags \"-o second\"\nword main 7 puti cr 0 end\n" source
    "f.sl --temp-dir t" build-in-cache ok
    "second" scratch-path exists? assert-true
    "second" exe-out "7\n" assert-str=
    "f.sl" "import stdlib.sl\nflags \"-l nosuchlibxyz -o third\"\nword main 7 puti cr 0 end\n" source
    "f.sl --temp-dir t" build-in-cache
    code 0 != assert-true
    "f.sl" "import stdlib.sl\nword main 8 puti cr 0 end\n" source
    "f.sl --temp-dir t -o fourth" build-in-cache ok
    "fourth" exe-out "8\n" assert-str=
end

#hot-build [*, list | list_len] -> [*, addr | len]
# Builds h.sl with --hot-words hot.txt, hot.txt holding the list: "1"
# when the cache had it, else "0".
word hot-build
    "hot.txt" 2swap source
    "h.sl --temp-dir t -v 1 -o h --hot-words hot.txt" build-in-cache ok
    hit? if "1" else "0" end
    "h" exe-out "1649\n" assert-str=
end

# --hot-words FILE: the words it lists (read before the compile, the file
# no input of it) are part of the entry's key.
test "--hot-words: another list, another entry"
    "h.sl" "import stdlib.sl\nword big 1 + 2 * 3 + 4 * 5 + 6 * 7 + 8 * 9 + end\nword main 1 big puti cr 0 end\n" source
    "big\n" hot-build "" hot-build str_cat "big\n" hot-build str_cat
    "001" assert-str=
end

#root-build [*, root | root_len] -> [*, addr | len]
# Builds r.sl with L2_ROOT the scratch directory's ROOT: "1" or "0" (the
# cache had it), then the program's exit status.
word root-build
    let r rn in
        "r.sl --temp-dir t -v 1 -o rx" comp-cmd "L2_CACHE_DIR" "cache" scratch-path cmd_env
        "L2_ROOT" r rn scratch-path cmd_env run ok
        hit? if "1" else "0" end
        "rx" prog run code int>s str_cat
    end
end

# The install's import directories (L2_ROOT's, last on the path): another
# root's files are another program.
test "another root: another entry"
    "r0/stdlib" mkdir-scratch 2drop "r1/stdlib" mkdir-scratch 2drop
    "r0/stdlib/onlyhere.sl" "word v 3 end\n" source
    "r1/stdlib/onlyhere.sl" "word v 4 end\n" source
    "r.sl" "import onlyhere.sl\nword main v end\n" source
    "r0" root-build "r1" root-build str_cat "r0" root-build str_cat
    "030413" assert-str=
end

# The link's stamp (its inputs and options, beside the assembly) is the
# output's: one of the same name elsewhere, linked otherwise, is not
# up to date with it.
test "an output of the same name elsewhere: linked again"
    program
    "a" mkdir-scratch 2drop "b" mkdir-scratch 2drop
    "p.sl --temp-dir t -o a/x --strip" build-in-cache ok
    "p.sl --temp-dir t -o b/x" build-in-cache ok
    "p.sl --temp-dir t -o a/x" build-in-cache ok
    out "is up to date" assert-not-contains
    "a/x" exe-out "49\n" assert-str=
    "p.sl --temp-dir t -o a/x" build-in-cache ok
    out "is up to date" assert-contains
end

#env-build [*, value, value_len | set:flag] -> [*]
# Builds p.sl with EN_MODE set to the value (or unset).
word env-build
    let v vn set in
        "p.sl --temp-dir t -v 1 -o x" comp-cmd "L2_CACHE_DIR" cmd_unset_env
        set if "EN_MODE" v vn cmd_env else "EN_MODE" cmd_unset_env end
        run ok
    end
end

test "the variables compile-time code asks getenv for"
    "p.sl" "import stdlib.sl
macro mode () `$( \"EN_MODE\" getenv if cells>string else 2drop \"unset\" end repr )` emit ;
word main mode puts cr \"EN_OTHER\" getenv nip nip puti cr 0 end
" write-scratch 2drop
    "one" 1 env-build hit? assert-false
    "x" scratch-path cmd_new "EN_OTHER" cmd_unset_env run out "one\n\n0\n" assert-str=
    "one" 1 env-build hit? assert-true
    "two" 1 env-build hit? assert-false
    "x" scratch-path cmd_new "EN_OTHER" cmd_unset_env run out "two\n\n0\n" assert-str=
    "" 0 env-build hit? assert-false
    "x" scratch-path cmd_new "EN_OTHER" cmd_unset_env run out "unset\n\n0\n" assert-str=
    "" 0 env-build hit? assert-true
    # (set and empty is not unset)
    "" 1 env-build hit? assert-false
    "" 1 env-build hit? assert-true
    # (a variable only the program asks for is none of the compile's)
    "p.sl --temp-dir t -v 1 -o x" comp-cmd "L2_CACHE_DIR" cmd_unset_env "EN_MODE" "" cmd_env "EN_OTHER" "1" cmd_env run ok
    hit? assert-true
end

test "all of the environment read: not kept; the arguments: an error"
    "p.sl" "import stdlib.sl
word some envp @ 0 != if 1 else 0 end end
word shown some puti cr end immediate compile-only
word main shown 0 end
" write-scratch 2drop
    "--temp-dir u -v 1 -o x" build out+err "1\n" assert-contains
    "--temp-dir u -v 1 -o x" build hit? assert-false
    "import stdlib.sl
import mem.sl
import process.sl
word cmd \"EN_CMD\" getenv drop cmd_new cmd_output ignore puts end
word n argc puti cr argv @ puti cr end
word a 0 argv@ strlen puti cr end
word now 1 clock_read 2drop _native_stack_top 0 > puti cr end
compile-time now
compile-time cmd
word main 0 end
compile-time " let t tn in
        "p.sl" t tn "n\n" str_cat write-scratch 2drop
        "p.sl --temp-dir u -o x" comp-cmd "EN_CMD" "env" cmd_env run
        code 1 assert=
        out+err "1\n" assert-contains
        out+err "\nEN_CMD=env\n" assert-contains
        err "error[ct-runtime-only-target]: 'argv' at compile time: the program does not run yet and has no arguments" assert-contains
        err "p.sl:5:21" assert-contains
        "p.sl" t tn "a\n" str_cat write-scratch 2drop
        "p.sl --temp-dir u -o x" comp-cmd "EN_CMD" "env" cmd_env run
        code 1 assert=
        err "error[ct-runtime-only-target]: 'argv@' at compile time" assert-contains
    end
end
