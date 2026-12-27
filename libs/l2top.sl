# l2top - the model of the system monitor (`l2 top`, tools/l2top.sl): what
# the machine does now and did in the last minutes
#
#   "" top_new let t:Top in
#       t monotonic_ns top_read               # the first look: no rates yet
#       1000 sleep_ms
#       t monotonic_ns top_read
#       t.cpu@ ...                            # 1000: every core at work
#       t.procs@ ProcList.foreach ... end
#       t top_free
#   end
#
# libs/proc.sl reads and parses, this file keeps the numbers of the read
# before and makes rates of them, tools/l2top.sl draws.  Nothing here knows
# of a screen or of the clock: the time is given, so a test can say how much
# of it passed.
#
# Where numbers come from is a list of sources (top_source): a name, how
# often it is read, and a quotation that reads it into the Top.  Another one
# (l2top_net.sl's, the network use of each process) is added the same way:
#
#   t "gpu" 2 q( read-gpu ) top_source        # [* | t:Top] -> [*], every 2nd read
#
# with t.dt@ the nanoseconds since that source was read last (0 the first
# time).  Its own state is its own business.
#
# Shares (of a processor, of the memory) are in thousandths, rates in bytes
# a second.
#
# A Top can also be a time that is over: l2top_history.sl fills one from its
# file (t.at is that time), and what draws or prints one need not know.

import stdlib.sl
import arr.sl
import str.sl
import strbuf.sl
import hma.sl
import quot.sl
import linux.sl
import fs.sl
import time.sl
import tz.sl
import containers.sl
import enum.sl
import json.sl
import float.sl
import process.sl
import errno.sl
import on_failure.sl
import ring.sl
import users.sl
import ./proc.sl

const TOP_HISTORY 600           # how many reads the charts go back
const TOP_PROC_HISTORY 64       # and those of one process

# ---------------------------------------------------------------------------
#  What is known
# ---------------------------------------------------------------------------

struct TopCore
    field id i64
    field busy i64              # the counters of the read before
    field total i64
    field use i64               # 0 to 1000
end
make TopCores Vec(TopCore)

struct TopDev                   # a disk or a partition
    field major i64
    field minor i64
    field name ptr
    field name_len i64
    field whole flag            # a disk of its own, not a part or a layer
    field read i64
    field written i64
    field read_rate i64
    field write_rate i64
    field seen i64
end
make TopDevs Vec(TopDev)

struct TopMount
    field major i64
    field minor i64
    field path ptr
    field path_len i64
    field type ptr
    field type_len i64
    field source ptr
    field source_len i64
    field size i64
    field used i64
    field available i64         # to a user who is not root
end
make TopMounts Vec(TopMount)

struct TopNet
    field name ptr
    field name_len i64
    field main flag             # counted in t.net_in and t.net_out
    field in_bytes i64
    field out_bytes i64
    field in_rate i64
    field out_rate i64
    field errors i64
    field seen i64
end
make TopNets Vec(TopNet)

struct TopUser
    field uid i64
    field name ptr
    field name_len i64
end
make TopUsers Vec(TopUser)

struct TopProc
    field pid Pid
    field parent Pid
    field start i64             # with the pid the process's own: a pid is used again
    field fd i64                # its stat file, open; -1: opened for each read
    field user TopUser*
    field state i64
    field nice i64
    field threads i64
    field memory i64
    field ticks i64             # the processor time it used
    field cpu i64               # now: 1000 is one core
    field name ptr
    field name_len i64
    field command ptr           # with its arguments
    field command_len i64
    # what it reads from disks and writes to them (when t.io)
    field io i64                # 0: not looked at yet, 1: known, -1: it is not told
    field read i64
    field written i64
    field read_rate i64         # -1: not known
    field write_rate i64
    # what it sends and receives over the network (l2top_net.sl)
    field send_rate i64         # -1: not known
    field receive_rate i64
    field seen i64
    field reads i64             # how often it was read
    field past u16 TOP_PROC_HISTORY     # cpu of the last reads
    # the tree
    field child TopProc*
    field next TopProc*
    field up TopProc*
    field depth i64
    field folded flag           # its children are not shown
    field placed flag
end
make ProcList Vec(TopProc)
make ProcMap Map(Pid TopProc)

struct TopSource
    field name ptr
    field name_len i64
    field every i64
    field last i64
    field read Quot*            # [* | t:Top] -> [*]
end
make TopSources Vec(TopSource)

struct Top
    field r ProcReader*
    field real flag             # the running machine, not a copy of its files
    field sources TopSources
    field reads i64
    field now i64
    field dt i64
    field io flag               # to read also each process's use of the disks
    field at i64                # a time that is over (Unix seconds), 0: now
    field span i64              # and how many seconds of it
    # the machine
    field host ptr
    field host_len i64
    field container ptr         # "lxc", "docker", ...; "" on a machine of its own
    field container_len i64
    field host_cpu flag         # in a container: the numbers are those of the
    field host_memory flag      # machine around it
    field uptime i64            # seconds
    field loads i64 3           # times 100
    # the processor
    field core_count i64
    field cores TopCores        # the first is all of them together
    field cpu i64
    # the memory
    field memory i64
    field memory_used i64
    field memory_cached i64
    field swap i64
    field swap_used i64
    # disks and network
    field devs TopDevs
    field mounts TopMounts
    field nets TopNets
    field disk_read i64
    field disk_write i64
    field net_in i64
    field net_out i64
    field net_known flag        # what each process sends and receives is known,
    field net_why ptr           # or in few words why not ("" when nobody asked)
    field net_why_len i64
    field ended_send i64        # bytes a second of those that ended since the read before
    field ended_receive i64
    field net_lost i64          # sends and receives that were not counted
    # processes
    field procs ProcList
    field pids ptr
    field by_pid ProcMap
    field users TopUsers
    field count i64
    field running i64
    field threads i64
    field open_files i64        # how many stat files are kept open,
    field open_most i64         # and may be
    # the last minutes
    field past_cpu Ring*
    field past_memory Ring*
    field past_swap Ring*
    field past_read Ring*
    field past_write Ring*
    field past_in Ring*
    field past_out Ring*
    field past_most Ring*       # the most of the processor in each, of a time that is over; else 0
end

# In a Ring: nothing is known of that time.
const TOP_UNKNOWN -1

#top_rate [*, now:int, before:int | dt:int] -> [* | rate:int]
# What a counter grew by in a second; 0 for one that began again.
word top_rate
    let now before dt in
        dt 1000000 / let ms in
            now before < ms 0 <= or if 0 ret end
            now before - 1000 * ms /
        end
    end
end

#top_share [*, part:int | whole:int] -> [* | n:int]
# In thousandths.
word top_share dup 0 <= if 2drop 0 else swap 1000 * over 2 / + swap / end end

# ---------------------------------------------------------------------------
#  The sources
# ---------------------------------------------------------------------------

#__top_keep [*, text:str, old:str] -> [* | text:str]
# A copy of the text in place of the old one, which is kept when it is the
# same.
word __top_keep
    let text:str old:str in
        old.ptr if text old streq if old ret end old str_free end
        text str_copy
    end
end

#__top_first_line [*, t:Top, path:str] -> [* | s:str]
# The first line of a small file as a new string, "" when it is not there.
word __top_first_line
    let t:Top path:str in t.r@ path proc_text drop scan_line 2drop trim str_copy end
