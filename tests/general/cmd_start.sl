# Commands are started in this process's own memory (process.sl's _cmd_fork): what they
# get, what comes of those that cannot start, and that nothing of this process changes.
import stdlib.sl
import core/linux.sl
import core/mem.sl
import process.sl
import pty.sl
import threads.sl
import async.sl

import str.sl

global handled
global good
callback void on-signal(int sig)
[* | sig:int] -> [*]
word on-signal drop handled 1 +! end

[*, text:str | code:int] -> [*]
word said let code in puts_ " " puts_ code puti cr end end
[* | s:str] -> [*]
word puts_ 1 as Fd -rot write_all ignore end
# The command's output and its exit code.
[* | cmd:ptr] -> [*]
word shown let cmd in cmd cmd_output let a n code in a n rtrim code said a n str_free end cmd cmd_free end end
[* | text:str] -> [* | cmd:ptr]
word sh "/bin/sh" cmd_new "-c" cmd_arg -rot cmd_arg end

# Many at once: each has its own output.
[* | k:int] -> [*]
word starts
    let k in
        40 for i in
            k 1000 * i + let want in
                "echo" cmd_new want int>str cmd_arg cmd_output let a n code in
                    a n rtrim parse_int drop want == code 0 == and if good atomic_inc_ end
                    a n str_free
                end
            end
        end
    end
end
[* | at:ptr] -> [*]
word atomic_inc_ 1 atomic_add drop end

[*] -> [*]
word by-a-task 7 let kept in "echo in a task" sh shown kept puti cr end end
word main
    SIGUSR1 on-signal.cb signal_handle ignore
    SIGUSR2 signal_ignore ignore
    # a handler of this process is not the command's, what it ignores the command ignores
    "kill -USR2 $$; echo ignored; kill -USR1 $$; echo no" sh cmd_run puti cr
    handled @ puti cr
    getpid SIGUSR1 kill ignore handled @ puti cr
    # its directory, environment and input
    "pwd; echo $A$B; cat" sh "/usr" cmd_cwd "A" "one" cmd_env "B" "two" cmd_env "text" cmd_stdin shown
    "echo $A" sh shown
    # those that do not start
    "/no/such/program" cmd_new shown
    "echo no" sh "/no/such/directory" cmd_cwd shown
    "/etc/passwd" cmd_new shown
    "exit 3" sh shown
    "kill -9 $$" sh shown
    "sleep 20" sh cmd_group 50 cmd_timeout shown
    "echo tied" sh cmd_tied shown
    "echo err >&2; echo out" sh dup cmd_capture let a n b m code in a n rtrim puts_ " " puts_ b m rtrim code said a n str_free b m str_free end cmd_free
    "tty | cut -c1-9; stty size" sh dup 30 90 pty_spawn puti cr let pid fd in
        fd 5000 pty_read_all let a n in n for i in a i + u8@ dup 13 != if putc else drop end end a n str_free end
        pid wait_code puti cr fd close ignore
    end cmd_free
    # by threads and a task
    8 for i in &starts i thread_spawn ignore end
    8 for dup thread_join drop thread_free end
    good @ puti cr
    2 sched_new &by-a-task sched_spawn sched_run sched_free
    handled @ puti cr
    0
end
