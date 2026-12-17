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
#   SIGINT on_int.cb signal_handle drop      # see `callback` in the README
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
# Command layout (16 bytes):
#   [cmd + 0]  the program name and the arguments (a strbuf, each string
#              NUL-terminated)
#   [cmd + 8]  their count

import stdlib.sl
import strbuf.sl
import fs.sl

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

#signal_name [* | sig] -> [*, addr | len]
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

# Scratch memory for system calls that write results to memory: two pipes
# (two 4-byte descriptors each), a wait status and a struct sigaction.
#__process_reserve [*] -> [*]
word __process_reserve
    "process_scratch: resb 64" ct-output-append-bss
end
immediate compile-only
__process_reserve

#__proc_scratch [*] -> [* | addr]
# The static 64-byte scratch memory (two pipes, a wait status, a struct
# sigaction) the process words pass to system calls.
:asm __proc_scratch {
    lea rax, [rel process_scratch]
    sub r12, 8
    mov [r12], rax
}
;

# ---------------------------------------------------------------------------
#  The environment and process ids
# ---------------------------------------------------------------------------

#env_lookup [*, env, name_addr | name_len] -> [*, addr, len | found]
# The value of a variable in env, a NULL-terminated array of "NAME=value"
# C strings; found is 0 (and addr len 0 0) when it is not there.
word env_lookup
    with e na nl in
        begin
            e @ @ dup 0 == if drop 0 0 0 ret end
            with s in
                # "NAME=value": the name, then '='
                s @ na @ nl @ memeq if
                    s @ nl @ + c@ 61 == if
                        s @ nl @ + 1 + dup strlen 1 ret
                    end
                end
            end
            e e @ 8 + !
        again
    end
end

#getenv [*, name_addr | name_len] -> [*, addr, len | found]
# The value of an environment variable of this program.
word getenv envp -rot env_lookup end

#getpid [*] -> [* | pid]
# This program's process id.
word getpid syscall.getpid end

#getppid [*] -> [* | pid]
# The parent's process id.
word getppid syscall.getppid end

# ---------------------------------------------------------------------------
#  Raw process calls
# ---------------------------------------------------------------------------

#fork [*] -> [* | pid]
# 0 in the child, the child's pid in the parent, or a negative errno.
word fork syscall.fork end

#execve [*, path, argv | envp] -> [* | err]
# Replaces the program (path: a C string; argv, envp: NULL-terminated
# arrays of C strings); returns only on failure, with a negative errno.
word execve syscall.execve end

#waitpid [*, pid | options] -> [*, pid | status]
# Waits for a child (pid -1: any child; options WNOHANG or 0): its pid (or
# 0 with WNOHANG when none ended, or a negative errno) and its wait status.
word waitpid
    with pid opts in
        __proc_scratch 16 + 0 !
        -4
        while dup -4 == do
            drop pid @ __proc_scratch 16 + opts @ 0 syscall.wait4
        end
        __proc_scratch 16 + @ 4294967295 band
    end
end

#wifexited [* | status] -> [* | flag]
# 1 when the child exited (rather than being ended by a signal).
word wifexited 127 band 0 == end

#wexitstatus [* | status] -> [* | code]
# The status the child passed to exit.
word wexitstatus 8 shr 255 band end

#wifsignaled [* | status] -> [* | flag]
# 1 when a signal ended the child.
word wifsignaled 127 band dup 0 != swap 127 != and end

#wtermsig [* | status] -> [* | sig]
# The signal that ended the child.
word wtermsig 127 band end

#exit_code [* | status] -> [* | code]
# A wait status as a shell reports it: the exit status, or 128 plus the
# signal that ended the child.
word exit_code
    dup wifexited if wexitstatus else wtermsig 128 + end
end

#wait_code [* | pid] -> [* | code]
# Waits for the child and gives its exit code (a negative errno when the
# wait fails).
word wait_code
    0 waitpid swap dup 0 < if nip else drop exit_code end
end

# ---------------------------------------------------------------------------
#  Commands
# ---------------------------------------------------------------------------

#cmd_arg [*, cmd, addr | len] -> [* | cmd]
# Adds an argument.
word cmd_arg
    with cmd a n in
        cmd @ @ a @ n @ strbuf_append 0 strbuf_append_char drop
        cmd @ 8 + dup @ 1 + !
        cmd @
    end
