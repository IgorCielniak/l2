# bpf_guest - the /init of the small machine in which test_bpf.sl tries bpf.sl with
# a real kernel: it mounts what it needs, runs its tests, says for each "ok NAME" or
# "BAD NAME: ...", and turns the machine off.  With a program at /then it runs that
# at the end, with what the kernel is given as `then=` for its arguments.
#
# On another machine it does nothing: it is to be process 1.

import ../../stdlib/stdlib.sl
import ../../stdlib/linux.sl
import ../../stdlib/process.sl
import ../../stdlib/fs.sl
import ../../stdlib/str.sl
import ../../stdlib/fmt.sl
import ../../stdlib/time.sl
import ../../stdlib/net.sl
import ../../stdlib/gvars.sl
import ../../libs/bpf.sl
import ../../libs/bpf_net.sl
import ../../libs/l2top.sl
import ../../libs/l2top_net.sl

bpf-license "GPL"

global keys                         # how many bpf_each gave

#say [* | s:str] -> [*]
# Writes a text made by sprintf.
word say 2dup puts str_free end

#told [*, name:str | ok:flag] -> [*]
word told let name:str ok in name ok if "ok %s" else "BAD %s" end sprintf say end end

#mounted [*, dir:str | type:str] -> [*]
word mounted
    let dir:str type:str in
        dir.ptr 493 syscall.mkdir drop
        type.ptr dir.ptr type.ptr 0 0 syscall.mount 0 < if type "BAD mount %s" sprintf say end
    end
end

#lo_up [*] -> [*]
word lo_up
    AF_INET SOCK_DGRAM 0 syscall.socket let s in
        40 alloc let r in
            r 40 memzero r "lo" memcpy 2drop
            r 16 + 0x49 u16!
            s 0x8914 r syscall.ioctl 0 < if "BAD lo" puts end
            r 40 free
        end
        s syscall.close drop
    end
end

#programs [*] -> [* | n:int]
# How many BPF programs the kernel has.
word programs
    16 alloc 0 let at n in
        at 16 memzero
        while 11 at 16 syscall.bpf 0 >= do
            n 1 + n!
            at at 4 + u32@ u32!
        end
        at 16 free
        n
    end
end

# ---- 1: system calls of each process -------------------------------------------------

bpf-map calls hash u32 int 1024

#on_call [* | ctx:ptr] -> [* | n:int]
word on_call
    drop
    bpf_pid let pid in 1 &pid calls bpf_add_at end
    0
end bpf-program "tracepoint/raw_syscalls/sys_enter"

#test_calls [*] -> [*]
word test_calls
    on_call_bpf bpf_attach if bpf_error puts "calls" 0 told ret end
    fork dup 0 == if
        drop 1000 for syscall.getppid drop end 0 exit
    end
    let pid in
        pid wait_code ignore
        &pid calls bpf_find dup if @ end let n in
            n "calls: %d for 1000" sprintf say
            "calls" n 1000 >= n 1010 <= and told
        end
    end
    bpf_close
end

# ---- 2: bytes of each process --------------------------------------------------------

const TCP_BYTES 1234567
const UDP_BYTES 777
const UDP_COUNT 100

#talk [*, fd:Fd, n:int | at:ptr] -> [*]
# Sends n bytes, 5000 at a time.
word talk
    let fd n at in
        while n 0 > do
            fd at n 5000 min sock_send dup 0 <= if drop break end n swap - n!
        end
    end
end

