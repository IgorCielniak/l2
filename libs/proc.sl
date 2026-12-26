# proc - what the kernel tells about the machine and its processes: the
# texts of /proc and /sys, read and taken apart
#
#   import libs/proc.sl
#
#   "" proc_new let r:ProcReader in           # "": the running machine
#       r "/proc/meminfo" proc_text if ProcMem.parse@ ... else 2drop end
#       r proc_pids ...
#       r proc_free
#   end
#
# Two halves, so that each can be tested alone.  The parsers take a text and
# need no file: ProcMem.parse, ProcStat.parse, proc_cpus, proc_disks,
# proc_nets, proc_mounts and the others.  A ProcReader reads the files,
# below a directory of its own ("" for the real ones; a test has a copy of
# some there).
#
# Nothing here ends the program.  A file may be missing (in a container, or
# for want of permission), a process may be gone between two reads, a line
# may be new: a read then says no, a number that is not there is 0 or, where
# 0 means something, -1.
#
# The words for texts of many lines (proc_cpus ...) call a quotation with a
# record for each line.  The record is the same one every time and its
# strings lie in the text: copy what is to stay.
#
# Memory and disk sizes are in bytes, times in clock ticks (PROC_HZ in a
# second), as the kernel gives them.

import stdlib.sl
import str.sl
import strbuf.sl
import hma.sl
import quot.sl
import gvars.sl
import linux.sl
import fs.sl
import dyn_arr.sl

const PROC_HZ 100               # USER_HZ, the same on every x86-64 Linux
const PROC_PAGE 4096

# ---------------------------------------------------------------------------
#  Words and numbers in a line
# ---------------------------------------------------------------------------

#proc_word [* | s:str] -> [*, word:str | rest:str]
# The first word of the text (up to a space, a tab or the end of the line)
# and what comes after it.
word proc_word
    let s:str in
        s.ptr s.ptr s.len + let at end_ in
            while at end_ < if at c@ dup ' ' == swap '\t' == or else 0 end do at 1 + at! end
            at while at end_ < if at c@ ' ' > else 0 end do at 1 + at! end
            at over - at end_ at -
        end
    end
end

#proc_num [* | s:str] -> [*, n:int | rest:str]
# The first word as a number (0 when it does not begin with one) and what
# comes after it.
word proc_num
    let s:str in
        s.ptr s.ptr s.len + 0 0 let at end_ n minus in
            while at end_ < if at c@ dup ' ' == swap '\t' == or else 0 end do at 1 + at! end
            at end_ < if at c@ '-' == if 1 minus! at 1 + at! end end
            while at end_ < if at c@ '0' - 10 u< else 0 end do
                n 10 * at c@ '0' - + n!
                at 1 + at!
            end
            while at end_ < if at c@ ' ' > else 0 end do at 1 + at! end
            minus if n neg else n end
            at end_ at -
        end
    end
end
wrapping

#proc_skip [*, s:str | n:int] -> [* | rest:str]
# The text after its first n words.
word proc_skip let s:str n in n for s proc_word s! 2drop end s end end

#proc_line [* | s:str] -> [*, line:str | rest:str]
# The text's first line and what follows it.
word proc_line '\n' str_cut drop end

# ---------------------------------------------------------------------------
#  The machine
# ---------------------------------------------------------------------------

struct ProcCpu
    field id i64                # the core's number, -1 for all together
    field busy i64              # ticks since the start: at work,
    field total i64             # and all (waiting for a disk is not work)
    field iowait i64
end

#proc_cpus [*, s:str | q:Quot] -> [*]
# /proc/stat: q [* | c:ProcCpu] -> [*] for all cores together, and for each
# that is there (a core that is switched off is not).
word proc_cpus
    ProcCpu.size halloc as ProcCpu let s:str q c:ProcCpu in
        while s.len do
            s proc_line s! let line:str in
                line "cpu" starts_with? not if break end
                line.ptr 3 + c@ ' ' == if -1 else line.ptr 3 + line.len 3 - proc_num 2drop end c.id!
                line proc_word line! 2drop
                0 0 let all n in
                    # user nice system idle iowait irq softirq steal (guest: in user)
                    8 for i in
                        line proc_num line! n!
                        all n 0 max + all!
                        i 3 == if n c.busy! end
                        i 4 == if n c.iowait! c.busy@ n + c.busy! end
                    end
                    all c.total!  all c.busy@ - c.busy!
                end
                c q qcall
            end
        end
        c hfree
    end
end

