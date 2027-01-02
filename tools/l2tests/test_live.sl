# --live: a running program given new definitions of its words.  The program
# is built with the compiler under test, runs beside the test and prints
# what its words give; texts go to its socket as stdlib/live.sl reads them,
# through `l2 live`, the REPL's :attach and lev's :patch.
#
#   tools/l2tests/run.sh tools/l2tests/test_live.sl

import ./tools_support.sl
import net.sl
import poll.sl
import time.sl
import core/linux.sl

global g_pid            # the program running, and what its stdout is read from
global g_out
global g_reply          # what the last text was answered
global g_reply_n
global __l2_tool
global __lev_tool

# The program: a line `tick VALUE` 50 times a second, 5 minutes at most.
[*] -> [*, ptr | int]
word app
    "import stdlib.sl
import time.sl

struct P
    field x
    field y
end

global counter

[*] -> [* | open?:any]
word gate 0 end

[* | n:int] -> [* | m:any]
word step 1 + end

word __hidden 30 end

# Runs until gate says 1.
[*] -> [* | which:any]
word spin
    begin gate if break end 2 sleep_ms again
    111
end

[* | p:any] -> [* | any]
word px P.x@ end

inline word greeting \"hello there\" 2.5 drop end

word main
    argc 1 > if
        spin puti cr spin puti cr 7 ret
    end
    15000 for i in
        counter 1 +!
        \"tick \" write_buf 100 step puti cr
        20 sleep_ms
    end
    0
end
"
end

# The programs' XDG_RUNTIME_DIR, rt in the scratch directory they run in: by
# a path short enough for a socket's.
[*] -> [*, dir:ptr | dir_len:int]
word runtime-dir
    "rt" scratch-path is_dir? not if "rt" scratch-path 448 mkdir_mode 0 assert= end
    "/proc/self/cwd/rt"
end

# The program, built as `app` in the scratch directory.
[*, flags:ptr | flags_len:int] -> [*]
word build-app
    "app.sl" app write-scratch 2drop
    "app.sl --live --no-cache -o app " 2swap str_cat comp ok
end

[*] -> [*, path:ptr | path_len:int]
word socket "rt/l2-live-" g_pid @ int>s str_cat scratch-path end

# app started with the arguments; its socket is there when main runs.
[*, args:ptr | args_len:int] -> [*]
word start
    let a an in
        open_pipe 0 assert=
        let r w in
            "app" prog a an args "XDG_RUNTIME_DIR" runtime-dir cmd_env cmd_tied -1 w 2 _cmd_fork3
            0 assert= g_pid! w close ignore r g_out!
        end
    end
    # (the socket is made before main)
    monotonic_ns 10000000000 +
    let dl in
        while socket exists? not do
            monotonic_ns dl > if "the program made no socket" fail-test end
            2 sleep_ms
        end
    end
end

[*] -> [*]
word stop
    g_pid @ SIGKILL kill ignore g_pid @ wait_code ignore g_out @ close ignore
end

# The program's next line (10 seconds at most).
[*] -> [*, addr:ptr | len:int]
word next-line
    64 strbuf_new 8 alloc
    let sb b in
        begin
            g_out @ POLLIN 10000 wait_fd ignore not if break end
            g_out @ b 1 read ignore not if break end
            b u8@ 10 == if break end
            sb b u8@ strbuf_append_char drop
        again
        b 8 free
        sb strbuf_detach
    end
end

# The program's lines read until one is the text (10 seconds at most).
[*, text:ptr | len:int] -> [*]
word wait-line
    monotonic_ns 10000000000 +
    let a n dl in
        begin
            next-line
            2dup a n streq if str_free break end
            dup 0 == monotonic_ns dl > or if
                "the program does not say \"" a n str_cat "\", its last line is \"" str_cat 2swap str_cat "\"" str_cat fail-test
            end
            str_free
        again
    end
end

