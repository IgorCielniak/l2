# The heap profiler in the compiler under test: --heap-profile builds record
# what they allocate in l2heap.out, by the calls that led there, and
# l2prof --heap reports it by source line: every block, whichever thread
# frees it and however the program ends; what a fork's child has; what grew
# in a program that runs.
#
#   selfhost/l2s tools/l2tests/test_heap_profile.sl -o build/l2tests/test_heap_profile
#   build/l2tests/test_heap_profile

import ./support.sl
import time.sl
import process.sl
import ../prof/heap.sl

# Fails the test (with WHAT and the run's output) unless the last run
# exited with 0.
[*, what:ptr | what_len:int] -> [*]
word ok
    code 0 == if 2drop ret end
    " failed (exit " str_cat code int>s str_cat "):\n" str_cat out+err str_cat fail-test
end

# Runs the program in the scratch directory.
[*, prog:ptr | prog_len:int] -> [*]
word in-scratch scratch-path cmd_new scratch cmd_cwd 60000 cmd_timeout run end

# SOURCE built into "p" with --heap-profile and the flags.
[*, source:ptr, len:int, flags:ptr | flags_len:int] -> [*]
word build-heap
    let s sn f fn in
        "p.sl" s sn write-scratch
        let a n in
            scratch l2s-in a n cmd_arg "--no-cache --heap-profile -W no-all -o p" args f fn args 60000 cmd_timeout run
            "the build" ok
        end
    end
end

# l2prof --heap in the scratch directory.
[*, args:ptr | args_len:int] -> [*]
word heap-report
    let a n in
        "build/l2prof" root-path cmd_new "--heap" cmd_arg a n args scratch cmd_cwd 60000 cmd_timeout run
    end
end

# What the profile (g_heap) has for a line, "p.sl:N".
global g_heap
[*, where:ptr | where_len:int] -> [* | line:HeapLine]
word line-of
    let a n in
        g_heap @ Heap.lines@ da_len for i in
            g_heap @ Heap.lines@ i da_get
            let l in
                l HeapLine.place@ if
                    g_heap @ l HeapLine.place@ heap_place_file path_base ":" str_cat
                    l HeapLine.place@ HeapPlace.line@ int>str str_cat a n streq if l ret end
                end
            end
        end
        "nothing for " a n str_cat fail-test 0
    end
end

# The profile of "p" read into g_heap.
[*, file:ptr | file_len:int] -> [*]
word open-profile
    scratch-path let f fn in "p" scratch-path f fn heap_open end
    dup not if drop heap_error fail-test ret end
    g_heap!
end

# The line allocated so many blocks and bytes, and so many are in use.
[*, where:ptr, where_len:int, times:int, bytes:int, blocks:int | live:int] -> [*]
word has
    let w wn t b u l in
        w wn line-of
        let r:HeapLine in
            r.times@ t assert= r.bytes@ b assert= r.blocks@ u assert= r.live@ l assert=
        end
    end
end

const LINES "import stdlib.sl
import hma.sl
import str.sl
inline word grab 100 halloc end
macro twice (n) `$n halloc drop $n halloc drop` emit ;
word leaf 24 halloc end
word text
    \"abc\" \"defg\" str_cat
end
word deep dup if 1 - deep else drop 40 halloc end end
word main
    leaf hfree
    grab drop
    twice 50
    7 for 10 halloc drop end
    text 2drop
    3 deep hfree
    0
end
"

test-each "each line's blocks" ( "" ) ( "-O2" ) ( "-O3" ) ( "-O0" ) ( "--debug" ) ( "--pie" ) ( "--backend nasm" ) ( "--coverage" )
    let f fn in
        LINES f fn build-heap
        "p" in-scratch "the program" ok
        "l2heap.out" open-profile
        "p.sl:6" 1 24 0 0 has
        # (--coverage has the lines of an inline word's own text, and both it
        # and --debug those of a macro's)
        f fn "--coverage" streq if "p.sl:4" else "p.sl:13" end 1 100 1 100 has
        f fn "--coverage" streq f fn "--debug" streq or if "p.sl:5" else "p.sl:14" end 2 100 2 100 has
        "p.sl:15" 7 70 7 70 has
        # (the stdlib's str_cat: the line that called it; 7 bytes and a NUL)
        "p.sl:8" line-of let l:HeapLine in l.times@ 1 assert= l.blocks@ 1 assert= l.live@ 7 assert>= end
        "p.sl:10" 1 40 0 0 has
        g_heap @ heap_free
    end
