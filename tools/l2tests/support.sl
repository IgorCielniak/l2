# support - what the suites in tools/l2tests share: the compilers as
# commands, a run with its exit code, stdout and stderr kept, and a
# scratch directory for each test
#
#   import ./support.sl
#
#   test "compiles"
#       "prog.sl" "import stdlib.sl\nword main 0 end\n" write-scratch
#       with p pn in
#           l2c p @ pn @ arg "--no-artifact" arg run
#       end
#       code 0 assert=
#       err "error" assert-not-contains
#   end
#
# A suite is built and run from the repository's root (its paths are
# relative to it), and runs its tests as stdlib/test.sl does:
#
#   build/l2c tools/l2tests/test_c_events.sl -o build/l2tests/test_c_events
#   build/l2tests/test_c_events -j 8 -v
#
# The commands run through env(1) with NO_COLOR=1 and without
# L2_FORCE_COLOR, so a compiler's messages carry no color.  A test's
# scratch directory is build/l2tests/scratch/RUNNER/TEST (the pids of the
# runner and of the test's process); main, defined here, runs the tests and
# then removes the runner's directory.

import stdlib.sl
import str.sl
import fs.sl
import process.sl
import test.sl

global __sup_root
global __sup_rootn
global __sup_out
global __sup_outn
global __sup_err
global __sup_errn
global __sup_code
global __sup_runner
global __sup_scratch
global __sup_scratchn
global __sup_scratch_pid

#s+ [*, a, a_len, b | b_len] -> [*, addr | len]
# A new string: a then b.
word s+
    with a an b bn in
        an @ bn @ + 16 + strbuf_new
        a @ an @ strbuf_append b @ bn @ strbuf_append strbuf_detach
    end
end

#int>s [* | n] -> [*, addr | len]
# The number in decimal (a new string).
word int>s 32 strbuf_new swap strbuf_append_int strbuf_detach end

#root [*] -> [*, addr | len]
# The repository's root: the working directory.
word root
    __sup_root @ 0 == if
        4096 alloc dup 4096 syscall.getcwd
        dup 0 <= if 2drop "." ret end
        1 - __sup_rootn swap ! __sup_root swap !
    end
    __sup_root @ __sup_rootn @
end

#root-path [*, addr | len] -> [*, addr | len]
# The path relative to the root, made absolute (a new string).
word root-path root 2swap path_join end

#scratch [*] -> [*, addr | len]
# The running test's scratch directory (absolute; made on first use).
word scratch
    __sup_scratch_pid @ getpid != if
        "build/l2tests/scratch/" root-path
        __sup_runner @ dup 0 == if drop getpid end int>s s+
        "/" s+ getpid int>s s+
        2dup mkdir_p drop
        __sup_scratchn swap ! __sup_scratch swap !
        getpid __sup_scratch_pid swap !
    end
    __sup_scratch @ __sup_scratchn @
end

#scratch-path [*, name | name_len] -> [*, addr | len]
# A path in the scratch directory (a new string).
word scratch-path scratch 2swap path_join end

#write-scratch [*, name, name_len, text | text_len] -> [*, path | path_len]
# Writes the text to the file NAME in the scratch directory: its path.
word write-scratch
    2swap scratch-path
    with t tn p pn in
        p @ pn @ t @ tn @ file_write 0 < if "cannot write a scratch file" fail-test end
        p @ pn @
    end
end

#read-scratch [*, name | name_len] -> [*, addr | len]
# The contents of the file NAME in the scratch directory (empty when it
# cannot be read).
word read-scratch
    scratch-path file_read not if 2drop "" end
end

#keystone [*] -> [*, addr | len]
# The libkeystone.so of the root's .venv (the Python keystone package's),
# or an empty string when it has none.
word keystone
    ".venv/lib" root-path 2dup listdir
    dup 0 < if drop 2drop "" ret end
    with lib libn dl in
        "" dl @ dl_count for
            dl @ dl @ dl_count r@ - dl_name
            2dup "python" starts_with? if
                lib @ libn @ 2swap path_join "site-packages/keystone/libkeystone.so" path_join
                2dup is_file? if 2swap 2drop else 2drop end
            else 2drop end
        end
    end
end

