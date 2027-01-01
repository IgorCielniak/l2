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

# Writes p.sl, the program the tests build, to the scratch directory.
[*] -> [*]
word program
    "p.sl" "import stdlib.sl\nword sq dup * end\nword main 7 sq puti cr 0 end\n" write-scratch 2drop
end

# Builds p.sl in the scratch directory with the arguments, without
# L2_CACHE_DIR (the cache is the build directory's own); it must succeed.
[*, args:ptr | args_len:int] -> [*]
word build
    "p.sl " 2swap str_cat comp-cmd "L2_CACHE_DIR" cmd_unset_env run ok
end

# Builds p.sl with the arguments and L2_CACHE_DIR set to CACHE (in the
# scratch directory); it must succeed.
[*, args:ptr, args_len:int, cache:ptr | cache_len:int] -> [*]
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

# A walk's visitor: counts the .asm files (in the global asm-count).
[*, path:ptr, path_len:int | type:any] -> [*]
word asm-in?
    drop ".asm" ends_with? if asm-count 1 +! end
end

test "a shared cache directory"
    program
    "--temp-dir a -v 1 -o x" "shared" build-shared hit? assert-false
    # another build directory, the same shared cache
    "--temp-dir b -v 1 -o x" "shared" build-shared hit? assert-true
    0 asm-count!
    "shared" scratch-path q( asm-in? ) walk ignore
    asm-count @ 0 assert>
    "b/.l2cache" scratch-path exists? assert-false
end

test "an entry that was not written to its end is not taken"
    program
    "--temp-dir t -v 1 -o x" build hit? assert-false
    "--temp-dir t -v 1 -o x" build hit? assert-true
    # (as a full disk or a crash leaves it)
    "f=$(ls t/.l2cache/l2s/*.asm) && head -c 300 $f > g && cat g > $f" sh-ok
    "--temp-dir t -v 1 -o x" build hit? assert-false
    "--temp-dir t -v 1 -o x" build hit? assert-true
end

test "the size limit drops the least recently used first"
    program
    # three old 1 MB entries in the target's directory of the cache
    "lru/" "l2s" str_cat mkdir-scratch
    let sub subn in
        3 for i in
            sub subn "old" i int>s str_cat ".asm" str_cat path_join
            2dup 1048576 alloc 1048576 2dup 120 memset file_write ignore
            1000000 i + set-mtime
        end
        "p.sl --temp-dir c -o x" comp-cmd
        "L2_CACHE_DIR" "lru" scratch-path cmd_env "L2_CACHE_MAX_MB" "1" cmd_env run ok
        sub subn listdir ignore
        let dl in
            0 0
            dl dl_len for j in
                j dl swap dl_name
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
        2 for i in
            "--no-cache --backend " b bn str_cat
            " --temp-dir r" str_cat i int>s str_cat
            " -o bin" str_cat i int>s str_cat build
        end
        "bin0" read-scratch "bin1" read-scratch
        let x xn y yn in
            xn 0 assert>
            xn yn assert=
            x xn y yn streq assert-true
        end
    end
end

# Writes the text to NAME in the scratch directory.
[*, name:ptr, name_len:int, text:ptr | text_len:int] -> [*]
word source write-scratch 2drop end

# Builds with the arguments (split at spaces, the source among them) and
# L2_CACHE_DIR the scratch directory's cache/.
[*, args:ptr | args_len:int] -> [*]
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

# Builds h.sl with --hot-words hot.txt, hot.txt holding the list: "1"
# when the cache had it, else "0".
[*, list:ptr | list_len:int] -> [*, addr:ptr | len:int]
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

# Builds r.sl with L2_ROOT the scratch directory's ROOT: "1" or "0" (the
# cache had it), then the program's exit status.
[*, root:ptr | root_len:int] -> [*, addr:ptr | len:int]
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

