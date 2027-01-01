# --check-threads (stdlib/threadcheck.sl) in the compiler under test:
#
#   - planted mistakes: each is reported, once, with both places, their
#     threads, the memory's name and the locks held;
#   - correct programs, one for each thing that orders threads, and the
#     tests/ programs with threads: nothing is reported and they print what
#     they do without it;
#   - random programs of threads that count under locks, in atomics and in
#     memory of their own, with a few cells that two of them access at once:
#     the cells reported are those, no more and no fewer; and two locks
#     taken in both orders are reported unless one is after the other.
#
#   tools/l2tests/run.sh tools/l2tests/test_check_threads.sl
#   L2_FUZZ_SEED=7 L2_FUZZ_PROGRAMS=1 ...        # only seed 7's program
#   L2_FUZZ_PROGRAMS=500 ...

import ./support.sl
import rand.sl
import strbuf.sl
import lang/gvars.sl

# Compiles the text (p.sl in the scratch directory) with --check-threads
# and the flags to p, with no warning.
[*, text:ptr, text_len:int, flags:ptr | flags_len:int] -> [*]
word built
    let t tn f fn in
        "p.sl" t tn write-scratch 2drop
        scratch l2s-in "p.sl" cmd_arg "--check-threads --no-cache -o" args "p" scratch-path cmd_arg f fn args 120000 cmd_timeout run
        code if "does not build:\n" out+err str_cat fail-test end
        err "warning" contains? if "builds with a warning:\n" err str_cat fail-test end
    end
end

# Compiles it and runs it, 60 seconds at most.
[*, text:ptr, text_len:int, flags:ptr | flags_len:int] -> [*]
word run-checked built "p" scratch-path cmd_new 60000 cmd_timeout run end

[*, text:ptr, text_len:int, part:ptr | part_len:int] -> [*]
word assert-lacks
    let t tn p pn in t tn p pn contains? if "'" p pn str_cat "' is in:\n" str_cat t tn str_cat fail-test end end
end

const HEAD "import stdlib.sl
import lang/gvars.sl
import threads.sl
import hma.sl
global x
global y
global m
global n
global flag_
[*, f:any | g:any] -> [*]
word both
    0 thread_spawn ignore swap 0 thread_spawn ignore
    dup thread_join drop thread_free dup thread_join drop thread_free
end
"

# The text after the start all the programs here have.
[*, text:ptr | len:int] -> [*, text:ptr | len:int]
word program HEAD 2swap str_cat end

test-each "a race" ( "" ) ( "-O3" ) ( "-O0" ) ( "--debug" ) ( "--backend nasm" )
    let f fn in
        "[* | n:int] -> [*]
word add
    drop
    x @ 1 + x!
end
word main &add &add both 0 end
" program f fn run-checked
        rc 1 assert=
        err "threadcheck: data race on the global 'x'\n  thread " assert-starts-with
        err " in add (p.sl:18), holding no lock\n  thread " assert-contains
        err "(started in main (p.sl:20), through both" assert-lacks
        err "(started in both (p.sl:12))" assert-contains
        err "threadcheck: 1 data race\n" assert-ends-with
    end
end

test-each "a global's NAME@ and a field's words are told where they are used" ( "" ) ( "-O2" ) ( "--debug" ) ( "--debug -O0" )
    let f fn in
        "struct Pair
    field a i64
    field b i64
end
word gets drop x@ drop
    y@ Pair.a@ drop end
word puts-it drop 1 x!
    y@ 2 Pair.a! end
word main 16 halloc y! &gets &puts-it both 0 end
" program f fn run-checked
        rc 1 assert=
        err ") read it in gets (p.sl:19), holding no lock\n" assert-contains
        err ") read it in gets (p.sl:20), holding no lock\n" assert-contains
        err ") wrote it in puts-it (p.sl:21), holding no lock\n" assert-contains
        err ") wrote it in puts-it (p.sl:22), holding no lock\n" assert-contains
        err "threadcheck: 2 data races\n" assert-ends-with
    end
end

test "what is raced on, and the locks held"
    "struct Pair
    field a i64
    field b i64