# The bytes sent to the program's socket; its answer is g_reply.
[*, bytes:ptr | len:int] -> [*]
word request
    # (the scratch directory by a descriptor: its path is too long for a
    # socket's, and another user's /proc/PID/cwd is not root's to read in a
    # container)
    "" scratch-path drop 0x210000 0 syscall.open dup 0 assert>=       # O_PATH | O_DIRECTORY
    112 alloc
    let b bn dir sa in
    "/proc/self/fd/" dir int>s str_cat "/rt/l2-live-" str_cat g_pid @ int>s str_cat
    let p pn in
        sa AF_UNIX u16!
        sa 2 + p pn memcpy 2drop
        AF_UNIX SOCK_STREAM O_CLOEXEC bor 0 syscall.socket
        let fd in
            fd sa pn 3 + syscall.connect 0 assert=
            fd b bn 0x4000 0 0 syscall.sendto ignore
            fd 1 syscall.shutdown drop
            fd fd_read_all ignore g_reply_n! g_reply!
            fd close ignore
        end
        sa 112 free
        dir close ignore
    end
    end
end

[*] -> [*, addr:ptr | len:int]
word reply g_reply @ g_reply_n @ end

# The text sent as lines of app.sl from that one on.
[*, line:int, text:ptr | len:int] -> [*]
word send
    let line t tn in
        "app.sl" scratch-path
        let p pn in
            "L2LIVE 1 " pn int>s str_cat " " str_cat line int>s str_cat " " str_cat tn int>s str_cat "\n" str_cat
            p pn str_cat t tn str_cat request
        end
    end
end

# send, which the program must take.
[*, line:int, text:ptr | len:int] -> [*]
word sent send reply "ok\n" starts_with? not if "not taken:\n" reply str_cat fail-test end end

# send, which the program must refuse, saying why; it runs on as it was.
[*, line:int, text:ptr, len:int, why:ptr | why_len:int] -> [*]
word refused
    let w wn in
        send
        reply "error\n" assert-starts-with
        reply w wn assert-contains
    end
    "tick 101" wait-line
end

# ---------------------------------------------------------------------------

test "a word replaced in the running program"
    "" build-app "" start
    "tick 101" wait-line
    13 "word step 5 + end\n" sent
    reply "ok\nlive: replaced 'step'\n" assert-str=
    "tick 105" wait-line
    # the file's private words, a constant, a word new to the program, one
    # that calls it
    13 "word step __hidden + end\n" sent
    "tick 130" wait-line
    13 "const BIG 1000\nword more BIG * end\nword step more end\n" sent
    reply "live: new word 'more'\n" assert-contains
    "tick 100000" wait-line
    13 "word more 7 * end\n" sent
    reply "ok\nlive: replaced 'more'\n" assert-str=
    "tick 700" wait-line
    # a global keeps its value and is where it was
    13 "word step drop counter @ 0 > if 1 else 0 end end\n" sent
    "tick 1" wait-line
    # an import the program does not have
    1 "import str.sl\nword step int>str \"9\" str_cat parse_int drop end\n" sent
    "tick 1009" wait-line
    # the program's own literals, through an inline word and by themselves
    1 "import float.sl\nword step drop greeting nip \"hello there\" nip + 2.5 4.0 f* float>int + end\n" sent
    "tick 32" wait-line
    # the whole file, as it is: the words that differ
    1 app sent
    reply "live: replaced 'step'\n" assert-contains
    reply "'spin'" assert-not-contains
    "tick 101" wait-line
    # printf's %v, its call's word made with the text
    1 "import fmt.sl\nword step 1 \"%v0\" sprintf parse_int drop + end\n" sent
    "tick 110" wait-line
    stop
end

test "--live in a flags line, of a file imported too"
    "app.sl" app "ifdef CHANGES\nflags \"--live\"\nendif\n" str_cat write-scratch 2drop
    "main.sl" "flags \"-D CHANGES\"\nimport ./app.sl\n" write-scratch 2drop
    "main.sl --no-cache -o app" comp ok
    "" start
    "tick 101" wait-line
    13 "word step 5 + end\n" sent
    "tick 105" wait-line
    stop
    # without it the program is one as any other
    "app.sl --no-cache -o plain" comp ok
    "plain" scratch-path file_size 0 assert= "app" scratch-path file_size 0 assert= < assert-true