# An object of the other assembler, left in the same directory, is not taken
# for nasm's: the own one's has its jumps placed (see ir_place_jumps_in).
test "nasm asked for after the own assembler"
    "nasm" have? not if "nasm is not installed" skip-test end
    "j.sl" "import stdlib.sl\nword main 0 1000 for 1 + dup 7 % 0 == if 3 + end end puti cr 0 end\n" write-scratch 2drop
    "j.sl -O3 --artifact obj --temp-dir t1 --backend nasm -o n.o" build-in-cache ok
    "j.sl -O3 --artifact obj --temp-dir t2 --backend native -o o.o" build-in-cache ok
    "j.sl -O3 --artifact obj --temp-dir t2 --backend nasm -o m.o" build-in-cache ok
    "m.o" read-scratch "n.o" read-scratch assert-str=
    "m.o" read-scratch "o.o" read-scratch streq assert-false
end

# Builds p.sl with EN_MODE set to the value (or unset).
[*, value:ptr, value_len:int | set:bool] -> [*]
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
import core/mem.sl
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

# Builds p.sl, the code and then its use, twice: the cache had the second.
[*, code:ptr, code_len:int, use:ptr | use_len:int] -> [* | hit:bool]
word probe-build
    let c cn u un in
        "p.sl" "import stdlib.sl\nimport fs.sl\nimport time.sl\nimport process.sl\nglobal text\nword f 0x7478742e66 text! text 5 end\n" c cn str_cat "\n" str_cat u un str_cat
        write-scratch 2drop
        "--temp-dir c -v 1 -o x" build
        # (a warning is a reason of its own not to keep a compile)
        out+err "warning" assert-not-contains
        "--temp-dir c -v 1 -o x" build
        hit?
    end
end

# The code (it has f, the text "f.txt" as two cells) defines probe, a word run at compile time by `compile-time probe`
# and by an immediate word: how many of the two programs the cache had when
# they were built again.
[*, code:ptr | code_len:int] -> [* | hits:int]
word twice
    2dup "compile-time probe\nword main 0 end\n" probe-build >r
    "word use probe end immediate compile-only\nword main use 0 end\n" probe-build r> +
end

test "compile-time code without effects: kept"
    "word probe 6 7 * drop end" twice 2 assert=
    # (memory of its own)
    "word probe 100 alloc 100 free end" twice 2 assert=
    "word probe 0 4096 3 0x22 -1 0 mmap dup 0 < if drop else 4096 munmap ignore end end" twice 2 assert=
    "[*] -> [* | p:any:rax]\n:asm own {\n    mov eax, 9\n    xor edi, edi\n    mov esi, 4096\n    mov edx, 3\n    mov r10d, 0x22\n    mov r8, -1\n    xor r9d, r9d\n    syscall\n}\n;\nword probe own drop end" twice 2 assert=
end

# What compile-time code reads of the outside other than files and variables
# the cache follows: compiled again each time.
test "compile-time code that reads the outside: not kept"
    "d" mkdir-scratch 2drop
    "f.txt" "one" write-scratch 2drop
    "word probe f file_read ignore free end" twice 0 assert=
    "word probe f file_size ignore drop end" twice 0 assert=
    "word probe f exists? drop end" twice 0 assert=
    "word probe 0x64 text! text 1 listdir ignore dl_free end" twice 0 assert=
    "word probe getcwd 2drop end" twice 0 assert=
    "word probe 0 clock_read 2drop end" twice 0 assert=
    "word probe syscall.getpid drop end" twice 0 assert=
    "global b\nword probe b 8 0 syscall.getrandom drop end" twice 0 assert=
    "word probe 2 1 0 syscall.socket syscall.close ignore end" twice 0 assert=
    "word probe 0x65757274 text! text 4 cmd_new cmd_run ignore end" twice 0 assert=
    "word probe envp drop end" twice 0 assert=
    # (a file in memory: the descriptor is one it was started with)
    "word probe 0 4096 1 2 0 0 mmap ignore end" twice 0 assert=
end

