# test_l2db_core - l2db on core files (tools/db/corefile.sl): those it writes
# (gcore) and, where the kernel writes them into the program's directory
# (/proc/sys/kernel/core_pattern, which is not changed), the kernel's: the
# place, why it ended, the stacks, locals, memory and threads; what a core file
# cannot do; files that are none, cut short, or of another program.

import ./tools_support.sl
import process.sl

global __db_tool            # the debugger this test built (a path), or 0

const CRASH "import stdlib.sl
import lang/gvars.sl
global g_total
[* | list:any] -> [* | sum:any]
word sum-list
    0 let list sum in
        list @ for i in
            list i 1 + 8 * + @ sum+!
        end
        sum
    end
end noinline
[*, name:str | list:any] -> [*]
word report
    let name:str list in
        name write_buf list sum-list dup g_total swap +! puti cr
    end
end noinline
word main
    argc 1 > if 1 argv@ dup strlen puts end
    \"small\" [ 1 2 3 ] report
    77 \"none\" 16 report
    0
end
"

# CRASH built as p in the scratch directory.
[*, options:ptr | options_len:int] -> [*]
word build "p.sl" CRASH write-scratch 2drop "p.sl --no-cache -o p " 2swap str_cat comp ok end

# l2db there with the options (split at spaces).
[* | options:str] -> [* | cmd:ptr]
word db-cmd
    let a:str in __db_tool "l2db" _sup_tool dup strlen cmd_new a args scratch cmd_cwd 120000 cmd_timeout end
end

[*, options:str | commands:str] -> [*]
word db let a:str c:str in a db-cmd c cmd_stdin run end end

test-each "a core file of its own: place, signal, stacks, locals, memory"
    ( "--debug" ) ( "--debug --pie" )
    build
    "p a" "run\ngcore p.core\nq\n" db ok
    out "Program received SIGSEGV\nsum-list at p.sl:7\n" assert-contains
    out "Core file of " assert-contains out " written: p.core (" assert-contains
    # (a small one's size, not rounded to MB)
    out " KB)\n" assert-contains
    "--core p.core" "where\nstack\nlocals\nprint list 1 +\nx 16 1\nframe 1\nlocals\nprint name\nprint g_total\nthreads\nregs\nlist\nq\n" db ok
    out ": ./p a\nEnded by SIGSEGV: address 0x10, where nothing is mapped\nsum-list at p.sl:7\n7\t        list @ for i in\n" assert-contains
    out "#0  sum-list at p.sl:7\n#1  report at p.sl:16\n#2  main at p.sl:22\n#3  _start\n(l2db) <2> 77 16\n(l2db) sum = 0\nlist = 16\n(l2db) 17\n(l2db) 0x10: cannot be read\n" assert-contains
    out "list = 16\nname = \"none\"\n(l2db) \"none\"\n(l2db) 6\n(l2db) * 1  " assert-contains
end

test "what needs a process says why not; run starts the program with what it had"
    "--debug" build
    "p a" "run\ngcore p.core\nq\n" db ok
    "--core p.core" "step\nc\nrecord\nrstep\ngcore q.core\nattach 1\nbreak report\nrun\nstack\nq\n" db ok
    out "(l2db) step: a core file is what was left of a program, nothing runs any more.  `run` starts the program anew, with the arguments it had; to go back" assert-contains
    out "(l2db) c: a core file is" assert-contains
    out "(l2db) record: a core file is" assert-contains
    out "(l2db) rstep: a core file is" assert-contains
    out "(l2db) gcore: a core file is" assert-contains
    out "(l2db) a program is debugged already" assert-contains
    out "a\nBreakpoint 1, report at p.sl:" assert-contains
    "q.core" scratch-path exists? assert-false
    # (and closed: record and run go back from the crash)
    "--core p.core" "kill\nrecord\nrun\nlast-write g_total\nq\n" db ok
    out "g_total is written here\n(past 2) report at p.sl:16\n" assert-contains
    "p" "core p.core p\nstack\ndetach\nstack\nq\n" db ok
    out "(l2db) <2> 77 16\n(l2db) The core file is closed\n(l2db) the program is not running" assert-contains
