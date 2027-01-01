# --ct-run-main and --script run the program's `main` after parsing, with
# the --ct-argv items as its arguments and its result as the exit status;
# --leak-check runs it as native code traced with ptrace.  Checked on the
# compiler under test (support.sl's compiler-path), which runs --script's `main`
# in its compile-time VM (native code that switches stacks, as async.sl's
# tasks, too: the VM follows the switches).  The compiles run from the root
# (the programs import stdlib/stdlib.sl from there), with the target's
# settings, an empty stdin and the build directory in the scratch
# directory.
#
#   selfhost/l2s tools/l2tests/test_ct_run_native.sl -o build/l2tests/test_ct_run_native
#   build/l2tests/test_ct_run_native

import ./tools_support.sl
import net.sl

# The compiler compiling PATH (absolute, or in the scratch directory) with
# the flags (split at spaces), from the root, with the target's settings,
# an empty stdin and the build directory t in the scratch directory; not
# yet run.
[*, path:ptr, path_len:int, flags:ptr | flags_len:int] -> [* | cmd:ptr]
word ct-cmd
    let p pn f fn in
        p pn "/" starts_with? not if p pn scratch-path pn! p! end
        l2s p pn cmd_arg f fn args "--temp-dir" cmd_arg "t" scratch-path cmd_arg
        target-env "" cmd_stdin
    end
end

# Runs ct-cmd.
[*, path:ptr, path_len:int, flags:ptr | flags_len:int] -> [*]
word ct-run ct-cmd run end

# The last run's stdout without the compiler's [info] and [ctvm] lines:
# the program's own output.
[*] -> [*, addr:ptr | len:int]
word program-output
    out lines
    let sl in
        "" sl strlist_len for j in
            j sl swap strlist_get
            let l ln in
                l ln "[info]" starts_with? l ln "[ctvm]" starts_with? or not if
                    l ln str_cat "\n" str_cat
                end
            end
        end
    end
end

# Writes prog.sl: main prints CT, argc, its first argument and a line of
# its stdin, and exits with 7.
[*] -> [*]
word argv-program
    "prog.sl" "import stdlib/stdlib.sl
word main
    \"ct \" write_buf CT puti cr
    \"argc \" write_buf argc puti cr
    \"arg \" write_buf 1 argv@ dup strlen write_buf cr
    64 alloc dup 64 input ignore \"in \" write_buf write_buf cr
    7
end
" write-scratch 2drop
end

# As the compiled program: main's result is the exit status.
test-each "the CT flag, argv, stdin and the exit code" ( "--ct-run-main --no-artifact" ) ( "--script" )
    argv-program
    " --ct-argv hello" str_cat "prog.sl" 2swap ct-cmd "piped" cmd_stdin run
    rc 7 assert=
    program-output "ct 1\nargc 2\narg hello\nin piped\n" assert-str=
end

# In the compiled program `CT` is 0.
test "CT in the compiled program"
    argv-program
    "prog.sl" "-o " "prog" scratch-path str_cat ct-run ok
    "prog" prog "hello" cmd_arg "piped" cmd_stdin run
    rc 7 assert=
    out "ct 0\nargc 2\narg hello\nin piped\n" assert-str=
end

test "a crash reports its signal, and main runs once"
    "crash.sl" "import stdlib/stdlib.sl\nword main 0 0 ! 0 end\n" write-scratch 2drop
    "crash.sl" "--script" ct-run
    rc 139 assert=
    err "SIGSEGV, it read or wrote memory it may not use (--crash-handler" assert-contains
    # `compile-time main` already ran it: --script does not run it again
    "once.sl" "import stdlib/stdlib.sl\nword main \"ran\" puts end\ncompile-time main\n" write-scratch 2drop
    "once.sl" "--script" ct-run
    rc 0 assert=
    program-output "ran\n" assert-str=
end

# Macros, immediate words and compile-time list/map code run while
# parsing; their result is what `main` prints.
test "compile-time metaprogramming is unchanged"
    "meta.sl" "import stdlib/stdlib.sl