end

#top_machine [* | t:Top] -> [*]
# The load, how long it runs, and once what kind of machine it is.
word top_machine
    let t:Top in
        t.reads@ 0 == if
            t "/proc/sys/kernel/hostname" __top_first_line t.host_len! t.host!
            t "/run/systemd/container" __top_first_line let name:str in
                name.len 0 == if
                    t.r@ "/.dockerenv" proc_text nip nip if name str_free "docker" str_copy name! end
                    t.r@ "/run/.containerenv" proc_text nip nip if name str_free "podman" str_copy name! end
                end
                name t.container_len! t.container!
            end
            t.container_len@ if
                1 t.host_cpu! 1 t.host_memory!
                # (lxcfs puts files with the container's own numbers over them)
                t.r@ "/proc/self/mountinfo" proc_text drop
                    q( t | let m:ProcMount in
                        m.path@ m.path_len@ "/proc/stat" streq if t @ 0 Top.host_cpu! end
                        m.path@ m.path_len@ "/proc/meminfo" streq if t @ 0 Top.host_memory! end
                    end ) let q in q proc_mounts q qfree end
            end
        end
        t.r@ "/proc/loadavg" proc_text drop proc_load 2drop
        let one five fifteen in t 0 one Top.loads![] t 1 five Top.loads![] t 2 fifteen Top.loads![] end
        t.r@ "/proc/uptime" proc_text drop proc_num 2drop t.uptime!
    end
end

#__top_core [*, t:Top | c:ProcCpu] -> [*]
word __top_core
    let t:Top c:ProcCpu in
        0 t.cores@ TopCores.foreach let k:TopCore in k.id@ c.id@ == if drop k end end end
        dup 0 == if
            drop TopCore.size halloc as TopCore let k:TopCore in
                k TopCore.size memzero c.id@ k.id!
                t.cores@ k TopCores.push t.cores!
                k
            end
        end
        as TopCore let k:TopCore in
            k.total@ if c.busy@ k.busy@ - 0 max c.total@ k.total@ - top_share 1000 min else 0 end k.use!
            c.busy@ k.busy! c.total@ k.total!
            c.id@ -1 == if k.use@ t.cpu! end
        end
    end
end

#top_processor [* | t:Top] -> [*]
word top_processor
    let t:Top in
        # (one that is switched off is not in the file)
        t.cores@ TopCores.foreach let k:TopCore in 0 k.use! end end
        t.r@ "/proc/stat" proc_text drop q( t | t @ swap __top_core ) let q in q proc_cpus q qfree end
        t.cores@ TopCores.len 1 - 0 max t.core_count!
        t.past_cpu@ t.cpu@ ring_push
    end
end

#top_memory [* | t:Top] -> [*]
# What /proc/meminfo says, or less when the container may not use it all.
word top_memory
    let t:Top in
        ProcMem.size halloc as ProcMem let m:ProcMem in
            m t.r@ "/proc/meminfo" proc_text drop ProcMem.parse drop
            m.total@ t.memory!  m.total@ m.available@ - t.memory_used!
            m.cached@ m.buffers@ + t.memory_cached!
            m.swap_total@ t.swap!  m.swap_total@ m.swap_free@ - 0 max t.swap_used!
            m hfree
        end
        # (the file is not there outside of a container, and is `max` in
        # one that has no limit)
        t.r@ "/sys/fs/cgroup/memory.max" proc_text drop proc_num 2drop let limit in
            limit 0 > limit t.memory@ < t.memory@ 0 == or and if
                limit t.memory! 0 t.host_memory!
                t.r@ "/sys/fs/cgroup/memory.current" proc_text drop proc_num 2drop t.memory_used!
                t.r@ "/sys/fs/cgroup/memory.stat" proc_text drop let s:str in
                    while s.len do
                        s scan_line s! scan_word let key:str value:str in
                            key "inactive_file" streq if
                                value proc_num 2drop let n in n t.memory_cached! t.memory_used@ n - 0 max t.memory_used! end
                            end
                        end
                    end
                end
            end
        end
        t.past_memory@ t.memory_used@ ring_push
        t.past_swap@ t.swap_used@ ring_push
    end
end

#__top_dev_free [* | d:TopDev] -> [*]
word __top_dev_free let d:TopDev in d.name@ d.name_len@ str_free d hfree end end

#__top_dev [*, t:Top | d:ProcDisk] -> [*]
word __top_dev
    let t:Top d:ProcDisk in
        0 t.devs@ TopDevs.foreach let v:TopDev in
            v.major@ d.major@ == v.minor@ d.minor@ == and if drop v end
        end end
        dup 0 == if
            drop TopDev.size halloc as TopDev let v:TopDev in
                v TopDev.size memzero
                d.major@ v.major! d.minor@ v.minor!
                d.name@ d.name_len@ str_copy v.name_len! v.name!
                # (a disk has a device below it; a part of one, a volume or
                # a loop has not, and its bytes are counted there again.
                # `cciss/c0d0` is `cciss!c0d0` there)
                "/sys/block/" v.name@ v.name_len@ str_cat let p:str in
                    t.r@ p proc_path let full:str in
                        full "/device" str_cat let device:str in
                            device file_mode 0 >= v.whole!
                            device str_free
                        end
                        full str_free
                    end
                    p str_free
                end
                t.devs@ v TopDevs.push t.devs!
                v
            end
        end
        as TopDev let v:TopDev in
            v.seen@ if
                d.read@ v.read@ t.dt@ top_rate v.read_rate!
                d.written@ v.written@ t.dt@ top_rate v.write_rate!
            end
            d.read@ v.read! d.written@ v.written!
            t.reads@ 1 + v.seen!
        end
    end
end

#top_mount_dev [*, t:Top | m:TopMount] -> [* | d:TopDev]
# The device the file system is on, 0 when it has none of its own (btrfs,
# zfs, overlay).
word top_mount_dev
    let t:Top m:TopMount in
        t.devs@ TopDevs.foreach let d:TopDev in
            d.major@ m.major@ == d.minor@ m.minor@ == and if d ret end
        end end
        0 as TopDev
    end
end

#top_disks [* | t:Top] -> [*]
# How much the disks read and write.
word top_disks
    let t:Top in
        t.r@ "/proc/diskstats" proc_text drop q( t | t @ swap __top_dev ) let q in q proc_disks q qfree end
        # (one that was taken out)
        0 while dup t.devs@ TopDevs.len < do
            t.devs@ over TopDevs.get let d:TopDev in
                d.seen@ t.reads@ 1 + == if 1 +
                else
                    t.devs@ over TopDevs.swap_remove drop t.devs!
                    d __top_dev_free
                end
            end
        end
        drop
        0 t.disk_read! 0 t.disk_write!
        t.container_len@ if
            # the file is the whole machine's: what the container has mounted
            t.mounts@ TopMounts.foreach t swap top_mount_dev let d:TopDev in
                d if t.disk_read@ d.read_rate@ + t.disk_read! t.disk_write@ d.write_rate@ + t.disk_write! end
            end end
        else
            t.devs@ TopDevs.foreach let d:TopDev in
                d.whole@ if t.disk_read@ d.read_rate@ + t.disk_read! t.disk_write@ d.write_rate@ + t.disk_write! end
            end end
        end
        t.past_read@ t.disk_read@ ring_push
        t.past_write@ t.disk_write@ ring_push
    end
