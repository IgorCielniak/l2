# sandbox.sl: programs run locked in.  Most tests try to get out of a sandbox of their own;
# sandbox_inside.sl is the program that makes the system calls for it.  Where the machine has no
# user namespaces for users, the tests are skipped and say why.
#
# What runs inside looks first whether it is in a sandbox (process 1 is called so), and does
# nothing that would do harm if it were not: no signal goes to a process that a test did not start.
#
#   tools/l2tests/run.sh tools/l2tests/test_sandbox.sl

import ./support.sl
import arr.sl
import async.sl
import async_process.sl
import dyn_arr.sl
import errno.sl
import except.sl
import net.sl
import pty.sl
import lang/quot.sl
import sandbox.sl
import taskgroup.sl
import threads.sl
import time.sl

global g_code           # how the last one ended, what it printed, and why it could not start
global g_out
global g_outn
global g_err
global g_errn
global g_why
global g_whyn
global g_works
global g_reason
global g_reasonn

[*] -> [* | s:str]
word printed g_out@ as ptr g_outn@ as int end

[*] -> [* | s:str]
word complained g_err@ as ptr g_errn@ as int end

[*] -> [* | s:str]
word why g_why@ as ptr g_whyn@ as int end

[*] -> [* | path:str]
word inside-path tools-dir "/inside" str_cat end

before-all
    sandbox_works? g_works! g_reasonn! g_reason!
    g_works@ if
        tools-dir mkdir_p ignore
        l2s "tools/l2tests/sandbox_inside.sl" root-path cmd_arg "--no-cache" cmd_arg "-o" cmd_arg inside-path cmd_arg run
        code if out+err puts end
    end
end

# At the start of each test.
[*] -> [*]
word need-sandbox
    g_works@ not if "no sandboxes here: " g_reason@ as ptr g_reasonn@ as int str_cat skip-test end
end

# Runs the command in the sandbox, and frees it.
[*, cmd:ptr | sb:Sandbox] -> [*]
word go
    cmd_sandbox
    dup 48 + @ 0 == if 60000 cmd_timeout end
    dup cmd_capture let cmd o:str e:str c in
        o g_outn! g_out! e g_errn! g_err! c g_code!
        cmd cmd_error str_copy g_whyn! g_why!
        cmd cmd_free
    end
end

# A shell's line, for a sandbox only.
[* | text:str] -> [* | cmd:ptr]
word sh
    let text:str in
        "sh" cmd_new "-c" cmd_arg "[ \"$(cat /proc/1/comm)\" = sandbox ] || exit 99\n" text str_cat cmd_arg
    end
end

# The system's programs, and a small /tmp.
[*] -> [* | sb:Sandbox]
word plain sandbox_new sandbox_system "/tmp" 4194304 sandbox_tmpfs end

# A shell's line in a plain sandbox.
[* | text:str] -> [*]
word try-sh let text:str in plain let sb:Sandbox in text sh sb go sb sandbox_free end end end

# Fails when the last one did not start.
[*] -> [*]
word started why "" assert-str= end

# sandbox_inside.sl with a word or two for it, in the sandbox.
[*, sb:Sandbox, what:str | arg:str] -> [*]
word inside
    let sb:Sandbox what:str arg:str in
        sb inside-path "/inside" sandbox_show_at drop
        "/inside" cmd_new what cmd_arg arg cmd_arg sb go
        started
    end
end

[*, target:str | at:str] -> [*]
word link-to
    "\0" str_cat drop -rot "\0" str_cat drop swap syscall.symlink 0 assert=
end

# How many processes of the machine have the text in their arguments.
[* | text:str] -> [* | n:int]
word running
    let text:str in
        0 "/proc" listdir ignore let n all in
            all dl_len for i in
                all i dl_name let name:str in
                    name.ptr u8@ is_digit? if
                        "/proc/" name str_cat "/cmdline" str_cat file_read ignore text contains? if 1 n+! end
                    end
                end
            end
            all dl_free
            n
        end
    end
end

# A text that no other program has in its arguments: seconds for a sleep.
[*] -> [* | s:str]
word long-time "6" getpid as int int>s str_cat "." str_cat monotonic_ns 1000000 % int>s str_cat end

