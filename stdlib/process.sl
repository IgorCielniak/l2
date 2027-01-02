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
#   SIGINT on_int.cb signal_handle ignore    # see docs/reference/c.md
#
# Exit codes are those a shell reports: the child's exit status, 128 plus
# the signal that ended it, 127 when the program could not be started, or
# an error's negative number when the fork or the wait failed.  The raw
# words (fork, execve, waitpid) leave an error of their own.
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
# sandbox.sl runs a command locked in.
#
# Command layout (96 bytes):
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
#   [cmd + 64] nonzero to end with the program (cmd_tied)
#   [cmd + 72] the word that starts it (_cmd_start_by), 0 for fork and execve
#   [cmd + 80] what that word works with
#   [cmd + 88] why it could not be started (a strbuf), or 0

import stdlib.sl
import strbuf.sl
import fs.sl
import time.sl
import arr.sl
import lang/is.sl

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

# The part is in the text at i.
[*, text:ptr, len:int, i:int, part:ptr | part_len:int] -> [* | bool]
word __said_at?
    let t n i p m in
        i m + n > if 0 ret end
        m for k in t i + k + u8@ p k + u8@ != if 0 ret end end
        1
    end
end

# How long the name of the crash is that the text starts with (0: none).
[*, text:ptr | len:int] -> [* | n:int]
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

# Of what a program built with --crash-handler says when it crashes, what
# happened and in which word: "segmentation fault in word get" of "error:
# segmentation fault in word get at a.sl:4: reading address 8 (a null
# pointer?)" and the lines after it.  Of another text its first line, without
# "error: ".  A part of the text itself, no copy.
[*, said:ptr | len:int] -> [*, addr:ptr | n:int]
word crash_brief
    let t n in
        t n 0 "error: " __said_at? if 7 t+! -7 n+! end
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

# The name of a Linux signal ("SIGTERM" for 15), or "" for a number that
# names none.
[* | sig:int] -> [*, addr:ptr | len:int]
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

# The signal with that name, "SIGTERM" or "term", or that number: 0 when
# there is none.
[*, addr:ptr | len:int] -> [* | sig:int]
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
[*] -> [*]
word __process_reserve
end
immediate compile-only
__process_reserve