end

#__top_mount_free [* | m:TopMount] -> [*]
word __top_mount_free
    let m:TopMount in
        m.path@ m.path_len@ str_free m.type@ m.type_len@ str_free m.source@ m.source_len@ str_free m hfree
    end
end

#__top_shown_mount? [*, t:Top | m:ProcMount] -> [* | flag:flag]
# Whether it is a disk's: not the kernel's own file systems, not memory, and
# none over the network (asking one whose server is gone would wait for
# ever).  Each device once.
word __top_shown_mount?
    let t:Top m:ProcMount in
        m.path@ m.path_len@ "/" streq
        m.source@ m.source_len@ "/dev/" starts_with? or
        m.type@ m.type_len@ let type:str in
            type "zfs" streq type "btrfs" streq or type "bcachefs" streq or type "virtiofs" streq or or
            type "squashfs" streq not and
            type "devtmpfs" streq not and
        end
        not if 0 ret end
        t.mounts@ TopMounts.foreach let k:TopMount in
            k.major@ m.major@ == k.minor@ m.minor@ == and if 0 ret end
        end end
        1
    end
end

#__top_mount [*, t:Top | m:ProcMount] -> [*]
word __top_mount
    let t:Top m:ProcMount in
        t m __top_shown_mount? not if ret end
        TopMount.size halloc as TopMount let k:TopMount in
            k TopMount.size memzero
            m.major@ k.major! m.minor@ k.minor!
            m.path@ m.path_len@ str_copy k.path_len! k.path!
            m.type@ m.type_len@ str_copy k.type_len! k.type!
            m.source@ m.source_len@ str_copy k.source_len! k.source!
            t.mounts@ k TopMounts.push t.mounts!
        end
    end
end

#__top_space [*, t:Top | m:TopMount] -> [*]
# How large it is and how full: statfs(2), or for a copy of the files its
# text `sizes` (PATH SIZE FREE AVAILABLE a line).
word __top_space
    let t:Top m:TopMount in
        t.real@ if
            # (type, block size, blocks, free, available ...: cells; the
            # path is a copy with a 0 at its end)
            128 halloc let b in
                b 128 memzero
                m.path@ b syscall.statfs 0 == if
                    b 1 cell@ let unit in
                        b 2 cell@ unit * m.size!
                        b 2 cell@ b 3 cell@ - unit * m.used!
                        b 4 cell@ unit * m.available!
                    end
                end
                b hfree
            end
        else
            t.r@ "/sizes" proc_text drop let s:str in
                while s.len do
                    s scan_line s! scan_word let path:str line:str in
                        path m.path@ m.path_len@ streq if
                            line proc_num line! m.size!
                            line proc_num line! m.size@ swap - m.used!
                            line proc_num 2drop m.available!
                        end
                    end
                end
            end
        end
    end
end

#top_spaces [* | t:Top] -> [*]
# The file systems and how full they are.
word top_spaces
    let t:Top in
        t.mounts@ TopMounts.foreach __top_mount_free end
        t.mounts@ TopMounts.clear t.mounts!
        t.r@ "/proc/self/mountinfo" proc_text drop q( t | t @ swap __top_mount ) let q in q proc_mounts q qfree end
        t.mounts@ TopMounts.foreach t swap __top_space end
    end
end

#__top_net_free [* | n:TopNet] -> [*]
word __top_net_free let n:TopNet in n.name@ n.name_len@ str_free n hfree end end

#__top_net [*, t:Top | n:ProcNet] -> [*]
word __top_net
    let t:Top n:ProcNet in
        0 t.nets@ TopNets.foreach let v:TopNet in
            v.name@ v.name_len@ n.name@ n.name_len@ streq if drop v end
        end end
        dup 0 == if
            drop TopNet.size halloc as TopNet let v:TopNet in
                v TopNet.size memzero
                n.name@ n.name_len@ str_copy v.name_len! v.name!
                t.nets@ v TopNets.push t.nets!
                v
            end
        end
        as TopNet let v:TopNet in
            v.seen@ if
                n.in_bytes@ v.in_bytes@ t.dt@ top_rate v.in_rate!
                n.out_bytes@ v.out_bytes@ t.dt@ top_rate v.out_rate!
            end
            n.in_bytes@ v.in_bytes! n.out_bytes@ v.out_bytes!
            n.in_errors@ n.out_errors@ + v.errors!
            t.reads@ 1 + v.seen!
        end
    end
end

#top_network [* | t:Top] -> [*]
# The interfaces.  Together count those that lead out: with a route to
# everywhere, or when none has one all but the loopback (a bridge and what
# is on it would count twice).
word top_network
    let t:Top in
        t.r@ "/proc/net/dev" proc_text drop q( t | t @ swap __top_net ) let q in q proc_nets q qfree end
        0 while dup t.nets@ TopNets.len < do
            t.nets@ over TopNets.get let n:TopNet in
                n.seen@ t.reads@ 1 + == if 1 +
                else
                    t.nets@ over TopNets.swap_remove drop t.nets!
                    n __top_net_free
                end
            end
        end
        drop
        t.r@ "/proc/net/route" proc_text drop let routes:str in
            0 t.nets@ TopNets.foreach let n:TopNet in
                routes n.name@ n.name_len@ proc_default_route? n.main! n.main@ or
            end end
            not if t.nets@ TopNets.foreach let n:TopNet in n.name@ n.name_len@ "lo" streq not n.main! end end end
        end
        0 t.net_in! 0 t.net_out!
        t.nets@ TopNets.foreach let n:TopNet in
            n.main@ if t.net_in@ n.in_rate@ + t.net_in! t.net_out@ n.out_rate@ + t.net_out! end
        end end
        t.past_in@ t.net_in@ ring_push
        t.past_out@ t.net_out@ ring_push
    end
end

# ---- Processes ---------------------------------------------------------------

#__top_user [*, t:Top | uid:int] -> [* | u:TopUser]
# The user with the number; one /etc/passwd does not know (in a container,
# or from a directory over the network) is called by it.
word __top_user
    let t:Top uid in
        t.users@ TopUsers.foreach let u:TopUser in u.uid@ uid == if u ret end end end
        TopUser.size halloc as TopUser let u:TopUser in
            uid u.uid!
            t.r@ "/etc/passwd" proc_text drop uid id_name not if 2drop uid int>str end str_copy u.name_len! u.name!
            t.users@ u TopUsers.push t.users!
            u
        end
    end
end

#top_user_named [*, t:Top | name:str] -> [* | u:TopUser]
# The user of that name.
word top_user_named
    let t:Top name:str in
        t.users@ TopUsers.foreach let u:TopUser in u.name@ u.name_len@ name streq if u ret end end end
        TopUser.size halloc as TopUser let u:TopUser in
            t.r@ "/etc/passwd" proc_text drop name name_id not if drop -1 end u.uid!
            name str_copy u.name_len! u.name!
            t.users@ u TopUsers.push t.users!
            u
        end
    end
end