end

test "a core file at a breakpoint: no signal, and the code without the int3"
    "--debug" build
    "p" "break sum-list\nrun\ngcore p.core\nq\n" db ok
    # (the code of the first page is compared with the program's)
    "--core p.core" "where\nq\n" db ok
    out "No signal ended it: the file was made while it ran (gcore)\nsum-list at p.sl:6\n" assert-contains
end

test "optimized, without lines"
    "-O2" build
    "p" "run\ngcore p.core\nq\n" db ok
    "--core p.core" "where\nlocals\nq\n" db ok
    out "Ended by SIGSEGV: address 0x" assert-contains
    out "\nsum-list\n(l2db) #0  sum-list\n#1  report\n#2  main\n#3  _start\n(l2db) no locals here\n" assert-contains
end

test "the program of a core file: another one, built again, gone"
    "--debug" build
    "p" "run\ngcore p.core\nq\n" db ok
    "p.sl --no-cache -O2 -o other" comp ok
    "--core p.core other" "" db
    code 1 assert= out "other is not the program that made this core file: " assert-contains
    out "Give the one that ran, or build it from the source it had" assert-contains
    "p" scratch-path "kept" scratch-path rename ignore
    "--core p.core" "" db
    code 1 assert= out "/p, is not there any more: give the program, core FILE PROGRAM\n" assert-contains
    "--core p.core kept" "where\nq\n" db ok out "#0  sum-list at p.sl:7\n" assert-contains
    "p.sl" CRASH "77 " "7777777777 " replace write-scratch 2drop
    "p.sl --no-cache --debug -o p" comp ok
    "--core p.core" "" db
    code 1 assert= out ".  It was built again since.  Give the one that ran" assert-contains
end

# The code is the same and only its lines are not: the build id tells.
test-each "a core file and a program changed since, by the build id" ( "--debug" ) ( "--debug --pie" ) ( "--debug --linker ld" )
    let o on in
        o on "--linker ld" ends_with? if "ld" which nip nip not if "ld is needed" skip-test end end
        o on build
        "p" "run\ngcore p.core\nq\n" db ok
        # (built again from the same source: the same program)
        o on build
        "--core p.core" "where\nq\n" db ok
        out "#0  sum-list at p.sl:7\n" assert-contains out "was built again since" assert-not-contains
        "p.sl" "\n" CRASH str_cat write-scratch 2drop
        "p.sl --no-cache -o p " o on str_cat comp ok
        "--core p.core" "" db
        code 1 assert= out "it was made of something else (its build id is another).  It was built again since." assert-contains
    end
end

test "files that are no core file, or a part of one"
    "--debug" build
    "p" "run\ngcore p.core\nq\n" db ok
    "empty" "" write-scratch 2drop
    "--core empty" "" db code 1 assert= out "empty is empty: the core file was not written (ulimit -c" assert-contains
    "--core p.sl" "" db code 1 assert= out "p.sl is not a core file\n" assert-contains
    "--core p p" "" db code 1 assert= out "p is not a core file of an x86-64 program\n" assert-contains
    "--core none" "" db code 1 assert= out "cannot read none: No such file or directory\n" assert-contains
    "--core" "" db code 2 assert= out "core FILE [PROGRAM]: a program that crashed, from its core file.\n" assert-contains
    # (cut: the notes and the first of the memory are there)
    "p.core" read-scratch let a n in "cut" a n 3 * 4 / write-scratch 2drop end
    "--core cut" "where\nq\n" db ok
    out "cut was cut short (" assert-contains out "ulimit -c unlimited" assert-contains
    out "#0  sum-list at p.sl:7\n" assert-contains
end

