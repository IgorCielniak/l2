# The --sysv-wrappers flag of the compiler under test (support.sl's
# compiler-path): compiling with `--artifact obj|static|shared --sysv-wrappers`
# emits System V ABI wrapper functions under the generated `l2_<word>`
# names.  Each wrapper takes an argument count followed by its L2 stack
# arguments:
#
#   1. obj artifact: symbols exported, a C driver links and gets the right
#      values
#   2. static archive: a C driver links against the .a and gets the right
#      values
#   3. shared object: a C driver links against the .so and gets the right
#      values
#   4. recursion, loops and composition through the wrappers
#   5. without the flag, no wrapper symbols are exported
#   6. --artifact exe rejects the wrapper flag
#   7. turning the flag on invalidates the assembly cache
#
# A C compiler (cc, gcc or clang) is needed; nm is used for the symbol
# checks when there is one.  Each test builds in its scratch directory,
# from the root, with the target's settings.
#
#   selfhost/l2s tools/l2tests/test_sysv_wrappers.sl -o build/l2tests/test_sysv_wrappers
#   build/l2tests/test_sysv_wrappers

import ./tools_support.sl
import lang/short_circuit.sl

# Words with and without stack effects, one consuming its
# argument and pushing nothing, one leaving the stack as it is.
[*] -> [*, addr:ptr | len:int]
word lib-source
    "import stdlib.sl

word add2  # (a b -- c)
    +
end

word sub2  # (a b -- c)
    -
end

word add3  # (a b c -- d)
    + +
end

word forty_two  # (-- n)
    42
end

# No stack effect on purpose: wrappers must not depend on it.
word incr
    1 +
end

# Consumes its argument and pushes nothing: negative stack balance, so the
# wrapper must return 0 (not the unconsumed argument slot).
word sink
    drop
end

# Leaves the stack untouched: zero balance, wrapper must return 0.
word noop
end

# Changes every register C code expects a function to keep, but rbp (an L2
# word's own: the innermost with's frame).
[*] -> [* | n:int:rax]
:asm all_regs {
    mov ebx, 1
    mov r14d, 2
    mov r15d, 3
    mov eax, 7
} ;
"
end

# A C driver calling lib-source's wrappers.  Repeated calls and printf
# between them check that callee-saved registers are kept and the L2
# stacks set up again on every entry.
[*] -> [*, addr:ptr | len:int]
word driver-source
    "#include <stdio.h>
#include <stdint.h>

extern long l2_add2(size_t argc, ...);
extern long l2_sub2(size_t argc, ...);
extern long l2_add3(size_t argc, ...);
extern long l2_forty_two(size_t argc, ...);
extern long l2_incr(size_t argc, ...);
extern long l2_sink(size_t argc, ...);
extern long l2_noop(size_t argc, ...);