#top_proc_path [*, p:TopProc | file:str] -> [* | path:str]
# /proc/PID/FILE (a new string).
word top_proc_path
    let p:TopProc file:str in
        32 strbuf_new "/proc/" strbuf_append p.pid@ as int strbuf_append_int "/" strbuf_append file strbuf_append strbuf_detach
    end
end

#top_proc_text [*, t:Top, p:TopProc | file:str] -> [*, s:str | ok:flag]
# The text of /proc/PID/FILE, good until the next one.
word top_proc_text
    let t:Top p:TopProc file:str in
        p file top_proc_path let path:str in t.r@ path proc_text path str_free end
    end
end

#__top_identity [*, t:Top | p:TopProc] -> [*]
# What seldom changes: whose it is and its command.
word __top_identity
    let t:Top p:TopProc in
        t p "status" top_proc_text drop "Uid" proc_status let ids:str in
            # (the second one counts: what the process may do)
            ids.len if t ids 1 scan_skip proc_num 2drop __top_user p.user!
            elif p.user@ 0 == if t -1 __top_user p.user! end
        end
        t p "cmdline" top_proc_text drop proc_command let command:str in
            command.len if command p.command@ p.command_len@ __top_keep p.command_len! p.command!
            else
                # (one of the kernel's, or one that has ended)
                p.name@ p.name_len@ "[" 2swap str_cat 2dup "]" str_cat 2swap str_free let name:str in
                    name p.command@ p.command_len@ __top_keep p.command_len! p.command!
                    name str_free
                end
            end
        end
    end
end

#__top_proc_io [*, t:Top | p:TopProc] -> [*]
# What it had the disks do.  Linux tells that of the user's own processes
# only, or to root.
word __top_proc_io
    let t:Top p:TopProc in
        -1 p.read_rate! -1 p.write_rate!
        # (asked again when its user may be another)
        p.io@ 0 < p.reads@ 32 % 0 != and if ret end
        t p "io" top_proc_text not if 2drop -1 p.io! ret end
        let s:str in
            s "read_bytes" proc_status proc_num 2drop s "write_bytes" proc_status proc_num 2drop let read written in
                p.io@ 0 <= if
                    # (one that began since the last read did all of it since then)
                    t.uptime@ PROC_HZ * p.start@ - 1000 * PROC_HZ / t.dt@ 1000000 / <= if 0 p.read! 0 p.written! 1 p.io! end
                end
                p.io@ 0 > t.dt@ 0 > and if
                    read p.read@ t.dt@ top_rate p.read_rate!
                    written p.written@ t.dt@ top_rate p.write_rate!
                end
                read p.read! written p.written! 1 p.io!
            end
        end
    end
end

#__top_proc_free [*, t:Top | p:TopProc] -> [*]
word __top_proc_free
    let t:Top p:TopProc in
        p.fd@ 0 >= if p.fd@ as Fd close ignore t.open_files@ 1 - t.open_files! end
        p.name@ if p.name@ p.name_len@ str_free end
        p.command@ if p.command@ p.command_len@ str_free end
        p hfree
    end
end

#__top_proc_stat [*, t:Top, p:TopProc | s:ProcStat] -> [* | ok:flag]
# Reads its numbers; 0 when it is gone.
word __top_proc_stat
    let t:Top p:TopProc s:ProcStat in
        p.fd@ 0 >= if t.r@ p.fd@ as Fd s proc_stat_again ret end
        t.r@ p.pid@ proc_open_stat let fd:Fd in
            fd 0 < if 0 ret end
            t.r@ fd s proc_stat_again
            t.open_files@ t.open_most@ < over and if
                fd as int p.fd!  t.open_files@ 1 + t.open_files!
            else fd close ignore end
        end
    end
end

#__top_proc [*, t:Top, pid:Pid | s:ProcStat] -> [* | p:TopProc]
# Reads one process; 0 when it is gone.
word __top_proc
    let t:Top pid s:ProcStat in
        t.by_pid@ pid ProcMap.get let p:TopProc known in
            t.by_pid!
            # (gone, or another process has its number now: top_processes
            # finds the old one not seen)
            known if t p s __top_proc_stat s.start@ p.start@ == and known! end
            known not if
                TopProc.size halloc as TopProc p!
                p TopProc.size memzero
                pid p.pid! -1 p.fd! -1 p.send_rate! -1 p.receive_rate!
                t p s __top_proc_stat not if t p __top_proc_free 0 as TopProc ret end
                s.start@ p.start!
                # (all it did was since the last read, if there was time for it)
                s.ticks@ 1000 * PROC_HZ / t.dt@ 1000000 / t.cores@ TopCores.len * > if s.ticks@ p.ticks! end
                t.by_pid@ pid p ProcMap.set t.by_pid!
            end
            s.parent@ p.parent! s.state@ p.state! s.nice@ p.nice!
            s.threads@ p.threads! s.memory@ p.memory!
            t.dt@ 1000000 / let ms in
                ms 0 > if s.ticks@ p.ticks@ - 0 max 1000 * PROC_HZ / 1000 * ms / else 0 end p.cpu!
            end
            s.ticks@ p.ticks!
            p p.reads@ TOP_PROC_HISTORY % p.cpu@ 65535 min TopProc.past![]
            # (the name lies in the text that is read over next)
            s.name@ s.name_len@ p.name@ p.name_len@ streq not p.command@ 0 == or let other in
                other if s.name@ s.name_len@ p.name@ p.name_len@ __top_keep p.name_len! p.name! end
                # (once in a while also when nothing seems to have changed)
                other p.reads@ pid as int + 32 % 0 == or if t p __top_identity end
            end
            t.io@ if t p __top_proc_io else 0 p.io! -1 p.read_rate! -1 p.write_rate! end
            p.reads@ 1 + p.reads!
            t.reads@ 1 + p.seen!
            p
        end
    end
end

#top_processes [* | t:Top] -> [*]
# The processes, in the order of /proc.
word top_processes
    let t:Top in
        t.r@ t.pids@ da_clear proc_pids t.pids!
        ProcStat.size halloc as ProcStat t.procs@ t.pids@ da_len 16 + ProcList.new
        let s:ProcStat old now in
            0 t.running! 0 t.threads!
            t.pids@ da_foreach let pid in
                t pid s __top_proc let p:TopProc in
                    p if
                        now p ProcList.push now!
                        p.state@ 'R' == if t.running@ 1 + t.running! end
                        t.threads@ p.threads@ + t.threads!
                    end
                end
            end end
            # those that were there before and are not now
            old ProcList.foreach let p:TopProc in
                p.seen@ t.reads@ 1 + < if
                    t.by_pid@ p.pid@ ProcMap.get drop p == if p.pid@ ProcMap.remove drop end t.by_pid!
                    t p __top_proc_free
                end
            end end
            s hfree old ProcList.free now t.procs!
            now ProcList.len t.count!
        end
    end
end

# ---------------------------------------------------------------------------
#  All of it
# ---------------------------------------------------------------------------

#top_source [*, t:Top, name:str, every:int | read:Quot] -> [*]
# One more place numbers come from: read [* | t:Top] -> [*] is called with
# every every-th top_read, after those that are there.
word top_source
    TopSource.size halloc as TopSource let t:Top name:str every read s:TopSource in
        name s.name_len! s.name! every 1 max s.every! 0 s.last! read s.read!
        t.sources@ s TopSources.push t.sources!
    end
