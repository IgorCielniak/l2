# sandbox - a program run locked in, without root, by Linux's namespaces
#
#   sandbox_new let sb:Sandbox in
#       sb sandbox_system                                   # /usr, /bin, /lib and some of /etc, read-only
#          "/tmp" 100000000 sandbox_tmpfs                   # empty, in memory, 100 MB at most
#          "/home/ci/src" "/src" sandbox_writable_at        # a folder it may write to
#          "/home/ci/tools" sandbox_show drop               # one it may read, at its own place
#       "make" cmd_new "-j4" cmd_arg "/src" cmd_cwd 600000 cmd_timeout sb cmd_sandbox let cmd in
#           cmd cmd_capture let out:str err:str code in
#               code 0 < if cmd cmd_error puts end           # cannot show /home/ci/tools: No such file or directory
#               ...
#           end
#           cmd cmd_free
#       end
#       sb sandbox_free
#   end
#
# A sandbox is a description.  It is given to a command of process.sl with cmd_sandbox, and
# then cmd_run, cmd_output, cmd_capture, cmd_spawn and the words of async_process.sl run the
# command in it.  One may be used for many commands, also at once: each has its own processes,
# and only the writable folders in common.  It has to live until they have started.
#
# What the program finds inside:
#   - The files it was shown, a /proc of its own, a small /dev, and nothing else; the root and
#     what is shown is read-only, but for sandbox_writable and sandbox_tmpfs.  What is
#     described later covers what is at the same place or around it.
#   - No network but a loopback of its own (sandbox_network: the host's).
#   - Its own processes only, at most 1024 (sandbox_max_processes).
#   - An ordinary user, 1000, "user" (sandbox_user), which outside is the one who runs the
#     program.  It has no capabilities and cannot get any: sudo and su do nothing.
#   - A clean environment: PATH, HOME (/tmp), USER, LOGNAME, SHELL, LANG and what cmd_env gives.
#     The program's own variables, where its secrets may be, are not there.
#   - No open files but stdin, stdout and stderr, and no terminal to type into.
#   - The folder of cmd_cwd, a place inside, or /.
# The program is looked up in the PATH inside.
#
# Everything in the sandbox ends when its command does, when that is killed or its time is up,
# and when the program that started it ends, however that happens.  A SIGTERM, SIGINT, SIGHUP
# or SIGQUIT for the command's pid goes to the program inside; two seconds later all is ended.
#
# When a part of the lock cannot be made, the program is not run: the start gives a negative
# errno, and cmd_error says what it was.  So it is with a program that cannot be found (process.sl
# has the code 127 for that).  To know this, a start waits until the program runs, a few
# milliseconds; the tasks of async.sl wait with it.
#
# Memory: a limit for each process (sandbox_max_memory_each) does not limit the sandbox, which
# may have many processes, and does not count files in memory (sandbox_tmpfs has a limit, memfd_create
# none).  Only a cgroup limits it as a whole: sandbox_cgroup, where the program's own cgroup allows
# it.  Its result says whether it does.
#
# What it does not protect against:
#   - Bugs of the kernel, which it shares with the host.  It is for your own builds and tools that
#     should not touch, read or leave behind what they have no business with; not for programs of
#     strangers that want to do harm.  Those need a virtual machine.
#   - What you show: a writable folder's files are changed for good, a socket or a named pipe in a
#     shown folder (docker's, an ssh agent's) can be used, read-only or not, and symbolic links in
#     the path given to sandbox_show are followed: do not show a path inside a folder that a sandbox could write to.
#   - Groups: the program keeps the groups of the user who runs it, for files that are shown.
#   - sandbox_network: all that listens on the host, also on 127.0.0.1 and in abstract sockets.
#   - Use of the processor and the disk, and what can be learned from time or from /proc/meminfo and the like.
#   - What is given as stdin, stdout and stderr: a terminal there can be written to.
#
# It needs Linux 5.12 and user namespaces, which some systems turn off: sandbox_works? tells.  It is not
# for root: a program that runs as root has to become another user first (users.sl's become_user).
# Before Linux 5.14 the limit of processes counts all processes of the user.

import stdlib.sl
import errno.sl
import lang/short_circuit.sl
import arr.sl
import dyn_arr.sl
import strbuf.sl
import str.sl
import fs.sl
import process.sl
import poll.sl
import time.sl

# What a sandbox has at a place.
const __SHOW 0                  # a file or folder of the host
const __WRITABLE 1
const __DEVICE 2
const __TMPFS 3
const __DEVPTS 4
const __TEXT 5                  # a file with this text
const __LINK 6

struct __Item
    field kind int
    field at ptr                # the place inside, as a C string
    field from ptr              # the host's path, a mount's options, a text, a link's target (a C string)
    field from_len int
    field fd int
end

const __LIMITS 16
const __RLIMIT_CPU 0
const __RLIMIT_FSIZE 1
const __RLIMIT_CORE 4
const __RLIMIT_NPROC 6
const __RLIMIT_NOFILE 7
const __RLIMIT_AS 9

struct Sandbox
    field items List(any)
    field uid int
    field network int
    field system int
    field probe int             # sandbox_works?: no program is run
    field limits i64 16         # by the kernel's numbers, -1: none
    field cgroup ptr            # its folder (a C string), or 0
    field wrong ptr             # a mistake in the description (a strbuf), or 0
end

# ---------------------------------------------------------------------------
#  The description
# ---------------------------------------------------------------------------

# A C string of its own (hfree).
[* | s:str] -> [* | own c:ptr]
word __cstr
    let s:str in
        s.len 1 + halloc let c in
            c s memcpy + 0 u8!
            c
        end
    end
end

# The first mistake is what the start tells.
[*, sb:Sandbox, what:str | name:str] -> [*]
word __mistake
    let sb:Sandbox what:str name:str in
        sb.wrong@ 0 == if 64 strbuf_new what strbuf_append ": " strbuf_append name strbuf_append sb.wrong! end
    end
end

[* | it:__Item] -> [*]
word __item_free let it:__Item in it.at@ hfree it.from@ hfree it hfree end end

# What was at the same place is not there any more.
[*, sb:Sandbox, kind:int, at:str | from:str] -> [*]
word __put
    let sb:Sandbox kind at:str from:str in
        at 0 index_of_byte 0 >= from 0 index_of_byte 0 >= kind __TEXT != and or if
            sb "a path with a 0 byte" at __mistake ret
        end
        at is_absolute? not if sb "a place in the sandbox has to begin with /" at __mistake ret end
        at path_normalize let place:str in
            defer place str_free end
            place.len 1 == if sb "the root itself is no place to put something" at __mistake ret end
            sb.items@ da_len for i in
                sb.items@ i da_get as __Item let it:__Item in
                    it.at@ dup strlen place streq if
                        it __item_free
                        # (the last place is the one that counts)
                        sb.items@ let items in
                            items da_len 1 - i - for j in items i j + items i j + 1 + da_get da_set_at end
                            items da_pop drop drop
                        end
                        break
                    end
                end
            end
            __Item.size halloc as __Item let it:__Item in
                kind it.kind! place __cstr it.at! from __cstr it.from! from.len it.from_len! -1 it.fd!
                sb.items@ it da_push sb.items!
            end
        end
    end
