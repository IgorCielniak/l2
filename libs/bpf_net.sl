# bpf_net - how many bytes each program sends and receives over the network
#
#   import libs/bpf_net.sl
#   net_watch if bpf_error eputs ... end     # from now on (root, a kernel from 6.3)
#   pid net_use                              # sent received found?
#   q( ... ) net_each                         # all of them
#   pid net_forget                           # it ended: makes room
#   net_unwatch
#
# Two BPF programs (bpf.sl) at the places where the kernel says what a send and a
# receive gave: tcp and udp, IPv4 and IPv6, whatever system call it was.  Bytes are
# those the program gave and got, without the headers, and what was sent again
# counts once.  Not seen: what a program received with splice from a tcp socket,
# and what the kernel itself sends (a network disk's).

import bpf.sl

bpf-license "GPL"

struct NetUse
    field sent int
    field received int
end

# By process.  More processes than this that use the network at once are counted as
# lost (net_lost).
bpf-map _net_uses hash u32 NetUse 16384

# The record of sock/sock_send_length and sock/sock_recv_length.
struct _SockLength
    field common int
    field sk ptr
    field family u16
    field protocol u16
    field ret i32               # the bytes, or a negative errno
    field flags i32
end

#_net_bytes [* | e:_SockLength] -> [* | n:int]
# The bytes of a send or receive that counts, else 0.
word _net_bytes
    let e in
        e _SockLength.family@ dup 2 != swap 10 != and if 0 ret end
        e _SockLength.ret@ 0 max
    end
end

#_net_on_send [* | ctx:ptr] -> [* | n:int]
word _net_on_send
    as _SockLength _net_bytes let n in
        n if
            bpf_pid let pid in &pid _net_uses bpf_at end
            dup if NetUse.sent.addr n atomic_add drop else drop end
        end
    end
    0
end bpf-program "tracepoint/sock/sock_send_length"

#_net_on_receive [* | ctx:ptr] -> [* | n:int]
word _net_on_receive
    as _SockLength dup _net_bytes let e n in
        # (MSG_PEEK reads the same bytes again later; MSG_ERRQUEUE gives back what
        #  was sent)
        e _SockLength.flags@ 0x2002 band if 0 n! end
        n if
            bpf_pid let pid in &pid _net_uses bpf_at end
            dup if NetUse.received.addr n atomic_add drop else drop end
        end
    end
    0
end bpf-program "tracepoint/sock/sock_recv_length"

#_net_outside? [*] -> [* | flag:flag]
# Whether process numbers here are those of the whole machine, which are the ones
# a BPF program sees.
word _net_outside?
    64 alloc let at in
        "/proc/self/ns/pid" drop at 63 syscall.readlink let n in
            at n 0 max "pid:[4026531836]" streq
        end
        at 64 free
    end
end

#net_watch [*] -> [* | res:int]
# Starts counting: 0, or a negative errno; net_why is that in few words, and
# bpf_error in more.
word net_watch
    _net_outside? not if EXDEV neg ret end
    _net_on_send_bpf bpf_attach dup 0 < if ret end drop
    _net_on_receive_bpf bpf_attach dup 0 < if net_unwatch end
end
must-use

#net_why [* | err:int] -> [* | s:str]
# Why net_watch failed, in few words.
word net_why
    abs let e in
        e EPERM == e EACCES == or if "needs root"
        elif e EXDEV == if "not in a container"
        elif e ENOENT == if "/sys/kernel/tracing/events" drop 0 syscall.access if "needs tracefs" else "needs Linux 6.3" end
        elif e ENOSYS == e EINVAL == or if "this kernel cannot"
        else e errno_name end
    end
end

#net_unwatch [*] -> [*]
word net_unwatch _net_on_send_bpf bpf_detach _net_on_receive_bpf bpf_detach end

#net_use [* | pid:Pid] -> [*, sent:int, received:int | found:flag]
# What the process sent and received since net_watch, or since it began.
word net_use
    let pid in
        &pid _net_uses bpf_find dup if dup NetUse.sent@ swap NetUse.received@ 1 else drop 0 0 0 end
    end
end

#net_each [* | body:Quot] -> [*]
# Calls body [*, pid:Pid, sent:int | received:int] -> [*] for each process.
word net_each
    let body in
    q( body | swap u32@ swap dup NetUse.sent@ swap NetUse.received@ body @ qcall ) let q in
        _net_uses q bpf_each q qfree
    end
    end
end

#net_there? [* | pid:Pid] -> [* | flag:flag]
# Whether there is a process of this number.
word net_there?
    "/proc/%d" sprintf let path:str in path.ptr 0 syscall.access 0 == path str_free end
end

#net_forget [* | pid:Pid] -> [*]
# Takes the process out: when it ended, for its number may be given again.
word net_forget let pid in &pid _net_uses bpf_delete drop end end

#net_lost [*] -> [* | n:int]
# How many sends and receives were not counted for want of room.
word net_lost _net_uses bpf_lost end