end

#top_new [* | root:str] -> [* | t:Top]
# The machine, nothing read yet.  root: "", or a directory with a copy of
# the files of /proc and /sys, for tests.
word top_new
    Top.size halloc as Top let root:str t:Top in
        t Top.size memzero
        root proc_new t.r!  root.len 0 == t.real!
        8 TopSources.new t.sources!  8 TopCores.new t.cores!  8 TopDevs.new t.devs!
        8 TopMounts.new t.mounts!  4 TopNets.new t.nets!  8 TopUsers.new t.users!
        64 ProcList.new t.procs!  256 da_new t.pids!  256 ProcMap.new t.by_pid!
        TOP_HISTORY ring_new t.past_cpu!  TOP_HISTORY ring_new t.past_memory!  TOP_HISTORY ring_new t.past_swap!
        TOP_HISTORY ring_new t.past_read!  TOP_HISTORY ring_new t.past_write!
        TOP_HISTORY ring_new t.past_in!  TOP_HISTORY ring_new t.past_out!
        # (all but some of the files the program may open, for the processes;
        # a copy's are read by their names each time, for it can change)
        t.real@ if 16 halloc let limits in
            # RLIMIT_NOFILE (the limit, and what it may be raised to)
            0 7 0 limits syscall.prlimit64 0 == if limits @ else 256 end 64 - 0 max t.open_most!
            limits hfree
        end end
        t "machine" 1 q( top_machine ) top_source
        t "processor" 1 q( top_processor ) top_source
        t "memory" 1 q( top_memory ) top_source
        t "space" 10 q( top_spaces ) top_source
        t "disks" 1 q( top_disks ) top_source
        t "network" 1 q( top_network ) top_source
        t "processes" 1 q( top_processes ) top_source
        t
    end
end

#top_read [*, t:Top | now:int] -> [*]
# Reads everything that is due; now is the time in nanoseconds
# (monotonic_ns).
word top_read
    let t:Top now in
        now t.now!
        t.sources@ TopSources.foreach let s:TopSource in
            t.reads@ s.every@ % 0 == if
                s.last@ if now s.last@ - 1 max else 0 end t.dt!
                t s.read@ qcall
                now s.last!
            end
        end end
        t.reads@ 1 + t.reads!
    end
end

#top_free [* | t:Top] -> [*]
# Forgets it all.
word top_free
    let t:Top in
        t.procs@ ProcList.foreach t swap __top_proc_free end
        t.sources@ TopSources.foreach hfree end
        t.cores@ TopCores.foreach hfree end
        t.devs@ TopDevs.foreach __top_dev_free end
        t.mounts@ TopMounts.foreach __top_mount_free end
        t.nets@ TopNets.foreach __top_net_free end
        t.users@ TopUsers.foreach let u:TopUser in u.name@ u.name_len@ str_free u hfree end end
        t.sources@ TopSources.free t.cores@ TopCores.free t.devs@ TopDevs.free t.mounts@ TopMounts.free
        t.nets@ TopNets.free t.users@ TopUsers.free t.procs@ ProcList.free t.pids@ da_free t.by_pid@ ProcMap.free
        t.past_cpu@ hfree t.past_memory@ hfree t.past_swap@ hfree t.past_read@ hfree
        t.past_write@ hfree t.past_in@ hfree t.past_out@ hfree
        t.past_most@ if t.past_most@ hfree end
        t.host@ if t.host@ t.host_len@ str_free t.container@ t.container_len@ str_free end
        t.r@ proc_free
        t hfree
    end
end

#top_open [*, root:str | now:int] -> [* | t:Top]
# top_new and the first read: the machine, or a negative errno when there is
# no /proc to read.
word top_open
    let root:str now in
        root top_new let t:Top in
            defer on-failure t top_free end
            t.r@ "/proc/stat" proc_text nip nip not if ENOENT fail-ret end
            t now top_read
            t
        end
    end
end

#top_forget [* | t:Top] -> [*]
# Forgets the processes, the file systems and the interfaces: for one who
# fills it from somewhere else (top_add).
word top_forget
    let t:Top in
        t.procs@ ProcList.foreach t swap __top_proc_free end
        t.procs@ ProcList.clear t.procs!
        t.by_pid@ ProcMap.free 256 ProcMap.new t.by_pid!
        t.mounts@ TopMounts.foreach __top_mount_free end t.mounts@ TopMounts.clear t.mounts!
        t.nets@ TopNets.foreach __top_net_free end t.nets@ TopNets.clear t.nets!
    end
end

#top_add [*, t:Top, pid:Pid, user:str, name:str | command:str] -> [* | p:TopProc]
# One more process, all its numbers 0 and nothing known of the disks.
word top_add
    let t:Top pid user:str name:str command:str in
        TopProc.size halloc as TopProc let p:TopProc in
            p TopProc.size memzero
            pid p.pid! -1 p.fd! ' ' p.state! -1 p.read_rate! -1 p.write_rate! -1 p.send_rate! -1 p.receive_rate!
            t user top_user_named p.user!
            name str_copy p.name_len! p.name!
            command str_copy p.command_len! p.command!
            t.procs@ p ProcList.push t.procs!
            t.by_pid@ pid p ProcMap.set t.by_pid!
            p
        end
    end
end

#top_add_mount [*, t:Top | path:str] -> [* | m:TopMount]
# One more file system, of which only the place is known.
word top_add_mount
    let t:Top path:str in
        TopMount.size halloc as TopMount let m:TopMount in
            m TopMount.size memzero
            # (no device has these numbers)
            -1 m.major! -1 m.minor!
            path str_copy m.path_len! m.path!
            "" str_copy m.type_len! m.type! "" str_copy m.source_len! m.source!
            t.mounts@ m TopMounts.push t.mounts!
            m
        end
    end
end

#top_add_net [*, t:Top | name:str] -> [* | n:TopNet]
word top_add_net
    let t:Top name:str in
        TopNet.size halloc as TopNet let n:TopNet in
            n TopNet.size memzero
            name str_copy n.name_len! n.name!
            t.nets@ n TopNets.push t.nets!
            n
        end
    end
end

#top_find [*, t:Top | pid:Pid] -> [* | p:TopProc]
# The process with the number, or 0.
word top_find
    let t:Top pid in t.by_pid@ pid ProcMap.get if else drop 0 as TopProc end swap t.by_pid! end
end

# ---------------------------------------------------------------------------
#  The processes in an order
# ---------------------------------------------------------------------------

# What they are sorted by: the columns of the table (share is the memory too).
enum TopBy pid user state nice threads cpu share memory read write send receive time command end

#__top_key [*, p:TopProc | by:TopBy] -> [* | n:int]
word __top_key
    let p:TopProc by in
        by match
            [TopBy.pid] => p.pid@
            [TopBy.state] => p.state@
            [TopBy.nice] => p.nice@
            [TopBy.threads] => p.threads@
            [TopBy.memory | TopBy.share] => p.memory@
            [TopBy.cpu] => p.cpu@
            [TopBy.read] => p.read_rate@
            [TopBy.write] => p.write_rate@
            [TopBy.send] => p.send_rate@
            [TopBy.receive] => p.receive_rate@
            [_] => p.ticks@
        end
    end
end

