# process - the environment, child processes and signals
#
#   "HOME" getenv if ... else 2drop end      # addr len found
#
#   "ls" cmd_new "-l" cmd_arg "/tmp" cmd_arg # a command (found in PATH)
#   dup cmd_run                              # its exit code
#   dup cmd_output                           # addr len code: its stdout
#   dup cmd_capture                          # out len err len code: both
#   cmd_free
#
#   "echo $HOME | wc -c" run_shell           # through /bin/sh -c
#
#   word on_int drop "interrupted" puts end
#   callback void on_int(int sig)
#   SIGINT on_int.cb signal_handle drop      # see docs/reference/c.md
#
# Exit codes are those a shell reports: the child's exit status, 128 plus
# the signal that ended it, 127 when the program could not be started, or
# a negative errno when the fork or the wait failed.  The raw words (fork,
# execve, waitpid) return what the system calls return.
#
# A command keeps copies of its program name and arguments; the name is
# looked up in PATH when it has no '/'.  Output captured with cmd_output,
# cmd_capture or shell_output is a new string: free it with str_free.
#
# A command can also be given environment changes (cmd_env,
# cmd_unset_env), a working directory (cmd_cwd), text for its stdin
# (cmd_stdin) and a time limit (cmd_timeout):
#
#   "make" cmd_new "-j8" cmd_arg "CC" "clang" cmd_env "build" cmd_cwd
#   60000 cmd_timeout dup cmd_run ...
#
# Command layout (64 bytes):
#   [cmd + 0]  the program name and the arguments (a strbuf, each string
#              NUL-terminated)
#   [cmd + 8]  their count
#   [cmd + 16] environment changes (a strbuf of NUL-terminated NAME=value
#              to set and NAME to remove), or 0
#   [cmd + 24] their count
#   [cmd + 32] the working directory (a strbuf, NUL-terminated), or 0
#   [cmd + 40] the text for stdin (a strbuf), or 0
#   [cmd + 48] the time limit in milliseconds, 0 for none
#   [cmd + 56] nonzero to run in a process group of its own (cmd_group)

import stdlib.sl
import strbuf.sl
import fs.sl
import time.sl
import arr.sl

const SIGHUP 1
const SIGINT 2
const SIGQUIT 3
const SIGKILL 9
const SIGUSR1 10
const SIGSEGV 11
const SIGUSR2 12
const SIGPIPE 13
const SIGALRM 14
const SIGTERM 15
const SIGCHLD 17
const SIGCONT 18
const SIGSTOP 19

const WNOHANG 1

#__said_at? [*, text:ptr, len:int, i:int, part:ptr | part_len:int] -> [* | flag:flag]
# The part is in the text at i.
word __said_at?
    let t n i p m in
        i m + n > if 0 ret end
        m for k in t i + k + u8@ p k + u8@ != if 0 ret end end
        1
    end
end

#__crash_kind [*, text:ptr | len:int] -> [* | n:int]
# How long the name of the crash is that the text starts with (0: none).
word __crash_kind
    let t n in
        t n 0 "segmentation fault" __said_at? if 18 ret end
        t n 0 "bus error" __said_at? if 9 ret end
        t n 0 "arithmetic error" __said_at? if 16 ret end
        t n 0 "illegal instruction" __said_at? if 19 ret end
        t n 0 "division by zero" __said_at? if 16 ret end
        t n 0 "division overflow" __said_at? if 17 ret end
        t n 0 "data stack overflow" __said_at? if 19 ret end
        t n 0 "return stack overflow" __said_at? if 21 ret end
        t n 0 "native stack overflow" __said_at? if 21 ret end
        t n 0 "data stack underflow in word " __said_at? if 20 ret end
        0
    end
end

#crash_brief [*, said:ptr | len:int] -> [*, addr:ptr | n:int]
# Of what a program built with --crash-handler says when it crashes, what
# happened and in which word: "segmentation fault in word get" of "error:
# segmentation fault in word get at a.sl:4: reading address 8 (a null
# pointer?)" and the lines after it.  Of another text its first line, without
# "error: ".  A part of the text itself, no copy.
word crash_brief
    let t n in
        t n 0 "error: " __said_at? if t 7 + t! n 7 - n! end
        n for i in t i + u8@ '\n' == if i n! break end end
        t n __crash_kind dup if
            let k in
                n k - for i in
                    t n k i + " at " __said_at? t n k i + " (" __said_at? or t n k i + ": " __said_at? or if t k i + ret end
                end
            end
        else drop end
        t n
    end
end

#signal_name [* | sig:int] -> [*, addr:ptr | len:int]
# The name of a Linux signal ("SIGTERM" for 15), or "" for a number that
# names none.
word signal_name
    match
        [1] => "SIGHUP"
        [2] => "SIGINT"
        [3] => "SIGQUIT"
        [4] => "SIGILL"
        [5] => "SIGTRAP"
        [6] => "SIGABRT"
        [7] => "SIGBUS"
        [8] => "SIGFPE"
        [9] => "SIGKILL"
        [10] => "SIGUSR1"
        [11] => "SIGSEGV"
        [12] => "SIGUSR2"
        [13] => "SIGPIPE"
        [14] => "SIGALRM"
        [15] => "SIGTERM"
        [16] => "SIGSTKFLT"
        [17] => "SIGCHLD"
        [18] => "SIGCONT"
        [19] => "SIGSTOP"
        [20] => "SIGTSTP"
        [21] => "SIGTTIN"
        [22] => "SIGTTOU"
        [23] => "SIGURG"
        [24] => "SIGXCPU"
        [25] => "SIGXFSZ"
        [26] => "SIGVTALRM"
        [27] => "SIGPROF"
        [28] => "SIGWINCH"
        [29] => "SIGIO"
        [30] => "SIGPWR"
        [31] => "SIGSYS"
        [_] => ""
    end