# None of them is there; they may need a moment to be gone.
[* | text:str] -> [*]
word all-gone
    let text:str in
        100 for i in text running 0 == if ret end 20 sleep_ms end
        text running 0 assert=
    end
end

[* | text:str] -> [*]
word all-there
    let text:str in
        250 for i in text running if ret end 20 sleep_ms end
        "it does not run" fail-test
    end
end

test "whether they work"
    sandbox_works? let reason:str ok in
        ok if reason "" assert-str= else reason.len 0 assert> end
        reason str_free
    end
end

test "output, exit codes and signals"
    need-sandbox
    "echo one; echo two >&2; exit 7" try-sh started g_code@ 7 assert= printed "one\n" assert-str= complained "two\n" assert-str=
    "kill -9 $$" try-sh g_code@ 137 assert=
    "kill -TERM $$" try-sh g_code@ 143 assert=
    "true" try-sh g_code@ 0 assert=
    plain let sb:Sandbox in
        "cat" cmd_new "typed" cmd_stdin sb go printed "typed" assert-str=
        # (one description for many commands)
        "echo $A $PWD" sh "A" "b c" cmd_env "/tmp" cmd_cwd sb go printed "b c /tmp\n" assert-str=
        "echo x" sh sb cmd_sandbox let cmd in
            cmd cmd_output let o:str c in o "x\n" assert-str= c 0 assert= end
            cmd cmd_run 0 assert=
            cmd cmd_free
        end
        sb sandbox_free
    end
end

test "the user inside"
    need-sandbox
    "id -u; id -g; id -un; whoami" try-sh printed "1000\n1000\nuser\nuser\n" assert-str=
    plain 4242 sandbox_user let sb:Sandbox in "id -u; id -un" sh sb go printed "4242\nuser\n" assert-str= sb sandbox_free end
    sandbox_new 77 sandbox_user sandbox_system let sb:Sandbox in "id -u; id -un" sh sb go printed "77\nuser\n" assert-str= sb sandbox_free end
    "grep -h Cap /proc/self/status | tr -d '\\n\\t'; grep NoNew /proc/self/status" try-sh
    printed "CapInh:0000000000000000CapPrm:0000000000000000CapEff:0000000000000000CapBnd:0000000000000000CapAmb:0000000000000000NoNewPrivs:\t1\n" assert-str=
    "cat /proc/sys/kernel/hostname; tail -n 1 /proc/self/cgroup" try-sh printed "sandbox\n0::/\n" assert-str=
end

test "a clean environment"
    need-sandbox
    "/usr/bin/env" cmd_new "TOKEN" "" cmd_env "LANG" cmd_unset_env plain go
    printed "PATH=/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin\nHOME=/tmp\nUSER=user\nLOGNAME=user\nSHELL=/bin/sh\nTOKEN=\n" assert-str=
    # the PATH inside counts
    plain let sb:Sandbox in
        "inside" cmd_new sb go g_code@ ENOENT neg assert= why "cannot run inside: No such file or directory" assert-str=
        sb inside-path "/opt/bin/inside" sandbox_show_at drop
        "inside" cmd_new "PATH" "/nowhere:/opt/bin" cmd_env "fds" cmd_arg sb go started printed "open 0\n" assert-str=
        sb sandbox_free
    end
end

test "only what was shown is there"
    need-sandbox
    "secret" "it is secret" write-scratch 2drop
    "ls /; ls -d /home /root /etc/shadow /etc/ssh /sys /var /run /opt /boot 2>/dev/null; ls /../../.. | head -1" try-sh
    printed "bin\ndev\netc\nlib\n" assert-contains
    "home root shadow ssh sys var run opt boot" split_ws let names in
        names strlist_len for i in printed names i strlist_get assert-not-contains end
    end
    plain let sb:Sandbox in
        "shown" scratch-path mkdir ignore
        "shown/file" "shown" write-scratch 2drop
        "../secret" "shown/up" scratch-path link-to
        "secret" scratch-path "shown/away" scratch-path link-to
        "/proc/1/root/etc/hostname" "shown/first" scratch-path link-to
        sb "shown" scratch-path "/shown" sandbox_show_at drop
        "cat /shown/file; cat /shown/up /shown/away /shown/first /shown/../secret" sh sb go
        printed "shown" assert-str=
        "cat $SECRET" sh "SECRET" "secret" scratch-path cmd_env sb go printed "" assert-str= g_code@ 1 assert=
        sb sandbox_free
    end
    # an empty one
    sandbox_new let sb:Sandbox in
        sb "fds" "" inside printed "open 0\n" assert-str=
        "sh" cmd_new sb go g_code@ ENOENT neg assert=
        sb sandbox_free
    end