#test_net [*] -> [*]
word test_net
    net_watch if bpf_error puts "net" 0 told ret end
    127 0 0 1 ipv4 let ip in
        ip 5000 4 tcp_listen ip 5001 udp_bind let server udp in
            65536 alloc let buf in
                # one sends, by tcp and udp
                fork dup 0 == if
                    drop
                    ip 5000 tcp_connect let c in c TCP_BYTES buf talk c buf 100 sock_recv ignore c syscall.close drop end
                    16 alloc let sa in
                        sa ip 5001 sockaddr_in!
                        AF_INET SOCK_DGRAM sock_open let u in
                            UDP_COUNT for u buf UDP_BYTES sa sock_sendto ignore end
                        end
                    end
                    0 exit
                end
                # another receives, and answers with 50 bytes
                fork dup 0 == if
                    drop
                    server tcp_accept let c in
                        TCP_BYTES let left in
                            # (it looks at some of it first)
                            c buf 100 2 0 0 syscall.recvfrom drop
                            while left 0 > do c buf 65536 sock_recv dup 0 <= if drop break end left swap - left! end
                        end
                        c buf 50 sock_send ignore
                    end
                    UDP_COUNT for udp buf 65536 sock_recv ignore end
                    0 exit
                end
                let sender receiver in
                    receiver wait_code ignore sender wait_code ignore
                    sender net_use drop let sent got in
                        sent got "net, the sender: sent %d received %d" sprintf say
                        "net sender" sent TCP_BYTES UDP_BYTES UDP_COUNT * + == got 50 == and told
                    end
                    receiver net_use drop let sent got in
                        sent got "net, the receiver: sent %d received %d" sprintf say
                        "net receiver" got TCP_BYTES UDP_BYTES UDP_COUNT * + == sent 50 == and told
                    end
                    "net quiet" 1 net_use nip nip not told
                    sender net_forget "net forgotten" sender net_use nip nip not told
                end
            end
        end
    end
    bpf_close
end

# ---- 3: what the kernel refuses ---------------------------------------------------------

struct Four
    field a int
    field b int
end
bpf-map fours array Four 4

#not_tested [* | ctx:ptr] -> [* | n:int]
word not_tested
    drop
    0 let k in &k fours bpf_find Four.b@ end
end bpf-program "raw_tracepoint/sys_enter"

#too_far [* | ctx:ptr] -> [* | n:int]
word too_far
    8 + @ let i in
        0 let k in
            &k fours bpf_find dup if i 8 * + @ else drop 0 end
        end
    end
end bpf-program "raw_tracepoint/sys_enter"

#no_end [* | ctx:ptr] -> [* | n:int]
word no_end
    8 + @ let n in while n 5 != do n 3 * n! end end
    0
end bpf-program "raw_tracepoint/sys_enter"

#no_field [* | ctx:ptr] -> [* | n:int]
word no_field 4096 + @ end bpf-program "tracepoint/raw_syscalls/sys_enter"

#a_number [* | ctx:ptr] -> [* | n:int]
word a_number 8 + @ @ end bpf-program "raw_tracepoint/sys_enter"

#refused [*, name:str, p:BpfProg | why:str] -> [*]
word refused
    let name:str p why:str in
        "refused " name str_cat let what:str in
            p bpf_attach 0 >= if "it was taken" puts what 0 told ret end
            bpf_error puts
            what bpf_error why contains? told
        end
    end
end

#test_refused [*] -> [*]
word test_refused
    "not_tested" not_tested_bpf "dup if" refused
    "too_far" too_far_bpf "no limit" refused
    "no_end" no_end_bpf "loop" refused
    "no_field" no_field_bpf "past the end" refused
    "a_number" a_number_bpf "not an address" refused
    bpf_close
end

# ---- 4: nothing stays ----------------------------------------------------------------------

#test_gone [*] -> [*]
word test_gone
    programs let before in
        fork dup 0 == if
            drop net_watch if 1 exit end 1000 sleep_seconds 0 exit
        end
        let pid in
            0 let n in
                while programs before 2 + < n 100 < and do 50 sleep_ms n 1 + n! end
            end
            "loaded in another process" programs before 2 + == told
            pid 9 syscall.kill drop
            pid wait_code ignore
            # (the kernel frees them a little later)
            0 let n in while programs before > n 100 < and do 50 sleep_ms n 1 + n! end end
            "gone after kill -9" programs before == told
        end
    end
end

# ---- 5: rings, probes, full maps, cgroups -----------------------------------------------------

struct Seen
    field pid int
    field size int
    field name 16
end
bpf-map seen ring 65536
bpf-map returned percpu-array int 1
bpf-map few hash u32 int 4
bpf-map packets percpu-array int 2

#on_sendmsg [* | ctx:ptr] -> [* | n:int]
word on_sendmsg
    bpf_arg3 let size in
        Seen.size alloc let s in
            s bpf_pid Seen.pid!
            s size Seen.size!
            s Seen.name.addr 16 bpf_comm drop
            s Seen.size seen bpf_send drop
        end
    end
    0
end bpf-program "kprobe/tcp_sendmsg"

#on_sent [* | ctx:ptr] -> [* | n:int]
word on_sent
    bpf_result let n in 0 let k in n &k returned bpf_add_at end end
    0
end bpf-program "kretprobe/tcp_sendmsg"