end
[* | p:any] -> [*]
word left drop y @ let p:Pair in m mutex_lock 1 p.b! m mutex_unlock end end
[* | p:any] -> [*]
word right drop y @ let p:Pair in n mutex_lock p.b@ x! n mutex_unlock end end
word main
    m mutex_init n mutex_init
    Pair.size halloc y!
    &left &right both
    y @ hfree
    0
end
" program "" run-checked
    rc 1 assert=
    err "threadcheck: data race on a block of 16 bytes, bytes 8 to 15, allocated in main (p.sl:25)" assert-starts-with
    err "wrote it in left (p.sl:20), holding the lock 'm'\n" assert-contains
    err "read it in right (p.sl:22), holding the lock 'n'\n" assert-contains
    err "threadcheck: 1 data race\n" assert-ends-with
end

# (a race with a sleep between: the clocks find it, not the luck of the run)
test "a race of accesses far apart"
    "import time.sl
[* | p:any] -> [*]
word first drop 7 x! end
[* | p:any] -> [*]
word second drop 60 sleep_ms x @ y! end
word main &first &second both 0 end
" program "" run-checked
    err "data race on the global 'x'" assert-contains
    err "threadcheck: 1 data race\n" assert-ends-with
end

test "a block used after another thread freed it"
    "import time.sl
[* | p:any] -> [*]
word user drop y @ 5 ! end
[* | p:any] -> [*]
word freer drop 60 sleep_ms y @ hfree end
word main 64 halloc y! &user &freer both 0 end
" program "" run-checked
    err "threadcheck: data race on a block of 64 bytes, bytes 0 to 7, allocated in main (p.sl:20)" assert-starts-with
    err " freed it in freer (p.sl:19)" assert-contains
end

# A program in which two threads do the body (the thread's number, 0 or 1,
# is i), one long after the other, with nothing the checks see that orders
# them.
[*, body:ptr | len:int] -> [*, text:ptr | len:int]
word in-turn
    "import time.sl
import core/linux.sl
import slab.sl
import blk.sl
[* | i:int] -> [*]
word w let i in i 100 * sleep_ms " 2swap str_cat " end end
word main &w 0 thread_spawn ignore &w 1 thread_spawn ignore dup thread_join drop swap dup thread_join drop thread_free thread_free 0 end
" str_cat program
end

# (One thread's memory is the next one's: what the first did there is
# forgotten, and an allocator's own tables are its own: salloc's grow in the
# second thread, which frees those the first one made.)
test-each "memory another thread had before"
    ( "alloc" "4096 alloc dup i ! 4096 free" )
    ( "realloc" "65536 alloc dup 60000 + i ! 65536 5000 realloc dup i ! 5000 200000 realloc dup 190000 + i ! 200000 free" )
    ( "mmap" "0 65536 3 34 -1 0 syscall.mmap dup 0 + i ! dup 8192 + i ! dup 65528 + i ! 65536 syscall.munmap drop" )
    ( "mremap" "0 65536 3 34 -1 0 syscall.mmap dup 65528 + i ! 65536 131072 1 0 syscall.mremap dup 131064 + i ! 131072 syscall.munmap drop" )
    ( "halloc" "3000 halloc dup 2000 + i ! 300000 hrealloc dup 200000 + i ! hfree" )
    ( "blk_alloc" "100 blk_alloc dup i ! 100 blk_free 100000 blk_alloc dup 90000 + i ! 100000 blk_free" )
    ( "salloc" "20 for 24 salloc i ! end 24 salloc sfree" )
    ( "srealloc" "9000 salloc dup 8000 + i ! 100 srealloc dup i ! 9000 srealloc dup 8000 + i ! sfree 20 for 24 salloc 5000 srealloc i ! end" )
    ( "slab_realloc" "100 slab_alloc dup i ! 4000 slab_realloc dup 3000 + i ! slab_free" )
    ( "slab_allocator" "slab_allocator let a in a 64 a_alloc dup i ! a swap 64 a_free a allocator_free end" )
    ( "slab_reset" "64 slab_alloc dup i ! slab_free i if slab_reset end" )
    ( "threads" "&sleep_ms 1 thread_spawn ignore thread_free 200000 alloc dup 200000 i memset_bytes 200000 free" )
    let name nn t tn in
        t tn in-turn "" run-checked
        err "" assert-str= rc 0 assert=
    end
