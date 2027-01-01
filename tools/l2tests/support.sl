# support - what the suites in tools/l2tests share: the compiler as
# a command, a run with its exit code, stdout and stderr kept, and a
# scratch directory for each test
#
#   import ./support.sl
#
#   test "compiles"
#       "prog.sl" "import stdlib.sl\nword main 0 end\n" write-scratch
#       with p pn in
#           l2s p @ pn @ cmd_arg "--no-artifact" cmd_arg run
#       end
#       code 0 assert=
#       err "error" assert-not-contains
#   end
#
# A suite is built and run from the repository's root (its paths are
# relative to it), and runs its tests as stdlib/test.sl does:
#
#   selfhost/l2s tools/l2tests/test_c_events.sl -o build/l2tests/test_c_events
#   build/l2tests/test_c_events -j 8 -v
#
# What it gives (each word's comment says more):
#
#   the compiler under test   l2s, l2s-in DIR, compiler-path, lib-so, lib-a,
#                             target-env, require, required? (L2C, L2_LIB,
#                             L2_LIB_STATIC, L2_REQUIRE_TARGET)
#   other programs            python-in DIR, have?, nasm-version,
#                             nasm-reference?, require-nasm-reference
#   a run                     args, run (600 s unless the command has a
#                             cmd_timeout), code, rc (Python's returncode:
#                             -SIG for a signal), signal, out, err, out+err
#   files                     root, root-path, scratch, scratch-path,
#                             write-scratch, read-scratch
#   recorded results          golden, golden-report, report, golden-doc,
#                             rel-root (tools/l2tests/data/goldens/NAME.json;
#                             L2_UPDATE_GOLDENS=1 records)
#   JSON                      json-sort, py-json (Python's json.dumps with
#                             sort_keys=True), env-set?, int>s
#
# The commands run through env(1) with NO_COLOR=1 and without
# L2_FORCE_COLOR, so a compiler's messages carry no color.  A test's
# scratch directory is build/l2tests/scratch/RUN/TEST: RUN is the runner's pid
# and random characters, TEST the pid of the test's process.  main, defined
# here, runs the tests and then removes the run's directory.  A run holds a lock
# on the file `lock` in its directory, and the next run removes those that nobody
# holds: a pid says nothing about a run in another container.

import stdlib.sl
import str.sl
import fs.sl
import process.sl
import json.sl
import time.sl
import errno.sl
import arr.sl
import test.sl
import lang/short_circuit.sl

global __sup_root
global __sup_rootn
global __sup_out
global __sup_outn
global __sup_err
global __sup_errn
global __sup_code
global __sup_status
global __sup_run            # this run's directory (absolute), or 0
global __sup_runn
global __sup_run_lock       # its lock, open
global __sup_scratch
global __sup_scratchn
global __sup_scratch_pid

# The number in decimal (a new string).
[* | n:int] -> [*, addr:ptr | len:int]
word int>s 32 strbuf_new swap strbuf_append_int strbuf_detach end

# The repository's root: the working directory.
[*] -> [*, addr:ptr | len:int]
word root
    __sup_root @ 0 == if
        getcwd dup 0 == if 2drop "." end
        __sup_rootn! __sup_root!
    end
    __sup_root @ __sup_rootn @
end

# The path relative to the root, made absolute (a new string).
[*, addr:ptr | len:int] -> [*, addr:ptr | len:int]
word root-path root 2swap path_from end

# Opens (O_CLOEXEC) the file and locks it (flock's how).  The lock ends with the
# last process that has it open.
[*, path:ptr, len:int, flags:int | how:int] -> [*, fd:Fd | err:Err]
word __sup_locked
    let p pn flags how in
        p pn flags 0x80000 bor 420 open_file ?ret
        dup how syscall.flock as Err
        dup if over syscall.close drop end
    end
end

# Whether the run whose directory this is has ended: nobody holds its lock.
[*, path:ptr | len:int] -> [* | bool]
word __sup_dead?
    let p pn in
        p pn "/lock" str_cat 2 6 __sup_locked           # O_RDWR, LOCK_EX | LOCK_NB
        let fd err in
            err 0 == if fd syscall.close drop 1 ret end
            err ENOENT neg != if 0 ret end
        end
        # (none: from before there were locks, or ended while it was made or removed)
        p pn file_mtime ignore 86400 + realtime drop <
    end
end