/* rbx and r12 to r15 set, l2_all_regs called: 1 when all are kept */
long regs_kept(void);
__asm__(
    \"regs_kept:\\n push %rbx\\n push %r12\\n push %r13\\n push %r14\\n push %r15\\n\"
    \" mov $11, %ebx\\n mov $12, %r12d\\n mov $13, %r13d\\n mov $14, %r14d\\n mov $15, %r15d\\n\"
    \" xor %edi, %edi\\n call l2_all_regs@PLT\\n\"
    \" sub $7, %rax\\n sub $11, %rbx\\n sub $12, %r12\\n sub $13, %r13\\n sub $14, %r14\\n sub $15, %r15\\n\"
    \" or %rbx, %rax\\n or %r12, %rax\\n or %r13, %rax\\n or %r14, %rax\\n or %r15, %rax\\n\"
    \" sete %al\\n movzbl %al, %eax\\n\"
    \" pop %r15\\n pop %r14\\n pop %r13\\n pop %r12\\n pop %rbx\\n ret\\n\");

int main(void) {
    int fails = 0;
    fails += !regs_kept();
    fails += l2_add2(2, 3, 4) != 7;          /* basic call */
    fails += l2_add2(2, (int64_t)-5, (int64_t)5) != 0; /* 64-bit negative arg */
    fails += l2_sub2(2, 10, 3) != 7;         /* first argument is deepest */
    fails += l2_sub2(2, 3, 10) != -7;
    fails += l2_add3(3, 1, 2, 3) != 6;       /* three args */
    fails += l2_forty_two(0) != 42;          /* zero args */
    fails += l2_incr(1, 41) != 42;           /* inferred stack effect */
    fails += l2_incr(1, (int64_t)-1) != 0;
    fails += l2_sink(1, 12345) != 0;         /* no result */
    fails += l2_noop(0) != 0;                /* no result */
    fails += l2_add2(2, 100, 23) != 123;     /* repeated calls */
    fails += l2_add3(3, 0, 0, 0) != 0;
    if (fails) {
        printf(\"FAIL (%d checks failed)\\n\", fails);
        return 1;
    }
    printf(\"sysv_wrappers ok\\n\");
    return 0;
}
"
end

# Words with recursion, while loops, two arguments and calls of each
# other.
[*] -> [*, addr:ptr | len:int]
word complex-source
    "import stdlib.sl

word fib  # (n -- fib)
    dup 2 < if
    else
        dup 1 - fib
        swap 2 - fib
        2dup + -rot 2drop
    end
end

word sum_to  # (n -- sum)
    0 swap
    while dup 0 > do
        swap over + swap
        1 -
    end
    drop
end

word gcd  # (a b -- gcd)
    while dup 0 != do
        swap over %
    end
    drop
end

word collatz  # (n -- steps)
    0 swap
    while dup 1 > do
        dup 2 % 0 == if
            2 /
        else
            3 * 1 +
        end
        swap 1 + swap
    end
    drop
end

word countdown  # (n -- n)
    dup 0 <= if
        drop 0
    else
        1 - countdown 1 +
    end
end

# Straight-line words: arity is inferred without a stack effect.
word min
    2dup < if drop else nip end
end

word max
    2dup > if drop else nip end
end

# Composition: clamp_pair calls the user word min.
word clamp_pair  # (a b -- min)
    min
end
"
end

# A C driver checking complex-source's words against C versions of them.
[*] -> [*, addr:ptr | len:int]
word complex-driver
    "#include <stdio.h>
#include <stdint.h>

extern long l2_fib(size_t argc, ...);
extern long l2_sum_to(size_t argc, ...);
extern long l2_gcd(size_t argc, ...);
extern long l2_collatz(size_t argc, ...);
extern long l2_countdown(size_t argc, ...);
extern long l2_min(size_t argc, ...);
extern long l2_max(size_t argc, ...);
extern long l2_clamp_pair(size_t argc, ...);

static long c_collatz(long n) {
    long s = 0;
    while (n > 1) { n = (n % 2 == 0) ? n / 2 : 3 * n + 1; s++; }
    return s;
}
static long c_gcd(long a, long b) {
    while (b != 0) { long t = a % b; a = b; b = t; }
    return a;
}
static long c_fib(long n) {
    if (n < 2) return n;
    return c_fib(n - 1) + c_fib(n - 2);
}

int main(void) {
    int fails = 0;
    fails += l2_fib(1, 0) != 0;
    fails += l2_fib(1, 1) != 1;
    fails += l2_fib(1, 10) != 55;
    fails += l2_fib(1, 15) != 610;

    fails += l2_sum_to(1, 0) != 0;
    fails += l2_sum_to(1, 1) != 1;
    fails += l2_sum_to(1, 100) != 5050;
    fails += l2_sum_to(1, 1000) != 500500;

    fails += l2_gcd(2, 12, 18) != 6;
    fails += l2_gcd(2, 17, 5) != 1;
    fails += l2_gcd(2, 100, 75) != 25;
    fails += l2_gcd(2, 1071, 462) != 21;

    fails += l2_collatz(1, 1) != 0;
    fails += l2_collatz(1, 6) != 8;
    fails += l2_collatz(1, 27) != c_collatz(27);
    fails += l2_collatz(1, 97) != c_collatz(97);
    fails += l2_collatz(1, 871) != c_collatz(871);

    fails += l2_countdown(1, 0) != 0;
    fails += l2_countdown(1, 1) != 1;
    fails += l2_countdown(1, 500) != 500;

    fails += l2_min(2, 7, 3) != 3;
    fails += l2_max(2, 7, 3) != 7;
    fails += l2_clamp_pair(2, 5, 9) != 5;
    fails += l2_clamp_pair(2, 12, 9) != 9;
    fails += l2_clamp_pair(2, (int64_t)-4, (int64_t)2) != -4;

    /* Interleaved repeated calls: no state may leak between entries. */
    for (long i = 0; i <= 20; i++)
        fails += l2_fib(1, i) != c_fib(i);
    for (long i = 1; i <= 50; i++)
        fails += l2_sum_to(1, i) != i * (i + 1) / 2;
    fails += l2_gcd(2, 12, 18) != 6;
    fails += l2_collatz(1, 27) != c_collatz(27);

    if (fails) {
        printf(\"FAIL (%d checks failed)\\n\", fails);
        return 1;
    }
    printf(\"complex sysv wrappers ok\\n\");
    return 0;
}
"
end

# The wrappers of lib-source's words.
[*] -> [* | sl:List(str)]
word wrapper-symbols
    "l2_add2 l2_sub2 l2_add3 l2_forty_two l2_incr l2_sink l2_noop" split_ws
end

# The wrappers of complex-source's words.
[*] -> [* | sl:List(str)]
word complex-symbols
    "l2_fib l2_sum_to l2_gcd l2_collatz l2_countdown l2_min l2_max l2_clamp_pair" split_ws
end

# The C compiler: cc, gcc or clang, the first on PATH (the test fails
# without one).
[*] -> [*, addr:ptr | len:int]
word cc
    "cc" have? if "cc" ret end
    "gcc" have? if "gcc" ret end
    "clang" have? if "clang" ret end
    "no C compiler found (expected one of: cc, gcc, clang)" fail-test ""
end

# Compiles SOURCE to OUT (both in the scratch directory) as the artifact,
# with the extra arguments, the build directory tmp (not the outputs':
# the compiler copies its NAME.o there to -o, and fails when -o is that file),
# from the root, with the target's settings.
[*, source:ptr, source_len:int, out:ptr, out_len:int, artifact:ptr, artifact_len:int, extra:ptr | extra_len:int] -> [*]
word compile
    let s sn o on a an e en in
        l2s s sn scratch-path cmd_arg "-o" cmd_arg o on scratch-path cmd_arg
        "--artifact" cmd_arg a an cmd_arg "--temp-dir" cmd_arg "tmp" scratch-path cmd_arg
        e en args target-env run
    end
end

# compile, which must succeed and make OUT.
[*, source:ptr, source_len:int, out:ptr, out_len:int, artifact:ptr, artifact_len:int, extra:ptr | extra_len:int] -> [*]
word compiled
    let s sn o on a an e en in
        s sn o on a an e en compile ok
        o on scratch-path exists? not if "the compiler made no output" fail-test end
    end
end

# The global text symbols (nm's T) of the file in the scratch directory,
# or 0 without nm (or when nm fails).
[*, path:ptr | path_len:int] -> [* | sl:List(str)|0]
word text-symbols
    "nm" have? not if 2drop 0 ret end
    "nm" cmd_new -rot scratch-path cmd_arg run
    code 0 != if 0 ret end
    out lines strlist_new
    let sl syms in
        sl strlist_len for j in
            j sl swap strlist_get split_ws
            let w in
                w strlist_len 3 == if
                    w 1 strlist_get "T" streq if
                        syms w 2 strlist_get strlist_push syms!
                    end
                end
            end
        end
        syms
    end
end

# The wanted symbols that are not in syms, joined by ", ".
[*, syms:ptr | wanted:ptr] -> [*, addr:ptr | len:int]
word missing
    let syms want in
        ""
        want strlist_len for j in
            j want swap strlist_get
            2dup syms -rot strlist_contains? if 2drop else
                2swap dup if ", " str_cat end 2swap str_cat
            end
        end
    end
end

# The wanted symbols that are in syms, joined by ", ".
[*, syms:ptr | wanted:ptr] -> [*, addr:ptr | len:int]
word present
    let syms want in
        ""
        want strlist_len for j in
            j want swap strlist_get
            2dup syms -rot strlist_contains? not if 2drop else
                2swap dup if ", " str_cat end 2swap str_cat
            end
        end
    end
end

# The file exports the wanted symbols (checked when there is nm).
[*, path:ptr, path_len:int | wanted:ptr] -> [*]
word exports
    -rot text-symbols
    dup if swap missing "" assert-str= else 2drop end
end

# Links the C driver (in the scratch directory) with the artifact and the
# extra cc arguments into EXE, runs it: it must exit 0 and print EXPECTED.
[*, driver:ptr, driver_len:int, artifact:ptr, artifact_len:int, extra:ptr, extra_len:int, exe:ptr, exe_len:int, expected:ptr | expected_len:int] -> [*]
word link-run
    let d dn a an x xn e en w wn in
        cc cmd_new d dn scratch-path cmd_arg a an scratch-path cmd_arg
        x xn args "-o" cmd_arg e en scratch-path cmd_arg scratch cmd_cwd run
        code 0 != if "the C link failed:\n" report str_cat fail-test end
        e en prog run
        code 0 assert=
        out w wn assert-contains
    end
end

test "an obj artifact"
    cc 2drop
    "libsysv.sl" lib-source write-scratch 2drop
    "libsysv.sl" "libsysv.o" "obj" "--sysv-wrappers --force" compiled
    "libsysv.o" wrapper-symbols exports
    # (the internal w_ label is there too)
    "libsysv.o" text-symbols dup if "w_add2" strlist_contains? assert-true else drop end
    "driver.c" driver-source write-scratch 2drop
    "driver.c" "libsysv.o" "" "sysv_obj_runner" "sysv_wrappers ok" link-run
end

test "a static archive"
    cc 2drop
    "libsysv.sl" lib-source write-scratch 2drop
    "libsysv.sl" "libsysv.a" "static" "--sysv-wrappers --force" compiled
    "libsysv.a" wrapper-symbols exports
    "driver.c" driver-source write-scratch 2drop
    "driver.c" "libsysv.a" "" "sysv_static_runner" "sysv_wrappers ok" link-run
end

test "a shared object"
    cc 2drop
    "libsysv.sl" lib-source write-scratch 2drop
    "libsysv.sl" "libsysv.so" "shared" "--sysv-wrappers --force" compiled
    "driver.c" driver-source write-scratch 2drop
    "driver.c" "libsysv.so" "-Wl,-rpath," scratch str_cat "sysv_shared_runner" "sysv_wrappers ok" link-run
end

test "recursion, loops and composition"
    cc 2drop
    "libcomplex.sl" complex-source write-scratch 2drop
    "libcomplex.sl" "libcomplex.o" "obj" "--sysv-wrappers --force" compiled
    "libcomplex.o" complex-symbols exports
    "complex_driver.c" complex-driver write-scratch 2drop
    "complex_driver.c" "libcomplex.o" "-g" "sysv_complex_runner" "complex sysv wrappers ok" link-run
end

# The type and binding ("FUNC GLOBAL") readelf -sW gives the symbol in
# its .dynsym or .symtab lines, "" when it is not there.
[*, readelf-out:ptr, out_len:int, name:ptr | name_len:int] -> [*, addr:ptr | len:int]
word sym-type
    let o on a an in
        o on lines
        let sl in
            sl strlist_len for j in
                j sl swap strlist_get split_ws
                let w in
                    w strlist_len 8 == and-if w 7 strlist_get a an streq end if
                        w 3 strlist_get " " str_cat w 4 strlist_get str_cat ret
                    end
                end
            end
        end
        ""
    end
end

test-each "the symbols' types: wrappers FUNC, the runtime's buffers OBJECT" ( "shared" "libty.so" "native" ) ( "shared" "libty_nasm.so" "nasm" ) ( "obj" "libty.o" "native" )
    "readelf" have? not if "readelf not available" skip-test end
    let ka kn oa on ba bn in
        "libty.sl" lib-source write-scratch 2drop
        "libty.sl" oa on ka kn "--c-abi --force --backend " ba bn str_cat compiled
        "readelf" cmd_new "-sW" cmd_arg oa on scratch-path cmd_arg run
        code 0 assert=
        out
        let t tn in
            t tn "l2_add2" sym-type "FUNC GLOBAL" assert-str=
            t tn "w_add2" sym-type "FUNC GLOBAL" assert-str=
            t tn "dstack" sym-type "OBJECT WEAK" assert-str=
            t tn "rstack_top" sym-type "OBJECT WEAK" assert-str=
            t tn "__tls_main" sym-type "OBJECT WEAK" assert-str=
        end
    end
end

test "no wrappers without the flag"
    "nm" have? not if "nm not available" skip-test end
    "libsysv.sl" lib-source write-scratch 2drop
    "libsysv.sl" "libsysv_plain.o" "obj" "--force" compiled
    "libsysv_plain.o" text-symbols wrapper-symbols present "" assert-str=
end

test "the C header: immediate words left out, a name's leading dot kept"
    "imm.sl" "import stdlib.sl\nword imm 4 end immediate\nword plain 1 end\n" write-scratch 2drop
    "imm.sl" "libimm.so" "shared" "--c-abi --force" compiled
    "libimm.h" read-scratch "int64_t l2_plain(size_t argc, ...);" assert-contains
    "libimm.h" read-scratch "l2_imm" assert-not-contains
    # (.hidden's header is .hidden.h, not .h)
    "imm.sl" ".hidden" "shared" "--c-abi --force" compiled
    ".hidden.h" scratch-path exists? assert-true
    ".h" scratch-path exists? assert-false
end

test "--artifact exe rejects the wrappers"
    "libsysv.sl" lib-source write-scratch 2drop
    "libsysv.sl" "sysv_warn_exe" "exe" "--sysv-wrappers --force" compile
    code 0 assert!=
    out+err "--c-abi requires --artifact shared, static, obj or module" assert-contains
end

test "turning the flag on invalidates the assembly cache"
    "nm" have? not if "nm not available" skip-test end
    "cached.sl" lib-source write-scratch 2drop
    # without the flag first (filling the cache), then with it: the
    # cached assembly must not be used
    "cached.sl" "cached.o" "obj" "" compiled
    "cached.sl" "cached.o" "obj" "--sysv-wrappers" compiled
    "cached.o" wrapper-symbols exports
end