end

test "a file with a table, given again; one that fails leaves the structs as they were"
    app "import sqlite/tables.sl
struct Note
    field id int
    field text str
end
table notes of Note end
struct Other
    field other int
end
[* | n:Note] -> [* | id:int]
word note-id Note.id@ end
" str_cat let all:str in
        "app.sl" all write-scratch 2drop
        "app.sl --live --no-cache -o app" comp ok
        "" start
        "tick 101" wait-line
        1 all "word step 5 + end\n" str_cat sent
        "tick 105" wait-line
        1 all "word step\n" str_cat send reply "unclosed definition" assert-contains
        # (Other had the place that Note was given and lost)
        1 "struct Other\n    field other int\nend\nword step drop 24 alloc let n:Note in 7 n.id! n.id@ n 24 free end end\n" sent
        "tick 7" wait-line
        # an enum, a variant
        1 "import lang/enum.sl\nenum Color red green end\nvariant Shape\n    case dot\n    case circle r\nend\nword step drop Color.green 40 + end\n" sent
        "tick 41" wait-line
        1 "enum Color red green end\nvariant Shape\n    case dot\n    case circle r\nend\n" sent
        1 "enum Color red blue green end\n" send reply ": live: the type Color has other members now" assert-contains
        1 "variant Shape\n    case dot\n    case circle r s\nend\n" send reply ": live: the type Shape has other members now" assert-contains
        # the errors before have left nothing in what the next one says
        1 "import web/html.sl\n" send
        1 "table notes of Nothing end\n" send
        reply "stack: table -> " assert-contains
    end
    stop
end

test "a program with templates: a word made from one, a template and a make sent"
    "tpl.sl" app "import containers.sl\nmake Ints Vec(int)\n" str_cat write-scratch 2drop
    "tpl.sl --live --no-cache -o app" comp ok
    "" start
    "tick 101" wait-line
    13 "word step 4 Ints.new swap Ints.push Ints.pop swap Ints.free 7 + end\n" sent
    "tick 107" wait-line
    13 "template Two(T)\n    [* | T] -> [* | y:T]\n    word Two.of 2 * end\nend\nmake TI Two(int)\nword step TI.of end\n" sent
    "tick 200" wait-line
    13 "make Jobs Queue(int)\nword step 4 Jobs.new swap Jobs.push Jobs.pop swap Jobs.free 9 + end\n" sent
    "tick 109" wait-line
    stop
end

test "the promises of a text sent"
    "prom.sl" "import lang/never.sl\nimport hma.sl\nword early late end no-alloc\nword late 1 drop end\n" app str_cat write-scratch 2drop
    "prom.sl --live --no-cache -o app" comp ok
    "" start
    "tick 101" wait-line
    13 "word step more end no-alloc\nword more 8 halloc ignore 6 + end\n" "'step' is no-alloc, but takes memory: step -> more -> halloc (called at " refused
    13 "word step more end no-alloc\nword more 6 + end\n" sent
    "tick 106" wait-line
    stop
end

test "words sent that hand errors on, clean up, catch and make values"
    "err.sl" "import gen.sl\nimport except.sl\nimport errno.sl\n" app str_cat write-scratch 2drop
    "err.sl --live --no-cache -o app" comp ok
    "" start
    "tick 101" wait-line
    # an error handed on with ?ret, by a word new to the program
    13 "[* | n:int] -> [*, r:int | err:Err]\nword half let n in n 2 % if 0 22 as Err ret end n 2 / 0 end end\n[* | n:int] -> [*, r:int | err:Err]\nword quarter let n in n half ?ret half ?ret 0 end end\nword step let n in n quarter let q e:Err in q e as int + end 2 quarter let q e:Err in q e as int + end 1000 * + end end\n" sent
    "tick 22025" wait-line
    # a defer run by a throw, and the catch
    13 "word step let t in try 1 let q in defer 7 t+! end 4 throw end catch err_code t+! end t end end\n" sent
    "tick 111" wait-line
    # a generator of a word new to the program
    13 "[* | n:int] -> [*]\nword nums let n in 3 for i in n i + gen_yield end end end\nword step &nums swap gen_new_arg let g in g gen_next drop g gen_next drop + g gen_free end end\n" sent
    "tick 201" wait-line
    stop