# Removes the directories of the runs that have ended.
[*, dir:ptr | len:int] -> [*]
word __sup_sweep
    let d dn in
        d dn listdir ignore let dl in
            dl dl_len for i in
                dl i dl_name let n nn in
                    n u8@ '.' != if
                        d dn n nn path_join let p pn in
                            p pn __sup_dead? if p pn rm_tree ignore end
                        end
                    end
                end
            end
            dl dl_free
        end
    end
end

# Makes this run's directory, which no other can get, and locks it.
[*] -> [*]
word __sup_new_run
    "build/l2tests/scratch" root-path let d dn in
        d dn mkdir_p ignore
        d dn "/.lock" str_cat 0x42 2 __sup_locked       # O_CREAT | O_RDWR, LOCK_EX
        let all err in
            err 0 == if d dn __sup_sweep end
            d dn "/" str_cat getpid as int int>s str_cat "-" str_cat mkdtemp
            if "cannot make a scratch directory" puts 2 exit end
            __sup_runn! __sup_run!
            __sup_run @ __sup_runn @ 493 chmod ignore
            __sup_run @ __sup_runn @ "/lock" str_cat 0xc2 6 __sup_locked ignore __sup_run_lock!
            err 0 == if all syscall.close drop end
        end
    end
end

# This run's directory (absolute).
[*] -> [*, addr:ptr | len:int]
word run-dir
    __sup_run @ 0 == if __sup_new_run end
    __sup_run @ __sup_runn @
end

# The running test's scratch directory (absolute; made on first use).
[*] -> [*, addr:ptr | len:int]
word scratch
    __sup_scratch_pid @ getpid != if
        run-dir "/" str_cat getpid as int int>s str_cat
        2dup mkdir_p ignore
        __sup_scratchn! __sup_scratch!
        getpid __sup_scratch_pid!
    end
    __sup_scratch @ __sup_scratchn @
end

# A path in the scratch directory (a new string).
[*, name:ptr | name_len:int] -> [*, addr:ptr | len:int]
word scratch-path scratch 2swap path_join end

# Writes the text to the file NAME in the scratch directory: its path.
[*, name:ptr, name_len:int, text:ptr | text_len:int] -> [*, path:ptr | path_len:int]
word write-scratch
    2swap scratch-path
    let t tn p pn in
        p pn t tn file_write if "cannot write a scratch file" fail-test end
        p pn
    end
end

# The contents of the file NAME in the scratch directory (empty when it
# cannot be read).
[*, name:ptr | name_len:int] -> [*, addr:ptr | len:int]
word read-scratch
    scratch-path file_read if 2drop "" end
end

# env(1) running PROG in DIR (when not empty), with NO_COLOR=1 and no
# L2_FORCE_COLOR.
[*, dir:ptr, dir_len:int, prog:ptr | prog_len:int] -> [* | cmd:ptr]
word _sup_command
    let d dn p pn in
        "env" cmd_new "-u" cmd_arg "L2_FORCE_COLOR" cmd_arg
        dn if "-C" cmd_arg d dn cmd_arg end
        "NO_COLOR=1" cmd_arg
        p pn cmd_arg
    end
end

# ---------------------------------------------------------------------------
#  The compiler under test
# ---------------------------------------------------------------------------
#
# The compiler selfhost/l2s and its libraries build/libl2s.so and
# build/libl2s.a.  L2C, L2_LIB and L2_LIB_STATIC name each one on its own.  A
# test whose build is missing is skipped, unless L2_REQUIRE_TARGET=1 (the
# matrix sets it): then it fails, so a suite cannot pass by not running.

# Whether the environment variable is set to something other than "" and
# "0".
[*, name:ptr | name_len:int] -> [* | bool]
word env-set?
    getenv if
        dup 0 == if 2drop 0 ret end
        "0" streq not
    else 2drop 0 end
end

# The path the environment variable names (relative ones from the root),
# else the default; absolute.
[*, env:ptr, env_len:int, default:ptr | default_len:int] -> [*, addr:ptr | len:int]
word __sup_target_path
    let e en d dn in
        e en getenv over 0 != and if root-path ret end
        2drop d dn root-path
    end
end

# The compiler under test: L2C, else selfhost/l2s, as an absolute path.
[*] -> [*, addr:ptr | len:int]
word compiler-path "L2C" "selfhost/l2s" __sup_target_path end

