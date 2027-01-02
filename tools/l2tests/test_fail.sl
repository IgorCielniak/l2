# `l2 db --fail` (tools/l2fail.sl): programs whose system calls fail, one in each
# run.  Run it with tools/l2tests/run.sh.

import ./tools_support.sl

# `l2 ARGS` in the scratch directory.
[*, args:ptr | args_len:int] -> [*]
word l2-here
    let a an in
        "l2" root-path cmd_new a an args "." scratch-path cmd_cwd "NO_COLOR" "1" cmd_env
        "XDG_CACHE_HOME" ".cache" scratch-path cmd_env "L2_COMPILER" "l2s" cmd_env
        run
    end
end

const HEAD "import stdlib.sl
import fs.sl
import str.sl
"

[*, name:str | text:str] -> [*]
word program
    let name:str text:str in
        "selfhost/l2s" root-path "the l2 entry point's compiler" require
        name HEAD text str_cat write-scratch 2drop
    end
end

test "a crash, and that run again"
    "crash.sl" "[*] -> [* | p:ptr]
word page 0 as ptr 4096 3 34 -1 0 syscall.mmap end
word main page 7 ! \"done\" puts 0 end
" program
    "db --fail crash.sl" l2-here
    code 1 assert=
    out "1:ENOMEM  mmap fails with ENOMEM, in page (crash.sl:5)\n    crashes (SIGSEGV) in main (crash.sl:6)\n" assert-contains
    out " 1 not handled\n" assert-contains
    "db --fail 1:ENOMEM crash.sl" l2-here
    code 1 assert=
    out "    crashes (SIGSEGV) in main (crash.sl:6)\n  its stderr:\n    error: segmentation fault in word main" assert-contains
end

test "a program that does not end"
    "hang.sl" "word main
    \"hang.sl\" drop 0 0 syscall.open let fd in
        while fd 0 < do end
    end
    0
end
" program
    "db --fail 1:ENOENT hang.sl" l2-here
    code 1 assert=
    out "1:ENOENT  open of \"hang.sl\" fails with ENOENT, in main (hang.sl:5)\n    does not end, in main (hang.sl:6)\n" assert-contains
end

test "what was not written is lost, and what is written again is not"
    "lost.sl" "[*, fd:Fd | text:str] -> [*]
word once syscall.write drop end
word main
    \"lost.txt\" drop 577 420 syscall.open as Fd let fd in
        fd 0 < if \"no file\" eputs 2 ret end
        fd \"twelve bytes\" once
        fd close if \"not closed\" eputs 2 ret end
    end
    \"good.txt\" \"all of it\" file_write if \"not saved\" eputs 3 ret end
    0
end
" program
    "db --fail lost.sl" l2-here
    code 1 assert=
    out "2:ENOSPC  write on fd 3 fails with ENOSPC, in once (lost.sl:5)\n    exit code 0, but what was not written is lost\n" assert-contains
    out "2:EINTR  write on fd 3 fails with EINTR, in once (lost.sl:5)\n" assert-contains
    out "2:short  write on fd 3 does only half, in once (lost.sl:5)\n" assert-contains
    out " 3 not handled\n" assert-contains
end

test "no word about a file that is not there"
    "quiet.sl" "word main
    \"quiet.sl\" file_read let t:str err in err 0 == if t.len putiln end end
    \"out.txt\" drop 577 420 syscall.open drop
    0
end
" program
    "db --fail quiet.sl" l2-here
    code 1 assert=
    out "1:ENOENT  open of \"quiet.sl\" fails with ENOENT, in main (quiet.sl:5)\n    exit code 0 and no word about it, but it writes something else\n" assert-contains
    out "open of \"out.txt\" fails with EACCES, in main (quiet.sl:6)\n    exit code 0 and no word about it, but the file was not opened\n" assert-contains
end

test "a program that handles all of it, with its arguments and stdin"
    "good.sl" "word main
    argc 2 < if 9 ret end
    1 arg file_read if \"cannot read \" ewrite_buf 1 arg eputs 1 ret end puts
    0