end

# An empty sandbox: /proc, /dev and nothing else.  Free it with sandbox_free when its commands
# have ended.
[*] -> [* | own sb:Sandbox]
word sandbox_new
    Sandbox.size halloc as Sandbox let sb:Sandbox in
        sb Sandbox.size memzero
        16 da_new sb.items!
        1000 sb.uid!
        __LIMITS for i in i -1 sb.limits![] end
        # (1 and not 0: with 0 the kernel still starts the host's program for core dumps, if there is one)
        __RLIMIT_CORE 1 sb.limits![]
        __RLIMIT_NPROC 1024 sb.limits![]
        "null zero full random urandom tty" split_ws let names in
            names strlist_len for i in
                "/dev/" names i strlist_get str_cat let path:str in
                    path exists? if sb __DEVICE path path __put end
                    path str_free
                end
            end
            names strlist_free
        end
        sb __DEVPTS "/dev/pts" "newinstance,ptmxmode=0666,mode=0620" __put
        sb __TMPFS "/dev/shm" "mode=1777,size=67108864,nr_inodes=4096" __put
        sb __LINK "/dev/ptmx" "pts/ptmx" __put
        sb __LINK "/dev/fd" "/proc/self/fd" __put
        sb __LINK "/dev/stdin" "/proc/self/fd/0" __put
        sb __LINK "/dev/stdout" "/proc/self/fd/1" __put
        sb __LINK "/dev/stderr" "/proc/self/fd/2" __put
        sb
    end
end
must-use

# Shows a file or a folder of the host, with all that is mounted in it, read-only at that place.
[*, sb:Sandbox, path:str | at:str] -> [* | sb:Sandbox]
word sandbox_show_at let sb:Sandbox path:str at:str in sb __SHOW at path __put sb end end

# The same, at its own place.
[*, sb:Sandbox | path:str] -> [* | sb:Sandbox]
word sandbox_show 2dup sandbox_show_at end

# Lets it write to a file or a folder of the host, too.
[*, sb:Sandbox, path:str | at:str] -> [* | sb:Sandbox]
word sandbox_writable_at let sb:Sandbox path:str at:str in sb __WRITABLE at path __put sb end end

[*, sb:Sandbox | path:str] -> [* | sb:Sandbox]
word sandbox_writable 2dup sandbox_writable_at end

# An empty folder in memory for at most so many bytes, gone when the command ends.
[*, sb:Sandbox, at:str | bytes:int] -> [* | sb:Sandbox]
word sandbox_tmpfs
    let sb:Sandbox at:str bytes in
        bytes 4096 max bytes!
        # (a file takes memory of its own, however small it is)
        64 strbuf_new "mode=1777,size=" strbuf_append bytes strbuf_append_int
        ",nr_inodes=" strbuf_append bytes 1024 / 1024 + strbuf_append_int
        let opts in
            sb __TMPFS at opts strbuf_str __put
            opts strbuf_free
        end
        sb
    end
end

# A read-only file with this text.  (In a writable folder it would be made on the host.)
[*, sb:Sandbox, at:str | text:str] -> [* | sb:Sandbox]
word sandbox_text let sb:Sandbox at:str text:str in sb __TEXT at text __put sb end end

# A symbolic link.
[*, sb:Sandbox, at:str | target:str] -> [* | sb:Sandbox]
word sandbox_link let sb:Sandbox at:str target:str in sb __LINK at target __put sb end end

# /etc/passwd and /etc/group.
[* | sb:Sandbox] -> [*]
word __people
    let sb:Sandbox in
        sb.uid@ int>str str_copy let id:str in
            128 strbuf_new "root:x:0:0:root:/root:/usr/sbin/nologin\nuser:x:" strbuf_append id strbuf_append ":" strbuf_append
            id strbuf_append ":user:/tmp:/bin/sh\nnobody:x:65534:65534:nobody:/:/usr/sbin/nologin\n" strbuf_append
            let text in sb __TEXT "/etc/passwd" text strbuf_str __put text strbuf_free end
            64 strbuf_new "root:x:0:\nuser:x:" strbuf_append id strbuf_append ":\nnogroup:x:65534:\n" strbuf_append
            let text in sb __TEXT "/etc/group" text strbuf_str __put text strbuf_free end
            id str_free
        end
    end
end

# Where a symbolic link leads (str_free), 0: it is none.
[* | path:str] -> [*, own target:str | link:bool]
word __link_target
    4096 halloc let path:str buf in
        path __cstr let c in
            c buf 4096 syscall.readlink c hfree
            let n in
                buf n 0 max str_copy n 0 >=
                buf hfree
            end
        end
    end
end

# A part of the system: a link into /usr stays one, what is not there is left out.
[*, sb:Sandbox | path:str] -> [*]
word __system_part
    let sb:Sandbox path:str in
        path exists? not if ret end
        path __link_target let target:str link in
            target "usr/" starts_with? target "/usr/" starts_with? or target "../usr/" starts_with? or link and if
                sb __LINK path target __put
            else
                sb __SHOW path path __put
            end
            target str_free
        end
    end
end

# The programs and libraries of the system, read-only: /usr, /bin, /sbin, /lib and its like, and of
# /etc only what programs need: the linker's cache, alternatives, certificates (no keys), host names,
# the time zone, and a passwd and group with nobody of the host in them.
[* | sb:Sandbox] -> [* | sb:Sandbox]
word sandbox_system
    let sb:Sandbox in
        "/usr /bin /sbin /lib /lib64 /lib32 /libx32 /etc/ld.so.cache /etc/ld.so.conf /etc/ld.so.conf.d /etc/alternatives /etc/ssl/certs /etc/ssl/openssl.cnf /etc/ca-certificates /etc/pki/tls/certs /etc/pki/ca-trust/extracted /etc/crypto-policies /etc/hosts /etc/resolv.conf /etc/nsswitch.conf /etc/services /etc/protocols /etc/localtime /etc/os-release"
        split_ws let parts in
            parts strlist_len for i in sb parts i strlist_get __system_part end
            parts strlist_free
        end
        1 sb.system!
        sb __people
        sb
    end
end