# The shared eval library: L2_LIB, else build/libl2s.so.
[*] -> [*, addr:ptr | len:int]
word lib-so "L2_LIB" "build/libl2s.so" __sup_target_path end

# The static eval library: L2_LIB_STATIC, else build/libl2s.a.
[*] -> [*, addr:ptr | len:int]
word lib-a "L2_LIB_STATIC" "build/libl2s.a" __sup_target_path end

# Whether a missing build fails the test (L2_REQUIRE_TARGET=1) instead of
# skipping it.
[*] -> [* | bool]
word required? "L2_REQUIRE_TARGET" env-set? end

# Goes on when the file exists; else the test is skipped (or fails under
# L2_REQUIRE_TARGET=1) with "PATH not built (WHY)".
[*, path:ptr, path_len:int, why:ptr | why_len:int] -> [*]
word require
    let p pn w wn in
        p pn exists? if ret end
        p pn " not built" str_cat
        wn if " (" str_cat w wn str_cat ")" str_cat end
        required? if "L2_REQUIRE_TARGET: " 2swap str_cat fail-test else skip-test end
    end
end

# Gives the command the settings of the compiler under test (L2C, L2_LIB,
# L2_LIB_STATIC).
[* | cmd:ptr] -> [* | cmd:ptr]
word target-env
    "L2C" compiler-path cmd_env
    "L2_LIB" lib-so cmd_env
    "L2_LIB_STATIC" lib-a cmd_env
end

# Whether a program of that name is on PATH.
[*, name:ptr | name_len:int] -> [* | bool]
word have? which nip nip end

# nasm's version ("2.16.03"), or "" when it is not installed.
[*] -> [*, addr:ptr | len:int]
word nasm-version
    "nasm" have? not if "" ret end
    "nasm" cmd_new "-v" cmd_arg dup cmd_output ignore rot cmd_free
    split_ws
    let sl in
        sl strlist_len 2 > and-if sl 0 strlist_get "NASM" streq end
        if sl 2 strlist_get else "" end
    end
end

# Whether this nasm encodes as the own assembler does: NASM 2.x (the own
# assembler's table is NASM 2.16.03's, CI's nasm; NASM 3 encodes some
# instructions differently), so byte-for-byte comparisons with nasm hold.
[*] -> [* | bool]
word nasm-reference? nasm-version "2." starts_with? end

# Skips the test unless nasm-reference? (with why).
[*] -> [*]
word require-nasm-reference
    nasm-reference? if ret end
    "the own assembler matches NASM 2.16's encodings (its table, CI's nasm); this nasm is "
    nasm-version dup 0 == if 2drop "missing" end str_cat skip-test
end

# The compiler under test (compiler-path) run in
# DIR.  The test is skipped when it is not built, and fails instead under
# L2_REQUIRE_TARGET=1 (as the matrix runs).  Nothing is said of the test's words
# without an effect (-W effect-missing asks for that again).
[*, dir:ptr | dir_len:int] -> [* | cmd:ptr]
word l2s-in
    compiler-path 2dup "the compiler under test (L2C, or ./build.sh)" require
    _sup_command "--no-effects" cmd_arg
end

# The compiler under test, run in the root.
[*] -> [* | cmd:ptr]
word l2s root l2s-in end

global __sup_l2fmt          # the formatter this suite built (a path), or 0
global __sup_l2cov          # the coverage tool this suite built, or 0
global __sup_l2prof         # the profile tool this suite built, or 0
global __sup_l2lsp          # the language server this suite built, or 0

# Where the tools this run of the suite built are (absolute): one
# directory for all its tests, removed with their scratch directories.
[*] -> [*, addr:ptr | len:int]
word tools-dir
    run-dir "/tools" str_cat
end

# The modules of the standard library, as an import names them ("str.sl", "web/html.sl"), in
# order; not what is in meta/ and plugins/.
[*] -> [* | files:List(str)]
word library-files
    strlist_new "stdlib" root-path listdir ignore let l dl in
        dl dl_len for i in
            dl i dl_name let n:str in
                n ".sl" ends_with? if l n str_copy strlist_push l!
                elif n '.' index_of_byte 0 < and-if n "meta" streq n "plugins" streq or not end if
                    "stdlib/" n str_cat root-path listdir ignore let in_ in
                        in_ dl_len for k in
                            in_ k dl_name let f:str in f ".sl" ends_with? if l n "/" str_cat f str_cat strlist_push l! end end
                        end
                    end
                end
            end
        end
        l strlist_sort
    end