test "compile-time assembly that reads the outside: not kept"
    "[*] -> [* | n:int:rax]\n:asm ask {\n    rdtsc\n}\n;\nword probe ask drop end" twice 0 assert=
    "[*] -> [* | n:int:rax]\n:asm ask {\n    push rbx\n    xor eax, eax\n    cpuid\n    pop rbx\n}\n;\nword probe ask drop end" twice 0 assert=
    # (getpid's number in rax by a way that shows none, beside a call without
    # effects; and one that comes from elsewhere)
    "[*] -> [* | n:int:rax]\n:asm ask {\n    mov eax, 12\n    xor edi, edi\n    syscall\n    push 39\n    pop rax\n    syscall\n}\n;\nword probe ask drop end" twice 0 assert=
    "[*] -> [* | n:int:rax]\n:asm ask {\n    mov edx, 39\n    mov eax, 12\n    xchg eax, edx\n    syscall\n}\n;\nword probe ask drop end" twice 0 assert=
    "[*] -> [* | n:int:rax]\n:asm ask {\n    mov ecx, 39\n    jmp .go\n.no:\n    mov eax, 12\n.go:\n    syscall\n}\n;\nword probe ask drop end" twice 0 assert=
    "[*] -> [* | n:int:rax]\n:asm ask {\n    mov eax, 39\n    db 0x0f, 0x05\n}\n;\nword probe ask drop end" twice 0 assert=
    # (a word it calls)
    "[*] -> [* | n:int:rax]\n:asm low {\n    rdtsc\n}\n;\nword mid low end\nword probe mid drop end" twice 0 assert=
end

test "compile-time code that writes a file: made again each time"
    "word probe \"made.txt\" \"text\" ct-file-write drop end compile-only" twice 0 assert=
    "word probe f text 3 file_write ignore end" twice 0 assert=
end

# An event's times are the clock's.
test "an event's time read: not kept"
    "word seen event-timestamp 2drop end compile-only\nword probe \"word.compile.end\" \"seen\" nil ct-event-subscribe drop end compile-only" twice 0 assert=
    "word seen \"timestamp_ns\" map-get 2drop end compile-only\nword probe \"word.compile.end\" \"seen\" nil ct-event-subscribe drop end compile-only" twice 0 assert=
    "word seen map-values drop end compile-only\nword probe \"word.compile.end\" \"seen\" nil ct-event-subscribe drop end compile-only" twice 0 assert=
    "word seen event-name drop end compile-only\nword probe \"word.compile.end\" \"seen\" nil ct-event-subscribe drop end compile-only" twice 2 assert=
end

# Builds p.sl again.
[*] -> [* | hit:bool]
word c-build "--temp-dir c -v 1 -o x" build hit? end

# A file C code opens to read is one of the compile's; what it opens to write,
# or asks of a file (its times, its rights), is not kept.
test "files C functions open at compile time"
    "f.txt" "one" write-scratch 2drop
    "extern fopen 2 1\nextern fclose 1 1\nword probe \"f.txt\" \"r\" fopen fclose drop end" 2dup twice 2 assert= 2drop
    "f.txt" "two" write-scratch 2drop
    c-build assert-false
    c-build assert-true
    "extern fopen 2 1\nextern fclose 1 1\nword probe \"g.txt\" \"w\" fopen fclose drop end" twice 0 assert=
    "extern access 2 1\nword probe \"f.txt\" 4 access drop end" twice 0 assert=
end

# The files of the program itself, and one that was not there.
test "a file imported or embedded, changed, gone and new"
    "one.sl" "word v 1 end\n" write-scratch 2drop
    "e.txt" "abc" write-scratch 2drop
    "p.sl" "import stdlib.sl\nimport one.sl\nembed bytes \"e.txt\"\nword none end\ncompile-time none\nword main v bytes nip + end\n" write-scratch 2drop
    c-build assert-false c-build assert-true
    "one.sl" "word v 2 end\n" write-scratch 2drop
    c-build assert-false c-build assert-true
    "x" prog run code 5 assert=
    "e.txt" "abcd" write-scratch 2drop
    c-build assert-false c-build assert-true
    "x" prog run code 6 assert=
