# The standard library and the tools when a system call fails or does only half:
# small programs under `l2 db --fail` (tools/l2fail.sl), which has to find nothing.
# Run it with tools/l2tests/run.sh.

import ./tools_support.sl
import strbuf.sl

# `l2 ARGS` in the scratch directory.
[*, args:ptr | args_len:int] -> [*]
word l2-here
    let a an in
        "l2" root-path cmd_new a an args "." scratch-path cmd_cwd "NO_COLOR" "1" cmd_env
        "XDG_CACHE_HOME" ".cache" scratch-path cmd_env "L2_COMPILER" "l2s" cmd_env 200000 cmd_timeout
        run
    end
end

# `ck` tells of an error; `wrong`: what may not be, which the tool takes for a crash.
const HEAD "import stdlib.sl
import fs.sl
import str.sl
global g_bad
[*, err:Err | what:str] -> [*]
word ck let e what:str in e if 1 g_bad! what eputs end end end
[* | what:str] -> [*]
word wrong eputs syscall.getpid 6 syscall.kill drop end
"

[*, name:str | text:str] -> [*]
word program
    let name:str text:str in
        "selfhost/l2s" root-path "the l2 entry point's compiler" require
        name HEAD text str_cat write-scratch 2drop
    end
end

# The program handles whatever fails.
[*, name:str | text:str] -> [*]
word handles-all
    let name:str text:str in
        name text program
        "db --fail " name str_cat l2-here
        code 0 != if report fail-test end
        out " 0 not handled\n" assert-contains
    end
end

test "files read by lines, and written whole or not at all"
    "files.sl" "import file_lines.sl
import text.sl
word main
    \"f.txt\" \"one\\ntwo\\nthree\\n\" file_write_atomic \"write\" ck
    \"f.txt\" fl_open let fl e in e \"open\" ck
        e not if while fl 2000 fl_count do end fl fl fl_len fl_true putiln fl 5 fl_start putiln fl fl_changed? if 1 g_bad! \"changed\" eputs end fl fl_close end
    end
    \"f.txt\" tb_open let tb e in e \"tb_open\" ck
        e not if tb 0 0 \"zero\\n\" tb_replace tb tb_save \"tb_save\" ck tb tb_free end
    end
    \"f.txt\" file_read let t:str e in e \"read\" ck
        e not if t \"one\" contains? t \"three\\n\" ends_with? and not if \"half a file\" wrong end t str_free end
    end
    g_bad @
end
" handles-all
end

test "commands and sockets"
    "procs.sl" "import process.sl
import net.sl
word main
    \"cat\" cmd_new \"input\\n\" cmd_stdin let c in
        c cmd_output let t:str code in code if 1 g_bad! \"cat\" eputs else t write_buf end t str_free end c cmd_free
    end
    INADDR_LOOPBACK 0 4 tcp_listen let l e in
        e \"listen\" ck e if 1 ret end
        l sock_local_port \"port\" ck let port in
            INADDR_LOOPBACK port tcp_connect let c e in
                e \"connect\" ck e if 1 ret end
                l tcp_accept let a e in
                    e \"accept\" ck e if 1 ret end
                    c \"hello\" sock_send_all \"send\" ck
                    64 alloc let b in a b 5 2000 sock_recv_exact \"recv\" ck b swap puts end
                end
            end
        end
    end
    g_bad @
end
" handles-all
end

test "a command a task waits for"
    "task.sl" "import async.sl
import async_process.sl
import process.sl
[*] -> [*]
word one
    try \"echo\" cmd_new \"from a command\" cmd_arg 20000 async_output let t:str code in t write_buf code if 1 g_bad! \"its code\" eputs end t str_free end
    catch err_msg eputs 1 g_bad! end
end
word main 4 sched_new &one sched_spawn sched_run sched_free g_bad @ end
" program
    "db --fail task.sl" l2-here
    # (without one it cannot be waited for)
    out "pidfd_open" assert-not-contains
    out "system calls that can fail" assert-contains
end

# (a read that gives EIO is how a terminal tells its end)
test "a signal while a terminal is read"
    "term.sl" "import process.sl
import pty.sl
word main
    \"echo\" cmd_new \"terminal\" cmd_arg let c in
        c 24 80 pty_spawn let pid m e in
            e if \"no terminal\" eputs 1 ret end
            m 2000 pty_read_all 2dup write_buf str_free m close ignore pid wait_code
        end
    end
end
" program
    "db --fail term.sl" l2-here
    out "EINTR" assert-not-contains
    out "system calls that can fail" assert-contains
end

# The journal a program left that was killed while it wrote: what is in the database
# now is half of it.  Whoever opens it plays the journal back, or keeps it.
test "a database whose journal cannot be read is not given up"
    "prep.sl" "import stdlib.sl