end

#signal_number [*, addr:ptr | len:int] -> [* | sig:int]
# The signal with that name, "SIGTERM" or "term", or that number: 0 when
# there is none.
word signal_number
    let name:str in
        name parse_int if dup signal_name nip 0 == if drop 0 end ret end drop
        1 32 range sig in
            sig signal_name let full:str in
                full name streq_ci full.ptr 3 + full.len 3 - name streq_ci or if sig ret end
            end
        end
        0
    end
end

# Scratch memory for system calls that write results to memory: two pipes
# (two 4-byte descriptors each), a wait status and a struct sigaction.
#__process_reserve [*] -> [*]
word __process_reserve
end
immediate compile-only
__process_reserve

#__proc_scratch [*] -> [* | addr:ptr]
# The static 64-byte scratch memory (two pipes, a wait status, a struct
# sigaction) the process words pass to system calls.
:asm __proc_scratch [*] -> [* | addr:ptr:rax] {
    lea rax, [rel __tls_main]
    cmp qword [rel l2_tls_on], 0
    je .tls1
    mov rax, [gs:8]
.tls1:
    add rax, 208
}
;

# ---------------------------------------------------------------------------
#  The environment and process ids
# ---------------------------------------------------------------------------

#getpid [*] -> [* | pid:Pid]
# This program's process id.
word getpid syscall.getpid end

#getppid [*] -> [* | pid:Pid]
# The parent's process id.
word getppid syscall.getppid end

# ---------------------------------------------------------------------------
#  Raw process calls
# ---------------------------------------------------------------------------

#fork [*] -> [* | pid:Pid]
# 0 in the child, the child's pid in the parent, or a negative errno.
word fork syscall.fork end
must-use

#execve [*, path:ptr, argv:ptr | envp:ptr] -> [* | err:int]
# Replaces the program (path: a C string; argv, envp: NULL-terminated
# arrays of C strings); returns only on failure, with a negative errno.
word execve syscall.execve end
must-use

#waitpid [*, pid:Pid | options:int] -> [*, pid:Pid | status:int]
# Waits for a child (pid -1: any child; options WNOHANG or 0): its pid (or
# 0 with WNOHANG when none ended, or a negative errno) and its wait status.
word waitpid
    let pid opts in
        __proc_scratch 16 + 0 !
        -4
        while dup -4 == do
            drop pid __proc_scratch 16 + opts 0 syscall.wait4
        end
        __proc_scratch 16 + @ 4294967295 band
    end
end
must-use

#wifexited [* | status:int] -> [* | flag:flag]
# 1 when the child exited (rather than being ended by a signal).
word wifexited 127 band 0 == end

#wexitstatus [* | status:int] -> [* | code:int]
# The status the child passed to exit.
word wexitstatus 8 shr 255 band end

#wifsignaled [* | status:int] -> [* | flag:flag]
# 1 when a signal ended the child.
word wifsignaled 127 band dup 0 != swap 127 != and end

#wtermsig [* | status:int] -> [* | sig:int]
# The signal that ended the child.
word wtermsig 127 band end

#exit_code [* | status:int] -> [* | code:int]
# A wait status as a shell reports it: the exit status, or 128 plus the
# signal that ended the child.
word exit_code
    dup wifexited if wexitstatus else wtermsig 128 + end
end

#wait_code [* | pid:Pid] -> [* | code:int]
# Waits for the child and gives its exit code (a negative errno when the
# wait fails).
word wait_code
    0 waitpid swap dup 0 < if nip else drop exit_code end
end
must-use

#pidfd_open [* | pid:Pid] -> [* | fd:Fd]
# A descriptor for the child (close-on-exec): readable (POLLIN, EPOLLIN)
# once it has ended, so a poller can wait for it; a negative errno.
word pidfd_open 0 syscall.pidfd_open end
must-use

#pidfd_reap [* | pidfd:Fd] -> [* | code:int]
# Waits for the child of a pidfd to end (at once when it has) and gives
# its exit code; a negative errno.
word pidfd_reap
    tls TLS_SIGINFO +
    let fd info in
        3 fd info 4 0 syscall.waitid
        ?ret
        drop
        # si_code: 1 exited, else ended by the signal si_status
        info 8 + i32@ 1 == if info 24 + i32@ else info 24 + i32@ 128 + end
    end
end
must-use

# ---------------------------------------------------------------------------
#  Commands
# ---------------------------------------------------------------------------