#on_many [* | ctx:ptr] -> [* | n:int]
# As many keys as there are system calls.
word on_many
    8 + @ 65535 band let nr in 1 &nr few bpf_add_at end
    0
end bpf-program "raw_tracepoint/sys_enter"

#on_packet [* | ctx:ptr] -> [* | pass:int]
word on_packet
    u32@ let n in
        0 1 let k one in 1 &k packets bpf_add_at n &one packets bpf_add_at end
    end
    1
end bpf-program "cgroup/egress"

#each_seen [*, at:ptr | n:int] -> [*]
word each_seen
    drop let s in
        s Seen.name.addr dup strlen s Seen.size@ "seen: %s sends %d" sprintf say
        "ring" s Seen.size@ 4321 == s Seen.pid@ getpid == and told
    end
end

#test_more [*] -> [*]
word test_more
    on_sendmsg_bpf bpf_attach if bpf_error puts "kprobe" 0 told end
    on_sent_bpf bpf_attach if bpf_error puts "kretprobe" 0 told end
    on_packet_bpf "/sys/fs/cgroup" bpf_attach_cgroup if bpf_error puts "cgroup" 0 told end
    127 0 0 1 ipv4 5010 4 tcp_listen let server in
        127 0 0 1 ipv4 5010 tcp_connect let c in
            8192 alloc let buf in c buf 4321 sock_send ignore buf 8192 free end
            c syscall.close drop
        end
        server syscall.close drop
    end
    "ring one" seen q( each_seen ) bpf_receive 1 == told
    0 let k in "kretprobe" &k returned bpf_sum 4321 == told end
    0 1 let k one in
        &one packets bpf_sum &k packets bpf_sum "packets: %d, %d bytes" sprintf say
        "cgroup" &k packets bpf_sum 4 >= &one packets bpf_sum 4321 > and told
    end
    on_many_bpf bpf_attach if bpf_error puts "many" 0 told end
    syscall.getppid drop syscall.getuid drop syscall.getgid drop syscall.getppid drop syscall.sync drop
    0 keys! few q( 2drop 1 keys+! ) bpf_each
    "full" keys@ 4 == told
    few bpf_lost "few: %d lost" sprintf say
    "lost" few bpf_lost 0 > told
    bpf_close
end

# ---- `l2 top`: the numbers it shows ---------------------------------------------------------
# The time is given to top_read, a second for each, so a rate is the bytes exactly.

const CONNECTIONS 200

#sum_known [* | t:Top] -> [*, send:int | receive:int]
# What the processes in the table send and receive together.
word sum_known
    let t:Top in
        0 0 let sent received in
            t.procs@ ProcList.foreach let p:TopProc in
                sent p.send_rate@ + sent! received p.receive_rate@ + received!
            end end
            sent received
        end
    end
end

#serve [*, server:Fd, buf:ptr | go:Fd] -> [*]
# Takes all the connections, then reads 1000 bytes of each and answers with 100.
word serve
    let server buf go in
        CONNECTIONS 8 * alloc let fds in
            CONNECTIONS for i in server tcp_accept fds i 8 * + swap ! end
            CONNECTIONS for i in
                fds i 8 * + @ as Fd let c in
                    1000 let left in while left 0 > do c buf left sock_recv dup 0 <= if drop break end left swap - left! end end
                    c buf 100 sock_send ignore
                end
            end
        end
        go buf 1 syscall.write drop
        # (it stays, to be seen)
        begin 1000 sleep_ms again
    end
end