#__sup_command [*, dir, dir_len, prog | prog_len] -> [* | cmd]
# env(1) running PROG in DIR (when not empty), with NO_COLOR=1, no
# L2_FORCE_COLOR, and L2_KEYSTONE_PATH set to the root's .venv's keystone
# when the environment does not set it (as test.py does).
word __sup_command
    with d dn p pn in
        "env" cmd_new "-u" cmd_arg "L2_FORCE_COLOR" cmd_arg
        dn @ if "-C" cmd_arg d @ dn @ cmd_arg end
        "NO_COLOR=1" cmd_arg
        "L2_KEYSTONE_PATH" getenv nip nip not if
            keystone dup if "L2_KEYSTONE_PATH=" 2swap s+ cmd_arg else 2drop end
        end
        p @ pn @ cmd_arg
    end
end

#l2c-in [*, dir | dir_len] -> [* | cmd]
# The compiler under test run in DIR: the one L2C names (absolute, or
# relative to the root), else build/l2c.  The test is skipped when it is not
# built, and fails instead under L2_REQUIRE_TARGET=1 (as the matrix runs).
word l2c-in
    "L2C" getenv if root-path else 2drop "build/l2c" root-path end
    2dup is_file? not if
        "L2_REQUIRE_TARGET" getenv nip nip if
            "the compiler under test is not built (L2C, or tools/build_l2_lib.sh)" fail-test
        end
        "the compiler under test is not built (L2C, or tools/build_l2_lib.sh)" skip-test
    end
    __sup_command
end

#l2c [*] -> [* | cmd]
# The compiler under test, run in the root.
word l2c root l2c-in end

#python-in [*, dir | dir_len] -> [* | cmd]
# The Python interpreter (the root's .venv when it has one, else python3)
# run in DIR.
word python-in
    ".venv/bin/python" root-path 2dup is_file? not if 2drop "python3" end
    __sup_command
end

#python-l2-in [*, dir | dir_len] -> [* | cmd]
# The Python compiler (main.py --no-daemon) run in DIR.
word python-l2-in
    python-in "main.py" root-path cmd_arg "--no-daemon" cmd_arg
end

#python-l2 [*] -> [* | cmd]
# The Python compiler, run in the root.
word python-l2 root python-l2-in end

#arg [*, cmd, addr | len] -> [* | cmd]
# Adds an argument.
word arg cmd_arg end

#args [*, cmd, addr | len] -> [* | cmd]
# Adds the words of the text (split at spaces) as arguments.
word args
    32 split_char
    with cmd sl in
        sl @ strlist_count for
            sl @ sl @ strlist_count r@ - strlist_get
            dup if cmd @ -rot cmd_arg drop else 2drop end
        end
        sl @ strlist_free
        cmd @
    end
end

#run [* | cmd] -> [*]
# Runs the command and frees it; code, out and err give what it did.
word run
    dup cmd_capture
    __sup_code swap ! __sup_errn swap ! __sup_err swap ! __sup_outn swap ! __sup_out swap !
    cmd_free
end

#code [*] -> [* | code]
# The exit code of the last run (128 plus the signal that ended it, 127
# when the program could not be started).
word code __sup_code @ end

#out [*] -> [*, addr | len]
# The last run's stdout.
word out __sup_out @ __sup_outn @ end

#err [*] -> [*, addr | len]
# The last run's stderr.
word err __sup_err @ __sup_errn @ end

#out+err [*] -> [*, addr | len]
# The last run's stdout and stderr, one after the other (a new string).
word out+err out err s+ end

#lines-of [*, addr | len] -> [* | sl]
# The text's lines without their newlines (a strlist; a final newline
# ends the last line, it does not start an empty one).
word lines-of
    dup 0 > if 2dup + 1 - c@ 10 == if 1 - end end
    dup 0 == if 2drop strlist_new ret end
    10 split_char
end

#main [*] -> [* | status]
# Runs the tests, then removes the runner's scratch directories.
word main
    getpid __sup_runner swap !
    run-tests
    "rm" cmd_new "-rf" cmd_arg
    "build/l2tests/scratch/" root-path getpid int>s s+ cmd_arg
    dup cmd_run drop cmd_free
end