macro list-score `$( list-new 1 list-append 4 list-append 9 list-append list-length 10 * )` emit ;
macro sum-all match [ $( $x:int )*, \\; ] => `0 $( $x + )*` emit end ;
macro twice (x) `$x $x +` emit ;
word main list-score puti cr sum-all 1 2 3 ; puti cr twice 21 puti cr 0 end
" write-scratch 2drop
    "meta.sl" "--script" ct-run
    rc 0 assert=
    program-output "30\n6\n42\n" assert-str=
end

# raw_mmap and raw_munmap (the system calls made by :asm words), helper
# (allocating 64 bytes) and make-list.
[*] -> [*, addr:ptr | len:int]
word mmap-prelude
    "import stdlib/stdlib.sl
:asm raw_mmap {
 mov rax, 9
 xor rdi, rdi
 mov rsi, 8192
 mov rdx, 3
 mov r10, 34
 mov r8, -1
 xor r9, r9
 syscall
 sub r12, 8
 mov [r12], rax
} ;
:asm raw_munmap {
 mov rsi, [r12]
 mov rdi, [r12 + 8]
 add r12, 16
 mov rax, 11
 syscall
} ;
word helper 64 alloc drop end
word make-list [ 1 2 3 ] end
"
end

# Runs main = BODY (after the prelude, in NAME.sl) with --leak-check.
# LEAKS: 1 when the check must fail, 0 when it must pass, -1 not checked.
# Its report (stdout and stderr) is left, to be checked for a fragment.
[*, prelude:ptr, prelude_len:int, name:ptr, name_len:int, body:ptr, body_len:int | leaks:int] -> [*, addr:ptr | len:int]
word leak-case
    let pa pn n nn b bn leaks in
        n nn ".sl" str_cat pa pn "word main " str_cat b bn str_cat " 0 end\n" str_cat write-scratch
        "--leak-check" ct-run
        leaks 0 >= if
            out+err "mmap leak check " leaks if "failed" else "passed" end str_cat assert-contains
            rc leaks assert=
        end
        out+err
    end
end

# --leak-check traces the program's own mmap / munmap / mremap system
# calls, whichever word makes them.
# ( case, main's body, 1 leaks / 0 does not / -1 not checked, a fragment of the report )
test-each "--leak-check tracks mmap system calls"
    ( "balanced" "64 alloc 64 free raw_mmap 8192 raw_munmap" 0 "mmap_calls=2 munmap_calls=2" )
    ( "direct_leak" "raw_mmap drop" 1 "leaked_regions=1 leaked_bytes=8192" )
    ( "list_leak" "[ 1 2 3 ] drop" 1 "leaked_regions=1 leaked_bytes=32" )
    ( "list_freed" "[ 1 2 3 ] dup @ 1 + 8 * free" 0 "leaked_regions=0" )
    ( "partial" "raw_mmap dup 4096 raw_munmap 4096 + 4096 raw_munmap" 0 "munmap_calls=2" )
    ( "middle" "raw_mmap dup 4096 + 4096 raw_munmap 4096 raw_munmap" 0 "anomalies=0" )
    ( "two_regions" "raw_mmap raw_mmap 2dup < if swap end drop 16384 raw_munmap" -1 "munmap_calls=1" )
    ( "sites" "helper helper make-list drop" 1
    "2 regions, 128 bytes still mapped, mapped in mmap <- alloc <- helper <- main\n[ctvm]   32 bytes at 0x" )
    let n nn b bn leaks f fn in
        # (middle: unmapping the end, then the start, of a region, the
        # kernel's ranges; two_regions: one munmap over two neighbouring
        # regions; sites: each leak names the word that mapped it and that
        # word's callers)
        mmap-prelude n nn b bn leaks leak-case
        f fn assert-contains
    end
end

# (in raw_munmap <- main: the small :asm word stays a call under
# --leak-check)
test "--leak-check reports an munmap of memory the program did not map"
    mmap-prelude "bad_unmap" "4294967296 4096 raw_munmap" 1 leak-case
    "munmap of 0x100000000 (4096 bytes), which the program did not map, in raw_munmap <- main\n"
    assert-contains