end

test "read-only and writable"
    need-sandbox
    "ro" scratch-path mkdir ignore "rw" scratch-path mkdir ignore
    "ro/file" "old" write-scratch 2drop "one" "single" write-scratch 2drop
    "ro" scratch-path "link" scratch-path link-to
    plain "ro" scratch-path "/ro" sandbox_show_at "rw" scratch-path "/deep/er/rw" sandbox_writable_at
    "one" scratch-path "/etc/one" sandbox_show_at "link" scratch-path "/link" sandbox_show_at
    "ro" scratch-path "/deep/er/rw/ro" sandbox_show_at
    "/etc/hosts" "1.2.3.4 there\n" sandbox_text "/etc/note" "a note" sandbox_text "/etc/alias" "note" sandbox_link
    let sb:Sandbox in
        "cat /ro/file /etc/one /link/file /etc/hosts /etc/alias" sh sb go started printed "oldsingleold1.2.3.4 there\na note" assert-str=
        "for f in /ro/file /ro/new /link/file /etc/one /etc/note /etc/new /usr/new /new /dev/new /deep/er/rw/ro/file; do
            (echo x > $f) 2>/dev/null && echo wrote $f
         done
         rm -f /ro/file; mv /ro/file /ro/other; chmod 777 /ro/file; ln /ro/file /ro/hard; mkdir /ro/dir; true" sh sb go
        printed "" assert-str=
        "ro/file" read-scratch "old" assert-str=
        "echo made > /deep/er/rw/file && id -u > /tmp/x && mkdir /deep/er/rw/dir" sh sb go g_code@ 0 assert=
        "rw/file" read-scratch "made\n" assert-str=
        "rw/dir" scratch-path is_dir? assert-true
        sb sandbox_free
    end
end

test "system calls that are refused"
    need-sandbox
    plain "/etc" "/shown" sandbox_show_at let sb:Sandbox in
        sb "calls" "" inside
        "mount remount-root remount-shown umount pivot_root chroot unshare-user unshare-mount clone-user setns open_tree fsopen mount_setattr open_by_handle_at keyctl add_key request_key bpf perf_event_open userfaultfd TIOCSTI TIOCSTI-high TIOCLINUX raw mknod setgroups sethostname"
        split_ws let names in
            names strlist_len for i in printed names i strlist_get " -1\n" str_cat assert-contains end
        end
        printed "clone3 -38\n" assert-contains printed "io_uring_setup -38\n" assert-contains printed "x32 -38\n" assert-contains
        printed "vsock -97\n" assert-contains printed "af_alg -97\n" assert-contains
        printed "setuid -22\n" assert-contains printed "setgid -22\n" assert-contains
        # what a build may do
        printed "inet 0\n" assert-contains printed "ptrace 0\n" assert-contains
        sb "int80" "" inside g_code@ 159 assert= printed "" assert-str=
        sb sandbox_free
    end
    # the programs that would make it root
    "unshare -Ur id 2>/dev/null
     command -v su >/dev/null && su -c id </dev/null 2>/dev/null
     command -v sudo >/dev/null && sudo -n id </dev/null 2>/dev/null
     echo end" try-sh
    printed "end\n" assert-str=
end

test "the processes outside"
    need-sandbox
    long-time let long:str in
        # (signal 0 only asks whether one could be sent)
        "sleep" cmd_new long cmd_arg cmd_tied cmd_spawn 0 assert= let other in
            "kill -0 $OTHER 2>/dev/null && echo reached; ls -d /proc/$OTHER 2>/dev/null; ps -eo args= | grep -c \"slee[p] $T\"; true" sh
            "OTHER" other as int int>s cmd_env "T" long cmd_env plain go
            printed "0\n" assert-str=
            other SIGKILL kill ignore other wait_code ignore
        end
    end
    "ps -eo pid= | head -n 2 | tr -d ' \\n'" try-sh printed "12" assert-str=