# The number of the user, and of its group, inside.  Not 0.
[*, sb:Sandbox | uid:int] -> [* | sb:Sandbox]
word sandbox_user
    let sb:Sandbox uid in
        uid 1 < uid 4294967294 > or if
            sb "the user inside has to be from 1 to 4294967294, not" uid int>str __mistake
        else
            uid sb.uid!
            sb.system@ if sb __people end
        end
        sb
    end
end

# Lets it use the host's network, and with it all that listens on the host.
[* | sb:Sandbox] -> [* | sb:Sandbox]
word sandbox_network let sb:Sandbox in 1 sb.network! sb end end

[*, sb:Sandbox, which:int | n:int] -> [* | sb:Sandbox]
word __limit let sb:Sandbox which n in which n 0 max sb.limits![] sb end end

# At most so many processes and threads at once (1024 when nothing is said).
[*, sb:Sandbox | n:int] -> [* | sb:Sandbox]
word sandbox_max_processes __RLIMIT_NPROC swap __limit end

# How many files each process may have open.
[*, sb:Sandbox | n:int] -> [* | sb:Sandbox]
word sandbox_max_open_files __RLIMIT_NOFILE swap __limit end

# The largest file a process may write; one that writes more gets SIGXFSZ.
[*, sb:Sandbox | bytes:int] -> [* | sb:Sandbox]
word sandbox_max_file_size __RLIMIT_FSIZE swap __limit end

# How many seconds of the processor each process may use; then it gets SIGXCPU, and SIGKILL a second later.
[*, sb:Sandbox | seconds:int] -> [* | sb:Sandbox]
word sandbox_max_cpu __RLIMIT_CPU swap __limit end

# How much address space each process may have.  Not the sandbox: see sandbox_cgroup.
[*, sb:Sandbox | bytes:int] -> [* | sb:Sandbox]
word sandbox_max_memory_each __RLIMIT_AS swap __limit end

# ---------------------------------------------------------------------------
#  Limits for all of it: a cgroup
# ---------------------------------------------------------------------------

const __CGROUPS "/sys/fs/cgroup"

# The text in a file of the folder.
[*, dir:str, name:str | text:str] -> [* | err:Err]
word __cgroup_write
    let dir:str name:str text:str in
        dir name path_join let path:str in
            path O_WRONLY O_CLOEXEC bor 0 open_file path str_free ?ret let fd in
                fd text write_all fd close ignore
            end
        end
    end
end

# "" when it cannot be read.
[*, dir:str | name:str] -> [* | own text:str]
word __cgroup_read
    path_join let path:str in
        path file_read if 2drop "" str_copy end
        path str_free
    end
end

# Whether the word is in the text.
[*, text:str | name:str] -> [* | bool]
word __has_word?
    let text:str name:str in
        text split_ws let all in
            0 all strlist_len for i in all i strlist_get name streq or end
            all strlist_free
        end
    end
end

# The cgroup next to the program's own, where one for the sandbox can be made (str_free), or "": the
# program's own cannot have others in it, as long as the program is in it.
[*] -> [* | own dir:str]
word __cgroup_parent
    "/proc/self/cgroup" file_read if 2drop "" str_copy ret end
    let text:str in
        defer text str_free end
        text "0::/" index_of let at in
            # (the line of version 2, the only one where there is no version 1)
            at 0 != if "" str_copy ret end
            text.ptr 3 + text.len 3 - trim let own_:str in
                own_ path_dir let up:str in
                    own_.len 1 == own_ "/.." starts_with? or if "" str_copy ret end
                    __CGROUPS up str_cat
                end
            end
        end
    end
end

# Removes the empty cgroups that programs left which were killed.
[* | dir:str] -> [*]
word __cgroup_sweep
    let dir:str in
        dir listdir ignore let all in
            all dl_len for i in
                all i dl_name let name:str in
                    name "l2-sandbox-" starts_with? if
                        name.ptr 11 + name.len 11 - '-' cut_char 2drop parse_int let pid ok in
                            ok pid 0 > and and-if pid as Pid 0 kill ESRCH neg == end if
                                dir name path_join let path:str in path rmdir ignore path str_free end
                            end
                        end
                    end
                end
            end
            all dl_free
        end
    end
end

# Limits what all commands of the sandbox use together, by a cgroup (version 2): so many bytes of
# memory, files in memory too, and so many processes (0: no limit).  When it takes more memory, the
# kernel kills in it.  err: the program may make no cgroup: then
# nothing is limited, and only the other words' limits count.  It works where the cgroup around the
# program's own belongs to the user: in a login of systemd, and in a service of it with
# `Delegate=yes` and `DelegateSubgroup=main`.
[*, sb:Sandbox, bytes:int | processes:int] -> [*, sb:Sandbox | err:Err]
word sandbox_cgroup
    let sb:Sandbox bytes processes in
        __cgroup_parent let up:str in
            defer up str_free end
            up.len 0 == if sb ENOENT neg as Err ret end
            up "cgroup.procs" path_join let procs:str in
                procs __cstr procs str_free
                dup 2 syscall.access as Err swap hfree
                let err in err if sb err ret end end
            end
            up "cgroup.subtree_control" __cgroup_read let on:str in
                on "memory" __has_word? on "pids" __has_word? and on str_free
                not if
                    up "cgroup.subtree_control" "+memory +pids" __cgroup_write
                    let err in err if sb err ret end end
                end
            end
            sb.cgroup@ 0 == if
                up __cgroup_sweep
                up.len 64 + strbuf_new up strbuf_append "/l2-sandbox-" strbuf_append getpid as int strbuf_append_int
                "-" strbuf_append monotonic_ns strbuf_append_int strbuf_detach
                let dir:str in
                    defer dir str_free end
                    dir mkdir let err in err if sb err ret end end
                    dir __cstr sb.cgroup!
                end
            end
            sb.cgroup@ dup strlen let dir:str in
                dir "memory.max" bytes 0 > if bytes int>str else "max" end __cgroup_write
                let err in err if sb __cgroup_drop sb err ret end end
                # (without swap there is no such file)
                dir "memory.swap.max" bytes 0 > if "0" else "max" end __cgroup_write ignore
                # (one more: the sandbox's own first process)
                dir "pids.max" processes 0 > if processes 1 + int>str else "max" end __cgroup_write
                let err in err if sb __cgroup_drop sb err ret end end
            end
            sb 0
        end
    end
end

# Removes the cgroup; what still runs in it is ended.
[* | sb:Sandbox] -> [*]
word __cgroup_drop
    let sb:Sandbox in
        sb.cgroup@ 0 == if ret end
        sb.cgroup@ dup strlen let dir:str in
            100 for i in
                dir rmdir EBUSY neg != if break end
                dir "cgroup.kill" "1" __cgroup_write ignore
                10 sleep_ms
            end
        end
        sb.cgroup@ hfree 0 sb.cgroup!
    end