end

test "where unshare is refused, as in a container"
    # (runs its arguments with a seccomp filter that answers unshare with EPERM)
    "refuse.sl" "import stdlib.sl
import core/linux.sl
[*, at:a, code:any, jt:any, jf:any | k:any] -> [* | at:a]
word insn
    let p code jt jf k in p code u16! p 2 + jt u8! p 3 + jf u8! p 4 + k u32! p 8 + end
end
word main
    64 alloc
    let f in
        f 0x20 0 0 0 insn 0x15 0 1 syscall.unshare.num insn
        0x06 0 0 0x50001 insn 0x06 0 0 0x7fff0000 insn drop
        f 32 + 4 u16! f 40 + f !
        38 1 0 0 0 syscall.prctl drop                   # PR_SET_NO_NEW_PRIVS
        22 2 f 32 + 0 0 syscall.prctl 0 != if 3 ret end # PR_SET_SECCOMP
        0x200 syscall.unshare -1 != if 4 ret end
        argv 8 + @ argv 8 + envp syscall.execve drop
    end
    5
end
" write-scratch 2drop
    "refuse.sl --no-cache -o refuse" comp ok
    "" build-app
    open_pipe 0 assert=
    let r w in
        "refuse" prog "app" scratch-path cmd_arg "XDG_RUNTIME_DIR" runtime-dir cmd_env cmd_tied -1 w 2 _cmd_fork3
        0 assert= g_pid! w close ignore r g_out!
    end
    "tick 101" wait-line
    13 "word step 5 + end\n" sent
    "tick 105" wait-line
    stop
end

test "a word that runs while it is replaced ends in its old code"
    "" build-app "wait" start
    # (spin loops, asking gate)
    22 "word spin gate drop 222 end\n" sent
    reply "ok\nlive: replaced 'spin'\n" assert-str=
    # (it may end before it answers)
    11 "word gate 1 end\n" send
    next-line "111" assert-str=
    next-line "222" assert-str=
    # (main's status; the socket's file goes with the program)
    g_pid @ wait_code 7 assert=
    socket exists? assert-false
    g_out @ close ignore
end

test "a program that ends with exit: its status, and no socket left"
    "e.sl" "import stdlib.sl\nimport time.sl\nword main 400 sleep_ms 9 exit 0 end\n" write-scratch 2drop
    "e.sl --live --no-cache -o e" comp ok
    # (a directory of its own: /proc/self is gone once main's thread ended;
    # in /tmp: a socket's path has 107 bytes at most)
    "d=$(mktemp -d /tmp/l2liveXXXXXX); XDG_RUNTIME_DIR=$d ./e 2> e.err & p=$!
n=0; while [ $n = 0 ] && kill -0 $p 2> /dev/null; do n=$(ls $d | wc -l); sleep 0.01; done
wait $p; echo \"$? $n $(ls $d | wc -l)\"; rmdir $d; cat e.err" sh
    out "9 1 0\n" assert-str=
end