#test_top [*] -> [*]
word test_top
    "" 1000000000 top_open let t:Top in
        t top_net_open
        t.net_known@ not if t.net_why@ t.net_why_len@ puts "top" 0 told ret end
        65536 alloc 127 0 0 1 ipv4 let buf ip in
            # a server and a client with many connections at once
            0 let pair in &pair syscall.pipe drop &pair i32@ &pair 4 + i32@ end let done go in
                ip 5020 256 tcp_listen let server in
                    fork dup 0 == if drop server buf go serve 0 exit end
                    fork dup 0 == if
                        drop
                        CONNECTIONS 8 * alloc let fds in
                            CONNECTIONS for i in ip 5020 tcp_connect fds i 8 * + swap ! end
                            CONNECTIONS for i in fds i 8 * + @ as Fd buf 1000 sock_send ignore end
                            CONNECTIONS for i in
                                fds i 8 * + @ as Fd let c in
                                    100 let left in while left 0 > do c buf left sock_recv dup 0 <= if drop break end left swap - left! end end
                                end
                            end
                        end
                        go buf 1 syscall.write drop
                        begin 1000 sleep_ms again
                    end
                    let server_pid client_pid in
                        done buf 1 syscall.read drop done buf 1 syscall.read drop
                        t 2000000000 top_read
                        t server_pid top_find let p:TopProc in
                            CONNECTIONS p.send_rate@ p.receive_rate@ "top, a server with %d connections: sends %d, receives %d a second" sprintf say
                            "top server" p.receive_rate@ CONNECTIONS 1000 * == p.send_rate@ CONNECTIONS 100 * == and told
                        end
                        t client_pid top_find let p:TopProc in
                            "top client" p.send_rate@ CONNECTIONS 1000 * == p.receive_rate@ CONNECTIONS 100 * == and told
                        end
                        t 10 top_talkers let ps in "top talkers" ps ProcList.len 2 == told ps ProcList.free end
                        # nothing more: they are quiet
                        t 3000000000 top_read
                        "top quiet" t sum_known + 0 == told
                        # they end, and are no longer counted
                        client_pid 9 syscall.kill drop client_pid wait_code ignore
                        server_pid 9 syscall.kill drop server_pid wait_code ignore
                        t 4000000000 top_read
                        0 keys! q( drop drop drop 1 keys+! ) let q in q net_each q qfree end
                        "top room again" keys@ 0 == told
                        server syscall.close drop
                    end
                end
            end
            # a program that begins and ends between two reads
            ip 5021 udp_bind let udp in
                fork dup 0 == if
                    drop
                    16 alloc let sa in
                        sa ip 5021 sockaddr_in!
                        AF_INET SOCK_DGRAM sock_open let u in 50 for u buf 900 sa sock_sendto ignore end end
                    end
                    0 exit
                end
                wait_code ignore
                t 5000000000 top_read
                t.ended_send@ t.ended_receive@ "top, a program that ended: sent %d, received %d" sprintf say
                "top ended" t.ended_send@ 45000 == t.ended_receive@ 0 == and told
                t 6000000000 top_read
                "top ended once" t.ended_send@ 0 == told
                udp syscall.close drop
            end
            "top all counted" t.net_lost@ 0 == told
            buf 65536 free
        end
        t top_free
    end
    bpf_close
end

# ---- What it costs ----------------------------------------------------------------------------

#round_trips [*, udp:Fd, sa:ptr | buf:ptr] -> [* | ns:int]
# How long a send and a receive of a small packet take, the shortest of 10 rounds.
word round_trips
    let udp sa buf in
        0x7fffffff let best in
            10 for
                monotonic_ns
                2000 for udp buf 32 sa sock_sendto ignore udp buf 64 sock_recv ignore end
                monotonic_ns swap - 2000 / best min best!
            end
            best
        end
    end
end

#test_cost [*] -> [*]
# Says it, for a person: an emulated processor's times are only good to compare.
# Without and with the two programs in turn, for the machine is slower at first.
word test_cost
    127 0 0 1 ipv4 5030 udp_bind 16 alloc 64 alloc 0x7fffffff dup let udp sa buf plain counted in
        sa 127 0 0 1 ipv4 5030 sockaddr_in!
        4 for
            udp sa buf round_trips plain min plain!
            net_watch if bpf_error puts "cost" 0 told ret end
            udp sa buf round_trips counted min counted!
            bpf_close
        end
        plain counted "cost: a send and a receive take %d ns, counted %d ns" sprintf say
        udp syscall.close drop
    end
end

word main
    getpid 1 != if "bpf_guest.sl is the first program of a machine of its own (test_bpf.sl)" eputs 1 ret end
    "/proc" "proc" mounted "/sys" "sysfs" mounted "/dev" "devtmpfs" mounted
    "/sys/kernel/tracing" "tracefs" mounted "/sys/fs/cgroup" "cgroup2" mounted "/tmp" "tmpfs" mounted
    lo_up
    "guest up" puts
    test_calls
    test_net
    test_refused
    test_gone
    test_more
    test_top
    test_cost
    "/then" drop 1 syscall.access 0 == if
        "== then" puts
        "/then" cmd_new "HOME" "/tmp" cmd_env dup cmd_run drop cmd_free
    end
    "guest done" puts
    0xfee1dead 672274793 0x4321fedc 0 syscall.reboot drop
    0
end