import fs.sl
import str.sl
import strbuf.sl
import sqlite/write.sl
[*, db:Sqlite | n:int] -> [*]
word more let db:Sqlite n in db sq-transaction n for db \"log\" sq-insert name:str in \"some text that takes room\" end drop end end end end
[*, p:ptr, size:int | nonce:int] -> [* | sum:int]
word sum let p i s in -200 i+! while i 0 > do p i + u8@ s+! -200 i+! end s 0xffffffff band end end
word main
    \"hot.db\" sq_create let db:Sqlite in
        db \"CREATE TABLE log(id INTEGER PRIMARY KEY, name TEXT)\" sq_define drop
        db 200 more
        \"hot.db\" file_read ignore let old:str in
            db 2000 more
            4096 strbuf_new 4096 halloc old.len 4096 / let sb b pages in
                b 4096 memzero b 0xd9d505f920a163d7 be64!
                b 8 + pages be32! b 12 + 77 be32! b 16 + pages be32! b 20 + 4096 be32! b 24 + 4096 be32!
                sb b 4096 strbuf_append drop
                pages for i in
                    old.ptr i 4096 * + let page in
                        b i 1 + be32! sb b 4 strbuf_append drop
                        sb page 4096 strbuf_append drop
                        b page 4096 77 sum be32! sb b 4 strbuf_append drop
                    end
                end
                \"hot.db-journal\" sb strbuf_str file_write ignore
            end
        end
        db sq_close
    end
    0
end
" write-scratch 2drop
    "run prep.sl" l2-here
    code 0 assert=
    "hot.sl" "import except.sl
import sqlite/write.sl
[* | path:str] -> [* | n:int]
word rows
    sq_open_write let db:Sqlite in
        defer db sq_close end
        0 let n in db \"log\" sq_rows sq-each name:str in name.len if n 1 + n! end end n end
    end
end
# (the second time nothing fails: then all has to be as it was)
word main
    syscall.getpid int>str \".db\" str_cat let path:str in
        \"hot.db\" path copy_file dup \"copy\" ck if 1 ret end
        \"hot.db-journal\" path \"-journal\" str_cat copy_file dup \"copy\" ck if 1 ret end
        try path rows catch err_msg eputs try path rows catch err_msg eputs 200 end end
        200 != if \"the database has what was never finished\" wrong end
    end
    0
end
" handles-all
end

test "a merge is written whole or not at all"
    "selfhost/l2s" root-path "the compiler the tool is built by" require
    "l2merge" scratch-path str_copy let tool:str in
        root "selfhost/l2s" root-path _sup_command "tools/l2merge.sl" root-path cmd_arg "-o" cmd_arg tool cmd_arg 300000 cmd_timeout run
        code 0 assert=
        "x" 300 strings-of let long:str in
            "word a 1 end\n\nword b \"" long str_cat "\" end\n\nword z 0 end\n" str_cat let ours:str in
                "base.sl" "word a 1 end\n\nword z 0 end\n" write-scratch 2drop
                "ours.sl" ours write-scratch 2drop
                "theirs.sl" "word a 1 end\n\nword c \"" long str_cat "\" end\n\nword z 0 end\n" str_cat write-scratch 2drop
                # (no file may be longer than 512 bytes, as on a disk that gets full: the merge is)
                "sh" cmd_new "-c" cmd_arg "trap '' XFSZ; ulimit -f 1; exec ./l2merge base.sl ours.sl theirs.sl" cmd_arg "." scratch-path cmd_cwd run
                code 0 != 1 assert=
                err "cannot write ours.sl" assert-contains
                "ours.sl" read-scratch ours assert-str=
                # (to a full disk)
                "./l2merge -p base.sl ours.sl theirs.sl > /dev/full" sh
                code 0 != 1 assert= err "cannot write the merged text" assert-contains
            end
        end
        tool str_free
    end
end

test "l2 fmt: half a text is not formatted as the whole, and no file is cut"
    "selfhost/l2s" root-path "the compiler the tool is built by" require
    "l2fmt" scratch-path str_copy let tool:str in
        root "selfhost/l2s" root-path _sup_command "tools/fmt/main.sl" root-path cmd_arg "-o" cmd_arg tool cmd_arg 300000 cmd_timeout run
        code 0 assert=
        tool str_free
    end
    # (a full disk; an input that cannot be read)
    "echo 'word  a 1 end' | ./l2fmt - > /dev/full" sh
    code 1 assert= err "l2fmt: cannot write to standard output: No space left on device\n" assert-str=
    "./l2fmt - < ." sh
    code 1 assert= out "" assert-str= err "l2fmt: cannot read standard input: Is a directory\n" assert-str=
    "echo 'word  a 1 end' | ./l2fmt -" sh
    code 0 assert= out "word a 1 end\n" assert-str=
    # (in a folder that takes no new file it is written over where it is: its text is there again
    # when that fails)
    # (the limit is 512 bytes: less than the lines with their indentation, more than without)
    "word a\n" "1\n" 150 strings-of str_cat "end\n" str_cat let text:str in
        "ro" scratch-path mkdir_p ignore
        "ro/a.sl" text write-scratch 2drop
        "chmod 555 ro; trap '' XFSZ; ulimit -f 1; ./l2fmt ro/a.sl; c=$?; chmod 755 ro; exit $c" sh
        code 1 assert= err "l2fmt: cannot write ro/a.sl: File too large\n" assert-str=
        "ro/a.sl" read-scratch text assert-str=
    end
end

# The text n times.
[*, s:str | n:int] -> [* | own all:str]
word strings-of let s:str n in 64 strbuf_new let sb in n for sb s strbuf_append drop end sb strbuf_detach end end end