test "what is refused, all of a text or nothing"
    "" build-app "" start
    # another stack effect
    13 "word step drop end\n" "live: 'step' was [* | a] -> [* | a], not [* | a] -> [*]\n  --> " refused
    reply "app.sl:13:1\n" assert-contains
    13 "word step dup 1 + end\n" "live: 'step' was [* | a] -> [* | a], not [* | a] -> [*, a | b]" refused
    # a struct laid out otherwise, a word using it with it; as it was: taken
    4 "struct P\n    field x\n    field z\n    field y\nend\nword step 9 + end\n"
    "live: the layout of struct 'P' is not the running program's: build it again\n  --> " refused
    4 "struct P\n    field y\n    field x\nend\n" "the layout of struct 'P'" refused
    4 "struct P\n    field x\n    field y\nend\n" sent
    # errors, at their places
    13 "word step\n    nosuch +\nend\n" "unknown word 'nosuch'\n  --> " refused
    reply "app.sl:14:5\n" assert-contains
    reply " 14 |     nosuch +\n" assert-contains
    # one good word with a bad one
    13 "word step 6 + end\nword gate drop end\n" "live: 'gate' was " refused
    # not a definition; a word that is the library's
    13 "5 puti\n" "only definitions" refused
    13 "word puts 2drop end\n" "live: 'puts' is not a word of the program's own files" refused
    # compile-time code that faults: the program runs on, and takes the next
    13 "word boom 0 @ drop end\nimmediate\nword step boom 1 + end\n" "bad memory access" refused
    13 "word step 2 + end\n" sent
    "tick 102" wait-line
    stop
end

test "requests that are none"
    "" build-app "" start
    "GET / HTTP/1.1\r\n\r\n" request
    reply "error\nlive: another version of the protocol\n" assert-str=
    "L2LIVE 2 1 1 1\nab" request
    reply "error\nlive: another version of the protocol\n" assert-str=
    "L2LIVE 1 5000 1 1\nab" request
    reply "error\nlive: a request out of bounds\n" assert-str=
    "L2LIVE 1 1 1 99999999999\nab" request
    reply "error\nlive: a request out of bounds\n" assert-str=
    "L2LIVE 1 x\n" request
    reply "error\nlive: a request out of bounds\n" assert-str=
    # (cut short, a first line without an end, nothing)
    "L2LIVE 1 4 1 100\n/a.sword" request reply "" assert-str=
    "L2LIVE 1 " 200 for "1" str_cat end request reply "" assert-str=
    "" request reply "" assert-str=
    13 "word step 2 + end\n" sent
    "tick 102" wait-line
    stop
end

test "only its own user: the socket's mode, and another user's process refused"
    "" build-app "" start
    144 alloc
    let st in
        # S_IFSOCK, rw for the user alone
        socket drop st syscall.stat 0 assert=
        st 24 + u32@ 0xc180 assert=
        st 144 free
    end
    stop
    # who connected is asked of the kernel; the program's answer to `another
    # user` (its test of the two ids replaced: always another)
    "app.sl" app "\nword live-peer-ok? 2drop 0 end\n" str_cat write-scratch 2drop
    "app.sl --live --no-cache -o app" comp ok
    "" start
    13 "word step 5 + end\n" "live: refused: another user's process" refused
    stop
end

test "another user's process, a real one (run as root)"
    syscall.geteuid 0 != if "needs root: a second user's process" skip-test end
    # (root of a user namespace with no other user's id in it)
    "touch own && chown 65534 own" sh
    err "Invalid argument" contains? if "needs a second user's id" skip-test end
    "" build-app
    # (the program is nobody's, the client root's, which the mode lets in)
    "chmod 755 . app && mkdir -p rt && chmod 700 rt && chown 65534 rt" sh-ok
    open_pipe 0 assert=
    let r w in
        "setpriv" cmd_new "--reuid=65534 --clear-groups" args "app" scratch-path cmd_arg
        scratch cmd_cwd "XDG_RUNTIME_DIR" "/proc/self/cwd/rt" cmd_env cmd_tied -1 w 2 _cmd_fork3
        0 assert= g_pid! w close ignore r g_out!
    end
    "tick 101" wait-line
    13 "word step 5 + end\n" "live: refused: another user's process" refused
    stop
end