end

# Builds slow.sl with that PATH.
[*, path:ptr | path_len:int] -> [* | hit:bool]
word slow-build
    let p pn in
        "slow.sl --temp-dir c -v 1 -o y" comp-cmd "L2_CACHE_DIR" cmd_unset_env "PATH" p pn cmd_env run ok
        hit?
    end
end

# A file changed while the compile that read it runs (by the cc a cimport
# starts, here one of the test's): what was made is of the old text, and not
# kept for the new.
test "a source changed during the compile"
    "slow.sl" "import stdlib.sl\nimport ./part.sl\ncimport \"h.h\"\nword main v end\n" write-scratch 2drop
    "part.sl" "word v 1 end\n" write-scratch 2drop
    "h.h" "int nothing(void);\n" write-scratch 2drop
    "bin" mkdir-scratch 2drop
    "bin/cc" "#!/bin/sh\ngrep -q 'v 2' part.sl || printf 'word v 2 end\\n' > part.sl\nexit 1\n" write-scratch 493 chmod ignore
    "bin" scratch-path ":/usr/bin:/bin" str_cat
    let p pn in
        p pn slow-build assert-false
        "y" prog run code 1 assert=
        p pn slow-build assert-false
        "y" prog run code 2 assert=
        p pn slow-build assert-true
    end
end

# Builds w.sl, which warns, with the arguments.
[*, args:ptr, args_len:int, colour:ptr | colour_len:int] -> [* | hit?:bool]
word warned
    let a an c cn in
        "w.sl --temp-dir c " a an str_cat comp-cmd "L2_CACHE_DIR" cmd_unset_env "CLICOLOR_FORCE" c cn cmd_env run
        out "is up to date" contains?
    end
end

# The warnings are kept with the result and told again.
test "a program that warns"
    "w.sl" "import stdlib.sl\nword a 0 @ drop end\nword b 1 end\nword b 2 end\nword main b puti end\n" write-scratch 2drop
    "-o w" "0" warned assert-false ok
    err str_copy let e en in
        e en "at address 0" assert-contains
        e en "redefining word b" assert-contains
        e en "1 warning(s) emitted" assert-contains
        "-o w" "0" warned assert-true ok
        err e en assert-str=
        # (in the colours of now, from the same entry)
        "-o w" "1" warned assert-true ok
        err "\e[1;33mwarning" assert-contains
        err str_copy let f fn in
            "-o w --no-cache" "1" warned drop
            err f fn assert-str=
        end
        "-o w" "0" warned assert-true
        err e en assert-str=
    end
    # (as records)
    "-o w --diagnostics-format json" "0" warned drop ok
    err str_copy let e en in
        e en "\"severity\":\"warning\"" assert-contains
        "-o w --diagnostics-format json" "0" warned assert-true ok
        err e en assert-str=
    end
    # (as errors: nothing is kept)
    "-o w --Werror" "0" warned drop code 1 assert=
    err str_copy let e en in
        "-o w --Werror" "0" warned drop code 1 assert=
        err e en assert-str=
    end
end

test "--check is kept, with what it found"
    "w.sl" "import stdlib.sl\nword b 1 end\nword b 2 end\nword main 1 puti end\n" write-scratch 2drop
    "--check -v 1" "0" warned drop ok hit? assert-false
    "--check" "0" warned drop ok
    err "redefining word b" assert-contains
    err str_copy let e en in
        "--check --no-cache" "0" warned drop ok
        err e en assert-str=
        "--check -v 1" "0" warned drop ok hit? assert-true
        err e en assert-str=
    end
end

test "where no folder can be made for the cache, nothing is kept"
    "w.sl" "import stdlib.sl\nword main 1 puti cr end\n" write-scratch 2drop
    # (refused to root too)
    "w.sl --check --temp-dir /proc/none" comp-cmd "L2_CACHE_DIR" cmd_unset_env "L2_CACHE_MAX_MB" cmd_unset_env run ok
    err "" assert-str=
end