end

# The folders of the tools that have several files, as paths from the root.
const TOOL_FOLDERS "tools/shared tools/l2 tools/cov tools/prof tools/fmt tools/learn tools/lsp tools/reduce tools/rewrite tools/extract tools/mux tools/dbview tools/top tools/db tools/lev tools/matrix tools/migrate"

# Where a tool's source is: tools/NAME.sl, or tools/SHORT/main.sl.
[*, name:ptr | name_len:int] -> [* | path:str]
word tool-source
    let na nn in
        "tools/" na nn str_cat ".sl" str_cat root-path 2dup is_file? if ret end 2drop
        na nn "l2" streq if "tools/l2/main.sl" root-path ret end
        "tools/" na nn "l2" strip_prefix drop str_cat "/main.sl" str_cat root-path
    end
end

# Builds the tool into PATH; when that fails, what the compiler said
# is left in PATH.failed.  PATH is there only once it is whole.
[*, name:ptr, name_len:int, path:ptr | path_len:int] -> [*]
word __sup_build_tool
    let na nn pa pn in
        l2s na nn tool-source cmd_arg "--no-cache" cmd_arg
        "--temp-dir" cmd_arg pa pn "-build" str_cat cmd_arg
        "-o" cmd_arg pa pn ".new" str_cat cmd_arg target-env 300000 cmd_timeout run
        code 0 == if
            pa pn ".new" str_cat pa pn rename if "cannot rename a built tool" fail-test end
        else
            pa pn ".failed" str_cat err file_write
            if "cannot write why a tool did not build" fail-test end
        end
    end
end

# A tool written in L2 (tools/NAME.sl; the program is named NAME's last
# part): built by the compiler under test
# once for the whole suite, by the first of its tests that asks for it
# (the others wait for that build under a lock; when it fails they all
# fail with what it said).  The cell holds its path (NUL-terminated).
[*, cell:ptr, name:ptr | name_len:int] -> [* | path:any]
word _sup_tool
    let c na nn in
        c @ if c @ ret end
        tools-dir 2dup mkdir_p ignore na nn path_base path_join
        let pa pn in
            pa pn ".lock" str_cat drop 0x80241 420 syscall.open
            let fd in
                fd 0 >= if fd 2 syscall.flock drop end
                pa pn exists? pa pn ".failed" str_cat exists? or not if na nn pa pn __sup_build_tool end
                fd 0 >= if fd syscall.close drop end
            end
            pa pn ".failed" str_cat file_read if
                2drop
            else
                let ea en in "building tools/" na nn str_cat ".sl failed:\n" str_cat ea en str_cat fail-test end
            end
            c pa pn str_copy drop !
        end
        c @
    end
end

# The formatter (tools/fmt/main.sl, `l2 fmt`), run in the root (see _sup_tool).
[*] -> [* | cmd:ptr]
word l2fmt-cmd
    root __sup_l2fmt "l2fmt" _sup_tool dup strlen _sup_command
end

# The coverage tool (tools/cov/main.sl, `l2 cov`), run in the scratch
# directory, with L2_ROOT the root (whose stdlib its report leaves out).
[*] -> [* | cmd:ptr]
word l2cov-cmd
    scratch __sup_l2cov "l2cov" _sup_tool dup strlen _sup_command
    "L2_ROOT" root cmd_env
end

# The profile tool (tools/prof/main.sl, `l2 prof`), run in the scratch
# directory.
[*] -> [* | cmd:ptr]
word l2prof-cmd
    scratch __sup_l2prof "l2prof" _sup_tool dup strlen _sup_command
end

# The language server's program.
[*] -> [*, path:ptr | path_len:int]
word l2lsp-path __sup_l2lsp "l2lsp" _sup_tool dup strlen end

# The language server (tools/lsp/main.sl, `l2 lsp` and `l2 stack`), run in
# the scratch directory: the root's stdlib, the compiler under test's
# diagnostics.
[*] -> [* | cmd:ptr]
word l2lsp-cmd
    scratch l2lsp-path _sup_command
    "--root" cmd_arg root cmd_arg "--compiler" cmd_arg compiler-path cmd_arg
end