# The static 64-byte scratch memory (two pipes, a wait status, a struct
# sigaction) the process words pass to system calls.
[*] -> [* | addr:ptr:rax]
:asm __proc_scratch {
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

# This program's process id.
[*] -> [* | pid:Pid]
word getpid syscall.getpid end

# The parent's process id.
[*] -> [* | pid:Pid]
word getppid syscall.getppid end

# ---------------------------------------------------------------------------
#  Raw process calls
# ---------------------------------------------------------------------------

# 0 in the child, the child's pid in the parent.  The child has only the thread that
# called this one: the heap can be used in it, but a mutex another thread held stays
# locked there.
[*] -> [*, pid:Pid | err:Err]
word fork _hma_hold syscall.fork swap _hma_release checked end

# Replaces the program (path: a C string; argv, envp: NULL-terminated
# arrays of C strings); returns only on failure.
[*, path:ptr, argv:ptr | envp:ptr] -> [* | err:Err]
word execve syscall.execve end

# Waits for a child (pid -1: any child; options WNOHANG or 0): its pid (or
# 0 with WNOHANG when none ended) and its wait status.
[*, pid:Pid | options:int] -> [*, pid:Pid, status:int | err:Err]
word waitpid
    let pid opts in
        __proc_scratch 16 + 0 !
        -4
        while dup -4 == do
            drop pid __proc_scratch 16 + opts 0 syscall.wait4
        end
        checked __proc_scratch 16 + @ 4294967295 band swap
    end
end

# 1 when the child exited (rather than being ended by a signal).
[* | status:int] -> [* | bool]
word wifexited 127 band 0 == end

# The status the child passed to exit.
[* | status:int] -> [* | code:int]
word wexitstatus 8 shr 255 band end

# 1 when a signal ended the child.
[* | status:int] -> [* | bool]
word wifsignaled 127 band dup 0 != swap 127 != and end

# The signal that ended the child.
[* | status:int] -> [* | sig:int]
word wtermsig 127 band end

# A wait status as a shell reports it: the exit status, or 128 plus the
# signal that ended the child.
[* | status:int] -> [* | code:int]
word exit_code
    dup wifexited if wexitstatus else wtermsig 128 + end
end

# Waits for the child and gives its exit code (an error's negative
# number when the wait fails).
[* | pid:Pid] -> [* | code:int]
word wait_code
    0 waitpid dup if nip nip as int else drop nip exit_code end
end
must-use

# A descriptor for the child (close-on-exec): readable (POLLIN, EPOLLIN)
# once it has ended, so a poller can wait for it.
[* | pid:Pid] -> [*, fd:Fd | err:Err]
word pidfd_open 0 syscall.pidfd_open checked end

# Waits for the child of a pidfd to end (at once when it has) and gives
# its exit code (an error's negative number when that fails).
[* | pidfd:Fd] -> [* | code:int]
word pidfd_reap
    tls TLS_SIGINFO +
    let fd info in
        -4 while dup -4 == do drop 3 fd info 4 0 syscall.waitid end
        dup 0 < if ret end drop
        # si_code: 1 exited, else ended by the signal si_status
        info 8 + i32@ 1 == if info 24 + i32@ else info 24 + i32@ 128 + end
    end
end
must-use

# ---------------------------------------------------------------------------
#  Commands
# ---------------------------------------------------------------------------

# Adds an argument.
[*, cmd:ptr, addr:ptr | len:int] -> [* | cmd:ptr]
word cmd_arg
    let cmd a n in
        cmd @ a n strbuf_append 0 strbuf_append_char drop
        cmd 8 + dup @ 1 + !
        cmd
    end
end

# A command running the program (looked up in PATH when it has no '/');
# the name is also its argv[0].
[*, prog_addr:ptr | prog_len:int] -> [* | own cmd:ptr]
word cmd_new
    96 halloc
    dup 96 memzero
    dup 64 strbuf_new !
    -rot cmd_arg
end
must-use

# Frees the strbuf at the address, when there is one.
[* | addr:ptr] -> [*]
word __cmd_free_field
    @ dup if strbuf_free else drop end
end

# Frees the command and its copies of the program name, the arguments
# and the other settings.
[* | own cmd:ptr] -> [*]
word cmd_free
    dup @ strbuf_free
    dup 16 + __cmd_free_field
    dup 32 + __cmd_free_field
    dup 40 + __cmd_free_field
    dup 88 + __cmd_free_field
    hfree
end

# Adds an environment change: NAME=value when set is nonzero, else NAME.
[*, cmd:ptr, name_addr:ptr, name_len:int, value_addr:ptr, value_len:int | set:bool] -> [* | cmd:ptr]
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

# Sets an environment variable for the command (its other variables are
# the program's).
[*, cmd:ptr, name_addr:ptr, name_len:int, value_addr:ptr | value_len:int] -> [* | cmd:ptr]
word cmd_env 1 __cmd_env_add end

# Removes an environment variable from the command's environment.
[*, cmd:ptr, name_addr:ptr | name_len:int] -> [* | cmd:ptr]
word cmd_unset_env 0 0 0 __cmd_env_add end

# Replaces the strbuf at cmd + offset with a NUL-terminated copy of the
# bytes.
[*, cmd:ptr, offset:int, addr:ptr | len:int] -> [* | cmd:ptr]
word __cmd_set_field
    let cmd off a n in
        cmd off + __cmd_free_field
        n 1 + strbuf_new a n strbuf_append 0 strbuf_append_char
        dup 8 + dup @ 1 - !
        cmd off + swap !
        cmd
    end
end

# Runs the command in the directory (the child exits with 127 when it
# cannot change to it).
[*, cmd:ptr, dir_addr:ptr | dir_len:int] -> [* | cmd:ptr]
word cmd_cwd 32 -rot __cmd_set_field end

# Gives the command the bytes as its stdin (a copy, in an anonymous
# file), when no pipe is asked for its stdin.
[*, cmd:ptr, addr:ptr | len:int] -> [* | cmd:ptr]
word cmd_stdin 40 -rot __cmd_set_field end

# A time limit for cmd_run, cmd_output and cmd_capture: a command still
# running after ms milliseconds is killed (SIGKILL) and its code is -110
# (ETIMEDOUT).  0 means no limit.
[*, cmd:ptr | ms:int] -> [* | cmd:ptr]
word cmd_timeout
    0 max over 48 + swap !
end

# Runs the command in a process group of its own (its pid is the group's
# id), so that a time limit, or kill_tree, ends the command's whole tree
# of processes and not only the command.
[* | cmd:ptr] -> [* | cmd:ptr]
word cmd_group
    dup 56 + 1 !
end

# Ties the command's life to the program's: it is killed (SIGKILL) when
# the thread that starts it ends, however that ends (killed too).  Not the
# processes the command starts.
[* | cmd:ptr] -> [* | cmd:ptr]
word cmd_tied dup 64 + 1 ! end

# Has the command started by a word of its own instead of fork and execve,
# with the descriptors that become its stdin, stdout and stderr (-1: the
# program's); it leaves a pid to wait for, and an error.  data is
# for that word (_cmd_start_data).
[*, cmd:ptr, start:ptr(ptr Fd Fd Fd -> Pid Err) | data:ptr] -> [* | cmd:ptr]
word _cmd_start_by
    let cmd start data in
        cmd 72 + start ! cmd 80 + data !
        cmd
    end
end

[* | cmd:ptr] -> [* | bool]
word _cmd_start_own? 72 + @ 0 != end

[* | cmd:ptr] -> [* | data:ptr]
word _cmd_start_data 80 + @ end

# Notes why the command could not be started ("" when it could).
[*, cmd:ptr, addr:ptr | len:int] -> [*]
word _cmd_error! 88 -rot __cmd_set_field drop end

# Why the last start of the command failed, in words, when more is known
# than the errno (a command of sandbox.sl), else "".  It is there until
# the next start or cmd_free.
[* | cmd:ptr] -> [*, addr:ptr in cmd | len:int]
word cmd_error
    88 + @ dup if strbuf_str else drop "" end
end

# A NULL-terminated array pointing to the command's strings (free it with
# hfree).
[* | cmd:ptr] -> [* | argv:ptr]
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

# 1 when the C string names an executable regular file (not a directory).
[* | cpath:ptr] -> [* | bool]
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

# Where the shell would find the program: the first directory of PATH
# (or /usr/local/bin:/usr/bin:/bin without one) holding an executable
# regular file of that name, as a new string (free it with str_free); ok
# is 1.  A name with a '/' is checked as it is.  When none is found, ok
# is 0 and addr and len are 0 (the current directory is searched only
# when PATH names it).
[*, name_addr:ptr | name_len:int] -> [*, own path_addr:ptr, path_len:int | ok:bool]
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
        let dirs dn in
            begin
                dirs dn 58 index_of_byte dup 0 < if drop dn end
                let len in
                    64 strbuf_new
                    len 0 == if "." else dirs len end strbuf_append
                    47 strbuf_append_char prog n strbuf_append
                    0 strbuf_append_char
                    dup strbuf_data __cmd_runnable? if
                        strbuf_detach 1 - 1 ret
                    end
                    strbuf_free
                    len dn >= if 0 0 0 ret end
                    len 1 + dirs+!
                    dn len - 1 - dn!
                end
            again
        end
    end
end

# The program to run, as a new C string (free it with hfree): the name
# itself when it has a '/', else what which finds; 0 when it finds none.
[* | cmd:ptr] -> [* | path:ptr]
word _cmd_path
    @ strbuf_data dup strlen
    let prog n in
        prog n 47 index_of_byte 0 >= n 0 == or if
            n 1 + strbuf_new prog n strbuf_append strbuf_detach drop ret
        end
        prog n which if drop else 2drop 0 end
    end
end

# The length of the name in NAME=value (or of all of a C string without
# '=').
[* | cstr:ptr] -> [* | n:int]
word __cmd_name_len
    dup dup strlen 61 index_of_byte dup 0 < if drop strlen else nip end
end

# 1 when an environment change, from index `from` on, names the variable
# of the C string cstr (NAME=value or NAME).
[*, cmd:ptr, cstr:ptr | from:int] -> [* | bool]
word __cmd_changed?
    let cmd e from in
        e __cmd_name_len
        cmd 16 + @ strbuf_data
        0
        cmd 24 + @ for j in
            j let k p found i in
                found 0 == i from >= and if
                    p __cmd_name_len k == if
                        p e k memeq if 1 found! end
                    end
                end
                k p dup strlen + 1 + found
            end
        end
        nip nip
    end
end

# The environment base (a NULL-terminated array) for the command: base
# itself, or with the command's changes a new array (free it with hfree).
[*, cmd:ptr | base:ptr] -> [* | envp:ptr]
word _cmd_envp_from
    let cmd base in
        cmd 24 + @ 0 == if base ret end
        0 base while dup @ do 8 + swap 1 + swap end drop
        cmd 24 + @ + 1 + cells halloc
        0
        let out n in
            # the variables of base no change names
            base
            while dup @ do
                cmd over @ 0 __cmd_changed? not if
                    dup @ out n cells + swap ! 1 n+!
                end
                8 +
            end
            drop
            # the variables set (each the last change of its name)
            cmd 16 + @ strbuf_data
            cmd 24 + @ for j in
                j let p i in
                    p dup strlen 61 index_of_byte 0 >=
                    cmd p i 1 + __cmd_changed? not and if
                        out n cells + p ! 1 n+!
                    end
                    p dup strlen + 1 +
                end
            end
            drop
            out n cells + 0 !
            out
        end
    end
end

# The environment for the command: the program's, or with the changes a
# new array (free it with hfree when it is not envp).
[* | cmd:ptr] -> [* | envp:ptr]
word _cmd_envp envp _cmd_envp_from end

# An anonymous file holding the command's stdin text, read from its
# start (fd -1 without a text).
[* | cmd:ptr] -> [*, fd:Fd | err:Err]
word __cmd_stdin_fd
    40 + @ dup 0 == if drop -1 as Fd 0 ret end
    "l2-stdin" drop 1 syscall.memfd_create checked ?ret as Fd
    let sb fd in
        fd sb strbuf_str write_all
        dup if fd close ignore fail-ret end drop
        fd 0 0 syscall.lseek dup 0 < if fd close ignore as Err fail-ret end drop
        fd 0
    end
end

# In the child, before execve: no signal blocked, as execve keeps the
# mask (the program may have some blocked, evloop.sl's ev_signal does,
# and a command that knows nothing of it could not be ended by a SIGTERM);
# cmd_tied's wish.
[* | cmd:ptr] -> [*]
word _cmd_child
    __proc_scratch dup 0 ! 2 swap 0 8 syscall.rt_sigprocmask drop      # SIG_SETMASK
    64 + @ dup if
        1 SIGKILL 0 0 0 syscall.prctl drop                              # PR_SET_PDEATHSIG
        # (the program ended before that)
        getppid != if _cmd_child_over end
    else drop end
end

# A child that runs the word at child with rec and never returns from it, in this
# process's memory: this thread stands until the child has run another program or ended,
# so nothing is copied, however much memory there is.  (Its stacks go on below what is in
# use of this thread's; no handler of a signal runs in it: clone3 with CLONE_VM,
# CLONE_VFORK and CLONE_CLEAR_SIGHAND.)
[*, child:ptr:rdx | rec:ptr:rsi] -> [* | pid:int|Err:rax]
:asm __clone_child {
    sub rsp, 64                 ; struct clone_args
    mov rax, 0x100004100
    mov [rsp], rax
    xor eax, eax
    mov [rsp + 8], rax
    mov [rsp + 16], rax
    mov [rsp + 24], rax
    mov qword [rsp + 32], 17    ; SIGCHLD
    mov [rsp + 40], rax
    mov [rsp + 48], rax
    mov [rsp + 56], rax
    mov r8, rsi
    mov r9, rdx
    mov rdi, rsp
    mov esi, 64
    mov eax, 435                ; clone3
    syscall
    test rax, rax
    jnz .parent
    sub rsp, 192
    and rsp, -16
    lea rax, [r12 - 136]        ; (its own stacks from here on, not pushes on this thread's)
    mov [rax], r8
    lea rcx, [r13 - 128]
    mov r12, rax
    mov r13, rcx
    call r9
    mov edi, 127
    mov eax, 231                ; exit_group
    syscall
.parent:
    add rsp, 64
}
;

# The child of a command, not a program yet, ends (at once: what `exit` may do is its
# parent's).
[*] -> [*]
word _cmd_child_over 127 syscall.exit_group drop end

# Whether the memory is this program's (at compile time it is the compiler's).
[*] -> [* | bool]
word __own_memory? CT not end

# A child for a command that runs the word at child with rec, which starts the program;
# a tied command's cell keeps this process's pid for _cmd_child.
[*, cmd:ptr, child:ptr(ptr -> ) | rec:ptr] -> [*, pid:Pid | err:Err]
word _cmd_fork
    let cmd child rec in
        cmd 64 + @ if cmd 64 + getpid ! end
        __own_memory? if
            child rec __clone_child let pid in
                # (kernels before 5.5 have no such call, and some containers)
                pid is? [-38 | -22 | -1] not if pid as Pid checked ret end
            end
        end
        fork ?ret
        dup 0 == if rec child __cmd_child_run _cmd_child_over end
        0
    end
end
[*, rec:ptr | child:ptr(ptr -> )] -> [*]
word __cmd_child_run call end

# The command started by its own word (_cmd_start_by).
[*, cmd:ptr, in_fd:Fd, out_fd:Fd, err_fd:Fd | start:ptr(ptr Fd Fd Fd -> Pid Err)] -> [*, pid:Pid | err:Err]
word __cmd_start_with call end

# A descriptor that will be the child's stdin, stdout or stderr (-1: none): one that is itself
# 0, 1 or 2, as a program without a stdin gets them for its pipes, gives way to another, so
# that none is overwritten before its turn and each is there after execve.  Negative,
# and not -1, when there is no other.
[* | fd:Fd] -> [* | fd:int]
word _cmd_fd_aside
    as int dup 0 < over 2 > or if ret end
    1030 3 syscall.fcntl                        # F_DUPFD_CLOEXEC
    # (-9, EBADF: the program has none to give)
    dup -9 == if drop -1 end
end

# _cmd_fork3's child: rec has the command, its path, arguments and environment and the
# three descriptors.
[* | rec:ptr] -> [*]
word __cmd_child_start
    let rec in
        rec @ 56 + @ if 0 0 syscall.setpgid drop end
        # (all aside before the first one takes its place)
        3 for i in rec i 4 + rec i 4 + cell@ as Fd _cmd_fd_aside cell! end
        3 for i in
            rec i 4 + cell@ dup -1 != if i syscall.dup2 0 < if _cmd_child_over end else drop end
        end
        rec @ 32 + @ dup if
            strbuf_data syscall.chdir 0 < if _cmd_child_over end
        else drop end
        rec @ _cmd_child
        rec 8 + @ if rec 8 + @ rec 16 + @ rec 24 + @ execve ignore end
        _cmd_child_over
    end
end

# Starts the command: in the child, in_fd, out_fd and err_fd (when not -1)
# become its stdin, stdout and stderr (the command's stdin text, when it
# has one, for an in_fd of -1).  It leaves the child's pid.
[*, cmd:ptr, in_fd:Fd, out_fd:Fd | err_fd:Fd] -> [*, pid:Pid | err:Err]
word _cmd_fork3
    let cmd in_fd out_fd err_fd in
        -1 as Fd in_fd 0 < if
            drop cmd __cmd_stdin_fd ?ret
            dup in_fd!
        end
        cmd _cmd_start_own? if
            cmd in_fd out_fd err_fd cmd 72 + @ __cmd_start_with
            rot dup 0 >= if close ignore else drop end
            ret
        end
        cmd _cmd_path cmd _cmd_argv cmd _cmd_envp 56 halloc
        let own_in path argv env rec in
            rec cmd ! rec 8 + path ! rec 16 + argv ! rec 24 + env !
            rec 32 + in_fd ! rec 40 + out_fd ! rec 48 + err_fd !
            cmd &__cmd_child_start rec _cmd_fork let err in
            rec hfree
            cmd 56 + @ over 0 > and if dup dup syscall.setpgid drop end
            own_in 0 >= if own_in close ignore end
            path hfree
            argv hfree
            env envp != if env hfree end
            err end
        end
    end
end

# When the command's time is up (monotonic_ns), 0 without a limit.
[* | cmd:ptr] -> [* | deadline:int]
word _cmd_deadline
    48 + @ dup if 1000000 * monotonic_ns + end
end

# Kills the child with SIGKILL, and its whole process group when the
# command has one.
[*, cmd:ptr | pid:Pid] -> [*]
word __cmd_kill
    swap 56 + @ if dup 0 swap - 9 syscall.kill drop end
    9 syscall.kill drop
end

# Kills the child (and its group) and collects it.
[*, cmd:ptr | pid:Pid] -> [*]
word __cmd_kill_wait
    dup >r __cmd_kill r> 0 waitpid ignore 2drop
end

# An exit code for the wait status; the negative values (a time limit, an
# errno) stay.
[* | status:int] -> [* | code:int]
word __cmd_code
    dup 0 >= if exit_code end
end

# Waits for the child: its wait status; past the deadline (when not 0) it
# is killed (with its group, when the command has one) and the status is
# -110; an error's negative number when the wait fails.
[*, cmd:ptr, pid:Pid | deadline:int] -> [* | status:int]
word __cmd_wait_status
    let cmd pid dl in
        dl 0 == if pid 0 waitpid dup if nip else drop end nip as int ret end
        100000
        begin
            pid WNOHANG waitpid
            let got status err in
                err if drop err as int ret end
                got if drop status ret end
            end
            monotonic_ns dl >= if
                drop cmd pid __cmd_kill_wait -110 ret
            end
            dup sleep_ns 2 * 20000000 min
        again
    end
end

# __cmd_wait_status as an exit code.
[*, cmd:ptr, pid:Pid | deadline:int] -> [* | code:int]
word __cmd_wait __cmd_wait_status __cmd_code end

# Ends a command whose output was read with the error err (_cmd_read):
# its wait status (as __cmd_wait_status gives it), or for a failed read
# the command is killed and err is the status.
[*, cmd:ptr, pid:Pid, dl:int | err:Err] -> [* | status:int]
word __cmd_reap
    dup if
        as int >r drop __cmd_kill_wait r> ret
    end
    drop __cmd_wait_status
end

# Reads the descriptor to its end, or until the deadline (when not 0), as
# a new string: what was read before an error, too.
[*, fd:Fd | deadline:int] -> [*, addr:ptr, len:int | err:Err]
word _cmd_read
    dup 0 == if drop fd_read_all ret end
    let fd dl in
        4096 strbuf_new
        8 blk_alloc 0 as Err
        let sb pfd res in
            begin
                dl monotonic_ns - 1000000 / 1 +
                dup 1 < if drop break end
                pfd fd 1 32 shl bor !
                pfd 1 rot syscall.poll
                dup -4 == if drop continue end
                dup 0 < if as Err res! break end
                0 == if break end
                # (as much as there is already, and a pipe has 64 KB)
                sb strbuf_len 4096 max 65536 min let room in
                sb room strbuf_reserve
                dup strbuf_data over strbuf_len + fd swap room syscall.read
                end
                dup -4 == if 2drop continue end
                dup 0 < if as Err res! drop break end
                dup 0 == if 2drop break end
                over 8 + swap over @ + ! drop
            again
            pfd 8 blk_free
            sb strbuf_detach res
        end
    end
end

# _cmd_fork3 keeping the program's stderr.
[*, cmd:ptr, in_fd:Fd | out_fd:Fd] -> [*, pid:Pid | err:Err]
word __cmd_fork -1 _cmd_fork3 end

# Starts the command with the program's stdin and stdout: its pid (wait
# for it with wait_code).
[* | cmd:ptr] -> [*, pid:Pid | err:Err]
word cmd_spawn -1 -1 __cmd_fork end

# Starts the command with the descriptors as its stdin, stdout and stderr
# (-1 for the program's own; the command's stdin text, when it has one,
# for an in_fd of -1): its pid (wait for it with wait_code or waitpid).
# The descriptors stay open in the program.
[*, cmd:ptr, in_fd:Fd, out_fd:Fd | err_fd:Fd] -> [*, pid:Pid | err:Err]
word cmd_spawn_fds _cmd_fork3 end

# Runs the command and waits for it: its exit code; below 0 when it has none
# (-110 when its time limit ran out, else the error that kept it from
# starting).
[* | cmd:ptr] -> [* | code:int]
word cmd_run
    dup _cmd_deadline over
    cmd_spawn dup if nip nip nip as int ret end drop
    swap __cmd_wait
end

# Waits for a command started with cmd_spawn_fds (or cmd_spawn) within its
# time limit (counted from now): the wait status (wifsignaled, wtermsig
# and wexitstatus read it); past the limit the command is killed, with its
# group when it has one (cmd_group), and the status is -110.  A negative
# errno when the wait fails.
[*, cmd:ptr | pid:Pid] -> [* | status:int]
word cmd_wait_status
    over _cmd_deadline __cmd_wait_status
end
must-use

# Replaces the program with the command, in its directory and with its
# environment (its stdin text and time limit are not used): returns only
# when it cannot (-2 when the program is not found, -22 for a command in a
# sandbox).
[* | cmd:ptr] -> [* | err:Err]
word cmd_exec
    let cmd in
        cmd _cmd_start_own? if -22 fail-ret end
        cmd 32 + @ if
            cmd 32 + @ strbuf_data syscall.chdir ?ret
        end
        cmd _cmd_path
        dup 0 == if -2 fail-ret end
        cmd _cmd_argv cmd _cmd_envp
        let path argv env in
            path argv env execve
            path hfree argv hfree
            env envp != if env hfree end
        end
    end
end

# Starts the command with pipes as its stdin and stdout: write its input
# to stdin_fd (close it to end the input), read its output from stdout_fd,
# then close it and wait for pid.
[* | cmd:ptr] -> [*, pid:Pid, stdin_fd:Fd, stdout_fd:Fd | err:Err]
word cmd_spawn_pipes
    open_pipe ?ret
    open_pipe dup if nip nip -rot close ignore close ignore fail-ret end drop
    let cmd in_r in_w out_r out_w in
        cmd in_r out_w __cmd_fork
        in_r close ignore
        out_w close ignore
        dup if in_w close ignore out_r close ignore fail-ret end drop
        in_w out_r 0
    end
end

# Runs the command with its stdout captured: the output as a new string
# (free it with str_free) and the exit code, as cmd_run's: below 0 when it
# has none (the string is empty then, or what there was of the output).
[* | cmd:ptr] -> [*, own addr:ptr, len:int | code:int]
word cmd_output
    open_pipe dup if
        as int let cmd r w code in 0 strbuf_new strbuf_detach code ret end
    end drop
    let cmd out_r out_w in
        cmd _cmd_deadline
        cmd -1 out_w __cmd_fork
        out_w close ignore
        let dl pid err in
            err if
                out_r close ignore
                0 strbuf_new strbuf_detach err as int ret
            end
            out_r dl _cmd_read
            out_r close ignore
            let a n res in a n cmd pid dl res __cmd_reap __cmd_code end
        end
    end
end
must-use

# Runs the command with its stdout and its stderr captured: each as a new
# string (free them with str_free) and the exit code, as cmd_output's.  The
# stderr goes to an anonymous file read back when the command ends, so a
# command writing much to both never blocks.
[* | cmd:ptr] -> [*, own out_addr:ptr, out_len:int, own err_addr:ptr, err_len:int | code:int]
word cmd_capture
    "l2-stderr" drop 1 syscall.memfd_create
    dup 0 < if
        nip >r 0 strbuf_new strbuf_detach 0 strbuf_new strbuf_detach r> ret
    end
    open_pipe dup if
        as int nip nip swap syscall.close drop nip
        >r 0 strbuf_new strbuf_detach 0 strbuf_new strbuf_detach r> ret
    end drop
    let cmd err out_r out_w in
        cmd _cmd_deadline
        cmd -1 out_w err as Fd _cmd_fork3
        out_w close ignore
        let dl pid why in
            why if
                out_r close ignore
                err syscall.close drop
                0 strbuf_new strbuf_detach 0 strbuf_new strbuf_detach why as int ret
            end
            pid out_r dl _cmd_read
            out_r close ignore
            let a n res in a n cmd pid dl res __cmd_reap __cmd_code end
        end
        let pid a n code in
            err 0 0 syscall.lseek drop
            err as Fd fd_read_all
            err syscall.close drop
            # (an error reading it back is the result, unless there is one)
            let b m res in a n b m code 0 >= res and if res as int else code end end
        end
    end
end
must-use

# The command /bin/sh -c TEXT.
[*, addr:ptr | len:int] -> [* | cmd:ptr]
word __shell_cmd
    "/bin/sh" cmd_new "-c" cmd_arg -rot cmd_arg
end

# Runs a shell command line (/bin/sh -c) and gives its exit code.
[*, cmd_addr:ptr | cmd_len:int] -> [* | code:int]
word run_shell
    __shell_cmd dup cmd_run swap cmd_free
end

# Runs a shell command line with its stdout captured, as cmd_output.
[*, cmd_addr:ptr | cmd_len:int] -> [*, own addr:ptr, len:int | code:int]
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

# Sends a signal to a process.
[*, pid:Pid | sig:int] -> [* | err:Err]
word kill syscall.kill end

# The CPU time a process has used, in nanoseconds: its threads', not that of
# the processes it started.  What waits, or waits for its turn on a busy
# machine, uses none.  -1 for a process that is gone.
[* | pid:Pid] -> [* | ns:int]
word process_cpu_ns
    16 halloc
    let pid ts in
        # (the kernel's clock id of another process's CPU time)
        -1 pid - 3 shl CLOCK_PROCESS_CPUTIME_ID bor ts syscall.clock_gettime
        0 < if -1 else ts @ 1000000000 * ts 8 + @ + end
        ts hfree
    end
end

# A file of a directory in /proc ("" when it is gone; a new string).
[*, dir:ptr, dir_len:int, name:ptr | name_len:int] -> [*, addr:ptr | len:int]
word __proc_read
    str_cat 2dup file_read if 2drop 0 strbuf_new strbuf_detach end
    2swap str_free
end

# The thread with this directory in /proc runs, is ready to run or waits for
# the disk, or a process it started has such a thread.  ZOMBIE: one that ended
# counts too.
[*, dir:ptr, dir_len:int | zombie:bool] -> [* | bool]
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
        dup is? ['R' | 'D'] swap 'Z' == zombie and or if 1 ret end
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

# __proc_thread_busy for one of the process's threads.
[*, pid:Pid | zombie:bool] -> [* | bool]
word __proc_busy
    let pid zombie in
        32 strbuf_new "/proc/" strbuf_append pid as int strbuf_append_int "/task" strbuf_append strbuf_detach
        2dup listdir 0
        let dir dirn dl gone busy in
            gone if dir dirn str_free zombie ret end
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

# The process waits, with all its threads and the processes it started: none
# runs, or would if the machine were less busy.  It is looked at three times
# within 20 ms (one that works waits for a moment now and then).
[* | pid:Pid] -> [* | bool]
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

# Whether a process that may work CPU_MS milliseconds and began at START_NS
# (monotonic_ns) has had its time, on a machine as busy as it may be.  WHY: 1
# it worked so long, 2 PROCESS_WAITS times as long has passed and it waits
# (process_waits?), 3 a very long time has passed (two minutes at least), 0
# not yet: look again in AGAIN_MS.
[*, pid:Pid, cpu_ms:int | start_ns:int] -> [*, why:int | again_ms:int]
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

# Sends a signal to the process group whose id is pid (the pid of a
# command started with cmd_group): every process of its tree, unless some
# left the group.
[*, pid:Pid | sig:int] -> [* | err:Err]
word kill_tree swap 0 swap - swap kill end

# Sends a signal to this process.
[* | sig:int] -> [* | err:Err]
word raise getpid swap kill end

# The code a signal handler returns to: the rt_sigreturn system call.
[*] -> [* | addr:ptr]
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

# rt_sigaction with the handler (or SIG_DFL 0 / SIG_IGN 1), SA_RESTART,
# and nothing blocked.
[*, sig:int | handler:any] -> [* | err:Err]
word __sig_action 0 _sig_action_flags end

# __sig_action with more flags (SA_ONSTACK).
[*, sig:int, handler:any | flags:int] -> [* | err:Err]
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

# Runs handler, a C function pointer, when the signal arrives: an L2 word
# declared with `callback void NAME(int sig)`, passed as NAME.cb.
# Interrupted system calls are restarted.
[*, sig:int | handler:ptr] -> [* | err:Err]
word signal_handle __sig_action end

# signal_handle, the handler run on the thread's alternate signal stack
# (signal_stack) when it has one: so it runs also when the signal is the
# native stack's overflow.
[*, sig:int | handler:ptr] -> [* | err:Err]
word signal_handle_onstack 134217728 _sig_action_flags end

# Gives the calling thread an alternate signal stack of 64 KiB unless it
# has one (threads.sl's threads do; a crash handler's), for the handlers
# signal_handle_onstack installs.
[*] -> [* | err:Err]
word signal_stack
    __proc_scratch
    let ss in
        0 ss syscall.sigaltstack ?ret
        # (ss_flags: SS_DISABLE 2 when it has none)
        ss 8 + @ 2 band 0 == if 0 ret end
        0 65536 3 34 -1 0 mmap checked ?ret
        ss swap ! ss 8 + 0 ! ss 16 + 65536 !
        ss 0 syscall.sigaltstack
    end
end

# Makes the process ignore the signal (SIG_IGN).
[* | sig:int] -> [* | err:Err]
word signal_ignore 1 __sig_action end

# Restores the default action.
[* | sig:int] -> [* | err:Err]
word signal_default 0 __sig_action end

# ---------------------------------------------------------------------------
#  Quoting for the shell
# ---------------------------------------------------------------------------

# 1 for a byte a shell word can hold unquoted: letters, digits and
# @ % + = : , . / - _
[* | byte:int] -> [* | bool]
word __shell_safe?
    dup is? [48..57]
    over 32 bor is? [97..122] or
    over 64 == or over 37 == or over 43 == or over 61 == or
    over 58 == or over 44 == or over 46 == or over 47 == or
    over 45 == or swap 95 == or
end

# Appends the string as one word for /bin/sh: as it is when every byte is
# safe unquoted (and it is not empty), else in single quotes, each ' as
# '\''.
[*, sb:ptr, addr:ptr | len:int] -> [* | sb:ptr]
word strbuf_append_shell_quoted
    let sb a n in
        n 0 > 1
        n for j in j a + u8@ __shell_safe? and end
        and if sb a n strbuf_append ret end
        sb 39 strbuf_append_char drop
        n for j in
            j a + u8@ dup 39 == if
                drop sb "'\\''" strbuf_append drop
            else
                sb swap strbuf_append_char drop
            end
        end
        sb 39 strbuf_append_char
    end
end

# The string as one word for /bin/sh (see strbuf_append_shell_quoted), a
# new string (free it with str_free).
[*, addr:ptr | len:int] -> [*, own addr:ptr | len:int]
word shell_quote
    dup 2 * 3 + strbuf_new -rot strbuf_append_shell_quoted strbuf_detach
end