end

[* | own sb:Sandbox] -> [*]
word sandbox_free
    let sb:Sandbox in
        sb __cgroup_drop
        sb.items@ da_len for i in sb.items@ i da_get as __Item __item_free end
        sb.items@ da_free
        sb.wrong@ if sb.wrong@ strbuf_free end
        sb hfree
    end
end

# ---------------------------------------------------------------------------
#  The filter of system calls
# ---------------------------------------------------------------------------

# One instruction of the kernel's old BPF: code, where to go when true and when false, a number.
[*, f:ptr, code:int, yes:int, no:int | k:int] -> [* | f:ptr]
word __bpf
    let f code yes no k in
        f code 2 strbuf_append_le yes 1 strbuf_append_le no 1 strbuf_append_le k 4 strbuf_append_le
    end
end

const __BPF_LOAD 0x20
const __BPF_IF_EQ 0x15
const __BPF_IF_GE 0x35
const __BPF_IF_BITS 0x45
const __BPF_RET 0x06
const __BPF_NR 0                # where the number of the call is, and its first two arguments
const __BPF_ARCH 4
const __BPF_ARG0 16
const __BPF_ARG1 24

[*, f:ptr | errno:int] -> [* | f:ptr]
word __bpf_refuse 0x50000 bor let k in __BPF_RET 0 0 k __bpf end end

# The call ends with the errno.
[*, f:ptr, nr:int | errno:int] -> [* | f:ptr]
word __refuse
    let f nr errno in f __BPF_IF_EQ 0 1 nr __bpf errno __bpf_refuse end
end

# It does when its argument (the low half) is the value, or has a bit of it.
[*, f:ptr, nr:int, arg:int, how:int, value:int | errno:int] -> [* | f:ptr]
word __refuse_arg
    let f nr arg how value errno in
        f __BPF_IF_EQ 0 4 nr __bpf
        __BPF_LOAD 0 0 arg __bpf
        how 0 1 value __bpf
        errno __bpf_refuse
        __BPF_LOAD 0 0 __BPF_NR __bpf
    end
end

const __CLONE_NEWUSER 0x10000000
const __EAFNOSUPPORT 97

# What no build needs, and where the kernel had its bugs.
[*] -> [* | own f:ptr]
word __filter
    2048 strbuf_new
    # another architecture's calls have other numbers; x32's have a bit more
    __BPF_LOAD 0 0 __BPF_ARCH __bpf
    __BPF_IF_EQ 1 0 0xC000003E __bpf
    __BPF_RET 0 0 0x80000000 __bpf
    __BPF_LOAD 0 0 __BPF_NR __bpf
    __BPF_IF_GE 0 1 0x40000000 __bpf
    ENOSYS __bpf_refuse
    # no new user namespace, where it would have rights again (clone3's flags cannot be seen here: libc
    # takes clone then)
    syscall.clone3.num ENOSYS __refuse
    syscall.clone.num __BPF_ARG0 __BPF_IF_BITS __CLONE_NEWUSER EPERM __refuse_arg
    syscall.unshare.num __BPF_ARG0 __BPF_IF_BITS __CLONE_NEWUSER EPERM __refuse_arg
    syscall.setns.num EPERM __refuse
    # mounts
    syscall.mount.num EPERM __refuse
    syscall.umount2.num EPERM __refuse
    syscall.pivot_root.num EPERM __refuse
    syscall.chroot.num EPERM __refuse
    syscall.open_tree.num EPERM __refuse
    syscall.open_tree_attr.num EPERM __refuse
    syscall.move_mount.num EPERM __refuse
    syscall.fsopen.num EPERM __refuse
    syscall.fsconfig.num EPERM __refuse
    syscall.fsmount.num EPERM __refuse
    syscall.fspick.num EPERM __refuse
    syscall.mount_setattr.num EPERM __refuse
    syscall.open_by_handle_at.num EPERM __refuse
    # keys, which are not in a namespace
    syscall.add_key.num EPERM __refuse
    syscall.request_key.num EPERM __refuse
    syscall.keyctl.num EPERM __refuse
    # large parts of the kernel
    syscall.bpf.num EPERM __refuse
    syscall.perf_event_open.num EPERM __refuse
    syscall.userfaultfd.num EPERM __refuse
    syscall.io_uring_setup.num ENOSYS __refuse
    syscall.io_uring_enter.num ENOSYS __refuse
    syscall.io_uring_register.num ENOSYS __refuse
    # the machine's
    syscall.kexec_load.num EPERM __refuse
    syscall.kexec_file_load.num EPERM __refuse
    syscall.init_module.num EPERM __refuse
    syscall.finit_module.num EPERM __refuse
    syscall.delete_module.num EPERM __refuse
    syscall.reboot.num EPERM __refuse
    syscall.swapon.num EPERM __refuse
    syscall.swapoff.num EPERM __refuse
    syscall.acct.num EPERM __refuse
    syscall.quotactl.num EPERM __refuse
    syscall.quotactl_fd.num EPERM __refuse
    syscall.syslog.num EPERM __refuse
    syscall.iopl.num EPERM __refuse
    syscall.ioperm.num EPERM __refuse
    # typing into a terminal: TIOCSTI, TIOCLINUX
    syscall.ioctl.num __BPF_ARG1 __BPF_IF_EQ 0x5412 EPERM __refuse_arg
    syscall.ioctl.num __BPF_ARG1 __BPF_IF_EQ 0x541C EPERM __refuse_arg
    # sockets: unix, IPv4, IPv6 and netlink; others are rare, and AF_VSOCK leaves a virtual machine
    __BPF_IF_EQ 0 7 syscall.socket.num __bpf
    __BPF_LOAD 0 0 __BPF_ARG0 __bpf
    __BPF_IF_EQ 4 0 AF_UNIX __bpf
    __BPF_IF_EQ 3 0 AF_INET __bpf
    __BPF_IF_EQ 2 0 AF_INET6 __bpf
    __BPF_IF_EQ 1 0 16 __bpf
    __EAFNOSUPPORT __bpf_refuse
    __BPF_LOAD 0 0 __BPF_NR __bpf
    __BPF_RET 0 0 0x7FFF0000 __bpf
end

# ---------------------------------------------------------------------------
#  In the sandbox's first process
# ---------------------------------------------------------------------------
#
# It is made by clone in all the new namespaces at once, so it is pid 1 of its own processes: when it
# ends, the kernel ends all of them.  It is a copy of the program, and a thread may have held a lock
# of the heap: from here on nothing is allocated.  All that is needed is in a __Run.