end

test "the first process cannot be looked into or ended"
    need-sandbox
    sandbox_new let sb:Sandbox in
        sb "pid1" "" inside
        printed "environ -13\nmem -13\nmaps -13\nroot -13\nfd -13\nattach -1\nkill 0\nterm 0\nstop 0\nalive\n" assert-str=
        sb sandbox_free
    end
    # nor does it tell how the program outside was called
    "tr -d '\\0' < /proc/1/cmdline; cat /proc/1/comm" try-sh printed "sandboxsandbox\n" assert-str=
end

test "the network"
    need-sandbox
    2130706433 0 8 tcp_listen 0 assert= let there in

        there sock_local_port 0 assert= int>s let port:str in
            sandbox_new let sb:Sandbox in sb "tcp" port inside printed "tcp -111\n" assert-str= sb sandbox_free end
            sandbox_new sandbox_network let sb:Sandbox in sb "tcp" port inside printed "tcp 0\n" assert-str= sb sandbox_free end
        end
        there close ignore
    end
    # a unix socket by its name alone
    AF_UNIX SOCK_STREAM 0 syscall.socket "l2-sandbox-" getpid as int int>s str_cat 128 halloc let there name:str sa in
        sa 128 memzero sa AF_UNIX u16! sa 3 + name memcpy 2drop
        there sa 3 name.len + syscall.bind 0 assert= there 8 syscall.listen 0 assert=
        sandbox_new let sb:Sandbox in sb "abstract" name inside printed "abstract -111\n" assert-str= sb sandbox_free end
        sandbox_new sandbox_network let sb:Sandbox in sb "abstract" name inside printed "abstract 0\n" assert-str= sb sandbox_free end
        there syscall.close drop
    end
end

test "open files do not leak in"
    need-sandbox
    # (this one stays open over an execve)
    "secret" "it is secret" write-scratch 0 0 open_file 0 assert= let a in
        a as int 700 syscall.dup2 700 assert=
        sandbox_new let sb:Sandbox in sb "fds" "" inside printed "open 0\n" assert-str= sb sandbox_free end
        700 syscall.close drop a close ignore
    end
end

test "no terminal to type into"
    need-sandbox
    pty_open 0 assert= let master slave in
        plain let sb:Sandbox in
            "echo x > /dev/tty; ps -o tty= -p $$" sh sb cmd_sandbox let cmd in
                cmd slave slave slave cmd_spawn_fds 0 assert= let pid in

                    pid wait_code 0 assert=
                end
                master 500 pty_read_all let text:str in text "/dev/tty" assert-contains text "?" assert-contains text str_free end
                cmd cmd_free
            end
            sb sandbox_free
        end
        slave close ignore master close ignore
    end
end

test "limits"
    need-sandbox
    sandbox_new 20 sandbox_max_processes let sb:Sandbox in
        sb "forks" "100" inside printed "refused -11\nmade 19\n" assert-str=
        sb sandbox_free
    end
    plain 77 sandbox_max_open_files 1000000 sandbox_max_file_size let sb:Sandbox in
        "ulimit -n; ulimit -Hn; ulimit -c; head -c 2000000 /dev/zero > /tmp/a; wc -c < /tmp/a" sh sb go
        printed "77\n77\n0\n1000000\n" assert-str=
        sb sandbox_free
    end
    # no more than the folder in memory holds
    "head -c 9000000 /dev/zero > /tmp/a; echo $?; wc -c < /tmp/a" try-sh printed "1\n4194304\n" assert-str=
    sandbox_new 1 sandbox_max_cpu let sb:Sandbox in sb "spin" "" inside g_code@ 152 assert= sb sandbox_free end
    sandbox_new 100000000 sandbox_max_memory_each let sb:Sandbox in
        sb "memory" "200" inside printed "mmap -12\n" assert-str=
        sb "memory" "20" inside printed "touched\n" assert-str=
        sb sandbox_free
    end
end