struct ProcMem
    field total i64
    field free i64
    field available i64         # what programs can still get
    field buffers i64
    field cached i64            # (with what the kernel can give back)
    field shared i64
    field swap_total i64
    field swap_free i64
end

#ProcMem.parse [*, m:ProcMem | s:str] -> [* | ok:flag]
# /proc/meminfo; 0 when it has no total.
word ProcMem.parse
    let m:ProcMem s:str in
        m ProcMem.size memzero
        -1 m.available!
        while s.len do
            s proc_line s! proc_word let key:str line:str in
                line proc_num 2drop 1024 * let n in
                    key match
                        ["MemTotal:"] => n m.total!
                        ["MemFree:"] => n m.free!
                        ["MemAvailable:"] => n m.available!
                        ["Buffers:"] => n m.buffers!
                        ["Cached:"] => m.cached@ n + m.cached!
                        ["SReclaimable:"] => m.cached@ n + m.cached!
                        ["Shmem:"] => n m.shared!
                        ["SwapTotal:"] => n m.swap_total!
                        ["SwapFree:"] => n m.swap_free!
                        [_] =>
                    end
                end
            end
        end
        # (kernels before 3.14, and some containers, do not say it)
        m.available@ 0 < if m.free@ m.buffers@ + m.cached@ + m.shared@ - 0 max m.available! end
        m.available@ m.total@ min m.available!
        m.total@ 0 >
    end
end

#proc_load [* | s:str] -> [*, one:int, five:int, fifteen:int, running:int | all:int]
# /proc/loadavg: the three averages times 100, and how many threads run and
# are there.
word proc_load
    let s:str in
        3 for
            s proc_word s! let w:str in
                w '.' str_cut drop let whole:str part:str in
                    whole proc_num 2drop 100 * part proc_num 2drop +
                end
            end
        end
        s proc_word 2drop '/' str_cut drop let running:str all:str in
            running proc_num 2drop all proc_num 2drop
        end
    end
end

struct ProcDisk
    field major i64
    field minor i64
    field name ptr
    field name_len i64
    field read i64              # bytes since the start
    field written i64
    field busy_ms i64           # how long it had something to do
end

#proc_disks [*, s:str | q:Quot] -> [*]
# /proc/diskstats: q [* | d:ProcDisk] -> [*] for each disk and partition.
word proc_disks
    ProcDisk.size halloc as ProcDisk let s:str q d:ProcDisk in
        while s.len do
            s proc_line s! let line:str in
                line proc_num line! d.major!
                line proc_num line! d.minor!
                line proc_word line! d.name_len! d.name!
                # (sectors are of 512 bytes here, whatever the disk has)
                line 2 proc_skip line!
                line proc_num line! 512 * d.read!
                line 3 proc_skip line!
                line proc_num line! 512 * d.written!
                line 2 proc_skip line!
                line proc_num 2drop d.busy_ms!
                d.name_len@ if d q qcall end
            end
        end
        d hfree
    end
end

struct ProcNet
    field name ptr
    field name_len i64
    field in_bytes i64          # since the interface is there
    field in_packets i64
    field in_errors i64         # with those thrown away
    field out_bytes i64
    field out_packets i64
    field out_errors i64
end

#proc_nets [*, s:str | q:Quot] -> [*]
# /proc/net/dev: q [* | n:ProcNet] -> [*] for each interface.
word proc_nets
    ProcNet.size halloc as ProcNet let s:str q n:ProcNet in
        while s.len do
            s proc_line s! ':' str_cut let name:str line:str found in
                # (two lines of titles have none; a name may be `eth0:1`)
                found if
                    name trim n.name_len! n.name!
                    line proc_num line! n.in_bytes!
                    line proc_num line! n.in_packets!
                    line proc_num line! let errors in line proc_num line! errors + n.in_errors! end
                    line 4 proc_skip line!
                    line proc_num line! n.out_bytes!
                    line proc_num line! n.out_packets!
                    line proc_num line! let errors in line proc_num 2drop errors + n.out_errors! end
                    n q qcall
                end
            end
        end
        n hfree
    end
end

#proc_default_route? [*, s:str | name:str] -> [* | flag:flag]
# /proc/net/route: whether the interface has a route to everywhere.
word proc_default_route?
    let s:str name:str in
        while s.len do
            s proc_line s! proc_word proc_word 2drop let iface:str to:str in
                iface name streq to "00000000" streq and if 1 ret end
            end
        end
        0
    end
end

struct ProcMount
    field major i64
    field minor i64
    field path ptr              # where it is mounted
    field path_len i64
    field type ptr              # ext4, tmpfs, ...
    field type_len i64
    field source ptr            # the device
    field source_len i64