#__top_cmp [*, a:TopProc, b:TopProc | by:TopBy] -> [* | order:int]
word __top_cmp
    let a:TopProc b:TopProc by in
        by TopBy.command == if a.command@ a.command_len@ b.command@ b.command_len@ strcasecmp
        elif by TopBy.user == if a.user@ TopUser.name@ a.user@ TopUser.name_len@ b.user@ TopUser.name@ b.user@ TopUser.name_len@ strcasecmp
        else
            a by __top_key b by __top_key let x y in x y > x y < - end
        end
    end
end

#top_sort [*, t:Top, by:TopBy | dir:int] -> [*]
# Sorts t.procs, the least first (dir 1) or the greatest (-1); equal ones
# by their number.
word top_sort
    let t:Top by dir in
        q( by dir | let a b in a b by @ __top_cmp dir @ * dup 0 == if drop a TopProc.pid@ b TopProc.pid@ - end end )
        let q in t.procs@ q ProcList.sort_by t.procs! q qfree end
    end
end

#__top_place [*, out:ProcList, p:TopProc | depth:int] -> [* | out:ProcList]
# The process and those it started, one after the other.
word __top_place
    let out p:TopProc depth in
        while p do
            p.placed@ not if
                1 p.placed! depth p.depth!
                out p ProcList.push out!
                p.child@ if out p.child@ depth 1 + __top_place out! end
            end
            p.next@ p!
        end
        out
    end
end

#__top_hang [*, t:Top | out:ProcList] -> [* | out:ProcList]
# Hangs each process that is not placed under its parent, and places them
# from the roots.  Under a parent they keep the order of t.procs.
word __top_hang
    let t:Top out in
        t.procs@ ProcList.foreach let p:TopProc in 0 p.child! 0 p.next! 0 p.up! end end
        0 as TopProc t.procs@ ProcList.len let roots:TopProc i in
            while i 0 > do
                i 1 - i!
                t.procs@ i ProcList.get let p:TopProc in
                    t p.parent@ top_find let up:TopProc in
                        up p != up and if up p.up! up.child@ p.next! p up.child!
                        else roots p.next! p roots! end
                    end
                end
            end
            out roots 0 __top_place
        end
    end
end

#top_tree [* | t:Top] -> [*]
# Puts t.procs in the order of a tree: each after its parent, those of one
# parent in the order they had.  p.depth@ says how deep, p.next@ is the next
# one of the same parent.  (sort first)
word top_tree
    let t:Top in
        t.procs@ ProcList.foreach let p:TopProc in 0 p.placed! end end
        t t.procs@ ProcList.len 1 max ProcList.new __top_hang let out in
            # (the parents were read at different times: when two are each
            # other's, neither hangs on a root)
            t.procs@ ProcList.foreach let p:TopProc in
                p.placed@ not if 0 p.next! 0 p.up! out p 0 __top_place out! end
            end end
            t.procs@ ProcList.free out t.procs!
        end
    end
end

#top_hidden? [* | p:TopProc] -> [* | flag:flag]
# Whether one it hangs under is folded.
word top_hidden?
    let p:TopProc in
        p.up@ p!
        while p do p.folded@ if 1 ret end p.up@ p! end
        0
    end
end

#strbuf_append_branch [*, sb:ptr | p:TopProc] -> [* | sb:ptr]
# The lines of the tree before a process: `│  ├─ `.
word strbuf_append_branch
    let sb p:TopProc in
        p.depth@ 0 == if sb ret end
        # (from the left: the ancestors, the farthest first)
        p.depth@ 40 min 1 - let n in
            n for i in
                p n i - for TopProc.up@ dup 0 == if break end end as TopProc let up:TopProc in
                    sb up if up.next@ else 0 end if "│ " else "  " end strbuf_append sb!
                end
            end
        end
        sb p.next@ if "├─" else "└─" end strbuf_append
        p.folded@ if "+" strbuf_append end " " strbuf_append
    end
end

# ---------------------------------------------------------------------------
#  One process
# ---------------------------------------------------------------------------

#top_signal [*, t:Top, p:TopProc | sig:int] -> [* | res:int]
# Sends the process a signal: 0, or a negative errno (-ESRCH when it is
# gone, also when another process has its number now).
word top_signal
    let t:Top p:TopProc sig in
        t.real@ not if ESRCH neg ret end
        p.pid@ pidfd_open as int let fd in
            defer fd 0 >= if fd as Fd close ignore end end
            fd ESRCH neg == if fd ret end
            # what fd means does not change any more: is it the same process?
            ProcStat.size halloc as ProcStat let s:ProcStat in
                t.r@ p.pid@ proc_open_stat let stat:Fd in
                    stat 0 < if 0 else t.r@ stat s proc_stat_again s.start@ p.start@ == and stat close ignore end
                end
                s hfree
            end
            not if ESRCH neg ret end
            # (a kernel before 5.3 has no pidfd)
            fd 0 < if p.pid@ sig kill else fd sig 0 0 syscall.pidfd_send_signal end
        end
    end
end

#__top_row [*, sb:ptr, name:str, value:str] -> [* | sb:ptr]
# `name     value`, a line; none for an empty value.
word __top_row
    let sb name:str value:str in
        value.len 0 == if sb ret end
        sb name strbuf_append 11 name.len - 1 max for " " strbuf_append end value strbuf_append "\n" strbuf_append
    end
end

#top_details [*, sb:ptr, t:Top | p:TopProc] -> [* | sb:ptr]
# Everything there is to say about a process, a line each.  What cannot be
# read (another user's) is left out.
word top_details
    let sb t:Top p:TopProc in
        sb "command" p.command@ p.command_len@ __top_row sb!
        p "exe" top_proc_path let path:str in
            t.r@ path proc_link if sb -rot "program" 2swap __top_row sb! else 2drop end path str_free
        end
        p "cwd" top_proc_path let path:str in
            t.r@ path proc_link if sb -rot "directory" 2swap __top_row sb! else 2drop end path str_free
        end
        t p.parent@ top_find let up:TopProc in
            32 strbuf_new p.parent@ as int strbuf_append_int up if " " strbuf_append up.name@ up.name_len@ strbuf_append end
            let v in sb "parent" v strbuf_str __top_row sb! v strbuf_free end
        end
        sb "user" p.user@ TopUser.name@ p.user@ TopUser.name_len@ __top_row sb!
        t p "status" top_proc_text drop let s:str in
            sb "state" s "State" proc_status __top_row sb!
            sb "threads" s "Threads" proc_status __top_row sb!
            sb "memory" s "VmRSS" proc_status __top_row sb!
            sb "most" s "VmHWM" proc_status __top_row sb!
            sb "swapped" s "VmSwap" proc_status __top_row sb!
            sb "address" s "VmSize" proc_status __top_row sb!
            sb "cores" s "Cpus_allowed_list" proc_status __top_row sb!
        end
        t p "cgroup" top_proc_text drop let s:str in
            while s.len do
                s scan_line s! let line:str in
                    line "0::" starts_with? if sb "cgroup" line.ptr 3 + line.len 3 - __top_row sb! end
                end
            end
        end
        t p "io" top_proc_text drop let s:str in
            s.len if
                sb "read" s "read_bytes" proc_status __top_row sb!
                sb "written" s "write_bytes" proc_status __top_row sb!
            end
        end
        t.real@ if
            p "fd" top_proc_path let path:str in
                path listdir let dl in
                    dl 0 >= if sb "files" dl dl_len int>str __top_row sb! dl dl_free end
                end
                path str_free
            end
        end
        sb
    end