# (the one that crashes waits for the first one to be in thread_join)
const THREADS "import stdlib.sl
import lang/gvars.sl
import time.sl
import threads.sl
global g_up
[* | k:int] -> [* | r:int]
word bad
    let k in
        g_up 1 atomic_add drop
        while g_up @ 4 < do 1 sleep_ms end 50 sleep_ms
        k 2 == if 5 as ptr @ drop end
        while 1 do 10 sleep_ms end
        0
    end
end
word main &bad 1 thread_spawn ignore &bad 2 thread_spawn ignore &bad 3 thread_spawn ignore 2drop g_up 1 atomic_add drop thread_join end
"

[*, options:ptr | options_len:int] -> [*]
word threads-build "t.sl" THREADS write-scratch 2drop "t.sl --no-cache -o t " 2swap str_cat comp ok end

test "every thread, the one that got the signal looked at first"
    "--debug" threads-build
    "t" "run\ngcore t.core\nq\n" db ok
    "--core t.core" "threads\nlocals\nthread 1\nwhere\nthread 4\nthread 9\nq\n" db ok
    out " (4 threads)\nEnded by SIGSEGV: address 0x5, where nothing is mapped\nbad at t.sl:11\n" assert-contains
    out "\n* 3  " assert-contains out "(l2db) k = 2\n" assert-contains
    out "\n#1  thread_join at " assert-contains out "(l2db) no thread 9" assert-contains
end

test "--control: the command core, its state, and what it says of a wrong file"
    "--debug" build
    "p" "run\ngcore p.core\nq\n" db ok
    # (the commands from a file, the answers into one)
    "in" "1 core p.core\n2 stack\n3 step\n4 core none\n5 quit\n" write-scratch 2drop
    "sh" cmd_new "-c" cmd_arg "\"$0\" --control 7,8 7<in 8>answers" cmd_arg __db_tool "l2db" _sup_tool dup strlen cmd_arg
    scratch cmd_cwd 60000 cmd_timeout run ok
    "answers" read-scratch
    2dup "\"reason\":\"core\"" assert-contains 2dup "\"signal\":\"SIGSEGV\"" assert-contains
    2dup "\"locals\":[{\"name\":\"sum\",\"value\":\"0\"}" assert-contains "{\"id\":3,\"text\":\"step: a core file is" assert-contains
end

# p built with the options and run until it crashes: the core file the kernel
# made of it in the scratch directory, when it makes them there.
[*, options:ptr | options_len:int] -> [*, name:ptr, len:int | made:int]
word kernel-core
    build
    "/proc/sys/kernel/core_pattern" file_read if 2drop "|" end trim let a n in
        n 0 == a n "|" starts_with? or a n "/" contains? or a n "%" contains? or if "" 0 ret end
        "sh" cmd_new "-c" cmd_arg "ulimit -c unlimited 2>/dev/null; exec ./p a" cmd_arg scratch cmd_cwd 60000 cmd_timeout run
        code 139 assert=
        scratch listdir ignore let d in
            d dl_len for i in d i dl_name 2dup a n starts_with? if str_copy 1 ret end 2drop end
        end
        # (a limit that cannot be raised)
        "" 0
    end
end

# The kernel's: written when the program's own report of the crash has given the
# signal again, so the place and the address are not the last ones.
test-each "a core file of the kernel's" ( "--debug" "sum-list at p.sl:7" ) ( "--debug --pie" "sum-list at p.sl:7" ) ( "-O2" "sum-list" ) ( "-O3" "sum-list" )
    let o on w wn in
        o on kernel-core let c cn made in
            made not if "the kernel writes no core file here (core_pattern, ulimit -c)" skip-test end
            "--core " c cn str_cat "where\nprint g_total\nq\n" db ok
            out ": ./p a\nEnded by SIGSEGV: address 0x" assert-contains out ", where nothing is mapped\n" assert-contains
            out "(l2db) #0  " w wn str_cat assert-contains out "(l2db) 6\n" assert-contains
        end
    end
end