test "no socket where others could reach it; the program runs"
    "" build-app
    "mkdir -m 777 open" sh-ok
    # (each is told on stderr)
    "XDG_RUNTIME_DIR=/proc/self/cwd/open timeout 1 ./app 2>&1 | head -2; ls open | wc -l" sh
    out "live: the program cannot be changed while it runs: XDG_RUNTIME_DIR is not a directory only its user writes in\ntick 101\n0\n" assert-str=
    "env -u XDG_RUNTIME_DIR timeout 1 ./app 2>&1 | head -2" sh
    out "live: the program cannot be changed while it runs: XDG_RUNTIME_DIR is not set\ntick 101\n" assert-str=
    "XDG_RUNTIME_DIR=/nosuch timeout 1 ./app 2>&1 | head -2" sh
    out "is not a directory only its user writes in\ntick 101\n" assert-contains
end

test "nothing of it without --live"
    "app.sl" app write-scratch 2drop
    "app.sl --no-cache --emit-asm -o plain.asm" comp ok
    "app.sl --no-cache --live --emit-asm -o live.asm" comp ok
    "plain.asm" read-scratch
    let a n in
        a n "live" assert-not-contains
        a n "lv_" assert-not-contains
    end
    "live.asm" read-scratch "\nw_step:\n    jmp [rel lv_step]" assert-contains
    # (nor a socket)
    "app.sl --no-cache -o app" comp ok
    "XDG_RUNTIME_DIR" runtime-dir 2drop 2drop
    "XDG_RUNTIME_DIR=/proc/self/cwd/rt ./app & p=$!; sleep 0.2; ls rt | wc -l; kill $p" sh
    out "0\n" assert-contains
end

[*, options:ptr, options_len:int, why:ptr | why_len:int] -> [*]
word conflict
    let o on w wn in
        "app.sl --live --no-cache -o x " o on str_cat comp
        code 2 assert=
        err "[error] --live cannot be used with " assert-starts-with
        err w wn assert-contains
    end
end

test "the options it goes with, and those it does not"
    "app.sl" app write-scratch 2drop
    "-O2" "-O2: the code" conflict
    "-O3" "-O3: the code" conflict
    "--strip" "--strip" conflict
    "--coverage" "--coverage" conflict
    "--leak-check" "--leak-check" conflict
    "--artifact shared" "--artifact shared: only a program" conflict
    root compiler-path _sup_command "--help" cmd_arg "--live" cmd_arg run ok
    out "--live\nFor development" assert-starts-with
    # each of these takes a word
    "-O0\n--debug\n--libc\n--crash-handler" lines
    let flags in
        flags strlist_len for j in
            j flags swap strlist_get
            let f fn in
                f fn build-app "" start
                "tick 101" wait-line
                13 "word step 5 + end\n" sent
                "tick 105" wait-line
                stop
            end
        end
        flags strlist_free
    end
end

# `l2 live ARGS`, run in the scratch directory.
[*, args:ptr | args_len:int] -> [*]
word l2-live
    __l2_tool "l2" _sup_tool dup strlen cmd_new "live" cmd_arg
    -rot args scratch cmd_cwd "XDG_RUNTIME_DIR" runtime-dir cmd_env run
end

test "l2 live: the programs that run, a file's words into one"
    "" l2-live ok
    out "" assert-str=
    "" build-app "" start
    "" l2-live ok
    out g_pid @ int>s " " str_cat assert-starts-with
    out "/app\n" assert-contains
    "app.sl" app "word step 1 + end" "word step 8 + end" replace write-scratch 2drop
    g_pid @ int>s " app.sl" str_cat l2-live ok
    out+err "live: replaced 'step'\n" assert-str=
    "tick 108" wait-line
    "app.sl" app "word step 1 + end" "word step drop end" replace write-scratch 2drop
    g_pid @ int>s " app.sl" str_cat l2-live
    code 1 assert=
    err "app.sl:15:1\n" assert-contains
    # (not main, which only calls it)
    err "main" assert-not-contains
    g_pid @ int>s " nosuch.sl" str_cat l2-live
    code 1 assert=
    # (killed: its socket's file is left, and removed by the listing)
    stop
    socket exists? assert-true
    g_pid @ int>s " app.sl" str_cat l2-live
    code 1 assert=
    err "l2 live: no program built with --live is process " assert-starts-with
    "" l2-live ok
    out "" assert-str=
    socket exists? assert-false