end

# ---------------------------------------------------------------------------
#  Numbers as text
# ---------------------------------------------------------------------------

#strbuf_append_short [*, sb:ptr | n:int] -> [* | sb:ptr]
# A number of bytes in at most five characters: 512B, 8.3K, 380M, 1.2G.
word strbuf_append_short
    let sb n in
        n 1000 < if sb n strbuf_append_int "B" strbuf_append ret end
        "KMGTPE" drop n let unit x in
            # (tenths of the unit; 1000 of one are written as the next)
            begin
                x 1023995 < if break end
                x 1024 / x! unit 1 + unit!
            again
            x 10 * 512 + 1024 / let tenths in
                tenths 100 < if sb tenths 1 strbuf_append_fixed else sb x 512 + 1024 / strbuf_append_int end
            end
            unit u8@ strbuf_append_char
        end
    end
end

#strbuf_append_share [*, sb:ptr | n:int] -> [* | sb:ptr]
# Thousandths as a percentage: 12.3, and from 100 on without the tenths.
word strbuf_append_share
    let sb n in n 1000 >= if sb n 5 + 10 / strbuf_append_int else sb n 1 strbuf_append_fixed end end
end

#__2digits [*, sb:ptr | n:int] -> [* | sb:ptr]
word __2digits let sb n in sb n 10 < if "0" strbuf_append end n strbuf_append_int end end

#strbuf_append_clock [*, sb:ptr | seconds:int] -> [* | sb:ptr]
# 0:07, 12:31, 5:04:12, 3d 04:05.
word strbuf_append_clock
    let sb s in
        s 86400 >= if sb s 86400 / strbuf_append_int "d " strbuf_append s 3600 / 24 % __2digits ":" strbuf_append s 60 / 60 % __2digits ret end
        sb s 3600 >= if s 3600 / strbuf_append_int ":" strbuf_append s 60 / 60 % __2digits else s 60 / strbuf_append_int end
        ":" strbuf_append s 60 % __2digits
    end
end

#strbuf_append_when [*, sb:ptr | time:int] -> [* | sb:ptr]
# A time in the user's zone: 2026-12-26 03:00:05.
word strbuf_append_when let sb time in sb "%F %T" time dup local_offset strbuf_append_time end end

#strbuf_append_span [*, sb:ptr | seconds:int] -> [* | sb:ptr]
# How long a time is that a history knows: ` (5 s)`, ` (1 min)`, ` (2 h)`,
# ` (7 days)`.
word strbuf_append_span
    let sb s in
        sb " (" strbuf_append
        s 60 < s 60 % 0 != or if s strbuf_append_int " s" strbuf_append
        elif s 3600 < s 3600 % 0 != or if s 60 / strbuf_append_int " min" strbuf_append
        elif s 172800 < s 86400 % 0 != or if s 3600 / strbuf_append_int " h" strbuf_append
        else s 86400 / strbuf_append_int " days" strbuf_append end
        ")" strbuf_append
    end
end

#top_state_name [* | state:int] -> [* | name:str]
word top_state_name
    match
        ['R'] => "running"
        ['S'] => "sleeping"
        ['D'] => "waiting for a disk"
        ['Z'] => "ended, not yet collected"
        ['T'] => "stopped"
        ['t'] => "stopped by a debugger"
        ['I'] => "idle"
        [_] => "?"
    end
end

# ---------------------------------------------------------------------------
#  All of it as text and as JSON
# ---------------------------------------------------------------------------

#__pad_left [*, sb:ptr, text:str | width:int] -> [* | sb:ptr]
word __pad_left let sb text:str width in sb width text.len - for " " strbuf_append end text strbuf_append end end

#__percent [* | n:int] -> [* | node:ptr]
word __percent int>float 10.0 f/ json_new_float end

#top_title [*, sb:ptr | t:Top] -> [* | sb:ptr]
# The machine's name, what kind of container it is, and which numbers are
# those of the machine around it.
word top_title
    let sb t:Top in
        sb t.host@ t.host_len@ strbuf_append
        t.at@ if "  " strbuf_append t.at@ strbuf_append_when t.span@ strbuf_append_span end
        t.container_len@ if
            " (" strbuf_append t.container@ t.container_len@ strbuf_append
            t.host_cpu@ t.host_memory@ let cpu memory in
                cpu memory and if ", processor and memory of the host"
                elif cpu if ", processor of the host"
                elif memory if ", memory of the host"
                else "" end strbuf_append
            end
            ")" strbuf_append
        end
    end
end

#strbuf_append_loads [*, sb:ptr | t:Top] -> [* | sb:ptr]
# The loads, each after a space; of a time that is over only the first is
# known.
word strbuf_append_loads
    let sb t:Top in
        3 for i in t i Top.loads@[] let load in load 0 >= if sb " " strbuf_append load 2 strbuf_append_fixed sb! end end end
        sb
    end
end

#top_match? [*, p:TopProc | text:str] -> [* | flag:flag]
# Whether each word of the text is in the process's command, its user's
# name or its number (the case of letters does not matter).
word top_match?
    let p:TopProc text:str in
        text split_ws let words in
            256 strbuf_new p.pid@ as int strbuf_append_int "\n" strbuf_append p.user@ TopUser.name@ p.user@ TopUser.name_len@ strbuf_append
            "\n" strbuf_append p.command@ p.command_len@ strbuf_append let sb in
                1 words strlist_len for i in sb strbuf_str words i strlist_get contains_ci? and end
                sb strbuf_free
            end
            words strlist_free
        end
    end
end

#top_matching [*, t:Top | text:str] -> [* | rows:ProcList]
# The processes that match, in the order of t.procs.
word top_matching
    let t:Top text:str in
        t.procs@ ProcList.len 1 max ProcList.new let rows in
            t.procs@ ProcList.foreach let p:TopProc in
                p text top_match? if rows p ProcList.push rows! end
            end end
            rows
        end
    end
end

#strbuf_append_counts [*, sb:ptr | t:Top] -> [* | sb:ptr]
word strbuf_append_counts
    let sb t:Top in
        sb t.count@ strbuf_append_int " processes, " strbuf_append t.threads@ strbuf_append_int
        " threads, " strbuf_append t.running@ strbuf_append_int " running" strbuf_append
    end
end

#__or_null [* | n:int] -> [* | node:ptr]
# A number, or null for one that is not known.
word __or_null dup 0 < if drop json_new_null else json_new_int end end

#__text_or_null [* | s:str] -> [* | node:ptr]
word __text_or_null dup 0 == if 2drop json_new_null else json_new_str end end

#__of_now [*, n:int | t:Top] -> [* | node:ptr]
# A number that no history has: null for a time that is over.
word __of_now Top.at@ if drop json_new_null else json_new_int end end

