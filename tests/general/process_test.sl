import stdlib.sl
import process.sl

# Environment lookups, process ids, fork / waitpid and the
# wait status words, commands run through PATH with their exit codes,
# captured output, pipes both ways, shell command lines, and signals sent
# to children.

# The value, or the error in its place.
[*, v:any | err:Err] -> [* | v:any]
inline word either dup if nip else drop end end

[*, addr:ptr | len:int] -> [*]
word show 91 putc write_buf 93 putc cr end

# Runs a shell command line, printing its exit code.
[*, cmd_addr:ptr | cmd_len:int] -> [*]
word run run_shell "exit code " write_buf puti cr end

# A small environment array: KEY=value, KEY2= and OTHER=x=y.
[*] -> [* | env:ptr]
word test_env
    32 alloc
    dup "KEY=value" drop !
    dup 8 + "KEY2=" drop !
    dup 16 + "OTHER=x=y" drop !
    dup 24 + 0 !
end

word main
    test_env
    dup "KEY" env_lookup puti show
    dup "KEY2" env_lookup puti show
    dup "OTHER" env_lookup puti show
    dup "KE" env_lookup puti show
    dup "KEY22" env_lookup puti show
    dup "" env_lookup puti show
    32 free
    # the program's own environment: PATH is set, this one is not
    "PATH" getenv swap 0 > swap 0 > and swap 0 > and puti cr
    "L2_NO_SUCH_VARIABLE_HERE" getenv puti show
    getpid 0 > puti cr
    getppid 0 > puti cr

    # fork and wait by hand
    fork if "no fork" die end
    dup 0 == if 5 exit end
    0 waitpid ignore swap 0 > puti
    dup wifexited puti dup wexitstatus puti dup wifsignaled puti exit_code puti cr

    # commands
    "true" cmd_new dup cmd_run puti cr cmd_free
    "false" cmd_new dup cmd_run puti cr cmd_free
    "sh" cmd_new "-c" cmd_arg "exit 3" cmd_arg dup cmd_run puti cr cmd_free
    "/no/such/program" cmd_new dup cmd_run puti cr cmd_free
    "no-such-program-l2" cmd_new dup cmd_run puti cr cmd_free
    "echo" cmd_new "hello" cmd_arg "two words" cmd_arg dup cmd_output
    "code " write_buf puti 32 putc 2dup show str_free cmd_free
    "printf" cmd_new "%s-%s" cmd_arg "a" cmd_arg "b" cmd_arg dup cmd_output
    puti 32 putc 2dup show str_free cmd_free
    "no-such-program-l2" cmd_new dup cmd_output puti 32 putc 2dup show str_free cmd_free
    # stdout and stderr apart, and more stderr than a pipe holds
    "sh" cmd_new "-c" cmd_arg "echo out; echo err >&2; exit 4" cmd_arg dup cmd_capture
    puti 32 putc 2dup show str_free 2dup show str_free cmd_free
    "sh" cmd_new "-c" cmd_arg "head -c 200000 /dev/zero >&2; echo done" cmd_arg dup cmd_capture
    puti 32 putc dup puti 32 putc str_free 2dup show str_free cmd_free
    "no-such-program-l2" cmd_new dup cmd_capture
    puti 32 putc 2dup show str_free 2dup show str_free cmd_free

    # both pipes: the child upper-cases what it reads
    "tr" cmd_new "a-z" cmd_arg "A-Z" cmd_arg dup cmd_spawn_pipes ignore
    let pid in_fd out_fd in
        in_fd "hello, pipes\n" write_all as int puti cr
        in_fd close ignore
        out_fd 64 alloc 2dup 64 read_all ignore
        let buf n in buf n write_buf buf 64 free end
        drop
        out_fd close ignore
        pid wait_code puti cr
    end
    cmd_free

    # shell command lines
    "echo from the shell" run
    "exit 7" run
    "kill -9 $$" run
    "echo $((6 * 7)); exit 2" shell_output puti 32 putc 2dup show str_free
    "printf ''" shell_output puti 32 putc 2dup show str_free

    # a child ended by a signal
    "sleep" cmd_new "10" cmd_arg dup cmd_spawn either
    dup SIGTERM kill as int puti cr
    0 waitpid ignore nip dup wifsignaled puti dup wtermsig puti exit_code puti cr
    cmd_free
    # a group: the time limit kills the whole tree (the grandchild's pid
    # is written to a file, one per test process; it must be gone afterwards)
    "sh" cmd_new "-c" cmd_arg "sleep 30 & echo $! > /tmp/l2_pgrp_test_pid_$PPID; wait" cmd_arg
    300 cmd_timeout cmd_group dup cmd_run puti cr cmd_free
    # (1: gone, or a zombie where process 1 collects no orphans, as in a
    # container; 5 s at most)
    "p=$(cat /tmp/l2_pgrp_test_pid_$PPID); rm -f /tmp/l2_pgrp_test_pid_$PPID; i=0; r=0
while [ $r = 0 ] && [ $i -lt 100 ]; do
  case \"$(cat /proc/$p/stat 2>/dev/null)\" in ''|*') Z '*) r=1;; *) sleep 0.05; i=$((i+1));; esac
done; echo $r" shell_output puti 32 putc 2dup show str_free
    # kill_tree ends a group's members
    "sh" cmd_new "-c" cmd_arg "sleep 30 & wait" cmd_arg cmd_group dup cmd_spawn ignore
    "sleep 0.1" run_shell drop
    dup SIGKILL kill_tree as int puti 32 putc
    0 waitpid ignore nip dup wifsignaled puti dup wtermsig puti cr drop
    cmd_free

    # cmd_wait_status: the wait status, and -110 past the time limit
    "sh" cmd_new "-c" cmd_arg "exit 3" cmd_arg dup -1 -1 -1 cmd_spawn_fds ignore
    over swap cmd_wait_status dup wifexited puti wexitstatus puti cr cmd_free
    "sleep" cmd_new "30" cmd_arg 200 cmd_timeout dup -1 -1 -1 cmd_spawn_fds ignore
    over swap cmd_wait_status puti cr cmd_free
    0
end
