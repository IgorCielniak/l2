# The runtime checks, in the compiler under test (support.sl's compiler-path)
# and with the nasm and native backends: --crash-handler names the signal,
# the word and its callers; --stack-guard turns a stack overflow into a
# crash it can name; --check-dstack stops a word whose data stack lacks the
# inputs of its effect comment; --debug turns all three on; --stack-size
# sets the data stack.  A library keeps the data stack checks of its words;
# --coverage needs a program.  In a thread (threads.sl) the crash handler
# runs on the thread's alternate signal stack and reports the thread's
# stacks.  --check-memory reports overruns, double frees and writes after
# a free (=full at the access), C's malloc's too, for a program only, and does not fault on
# a data stack whose top is a page boundary.
#
#   selfhost/l2s tools/l2tests/test_runtime_checks.sl -o build/l2tests/test_runtime_checks
#   build/l2tests/test_runtime_checks

import ./support.sl

#ok [*, what | what_len] -> [*]
# Fails the test (with WHAT and the run's output) unless the last run
# exited with 0.
word ok
    code 0 == if 2drop ret end
    " failed (exit " str_cat code int>s str_cat "):\n" str_cat out+err str_cat fail-test
end

const SOURCE "import stdlib.sl
word boom 0 0 / end noinline
word grow 1 grow 0 end noinline
word rgrow 1 >r rgrow r> end noinline
#takes3 [*, a, b | c] -> [* | d]
word takes3 + + end noinline
word deep dup if dup 1 - deep + else end end noinline
word main
    argc 2 == if boom end
    argc 3 == if grow end
    argc 4 == if rgrow end
    argc 5 == if 1 takes3 end
    argc 6 == if 3000 deep end
    1 2 3 + puti cr 0
end
"

#build [*, name, name_len, flags | flags_len] -> [*, exe | exe_len]
# Compiles SOURCE (crash.sl in the scratch directory) to NAME there with
# --no-cache and the flags, in the root: the executable.
word build
    with n nn f fn in
        "crash.sl" SOURCE write-scratch
        with s sn in
            n @ nn @ scratch-path
            with e en in
                l2s s @ sn @ cmd_arg "-o" cmd_arg e @ en @ cmd_arg "--no-cache" cmd_arg f @ fn @ args run
                "compiling with '" f @ fn @ str_cat "'" str_cat ok
                e @ en @
            end
        end
    end
end

#run-with [*, exe, exe_len, args | args_len] -> [*]
# Runs the program with the arguments (split at spaces), 30 seconds at
# most; rc, out and err give what it did.
word run-with
    2swap cmd_new -rot args 30000 cmd_timeout run
end

#over-line [*, how, how_len, want, want_len, opts | opts_len] -> [*]
# "over" run with how ends by SIGSEGV with a line starting with the name
# ("": no line).
word over-line
    let h hn w wn o on in
        "over" scratch-path cmd_new h 1 cmd_arg h 1 + 1 cmd_arg 30000 cmd_timeout run
        o on " " str_cat h hn str_cat rc int>s str_cat o on " " str_cat h hn str_cat "-11" str_cat assert-str=
        out "" assert-str=
        wn if
            err "error: " w wn str_cat " (" str_cat assert-starts-with
        else
            err "" assert-str=
        end
    end
end

test-each "the checks" ( "nasm" "--debug" ) ( "native" "--stack-guard" )
    with b bn f fn in
        "checked" f @ fn @ " --crash-handler --check-dstack --backend " str_cat b @ bn @ str_cat build
        let e en in
            e en "" run-with
            rc 0 assert= out "5\n" assert-str= err "" assert-str=
            e en "a" run-with
            rc -8 assert=
            err "error: arithmetic error in word boom" assert-contains
            err "called from main" assert-contains
            e en "a b" run-with
            rc -11 assert=
            err "segmentation fault (data stack overflow) in word grow" assert-contains
            e en "a b c" run-with
            rc -11 assert=
            err "(return stack overflow) in word rgrow" assert-contains
            e en "a b c d" run-with
            rc 134 assert= err "error: data stack underflow in word: takes3\n" assert-str=
        end
    end
end

# -O3's SSA form writes the checks too (with --check-rstack's), with the
# reports of -O2's.
test "-O3: the checks as -O2's"
    "o2" "-O2 --crash-handler --check-dstack --check-rstack --stack-guard" build
    "o3" "-O3 --crash-handler --check-dstack --check-rstack --stack-guard" build
    let e2 e2n e3 e3n in
        e3 e3n "" run-with
        rc 0 assert= out "5\n" assert-str= err "" assert-str=
        e3 e3n "a" run-with
        rc -8 assert=
        err "error: arithmetic error in word boom\n  called from main\n  called from _start\n" assert-contains
        # (stderr: the depth of the data stack is -O3's)
        e3 e3n "a b c" run-with rc int>s err str_cat
        e2 e2n "a b c" run-with rc int>s err str_cat assert-str=
        e3 e3n "a b c d" run-with rc int>s err str_cat
        e2 e2n "a b c d" run-with rc int>s err str_cat assert-str=
        err "error: data stack underflow in word: takes3\n" assert-str=
    end
