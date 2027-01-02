# The runtime checks, in the compiler under test (support.sl's compiler-path)
# and with the nasm and native backends: --crash-handler names the signal,
# the word and its callers; --stack-guard turns a stack overflow into a
# crash it can name; --check-dstack stops a word whose data stack lacks the
# inputs of its effect; --debug turns all three on; --stack-size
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

# Fails the test (with WHAT and the run's output) unless the last run
# exited with 0.
[*, what:ptr | what_len:int] -> [*]
word ok
    code 0 == if 2drop ret end
    " failed (exit " str_cat code int>s str_cat "):\n" str_cat out+err str_cat fail-test
end

const SOURCE "import stdlib.sl
word boom 0 0 / end noinline
word grow 1 grow 0 end noinline
word rgrow 1 >r rgrow r> end noinline
[*, a:any, b:any | c:any] -> [* | d:any]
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

# Compiles SOURCE (crash.sl in the scratch directory) to NAME there with
# --no-cache and the flags, in the root: the executable.
[*, name:ptr, name_len:int, flags:ptr | flags_len:int] -> [*, exe:ptr | exe_len:int]
word build
    let n nn f fn in
        "crash.sl" SOURCE write-scratch
        let s sn in
            n nn scratch-path
            let e en in
                l2s s sn cmd_arg "-o" cmd_arg e en cmd_arg "--no-cache" cmd_arg f fn args run
                "compiling with '" f fn str_cat "'" str_cat ok
                e en
            end
        end
    end
end

# Runs the program with the arguments (split at spaces), 30 seconds at
# most; rc, out and err give what it did.
[*, exe:ptr, exe_len:int, args:ptr | args_len:int] -> [*]
word run-with
    2swap cmd_new -rot args 30000 cmd_timeout run
end

# "over" run with how ends by SIGSEGV with a line starting with the name
# ("": no line).
[*, how:ptr, how_len:int, want:ptr, want_len:int, opts:ptr | opts_len:int] -> [*]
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
    let b bn f fn in
        "checked" f fn " --crash-handler --check-dstack --backend " str_cat b bn str_cat build
        let e en in
            e en "" run-with
            rc 0 assert= out "5\n" assert-str= err "" assert-str=
            e en "a" run-with
            rc -8 assert=
            err "error: division by zero in word boom at " assert-contains
            err "called from main" assert-contains
            e en "a b" run-with
            rc -11 assert=
            err "error: data stack overflow in word grow at " assert-contains
            e en "a b c" run-with
            rc -11 assert=
            err "error: return stack overflow in word rgrow at " assert-contains
            e en "a b c d" run-with
            rc 134 assert= err "error: data stack underflow in word: takes3\n" assert-str=
        end
    end
end

# The report without how many times a word called itself: how much of the
# page under a stack is used up depends on where the linker put it.
[*, addr:ptr | len:int] -> [*, addr:ptr | len:int]
word uncounted
    let a n in
        a n " times)" index_of
        a over 0 max " (" last_index_of
        let e b in
            e 0 < if a n ret end
            a b a e + n e - str_cat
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
        err "error: division by zero in word boom at " assert-contains err "crash.sl:2\n  called from main at " assert-contains err "crash.sl:9\ndata stack: " assert-contains
        # (stderr: the depth of the data stack is -O3's)
        e3 e3n "a b c" run-with rc int>s err uncounted str_cat
        e2 e2n "a b c" run-with rc int>s err uncounted str_cat assert-str=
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
        err "error: data stack overflow in word grow at " assert-contains err "\n  called from grow at " assert-contains err " times)\n  called from main at " assert-contains
        e en "a b c" run-with
        rc -11 assert=
        err "error: return stack overflow in word rgrow at " assert-contains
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
[*] -> [*]
:asm deeper { sub r13, 8
    mov qword [r13], 1 } ;
word over-r begin deeper again end
word over-d begin 1 again end
word nat 1 + nat 1 + end noinline
:asm under { mov ecx, 5
.next:
    add r12, 2048
    mov rax, [r12]
    dec ecx
    jnz .next } ;
word go
    argv 16 + @ u8@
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
    argv 8 + @ u8@
    match
        ['m'] => go
        ['t'] => &th 0 thread_spawn ignore thread_join drop
        ['g'] => &body gen_new gen_next 2drop
        ['a'] => 16 sched_new dup &go sched_spawn drop dup sched_run sched_free
        ['c'] => 8 alloc let t in t 0 th.cb 0 pthread_create drop t @ 0 pthread_join drop end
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
        "mb" "tb" "gb" "cb" 4 for "segmentation fault: address 0, or one near it, was used" o on over-line end
    end
end