#cmd_arg [*, cmd:ptr, addr:ptr | len:int] -> [* | cmd:ptr]
# Adds an argument.
word cmd_arg
    let cmd a n in
        cmd @ a n strbuf_append 0 strbuf_append_char drop
        cmd 8 + dup @ 1 + !
        cmd
    end
end

#cmd_new [*, prog_addr:ptr | prog_len:int] -> [* | own cmd:ptr]
# A command running the program (looked up in PATH when it has no '/');
# the name is also its argv[0].
word cmd_new
    72 halloc
    dup 72 memzero
    dup 64 strbuf_new !
    -rot cmd_arg
end
must-use

#__cmd_free_field [* | addr:ptr] -> [*]
# Frees the strbuf at the address, when there is one.
word __cmd_free_field
    @ dup if strbuf_free else drop end
end

#cmd_free [* | cmd:ptr] -> [*]
# Frees the command and its copies of the program name, the arguments
# and the other settings.
word cmd_free
    dup @ strbuf_free
    dup 16 + __cmd_free_field
    dup 32 + __cmd_free_field
    dup 40 + __cmd_free_field
    hfree
end

#__cmd_env_add [*, cmd:ptr, name_addr:ptr, name_len:int, value_addr:ptr, value_len:int | set:flag] -> [* | cmd:ptr]
# Adds an environment change: NAME=value when set is nonzero, else NAME.
word __cmd_env_add
    let cmd na nn va vn set in
        cmd 16 + @ 0 == if cmd 16 + 64 strbuf_new ! end
        cmd 16 + @ na nn strbuf_append
        set if 61 strbuf_append_char va vn strbuf_append end
        0 strbuf_append_char cmd 16 + swap !
        cmd 24 + 1 +!
        cmd
    end
end

#cmd_env [*, cmd:ptr, name_addr:ptr, name_len:int, value_addr:ptr | value_len:int] -> [* | cmd:ptr]
# Sets an environment variable for the command (its other variables are
# the program's).
word cmd_env 1 __cmd_env_add end

#cmd_unset_env [*, cmd:ptr, name_addr:ptr | name_len:int] -> [* | cmd:ptr]
# Removes an environment variable from the command's environment.
word cmd_unset_env 0 0 0 __cmd_env_add end

#__cmd_set_field [*, cmd:ptr, offset:int, addr:ptr | len:int] -> [* | cmd:ptr]
# Replaces the strbuf at cmd + offset with a NUL-terminated copy of the
# bytes.
word __cmd_set_field
    let cmd off a n in
        cmd off + __cmd_free_field
        n 1 + strbuf_new a n strbuf_append 0 strbuf_append_char
        dup 8 + dup @ 1 - !
        cmd off + swap !
        cmd
    end
end

#cmd_cwd [*, cmd:ptr, dir_addr:ptr | dir_len:int] -> [* | cmd:ptr]
# Runs the command in the directory (the child exits with 127 when it
# cannot change to it).
word cmd_cwd 32 -rot __cmd_set_field end

#cmd_stdin [*, cmd:ptr, addr:ptr | len:int] -> [* | cmd:ptr]
# Gives the command the bytes as its stdin (a copy, in an anonymous
# file), when no pipe is asked for its stdin.
word cmd_stdin 40 -rot __cmd_set_field end

#cmd_timeout [*, cmd:ptr | ms:int] -> [* | cmd:ptr]
# A time limit for cmd_run, cmd_output and cmd_capture: a command still
# running after ms milliseconds is killed (SIGKILL) and its code is -110
# (ETIMEDOUT).  0 means no limit.
word cmd_timeout
    0 max over 48 + swap !
end

#cmd_group [* | cmd:ptr] -> [* | cmd:ptr]
# Runs the command in a process group of its own (its pid is the group's
# id), so that a time limit, or kill_tree, ends the command's whole tree
# of processes and not only the command.
word cmd_group
    dup 56 + 1 !
end

#cmd_tied [* | cmd:ptr] -> [* | cmd:ptr]
# Ties the command's life to the program's: it is killed (SIGKILL) when
# the thread that starts it ends, however that ends (killed too).  Not the
# processes the command starts.
word cmd_tied dup 64 + 1 ! end

#_cmd_argv [* | cmd:ptr] -> [* | argv:ptr]
# A NULL-terminated array pointing to the command's strings (free it with
# hfree).
word _cmd_argv
    let cmd in
        cmd 8 + @ 1 + 8 * halloc
        cmd @ strbuf_data
        cmd 8 + @ for
            # [argv s]: store s, skip past its NUL
            2dup swap cmd 8 + @ r@ - 8 * + swap !
            dup strlen + 1 +
        end
        drop
        dup cmd 8 + @ 8 * + 0 !
    end
end

#__cmd_runnable? [* | cpath:ptr] -> [* | flag:flag]
# 1 when the C string names an executable regular file (not a directory).
word __cmd_runnable?
    dup 1 syscall.access 0 == if
        144 halloc let st in
            st syscall.stat 0 ==
            st 24 + @ 61440 band 32768 == and
            st hfree
        end
    else
        drop 0
    end
end