end

test "--crash-handler alone guards the stacks"
    # (its tables sat below the data stack, which an unguarded overflow
    # wrote over: the report was garbage)
    "plain" "--crash-handler" build
    let e en in
        e en "a b" run-with
        rc -11 assert=
        err "error: segmentation fault (data stack overflow) in word grow\n  called from grow\n" assert-contains
        e en "a b c" run-with
        rc -11 assert=
        err "(return stack overflow) in word rgrow" assert-contains
    end
end

# Every program's stacks have a guard page, and a line names the one that
# ran over (or under), whatever runs on it: main, a thread, a generator, a
# task, a callback on a thread the program did not start.
test-each "a stack that runs over ends the program with its name" ( "-O0" ) ( "" ) ( "-O2" ) ( "-O3" ) ( "--pie" )
    let o on in
        "over.sl" "import stdlib.sl
import threads.sl
import gen.sl
import async.sl
extern int pthread_create(void* t, void* attr, void* fn, void* arg)
extern int pthread_join(long t, void* res)
:asm deeper [*] -> [*] { sub r13, 8
    mov qword [r13], 1 } ;
word over-r begin deeper again end
word over-d begin 1 again end
word nat 1 + nat 1 + end noinline
:asm under { add r12, 8256
    mov rax, [r12] } ;
word go
    argv 16 + @ c@
    match
        ['r'] => over-r
        ['d'] => over-d
        ['n'] => 0 nat drop
        ['u'] => under
        ['b'] => 8 @ drop
        [_] =>
    end
end
word th drop go 0 end
word body go 1 gen_yield end
callback void* th(void* arg)
word main
    argv 8 + @ c@
    match
        ['m'] => go
        ['t'] => &th 0 thread_spawn thread_join drop
        ['g'] => &body gen_new gen_next 2drop
        ['a'] => 16 sched_new dup &go sched_spawn drop dup sched_run sched_free
        ['c'] => 8 alloc with t in t @ 0 th.cb 0 pthread_create drop t @ @ 0 pthread_join drop end
        [_] =>
    end
    \"done\" puts 0
end
" write-scratch 2drop
        l2s "over.sl" scratch-path cmd_arg o on args "--no-cache -l libc.so.6 -o" args "over" scratch-path cmd_arg run
        "over" ok
        "over" scratch-path "x x" run-with rc 0 assert= out "done\n" assert-str= err "" assert-str=
        "mr" "tr" "gr" "ar" "cr" 5 for "return stack overflow" o on over-line end
        "md" "td" "gd" "ad" "cd" 5 for "data stack overflow" o on over-line end
        "mn" "tn" "gn" "an" 4 for "native stack overflow" o on over-line end
        "mu" "gu" "au" 3 for "data stack underflow" o on over-line end
        # (another fault: as without the guard)
        "mb" "tb" "gb" "cb" 4 for "" o on over-line end
    end
end

test "--stack-size"
    "small" "--stack-guard --crash-handler --stack-size 16384" build "a b c d e" run-with
    err "data stack overflow" assert-contains
    "big" "--stack-size 1048576" build "a b c d e" run-with
    rc 0 assert=
    l2s "crash.sl" scratch-path cmd_arg "--no-artifact --stack-size 100" args run
    code 0 assert!=
    err "multiple of 16" assert-contains
end

test "in a thread"
    "t.sl" "import stdlib.sl
import threads.sl
word boom 0 0 / end noinline
word grow 1 grow 0 end noinline
word rgrow 1 >r rgrow r> end noinline
word ngrow ngrow 0 end noinline
word worker
    dup 1 == if boom end
    dup 2 == if grow end
    dup 3 == if rgrow end
    dup 4 == if ngrow end
end
word main argc 1 - &worker swap thread_spawn thread_join drop 0 end
" write-scratch
    let s sn in
        "t" scratch-path
        let e en in
            l2s s sn cmd_arg "-o" cmd_arg e en cmd_arg "--no-cache --crash-handler --stack-guard" args run
            "compiling t.sl" ok
            e en "a" run-with
            rc -8 assert=
            err "error: arithmetic error in word boom\n  called from worker\n" assert-contains
            err "error:" count_of 1 assert=
            e en "a b" run-with
            rc -11 assert=
            err "(data stack overflow) in word grow" assert-contains
            # (the thread's 64 KiB, less the 64 bytes threads.sl keeps free
            # above its top: optimized code may read a cell or two above an
            # empty stack)
            err "data stack: 8184 cells" assert-contains
            e en "a b c" run-with
            rc -11 assert=
            err "(return stack overflow) in word rgrow" assert-contains
            e en "a b c d" run-with
            rc -11 assert=
            err "error: segmentation fault (native stack overflow) in word ngrow" assert-contains
        end
    end