end

#cmd_new [*, prog_addr | prog_len] -> [* | cmd]
# A command running the program (looked up in PATH when it has no '/');
# the name is also its argv[0].
word cmd_new
    16 halloc
    dup 64 strbuf_new !
    dup 8 + 0 !
    -rot cmd_arg
end

#cmd_free [* | cmd] -> [*]
# Frees the command and its copies of the program name and arguments.
word cmd_free
    dup @ strbuf_free
    hfree
end

#__cmd_argv [* | cmd] -> [* | argv]
# A NULL-terminated array pointing to the command's strings (free it with
# hfree).
word __cmd_argv
    with cmd in
        cmd @ 8 + @ 1 + 8 * halloc
        cmd @ @ strbuf_data
        cmd @ 8 + @ for
            # [argv s]: store s, skip past its NUL
            2dup swap cmd @ 8 + @ r@ - 8 * + swap !
            dup strlen + 1 +
        end
        drop
        dup cmd @ 8 + @ 8 * + 0 !
    end
end

#__cmd_runnable? [* | cpath] -> [* | flag]
# 1 when the C string names an executable regular file (not a directory).
word __cmd_runnable?
    dup 1 syscall.access 0 == if
        144 halloc with st in
            st @ syscall.stat 0 ==
            st @ 24 + @ 61440 band 32768 == and
            st @ hfree
        end
    else
        drop 0
    end
end

#which [*, name_addr | name_len] -> [*, path_addr, path_len | ok]
# Where the shell would find the program: the first directory of PATH
# (or /usr/local/bin:/usr/bin:/bin without one) holding an executable
# regular file of that name, as a new string (free it with str_free); ok
# is 1.  A name with a '/' is checked as it is.  When none is found, ok
# is 0 and addr and len are 0 (the current directory is searched only
# when PATH names it).
word which
    with prog n in
        n @ 0 == if 0 0 0 ret end
        prog @ n @ 47 index_of_byte 0 >= if
            n @ 1 + strbuf_new prog @ n @ strbuf_append 0 strbuf_append_char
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
                with len in
                    64 strbuf_new
                    len @ 0 == if "." else dirs @ len @ end strbuf_append
                    47 strbuf_append_char prog @ n @ strbuf_append
                    0 strbuf_append_char
                    dup strbuf_data __cmd_runnable? if
                        strbuf_detach 1 - 1 ret
                    end
                    strbuf_free
                    len @ dn @ >= if 0 0 0 ret end
                    dirs dirs @ len @ + 1 + !
                    dn dn @ len @ - 1 - !
                end
            again
        end
    end
end

#__cmd_path [* | cmd] -> [* | path]
# The program to run, as a new C string (free it with hfree): the name
# itself when it has a '/', else what which finds; 0 when it finds none.
word __cmd_path
    @ strbuf_data dup strlen
    with prog n in
        prog @ n @ 47 index_of_byte 0 >= n @ 0 == or if
            n @ 1 + strbuf_new prog @ n @ strbuf_append strbuf_detach drop ret
        end
        prog @ n @ which if drop else 2drop 0 end
    end
end

#__cmd_fork3 [*, cmd, in_fd, out_fd | err_fd] -> [* | pid]
# Starts the command: in the child, in_fd, out_fd and err_fd (when not -1)
# become its stdin, stdout and stderr.  The child's pid, or a negative
# errno.
word __cmd_fork3
    with cmd in_fd out_fd err_fd in
        cmd @ __cmd_path cmd @ __cmd_argv
        with path argv in
            fork
            dup 0 == if
                in_fd @ 0 >= if in_fd @ 0 syscall.dup2 drop end
                out_fd @ 0 >= if out_fd @ 1 syscall.dup2 drop end
                err_fd @ 0 >= if err_fd @ 2 syscall.dup2 drop end
                path @ 0 != if path @ argv @ envp execve drop end
                127 exit
            end
            path @ hfree
            argv @ hfree
        end
    end
end

#__cmd_fork [*, cmd, in_fd | out_fd] -> [* | pid]
# __cmd_fork3 keeping the program's stderr.
word __cmd_fork -1 __cmd_fork3 end

#cmd_spawn [* | cmd] -> [* | pid]
# Starts the command with the program's stdin and stdout: its pid (wait
# for it with wait_code), or a negative errno.
word cmd_spawn -1 -1 __cmd_fork end

