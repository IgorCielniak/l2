# The program that test_sandbox.sl runs in its sandboxes: it tries to get out, and prints what
# the kernel said, a line for each try.  It needs no library, so it runs in an empty sandbox.
# Outside of one it does nothing: it looks at the name of process 1 first.
#
#   inside calls | fds | pid1 | int80 | tcp PORT | abstract NAME | forks N | memory MB | spin

import stdlib.sl
import core/linux.sl
import str.sl
import fs.sl
import fmt.sl
import hma.sl
import net.sl
import process.sl
import time.sl

[*, res:any, name:ptr | name_len:int] -> [*]
word said
    let res name:str in
        1 as Fd name write_all ignore " " write_buf res as int puti cr
    end
end

# Whether process 1 is a sandbox's.
[*] -> [* | bool]
word in-sandbox?
    "/proc/1/comm" file_read let text:str ok in
        ok text "sandbox\n" streq and
        text str_free
    end
end

# What a 32-bit program's getpid says.
[*] -> [* | res:int:rax]
:asm call-32 {
    push rbx
    mov eax, 20
    int 0x80
    pop rbx
}
;

[*] -> [*]
word calls
    4096 halloc let b in
        b 4096 memzero
        "none" drop "/tmp" drop "tmpfs" drop 0 0 syscall.mount "mount" said
        0 as ptr "/" drop 0 as ptr 0x1020 0 as ptr syscall.mount "remount-root" said
        0 as ptr "/shown" drop 0 as ptr 0x1020 0 as ptr syscall.mount "remount-shown" said
        "/proc" drop 2 syscall.umount2 "umount" said
        "/" drop "/" drop syscall.pivot_root "pivot_root" said
        "/tmp" drop syscall.chroot "chroot" said
        0x10000000 syscall.unshare "unshare-user" said
        0x20000 syscall.unshare "unshare-mount" said
        0x10000011 0 0 0 0 syscall.clone dup 0 == if 0 exit end "clone-user" said
        b 88 syscall.clone3 "clone3" said
        0 0 syscall.setns "setns" said
        AT_FDCWD "/" drop 1 syscall.open_tree "open_tree" said
        "tmpfs" drop 0 syscall.fsopen "fsopen" said
        AT_FDCWD "/" drop 0 b 32 syscall.mount_setattr "mount_setattr" said
        AT_FDCWD b 0 syscall.open_by_handle_at "open_by_handle_at" said
        0 -3 0 0 0 syscall.keyctl "keyctl" said
        "user" drop "a" drop "b" drop 1 -3 syscall.add_key "add_key" said
        "user" drop "a" drop 0 0 syscall.request_key "request_key" said
        0 b 64 syscall.bpf "bpf" said
        b 0 -1 -1 0 syscall.perf_event_open "perf_event_open" said
        1 syscall.userfaultfd "userfaultfd" said
        4 b syscall.io_uring_setup "io_uring_setup" said
        0 0x5412 b syscall.ioctl "TIOCSTI" said
        0 0x100005412 b syscall.ioctl "TIOCSTI-high" said
        0 0x541C b syscall.ioctl "TIOCLINUX" said
        40 1 0 syscall.socket "vsock" said
        38 5 0 syscall.socket "af_alg" said
        AF_INET 3 1 syscall.socket "raw" said
        AF_INET SOCK_STREAM 0 syscall.socket 0 min "inet" said
        "/tmp/node" drop 0x2180 0x103 syscall.mknod "mknod" said
        39 0x40000000 bor syscall0 "x32" said
        0 syscall.setuid "setuid" said
        0 syscall.setgid "setgid" said
        0 b syscall.setgroups "setgroups" said
        "x" syscall.sethostname "sethostname" said
        # (allowed: a build may do it)
        syscall.fork dup 0 == if drop 0 0 0 0 syscall.ptrace neg exit end
        as Pid wait_code "ptrace" said
        b hfree
    end
end

# Descriptors that are open beside the first three.
[*] -> [*]
word fds
    0 let n in
        3 4096 range i in i F_GETFD 0 syscall.fcntl 0 >= if 1 n+! end end
        n "open" said
    end
end

# The first process is a copy of the program outside: nothing of it may be read.
[*] -> [*]
word pid1
    "/proc/1/environ" drop 0 0 syscall.open "environ" said
    "/proc/1/mem" drop 0 0 syscall.open "mem" said
    "/proc/1/maps" drop 0 0 syscall.open "maps" said
    "/proc/1/root/etc" drop 0 0 syscall.open "root" said
    "/proc/1/fd" drop 0 0 syscall.open "fd" said
    16 1 0 0 syscall.ptrace "attach" said
    1 SIGKILL syscall.kill "kill" said
    1 SIGTERM syscall.kill "term" said
    1 SIGSTOP syscall.kill "stop" said
    2300 sleep_ms
    "alive" puts
end

# A unix socket by its name in the abstract space.
[* | name:str] -> [* | res:int]
word abstract
    128 halloc let name:str sa in
        sa 128 memzero
        sa AF_UNIX u16! sa 3 + name memcpy 2drop
        AF_UNIX SOCK_STREAM 0 syscall.socket sa 3 name.len + syscall.connect
    end
end

# Starts so many processes that wait, as far as it may.
[* | n:int] -> [*]
word forks
    0 let n made in
        n for i in
            fork let pid in
                pid as int 0 == if 5000 sleep_ms 0 exit end
                pid as int 0 < if pid "refused" said break end
                1 made+!
            end
        end
        made "made" said
    end
end

[* | mb:int] -> [*]
word memory
    let mb in
        0 mb 1048576 * 3 34 -1 0 mmap as int let p in
            p 0 < if p "mmap" said ret end
            mb 256 * for i in p i 4096 * + as ptr 1 ! end
            "touched" puts
        end
    end
end

word main
    in-sandbox? not if "this is for the inside of a sandbox only" puts 3 ret end
    argc 2 < if 2 ret end
    1 argv@ dup strlen argc 2 > if 2 argv@ dup strlen else "" end let what:str arg:str in
        what "calls" streq if calls
        elif what "fds" streq if fds
        elif what "pid1" streq if pid1
        elif what "int80" streq if call-32 "int80" said
        elif what "tcp" streq if 2130706433 arg parse_int drop tcp_connect as int 0 min "tcp" said
        elif what "abstract" streq if arg abstract "abstract" said
        elif what "forks" streq if arg parse_int drop forks
        elif what "memory" streq if arg parse_int drop memory
        elif what "spin" streq if begin again
        else 2 ret end
    end
    0
end