end

test-each "a library" ( "shared" ) ( "static" ) ( "obj" )
    with a an in
        "lib.sl" "import stdlib.sl\n#add3 [*, a, b | c] -> [* | d]\nword add3 + + end\n" write-scratch
        with s sn in
            "--check-dstack" "--debug"
            2 for
                with f fn in
                    l2s s @ sn @ cmd_arg "--artifact" cmd_arg a @ an @ cmd_arg
                    "-o" cmd_arg "out" scratch-path cmd_arg "--no-cache" cmd_arg f @ fn @ cmd_arg run
                    f @ fn @ ok
                end
            end
            l2s s @ sn @ cmd_arg "--artifact" cmd_arg a @ an @ cmd_arg
            "-o" cmd_arg "out" scratch-path cmd_arg "--no-cache --coverage" args run
            code 0 assert!=
            err "--coverage requires --artifact exe" assert-contains
            a @ an @ "shared" streq if
                l2s s @ sn @ cmd_arg "--artifact" cmd_arg a @ an @ cmd_arg
                "--check-dstack --no-cache --emit-asm -o" args "out.asm" scratch-path cmd_arg run
                "--emit-asm" ok
                "out.asm" read-scratch "__l2_dstack_fail:" assert-contains
            end
        end
    end
end

const MC_SOURCE "import stdlib.sl
import hma.sl
word over1 16 halloc dup 16 + 7 c! hfree end noinline
word twice 8 halloc dup hfree hfree end noinline
word stale 32 halloc dup hfree 99 ! end noinline
word main
    argc 2 == if over1 end
    argc 3 == if twice end
    argc 4 == if stale end
    0
end
"

#build-mc [*, src, src_len, name, name_len, flags | flags_len] -> [*, exe | exe_len]
# Compiles the source (mc.sl in the scratch directory) to NAME there with
# --no-cache and the flags: the executable.
word build-mc
    let s sn n nn f fn in
        "mc.sl" s sn write-scratch
        let p pn in
            n nn scratch-path
            let e en in
                l2s p pn cmd_arg "-o" cmd_arg e en cmd_arg "--no-cache" cmd_arg f fn args run
                "compiling with '" f fn str_cat "'" str_cat ok
                e en
            end
        end
    end
end

test-each "--check-memory" ( "nasm" ) ( "native" ) ( "native -O3" )
    let b bn in
        MC_SOURCE "mc" "--check-memory --backend " b bn str_cat build-mc
        let e en in
            e en "" run-with
            rc 0 assert= err "" assert-str=
            e en "a" run-with
            rc 1 assert=
            err "memcheck: overrun: a block of 16 bytes from halloc written past its end, at byte 16
  allocated by halloc in over1 <- main
  found when freed by hfree in main
memcheck: 1 error
" assert-str=
            e en "a b" run-with
            rc 1 assert=
            err "memcheck: double free: a block of 8 bytes from halloc freed again\n" assert-contains
            err "  freed again by hfree in main\n" assert-contains
            e en "a b c" run-with
            rc 1 assert=
            err "memcheck: use after free: a block of 32 bytes from halloc written after its free, at bytes 0 to 7\n" assert-contains
            err "  found at exit\n" assert-contains
        end
        MC_SOURCE "mcfull" "--check-memory=full --backend " b bn str_cat build-mc
        let e en in
            e en "" run-with
            rc 0 assert= err "" assert-str=
            e en "a" run-with
            rc 1 assert=
            err "memcheck: overrun: a write of 1 byte to a block of 16 bytes from halloc, at byte 16
  written by c! in over1 <- main
" assert-contains
            e en "a b c" run-with
            rc 1 assert=
            err "memcheck: use after free: a write of 8 bytes to a block of 32 bytes from halloc, freed, at bytes 0 to 7\n" assert-contains
        end
        # (without the flag nothing is checked)
        MC_SOURCE "mcplain" "--backend " b bn str_cat build-mc
        "a b c" run-with
        rc 0 assert= err "" assert-str=
    end
end

const MC_C_SOURCE "import stdlib.sl
extern void* malloc(size_t n)
extern void* calloc(size_t n, size_t m)
extern void* realloc(void* p, size_t n)
extern void free(void* p)
extern void* c_dup(char* s)
extern void c_free(void* p)
extern void c_threads()
word mk 16 malloc end noinline
word over1 mk dup 16 + 7 c! free end noinline
word twice mk dup c_free free end noinline
word stale mk dup free 5 ! end noinline
word c-over \"hello\" drop c_dup c_free end noinline
word main
    argc 1 == if
        mk dup 5 ! 100 realloc dup @ puti dup 99 + 1 c! free
        10 10 calloc dup 92 + @ puti free
        0 malloc free 0 free 0 10 realloc 0 realloc puti cr
        c_threads mk drop
    end
    argc 2 == if over1 end
    argc 3 == if twice end
    argc 4 == if stale end
    argc 5 == if c-over end
    0