# Without --crash-handler: one line, and the signal as it would have been.
test-each "a crash says in a line what happened"
    ( "0" -8 "error: division by zero (--crash-handler names the word)\n" )
    ( "1" -8 "error: division overflow, the smallest number by -1 (--crash-handler names the word)\n" )
    ( "2" -11 "error: segmentation fault: address 0, or one near it, was used (--crash-handler names the word)\n" )
    ( "3" -11 "error: segmentation fault: a bad address was used (--crash-handler names the word)\n" )
    ( "4" -11 "error: segmentation fault: a bad address was used (--crash-handler names the word)\n" )
    ( "5" -11 "error: segmentation fault: memory that can only be read was written to (a text of the program? str_copy gives one to change) (--crash-handler names the word)\n" )
    ( "6" -11 "error: segmentation fault: a bad address was used (--crash-handler names the word)\n" )
    ( "7" -11 "" )
    let how:str status told:str in
        "dies.sl" "import stdlib.sl
[*] -> [* | int]
word main
    argv 8 + @ u8@ '0' - argc 2 - let which zero in
        which match
            [0] => 5 zero / puti
            [1] => 1 63 shl zero 1 - / puti
            [2] => zero @ puti
            [3] => 1 40 shl zero + 7 !
            # (an address no memory can have)
            [4] => 1 63 shl 8 + @ puti
            [5] => \"abc\" drop zero + 65 u8!
            # (code run where there is none: no write)
            [6] => &zero call
            # (one another process sends)
            [_] => syscall.getpid 11 syscall.kill drop
        end
    end
    0
end
" write-scratch 2drop
        "" "-O3" 2 for
            let o on in
                l2s "dies.sl" scratch-path cmd_arg o on args "--no-cache -W no-kinds -o" args "dies" scratch-path cmd_arg run
                code 0 assert=
                "dies" scratch-path how run-with
                rc status assert=
                err told assert-str=
            end
        end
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
word main argc 1 - &worker swap thread_spawn ignore thread_join drop 0 end
" write-scratch
    let s sn in
        "t" scratch-path
        let e en in
            l2s s sn cmd_arg "-o" cmd_arg e en cmd_arg "--no-cache --crash-handler --stack-guard" args run
            "compiling t.sl" ok
            e en "a" run-with
            rc -8 assert=
            err "error: division by zero in word boom at " assert-contains err "t.sl:3\n  called from worker at " assert-contains
            err "error:" count_of 1 assert=
            e en "a b" run-with
            rc -11 assert=
            err "error: data stack overflow in word grow at " assert-contains
            # (the thread's 64 KiB, less the 64 bytes threads.sl keeps free
            # above its top: optimized code may read a cell or two above an
            # empty stack)
            err "data stack: 8184 cells" assert-contains
            e en "a b c" run-with
            rc -11 assert=
            err "error: return stack overflow in word rgrow at " assert-contains
            e en "a b c d" run-with
            rc -11 assert=
            err "error: native stack overflow in word ngrow at " assert-contains
        end
    end
end

# What a crash is told as: the word, the place, the callers with theirs, the
# address, and what it may be.
const CRASHES "import stdlib.sl
import core/linux.sl
import str.sl
global zero
word get 8 + @ end
word through 0 get 1 + end
word literal \"hello\" drop 'x' u8! end
word wild 0x6162636465666768 as ptr 5 ! end
word below 0 8 - as ptr @ drop end
word divide 7 zero @ / drop end
word divides 7 zero @ % drop end
word too-large 1 63 shl zero @ 1 - / drop end
[*] -> [*]
:asm trap { ud2 } ;
word illegal trap end noinline
[*] -> [*]
:asm nowhere { xor eax, eax
    call rax } ;
word no-code nowhere end noinline
[*] -> [*]
:asm on-data { lea rax, [rel dstack]
    call rax } ;
word data-code on-data end noinline
word recur dup 0 == if @ ret end 1 - recur 1 + end noinline
word ping dup 0 == if @ ret end 1 - pong 1 + end noinline
word pong 1 - ping 1 + end noinline
[*] -> [*]
:asm no-stack { mov esp, 4096
    mov rax, [rsp] } ;
word lost no-stack end noinline
[*] -> [*]
:asm spoil { cld
    lea rdi, [rel __l2_frames]
    mov ecx, 64
    mov eax, 0x7f
    rep stosb
    lea rdi, [rel __l2_crash_words]
    mov ecx, 64
    rep stosb } ;
word spoiled spoil 0 @ drop end noinline
word sent syscall.getpid 11 syscall.kill drop end noinline
word past
    \"cut\" drop 66 420 syscall.open let fd in 0 4096 3 1 fd 0 syscall.mmap @ drop end