test "limits of a cgroup"
    need-sandbox
    sandbox_new 50000000 10 sandbox_cgroup let sb:Sandbox err in
        err if sb sandbox_free "no cgroup may be made here" skip-test end
        sb.cgroup@ as ptr dup strlen str_copy let dir:str in
            dir is_dir? assert-true
            sb "memory" "200" inside g_code@ 137 assert= printed "" assert-str=
            sb "memory" "20" inside g_code@ 0 assert=
            sb "forks" "100" inside printed "refused -11\nmade 9\n" assert-str=
            # other limits, and none
            sb 0 0 sandbox_cgroup 0 assert= drop
            sb "memory" "100" inside g_code@ 0 assert=
            sb sandbox_free
            dir exists? 0 assert=
        end
    end
end

test "nothing is left when its time is up"
    need-sandbox
    long-time let long:str in
        monotonic_ns let began in
            "(setsid sleep $T &) ; sleep $T & sleep $T" sh "T" long cmd_env 700 cmd_timeout plain go
            g_code@ -110 assert=
            monotonic_ns began - 1000000 / 5000 assert<
        end
        long all-gone
        # nor when the command ends before what it started
        "(setsid sleep $T &) ; sleep $T & exit 4" sh "T" long cmd_env plain go
        g_code@ 4 assert=
        long all-gone
    end
end

test "nothing is left when the program is killed"
    need-sandbox
    long-time let long:str in
        "/proc/self/mountinfo" file_read 0 assert= let mounts:str in
            fork 0 assert= let pid in
                pid as int 0 == if
                    "(setsid sleep $T &) ; sleep $T" sh "T" long cmd_env cmd_tied plain cmd_sandbox cmd_run exit
                end
                long all-there
                pid SIGKILL kill 0 assert=
                pid wait_code 137 assert=
            end
            long all-gone
            "/proc/self/mountinfo" file_read 0 assert= mounts assert-str=
        end
    end
end

test "asked to end"
    need-sandbox
    plain "work" scratch-path 2dup mkdir ignore "/work" sandbox_writable_at let sb:Sandbox in
        "work/ready" scratch-path let ready:str in
            # one that cleans up
            "trap 'echo bye > /work/said; exit 5' TERM; echo > /work/ready; while :; do sleep 0.05; done" sh sb cmd_sandbox let cmd in
                cmd cmd_spawn 0 assert= let pid in
                    while ready exists? not do 5 sleep_ms end
                    pid SIGTERM kill 0 assert=
                    pid wait_code 5 assert=
                end
                cmd cmd_free
            end
            "work/said" read-scratch "bye\n" assert-str=
            ready unlink ignore
            # one that does not want to
            "trap '' TERM; echo > /work/ready; while :; do sleep 0.05; done" sh cmd_group sb cmd_sandbox let cmd in
                cmd cmd_spawn 0 assert= let pid in
                    while ready exists? not do 5 sleep_ms end
                    monotonic_ns let began in
                        pid SIGTERM kill_tree 0 assert=
                        pid wait_code 143 assert=
                        monotonic_ns began - 1000000 / 1900 5000 assert-in-range
                    end
                end
                cmd cmd_free
            end
        end
        sb sandbox_free
    end
end

test "processes nobody waits for"
    need-sandbox
    "for i in 1 2 3 4 5; do sh -c '(sleep 0.02 &)'; done; sleep 0.5; ps -eo stat= | grep -c '^Z'" try-sh printed "0\n" assert-str=
end

# The command cannot be started in the sandbox, and says so.
[*, sb:Sandbox, cmd:ptr, err:int | text:str] -> [*]
word refused
    let sb:Sandbox cmd err text:str in
        cmd sb go
        why text assert-str= g_code@ err neg assert= printed "" assert-str=
        sb sandbox_free
    end
end