struct __Run
    field sb Sandbox*
    field report int            # where a failure is written to
    field parent int            # a pidfd of the program
    field tied int
    field map ptr               # the texts for uid_map and gid_map
    field map_len int
    field gid_map ptr
    field gid_map_len int
    field procs ptr             # the cgroup's cgroup.procs, or 0
    field cwd ptr
    field tries List(any)       # where the program may be (C strings)
    field argv ptr
    field env ptr
    field filter ptr
    field filter_prog ptr
    field buf ptr               # 512 bytes for the kernel's structs
end

# What is told of a failure: the addresses are good in the program too, whose copy this is.
struct __Failure
    field err int               # 0: the program runs
    field what str
    field name ptr              # a C string, or 0
end

[*, r:__Run, err:int, what:str | name:ptr] -> [*]
word __tell
    let r:__Run err what:str name in
        r.buf@ as __Failure let f:__Failure in
            err f.err! what f.what! name f.name!
            r.report@ f __Failure.size syscall.write drop
        end
    end
end

[* | code:int] -> [*]
word __leave syscall.exit_group drop end

# Nothing goes on after a failure: the program is told, and the sandbox is gone.
[*, res:int, r:__Run, what:str | name:ptr] -> [* | res:int]
word __need
    let res r:__Run what:str name in
        res 0 < if r res what name __tell 127 __leave end
        res
    end
end

# The folders of the path, without its last part unless all is set.
[*, r:__Run, at:ptr | all:bool] -> [*]
word __folders
    let r:__Run at all in
        1 let i in
            begin
                at i + u8@ let c in
                    c '/' == c 0 == all and or if
                        at i + 0 u8!
                        at 493 syscall.mkdir dup EEXIST neg == if drop 0 end
                        r "cannot make the place" at __need drop
                        at i + c u8!
                    end
                    c 0 == if break end
                end
                1 i+!
            again
        end
    end
end

# Attributes for a mount and all in it.
[*, r:__Run, fd:int, path:ptr, flags:int | attrs:int] -> [* | res:int]
word __set_attrs
    let r:__Run fd path flags attrs in
        r.buf@ 32 memzero
        r.buf@ attrs !
        fd path flags r.buf@ 32 syscall.mount_setattr
    end
end

const __ATTR_RDONLY 1
const __ATTR_NOSUID 2
const __ATTR_NODEV 4
const __ATTR_NOEXEC 8
const __AT_EMPTY_PATH 0x1000
const __AT_RECURSIVE 0x8000

# A copy of the host's mount with only the rights it is to have, held by a descriptor: so it is
# still there when the host's files are gone.
[*, r:__Run | it:__Item] -> [*]
word __take
    let r:__Run it:__Item in
        # OPEN_TREE_CLONE, OPEN_TREE_CLOEXEC
        AT_FDCWD it.from@ 1 O_CLOEXEC bor __AT_RECURSIVE bor syscall.open_tree
        r "cannot show" it.from@ __need it.fd!
        r it.fd@ "" drop __AT_EMPTY_PATH __AT_RECURSIVE bor
        it.kind@ match
            [__SHOW] => __ATTR_RDONLY __ATTR_NOSUID bor __ATTR_NODEV bor
            [__WRITABLE] => __ATTR_NOSUID __ATTR_NODEV bor
            [_] => __ATTR_RDONLY __ATTR_NOSUID bor __ATTR_NOEXEC bor
        end
        __set_attrs r "cannot limit what is shown of" it.from@ __need drop
    end
end

# An empty file where a file is to be shown.
[*, r:__Run | at:ptr] -> [*]
word __empty_file
    let r:__Run at in
        at O_WRONLY O_CREAT bor O_EXCL bor O_CLOEXEC bor 292 syscall.open
        dup EEXIST neg == if drop else r "cannot make the place" at __need syscall.close drop end
    end
end

const __MS_NOSUID 2
const __MS_NODEV 4
const __MS_NOEXEC 8

[*, r:__Run | it:__Item] -> [*]
word __place
    let r:__Run it:__Item in
        it.kind@ __DEVICE <= if
            it.fd@ r.buf@ syscall.fstat r "cannot show" it.from@ __need drop
            r.buf@ 24 + u32@ S_IFMT band S_IFDIR == let dir in
                r it.at@ dir __folders
                dir not if r it.at@ __empty_file end
            end
            # MOVE_MOUNT_F_EMPTY_PATH
            it.fd@ "" drop AT_FDCWD it.at@ 4 syscall.move_mount r "cannot show something at" it.at@ __need drop
            it.fd@ syscall.close drop
        elif it.kind@ __TMPFS == if
            r it.at@ 1 __folders
            "tmpfs" drop it.at@ "tmpfs" drop __MS_NOSUID __MS_NODEV bor it.from@ syscall.mount
            r "cannot make a folder in memory at" it.at@ __need drop
        elif it.kind@ __DEVPTS == if
            r it.at@ 1 __folders
            "devpts" drop it.at@ "devpts" drop __MS_NOSUID __MS_NOEXEC bor it.from@ syscall.mount
            r "cannot make" it.at@ __need drop
        elif it.kind@ __LINK == if
            r it.at@ 0 __folders
            it.from@ it.at@ syscall.symlink r "cannot make the link" it.at@ __need drop
        else
            r it.at@ 0 __folders
            it.at@ O_WRONLY O_CREAT bor O_EXCL bor O_CLOEXEC bor 420 syscall.open r "cannot make the file" it.at@ __need
            let fd in
                fd as Fd it.from@ it.from_len@ write_all as int r "cannot write the file" it.at@ __need drop
                fd syscall.close drop
            end
        end
    end
end

# The text into a file of /proc.
[*, r:__Run, path:ptr, text:str | what:str] -> [*]
word __proc_write
    let r:__Run path text:str what:str in
        path O_WRONLY O_CLOEXEC bor 0 syscall.open r what path __need
        let fd in
            fd text syscall.write r what path __need drop
            fd syscall.close drop
        end
    end
end

# The three descriptors of the program, and none else but those two.
[*, r:__Run, in_fd:int, out_fd:int | err_fd:int] -> [*]
word __only_stdio
    let r:__Run in_fd out_fd err_fd in
        in_fd as Fd _cmd_fd_aside in_fd! out_fd as Fd _cmd_fd_aside out_fd! err_fd as Fd _cmd_fd_aside err_fd!
        in_fd -1 != if in_fd 0 syscall.dup2 r "cannot set its stdin" 0 as ptr __need drop end
        out_fd -1 != if out_fd 1 syscall.dup2 r "cannot set its stdout" 0 as ptr __need drop end
        err_fd -1 != if err_fd 2 syscall.dup2 r "cannot set its stderr" 0 as ptr __need drop end
        # (one that is closed would be the next file's)
        begin
            "/dev/null" drop O_RDWR 0 syscall.open r "cannot open" "/dev/null" drop __need
            2 > if break end
        again
        r.report@ r.parent@ min r.report@ r.parent@ max let a b in
            a 3 > if 3 a 1 - 0 syscall.close_range r "cannot close the program's files" 0 as ptr __need drop end
            b a 1 + > if a 1 + b 1 - 0 syscall.close_range r "cannot close the program's files" 0 as ptr __need drop end
            b 1 + 4294967295 0 syscall.close_range r "cannot close the program's files" 0 as ptr __need drop
        end
    end