#top_text [*, sb:ptr, t:Top, rows:ProcList | most:int] -> [* | sb:ptr]
# What `l2 top --once` prints: the machine, and the first most of the
# processes rows.
word top_text
    let sb t:Top rows most in
        sb t top_title
        "  up " strbuf_append t.uptime@ strbuf_append_clock
        "  load" strbuf_append t strbuf_append_loads
        "\ncpu     " strbuf_append t.cpu@ strbuf_append_share "% of " strbuf_append
        t.core_count@ strbuf_append_int " cores" strbuf_append t.cores@ TopCores.len 1 > if ":" strbuf_append end sb!
        t.cores@ TopCores.foreach let k:TopCore in
            k.id@ 0 >= if sb " " strbuf_append k.use@ 5 + 10 / strbuf_append_int sb! end
        end end
        sb "\nmemory  " strbuf_append t.memory_used@ strbuf_append_short " of " strbuf_append t.memory@ strbuf_append_short
        ", swap " strbuf_append t.swap_used@ strbuf_append_short " of " strbuf_append t.swap@ strbuf_append_short
        "\ndisk    read " strbuf_append t.disk_read@ strbuf_append_short "/s, written " strbuf_append t.disk_write@ strbuf_append_short
        "/s\nnetwork in " strbuf_append t.net_in@ strbuf_append_short "/s, out " strbuf_append t.net_out@ strbuf_append_short
        "/s\n" strbuf_append sb!
        t.mounts@ TopMounts.foreach let m:TopMount in
            sb m.path@ m.path_len@ strbuf_append "  " strbuf_append m.used@ strbuf_append_short " of " strbuf_append
            m.size@ strbuf_append_short ", " strbuf_append m.available@ strbuf_append_short " left\n" strbuf_append sb!
        end end
        sb t strbuf_append_counts "\n" strbuf_append sb!
        most if sb "\n    PID USER      S   CPU%   MEM%   MEM      TIME COMMAND\n" strbuf_append sb! end
        rows ProcList.len most min for i in
            rows i ProcList.get let p:TopProc in
                sb
                p.pid@ as int int>str 7 __pad_left " " strbuf_append
                p.user@ TopUser.name@ p.user@ TopUser.name_len@ 9 min dup let n in strbuf_append 10 n - for " " strbuf_append end end
                t.at@ if '-' else p.state@ end strbuf_append_char
                sb!
                16 strbuf_new let one in
                    one p.cpu@ strbuf_append_share one! sb one strbuf_str 7 __pad_left sb!
                    one strbuf_reset p.memory@ t.memory@ top_share strbuf_append_share one! sb one strbuf_str 7 __pad_left sb!
                    one strbuf_reset p.memory@ strbuf_append_short one! sb one strbuf_str 6 __pad_left sb!
                    one strbuf_reset t.at@ if "-" strbuf_append else p.ticks@ PROC_HZ / strbuf_append_clock end one! sb one strbuf_str 10 __pad_left sb!
                    one strbuf_free
                end
                sb " " strbuf_append p strbuf_append_branch p.command@ p.command_len@ strbuf_append "\n" strbuf_append sb!
            end
        end
        sb
    end
end

#top_json [*, t:Top, rows:ProcList | most:int] -> [* | node:ptr]
# The same with every number as it is, to free with json_free.  Shares are
# in percent, all sizes in bytes, rates in bytes a second.
word top_json
    let t:Top rows most in
        json_new_object
        t.at@ if "time" t.at@ json_new_int json_set "span" t.span@ json_new_int json_set end
        "host" t.host@ t.host_len@ json_new_str json_set
        "container" t.container_len@ if t.container@ t.container_len@ json_new_str else json_new_null end json_set
        "uptime" t.uptime@ json_new_int json_set
        "load" json_new_array 3 for i in
            t i Top.loads@[] let load in load 0 < if json_new_null else load int>float 100.0 f/ json_new_float end end json_push
        end json_set
        "cpu" t.cpu@ __percent json_set
        "cpu_is_the_hosts" t.host_cpu@ json_new_bool json_set
        "cores" json_new_array
            t.cores@ TopCores.foreach let k:TopCore in k.id@ 0 >= if k.use@ __percent json_push end end end
        json_set
        "memory" json_new_object
            "total" t.memory@ json_new_int json_set "used" t.memory_used@ json_new_int json_set
            "cached" t.memory_cached@ __or_null json_set
            "swap_total" t.swap@ json_new_int json_set "swap_used" t.swap_used@ json_new_int json_set
            "is_the_hosts" t.host_memory@ json_new_bool json_set
        json_set
        "disks" json_new_object
            "read" t.disk_read@ json_new_int json_set "written" t.disk_write@ json_new_int json_set
            "mounts" json_new_array t.mounts@ TopMounts.foreach let m:TopMount in
                json_new_object
                "path" m.path@ m.path_len@ json_new_str json_set "device" m.source@ m.source_len@ __text_or_null json_set
                "type" m.type@ m.type_len@ __text_or_null json_set "size" m.size@ json_new_int json_set
                "used" m.used@ json_new_int json_set "available" m.available@ json_new_int json_set
                t m top_mount_dev let d:TopDev in
                    d if "read" d.read_rate@ json_new_int json_set "written" d.write_rate@ json_new_int json_set end
                end
                json_push
            end end json_set
        json_set
        "network" json_new_object
            "in" t.net_in@ json_new_int json_set "out" t.net_out@ json_new_int json_set
            "interfaces" json_new_array t.nets@ TopNets.foreach let n:TopNet in
                json_new_object
                "name" n.name@ n.name_len@ json_new_str json_set
                "in" n.in_rate@ json_new_int json_set "out" n.out_rate@ json_new_int json_set
                "total_in" n.in_bytes@ json_new_int json_set "total_out" n.out_bytes@ json_new_int json_set
                "errors" n.errors@ json_new_int json_set
                json_push
            end end json_set
        json_set
        # (why the processes' "sent" is null, or what is in none of them)
        "network_by_process" t.net_known@ if
            json_new_object "ended_sent" t.ended_send@ json_new_int json_set "ended_received" t.ended_receive@ json_new_int json_set
            "not_counted" t.net_lost@ json_new_int json_set
        elif t.net_why_len@ if t.net_why@ t.net_why_len@ json_new_str
        else json_new_null end json_set
        "process_count" t.count@ json_new_int json_set
        "threads" t.threads@ json_new_int json_set
        "running" t.running@ json_new_int json_set
        "processes" json_new_array rows ProcList.len most min for i in
            rows i ProcList.get let p:TopProc in
                json_new_object
                "pid" p.pid@ as int json_new_int json_set "parent" p.parent@ as int t __of_now json_set
                "user" p.user@ TopUser.name@ p.user@ TopUser.name_len@ json_new_str json_set
                "state" t.at@ if json_new_null else p.state.addr 1 json_new_str end json_set
                "cpu" p.cpu@ __percent json_set
                "memory" p.memory@ json_new_int json_set
                "read" p.read_rate@ __or_null json_set "written" p.write_rate@ __or_null json_set
                "sent" p.send_rate@ __or_null json_set "received" p.receive_rate@ __or_null json_set
                "seconds" t.at@ if json_new_null else p.ticks@ int>float 100.0 f/ json_new_float end json_set
                "threads" p.threads@ t __of_now json_set "nice" p.nice@ t __of_now json_set
                "name" p.name@ p.name_len@ json_new_str json_set
                "command" p.command@ p.command_len@ json_new_str json_set
                json_push
            end
        end json_set
    end
end