#which [*, name_addr:ptr | name_len:int] -> [*, own path_addr:ptr, path_len:int | ok:flag]
# Where the shell would find the program: the first directory of PATH
# (or /usr/local/bin:/usr/bin:/bin without one) holding an executable
# regular file of that name, as a new string (free it with str_free); ok
# is 1.  A name with a '/' is checked as it is.  When none is found, ok
# is 0 and addr and len are 0 (the current directory is searched only
# when PATH names it).
word which
    let prog n in
        n 0 == if 0 0 0 ret end
        prog n 47 index_of_byte 0 >= if
            n 1 + strbuf_new prog n strbuf_append 0 strbuf_append_char
            dup strbuf_data __cmd_runnable? if
                strbuf_detach 1 - 1
            else
                strbuf_free 0 0 0
            end
            ret
        end
        "PATH" getenv not if 2drop "/usr/local/bin:/usr/bin:/bin" end
        with dirs dn in
            begin
                dirs @ dn @ 58 index_of_byte dup 0 < if drop dn @ end
                let len in
                    64 strbuf_new
                    len 0 == if "." else dirs @ len end strbuf_append
                    47 strbuf_append_char prog n strbuf_append
                    0 strbuf_append_char
                    dup strbuf_data __cmd_runnable? if
                        strbuf_detach 1 - 1 ret
                    end
                    strbuf_free
                    len dn @ >= if 0 0 0 ret end
                    dirs dirs @ len + 1 + !
                    dn dn @ len - 1 - !
                end
            again
        end
    end
end

#_cmd_path [* | cmd:ptr] -> [* | path:ptr]
# The program to run, as a new C string (free it with hfree): the name
# itself when it has a '/', else what which finds; 0 when it finds none.
word _cmd_path
    @ strbuf_data dup strlen
    let prog n in
        prog n 47 index_of_byte 0 >= n 0 == or if
            n 1 + strbuf_new prog n strbuf_append strbuf_detach drop ret
        end
        prog n which if drop else 2drop 0 end
    end
end

#__cmd_name_len [* | cstr:ptr] -> [* | n:int]
# The length of the name in NAME=value (or of all of a C string without
# '=').
word __cmd_name_len
    dup dup strlen 61 index_of_byte dup 0 < if drop strlen else nip end
end

#__cmd_changed? [*, cmd:ptr, cstr:ptr | from:int] -> [* | flag:flag]
# 1 when an environment change, from index `from` on, names the variable
# of the C string cstr (NAME=value or NAME).
word __cmd_changed?
    let cmd e from in
        e __cmd_name_len
        cmd 16 + @ strbuf_data
        0
        cmd 24 + @ upto
            with k p found i in
                found @ 0 == i @ from >= and if
                    p @ __cmd_name_len k @ == if
                        p @ e k @ memeq if 1 found swap ! end
                    end
                end
                k @ p @ dup strlen + 1 + found @
            end
        end
        nip nip
    end
end

#_cmd_envp [* | cmd:ptr] -> [* | envp:ptr]
# The environment for the command: the program's, or with the changes a
# new NULL-terminated array (free it with hfree when it is not envp).
word _cmd_envp
    let cmd in
        cmd 24 + @ 0 == if envp ret end
        0 envp while dup @ do 8 + swap 1 + swap end drop
        cmd 24 + @ + 1 + cells halloc
        0
        with out n in
            # the program's variables no change names
            envp
            while dup @ do
                cmd over @ 0 __cmd_changed? not if
                    dup @ out @ n @ cells + swap ! n 1 +!
                end
                8 +
            end
            drop
            # the variables set (each the last change of its name)
            cmd 16 + @ strbuf_data
            cmd 24 + @ upto
                let p i in
                    p dup strlen 61 index_of_byte 0 >=
                    cmd p i 1 + __cmd_changed? not and if
                        out @ n @ cells + p ! n 1 +!
                    end
                    p dup strlen + 1 +
                end
            end
            drop
            out @ n @ cells + 0 !
            out @
        end
    end
end

#__cmd_stdin_fd [* | cmd:ptr] -> [*, fd:Fd | res:int]
# An anonymous file holding the command's stdin text, read from its
# start (fd -1 without a text) and 0, or -1 and a negative errno.
word __cmd_stdin_fd
    40 + @ dup 0 == if drop -1 0 ret end
    "l2-stdin" drop 1 syscall.memfd_create
    dup 0 < if nip -1 swap ret end
    let sb fd in
        fd sb strbuf_str write_all
        dup 0 < if fd syscall.close drop -1 swap ret end
        drop
        fd 0 0 syscall.lseek drop
        fd 0
    end
end

#_cmd_child [* | cmd:ptr] -> [*]
# In the child, before execve: no signal blocked, as execve keeps the
# mask (the program may have some blocked, evloop.sl's ev_signal does,
# and a command that knows nothing of it could not be ended by a SIGTERM);
# cmd_tied's wish.
word _cmd_child
    __proc_scratch dup 0 ! 2 swap 0 8 syscall.rt_sigprocmask drop      # SIG_SETMASK
    64 + @ dup if
        1 SIGKILL 0 0 0 syscall.prctl drop                              # PR_SET_PDEATHSIG
        # (the program ended before that)
        getppid != if 127 exit end
    else drop end
end