end

# The same at -O3 (the SSA form keeps the :asm word a call too).
test "--leak-check at -O3 names the :asm word that made the munmap"
    mmap-prelude "bad_unmap_o3.sl" 2swap "word main 4294967296 4096 raw_munmap 0 end\n" str_cat write-scratch
    "--leak-check -O3" ct-run
    out+err "munmap of 0x100000000 (4096 bytes), which the program did not map, in raw_munmap <- main\n"
    assert-contains
end

# -O3 --leak-check: pick, called below a register word's cells (as fmt.sl's
# argument reader), still reads its caller's cells: the stack ops stay the
# form's own ops.
test "--leak-check at -O3 runs printf's arguments right"
    "pick_o3.sl" "import stdlib/stdlib.sl\nimport fmt.sl\nword main 5 7 \"%d of %d\\n\" printf 0 end\n" write-scratch
    "--leak-check -O3" ct-run
    program-output "5 of 7\n" assert-str=
end

# The dynamic loader's and libc's own mappings are not the program's.
test "--leak-check leaves out libc's mappings"
    "libc.sl" "import stdlib/stdlib.sl\nextern labs 1 1\nword main -5 labs puti cr 0 end\n" write-scratch 2drop
    "libc.sl" "--leak-check -l c" ct-run ok
    out "5\n" assert-contains
    out "mmap leak check passed: leaked_regions=0 leaked_bytes=0 mmap_calls=0" assert-contains
end

# open-file (opens /dev/null, which is everywhere) and pipe-ends (a pipe's two ends).
[*] -> [*, addr:ptr | len:int]
word fd-prelude
    "import stdlib/stdlib.sl\nimport stdlib/core/linux.sl
word open-file \"/dev/null\" drop 0 0 syscall.open end
word pipe-ends 16 alloc dup syscall.pipe drop dup @ 4294967295 band swap dup 4 + @ 4294967295 band swap 16 free end
"
end

# Descriptors the program opens and does not close, and closes of
# descriptors that are not open, fail the check with their call sites.
# ( case, main's body, 1 leaks / 0 does not, a fragment of the report )
test-each "--leak-check tracks file descriptors"
    ( "closed" "open-file syscall.close drop pipe-ends syscall.close drop syscall.close drop" 0
    "fd leak check passed: leaked_fds=0 opened=3 closed=3 anomalies=0" )
    ( "leak" "open-file drop" 1 "fd 3 (open) still open, opened in open-file <- main" )
    ( "pipe_leak" "pipe-ends syscall.close drop drop" 1 "fd 3 (pipe) still open, opened in pipe-ends <- main" )
    ( "double_close" "open-file dup syscall.close drop syscall.close drop" 1
    "close of fd 3, which is not open (closed twice?), in main" )
    ( "dup2" "open-file dup 9 syscall.dup2 drop syscall.close drop" 1 "fd 9 (dup2) still open, opened in main" )
    ( "stdio" "1 syscall.close drop" 0 "leaked_fds=0" )
    let n nn b bn leaks f fn in
        "fd_" n nn str_cat ".sl" str_cat
        fd-prelude "word main " str_cat b bn str_cat " 0 end\n" str_cat write-scratch
        "--leak-check" ct-run
        out+err "fd leak check " leaks if "failed" else "passed" end str_cat assert-contains
        out+err f fn assert-contains
        rc leaks assert=
    end
end

test "async tasks run under --leak-check"
    "tests/async_tasks.sl" root-path "--leak-check" ct-run ok
    out "fd leak check passed: leaked_fds=0 opened=2 closed=2" assert-contains
    "tests/async_tasks.expected" root-path file_read ignore program-output 2swap assert-str=
end

# ---------------------------------------------------------------------------
#  examples/http_server_async.sl under --script
# ---------------------------------------------------------------------------