end

#__unescape! [* | s:str] -> [* | s:str]
# A path of mountinfo in place: \040 is a space, and so on.
word __unescape!
    let s:str in
        0 0 let from to in
            while from s.len < do
                s.ptr from + c@
                dup '\\' == from 3 + s.len < and if
                    drop 0 3 for i in 8 * s.ptr from + i + 1 + c@ '0' - 7 band + end
                    from 3 + from!
                end
                let byte in s.ptr to + byte c! end
                from 1 + from! to 1 + to!
            end
            s.ptr to
        end
    end
end

#proc_mounts [*, s:str | q:Quot] -> [*]
# /proc/self/mountinfo: q [* | m:ProcMount] -> [*] for each mount (it
# changes the text).
word proc_mounts
    ProcMount.size halloc as ProcMount let s:str q m:ProcMount in
        while s.len do
            s proc_line s! let line:str in
                # 36 35 98:0 /root /mnt rw,noatime master:1 - ext3 /dev/root rw
                line 2 proc_skip proc_word line! ':' str_cut drop let major:str minor:str in
                    major proc_num 2drop m.major!  minor proc_num 2drop m.minor!
                end
                line 1 proc_skip proc_word line! __unescape! m.path_len! m.path!
                line " - " index_of let at in
                    at 0 >= if
                        line.ptr at + 3 + line.len at - 3 - proc_word proc_word 2drop
                        let type:str source:str in
                            type m.type_len! m.type!
                            source __unescape! m.source_len! m.source!
                        end
                        m q qcall
                    end
                end
            end
        end
        m hfree
    end
end

# ---------------------------------------------------------------------------
#  A process
# ---------------------------------------------------------------------------

struct ProcStat
    field pid i64
    field name ptr              # at most 15 bytes, and any bytes
    field name_len i64
    field state i64             # 'R', 'S', 'D', 'Z', 'T', 'I', ...
    field parent i64
    field ticks i64             # the processor time it used
    field nice i64
    field threads i64
    field start i64             # when it started, in ticks since the boot
    field memory i64            # what it has in memory, in bytes
end

#ProcStat.parse [*, p:ProcStat | s:str] -> [* | ok:flag]
# /proc/PID/stat; 0 when it is not one.
word ProcStat.parse
    let p:ProcStat s:str in
        # (the name may hold spaces, newlines and parentheses)
        s '(' index_of_byte s ')' last_index_of_byte let open close_ in
            open 0 < close_ open < or if 0 ret end
            s.ptr open proc_num 2drop p.pid!
            s.ptr open + 1 + p.name!  close_ open - 1 - p.name_len!
            s.ptr close_ + 1 + s.len close_ - 1 - s!
        end
        s proc_word s! 0 == if drop 0 ret end c@ p.state!
        s proc_num s! p.parent!
        s 9 proc_skip s!                            # pgrp ... cmajflt
        s proc_num s! let user in s proc_num s! user + p.ticks! end
        s 3 proc_skip s!                            # cutime cstime priority
        s proc_num s! p.nice!
        s proc_num s! p.threads!
        s 1 proc_skip s!
        s proc_num s! p.start!
        s 1 proc_skip s!                            # vsize
        s.len 0 == if 0 ret end
        s proc_num 2drop 0 max PROC_PAGE * p.memory!
        1
    end
end

#proc_status [*, s:str | key:str] -> [* | value:str]
# /proc/PID/status: the text after `KEY:`, "" when there is no such line.
word proc_status
    let s:str key:str in
        while s.len do
            s proc_line s! ':' str_cut drop let name:str value:str in
                name key streq if value trim ret end
            end
        end
        s
    end
end

#proc_command [* | s:str] -> [* | s:str]
# /proc/PID/cmdline in place: its arguments with a space between them, and
# control characters as ?.
word proc_command
    let s:str in
        while s.len if s.ptr s.len + 1 - c@ 0 == else 0 end do s.ptr s.len 1 - s! end
        s.len for i in
            s.ptr i + c@ let byte in
                byte 0 == if s.ptr i + ' ' c! elif byte ' ' < byte 127 == or if s.ptr i + '?' c! end
            end
        end
        s
    end
end

#proc_user [*, s:str | uid:int] -> [* | name:str]
# /etc/passwd: the user's name, "" when it has none.
word proc_user
    let s:str uid in
        while s.len do
            s proc_line s! ':' str_cut drop let name:str rest:str in
                rest ':' str_cut drop let secret:str number:str in
                    number.len if number proc_num 2drop uid == number.ptr c@ '0' - 10 u< and if name ret end end
                end
            end
        end
        s
    end