#_cmd_fork [* | cmd:ptr] -> [* | pid:Pid]
# fork for a command; a tied one's cell keeps this process's pid for
# _cmd_child.
word _cmd_fork 64 + dup @ if getpid ! else drop end fork end

#_cmd_fork3 [*, cmd:ptr, in_fd:Fd, out_fd:Fd | err_fd:Fd] -> [* | pid:Pid]
# Starts the command: in the child, in_fd, out_fd and err_fd (when not -1)
# become its stdin, stdout and stderr (the command's stdin text, when it
# has one, for an in_fd of -1).  The child's pid, or a negative errno.
word _cmd_fork3
    with cmd in_fd out_fd err_fd in
        -1 in_fd @ 0 < if
            drop cmd @ __cmd_stdin_fd
            dup 0 < if nip as Pid ret end
            drop dup in_fd swap !
        end
        cmd @ _cmd_path cmd @ _cmd_argv cmd @ _cmd_envp
        let own_in path argv env in
            cmd @ _cmd_fork
            dup 0 == if
                cmd @ 56 + @ if 0 0 syscall.setpgid drop end
                in_fd @ 0 >= if in_fd @ 0 syscall.dup2 drop end
                out_fd @ 0 >= if out_fd @ 1 syscall.dup2 drop end
                err_fd @ 0 >= if err_fd @ 2 syscall.dup2 drop end
                cmd @ 32 + @ if
                    cmd @ 32 + @ strbuf_data syscall.chdir 0 < if 127 exit end
                end
                cmd @ _cmd_child
                path 0 != if path argv env execve ignore end
                127 exit
            end
            cmd @ 56 + @ over 0 > and if dup dup syscall.setpgid drop end
            own_in 0 >= if own_in syscall.close drop end
            path hfree
            argv hfree
            env envp != if env hfree end
        end
    end
end

#_cmd_deadline [* | cmd:ptr] -> [* | deadline:int]
# When the command's time is up (monotonic_ns), 0 without a limit.
word _cmd_deadline
    48 + @ dup if 1000000 * monotonic_ns + end
end

#__cmd_kill [*, cmd:ptr | pid:Pid] -> [*]
# Kills the child with SIGKILL, and its whole process group when the
# command has one.
word __cmd_kill
    swap 56 + @ if dup 0 swap - 9 syscall.kill drop end
    9 syscall.kill drop
end

#__cmd_kill_wait [*, cmd:ptr | pid:Pid] -> [*]
# Kills the child (and its group) and collects it.
word __cmd_kill_wait
    dup >r __cmd_kill r> 0 waitpid ignore ignore
end

#__cmd_code [* | status:int] -> [* | code:int]
# An exit code for the wait status; the negative values (a time limit, an
# errno) stay.
word __cmd_code
    dup 0 >= if exit_code end
end

#__cmd_wait_status [*, cmd:ptr, pid:Pid | deadline:int] -> [* | status:int]
# Waits for the child: its wait status; past the deadline (when not 0) it
# is killed (with its group, when the command has one) and the status is
# -110; a negative errno when the wait fails.
word __cmd_wait_status
    let cmd pid dl in
        dl 0 == if pid 0 waitpid swap dup 0 < if nip else drop end ret end
        100000
        begin
            pid WNOHANG waitpid
            over pid == if nip nip ret end
            over 0 < if drop nip ret end
            2drop
            monotonic_ns dl >= if
                drop cmd pid __cmd_kill_wait -110 ret
            end
            dup sleep_ns 2 * 20000000 min
        again
    end
end

#__cmd_wait [*, cmd:ptr, pid:Pid | deadline:int] -> [* | code:int]
# __cmd_wait_status as an exit code.
word __cmd_wait __cmd_wait_status __cmd_code end

#__cmd_reap [*, cmd:ptr, pid:Pid, dl:int | res:int] -> [* | status:int]
# Ends a command whose output was read with the result res (_cmd_read):
# its wait status (as __cmd_wait_status gives it), or for a failed read
# (res negative) the command is killed and res is the status.
word __cmd_reap
    dup 0 < if
        >r drop __cmd_kill_wait r> ret
    end
    drop __cmd_wait_status
end

#_cmd_read [*, fd:Fd | deadline:int] -> [*, addr:ptr, len:int | res:int]
# Reads the descriptor to its end, or until the deadline (when not 0), as
# a new string.  res is 0 when the input ended (or the deadline passed),
# or the negative errno of a poll or a read that failed (what was read is
# kept); an interrupted call is retried.
word _cmd_read
    dup 0 == if drop fd_read_all ret end
    let fd dl in
        4096 strbuf_new
        8 alloc 0
        with sb pfd res in
            begin
                dl monotonic_ns - 1000000 / 1 +
                dup 1 < if drop break end
                pfd @ fd 1 32 shl bor !
                pfd @ 1 rot syscall.poll
                dup -4 == if drop continue end
                dup 0 < if res swap ! break end
                0 == if break end
                sb @ 4096 strbuf_reserve
                dup strbuf_data over strbuf_len + fd swap 4096 syscall.read
                dup -4 == if 2drop continue end
                dup 0 < if res swap ! drop break end
                dup 0 == if 2drop break end
                over 8 + swap over @ + ! drop
            again
            pfd @ 8 free
            sb @ strbuf_detach res @
        end
    end