end

# The REPL run on the input.
[*, input:ptr | input_len:int] -> [*]
word repl-says
    let i in_n in
        "--repl" comp-cmd "XDG_RUNTIME_DIR" runtime-dir cmd_env "NO_COLOR" "1" cmd_env i in_n cmd_stdin run ok
    end
end

test "the REPL: :attach PID sends the definitions typed"
    "" build-app "" start
    ":attach " g_pid @ int>s str_cat "\nword step\n __hidden 4 + + end\nword step drop end\n2 3 + puti cr\n:detach\nword mine 6 end\nmine puti cr\n:quit\n" str_cat repl-says
    out "[repl] definitions go to process " assert-contains
    out "live: replaced 'step'\n" assert-contains
    out "live: 'step' was [* | a] -> [* | a], not [* | a] -> [*]\n  --> /<repl>:1:1\n" assert-contains
    out "5\n" assert-contains
    out "6\n" assert-contains
    "tick 134" wait-line
    stop
    ":attach\n:attach x\n:attach " g_pid @ int>s str_cat "\n:quit\n" str_cat repl-says
    out "usage: :attach <pid>" assert-contains
    out "[repl] no program built with --live is process " assert-contains
end

test "the REPL: what :attach sent stays after :forget; a global is sent too"
    "" build-app "" start
    ":mark\n:attach " g_pid @ int>s str_cat "\nglobal extra\nword step\n __hidden 4 + +\nend\n:forget\nword step\n __hidden 5 + +\nend\n:quit\n" str_cat repl-says
    out "[repl] back at mark 1: nothing was defined since\nl2> [repl] what went to a running program (:attach) stays there" assert-not-contains
    out "[repl] back at mark 1: nothing was defined since\n[repl] what went to a running program (:attach) stays there\n" assert-contains
    # (still attached)
    out "[repl] what went to a running program (:attach) stays there\nl2> ... ... live: replaced 'step'\n" assert-contains
    out "extra" assert-contains
    stop
end

# lev on app.sl as it is in the scratch directory, with the keys: out is the
# screen.
[*, keys:ptr | keys_len:int] -> [*]
word lev-on-app
    __lev_tool "lev" _sup_tool dup strlen cmd_new 120000 cmd_timeout cmd_tied
    "--screen" cmd_arg "14x100" cmd_arg "--keys" cmd_arg
    -rot cmd_arg "app.sl" cmd_arg "--compiler" cmd_arg compiler-path cmd_arg "L2_ROOT" root cmd_env
    "XDG_STATE_HOME" "state" scratch-path cmd_env "XDG_RUNTIME_DIR" runtime-dir cmd_env
    scratch cmd_cwd run ok
end

test "lev: :attach and :patch, the errors in place"
    "" build-app "" start
    # (the definition at the cursor, as it is in the buffer)
    ":attach " g_pid @ int>s str_cat "\r/^word step\rA\e:s/1 +/3 +/\r:patch\r" str_cat lev-on-app
    out "live: replaced 'step'" assert-contains
    "tick 103" wait-line
    # an error, on its line and gone to by ]d (without :attach: the only one)
    "/^word spin\r:s/spin/spin nosuch/\r:patch\rgg]d" lev-on-app
    out "error[emission-unknown-word]: unknown word 'nosuch'" assert-contains
    out " 21:11 " assert-contains
    "/^word step\r:s/1 +/drop/\r:patch\r" lev-on-app
    out "live: 'step' was [* | a] -> [* | a], not [* | a] -> [*]" assert-contains
    stop
    ":attach " g_pid @ int>s str_cat "\r/^word step\r:patch\r" str_cat lev-on-app
    out "patch: no program built with --live is process " assert-contains
end