end

# (The block is the program's, whoever's words freed it.)
test-each "a block freed while another thread uses it"
    ( "64 salloc" "sfree" "sfree" ) ( "64 salloc" "9000 srealloc ignore" "srealloc" )
    ( "64 halloc" "9000 hrealloc ignore" "hrealloc" )
    ( "64 slab_alloc" "slab_free" "slab_free" ) ( "64 slab_alloc" "4000 slab_realloc ignore" "slab_free" )
    ( "slab_allocator x! x @ 64 a_alloc" "x @ swap 64 a_free" "slab_free" )
    ( "4096 alloc" "4096 free" "munmap" )
    let make mn gone gn by bn in
        "import time.sl
import slab.sl
import blk.sl
[* | p:any] -> [*]
word user drop y @ 5 ! end
[* | p:any] -> [*]
word freer drop 60 sleep_ms y @ " gone gn str_cat " end
word main " str_cat make mn str_cat " y! &user &freer both 0 end
" str_cat program "" run-checked
        rc 1 assert=
        err "threadcheck: data race on a block of " assert-starts-with
        err " wrote it in user (p.sl:19)" assert-contains
        err " freed it in freer (p.sl:21)" assert-contains
    end
end

test "after an error thrown out of an allocator"
    "import time.sl
import except.sl
[* | size:int] -> [*]
word none drop 7 throw end
[* | p:any] -> [*]
word first drop try 1 60 shl halloc ignore catch drop end 7 x! end
[* | p:any] -> [*]
word second drop 60 sleep_ms x @ y! end
word main &none oom_handler! &first &second both 0 end
" program "" run-checked
    err "data race on the global 'x'" assert-contains
    err "threadcheck: 1 data race\n" assert-ends-with
end

test "through words of the stdlib, and through an address"
    "import strbuf.sl
[* | p:any] -> [*]
word w drop y @ \"ab\" strbuf_append drop end
[* | p:any] -> [*]
word z drop &atomic_add let f in x 1 f call drop end end
[* | p:any] -> [*]
word zz drop 3 x! end
word main 100 strbuf_new y! &w &w both &z &zz both 0 end
" program "" run-checked
    err ", through strbuf_append" assert-contains
    err " in w (p.sl:17)" assert-contains
    err "changed it (atomic) in atomic_add (called through its address)" assert-contains
end

test "atomic against plain, bytes of a cell, a system call's buffer"
    "import core/linux.sl
[* | p:any] -> [*]
word a drop x 1 atomic_add drop y 1 u8! end
[* | p:any] -> [*]
word b drop x @ drop y 1 + 1 u8! y 7 + u8@ drop end
[* | p:any] -> [*]
word c1 drop 1 n 1 syscall.write drop end
[* | p:any] -> [*]
word c2 drop 65 n! end
word main &a &b both &c1 &c2 both 0 end
" program "" run-checked
    err "on the global 'x'" assert-contains
    err "changed it (atomic) in a (p.sl:17)" assert-contains
    err "on the global 'n', byte 0" assert-contains
    err "global 'y'" assert-lacks
    err "threadcheck: 2 data races\n" assert-ends-with
end

test-each "locks in different orders" ( "" ) ( "-O3" )
    let f fn in
        "[* | p:any] -> [*]
word ab drop m mutex_lock n mutex_lock 1 x+! n mutex_unlock m mutex_unlock end
[* | p:any] -> [*]
word ba
    drop
    flag_ atomic_load 0 == while dup do drop flag_ atomic_load 0 == end drop
    n mutex_lock
    m mutex_lock 1 x+! m mutex_unlock
    n mutex_unlock
end
[* | p:any] -> [*]
word late drop 3 for thread_yield end m mutex_lock m mutex_unlock flag_ 1 atomic_store end
[* | p:any] -> [*]
word never drop 0 0 0 0 2drop 2drop end
word main
    m mutex_init n mutex_init
    &ab 0 thread_spawn ignore &ba 0 thread_spawn ignore &late 0 thread_spawn ignore
    3 for dup thread_join drop thread_free end
    0