end

#__cmd_fork [*, cmd:ptr, in_fd:Fd | out_fd:Fd] -> [* | pid:Pid]
# _cmd_fork3 keeping the program's stderr.
word __cmd_fork -1 _cmd_fork3 end

#cmd_spawn [* | cmd:ptr] -> [* | pid:Pid]
# Starts the command with the program's stdin and stdout: its pid (wait
# for it with wait_code), or a negative errno.
word cmd_spawn -1 -1 __cmd_fork end
must-use

#cmd_spawn_fds [*, cmd:ptr, in_fd:Fd, out_fd:Fd | err_fd:Fd] -> [* | pid:Pid]
# Starts the command with the descriptors as its stdin, stdout and stderr
# (-1 for the program's own; the command's stdin text, when it has one,
# for an in_fd of -1): its pid (wait for it with wait_code or waitpid),
# or a negative errno.  The descriptors stay open in the program.
word cmd_spawn_fds _cmd_fork3 end
must-use

#cmd_run [* | cmd:ptr] -> [* | code:int]
# Runs the command and waits for it: its exit code (-110 when its time
# limit ran out).
word cmd_run
    dup _cmd_deadline over
    cmd_spawn dup 0 < if nip nip ret end
    swap __cmd_wait
end

#cmd_wait_status [*, cmd:ptr | pid:Pid] -> [* | status:int]
# Waits for a command started with cmd_spawn_fds (or cmd_spawn) within its
# time limit (counted from now): the wait status (wifsignaled, wtermsig
# and wexitstatus read it); past the limit the command is killed, with its
# group when it has one (cmd_group), and the status is -110.  A negative
# errno when the wait fails.
word cmd_wait_status
    over _cmd_deadline __cmd_wait_status
end
must-use

#cmd_exec [* | cmd:ptr] -> [* | err:int]
# Replaces the program with the command, in its directory and with its
# environment (its stdin text and time limit are not used): returns only
# when it cannot, with a negative errno (-2 when the program is not
# found).
word cmd_exec
    let cmd in
        cmd 32 + @ if
            cmd 32 + @ strbuf_data syscall.chdir ?ret
            drop
        end
        cmd _cmd_path
        dup 0 == if drop -2 ret end
        cmd _cmd_argv cmd _cmd_envp
        let path argv env in
            path argv env execve
            path hfree argv hfree
            env envp != if env hfree end
        end
    end
end
must-use

#cmd_spawn_pipes [* | cmd:ptr] -> [*, pid:Pid, stdin_fd:Fd | stdout_fd:Fd]
# Starts the command with pipes as its stdin and stdout: write its input
# to stdin_fd (close it to end the input), read its output from stdout_fd,
# then close it and wait for pid.  On failure pid is a negative errno and
# the descriptors are -1.
word cmd_spawn_pipes
    open_pipe over 0 < if drop nip -1 -1 ret end
    open_pipe over 0 < if
        drop >r syscall.close drop syscall.close drop drop
        r> -1 -1 ret
    end
    let cmd in_r in_w out_r out_w in
        cmd in_r out_w __cmd_fork
        in_r syscall.close drop
        out_w syscall.close drop
        dup 0 < if
            in_w syscall.close drop
            out_r syscall.close drop
            -1 -1
        else
            in_w out_r
        end
    end
end
must-use

#cmd_output [* | cmd:ptr] -> [*, own addr:ptr, len:int | code:int]
# Runs the command with its stdout captured: the output as a new string
# (free it with str_free) and the exit code.  On failure the string is
# empty and the code a negative errno.
word cmd_output
    open_pipe over 0 < if
        drop nip 0 strbuf_new strbuf_detach rot ret
    end
    let cmd out_r out_w in
        cmd _cmd_deadline
        cmd -1 out_w __cmd_fork
        out_w syscall.close drop
        dup 0 < if
            nip
            out_r syscall.close drop
            0 strbuf_new strbuf_detach rot
        else
            let dl pid in
                out_r dl _cmd_read
                out_r syscall.close drop
                let a n res in a n cmd pid dl res __cmd_reap __cmd_code end
            end
        end
    end
end
must-use

#cmd_capture [* | cmd:ptr] -> [*, own out_addr:ptr, out_len:int, own err_addr:ptr, err_len:int | code:int]
# Runs the command with its stdout and its stderr captured: each as a new
# string (free them with str_free) and the exit code.  On failure both
# strings are empty and the code a negative errno.  The stderr goes to an
# anonymous file read back when the command ends, so a command writing much
# to both never blocks.
word cmd_capture
    "l2-stderr" drop 1 syscall.memfd_create
    dup 0 < if
        nip >r 0 strbuf_new strbuf_detach 0 strbuf_new strbuf_detach r> ret
    end
    open_pipe over 0 < if
        drop swap syscall.close drop nip
        >r 0 strbuf_new strbuf_detach 0 strbuf_new strbuf_detach r> ret
    end
    let cmd err out_r out_w in
        cmd _cmd_deadline
        cmd -1 out_w err _cmd_fork3
        out_w syscall.close drop
        dup 0 < if
            nip
            out_r syscall.close drop
            err syscall.close drop
            >r 0 strbuf_new strbuf_detach 0 strbuf_new strbuf_detach r> ret
        end
        swap
        let pid dl in
            pid out_r dl _cmd_read
            out_r syscall.close drop
            let a n res in a n cmd pid dl res __cmd_reap __cmd_code end
        end
        let pid a n code in
            err 0 0 syscall.lseek drop
            err fd_read_all
            err syscall.close drop
            # (an error reading it back is the result, unless there is one)
            let b m res in a n b m code dup 0 >= res 0 < and if drop res end end
        end
    end