end
" program
    "db --fail good.sl good.sl" l2-here
    code 0 assert=
    out " 0 not handled\n" assert-contains
    "db --fail 1:EMFILE good.sl good.sl" l2-here
    code 0 assert=
    out "ends well (exit code 1)\n  its stderr:\n    cannot read good.sl\n" assert-contains
end

test "a new name that is not given, and a close that loses what was written"
    "name.sl" "word main
    \"name.txt\" \"text\" file_write if 1 ret end
    \"name.txt\" \"named.txt\" rename ignore
    0
end
" program
    "db --fail name.sl" l2-here
    code 1 assert=
    out "  rename of \"name.txt\" fails with EACCES, in main (name.sl:6)\n    exit code 0 and no word about it, but it has not got its new name\n" assert-contains
    out " 1 not handled\n" assert-contains
    # (the file system tells only then that it has no room; who asked with fsync knows before)
    "close.sl" "word main
    \"close.txt\" drop 577 420 syscall.open as Fd let fd in
        fd 0 < if 1 ret end
        fd \"text\" write_all if 1 ret end
        1 argc < if fd syscall.fsync if 1 ret end end
        fd close ignore
    end
    0
end
" program
    "db --fail close.sl" l2-here
    code 1 assert=
    out "  close fails with EIO, in main (close.sl:9)\n    exit code 0 and no word about it, but what was written may be lost\n" assert-contains
    out "  close fails with ENOSPC, in main (close.sl:9)\n" assert-contains
    out " 2 not handled\n" assert-contains
    "db --fail close.sl sync" l2-here
    code 0 assert=
    out " 0 not handled\n" assert-contains
end

test "a call that only the first run makes"
    "once.sl" "word main
    \"once.txt\" exists? not if \"once.txt\" \"text\" file_write ignore end
    0
end
" program
    "db --fail once.sl" l2-here
    code 0 assert=
    out " 0 not handled\n" assert-contains
    "db --fail 2:EACCES once.sl" l2-here
    code 2 assert=
end

test "what cannot be tried"
    "nine.sl" "word main 9 end\n" program
    "db --fail nine.sl" l2-here
    code 2 assert=
    err "does not end with exit code 0 when nothing fails" assert-contains
    "db --fail 1:ENOSUCH nine.sl" l2-here
    code 2 assert=
    err "no such error: 1:ENOSUCH" assert-contains
    "db --fail 99:EIO nine.sl" l2-here
    code 2 assert=
    err "calls that can fail" assert-contains
end

test "--save: a test that fails until the program is right"
    "project.sl" "import app.sl\n" write-scratch 2drop
    "app.sl" "word main 1 arg file_read ignore puts 0 end\n" program
    "db --fail --save app.sl project.sl" l2-here
    code 1 assert=
    out "tests/app_fail.sl: l2 test runs it)\n" assert-contains
    "test" l2-here
    code 1 assert=
    out "app_fail.sl (exit code 1)\n0 passed, 1 failed\n" assert-contains
    "app.sl" "word main 1 arg file_read if \"cannot read\" eputs 1 ret end puts 0 end\n" program
    "test" l2-here
    code 0 assert=
    out "1 passed, 0 failed\n" assert-contains
end

test "--save of an order of the threads"
    "project.sl" "import race.sl\n" write-scratch 2drop
    "race.sl" "import threads.sl
global total
[*] -> [*]
word more total @ 1 + total! end
[* | int] -> [* | int]
word job 3 for more end end
word main &job 0 thread_spawn ignore let t in 0 job drop t thread_join drop end total @ 6 != end
" program
    "db --order 1:20 --save race.sl" l2-here
    code 1 assert=
    out "tests/race_order.sl: l2 test runs it)\n" assert-contains
    "test" l2-here
    code 1 assert=
    out "race_order.sl (exit code 1)\n" assert-contains
end