# A TCP port of the loopback interface that was free a moment ago (bound
# to port 0, the kernel's choice, and closed).
[*] -> [* | port:int]
word free-port
    INADDR_LOOPBACK 0 1 tcp_listen 0 assert=

    32 alloc 16 alloc
    let fd sa len in
        len 16 !
        fd sa len syscall.getsockname drop
        fd sock_close
        sa 2 + u8@ 8 shl sa 3 + u8@ bor
    end
end

# Writes the text to the socket.
[*, fd:Fd, addr:ptr | len:int] -> [*]
word send-text write_all ignore end

# Reads the socket to its end (the server closes each connection), then
# closes it.
[* | fd:Fd] -> [*, addr:ptr | len:int]
word recv-all dup fd_read_all ignore rot sock_close end

# A connection to 127.0.0.1:PORT (the test fails without one).
[* | port:int] -> [* | fd:Fd]
word connect
    INADDR_LOOPBACK swap tcp_connect 0 assert=

end

# A GET request for PATH as Python's http.client writes it.
[*, port:int, path:ptr | path_len:int] -> [*, addr:ptr | len:int]
word request-text
    let port p pn in
        "GET " p pn str_cat " HTTP/1.1\r\nHost: 127.0.0.1:" str_cat port int>s str_cat
        "\r\nAccept-Encoding: identity\r\n\r\n" str_cat
    end
end

# A response as "STATUS BODY": the status code of its first line and the
# body after its headers ("" when it has no headers' end).
[*, addr:ptr | len:int] -> [*, addr:ptr | len:int]
word response
    let a n in
        a n "\r\n\r\n" index_of
        dup 0 < if drop "" ret end
        let he in
            a n 32 index_of_byte
            dup 0 < if drop "" ret end
            1 + a + 3 " " str_cat
            a he + 4 + n he - 4 - str_cat
        end
    end
end

# GET PATH from 127.0.0.1:PORT: the response (response's form).
[*, port:int, path:ptr | path_len:int] -> [*, addr:ptr | len:int]
word request
    let port p pn in
        port connect
        dup port p pn request-text send-text
        recv-all response
    end
end

# A line read from the descriptor, without its newline ("" at its end).
[* | fd:Fd] -> [*, addr:ptr | len:int]
word read-line
    64 strbuf_new 1 alloc
    let fd sb c in
        begin
            fd c 1 read ignore 0 == if break end
            c u8@ 10 == if break end
            sb c u8@ strbuf_append_char sb!
        again
        sb strbuf_detach
    end
end

# (async.sl's tasks, in the compile-time VM: an accepting task and one per
# connection, an idle connection that must not block the others, 20
# clients at once)
@timeout 180000
test "an async HTTP server runs under --script"
    free-port
    # (the server's stderr in the scratch directory's server.err; timeout(1)
    # ends it should the test not)
    "sh" cmd_new "-c" cmd_arg "exec timeout 150 \"$@\" 2> \"$0\"" cmd_arg "server.err" scratch-path cmd_arg
    compiler-path cmd_arg "examples/http_server_async.sl" root-path cmd_arg "--script --ct-argv" args
    over int>s cmd_arg "--temp-dir" cmd_arg "t" scratch-path cmd_arg
    root cmd_cwd target-env "NO_COLOR" "1" cmd_env
    dup >r cmd_spawn_pipes 0 assert= r> cmd_free
    let port pid in_fd out_fd in
        in_fd syscall.close drop

        out_fd read-line
        while 2dup "[info]" starts_with? do 2drop out_fd read-line end
        trim "listening on http://127.0.0.1:" port int>s str_cat assert-str=
        # an idle connection, its request unfinished
        port connect
        let idle in
            idle "GET /echo HT" send-text
            port "/hello" request "200 Hello from L2!\n" assert-str=
            # twenty at once: all connected and asked, then read
            20 da_new
            let conns in
                20 for
                    port connect dup port "/hello" request-text send-text
                    conns swap da_push conns!
                end
                conns da_len for j in
                    j conns swap da_get recv-all response "200 Hello from L2!\n" assert-str=
                end
            end
            idle "TP/1.1\r\n\r\n" send-text
            idle recv-all "HTTP/1.1 200 OK" assert-starts-with
        end
        port "/shutdown" request "200 bye\n" assert-str=
        out_fd fd_read_all ignore
        out_fd syscall.close drop
        pid wait_code
        let o on status in
            status 0 == not if "the server failed:\n" "server.err" read-scratch str_cat fail-test end
            o on "served 23 requests, shutting down" assert-contains
        end
    end