end

const PATHS "import stdlib.sl
import hma.sl
word walk
    let n seed in
        n 0 == if 8 halloc drop ret end
        seed 1 band if n 1 - seed 2 / walk else n 1 - seed 2 / walk end
    end
end
word main
    4096 for i in 12 i walk end
    100 halloc 100 for 60 hrealloc end hfree
    hshutdown
    16 halloc drop
    0
end
"

test "the report"
    LINES "" build-heap
    "p" in-scratch "the program" ok
    "p" heap-report "l2prof --heap" ok
    out "blocks allocated" assert-contains out "never freed" assert-contains
    out "      70 B        7      70 B      70 B        7  p.sl:15  main" assert-contains
    out "p.sl:6  leaf" assert-contains
    "p --leaks" heap-report "--leaks" ok
    out "p.sl:15  main" assert-contains out "p.sl:6  leaf" assert-not-contains
    "p --paths --at p.sl:10" heap-report "--paths" ok
    out "  halloc\n  > p.sl:10  deep\n    p.sl:10  deep\n    p.sl:10  deep\n    p.sl:10  deep\n    p.sl:17  main\n" assert-contains
    "p --by nothing" heap-report code 2 assert= err "--by is allocated" assert-contains
    "p nope.out" heap-report code 1 assert= err "no heap profile nope.out" assert-contains
    "p p.sl" heap-report code 1 assert= err "is no heap profile" assert-contains
    # (a file cut or changed: its first record says it has 16 million calls)
    "l2heap.out" read-scratch let a n in
        a 266 + 0xff u8! "cut.out" a n write-scratch 2drop
    end
    "p --paths cut.out" heap-report "a changed file" ok
    out "blocks allocated" assert-contains out "> p.sl" assert-not-contains
    # (the profile of the build before)
    PATHS "" build-heap
    "p" heap-report code 1 assert= err "is of another build of p" assert-contains
end

const REALLOC "import stdlib.sl
import hma.sl
word main
    16 halloc
    100 hrealloc
    2000 halloc drop
    5000 hrealloc
    8 halloc 0 hrealloc drop
    0 32 hrealloc drop
    hfree
    5000 alloc
    5000 20000 realloc
    dup 4096 free
    4096 + 15904 free
    8192 alloc 8192 free
    12288 alloc 4096 free
    0
end
"

test-each "realloc, and mappings" ( "" ) ( "-O3" )
    REALLOC 2swap build-heap
    "p" in-scratch "the program" ok
    "l2heap.out" open-profile
    "p.sl:4" 1 16 0 0 has
    "p.sl:5" 1 100 0 0 has
    "p.sl:6" 1 2000 1 2000 has
    "p.sl:7" 1 5000 0 0 has
    "p.sl:8" 1 8 0 0 has
    "p.sl:9" 1 32 1 32 has
    "p.sl:11" 1 5000 0 0 has
    "p.sl:12" 1 20000 0 0 has
    "p.sl:15" 1 8192 0 0 has
    # (a part of a mapping freed: the rest is in use)
    "p.sl:16" 1 12288 1 8192 has
    g_heap @ heap_in_use 3 assert= 10224 assert=
    g_heap @ heap_free
end

const THREADS "import stdlib.sl
import hma.sl
import threads.sl
sized_global g_ring 8000
word fill
    let k in
        20000 for i in
            i 63 band 1 + halloc
            g_ring k 125 * i 125 % + 8 * + swap atomic_xchg hfree
        end
        0
    end
end
word main
    8 for k in &fill k thread_spawn ignore end
    8 for thread_join drop end
    1000 for i in g_ring i 8 * + @ hfree end
    33 halloc drop
    0
end
"

test-each "threads that free each other's blocks" ( "" ) ( "-O3" )
    THREADS 2swap build-heap
    "p" in-scratch "the program" ok
    "l2heap.out" open-profile
    "p.sl:8" line-of let l:HeapLine in l.times@ 160000 assert= l.blocks@ 0 assert= l.live@ 0 assert= end
    "p.sl:18" 1 33 1 33 has
    g_heap @ heap_free
end