end
"

const MC_C_LIB "#include <pthread.h>
#include <stdlib.h>
#include <string.h>
char *c_dup(const char *s) { char *p = malloc(strlen(s)); strcpy(p, s); return p; }
void c_free(void *p) { free(p); }
static void *run(void *a) {
    for (int i = 0; i < 2000; i++) {
        char *p = realloc(malloc(i % 100), i % 300 + 1);
        memset(p, 1, i % 300 + 1);
        free(p);
    }
    return a;
}
void c_threads(void) {
    pthread_t t[4];
    for (int i = 0; i < 4; i++) pthread_create(t + i, 0, run, 0);
    for (int i = 0; i < 4; i++) pthread_join(t[i], 0);
}
"

test-each "--check-memory with C's malloc" ( "" ) ( "=full" ) ( " --backend nasm" ) ( " --pie" ) ( " --libc" ) ( "=full --linker ld" ) ( " -O3" )
    let f fn in
        "cc" cmd_new "-O1 -c -o" args "mclib.o" scratch-path cmd_arg "mclib.c" MC_C_LIB write-scratch cmd_arg run
        "cc" ok
        MC_C_SOURCE "mcc" "mclib.o" scratch-path " --check-memory" str_cat f fn str_cat build-mc
        let e en in
            e en "" run-with
            rc 0 assert= out "500\n" assert-str= err "" assert-str=
            e en "a" run-with
            rc 1 assert=
            err "  allocated by malloc in mk <- over1 <- main\n" assert-contains
            err f fn "=full" starts_with? if "  written by c! in over1 <- main\n" else "  found when freed by free in over1 <- main\n" end assert-contains
            e en "a b" run-with
            rc 1 assert=
            err "memcheck: double free: a block of 16 bytes from malloc freed again
  allocated by malloc in mk <- twice <- main
  freed by free in twice <- main
  freed again by free in twice <- main
memcheck: 1 error
" assert-str=
            e en "a b c" run-with
            rc 1 assert=
            err "memcheck: use after free: a " assert-contains
            err " of 16 bytes from malloc" assert-contains
            e en "a b c d" run-with
            rc 1 assert=
            err "memcheck: overrun: a block of 5 bytes from malloc written past its end, at byte 5
  allocated by malloc in c-over <- main
  found when freed by free in c-over <- main
memcheck: 1 error
" assert-str=
        end
    end
end

test-each "--check-memory in a flags pragma" ( "--check-memory" ) ( "--check-memory=full" )
    let f fn in
        "flags \"" f fn str_cat "\"\nimport stdlib.sl\nimport hma.sl\nword main 16 halloc dup hfree hfree 0 end\n" str_cat "mcflags" "" build-mc
        cmd_new 60000 cmd_timeout run
        code 1 assert=
        err "memcheck: double free: a block of 16 bytes from halloc freed again" assert-contains
        err "freed again by hfree in main" assert-contains
    end
end

test "--check-memory in a library does nothing"
    MC_SOURCE "mc.so" "--check-memory --artifact shared" build-mc 2drop
    l2s "mc.sl" scratch-path cmd_arg "--artifact shared --check-memory --no-cache --emit-asm -o" args "mc.asm" scratch-path cmd_arg run
    "--emit-asm" ok
    "mc.asm" read-scratch
    2dup "__l2_mc_exit" assert-not-contains
    "w__mc_at_exit" assert-not-contains
end

test "--check-memory with the data stack's top on a page boundary"
    # (optimized code loads the cell at the top of an empty data stack:
    # the return stack's guard page must not start right there)
    "import stdlib.sl
import gvars.sl
import hma.sl
sized_global pad "
    with head head_n in
        "
:asm stack-top {
    lea rax, [rel dstack_top]
    sub r12, 8
    mov [r12], rax
}
;
word main pad 1 ! stack-top 4095 band puti cr 16 halloc dup 15 + 7 c! hfree 0 end
"
        with tail tail_n in
            head @ head_n @ "8" str_cat tail @ tail_n @ str_cat "page" "--check-memory" build-mc
            "" run-with
            rc 0 assert=
            # (the data before the stacks made longer by what the top is off)
            out 1 - parse_int drop 4096 swap - 4095 band 8 +
            head @ head_n @ rot int>s str_cat tail @ tail_n @ str_cat "page" "--check-memory" build-mc
            "" run-with
            rc 0 assert= out "0\n" assert-str= err "" assert-str=
        end
    end
end