end

const __CLONE_NEWNS 0x20000
const __CLONE_NEWCGROUP 0x2000000
const __CLONE_NEWUTS 0x4000000
const __CLONE_NEWIPC 0x8000000
const __CLONE_NEWPID 0x20000000
const __CLONE_NEWNET 0x40000000

# Its own files, and the host's gone.
[* | r:__Run] -> [*]
word __files
    let r:__Run in
        r.sb@ let sb:Sandbox in
            0 syscall.umask let umask in
                # nothing of what follows shows outside: MS_REC, MS_PRIVATE
                0 as ptr "/" drop 0 as ptr 0x44000 0 as ptr syscall.mount r "cannot part from the host's mounts" 0 as ptr __need drop
                sb.items@ da_len for i in
                    sb.items@ i da_get as __Item let it:__Item in it.kind@ __DEVICE <= if r it __take end end
                end
                "tmpfs" drop "/tmp" drop "tmpfs" drop __MS_NOSUID __MS_NODEV bor "mode=755,size=16777216,nr_inodes=16384" drop syscall.mount
                r "cannot make the root at" "/tmp" drop __need drop
                # (the kernel wants to see the host's /proc for this)
                "/tmp/proc" drop 365 syscall.mkdir r "cannot make" "/proc" drop __need drop
                "proc" drop "/tmp/proc" drop "proc" drop __MS_NOSUID __MS_NODEV bor __MS_NOEXEC bor 0 as ptr syscall.mount
                r "cannot make a new" "/proc" drop __need drop
                "/tmp" drop syscall.chdir r "cannot go to the new root" 0 as ptr __need drop
                # the old root lies on the new one then, and is taken off: MNT_DETACH
                "." drop dup syscall.pivot_root r "cannot change the root" 0 as ptr __need drop
                "." drop 2 syscall.umount2 r "cannot take the host's files away" 0 as ptr __need drop
                "/" drop syscall.chdir r "cannot go to the new root" 0 as ptr __need drop
                sb.items@ da_len for i in r sb.items@ i da_get as __Item __place end
                r AT_FDCWD "/" drop 0 __ATTR_RDONLY __ATTR_NOSUID bor __ATTR_NODEV bor __set_attrs
                r "cannot make the root read-only" 0 as ptr __need drop
                umask syscall.umask drop
            end
        end
    end
end

# The loopback of its own network.
[* | r:__Run] -> [*]
word __loopback
    let r:__Run in
        AF_INET SOCK_DGRAM SOCK_CLOEXEC bor 0 syscall.socket r "cannot start the loopback" 0 as ptr __need let fd in
            # struct ifreq: the name, then the flags; IFF_UP by SIOCSIFFLAGS
            r.buf@ 40 memzero
            r.buf@ "lo" memcpy 2drop
            r.buf@ 16 + 1 u16!
            fd 0x8914 r.buf@ syscall.ioctl r "cannot start the loopback" 0 as ptr __need drop
            fd syscall.close drop
        end
    end
end

# prctl with one argument.
[*, option:int | arg:int] -> [* | res:int]
word __prctl 0 0 0 syscall.prctl end

# Its first process is a copy of the program, and `ps` inside shows its arguments: they are wiped.
[*] -> [*]
word __nameless
    "sandbox" let name:str in
        argc for i in
            i argv@ dup strlen let arg n in
                arg n memzero
                i 0 == n name.len >= and if arg name memcpy 2drop end
            end
        end
        # PR_SET_NAME
        15 name drop as int __prctl drop
    end
end

# No rights any more, and no way to get them.
[* | r:__Run] -> [*]
word __powerless
    let r:__Run in
        # PR_CAPBSET_DROP, up to the last one this kernel has
        64 for cap in
            24 cap __prctl dup EINVAL neg == if drop break end
            r "cannot give up its rights" 0 as ptr __need drop
        end
        # PR_SET_SECUREBITS: being user 0 means nothing, no rights are kept or handed on, all of it locked
        28 0xEF __prctl r "cannot give up its rights" 0 as ptr __need drop
        # PR_CAP_AMBIENT, PR_CAP_AMBIENT_CLEAR_ALL
        47 4 __prctl r "cannot give up its rights" 0 as ptr __need drop
        # version 3 of the struct, and three sets with nothing in them
        r.buf@ 32 memzero
        r.buf@ 0x20080522 u32!
        r.buf@ r.buf@ 8 + syscall.capset r "cannot give up its rights" 0 as ptr __need drop
        # PR_SET_NO_NEW_PRIVS
        38 1 __prctl r "cannot give up its rights" 0 as ptr __need drop
        # PR_SET_DUMPABLE: this process is a copy of the program, with its secrets; nobody inside looks into it
        4 0 __prctl r "cannot hide its memory" 0 as ptr __need drop
        # SECCOMP_SET_MODE_FILTER
        1 0 r.filter_prog@ syscall.seccomp r "cannot filter system calls" 0 as ptr __need drop
    end
end

# The limits for each process, never above those the program has itself.
[* | r:__Run] -> [*]
word __set_limits
    let r:__Run in
        r.sb@ let sb:Sandbox in
            __LIMITS for which in
                which sb.limits@[] let n in
                    n 0 >= if
                        0 which 0 as ptr r.buf@ syscall.prlimit64 r "cannot read a limit" 0 as ptr __need drop
                        # (one more process: the first one)
                        which __RLIMIT_NPROC == if 1 n+! end
                        # (no limit is -1)
                        r.buf@ 8 + @ let most in
                            n which __RLIMIT_CPU == if 1 + end
                            most 0 >= if most min end
                            r.buf@ 8 + swap !
                            r.buf@ n r.buf@ 8 + @ min !
                        end
                        0 which r.buf@ 0 as ptr syscall.prlimit64 r "cannot set a limit" 0 as ptr __need drop
                    end
                end
            end
        end
    end
end