const PIECES "import stdlib.sl
import hma.sl
import arena.sl
import pool.sl
import slab.sl
word main
    65536 arena_new
    let a in
        100 for a 24 arena_alloc drop end
        a arena_reset drop
        10 for a 100 64 arena_alloc_aligned drop end
        a arena_free
    end
    40 pool_new
    let p in
        5 for p pool_alloc p swap pool_release end
        p pool_free
    end
    3 for 48 slab_alloc slab_free end
    slab_reset
    4096 arena_new_heap 8 arena_alloc drop
    0
end
"

test "arenas, pools and slab: counted, and no leak when they are freed"
    PIECES "" build-heap
    "p" in-scratch "the program" ok
    "l2heap.out" open-profile
    "p.sl:9" line-of let l:HeapLine in l.pieces@ 100 assert= l.piece_bytes@ 2400 assert= l.live@ 0 assert= end
    "p.sl:11" line-of let l:HeapLine in l.pieces@ 10 assert= l.piece_bytes@ 1000 assert= end
    "p.sl:16" line-of let l:HeapLine in l.pieces@ 5 assert= l.piece_bytes@ 200 assert= l.live@ 0 assert= end
    "p.sl:19" line-of let l:HeapLine in l.pieces@ 3 assert= l.piece_bytes@ 144 assert= l.blocks@ 0 assert= end
    # (the one never freed: its chunk)
    "p.sl:21" line-of let l:HeapLine in l.pieces@ 1 assert= l.blocks@ 1 assert= l.live@ 4096 assert= end
    g_heap @ heap_in_use 1 assert= drop
    g_heap @ heap_free
    "p" heap-report out "Handed out by arenas, pools and slab" assert-contains
end

# (each way a program ends: what it had then is in the file)
test-each "ends in the middle" ( "exit" "3 exit" 3 ) ( "a signal" "syscall.getpid 9 syscall.kill drop" 137 ) ( "a fault" "0 @ drop" -1 ) ( "a throw" "77 throw" -1 ) ( "exit_group" "5 syscall.exit_group" 5 )
    let what whatn how hown st in
        "import stdlib.sl\nimport hma.sl\nimport except.sl\nword inner 64 halloc drop " how hown str_cat " end\nword main 10 halloc drop inner 20 halloc drop 0 end\n" str_cat "" build-heap
        "p" in-scratch
        st 0 >= if code st assert= else code 0 assert!= end
        "l2heap.out" open-profile
        "p.sl:4" 1 64 1 64 has
        "p.sl:5" 1 10 1 10 has
        g_heap @ heap_free
    end
end

const FORKED "import stdlib.sl
import hma.sl
import process.sl
word main
    100 halloc
    10 for 32 halloc drop end
    fork ignore dup 0 == if
        drop hfree
        3 for 7 halloc drop end
        0 exit
    end
    0 0 0 syscall.wait4 drop
    50 halloc drop
    0
end
"

test "a child made with fork has a file of its own"
    FORKED "" build-heap
    "p" in-scratch "the program" ok
    "l2heap.out" open-profile
    "p.sl:5" 1 100 1 100 has
    "p.sl:6" 10 320 10 320 has
    "p.sl:13" 1 50 1 50 has
    g_heap @ heap_pid g_heap @ heap_free
    let parent in
        0
        let seen in
            scratch listdir ignore
            let d in
                d dl_len for i in
                    d i dl_name "l2heap.out." starts_with? if
                        1 seen+!
                        d i dl_name open-profile
                        # (born with its parent's blocks, one of them freed)
                        "p.sl:5" 1 100 0 0 has
                        "p.sl:6" 10 320 10 320 has
                        "p.sl:9" 3 21 3 21 has
                        g_heap @ Heap.data@ 96 + @ parent assert=
                        g_heap @ heap_free
                    end
                end
                d dl_free
            end
            seen 1 assert=
        end
    end
end

# (4096 paths, more than the first tables and the file's first length hold)
test-each "many paths, and hshutdown" ( "" ) ( "-O3" )
    PATHS 2swap build-heap
    "p" in-scratch "the program" ok
    "l2heap.out" scratch-path file_size 0 assert= 262144 assert>
    "l2heap.out" open-profile
    "p.sl:5" 4096 32768 0 0 has
    "p.sl:11" 101 6100 0 0 has
    "p.sl:13" 1 16 1 16 has
    g_heap @ heap_full? 0 assert=
    g_heap @ heap_peak 32868 assert=
    g_heap @ Heap.paths@ da_len 4000 assert>
    g_heap @ heap_free