end
must-use

#__shell_cmd [*, addr:ptr | len:int] -> [* | cmd:ptr]
# The command /bin/sh -c TEXT.
word __shell_cmd
    "/bin/sh" cmd_new "-c" cmd_arg -rot cmd_arg
end

#run_shell [*, cmd_addr:ptr | cmd_len:int] -> [* | code:int]
# Runs a shell command line (/bin/sh -c) and gives its exit code.
word run_shell
    __shell_cmd dup cmd_run swap cmd_free
end

#shell_output [*, cmd_addr:ptr | cmd_len:int] -> [*, own addr:ptr, len:int | code:int]
# Runs a shell command line with its stdout captured, as cmd_output.
word shell_output
    __shell_cmd dup cmd_output
    let cmd a n code in
        cmd cmd_free
        a n code
    end
end

# ---------------------------------------------------------------------------
#  Signals
# ---------------------------------------------------------------------------

#kill [*, pid:Pid | sig:int] -> [* | res:int]
# Sends a signal to a process: 0 or a negative errno.
word kill syscall.kill end
must-use

#process_cpu_ns [* | pid:Pid] -> [* | ns:int]
# The CPU time a process has used, in nanoseconds: its threads', not that of
# the processes it started.  What waits, or waits for its turn on a busy
# machine, uses none.  -1 for a process that is gone.
word process_cpu_ns
    16 halloc
    let pid ts in
        # (the kernel's clock id of another process's CPU time)
        -1 pid - 3 shl CLOCK_PROCESS_CPUTIME_ID bor ts syscall.clock_gettime
        0 < if -1 else ts @ 1000000000 * ts 8 + @ + end
        ts hfree
    end
end

#__proc_read [*, dir:ptr, dir_len:int, name:ptr | name_len:int] -> [*, addr:ptr | len:int]
# A file of a directory in /proc ("" when it is gone; a new string).
word __proc_read
    str_cat 2dup file_read not if 2drop 0 strbuf_new strbuf_detach end
    2swap str_free
end

#__proc_thread_busy [*, dir:ptr, dir_len:int | zombie:flag] -> [* | flag:flag]
# The thread with this directory in /proc runs, is ready to run or waits for
# the disk, or a process it started has such a thread.  ZOMBIE: one that ended
# counts too.
word __proc_thread_busy
    let dir dirn zombie in
        # (the state is the letter after the name, which may have any bytes)
        dir dirn "/stat" __proc_read
        let a n in
            a n ")" last_index_of
            let at in
                at 0 < at 2 + n >= or if 0 else a at 2 + + u8@ end
            end
            a n str_free
        end
        dup 'R' == over 'D' == or swap 'Z' == zombie and or if 1 ret end
        dir dirn "/children" __proc_read 2dup split_ws 0
        let a n pids busy in
            pids strlist_len for i in
                busy not if pids i strlist_get parse_int drop as Pid 0 __proc_busy busy! end
            end
            pids strlist_free a n str_free
            busy
        end
    end
end

#__proc_busy [*, pid:Pid | zombie:flag] -> [* | flag:flag]
# __proc_thread_busy for one of the process's threads.
word __proc_busy
    let pid zombie in
        32 strbuf_new "/proc/" strbuf_append pid as int strbuf_append_int "/task" strbuf_append strbuf_detach
        2dup listdir 0
        let dir dirn dl busy in
            dl 0 < if dir dirn str_free zombie ret end
            dl dl_len for i in
                busy not if
                    64 strbuf_new dir dirn strbuf_append "/" strbuf_append dl i dl_name strbuf_append strbuf_detach
                    let t tn in
                        t tn zombie dl dl_len 1 == and __proc_thread_busy busy!
                        t tn str_free
                    end
                end
            end
            dl dl_free dir dirn str_free
            busy
        end
    end
end

#process_waits? [* | pid:Pid] -> [* | flag:flag]
# The process waits, with all its threads and the processes it started: none
# runs, or would if the machine were less busy.  It is looked at three times
# within 20 ms (one that works waits for a moment now and then).
word process_waits?
    let pid in
        3 for i in
            i if 10 sleep_ms end
            pid 1 __proc_busy if 0 ret end
        end
        1
    end
end

const PROCESS_WAITS 5
const __PROCESS_LAST_MS 120000