# In the program's process: becomes the program.
[* | r:__Run] -> [*]
word __become
    let r:__Run in
        syscall.setsid r "cannot make a session" 0 as ptr __need drop
        r __set_limits
        # (CLOSE_RANGE_CLOEXEC: what failed can still be told)
        3 4294967295 4 syscall.close_range r "cannot close the program's files" 0 as ptr __need drop
        r.sb@ Sandbox.probe@ if 0 __leave end
        # SIG_SETMASK: none blocked
        r.buf@ 0 !
        2 r.buf@ 0 as ptr 8 syscall.rt_sigprocmask r "cannot unblock signals" 0 as ptr __need drop
        # as a shell looks for it: the next folder when there is none here, or none that may be run
        ENOENT neg let res in
            r.tries@ da_len for i in
                r.tries@ i da_get r.argv@ r.env@ syscall.execve
                dup ENOENT neg == over ENOTDIR neg == or if
                    drop
                else
                    dup res! EACCES neg != if break end
                end
            end
            res r "cannot run" r.argv@ @ __need drop
        end
        127 __leave
    end
end

const __GRACE_NS 2000000000

# Waits for the program and for those nobody waits for; its exit code ends all.
[*, r:__Run, main:int | signals:int] -> [*]
word __watch
    0 0 0 let r:__Run main signals until why status in
        # two struct pollfd
        r.buf@ 128 + r.parent@ u32! r.buf@ 132 + POLLIN u32!
        r.buf@ 136 + signals u32! r.buf@ 140 + POLLIN u32!
        begin
            r.buf@ 128 + 2
            until 0 == if -1 else until monotonic_ns - 1000000 / 1 + 0 max end
            syscall.poll drop
            # the program is gone
            r.buf@ 134 + u16@ if 137 __leave end
            until 0 != and-if monotonic_ns until >= end if 128 why + __leave end
            r.buf@ 142 + u16@ if
                # struct signalfd_siginfo: the signal, and at 12 who sent it
                signals r.buf@ 128 syscall.read 128 == if
                    r.buf@ u32@ r.buf@ 12 + u32@ let sig sender in
                        sig SIGCHLD == if
                            begin
                                -1 &status WNOHANG 0 as ptr syscall.wait4 let pid in
                                    pid 0 <= if break end
                                    pid main == if status 4294967295 band exit_code __leave end
                                end
                            again
                        elif sender 0 == sig is? [SIGTERM | SIGINT | SIGHUP | SIGQUIT | SIGUSR1 | SIGUSR2 | SIGCONT] and if
                            # (0: from outside.  All of the program's group gets it.)
                            0 main - sig syscall.kill drop
                            sig is? [SIGTERM | SIGINT | SIGHUP | SIGQUIT] until 0 == and if
                                sig why! monotonic_ns __GRACE_NS + until!
                            end
                        end
                    end
                end
            end
        again
    end
end

# All of the first process.
[*, r:__Run, in_fd:int, out_fd:int | err_fd:int] -> [*]
word __first
    let r:__Run in_fd out_fd err_fd in
        # every signal is held back, for the signalfd: of those that are not, pid 1 gets none
        r.buf@ -1 !
        2 r.buf@ 0 as ptr 8 syscall.rt_sigprocmask r "cannot block signals" 0 as ptr __need drop
        # (a program that ignores SIGCHLD would never see its children end)
        r.buf@ 32 memzero
        SIGCHLD r.buf@ 0 as ptr 8 syscall.rt_sigaction r "cannot watch its processes" 0 as ptr __need drop
        r in_fd out_fd err_fd __only_stdio
        r "/proc/self/uid_map" drop r.map@ r.map_len@ "the user namespace has no rights here, cannot write" __proc_write
        r "/proc/self/setgroups" drop "deny" "cannot write" __proc_write
        r "/proc/self/gid_map" drop r.gid_map@ r.gid_map_len@ "cannot write" __proc_write
        r.procs@ if r r.procs@ "0" "cannot enter the cgroup by" __proc_write end
        # (now, so that its root is the one it is in)
        __CLONE_NEWCGROUP syscall.unshare r "cannot make a cgroup namespace" 0 as ptr __need drop
        r __files
        r.sb@ Sandbox.network@ not if r __loopback end
        "sandbox" syscall.sethostname r "cannot set its host name" 0 as ptr __need drop
        syscall.setsid r "cannot make a session" 0 as ptr __need drop
        __nameless
        r __powerless
        r.cwd@ syscall.chdir r "cannot go to" r.cwd@ __need drop
        # PR_SET_PDEATHSIG, for cmd_tied
        r.tied@ if 1 SIGKILL __prctl r "cannot tie it to the program" 0 as ptr __need drop end
        r.buf@ -1 !
        -1 r.buf@ 8 O_CLOEXEC syscall.signalfd4 r "cannot watch its processes" 0 as ptr __need
        0 r.buf@ O_CLOEXEC syscall.pipe2 r "cannot make a pipe" 0 as ptr __need drop
        r.buf@ u32@ r.buf@ 4 + u32@ let signals main told tell in
            syscall.fork r "cannot start a process" 0 as ptr __need main!
            main 0 == if
                tell r.report!
                r __become
            end
            tell syscall.close drop
            0 2 0 syscall.close_range r "cannot close the program's files" 0 as ptr __need drop
            # its end of the pipe is closed when it has become the program, or a failure comes
            told r.buf@ __Failure.size syscall.read let n in
                n 0 != if
                    n __Failure.size == if
                        r.report@ r.buf@ n syscall.write drop
                    else
                        r EIO neg "cannot start a process" 0 as ptr __tell
                    end
                    127 __leave
                end
            end
            told syscall.close drop
            r 0 "" 0 as ptr __tell
            r.report@ syscall.close drop
            r main signals __watch
        end
    end
end

# ---------------------------------------------------------------------------
#  In the program
# ---------------------------------------------------------------------------

# The variables a command in a sandbox starts with (hfree the array).
[*] -> [* | own env:ptr]
word __clean_env
    7 cells halloc let env in
        env "PATH=/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin" drop !
        env 8 + "HOME=/tmp" drop !
        env 16 + "USER=user" drop !
        env 24 + "LOGNAME=user" drop !
        env 32 + "SHELL=/bin/sh" drop !
        env 40 + "LANG=C.UTF-8" drop !
        env 48 + 0 !
        env
    end
end

# Where the program may be: the name itself when it has a '/', else in each folder of the PATH inside.
[*, name:str | env:ptr] -> [* | own tries:List(any)]
word __tries
    8 da_new let name:str env tries in
        name '/' index_of_byte 0 >= name.len 0 == or if tries name __cstr da_push ret end
        "/usr/bin:/bin" let path:str in
            begin
                env @ 0 == if break end
                env @ dup strlen let v:str in v "PATH=" starts_with? if v.ptr 5 + v.len 5 - path! end end
                8 env+!
            again
            path ':' split_char let dirs in
                dirs strlist_len for i in
                    dirs i strlist_get dup 0 == if 2drop "." end
                    name path_join let full:str in tries full __cstr da_push tries! full str_free end
                end
                dirs strlist_free
            end
        end
        tries
    end
end

