# The compiler's build cache, in the compiler under test (support.sl's
# l2c-path): one entry per option set (switching options back and forth
# hits), L2_CACHE_DIR (a shared cache), the size limit (L2_CACHE_MAX_MB,
# least recently used first), and reproducible builds: the same program
# gives byte-identical executables whatever the build directory or output
# name, with either backend.  Each test builds in its scratch directory,
# with its cache there.
#
#   build/l2c tools/l2tests/test_build_cache.sl -o build/l2tests/test_build_cache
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
    with a an c cn in
        "p.sl " a @ an @ str_cat comp-cmd "L2_CACHE_DIR" c @ cn @ scratch-path cmd_env run ok
    end
end

test "one entry per option set"
    program
    "--temp-dir t -v 1 -o x" with t tn in
        ""
        t @ tn @ build hit? +flag
        t @ tn @ " -O0" str_cat build hit? +flag
        t @ tn @ build hit? +flag
        t @ tn @ " -O0" str_cat build hit? +flag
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
    asm-count 0 !
    "shared" scratch-path &asm-in? walk drop
    asm-count @ 0 assert>
    "b/.l2cache" scratch-path exists? assert-false
end

test "the size limit drops the least recently used first"
    program
    # three old 1 MB entries in the target's directory of the cache
    "lru/" target-name str_cat mkdir-scratch
    with sub subn in
        3 upto
            with i in
                sub @ subn @ "old" i @ int>s str_cat ".asm" str_cat path_join
                2dup 1048576 alloc 1048576 2dup 120 memset file_write drop
                1000000 i @ + set-mtime
            end
        end
        "p.sl --temp-dir c -o x" comp-cmd
        "L2_CACHE_DIR" "lru" scratch-path cmd_env "L2_CACHE_MAX_MB" "1" cmd_env run ok
        sub @ subn @ listdir
        with dl in
            0 0
            dl @ dl_len upto
                dl @ swap dl_name
                with nm nmn in
                    nm @ nmn @ "old" starts_with? if swap 1 + swap end
                    nm @ nmn @ ".asm" ends_with? if 1 + end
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
    with b bn in
        program
        2 upto
            with i in
                "--no-cache --backend " b @ bn @ str_cat
                " --temp-dir r" str_cat i @ int>s str_cat
                " -o bin" str_cat i @ int>s str_cat build
            end
        end
        "bin0" read-scratch "bin1" read-scratch
        with x xn y yn in
            xn @ 0 assert>
            xn @ yn @ assert=
            x @ xn @ y @ yn @ streq assert-true
        end
    end
end