end
macro of-macro 0 `0 get drop` emit ;
word from-macro of-macro end
word run-it
    match
        [\"get\"] => through drop
        [\"literal\"] => literal
        [\"wild\"] => wild
        [\"below\"] => below
        [\"divide\"] => divide
        [\"divides\"] => divides
        [\"too-large\"] => too-large
        [\"illegal\"] => illegal
        [\"no-code\"] => no-code
        [\"data-code\"] => data-code
        [\"again\"] => 30 recur drop
        [\"ping\"] => 60 ping drop
        [\"lost\"] => lost
        [\"spoiled\"] => spoiled
        [\"sent\"] => sent
        [\"past\"] => past
        [\"macro\"] => from-macro [\"asm\"] => 7 9 ':' index_of_byte drop
        [_] => dense
    end
    0 zero !
end noinline
# (a match with a jump table: its clauses keep their lines)
word dense
    zero @ 2 + match
        [0] => 1
        [1] => 2
        [2] => 3 zero @
            16 + @ +
        [3] => 4
        [4] => 5
        [_] => 6
    end drop
end noinline
word main
    1 argv@ dup strlen run-it
    0
end
"

# The program crashes by the signal, and says so at first (@ the place of a
# line of it, crash.sl:N).
[*, arg:ptr, arg_len:int, sig:int, said:ptr | said_len:int] -> [*]
word crashes
    let a n sig t m in
        "./c" cmd_new a n cmd_arg scratch cmd_cwd run
        rc sig neg assert=
        t m "@" "c.sl:" replace let w wn in
            err w wn starts_with? not if err w wn assert-str= end
        end
        # (the report is whole: one, and its last line)
        err "error:" count_of 1 assert=
        err "\ndata stack: " assert-contains
        err "\n" ends_with? 1 assert=
    end
end

test-each "what a crash says" ( "--crash-handler" ) ( "--crash-handler -O0" ) ( "--crash-handler -O3" ) ( "--debug" ) ( "--crash-handler --backend nasm" ) ( "--crash-handler --pie" ) ( "--crash-handler --linker ld --strip" )
    let f fn in
        l2s "c.sl" CRASHES write-scratch cmd_arg "-o" cmd_arg "c" scratch-path cmd_arg "--no-cache" cmd_arg f fn args run
        f fn ok
        "get" 11 "error: segmentation fault in word get at @5: reading address 8 (a null pointer?)\n  called from through at @6\n  called from run-it at @49\n  called from main at @83\ndata stack: " crashes
        "literal" 11 "error: segmentation fault in word literal at @7: writing address 0x" crashes
        err " (it can only be read: a string literal?)\n  called from run-it at " assert-contains
        "dense" 11 "error: segmentation fault in word dense at @76: reading address 16 (a null pointer?)\n  called from run-it at @66\n  called from main at @83\n" crashes
        "asm" 11 "error: segmentation fault in word index_of_byte at stdlib/core/mem.sl:" crashes
        err ": reading address 7 (a null pointer?)\n  called from run-it at " assert-contains
        "wild" 11 "error: segmentation fault in word wild at @8: using address 0x6162636465666768 (no program has such an address: is it another value?)\n" crashes
        "below" 11 "error: segmentation fault in word below at @9: reading address -8 (a null pointer?)\n" crashes
        "divide" 8 "error: division by zero in word divide at @10\n  called from run-it" crashes
        "divides" 8 "error: division by zero in word divides at @11\n  called from run-it" crashes
        "too-large" 8 "error: division overflow in word too-large at @12 (the quotient does not fit)\n  called from run-it" crashes
        "no-code" 11 "error: segmentation fault: executing address 0 (a null pointer?)\n  called from " crashes
        "data-code" 11 "error: segmentation fault: executing address 0x" crashes
        err " (it holds no code)\n  called from " assert-contains
        "again" 11 "error: segmentation fault in word recur at @24: reading address 0 (a null pointer?)\n  called from recur at @24 (30 times)\n  called from run-it" crashes
        "ping" 11 "error: segmentation fault in word ping at @25: reading address 0 (a null pointer?)\n  called from pong at @26\n  called from ping at @25\n" crashes
        err " more calls\n" assert-contains
        err "\n  called from run-it at c.sl:" assert-contains
        err lines dup strlist_len 24 < 1 assert= drop
        # (the handler goes on where it fails itself)
        "lost" 11 "error: segmentation fault in word " crashes
        err ": reading address " assert-contains err "\n  (the rest of the stack cannot be read)\ndata stack: " assert-contains
        "spoiled" 11 "error: segmentation fault" crashes
        err "\n  (the program's tables are damaged)\n  (the rest of the stack cannot be read)\ndata stack: " assert-contains
        "sent" 11 "error: segmentation fault in " crashes err ": sent by process " assert-contains
        "past" 7 "error: bus error in word past at @43: reading address 0x" crashes
        err " (past the end of a mapped file?)\n" assert-contains
        "illegal" 4 "error: illegal instruction in word " crashes
    end
end

test "what a crash says: a macro, a C function, a program elsewhere"
    l2s "c.sl" CRASHES write-scratch cmd_arg "-o" cmd_arg "c" scratch-path cmd_arg "--no-cache --debug" args run "--debug" ok
    "macro" 11 "error: segmentation fault in word get at @5: reading address 8 (a null pointer?)\n  called from macro of-macro at @45\n  called from from-macro at @46\n" crashes
    # (a path under the directory it runs in is told from there; elsewhere it
    # is the whole one)
    "c" scratch-path cmd_new "get" cmd_arg "/" cmd_cwd run
    err " in word get at " "c.sl" scratch-path str_cat ":5: reading" str_cat assert-contains
    "e.sl" "import stdlib.sl\nextern long strlen(char *s)\nword bad 0 strlen end\nword main bad drop 0 end\n" write-scratch 2drop
    "" "-O3" 2 for
        let f fn in
            l2s "e.sl" scratch-path cmd_arg "-o" cmd_arg "c" scratch-path cmd_arg "--no-cache --libc --crash-handler" args f fn args run "--libc" ok
            "" 11 "error: segmentation fault in a C function: reading address 0 (a null pointer?)\n  called from bad at e.sl:3\n  called from main at e.sl:4\ndata stack: " crashes
        end
    end
end

test-each "a library" ( "shared" ) ( "static" ) ( "obj" )
    let a an in
        "lib.sl" "import stdlib.sl\n[*, a:any, b:any | c:any] -> [* | d:any]\nword add3 + + end\n" write-scratch
        let s sn in
            "--check-dstack" "--debug"
            2 for
                let f fn in
                    l2s s sn cmd_arg "--artifact" cmd_arg a an cmd_arg
                    "-o" cmd_arg "out" scratch-path cmd_arg "--no-cache" cmd_arg f fn cmd_arg run
                    f fn ok
                end
            end
            l2s s sn cmd_arg "--artifact" cmd_arg a an cmd_arg
            "-o" cmd_arg "out" scratch-path cmd_arg "--no-cache --coverage" args run
            code 0 assert!=
            err "--coverage requires --artifact exe" assert-contains
            a an "shared" streq if
                l2s s sn cmd_arg "--artifact" cmd_arg a an cmd_arg
                "--check-dstack --no-cache --emit-asm -o" args "out.asm" scratch-path cmd_arg run
                "--emit-asm" ok
                "out.asm" read-scratch "__l2_dstack_fail:" assert-contains
            end
        end
    end
end

const MC_SOURCE "import stdlib.sl
import hma.sl
word over1 16 halloc dup 16 + 7 u8! hfree end noinline
word twice 8 halloc dup hfree hfree end noinline
word stale 32 halloc dup hfree 99 ! end noinline
word main
    argc 2 == if over1 end
    argc 3 == if twice end
    argc 4 == if stale end
    0
end
"

# Compiles the source (mc.sl in the scratch directory) to NAME there with
# --no-cache and the flags: the executable.
[*, src:ptr, src_len:int, name:ptr, name_len:int, flags:ptr | flags_len:int] -> [*, exe:ptr | exe_len:int]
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
  written by u8! in over1 <- main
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
word over1 mk dup 16 + 7 u8! free end noinline
word twice mk dup c_free free end noinline
word stale mk dup free 5 ! end noinline
word c-over \"hello\" drop c_dup c_free end noinline
word main
    argc 1 == if
        mk dup 5 ! 100 realloc dup @ puti dup 99 + 1 u8! free
        10 10 calloc dup 92 + @ puti free
        0 malloc free 0 free 0 10 realloc 0 realloc as int puti cr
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
            err f fn "=full" starts_with? if "  written by u8! in over1 <- main\n" else "  found when freed by free in over1 <- main\n" end assert-contains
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
import lang/gvars.sl
import hma.sl
sized_global pad "
    let head head_n in
        "
:asm stack-top {
    lea rax, [rel dstack_top]
    sub r12, 8
    mov [r12], rax
}
;
word main pad 1 ! stack-top 4095 band puti cr 16 halloc dup 15 + 7 u8! hfree 0 end
"
        let tail tail_n in
            head head_n "8" str_cat tail tail_n str_cat "page" "--check-memory" build-mc
            "" run-with
            rc 0 assert=
            # (the data before the stacks made longer by what the top is off)
            out 1 - parse_int drop 4096 swap - 4095 band 8 +
            head head_n rot int>s str_cat tail tail_n str_cat "page" "--check-memory" build-mc
            "" run-with
            rc 0 assert= out "0\n" assert-str= err "" assert-str=
        end
    end
end