# "1000 1000 1\n": the one user, or group, that there is.
[*, inside:int | outside:int] -> [*, own text:ptr | len:int]
word __id_map
    let inside outside in
        48 strbuf_new inside strbuf_append_int " " strbuf_append outside strbuf_append_int " 1\n" strbuf_append strbuf_detach
    end
end

[*, cmd:ptr | sb:Sandbox] -> [* | own r:__Run]
word __run_new
    __Run.size halloc as __Run let cmd sb:Sandbox r:__Run in
        r __Run.size memzero
        sb r.sb!
        cmd 64 + @ r.tied!
        sb.uid@ syscall.geteuid __id_map r.map_len! r.map!
        sb.uid@ syscall.getegid __id_map r.gid_map_len! r.gid_map!
        sb.cgroup@ if
            sb.cgroup@ dup strlen "/cgroup.procs" str_cat let path:str in path __cstr r.procs! path str_free end
        end
        cmd 32 + @ if cmd 32 + @ strbuf_data else "/" drop end r.cwd!
        cmd _cmd_argv r.argv!
        __clean_env let base in
            cmd base _cmd_envp_from r.env!
            r.env@ base != if base hfree end
        end
        r.argv@ @ dup strlen r.env@ __tries r.tries!
        __filter r.filter!
        # struct sock_fprog: how many instructions, and where
        16 halloc r.filter_prog!
        r.filter_prog@ r.filter@ strbuf_len 8 / !
        r.filter_prog@ 8 + r.filter@ strbuf_data !
        512 halloc r.buf!
        r
    end
end

[* | r:__Run] -> [*]
word __run_free
    let r:__Run in
        r.map@ hfree r.gid_map@ hfree
        r.procs@ if r.procs@ hfree end
        r.argv@ hfree r.env@ hfree
        r.tries@ da_len for i in r.tries@ i da_get hfree end
        r.tries@ da_free
        r.filter@ strbuf_free r.filter_prog@ hfree
        r.buf@ hfree
        r hfree
    end
end

# Notes what failed, with the error in words, and why that may be; leaves the error.
[*, cmd:ptr, err:Err, what:str | name:ptr] -> [*, pid:Pid | err:Err]
word __failed
    let cmd err what:str name in
        96 strbuf_new what strbuf_append
        name if " " strbuf_append name dup strlen strbuf_append end
        ": " strbuf_append err strerror strbuf_append
        err EPERM neg == err EACCES neg == or if
            "/proc/sys/kernel/apparmor_restrict_unprivileged_userns" file_read ignore let on:str in
                on "1" starts_with? if " (kernel.apparmor_restrict_unprivileged_userns is on)" strbuf_append end
                on str_free
            end
        end
        err ENOSYS neg == if " (Linux 5.12 or later is needed)" strbuf_append end
        let text in cmd text strbuf_str _cmd_error! text strbuf_free end
        0 as Pid err
    end
end

# A descriptor that is none of the first three, which are the command's (closed on exec).
[* | fd:Fd] -> [* | fd:int]
word __above_stdio
    as int let fd in
        fd 0 < if fd ret end
        # F_DUPFD_CLOEXEC
        fd 1030 3 syscall.fcntl fd syscall.close drop
    end
end

# How process.sl starts a command that has a sandbox.
[*, cmd:ptr, in_fd:Fd, out_fd:Fd | err_fd:Fd] -> [*, pid:Pid | err:Err]
word __start
    let cmd in_fd out_fd err_fd in
        cmd _cmd_start_data as Sandbox let sb:Sandbox in
            cmd "" _cmd_error!
            sb.wrong@ if cmd sb.wrong@ strbuf_str _cmd_error! EINVAL fail-ret end
            # (root inside is another user, but files of root's in /proc/sys would be its own)
            syscall.geteuid 0 == if cmd "a sandbox is not for root: become another user first" _cmd_error! EPERM fail-ret end
            open_pipe getpid pidfd_open let told tell err me err2 in
                err if cmd err "cannot watch over the start" 0 as ptr __failed me if me close ignore end ret end
                err2 if cmd err2 "cannot watch over the start" 0 as ptr __failed told close ignore tell close ignore ret end
                told __above_stdio tell __above_stdio me __above_stdio
            let told tell me in
                defer
                    told 0 >= if told syscall.close drop end
                    tell 0 >= if tell syscall.close drop end
                    me 0 >= if me syscall.close drop end
                end
                told tell min me min let bad in
                    bad 0 < if cmd bad as Err "cannot watch over the start" 0 as ptr __failed ret end
                end
                cmd sb __run_new let r:__Run in
                    defer r __run_free end
                    tell r.report! me r.parent!
                    __CLONE_NEWUSER __CLONE_NEWNS bor __CLONE_NEWPID bor __CLONE_NEWIPC bor __CLONE_NEWUTS bor
                    sb.network@ not if __CLONE_NEWNET bor end SIGCHLD bor
                    0 0 0 0 syscall.clone let pid in
                        pid 0 == if r in_fd as int out_fd as int err_fd as int __first end
                        pid 0 < if
                            cmd pid
                            pid neg match
                                [EPERM] => "user namespaces are turned off here (kernel.unprivileged_userns_clone, a container or a chroot)"
                                [ENOSPC] => "no more user namespaces may be made here (user.max_user_namespaces)"
                                [EINVAL] => "this kernel has no user namespaces"
                                [_] => "cannot make the namespaces"
                            end
                            0 as ptr __failed ret
                        end
                        tell syscall.close drop -1 tell!
                        begin
                            told r.buf@ __Failure.size syscall.read
                            dup EINTR neg != if break end drop
                        again
                        let n in
                            r.buf@ as __Failure let f:__Failure in
                                n __Failure.size == and-if f.err@ 0 == end if pid as Pid 0 ret end
                                pid as Pid 0 waitpid ignore 2drop
                                n __Failure.size == if
                                    cmd f.err@ as Err f.what@ f.name@ __failed
                                else
                                    cmd EIO neg "the sandbox ended while it was made" 0 as ptr __failed
                                end
                            end
                        end
                    end
                end
            end
        end
    end
    end
end

# Has the command run in the sandbox, which has to live until it has started.
[*, cmd:ptr | sb:Sandbox] -> [* | cmd:ptr]
word cmd_sandbox &__start swap _cmd_start_by end

# Whether sandboxes work on this machine, tried with one that is empty; when not, why (str_free).
[*] -> [*, own why:str | ok:bool]
word sandbox_works?
    sandbox_new let sb:Sandbox in
        1 sb.probe!
        "true" cmd_new sb cmd_sandbox let cmd in
            cmd cmd_run let code in
                cmd cmd_error str_copy code 0 ==
            end
            cmd cmd_free
        end
        sb sandbox_free
    end
end
must-use