end

test "the peak is what each line had then"
    "import stdlib.sl
import hma.sl
word main
    1000 halloc
    3000 halloc hfree
    500 halloc
    2600 halloc
    hfree hfree hfree
    3500 halloc hfree
    0
end
" "" build-heap
    "p" in-scratch "the program" ok
    "l2heap.out" open-profile
    g_heap @ heap_peak 4100 assert=
    "p.sl:4" line-of HeapLine.peak@ 1000 assert=
    "p.sl:5" line-of HeapLine.peak@ 0 assert=
    "p.sl:6" line-of HeapLine.peak@ 500 assert=
    "p.sl:7" line-of HeapLine.peak@ 2600 assert=
    "p.sl:9" line-of HeapLine.peak@ 0 assert=
    g_heap @ heap_free
end

const SERVER "import stdlib.sl
import hma.sl
import time.sl
word keeps 200 halloc drop end
word gives 300 halloc hfree end
word main
    1000 halloc drop
    3 for keeps gives end
    \"ready\" puts
    begin getc ignore 10 == if keeps keeps gives \"ready\" puts else break end again
    0
end
"

# Reads the server's line.
[* | fd:Fd] -> [*]
word ready
    let fd in
        8 halloc
        let b in
            begin fd b 1 read ignore if b u8@ '\n' == else 1 end if break end again
            b hfree
        end
    end
end

test "what has grown in a program that runs"
    SERVER "" build-heap
    "p" scratch-path cmd_new scratch cmd_cwd
    let c in
        c cmd_spawn_pipes 0 assert=
        let pid in_ out_ in

            "--attach " pid as int int>str str_cat
            let look lookn in
                out_ ready
                look lookn heap-report "the first look" ok
                out "the first look: what is in use" assert-contains
                out "p.sl:7  main" assert-contains
                in_ "\n" write_all ignore out_ ready
                look lookn " --paths" str_cat heap-report "the second look" ok
                out "since the last look" assert-contains
                out "    +400 B       +2    1000 B        5  p.sl:4  keeps" assert-contains
                out "p.sl:7" assert-not-contains out "p.sl:5" assert-not-contains
                out "> p.sl:4  keeps\n    p.sl:10  main" assert-contains
                look lookn heap-report "the third look" ok
                out "(none)" assert-contains
                # (the same program started again there has a file of its own)
                "p" in-scratch
                look lookn heap-report
                code 1 assert= err "was replaced" assert-contains
                in_ "x" write_all ignore
                in_ close ignore out_ close ignore
                c pid cmd_wait_status 0 assert=
            end
        end
        c cmd_free
    end
    "--attach 1" heap-report code 1 assert=
    "--attach " getpid as int int>str str_cat heap-report code 1 assert= err "is not built with --heap-profile" assert-contains
end

test-each "what it does not go with" ( "--profile" "each needs the program to itself" ) ( "--check-memory" "each has the allocators to itself" ) ( "--leak-check" "l2prof --heap --leaks" ) ( "--artifact shared" "only a program" )
    let f fn m mn in
        "q.sl" "word main 0 end\n" write-scratch 2drop
        scratch l2s-in "q.sl --heap-profile -o q" args f fn args run
        code 2 assert= err m mn assert-contains
    end
end

test "a program without the stdlib, and one whose directory cannot be written"
    ":asm f { mov rdi, 7 } ;\nword main 3 end\n" "" build-heap
    "p" in-scratch code 3 assert=
    LINES "" build-heap
    "no" scratch-path mkdir_p ignore "no" scratch-path 365 chmod ignore
    "p" scratch-path cmd_new "no" scratch-path cmd_cwd run
    code 0 assert=
    syscall.getuid if err "l2heap.out cannot be written here: the program runs without its profile\n" assert-str= end
    "no" scratch-path 493 chmod ignore
end

test "without the option the program has nothing of it"
    "p.sl" LINES write-scratch
    let s sn in
        scratch l2s-in s sn cmd_arg "--no-cache -W no-all --emit-asm -o -" args run
        "the build" ok
        out "hp_" assert-not-contains out "_hp" assert-not-contains
    end
end
