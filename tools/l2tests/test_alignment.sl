# The cells of a program's data and bss at their alignment, with both
# assemblers (--backend) and linkers (--linker), without and with the
# optimizer: tests/general/global_alignment.sl (a global after data of an
# odd size is at a multiple of 8, and a contended mutex in one sleeps), and
# the same in an object and a library linked after a C object whose data
# has an odd size.  A mutex, condition variable, semaphore or futex at an
# unaligned address is an error, not a wait that spins.
#
#   selfhost/l2s tools/l2tests/test_alignment.sl -o build/l2tests/test_alignment
#   build/l2tests/test_alignment

import ./support.sl

# Fails the test (with WHAT and the run's output) unless the last run
# exited with 0.
[*, what:ptr | what_len:int] -> [*]
word ok
    code 0 == if 2drop ret end
    " failed (exit " str_cat code int>s str_cat "):\n" str_cat out+err str_cat fail-test
end

# Compiles the source to `p` in the scratch directory.
[*, source:ptr, source_len:int, flags:ptr | flags_len:int] -> [*]
word build
    let s sn f fn in
        l2s s sn cmd_arg "-o" cmd_arg "p" scratch-path cmd_arg "--no-cache" cmd_arg f fn args run
        "compiling with '" f fn str_cat "'" str_cat ok
    end
end

[*, flags:ptr | flags_len:int] -> [*]
word check-program
    let f fn in
        "tests/general/global_alignment.sl" root-path f fn build
        "p" scratch-path cmd_new run
        "the program of '" f fn str_cat "'" str_cat ok
        out "tests/general/global_alignment.expected" root-path file_read 0 assert= assert-str=
    end
end

test "globals and a contended mutex: the own assembler"
    compiler-path "the compiler under test" require
    "--backend native -O0" check-program
    "--backend native" check-program
    "--backend native -O3" check-program
end

test "globals and a contended mutex: nasm"
    compiler-path "the compiler under test" require
    "nasm" have? not if "nasm is needed" skip-test end
    "--backend nasm -O0" check-program
    "--backend nasm" check-program
    "--backend nasm -O3" check-program
end

# The shell command run in the scratch directory, which must succeed.
[*, command:ptr | command_len:int] -> [*]
word sh-ok
    let c cn in
        "sh" cmd_new "-c" cmd_arg c cn cmd_arg scratch cmd_cwd run
        "'" c cn str_cat "'" str_cat ok
    end
end

# (o.c: data and bss of odd sizes, used by the program)
test-each "after a C object's data of an odd size" ( "native" "own" ) ( "native" "ld" ) ( "nasm" "ld" )
    let b bn l ln in
        compiler-path "the compiler under test" require
        "cc" have? "ar" have? and "ld" have? and "nasm" have? and not if "cc, ar, ld and nasm are needed" skip-test end
        "o.c" "char odd_data[3] = {1, 2, 3}; char odd_bss[5]; long odd_sum(void) { return odd_data[0] + odd_bss[4]; }\n" write-scratch 2drop
        "cc -O2 -c o.c -o o.o && rm -f libo.a && ar rcs libo.a o.o" sh-ok
        "tests/general/global_alignment.sl" root-path file_read ignore
        "word main\n" "extern long odd_sum(void)\nword main odd_sum 1 != if 1 exit end\n" replace
        "g.sl" 2swap write-scratch
        "libo.a" scratch-path " --backend " str_cat b bn str_cat " --linker " str_cat l ln str_cat build
        "p" scratch-path cmd_new run
        "the program" ok
        out "tests/general/global_alignment.expected" root-path file_read 0 assert= assert-str=
    end
end

test-each "an object linked by cc after one of an odd size" ( "native" ) ( "nasm" )
    let b bn in
        compiler-path "the compiler under test" require
        "cc" have? "nasm" have? and not if "cc and nasm are needed" skip-test end
        "o.s" ".data\n.byte 1, 2, 3\n.bss\n.zero 5\n.section .note.GNU-stack\n" write-scratch 2drop
        "m.c" "#include <stddef.h>\nlong l2_main(size_t, ...);\nint main(void) { return l2_main(0); }\n" write-scratch 2drop
        "tests/general/global_alignment.sl" root-path "--artifact obj --c-abi --backend " b bn str_cat build
        "cc -c o.s -o o.o && cc o.o m.c p -o linked && ./linked" sh-ok
        out "tests/general/global_alignment.expected" root-path file_read 0 assert= assert-str=
    end
end

# The program with USE at an address one past a cell's: an error, soon.
[*, name:ptr, name_len:int, use:ptr | use_len:int] -> [*]
word unaligned
    let n nn u un in
        "u.sl"
        "import stdlib.sl\nimport lang/gvars.sl\nimport threads.sl\nsized_global area 32\nword main " u un str_cat " 0 end\n" str_cat
        write-scratch "" build
        "p" scratch-path cmd_new 10000 cmd_timeout run
        code 1 == err "multiple of 4" contains? and not if
            n nn " at an unaligned address: " str_cat report str_cat fail-test
        end
    end
end

test "an unaligned mutex, condition variable, semaphore, once or futex is an error"
    compiler-path "the compiler under test" require
    "mutex_lock" "area 1 + mutex_lock" unaligned
    "mutex_trylock" "area 2 + mutex_trylock drop" unaligned
    "mutex_init" "area 3 + mutex_init" unaligned
    "cond_wait's condition" "area 8 + mutex_lock area 1 + area 8 + cond_wait" unaligned
    "cond_wait's mutex" "area area 9 + cond_wait" unaligned
    "cond_wait_ms" "area 1 + area 8 + 5 cond_wait_ms drop" unaligned
    "sem_init" "area 1 + 0 sem_init" unaligned
    "sem_wait" "area 1 + sem_wait" unaligned
    "futex_wait" "area 1 + 0 futex_wait drop" unaligned
    "once" "area 1 + q( cr ) once" unaligned
end