test "what cannot be set up"
    need-sandbox
    plain "/no/such" sandbox_show "true" cmd_new ENOENT "cannot show /no/such: No such file or directory" refused
    plain "no-such-program" cmd_new ENOENT "cannot run no-such-program: No such file or directory" refused
    plain "/etc/passwd" cmd_new EACCES "cannot run /etc/passwd: Permission denied" refused
    plain "true" cmd_new "/no/where" cmd_cwd ENOENT "cannot go to /no/where: No such file or directory" refused
    plain "/etc" "etc" sandbox_show_at "true" cmd_new EINVAL "a place in the sandbox has to begin with /: etc" refused
    plain "/etc" "/tmp/.." sandbox_show_at "true" cmd_new EINVAL "the root itself is no place to put something: /tmp/.." refused
    plain 0 sandbox_user "true" cmd_new EINVAL "the user inside has to be from 1 to 4294967294, not: 0" refused
    plain "/usr/there" 100000 sandbox_tmpfs "true" cmd_new EROFS "cannot make the place /usr/there: Read-only file system" refused
    plain let sb:Sandbox in
        # it can be started again when that is mended, and tells nothing then
        "true" cmd_new sb cmd_sandbox "/no" cmd_cwd let cmd in
            cmd cmd_run ENOENT neg assert= cmd cmd_error "cannot go to /no: No such file or directory" assert-str=
            cmd "/" cmd_cwd cmd_run 0 assert= cmd cmd_error "" assert-str=
            # what cannot be locked in is not run at all
            cmd cmd_exec EINVAL neg assert=
            cmd 24 80 pty_spawn EINVAL neg assert= 2drop
            cmd cmd_free
        end
        sb sandbox_free
    end
end

test "beside tasks"
    need-sandbox
    plain let sb:Sandbox in
        monotonic_ns let began in
            task-group
                4 for
                    q( sb | "sleep 0.5; echo done" sh sb cmd_sandbox 100 async_output 0 assert= let o:str in o "done\n" assert-str= o str_free end ) task_start
                end
            end
            monotonic_ns began - 1000000 / 1500 assert<
        end
        task-group
            "yes" sh sb cmd_sandbox 1000 async_output let o:str c in c E2BIG neg assert= o str_free end
            try "true" cmd_new "/no" cmd_cwd sb cmd_sandbox process_start process_end 0
            catch let e in e err_msg "cannot go to /no: No such file or directory" assert-str= e err_code e err_free end end
            ENOENT neg assert=
        end
        long-time let long:str in
            # a task that is cancelled takes it all with it
            try 300 task-group-ms "sleep $T & sleep $T" sh "T" long cmd_env sb cmd_sandbox 10 async_output ignore str_free end 0
            catch err_code end ETIMEDOUT neg assert=
            long all-gone
        end
        sb sandbox_free
    end
end

test "fifty at once"
    need-sandbox
    plain 50 da_new let sb:Sandbox pids in
        50 for i in
            "sleep 1; exit $N" sh "N" i int>s cmd_env sb cmd_sandbox let cmd in
                pids cmd cmd_spawn 0 assert= da_push pids!
                cmd cmd_free
            end
        end
        50 for i in pids i da_get as Pid wait_code i assert= end
        pids da_free
        sb sandbox_free
    end
end

global g_wrong

[* | arg:any] -> [*]
word many
    drop
    8 for i in
        plain let sb:Sandbox in
            "echo $A" sh "A" i int>s cmd_env sb cmd_sandbox let cmd in
                cmd cmd_output let o:str c in
                    c 0 != o i int>s "\n" str_cat streq not or if 1 g_wrong! end
                    o str_free
                end
                cmd cmd_free
            end
            sb sandbox_free
        end
    end
end

test "from threads"
    need-sandbox
    0 g_wrong!
    4 da_new let threads in
        4 for i in threads &many i thread_spawn 0 assert= da_push threads! end
        4 for i in threads i da_get dup thread_join drop thread_free end
        threads da_free
    end
    g_wrong@ 0 assert=
end

test "a build"
    need-sandbox
    "src" scratch-path mkdir ignore
    "src/hello.sl" "import stdlib.sl\nword main \"built inside\" puts 0 end\n" write-scratch 2drop
    plain "selfhost" root-path "/l2/selfhost" sandbox_show_at "stdlib" root-path "/l2/stdlib" sandbox_show_at
    "src" scratch-path "/src" sandbox_writable_at let sb:Sandbox in
        "/l2/selfhost/l2s hello.sl -o hello >&2 && ./hello" sh "/src" cmd_cwd sb go
        g_code@ if complained puts end
        printed "built inside\n" assert-str=
        sb sandbox_free
    end
end