end

# ---------------------------------------------------------------------------
#  Reading
# ---------------------------------------------------------------------------

struct ProcReader
    field root ptr              # what stands before each path, with a 0 at its end
    field root_len i64
    field buf ptr               # the text read last
    field size i64
    field dir i64               # /proc, open; -1: not
end

#proc_new [* | root:str] -> [* | r:ProcReader]
# A reader of the files below root: "" for the running machine.
word proc_new
    ProcReader.size halloc as ProcReader let root:str r:ProcReader in
        root str_copy r.root_len! r.root!
        16384 r.size!  r.size@ halloc r.buf!
        -1 r.dir!
        r
    end
end

#proc_free [* | r:ProcReader] -> [*]
word proc_free
    let r:ProcReader in
        r.dir@ 0 >= if r.dir@ as Fd close ignore end
        r.root@ r.root_len@ str_free r.buf@ hfree r hfree
    end
end

#proc_path [*, r:ProcReader | path:str] -> [* | path:str]
# Where the reader has the file (a new string).
word proc_path let r:ProcReader path:str in r.root@ r.root_len@ path str_cat end end

#proc_text [*, r:ProcReader | path:str] -> [*, s:str | ok:flag]
# A file's text, good until the reader's next one; ok is 0 when it cannot be
# read (and the text empty).
word proc_text
    let r:ProcReader path:str in
        r path proc_path let full:str in
            defer full str_free end
            begin
                full r.buf@ r.size@ file_read_into let n in
                    n 0 < if r.buf@ 0 0 ret end
                    n r.size@ < if r.buf@ n 1 ret end
                end
                r.size@ 2 * r.size!
                r.buf@ hfree r.size@ halloc r.buf!
            again
        end
    end
end

#proc_link [*, r:ProcReader | path:str] -> [*, s:str | ok:flag]
# Where a symbolic link leads (/proc/PID/exe), good until the next text.
word proc_link
    let r:ProcReader path:str in
        r path proc_path let full:str in
            defer full str_free end
            full.ptr r.buf@ r.size@ syscall.readlink let n in
                n 0 < if r.buf@ 0 0 else r.buf@ n 1 end
            end
        end
    end
end

#proc_pids [*, r:ProcReader | pids:ptr] -> [* | pids:ptr]
# The numbers of the processes there are now, added to a dynamic array; no
# more when /proc cannot be read.
word proc_pids
    let r:ProcReader pids in
        r.dir@ 0 < if
            r "/proc" proc_path let full:str in
                full O_RDONLY O_CLOEXEC bor O_DIRECTORY bor 0 open_file as int r.dir!
                full str_free
            end
            r.dir@ 0 < if pids ret end
        else
            r.dir@ as Fd 0 SEEK_SET seek ignore
        end
        begin
            r.dir@ r.buf@ r.size@ syscall.getdents64 let n in
                n 0 <= if break end
                0 while dup n < do
                    dup r.buf@ + let entry in
                        # (its length at 16, its name at 19)
                        entry 19 + c@ '0' - 10 u< if
                            pids entry 19 + dup strlen proc_num 2drop da_push pids!
                        end
                        entry 16 + u16@ +
                    end
                end
                drop
            end
        again
        pids
    end
end

#proc_open_stat [*, r:ProcReader | pid:int] -> [* | fd:Fd]
# /proc/PID/stat, open, for proc_stat_again: reading it again and again is
# half as much work as opening it each time, and it stays this process's
# also when its number is given to another.  A negative errno when it is
# gone, or there are too many open files (-EMFILE).
word proc_open_stat
    let r:ProcReader pid in
        r.buf@ r.root@ r.root_len@ memcpy 2drop
        r.buf@ r.root_len@ + let at in
            at "/proc/" memcpy 2drop
            pid int>str let digits:str in
                at 6 + digits memcpy 2drop
                at 6 + digits.len + "/stat\0" memcpy 2drop
            end
        end
        r.buf@ O_RDONLY O_CLOEXEC bor 0 syscall.open as Fd
    end
end

#proc_stat_again [*, r:ProcReader, fd:Fd | p:ProcStat] -> [* | ok:flag]
# Reads and parses it; 0 when the process is gone.
word proc_stat_again
    let r:ProcReader fd:Fd p:ProcStat in
        fd r.buf@ r.size@ 0 syscall.pread64 let n in
            n 0 <= if 0 ret end
            p r.buf@ n ProcStat.parse
        end
    end
end