end
" program f fn run-checked
        rc 1 assert=
        err "threadcheck: locks taken in different orders: 2 threads can each wait for the next for ever\n" assert-starts-with
        err "took the lock 'm' in ab (p.sl:16),\n    then the lock 'n' in ab (p.sl:16)\n" assert-contains
        err "took the lock 'n' in ba (p.sl:21),\n    then the lock 'm' in ba (p.sl:22)\n" assert-contains
        err "threadcheck: 1 mistake with locks\n" assert-ends-with
    end
end

test "three locks in a circle"
    "global o
[*, a:any | b:any] -> [*]
word two let a b in a mutex_lock b mutex_lock b mutex_unlock a mutex_unlock end end
[* | p:any] -> [*]
word t1 drop m n two end
[* | p:any] -> [*]
word t2 drop n o two end
[* | p:any] -> [*]
word t3 drop o m two end
word main
    m mutex_init n mutex_init o mutex_init
    &t1 0 thread_spawn ignore &t2 0 thread_spawn ignore &t3 0 thread_spawn ignore 3 for thread_free end
    0
end
" program "" run-checked
    err "3 threads can each wait for the next for ever" assert-contains
    err "threadcheck: 1 mistake with locks\n" assert-ends-with
end

test "a mutex locked twice, unlocked by another, not locked"
    "word main
    m mutex_init
    argc 2 == if m mutex_unlock 0 ret end
    argc 3 == if m mutex_lock &mutex_unlock m thread_spawn ignore thread_free 0 ret end
    m mutex_lock
    m mutex_lock
    0
end
" program "" run-checked
    rc 1 assert=
    err "threadcheck: a thread locks a mutex that it holds, and waits for ever: the lock 'm'\n  the main thread in main (p.sl:20)\n  held by the main thread, which took it in main (p.sl:19)\n" assert-starts-with
    "p" scratch-path cmd_new "a" args 30000 cmd_timeout run
    err "threadcheck: a mutex is unlocked that is not locked: the lock 'm'\n  the main thread in main (p.sl:17)\n" assert-starts-with
    "p" scratch-path cmd_new "a b" args 30000 cmd_timeout run
    err "threadcheck: a thread unlocks a mutex that another one holds: the lock 'm'\n  thread 1 " assert-starts-with
end

test "races on purpose, and code's own locks"
    "[* | p:any:rdi] -> [*]
:asm spin_take {
.again:
    mov eax, 1
    xchg [rdi], eax
    test eax, eax
    jz .done
    pause
    jmp .again
.done:
}
;
[* | p:any:rdi] -> [*]
:asm spin_give { mov dword [rdi], 0 } ;
word take m spin_take m thread_note_locked end
word give m thread_note_unlocked m spin_give end
[* | p:any] -> [*]
word w drop 100 for take 1 x+! give 1 y+! end end
word main
    y 8 \"a counter that may miss some\" thread_note_races
    &w &w both x @ puti cr 0
end
" program "" run-checked
    rc 0 assert= err "" assert-str= out "200\n" assert-str=
end

test-each "orders of :asm code, told or not" ( "" "" 1 ) ( "flag_ thread_note_release" "flag_ thread_note_acquire" 0 )
    let r rn a an races in
        "[* | p:any:rdi] -> [*]
:asm put1 { mov qword [rdi], 1 } ;
[* | p:any:rdi] -> [* | v:any:rax]
:asm get1 { mov rax, [rdi] } ;
[* | p:any:rdi] -> [*]
:asm fill7 { mov qword [rdi], 7 } ;
[* | p:any] -> [*]
word w drop x 8 thread_note_write x fill7 " r rn str_cat " flag_ put1 end
word main
    &w 0 thread_spawn ignore
    while flag_ get1 0 == do cpu_pause end " str_cat a an str_cat "
    x 8 thread_note_read x get1 puti cr
    thread_free 0