# The Python interpreter (the root's .venv when it has one, else python3)
# run in DIR.
[*, dir:ptr | dir_len:int] -> [* | cmd:ptr]
word python-in
    ".venv/bin/python" root-path 2dup is_file? not if 2drop "python3" end
    _sup_command
end

# Adds the words of the text (split at spaces) as arguments.
[*, cmd:ptr, addr:ptr | len:int] -> [* | cmd:ptr]
word args
    32 split_char
    let cmd sl in
        sl strlist_len for
            sl sl strlist_len r@ - strlist_get
            dup if cmd -rot cmd_arg drop else 2drop end
        end
        sl strlist_free
        cmd
    end
end

# Waits for the child: its wait status; past the deadline (when not 0) it
# is killed, and the status is -1.
[*, pid:Pid | deadline:int] -> [* | status:int]
word _sup_wait
    let pid dl in
        dl 0 == if pid 0 waitpid ignore nip ret end
        100000
        begin
            pid WNOHANG waitpid let done status err in
                err if drop -1 ret end
                done pid == if drop status ret end
            end
            monotonic_ns dl >= if
                drop pid 9 syscall.kill drop pid 0 waitpid ignore 2drop -1 ret
            end
            dup sleep_ns 2 * 20000000 min
        again
    end
end

# cmd_capture keeping the child's wait status (-1 when it ran past its
# time limit and was killed).
[* | cmd:ptr] -> [*, out:ptr, out_len:int, err:ptr, err_len:int | status:any]
word __sup_capture
    "l2-stderr" drop 1 syscall.memfd_create
    open_pipe
    let cmd err out_r out_w failed in
        err 0 < failed or if "cannot capture a command's output" fail-test end
        cmd _cmd_deadline
        cmd -1 out_w err _cmd_fork3
        out_w syscall.close drop
        if "cannot start a command" fail-test end
        swap
        let pid dl in pid out_r dl _cmd_read ignore pid dl _sup_wait end
        out_r syscall.close drop
        let pid a n st in
            err 0 0 syscall.lseek drop
            err fd_read_all ignore
            err syscall.close drop
            let b m in a n b m st end
        end
    end
end

# Runs the command and frees it; code, out and err give what it did.  A
# command with no time limit of its own (cmd_timeout) gets 600 seconds.
[* | cmd:ptr] -> [*]
word run
    dup 48 + @ 0 == if 600000 cmd_timeout end
    dup __sup_capture
    dup __sup_status!
    dup 0 < if drop -110 else exit_code end
    __sup_code! __sup_errn! __sup_err! __sup_outn! __sup_out!
    cmd_free
end

# The exit code of the last run (128 plus the signal that ended it, 127
# when the program could not be started, -110 when it ran past its time
# limit).
[*] -> [* | code:any]
word code __sup_code @ end

# The signal that ended the last run's program, or 0 when it exited (or
# timed out).
[*] -> [* | sig:int]
word signal
    __sup_status @ dup 0 < if drop 0 ret end
    dup wifsignaled if wtermsig else drop 0 end
end

# The last run's exit code as Python's subprocess gives it: minus the
# signal that ended the program, else its exit status (-110 for a
# timeout).
[*] -> [* | code:any]
word rc signal dup if neg else drop code end end

# The last run's stdout.
[*] -> [*, addr:ptr | len:int]
word out __sup_out @ __sup_outn @ end

# The last run's stderr.
[*] -> [*, addr:ptr | len:int]
word err __sup_err @ __sup_errn @ end

# The last run's stdout and stderr, one after the other (a new string).
[*] -> [*, addr:ptr | len:int]
word out+err out err str_cat end

# ---------------------------------------------------------------------------
#  Text, JSON as Python writes it, and recorded output (tools/l2tests/data/goldens)
# ---------------------------------------------------------------------------

# The text with the root's path written as <root> (a new string).
[*, addr:ptr | len:int] -> [*, addr:ptr | len:int]
word rel-root root "<root>" replace end

# The last run as the goldens record it: "exit RC\n--- stdout\nOUT---
# stderr\nERR" (rc), with the root's path written as <root>.
[*] -> [*, addr:ptr | len:int]
word report
    "exit " rc int>s str_cat "\n--- stdout\n" str_cat out str_cat
    "--- stderr\n" str_cat err str_cat rel-root
end