end

test "memory compile-time code maps: kept for a C function called later, and a fork has its own"
    "mapped.sl" "import stdlib/stdlib.sl
import stdlib/core/linux.sl
extern long strnlen(const char* s, long max)
[*] -> [*]
word go
    # memory mapped before anything needs it shared, kept as it is for a C function
    3000000 alloc let p in
        3000000 for i in p i + 'x' u8! end
        p 2999999 + 0 u8!
        8192 alloc let q in
            q 7 !
            # a process of its own has a copy
            syscall.fork let pid in
                pid 0 == if q 8 ! 4096 alloc 1 ! q @ 8 == if 3 else 4 end syscall.exit_group drop end
                pid q 8 + 0 0 syscall.wait4 drop q 8 + @ 8 shr 255 band puti cr
            end
            q @ puti cr
            p 9000000 strnlen puti cr
            # mapped and given back after it
            q 8192 free 8192 alloc dup @ puti cr 8192 free
            p 9000000 strnlen puti cr
        end
        p 3000000 free
    end
end
compile-time go
word main 0 end
" write-scratch 2drop
    "mapped.sl" "-o /dev/null --no-cache" ct-cmd 20000 cmd_timeout run
    code 0 assert=
    out "3\n7\n2999999\n0\n2999999\n" assert-contains
end

# Writes threads.sl: a compile-time word starts a thread with the body
# (its argument 7), then the text of then, with the thread's handle.
[*, body:ptr, body_len:int, then:ptr | then_len:int] -> [*]
word threads-source
    let b bn t tn in
        "import stdlib/stdlib.sl\nimport stdlib/threads.sl\nimport stdlib/except.sl\nimport stdlib/time.sl\nword up 1 + up 1 + end\nnoinline\nword work "
        b bn str_cat " end\nword go &work 7 thread_spawn ignore " str_cat t tn str_cat
        " end\ncompile-time go\nword main 0 end\n" str_cat
        "threads.sl" 2swap write-scratch 2drop
    end
end

test "a thread compile-time code starts: its result, an error in it, and one still running"
    "dup *" "dup thread_join puti cr thread_free" threads-source
    "threads.sl" "-o /dev/null --no-cache" ct-cmd 60000 cmd_timeout run
    code 0 assert=
    program-output "49\n" assert-str=
    # (the compile ends with the error, though the word that waits for the
    # thread goes on)
    "throw" "dup thread_join puti cr thread_free" threads-source
    "threads.sl" "-o /dev/null --no-cache" ct-cmd 60000 cmd_timeout run
    code 1 assert=
    err "error[ct-uncaught-throw]" assert-contains
    "up" "dup thread_join puti cr thread_free" threads-source
    "threads.sl" "-o /dev/null --no-cache" ct-cmd 60000 cmd_timeout run
    code 1 assert=
    err "error[ct-recursion-limit]" assert-contains
    # (a loop without end gives way: it runs while the word that made the
    # thread sleeps, and that one goes on)
    "drop begin again" "ignore 20 sleep_ms" threads-source
    "threads.sl" "-o /dev/null --no-cache" ct-cmd 20000 cmd_timeout run
    code 0 assert=
    "drop 1000000000000 for i in i drop end" "ignore 20 sleep_ms" threads-source
    "threads.sl" "-o /dev/null --no-cache" ct-cmd 20000 cmd_timeout run
    code 0 assert=
    "drop 0 let n in while n 0 >= do 1 n+! end end" "ignore 20 sleep_ms" threads-source
    "threads.sl" "-o /dev/null --no-cache" ct-cmd 20000 cmd_timeout run
    code 0 assert=
end