end
" str_cat program "" run-checked
        out "7\n" assert-str=
        races if err "data race on the global 'x'" assert-contains rc 1 assert=
        else err "" assert-str= rc 0 assert= end
    end
end

# ---- Correct programs

# The program, at the default level and -O3, reports nothing.
[*, text:ptr | len:int] -> [*]
word silent
    program
    let t tn in
        t tn "" run-checked err "" assert-str= rc 0 assert=
        t tn "-O3" run-checked err "" assert-str= rc 0 assert=
    end
end

test-each "nothing is reported for"
    ( "join" "[* | p:any] -> [*]
word w drop 1 x! end
word main &w 0 thread_spawn ignore thread_free x @ drop 2 x! &w 0 thread_spawn ignore dup thread_join drop 3 x! thread_free 0 end" )
    ( "thread_done?" "[* | p:any] -> [*]
word w drop 1 x! end
word main &w 0 thread_spawn ignore while dup thread_done? 0 == do thread_yield end x @ drop thread_free 0 end" )
    ( "a mutex" "[* | p:any] -> [*]
word w drop 500 for m mutex_lock 1 x+! x @ y! m mutex_unlock end end
word main m mutex_init &w &w both 0 end" )
    ( "a mutex held at the first start" "[* | p:any] -> [*]
word w drop m mutex_lock 1 x+! m mutex_unlock end
word main m mutex_init m mutex_lock &w 0 thread_spawn ignore 5 x! m mutex_unlock thread_free 0 end" )
    ( "trylock" "[* | p:any] -> [*]
word w drop 200 for m mutex_trylock if 1 x+! m mutex_unlock end end end
word main &w &w both 0 end" )
    ( "an atomic flag" "[* | p:any] -> [*]
word w drop 7 x! flag_ 1 atomic_store end
word main &w 0 thread_spawn ignore while flag_ atomic_load 0 == do cpu_pause end x @ puti cr 8 x! thread_free 0 end" )
    ( "a lock of atomic_cas" "[* | p:any] -> [*]
word w drop 300 for while flag_ 0 1 atomic_cas 0 == do cpu_pause end 1 x+! flag_ 0 atomic_store end end
word main &w &w both 0 end" )
    ( "a semaphore" "[* | p:any] -> [*]
word w drop 9 x! m sem_post end
word main m 0 sem_init &w 0 thread_spawn ignore m sem_wait x @ drop 1 x! thread_free 0 end" )
    ( "a condition variable" "[* | p:any] -> [*]
word w drop m mutex_lock 1 x! n cond_signal m mutex_unlock end
word main m mutex_init n cond_init &w 0 thread_spawn ignore m mutex_lock while x @ 0 == do n m cond_wait end 2 x! m mutex_unlock thread_free 0 end" )
    ( "a timed wait" "[* | p:any] -> [*]
word w drop m mutex_lock 1 x! n cond_broadcast m mutex_unlock end
word main m mutex_init n cond_init &w 0 thread_spawn ignore m mutex_lock while x @ 0 == do n m 5 cond_wait_ms drop end m mutex_unlock thread_free 0 end" )
    ( "a channel" "[* | p:any] -> [*]
word w drop 200 for 8 halloc dup 7 ! x @ swap chan_put drop end x @ chan_close end
word main 4 chan_new x! &w 0 thread_spawn ignore while x @ chan_get do dup dup @ 1 + ! x @ chan_len drop hfree end drop thread_free x @ chan_free 0 end" )
    ( "a wait group" "[* | p:any] -> [*]
word w drop 1 x! y @ wg_done end
word main wg_new dup y! 1 wg_add &w 0 thread_spawn ignore y @ wg_wait x @ drop 1 x! thread_free y @ wg_free 0 end" )
    ( "once" "[* | p:any] -> [*]
word w drop flag_ q( 5 x! ) once x @ drop end
word main &w &w both 0 end" )
    ( "a read-write lock" "[* | p:any] -> [*]
word w drop 50 for y @ rw_write_lock 1 x+! y @ rw_write_unlock end end
[* | p:any] -> [*]
word r drop 50 for y @ rw_read_lock x @ drop y @ rw_read_unlock end end
word main rw_new y! &w &r both &w &w both y @ rw_free 0 end" )
    ( "a pipe" "import core/linux.sl
[* | p:any] -> [*]
word w drop 5 x! y 4 + u32@ \"a\" syscall.write drop end
word main y 0 syscall.pipe2 drop &w 0 thread_spawn ignore y u32@ n 1 syscall.read drop x @ drop 6 x! thread_free 0 end" )
    ( "the heap" "[* | p:any] -> [*]
word w drop 500 for i in i 63 band 8 + halloc dup i ! 200 hrealloc dup 192 + i ! hfree end end
word main &w &w both &w &w both 0 end" )
    ( "threads one after the other" "[* | p:any] -> [*]
word w drop 1 x+! end
word main 40 for &w 0 thread_spawn ignore thread_free end x @ puti cr 0 end" )
    ( "a thread of a thread" "[* | p:any] -> [*]
word v drop 1 x+! end
[* | p:any] -> [*]
word w drop 1 x! &v 0 thread_spawn ignore thread_free 1 x+! end
word main &w 0 thread_spawn ignore thread_free 1 x+! 0 end" )
    ( "the same order of locks" "[* | p:any] -> [*]
word w drop 100 for m mutex_lock n mutex_lock 1 x+! n mutex_unlock m mutex_unlock end end
word main &w &w both 0 end" )
    ( "different orders under a third lock" "global o
[* | p:any] -> [*]
word w drop o mutex_lock m mutex_lock n mutex_lock 1 x+! n mutex_unlock m mutex_unlock o mutex_unlock end
[* | p:any] -> [*]
word v drop o mutex_lock n mutex_lock m mutex_lock 1 x+! m mutex_unlock n mutex_unlock o mutex_unlock end
word main &w &v both 0 end" )
    ( "different orders, a flag under a mutex between" "import time.sl
global o
global cv
[* | p:any] -> [*]
word w drop
    m mutex_lock n mutex_lock n mutex_unlock m mutex_unlock
    o mutex_lock 1 x! cv cond_signal o mutex_unlock
end
word main &w 0 thread_spawn ignore 40 sleep_ms
    o mutex_lock while x @ 0 == do cv o cond_wait end o mutex_unlock
    n mutex_lock m mutex_lock m mutex_unlock n mutex_unlock thread_free 0 end" )
    ( "different orders, never at once" "[* | p:any] -> [*]
word w drop m mutex_lock n mutex_lock n mutex_unlock m mutex_unlock end
word main n mutex_lock m mutex_lock m mutex_unlock n mutex_unlock &w 0 thread_spawn ignore thread_free n mutex_lock m mutex_lock m mutex_unlock n mutex_unlock 0 end" )
    let name nn t tn in t tn silent end
end

test-each "tests/ programs with threads, unchanged"
    ( "chan_many" ) ( "threads_sync_test" ) ( "threads_more_test" ) ( "threads_state" ) ( "defer_gs_threads" ) ( "callback_threads" )
    let n nn in
        "tests/general/" n nn str_cat ".sl" str_cat root-path
        let p pn in
            root l2s-in p pn cmd_arg "--check-threads --no-cache -o" args n nn scratch-path cmd_arg 120000 cmd_timeout run
            code if "does not build:\n" out+err str_cat fail-test end
            n nn scratch-path cmd_new 60000 cmd_timeout run
            rc 0 assert= err "threadcheck" assert-lacks
            out p pn 3 - ".expected" str_cat file_read ignore assert-str=
        end
    end
end

test "the stdlib's words from two threads at once"
    "import tz.sl
import log.sl
import str.sl
import strbuf.sl
import regex.sl
import rand.sl
import hash.sl
import json.sl
import sma.sl
import slab.sl
[* | i:int] -> [*]
word w let i in
    40 for
        0 local_offset drop
        x @ i chan_put drop
        x @ chan_len drop
        x @ chan_try_get 2drop
        \"(a+)b\" \"xaab\" regex_matches? drop
        \"abc\" crc32 drop
        rand drop
        flag_ q( 1 y! ) once
        i int>str 2drop
        24 salloc dup i ! sfree
        \"[1, 2, {}]\" json_parse json_free
    end
end end
word main
    100 chan_new x! LOG_WARN log_set_level
    &w 1 thread_spawn ignore &w 2 thread_spawn ignore &w 3 thread_spawn ignore 3 for thread_free end
    x @ chan_free 0
end
" program "" run-checked
    err "" assert-str= rc 0 assert=
end

test "with no threads, or not a program, nothing"
    "import stdlib.sl\nword main 1 puti cr 0 end\n" "" run-checked
    rc 0 assert= out "1\n" assert-str= err "" assert-str=
    "p.sl" scratch-path let s sn in
        scratch l2s-in s sn cmd_arg "--check-threads --artifact shared --no-cache -o" args "p.so" scratch-path cmd_arg run
        code 0 assert=
    end
end

# ---- Random programs

global r-state
# 0 to n - 1.
[* | n:int] -> [* | k:int]
word rnd r-state @ 6364136223846793005 * 1442695040888963407 + dup r-state! 33 shr swap % end wrapping

global r-b                      # the program
[*, addr:ptr | len:int] -> [*]
word t+ r-b @ -rot strbuf_append drop end
[* | n:int] -> [*]
word n+ r-b @ swap strbuf_append_int drop end

global r-threads
global r-phases
global r-want                   # the names of the cells raced on, a space after each
global r-order                  # locks in two orders: 0 none, 1 with nothing between, 2 one after the other
sized_global r-plant 1024       # by phase and thread: the cell it accesses first (0: none), 1 to write

[*, phase:int | thread:int] -> [* | addr:ptr]
word r-cell swap 8 * + 16 * r-plant + end

# Some code of a thread that races with nothing.
[*, thread:int | deep:any] -> [*]
word random-op
    let t deep in
        10 rnd let k in
            k 3 < if
                # a cell under its lock (another lock inside at most, a later one)
                3 rnd let l in
                    "  m" t+ l n+ " mutex_lock " t+
                    3 rnd match
                        [0] => "1 c" t+ l n+ "+! " t+
                        [1] => "c" t+ l n+ " @ 3 * c" t+ l n+ "! " t+
                        [_] => "b" t+ l n+ " " t+ 16 rnd n+ " + " t+ 100 rnd n+ " u8! " t+
                    end
                    l 2 < deep 0 == and 3 rnd 0 == and if
                        "m" t+ l 1 + n+ " mutex_lock 2 c" t+ l 1 + n+ "+! m" t+ l 1 + n+ " mutex_unlock " t+
                    end
                    "m" t+ l n+ " mutex_unlock\n" t+
                end
            elif k 4 == if
                "  a" t+ 2 rnd n+ " 1 atomic_add drop\n" t+
            elif k 5 == if
                "  own " t+ t 8 * n+ " + dup @ " t+ 9 rnd n+ " + !\n" t+
            elif k 6 == if
                "  bytes " t+ t n+ " + dup u8@ 1 + 255 band u8!\n" t+
            elif k 7 == if
                "  ro " t+ 4 rnd 8 * n+ " + @ drop\n" t+
            elif k 8 == if
                "  " t+ 8 200 rnd + n+ " halloc dup " t+ t n+ " ! hfree\n" t+
            else
                "  rw rw_read_lock rw 40 + @ drop rw rw_read_unlock  rw rw_write_lock rw 40 + 1 +! rw rw_write_unlock\n" t+
            end
        end
    end
end

# r-b the program, r-want the cells it races on.
[* | seed:int] -> [*]
word random-program
    9973 * 17 + r-state!
    5 for 2 rnd drop end
    65536 strbuf_new r-b! 256 strbuf_new r-want!
    3 rnd 2 + r-threads! 3 rnd 1 + r-phases!
    r-plant 1024 memzero 3 rnd r-order!
    "import stdlib.sl\nimport time.sl\nglobal k0\nglobal k1\nimport lang/gvars.sl\nimport threads.sl\nimport hma.sl\n" t+
    3 for i in "global m" t+ i n+ "\nglobal c" t+ i n+ "\nsized_global b" t+ i n+ " 16\n" t+ end
    "global a0\nglobal a1\nsized_global own 64\nglobal bytes\nsized_global ro 32\nglobal rwp\nword rw rwp @ end\n" t+
    r-phases @ for p in
        "global g" t+ p n+ "\n" t+
        # (at most one cell raced on in a phase: two threads, a write at least)
        3 rnd if
            "global r" t+ p n+ "\n" t+
            r-want @ "r" strbuf_append drop r-want @ p strbuf_append_int drop r-want @ " " strbuf_append drop
            r-threads @ rnd dup r-threads @ 1 - rnd 1 + + r-threads @ %
            3 rnd
            let t1 t2 how in
                p t1 r-cell dup p 1 + ! 8 + how 2 != !
                p t2 r-cell dup p 1 + ! 8 + how 1 != !
            end
        end
    end
    r-threads @ for t in
        "#t" t+ t n+ " [* | p:any] -> [*]\nword t" t+ t n+ "\n  drop\n" t+
        r-phases @ for p in
            # (the sleep: so that the two do not get stuck in the run)
            p 0 == t 0 == and r-order @ and if "  k0 mutex_lock k1 mutex_lock k1 mutex_unlock k0 mutex_unlock\n" t+ end
            p 0 == t 1 == and r-order @ 1 == and if "  40 sleep_ms k1 mutex_lock k0 mutex_lock k0 mutex_unlock k1 mutex_unlock\n" t+ end
            4 rnd for t 0 random-op end
            "  g" t+ p n+ " @ wg_done g" t+ p n+ " @ wg_wait\n" t+
            p 0 == t 1 == and r-order @ 2 == and if "  k1 mutex_lock k0 mutex_lock k0 mutex_unlock k1 mutex_unlock\n" t+ end
            p t r-cell
            let c in
                c @ if
                    c 8 + @ if "  5 r" t+ p n+ "!\n" t+ else "  r" t+ p n+ " @ drop\n" t+ end
                end
            end
            6 rnd for t 0 random-op end
        end
        "end\n" t+
    end
    "word main\n  rw_new rwp!\n  3 for i in ro i 8 * + i ! end\n" t+
    r-phases @ for p in "  wg_new g" t+ p n+ "! g" t+ p n+ " @ " t+ r-threads @ n+ " wg_add\n" t+ end
    r-threads @ for t in "  &t" t+ t n+ " 0 thread_spawn ignore\n" t+ end
    "  " t+ r-threads @ n+ " for thread_free end\n  c0 @ c1 @ + a0 @ + own @ + bytes @ + drop 1 c0! 1 a0!\n" t+
    r-phases @ for p in p 0 r-cell drop "  g" t+ p n+ " @ wg_free\n" t+ end
    "  rw rw_free 0\nend\n" t+
end

# The names in the races reported by the last run, each once, in order.
[*] -> [*, addr:ptr | len:int]
word reported
    256 strbuf_new
    let b in
        9 for p in
            "global 'r" p int>s str_cat "'" str_cat
            err 2swap contains? if b "r" strbuf_append drop b p strbuf_append_int drop b " " strbuf_append drop end
        end
        b strbuf_detach
    end
end

[*, name:ptr, n:int | default:int] -> [* | value:int]
word env-int
    let a n d in a n getenv if parse_int not if drop d end else 2drop d end end
end

@timeout 86400000
test "random programs whose races are known"
    "L2_FUZZ_SEED" 1 env-int "L2_FUZZ_PROGRAMS" 12 env-int
    let seed count in
        count for i in
            seed i + random-program
            r-b @ strbuf_str i 3 % match [0] => "" [1] => "-O3" [_] => "-O1" end run-checked
            reported r-want @ strbuf_str streq not
            err "different orders" contains? r-order @ 1 == != or
            r-want @ strbuf_len 0 == r-order @ 1 != and rc 0 == != or if
                "seed " seed i + int>s str_cat ": races on: " str_cat r-want @ strbuf_str str_cat
                r-order @ 1 == if ", and an order of locks" str_cat end
                "\nreported: " str_cat reported str_cat "\n" str_cat out+err str_cat fail-test
            end
        end
    end
end