# Sorts the members of every object in the tree by key, in place: byte
# order, which is code point order (Python's sort_keys=True).
[* | node:ptr] -> [* | node:ptr]
word json-sort
    dup json_type match
        [JSON_ARRAY] =>
            dup json_len for j in j over swap json_at json-sort drop end
        [JSON_OBJECT] =>
            dup 8 + @ over 16 + @ 24 q( _strlist_cmp ) sort_records
            dup json_len for j in j 24 * over 8 + @ + 16 + @ json-sort drop end
        [_] => 0 drop
    end
end

# Appends \uXXXX (lowercase hexadecimal) for the 16-bit value.
[*, sb:ptr | v:int] -> [* | sb:ptr]
word __sup_u4
    let sb v in
        sb "\\u" strbuf_append drop
        4 for sb v r@ 1 - 4 * shr 15 band hex_char strbuf_append_char drop end
        sb
    end
end

# Appends the string quoted as Python's json.dumps writes it (with
# ensure_ascii): \" \\ \n \r \t \b \f, \u00XX for the other control
# characters and \uXXXX for every code point past ASCII (a surrogate pair
# past U+FFFF; a byte that is not UTF-8 as U+FFFD).
[*, sb:ptr, addr:ptr | len:int] -> [* | sb:ptr]
word __sup_py_str
    let sb a n in
        sb 34 strbuf_append_char drop
        while n 0 > do
            a n utf8_decode
            let cp size in
                size a+! n size - n!
                cp match
                    [34] => sb "\\\"" strbuf_append
                    [92] => sb "\\\\" strbuf_append
                    [10] => sb "\\n" strbuf_append
                    [13] => sb "\\r" strbuf_append
                    [9] => sb "\\t" strbuf_append
                    [8] => sb "\\b" strbuf_append
                    [12] => sb "\\f" strbuf_append
                    [_] =>
                        cp 32 >= cp 127 < and if
                            sb cp strbuf_append_char
                        elif cp 65536 >= if
                            sb cp 65536 - 10 shr 55296 + __sup_u4
                            cp 65536 - 1023 band 56320 + __sup_u4
                        else
                            sb cp __sup_u4
                        end
                end
                drop
            end
        end
        sb 34 strbuf_append_char
    end
end

# Appends the node as Python's json.dumps writes it by default: ", "
# between items, ": " after keys, strings as __sup_py_str writes them
# (members in their order: json-sort them first for sort_keys).
[*, sb:ptr | node:ptr] -> [* | sb:ptr]
word py-json-emit
    let sb n in
        n json_type match
            [JSON_STRING] => sb n json_str __sup_py_str
            [JSON_ARRAY] =>
                sb 91 strbuf_append_char drop
                n json_len for j in
                    j dup if sb ", " strbuf_append drop end
                    n swap json_at sb swap py-json-emit drop
                end
                sb 93 strbuf_append_char
            [JSON_OBJECT] =>
                sb 123 strbuf_append_char drop
                n json_len for j in
                    j dup if sb ", " strbuf_append drop end
                    24 * n 8 + @ +
                    sb over @ 2 pick 8 + @ __sup_py_str ": " strbuf_append drop
                    16 + @ sb swap py-json-emit drop
                end
                sb 125 strbuf_append_char
            [_] => sb n json_emit
        end
    end
end

# The node as Python's json.dumps(node, sort_keys=True) writes it (a new
# string; the node's objects are sorted in place).
[* | node:ptr] -> [*, addr:ptr | len:int]
word py-json json-sort 64 strbuf_new swap py-json-emit strbuf_detach end

global __sup_gold
global __sup_gold_name
global __sup_gold_namen

# tools/l2tests/data/goldens/NAME.json, absolute (a new string).
[*, name:ptr | name_len:int] -> [*, addr:ptr | len:int]
word golden-path "tools/l2tests/data/goldens/" 2swap str_cat ".json" str_cat root-path end

# The file's JSON, or a new empty object when it cannot be read or parsed.
[*, path:ptr | path_len:int] -> [* | node:ptr]
word __sup_read_json
    file_read if 2drop 0 else json_parse end
    dup 0 == if drop json_new_object end
end

# The recorded texts of tools/l2tests/data/goldens/NAME.json, an object of strings by
# key (read once in a process; an empty object when there is no file).
[*, name:ptr | name_len:int] -> [* | node:any]
word golden-doc
    let a n in
        __sup_gold @ if
            __sup_gold_name @ __sup_gold_namen @ a n streq if __sup_gold @ ret end
        end
        a n golden-path __sup_read_json __sup_gold!
        a n "" str_cat __sup_gold_namen! __sup_gold_name!
        __sup_gold @
    end