#cmd_run [* | cmd] -> [* | code]
# Runs the command and waits for it: its exit code.
word cmd_run
    cmd_spawn dup 0 < if ret end
    wait_code
end

#cmd_spawn_pipes [* | cmd] -> [*, pid, stdin_fd | stdout_fd]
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
    with cmd in_r in_w out_r out_w in
        cmd @ in_r @ out_w @ __cmd_fork
        in_r @ syscall.close drop
        out_w @ syscall.close drop
        dup 0 < if
            in_w @ syscall.close drop
            out_r @ syscall.close drop
            -1 -1
        else
            in_w @ out_r @
        end
    end
end

#cmd_output [* | cmd] -> [*, addr, len | code]
# Runs the command with its stdout captured: the output as a new string
# (free it with str_free) and the exit code.  On failure the string is
# empty and the code a negative errno.
word cmd_output
    open_pipe over 0 < if
        drop nip 0 strbuf_new strbuf_detach rot ret
    end
    with cmd out_r out_w in
        cmd @ -1 out_w @ __cmd_fork
        out_w @ syscall.close drop
        dup 0 < if
            out_r @ syscall.close drop
            0 strbuf_new strbuf_detach rot
        else
            out_r @ fd_read_all drop
            out_r @ syscall.close drop
            rot wait_code
        end
    end
end

#cmd_capture [* | cmd] -> [*, out_addr, out_len, err_addr, err_len | code]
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
    with cmd err out_r out_w in
        cmd @ -1 out_w @ err @ __cmd_fork3
        out_w @ syscall.close drop
        dup 0 < if
            out_r @ syscall.close drop
            err @ syscall.close drop
            >r 0 strbuf_new strbuf_detach 0 strbuf_new strbuf_detach r> ret
        end
        out_r @ fd_read_all drop
        out_r @ syscall.close drop
        2 pick wait_code
        with pid a n code in
            err @ 0 0 syscall.lseek drop
            err @ fd_read_all drop
            err @ syscall.close drop
            with b m in a @ n @ b @ m @ code @ end
        end
    end
end

#__shell_cmd [*, addr | len] -> [* | cmd]
# The command /bin/sh -c TEXT.
word __shell_cmd
    "/bin/sh" cmd_new "-c" cmd_arg -rot cmd_arg
end

#run_shell [*, cmd_addr | cmd_len] -> [* | code]
# Runs a shell command line (/bin/sh -c) and gives its exit code.
word run_shell
    __shell_cmd dup cmd_run swap cmd_free
end

#shell_output [*, cmd_addr | cmd_len] -> [*, addr, len | code]
# Runs a shell command line with its stdout captured, as cmd_output.
word shell_output
    __shell_cmd dup cmd_output
    with cmd a n code in
        cmd @ cmd_free
        a @ n @ code @
    end
end

# ---------------------------------------------------------------------------
#  Signals
# ---------------------------------------------------------------------------

#kill [*, pid | sig] -> [* | res]
# Sends a signal to a process: 0 or a negative errno.
word kill syscall.kill end

#raise [* | sig] -> [* | res]
# Sends a signal to this process.
word raise getpid swap kill end

#__sig_restorer [*] -> [* | addr]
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

#__sig_action [*, sig | handler] -> [* | res]
# rt_sigaction with the handler (or SIG_DFL 0 / SIG_IGN 1), SA_RESTART,
# and nothing blocked.
word __sig_action
    __proc_scratch 24 +
    with sig handler act in
        act @ handler @ !
        act @ 8 + 67108864 268435456 bor !
        act @ 16 + __sig_restorer !
        act @ 24 + 0 !
        sig @ act @ 0 8 syscall.rt_sigaction
    end
end

#signal_handle [*, sig | handler] -> [* | res]
# Runs handler, a C function pointer, when the signal arrives: an L2 word
# declared with `callback void NAME(int sig)`, passed as NAME.cb.
# Interrupted system calls are restarted.  0 or a negative errno.
word signal_handle __sig_action end

#signal_ignore [* | sig] -> [* | res]
# Makes the process ignore the signal (SIG_IGN): 0 or a negative errno.
word signal_ignore 1 __sig_action end

#signal_default [* | sig] -> [* | res]
# Restores the default action.
word signal_default 0 __sig_action end