#process_late [*, pid:Pid, cpu_ms:int | start_ns:int] -> [*, why:int | again_ms:int]
# Whether a process that may work CPU_MS milliseconds and began at START_NS
# (monotonic_ns) has had its time, on a machine as busy as it may be.  WHY: 1
# it worked so long, 2 PROCESS_WAITS times as long has passed and it waits
# (process_waits?), 3 a very long time has passed (two minutes at least), 0
# not yet: look again in AGAIN_MS.
word process_late
    let pid cpu start in
        cpu pid process_cpu_ns 1000000 / -
        monotonic_ns start - 1000000 /
        let work passed in
            work 0 <= if 1 0 ret end
            passed cpu PROCESS_WAITS * < if 0 work cpu PROCESS_WAITS * passed - min ret end
            passed cpu 10 * __PROCESS_LAST_MS max >= if 3 0 ret end
            pid process_waits? if 2 0 else 0 work 50 min end
        end
    end
end

#kill_tree [*, pid:Pid | sig:int] -> [* | res:int]
# Sends a signal to the process group whose id is pid (the pid of a
# command started with cmd_group): every process of its tree, unless some
# left the group.  0 or a negative errno.
word kill_tree swap 0 swap - swap kill end
must-use

#raise [* | sig:int] -> [* | res:int]
# Sends a signal to this process.
word raise getpid swap kill end

#__sig_restorer [*] -> [* | addr:ptr]
# The code a signal handler returns to: the rt_sigreturn system call.
:asm __sig_restorer {
    lea rax, [rel .restore]
    sub r12, 8
    mov [r12], rax
    jmp .done
.restore:
    mov rax, 15
    syscall
.done:
}
;

#__sig_action [*, sig:int | handler] -> [* | res:int]
# rt_sigaction with the handler (or SIG_DFL 0 / SIG_IGN 1), SA_RESTART,
# and nothing blocked.
word __sig_action 0 _sig_action_flags end

#_sig_action_flags [*, sig:int, handler | flags:int] -> [* | res:int]
# __sig_action with more flags (SA_ONSTACK).
word _sig_action_flags
    __proc_scratch 24 +
    let sig handler more act in
        act handler !
        act 8 + 67108864 268435456 bor more bor !
        act 16 + __sig_restorer !
        act 24 + 0 !
        sig act 0 8 syscall.rt_sigaction
    end
end

#signal_handle [*, sig:int | handler:ptr] -> [* | res:int]
# Runs handler, a C function pointer, when the signal arrives: an L2 word
# declared with `callback void NAME(int sig)`, passed as NAME.cb.
# Interrupted system calls are restarted.  0 or a negative errno.
word signal_handle __sig_action end
must-use

#signal_handle_onstack [*, sig:int | handler:ptr] -> [* | res:int]
# signal_handle, the handler run on the thread's alternate signal stack
# (signal_stack) when it has one: so it runs also when the signal is the
# native stack's overflow.
word signal_handle_onstack 134217728 _sig_action_flags end

#signal_stack [*] -> [* | res:int]
# Gives the calling thread an alternate signal stack of 64 KiB unless it
# has one (threads.sl's threads do; a crash handler's), for the handlers
# signal_handle_onstack installs.  0 or a negative errno.
word signal_stack
    __proc_scratch
    let ss in
        0 ss syscall.sigaltstack ?ret drop
        # (ss_flags: SS_DISABLE 2 when it has none)
        ss 8 + @ 2 band 0 == if 0 ret end
        0 65536 3 34 -1 0 mmap
        ?ret
        ss swap ! ss 8 + 0 ! ss 16 + 65536 !
        ss 0 syscall.sigaltstack
    end
end
must-use

#signal_ignore [* | sig:int] -> [* | res:int]
# Makes the process ignore the signal (SIG_IGN): 0 or a negative errno.
word signal_ignore 1 __sig_action end
must-use

#signal_default [* | sig:int] -> [* | res:int]
# Restores the default action.
word signal_default 0 __sig_action end

# ---------------------------------------------------------------------------
#  Quoting for the shell
# ---------------------------------------------------------------------------

#__shell_safe? [* | byte:byte] -> [* | flag:flag]
# 1 for a byte a shell word can hold unquoted: letters, digits and
# @ % + = : , . / - _
word __shell_safe?
    dup 48 >= over 57 <= and
    over 32 bor dup 97 >= swap 122 <= and or
    over 64 == or over 37 == or over 43 == or over 61 == or
    over 58 == or over 44 == or over 46 == or over 47 == or
    over 45 == or swap 95 == or
end

#strbuf_append_shell_quoted [*, sb:ptr, addr:ptr | len:int] -> [* | sb:ptr]
# Appends the string as one word for /bin/sh: as it is when every byte is
# safe unquoted (and it is not empty), else in single quotes, each ' as
# '\''.
word strbuf_append_shell_quoted
    let sb a n in
        n 0 > 1
        n upto a + u8@ __shell_safe? and end
        and if sb a n strbuf_append ret end
        sb 39 strbuf_append_char drop
        n upto
            a + u8@ dup 39 == if
                drop sb "'\\''" strbuf_append drop
            else
                sb swap strbuf_append_char drop
            end
        end
        sb 39 strbuf_append_char
    end
end

#shell_quote [*, addr:ptr | len:int] -> [*, own addr:ptr | len:int]
# The string as one word for /bin/sh (see strbuf_append_shell_quoted), a
# new string (free it with str_free).
word shell_quote
    dup 2 * 3 + strbuf_new -rot strbuf_append_shell_quoted strbuf_detach
end