end

# Records the text under KEY in tools/l2tests/data/goldens/NAME.json, rewritten as
# Python's json.dump first wrote it (sorted keys, an indent of 1, a final
# newline), under a lock (build/l2tests/goldens-NAME.lock), as tests run at
# once.
[*, name:ptr, name_len:int, key:ptr, key_len:int, text:ptr | text_len:int] -> [*]
word golden-record
    let nm nmn k kn a an in
        "build/l2tests" root-path mkdir_p ignore
        "build/l2tests/goldens-" nm nmn str_cat ".lock" str_cat root-path drop
        0x80241 420 syscall.open
        let fd in
            fd 0 >= if fd 2 syscall.flock drop end
            nm nmn golden-path __sup_read_json
            let doc in
                doc k kn json_get dup if json_str a an streq else drop 0 end
                not if
                    doc k kn a an json_new_str json_set drop
                    doc json-sort drop
                    4096 strbuf_new doc 1 json_emit_pretty 10 strbuf_append_char strbuf_str
                    nm nmn golden-path 2swap file_write if "cannot write the goldens" fail-test end
                end
            end
            fd 0 >= if fd syscall.close drop end
        end
    end
end

# Fails the test when the text, or the last run's stderr, has l2s's report
# of a crash (its status is 2, as that of wrong arguments).
[*, text:ptr | text_len:int] -> [*]
word no-crash
    "internal error:" contains? err "internal error:" contains? or if
        "l2s crashed: " err str_cat fail-test
    end
end

# The text with the lines and columns of the stdlib's files written as _ (a
# new string when there are any): a recording is no record of where a word of
# the library stands.
[*, text:ptr | text_len:int] -> [*, text:ptr | text_len:int]
word placeless
    let t n in
        t n "<root>/stdlib/" index_of 0 < if t n ret end
        0 n 16 + strbuf_new
        let pos sb in
            while pos n < do
                t pos + n pos - "<root>/stdlib/" index_of
                let at in
                    at 0 < if n pos - at! else at 14 + at! end
                    sb t pos + at strbuf_append drop at pos+!
                end
                # (the file's name, then :LINE and :COL)
                while pos n < and-if t pos + u8@ let c in c 58 == c 32 <= or c 34 == or not end end do
                    sb t pos + u8@ strbuf_append_char drop 1 pos+!
                end
                while pos 1 + n < and-if t pos + u8@ 58 == t pos 1 + + u8@ is_digit? and end do
                    sb ":_" strbuf_append drop 1 pos+!
                    while pos n < and-if t pos + u8@ is_digit? end do 1 pos+! end
                end
            end
            sb strbuf_detach
        end
    end
end

# Checks the text (placeless) against the one recorded under KEY in
# tools/l2tests/data/goldens/NAME.json: a failure shows how
# they differ.  Under L2_UPDATE_GOLDENS=1 the text is recorded instead
# (golden-record); review the change with git diff tools/l2tests/data/goldens.  A crash of
# l2s is a failure then too (no-crash): none is recorded.
[*, name:ptr, name_len:int, key:ptr, key_len:int, text:ptr | text_len:int] -> [*]
word golden
    placeless
    let nm nmn k kn a an in
        a an no-crash
        "L2_UPDATE_GOLDENS" env-set? if nm nmn k kn a an golden-record ret end
        nm nmn golden-doc k kn json_get
        dup 0 == if
            drop "no recorded output for '" k kn str_cat "' in tools/l2tests/data/goldens/" str_cat
            nm nmn str_cat ".json (record it: L2_UPDATE_GOLDENS=1)" str_cat fail-test 0
        end
        json_str
        let e en in
            a an e en
            "tools/l2tests/data/goldens/" nm nmn str_cat ".json" str_cat
            k kn " (record it again: L2_UPDATE_GOLDENS=1)" str_cat
            _l2t_streq
        end
    end
end

# golden of the last run's report.
[*, name:ptr, name_len:int, key:ptr | key_len:int] -> [*]
word golden-report report golden end

# Runs the tests, then removes the run's scratch directories.
[*] -> [* | status:int]
word main
    run-dir 2drop
    run-tests
    run-dir rm_tree ignore
end
