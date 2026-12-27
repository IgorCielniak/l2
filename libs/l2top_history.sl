# l2top_history - what the machine did, kept in a SQLite file: written by
# `l2 top --record`, shown by `l2 top` when it goes back in time
#
#   path 1 hist_open let h:Hist in            # 1: to write to it
#       h t hist_begin                        # t: the Top (l2top.sl) that is read
#       h t time 5 hist_sample                # after each top_read: these 5 seconds
#       h now hist_write                      # once in a while: all of them, at once
#   h hist_close end
#
#   path 0 hist_open let h:Hist in            # later, or another program
#       h time -1 hist_find ...               # the sample at that time
#       h t from to window hist_show          # t is the machine of that time
#   h hist_close end
#
# The file is an ordinary database, for sqlite3 and `l2 dbview` too; the
# numbers are integers:
#
#   samples    what the machine did: time (Unix seconds, the beginning), span
#              (the seconds the row stands for), seconds (how many of them
#              were seen), cpu and cpu_most (thousandths of the whole
#              machine), load (times 100), memory and swap (bytes in use),
#              disk_read ... net_out (bytes a second), processes, running,
#              threads
#   used       which programs mattered then: time, program, cpu (thousandths
#              of one core), memory (bytes), disk_read, disk_write (bytes a
#              second; NULL: not known, as of other users' programs)
#   programs   who they are: id, pid, started (Unix seconds), user, name, and
#              command, their arguments: NULL when that was not asked for
#   disks      how full the file systems were, once an hour
#   machine    its name, cores, memory, and since when it runs: a row more
#              when one of them changes
#
# What gets older is joined: samples of some seconds to minutes (after a
# day), minutes to hours (after two weeks).  A row is then the average of
# those it was made of; cpu_most is the most of them.  When the file reaches
# its limit that happens earlier, and in the end the oldest rows go.
#
# Everything is written in transactions: a program that is killed leaves the
# file as the last one left it.  Only one writes to a file (a lock on it says
# so), many can read it meanwhile.
#
# The words throw (except.sl) what sqlite.sl throws.  The time is always
# given, so a test can let a year pass.

import stdlib.sl
import arr.sl
import str.sl
import strs.sl
import strbuf.sl
import hma.sl
import quot.sl
import linux.sl
import fs.sl
import time.sl
import tz.sl
import errno.sl
import except.sl
import containers.sl
import enum.sl
import ring.sl
import on_failure.sl
import sqlite_write.sl
import ./proc.sl
import ./l2top.sl

const HIST_FORMAT 1             # the file's user_version
const HIST_LIMIT 33554432       # how large it gets when nobody says how large
const HIST_LEAST 1048576        # and the least one can say
const HIST_WAITING 1440         # samples kept while the file cannot be written to
const HIST_FINE 86400           # how long the samples of seconds are kept,
const HIST_MINUTES 1209600      # and those of a minute
const HIST_AT_ONCE 240          # the rows made in one transaction by joining
const HIST_ALL 0x7fffffffffff

# Of each sample these are kept: the first so many by
const HIST_BY_CPU 8
const HIST_BY_MEMORY 5
const HIST_BY_DISK 3            # (reading, and again writing)
const HIST_CPU_LEAST 5          # with at least half a percent of a core,
const HIST_DISK_LEAST 1024      # or a KiB a second

struct HistRow
    field time i64
    field span i64
    field seconds i64
    # the numbers of a sample, in the order of the file's columns
    field cpu i64
    field cpu_most i64
    field load i64
    field memory i64
    field swap i64
    field disk_read i64
    field disk_write i64
    field net_in i64
    field net_out i64
    field processes i64
    field running i64
    field threads i64
end
const HIST_VALUES 12            # so many
const __HIST_MOST 1             # cpu_most is not averaged

#__hist_value [*, r:HistRow | i:int] -> [* | p:ptr]
# Where number i of them is.
word __hist_value swap HistRow.cpu.addr swap cells + end

# A process that is in the file, or will be.
struct HistProg
    field id i64                # its number there, 0: none yet
    field fresh flag            # that number is from the transaction that is open
    field pid Pid
    field start i64             # as TopProc's
    field started i64           # Unix seconds
    field user str
    field name str
    field command str           # 0 0: not kept
end
make HistProgs Vec(HistProg)

# What one used.
struct HistUse
    field prog HistProg*
    field program i64           # its number (of one that comes from the file)
    field cpu i64
    field memory i64
    field read i64              # -1: not known
    field write i64
    field taken flag
end
make HistUses Vec(HistUse)

# A sample that is not in the file yet.
struct HistSample
    field row HistRow*
    field uses HistUses
end
make HistSamples Vec(HistSample)

make HistPrograms Map(int HistUse)

struct Hist
    field db Sqlite*
    field path str
    field writes flag
    field lock i64              # the descriptor that says who writes to it, or -1
    # the one who writes
    field limit i64
    field commands flag         # keep the programs' arguments too
    field booted i64            # when the machine began
    field top Top*
    field samples HistSamples
    field progs HistProgs
    field fine i64              # how long rows are kept as they are now
    field minutes i64
    field joined i64            # the hour in which everything old was joined
    field tidied i64            # the day in which its programs were looked through
    field spaces i64            # the time of the last rows in disks
    field lost i64              # samples that could not be written
end

# ---------------------------------------------------------------------------
#  The file
# ---------------------------------------------------------------------------

#hist_path [*] -> [* | path:str]
# Where it is when nobody says so: $XDG_STATE_HOME/l2/top.db, else
# ~/.local/state/l2/top.db (a new string).
word hist_path
    "XDG_STATE_HOME" getenv over 0 > and if "l2/top.db" path_join
    else 2drop "HOME" getenv ignore ".local/state/l2/top.db" path_join end
end

#__hist_floor [*, time:int | step:int] -> [* | time:int]
word __hist_floor let time step in time step / step * end end

#__hist_say [* | text:str] -> [*]
# Throws it; the text is a new string.
word __hist_say let text:str in SQ_MISUSE text err_new throw end end

#__hist_lock [* | path:str] -> [* | fd:int]
# Only one writes to a file.  The lock is not one of SQLite's, which last for
# a transaction: it is there as long as the program.
word __hist_lock
    let path:str in
        path O_RDONLY O_CLOEXEC bor 0 open_file as int let fd in
            fd 0 < if path fd strerror "%s: %s" sprintf __hist_say end
            # (LOCK_EX, LOCK_NB)
            fd 6 syscall.flock 0 < if
                fd as Fd close ignore
                path "another l2 top records to %s" sprintf __hist_say
            end
            fd
        end
    end
end

#__hist_tables [* | db:Sqlite] -> [*]
word __hist_tables
    let db:Sqlite in
        db sq-transaction
            db "CREATE TABLE IF NOT EXISTS samples(time INTEGER PRIMARY KEY, span INT, seconds INT, cpu INT, cpu_most INT, load INT, memory INT, swap INT, disk_read INT, disk_write INT, net_in INT, net_out INT, processes INT, running INT, threads INT)" sq_define drop
            db "CREATE TABLE IF NOT EXISTS used(time INT, program INT, cpu INT, memory INT, disk_read INT, disk_write INT, PRIMARY KEY(time, program)) WITHOUT ROWID" sq_define drop
            db "CREATE TABLE IF NOT EXISTS programs(id INTEGER PRIMARY KEY, pid INT, started INT, user TEXT, name TEXT, command TEXT)" sq_define drop
            db "CREATE TABLE IF NOT EXISTS disks(time INT, path TEXT, size INT, used INT, available INT, PRIMARY KEY(time, path)) WITHOUT ROWID" sq_define drop
            db "CREATE TABLE IF NOT EXISTS machine(time INTEGER PRIMARY KEY, booted INT, host TEXT, cores INT, memory INT, swap INT)" sq_define drop
            db HIST_FORMAT sq_set_user_version
        end
    end
end

#__hist_prog_free [* | g:HistProg] -> [*]
word __hist_prog_free
    let g:HistProg in
        g.user@ str_free g.name@ str_free g.command@ drop if g.command@ str_free end g hfree
    end
end

#hist_uses_free [* | uses:HistUses] -> [*]
word hist_uses_free let uses in uses HistUses.foreach hfree end uses HistUses.free end end

#__hist_sample_free [* | s:HistSample] -> [*]
word __hist_sample_free let s:HistSample in s.row@ hfree s.uses@ hist_uses_free s hfree end end

#hist_close [* | h:Hist] -> [*]
# Samples that were not written are gone.
word hist_close
    let h:Hist in
        h.db@ if h.db@ sq_close end
        h.lock@ 0 >= if h.lock@ as Fd close ignore end
        h.samples@ HistSamples.foreach __hist_sample_free end h.samples@ HistSamples.free
        h.progs@ HistProgs.foreach __hist_prog_free end h.progs@ HistProgs.free
        h.path@ drop if h.path@ str_free end
        h hfree
    end
end

#__hist_open_db [*, h:Hist | path:str] -> [*]
word __hist_open_db
    let h:Hist path:str in
        path h.writes@ if sq_open_write else sq_open end h.db!
        h.db@ let db:Sqlite in
            3000 db.wait!
            # (not into any database that is named by mistake)
            db "samples" sq_has_table? db "programs" sq_has_table? and not
            db sq_table_count 0 > h.writes@ not or and if path "%s is not a history of l2 top" sprintf __hist_say end
            db.user_version@ HIST_FORMAT > if path "%s was made by a newer l2 top" sprintf __hist_say end
            h.writes@ if db __hist_tables end
        end
    end
end

#hist_open [*, path:str | writes:flag] -> [* | h:Hist]
# Opens the file.  To write to it, it is made when it is not there, readable
# by its owner only.  Throws when it is not such a file, or when another
# program records to it.
word hist_open
    let path:str writes in
        Hist.size halloc as Hist let h:Hist in
            h Hist.size memzero
            -1 h.lock! writes h.writes! path str_copy h.path!
            HIST_LIMIT h.limit! HIST_FINE h.fine! HIST_MINUTES h.minutes!
            32 HistSamples.new h.samples! 32 HistProgs.new h.progs!
            defer on-failure h hist_close end
            writes if
                path path_dir let dir:str in
                    dir.len if dir mkdir_p let res in res 0 < if dir res strerror "%s: %s" sprintf __hist_say end end end
                end
                path O_RDWR O_CREAT bor O_CLOEXEC bor 0x180 open_file let fd:Fd in
                    fd 0 < if path fd strerror "%s: %s" sprintf __hist_say end
                    fd close ignore
                end
                path __hist_lock h.lock!
                h path __hist_open_db
            else
                0 let hot in
                    try h path __hist_open_db
                    catch
                        dup err_code SQ_HOT_JOURNAL == if drop 1 hot! else rethrow end
                    end
                    # its writer was killed at work: what it did not finish is
                    # undone by one who may write
                    hot if
                        h.db@ if h.db@ sq_close 0 h.db! end
                        path sq_open_write sq_close
                        h path __hist_open_db
                    end
                end
            end
            h
        end
    end
end
must-use

#hist_bytes [* | h:Hist] -> [* | n:int]
# What is in use of the file.  (It never gets smaller; pages that are free
# are used again.)
word hist_bytes
    let h:Hist in h.db@ let db:Sqlite in db.pages@ db.head.addr 36 + be32@ - db.page_size@ * end end
end

#__hist_from [*, c:SqRows | time:int] -> [* | c:SqRows]
# Only the rows from that time on.
word __hist_from
    let c time in
        sq_values_new let key:SqValues in key time sq_add_int c key sq_from drop key sq_values_free c end
    end
end

#__hist_back_from [*, c:SqRows | time:int] -> [* | c:SqRows]
# The rows from that time backwards.
word __hist_back_from
    let c time in
        sq_values_new let key:SqValues in key time sq_add_int c key sq_to sq_reverse drop key sq_values_free c end
    end
end

#__hist_last [*, db:Sqlite | table:str] -> [* | time:int]
# The time of its last row, -1 when it has none.
word __hist_last sq_rows sq_reverse let c in c sq-each time:int in time ret end -1 end end

#__hist_first [*, db:Sqlite | table:str] -> [* | time:int]
word __hist_first sq_rows let c in c sq-each time:int in time ret end -1 end end

# ---------------------------------------------------------------------------
#  Several rows as one
# ---------------------------------------------------------------------------

#hist_sum [*, h:Hist, lo:int | hi:int] -> [*, row:HistRow | uses:HistUses]
# What the machine did from lo to before hi, and what each program that is
# known used: averages over the seconds that were seen (row.seconds, 0: none
# is known), of cpu_most and of a program's memory the most.  Free the row
# with hfree and the programs with hist_uses_free.
word hist_sum
    let h:Hist lo hi in
        HistRow.size halloc as HistRow 32 HistUses.new 64 HistPrograms.new 64 da_new
        let row:HistRow uses ids times in
            row HistRow.size memzero lo row.time! hi lo - row.span!
            # (times: the time and the seconds of each row)
            h.db@ "samples" sq_rows lo __hist_from sq-each c time:int in
                time hi >= if break end
                c 2 sq_int 1 max let seconds in
                    times time da_push seconds da_push times!
                    row.seconds@ seconds + row.seconds!
                    HIST_VALUES for i in
                        c i 3 + sq_int row i __hist_value let x to:ptr in
                            to to @ i __HIST_MOST == if x max else x seconds * + end !
                        end
                    end
                end
            end
            row.seconds@ 1 max let all in
                HIST_VALUES for i in
                    i __HIST_MOST != if row i __hist_value let to:ptr in to to @ all 2 / + all / ! end end
                end
                0 let at in
                    h.db@ "used" sq_rows lo __hist_from sq-each c time:int in
                        time hi >= if break end
                        while at times da_len < if times at da_get time < else 0 end do at 2 + at! end
                        at times da_len < if times at da_get time == else 0 end if times at 1 + da_get else 1 end
                        ids c 1 sq_int HistPrograms.get
                        let seconds its u:HistUse known in
                            its ids!
                            known not if
                                HistUse.size halloc as HistUse u! u HistUse.size memzero
                                c 1 sq_int u.program! -1 u.read! -1 u.write!
                                ids c 1 sq_int u HistPrograms.set ids! uses u HistUses.push uses!
                            end
                            u.cpu@ c 2 sq_int seconds * + u.cpu!
                            u.memory@ c 3 sq_int max u.memory!
                            c 4 sq_null? not if u.read@ 0 max c 4 sq_int seconds * + u.read! end
                            c 5 sq_null? not if u.write@ 0 max c 5 sq_int seconds * + u.write! end
                        end
                    end
                end
                uses HistUses.foreach let u:HistUse in
                    u.cpu@ all 2 / + all / u.cpu!
                    u.read@ 0 >= if u.read@ all 2 / + all / u.read! end
                    u.write@ 0 >= if u.write@ all 2 / + all / u.write! end
                end end
            end
            times da_free ids HistPrograms.free
            row uses
        end
    end
end

# ---------------------------------------------------------------------------
#  What is recorded
# ---------------------------------------------------------------------------

#hist_begin [*, h:Hist, t:Top | now:int] -> [*]
# From now on t is what is recorded.  Processes that are in the file already
# keep their numbers there.
word hist_begin
    let h:Hist t:Top now in
        t h.top! 1 t.io!
        now t.uptime@ - h.booted!
        h.db@ "disks" __hist_last h.spaces!
        h.db@ "programs" sq_rows sq-each c rowid:int pid:int started:int user:str name:str command:str in
            c 5 sq_null? let bare in
                t pid as Pid top_find let p:TopProc in
                    p if
                        h.booted@ p.start@ PROC_HZ / + started - abs 2 <=
                        p.name@ p.name_len@ name streq and
                        bare h.commands@ not == and
                        bare if 1 else p.command@ p.command_len@ command streq end and
                    else 0 end
                    if
                        HistProg.size halloc as HistProg let g:HistProg in
                            g HistProg.size memzero
                            rowid g.id! pid as Pid g.pid! p.start@ g.start! started g.started!
                            user str_copy g.user! name str_copy g.name!
                            bare not if command str_copy g.command! end
                            h.progs@ g HistProgs.push h.progs!
                        end
                    end
                end
            end
        end
    end
end

#__hist_prog [*, h:Hist | p:TopProc] -> [* | g:HistProg]
word __hist_prog
    let h:Hist p:TopProc in
        h.progs@ HistProgs.foreach let g:HistProg in
            g.pid@ p.pid@ == g.start@ p.start@ == and if
                # (a program that starts another in its place has another name)
                g.name@ p.name@ p.name_len@ streq
                h.commands@ if g.command@ p.command@ p.command_len@ streq and end
                if g ret end
            end
        end end
        HistProg.size halloc as HistProg let g:HistProg in
            g HistProg.size memzero
            p.pid@ g.pid! p.start@ g.start! h.booted@ p.start@ PROC_HZ / + g.started!
            p.user@ TopUser.name@ p.user@ TopUser.name_len@ str_copy g.user!
            p.name@ p.name_len@ str_copy g.name!
            h.commands@ if p.command@ p.command_len@ str_copy g.command! end
            h.progs@ g HistProgs.push h.progs!
            g
        end
    end
end

#__hist_take [*, h:Hist, uses:HistUses, by:TopBy, n:int | least:int] -> [* | uses:HistUses]
# The first n processes by that number, when it is at least so much.
word __hist_take
    let h:Hist uses by n least in
        h.top@ let t:Top in
            t by -1 top_sort
            t.procs@ ProcList.len n min for i in
                t.procs@ i ProcList.get let p:TopProc in
                    by match
                        [TopBy.cpu] => p.cpu@
                        [TopBy.memory] => p.memory@
                        [TopBy.read] => p.read_rate@
                        [_] => p.write_rate@
                    end least < if break end
                    h p __hist_prog let g:HistProg in
                        0 let there in
                            uses HistUses.foreach HistUse.prog@ g == if 1 there! end end
                            there not if
                                HistUse.size halloc as HistUse let u:HistUse in
                                    u HistUse.size memzero
                                    g u.prog! p.cpu@ u.cpu! p.memory@ u.memory! p.read_rate@ u.read! p.write_rate@ u.write!
                                    uses u HistUses.push uses!
                                end
                            end
                        end
                    end
                end
            end
        end
        uses
    end
end

#hist_sample [*, h:Hist, time:int | span:int] -> [*]
# What the Top of hist_begin read last is the sample of the span seconds from
# time on.  It is written by the next hist_write.
word hist_sample
    let h:Hist time span in
        h.top@ HistRow.size halloc as HistRow HistSample.size halloc as HistSample
        let t:Top r:HistRow s:HistSample in
            r HistRow.size memzero
            time r.time! span r.span! span r.seconds!
            t.cpu@ r.cpu! t.cpu@ r.cpu_most! 0 t.loads@[] r.load!
            t.memory_used@ r.memory! t.swap_used@ r.swap!
            t.disk_read@ r.disk_read! t.disk_write@ r.disk_write!
            t.net_in@ r.net_in! t.net_out@ r.net_out!
            t.count@ r.processes! t.running@ r.running! t.threads@ r.threads!
            r s.row!
            h 16 HistUses.new TopBy.cpu HIST_BY_CPU HIST_CPU_LEAST __hist_take s.uses!
            h s.uses@ TopBy.memory HIST_BY_MEMORY 1 __hist_take s.uses!
            h s.uses@ TopBy.read HIST_BY_DISK HIST_DISK_LEAST __hist_take s.uses!
            h s.uses@ TopBy.write HIST_BY_DISK HIST_DISK_LEAST __hist_take s.uses!
            h.samples@ s HistSamples.push h.samples!
        end
    end
end

# ---- Into the file -----------------------------------------------------------

#__hist_put_row [*, db:Sqlite | r:HistRow] -> [*]
word __hist_put_row
    let db:Sqlite r:HistRow in
        sq_values_new let vs:SqValues in
            defer vs sq_values_free end
            vs r.time@ sq_add_int vs r.span@ sq_add_int vs r.seconds@ sq_add_int
            HIST_VALUES for i in vs r i __hist_value @ sq_add_int end
            db "samples" vs sq_insert drop
        end
    end
end

#__hist_put_use [*, db:Sqlite, time:int, program:int | u:HistUse] -> [*]
word __hist_put_use
    let db:Sqlite time program u:HistUse in
        sq_values_new let vs:SqValues in
            defer vs sq_values_free end
            vs time sq_add_int vs program sq_add_int vs u.cpu@ sq_add_int vs u.memory@ sq_add_int
            u.read@ 0 < if vs sq_add_null else vs u.read@ sq_add_int end
            u.write@ 0 < if vs sq_add_null else vs u.write@ sq_add_int end
            db "used" vs sq_insert drop
        end
    end
end

#__hist_id [*, db:Sqlite | g:HistProg] -> [* | id:int]
# The process's number in the file; a new one gets one.
word __hist_id
    let db:Sqlite g:HistProg in
        g.id@ if g.id@ ret end
        sq_values_new let vs:SqValues in
            defer vs sq_values_free end
            vs sq_add_null vs g.pid@ as int sq_add_int vs g.started@ sq_add_int
            vs g.user@ sq_add_text vs g.name@ sq_add_text
            g.command@ drop if vs g.command@ sq_add_text else vs sq_add_null end
            db "programs" vs sq_insert g.id! 1 g.fresh!
        end
        g.id@
    end
end

#__hist_there? [*, db:Sqlite | time:int] -> [* | flag:flag]
# Whether there is a sample of that time.
word __hist_there?
    let db:Sqlite time in
        db "samples" sq_rows let c:SqRows in c time sq_find c sq_rows_free end
    end
end

#__hist_put_machine [*, h:Hist | time:int] -> [*]
# A row when the machine is not what it was.
word __hist_put_machine
    let h:Hist time in
        h.db@ h.top@ let db:Sqlite t:Top in
            db "machine" sq_rows sq_reverse sq-each booted:int host:str cores:int memory:int swap:int in
                booted h.booted@ - abs 60 <=
                host t.host@ t.host_len@ streq and
                cores t.core_count@ == and memory t.memory@ == and swap t.swap@ == and if ret end
                break
            end
            # (the clock was set back)
            time db "machine" __hist_last <= if ret end
            db "machine" sq-insert time:int booted:int host:str cores:int memory:int swap:int in
                time h.booted@ t.host@ t.host_len@ t.core_count@ t.memory@ t.swap@
            end drop
        end
    end
end

#__hist_put_spaces [*, h:Hist | now:int] -> [*]
# How full the file systems are, once an hour.
word __hist_put_spaces
    let h:Hist now in
        now 3600 / h.spaces@ 3600 / <= if ret end
        h.top@ Top.mounts@ TopMounts.foreach let m:TopMount in
            h.db@ "disks" sq-insert time:int path:str size:int used:int available:int in
                now m.path@ m.path_len@ m.size@ m.used@ m.available@
            end drop
        end end
        now h.spaces!
    end
end

# ---- What gets older ---------------------------------------------------------

#__hist_drop [*, h:Hist, lo:int | hi:int] -> [*]
# Takes out the samples from lo to before hi, and what was used then.
word __hist_drop
    let h:Hist lo hi in
        h.db@ 64 da_new sq_values_new let db:Sqlite rows key:SqValues in
            defer rows da_free key sq_values_free end
            db "samples" sq_rows lo __hist_from sq-each time:int in time hi >= if break end rows time da_push rows! end
            rows da_foreach let time in db "samples" time sq_delete drop end end
            rows da_clear rows!
            db "used" sq_rows lo __hist_from sq-each time:int program:int in
                time hi >= if break end rows time da_push program da_push rows!
            end
            rows da_len 2 / for i in
                key sq_values_clear key rows i 2 * da_get sq_add_int key rows i 2 * 1 + da_get sq_add_int
                db "used" key sq_delete_key drop
            end
        end
    end
end

#__hist_mark [*, uses:HistUses, by:TopBy, n:int | least:int] -> [* | uses:HistUses]
# The first n by that number are taken.
word __hist_mark
    let uses by n least in
        q( by | let u:HistUse in
            by @ match
                [TopBy.cpu] => u.cpu@
                [TopBy.memory] => u.memory@
                [TopBy.read] => u.read@
                [_] => u.write@
            end
        end )
        let q in
            uses q( q | let a b in b q @ qcall a q @ qcall - end ) let order in order HistUses.sort_by order qfree end uses!
            uses HistUses.len n min for i in
                uses i HistUses.get let u:HistUse in u q qcall least >= if 1 u.taken! end end
            end
            q qfree
        end
        uses
    end
end

#__hist_join_one [*, h:Hist, lo:int | step:int] -> [*]
# The samples of these step seconds become one, with the programs that
# mattered most in it.
word __hist_join_one
    let h:Hist lo step in
        h lo lo step + hist_sum let row:HistRow uses in
            defer row hfree uses hist_uses_free end
            h lo lo step + __hist_drop
            row.seconds@ step min row.seconds!
            h.db@ row __hist_put_row
            uses TopBy.cpu HIST_BY_CPU 1 __hist_mark TopBy.memory HIST_BY_MEMORY 1 __hist_mark
            TopBy.read HIST_BY_DISK 1 __hist_mark TopBy.write HIST_BY_DISK 1 __hist_mark uses!
            uses HistUses.foreach let u:HistUse in u.taken@ if h.db@ lo u.program@ u __hist_put_use end end end
        end
    end
end

#__hist_join [*, h:Hist, before:int, step:int | most:int] -> [* | done:flag]
# Joins the rows from before that time that stand for less than step seconds,
# the oldest first; 0 when there are more than most.
word __hist_join
    let h:Hist before step most in
        # (they lie together: what is older was joined before)
        64 da_new -1 let starts last in
            h.db@ "samples" sq_rows before step __hist_floor 1 - __hist_back_from
            sq-each time:int span:int in
                span step >= if break end
                time step __hist_floor let start in
                    start last != if starts start da_push starts! start last! end
                end
            end
            starts da_len let n in
                n most min for i in h starts n 1 - i - da_get step __hist_join_one end
                starts da_free
                n most <=
            end
        end
    end
end

#__hist_tidy [* | h:Hist] -> [*]
# Forgets the programs that no row names any more.
word __hist_tidy
    let h:Hist in
        h.db@ 256 HistPrograms.new 64 da_new let db:Sqlite named gone in
            db "used" sq_rows sq-each program:int in named program 0 as HistUse HistPrograms.set named! end
            db "programs" sq_rows sq-each rowid:int in
                named rowid HistPrograms.has? swap named! not if gone rowid da_push gone! end
            end
            gone da_foreach let id in
                db "programs" id sq_delete drop
                h.progs@ HistProgs.foreach let g:HistProg in g.id@ id == if 0 g.id! 0 g.fresh! end end end
            end end
            gone da_free named HistPrograms.free
        end
    end
end

#__hist_drop_disks [*, h:Hist | before:int] -> [*]
word __hist_drop_disks
    let h:Hist before in
        h.db@ sq_values_new strlist_new 16 da_new let db:Sqlite key:SqValues paths times in
            defer
                key sq_values_free times da_free
                paths strlist_len for i in paths i strlist_get str_free end paths strlist_free
            end
            db "disks" sq_rows sq-each time:int path:str in
                time before >= if break end
                times time da_push times! paths path str_copy strlist_push paths!
            end
            times da_len for i in
                key sq_values_clear key times i da_get sq_add_int key paths i strlist_get sq_add_text
                db "disks" key sq_delete_key drop
            end
        end
    end
end

#__hist_fit [*, h:Hist | now:int] -> [*]
# Makes room when the file has reached its limit: joins earlier, down to a
# day of minutes and an hour of seconds; then the oldest eighth goes, as
# often as it takes.
word __hist_fit
    let h:Hist now in
        # (the last quarter of a MiB is for what the next rows need)
        while h hist_bytes h.limit@ 262144 - > do
            h.minutes@ 86400 > if
                h.minutes@ 2 / 86400 max h.minutes! h now h.minutes@ - 3600 HIST_ALL __hist_join drop
            elif h.fine@ 3600 > if
                h.fine@ 2 / 3600 max h.fine! h now h.fine@ - 60 HIST_ALL __hist_join drop
            else
                h.db@ "samples" __hist_first h.db@ "samples" __hist_last let first last in
                    first last >= if break end
                    first last first - 8 / + 1 + let before in
                        h first before __hist_drop h before __hist_drop_disks
                    end
                end
            end
            h __hist_tidy
        end
    end
end

#__hist_older [*, h:Hist | now:int] -> [*]
# Joins what is old enough, once an hour (in parts, when there is much), and
# keeps the file within its limit.
word __hist_older
    let h:Hist now in
        now 3600 / h.joined@ != if
            h now h.fine@ - 60 HIST_AT_ONCE __hist_join h now h.minutes@ - 3600 HIST_AT_ONCE __hist_join and if
                now 3600 / h.joined!
                now 86400 / h.tidied@ != if h __hist_tidy now 86400 / h.tidied! end
            end
        end
        h now __hist_fit
    end
end

#__hist_put [*, h:Hist | now:int] -> [*]
# All of it in one transaction.
word __hist_put
    let h:Hist now in
        h.db@ let db:Sqlite in
            db sq-transaction
                h h.samples@ 0 HistSamples.get HistSample.row@ HistRow.time@ __hist_put_machine
                h.samples@ HistSamples.foreach let s:HistSample in
                    # (the clock was set back: that time is there)
                    s.row@ let r:HistRow in
                        db r.time@ __hist_there? not if
                            db r __hist_put_row
                            s.uses@ HistUses.foreach let u:HistUse in db r.time@ db u.prog@ __hist_id u __hist_put_use end end
                        end
                    end
                end end
                h h.samples@ 0 HistSamples.get HistSample.row@ HistRow.time@ __hist_put_spaces
                h now __hist_older
            end
        end
    end
end

#__hist_written [* | h:Hist] -> [*]
# The samples are in the file: they go, and the programs that have ended.
word __hist_written
    let h:Hist in
        h.samples@ HistSamples.foreach __hist_sample_free end h.samples@ HistSamples.clear h.samples!
        h.progs@ HistProgs.len HistProgs.new let left in
            h.progs@ HistProgs.foreach let g:HistProg in
                0 g.fresh!
                h.top@ g.pid@ top_find let p:TopProc in p if p.start@ g.start@ == else 0 end end
                if left g HistProgs.push left! else g __hist_prog_free end
            end end
            h.progs@ HistProgs.free left h.progs!
        end
    end
end

#hist_write [*, h:Hist | now:int] -> [* | err:int]
# Writes the samples: 0, or why it could not be done now (SQ_LOCKED: someone
# reads the file, or -ENOSPC: the disk is full), and they wait for the next
# time, the last HIST_WAITING of them.  Throws anything else.
word hist_write
    let h:Hist now in
        h.samples@ HistSamples.len 0 == if 0 ret end
        h.fine@ h.minutes@ h.joined@ h.tidied@ h.spaces@ 0
        let fine minutes joined tidied spaces err in
            try h now __hist_put catch err! end
            err 0 == if h __hist_written 0 ret end
            # nothing of it was done
            h.progs@ HistProgs.foreach let g:HistProg in g.fresh@ if 0 g.id! 0 g.fresh! end end end
            fine h.fine! minutes h.minutes! joined h.joined! tidied h.tidied! spaces h.spaces!
            err err_code let code in
                code SQ_LOCKED == code ENOSPC neg == or not if err throw end
                while h.samples@ HistSamples.len HIST_WAITING > do
                    h.samples@ 0 HistSamples.remove __hist_sample_free h.samples! h.lost@ 1 + h.lost!
                end
                code
            end
        end
    end
end

# ---------------------------------------------------------------------------
#  A time that is over
# ---------------------------------------------------------------------------

#hist_find [*, h:Hist, time:int | dir:int] -> [*, time:int, span:int | found:flag]
# The last sample that began at that time or before (dir -1), or the first
# from then on (1).
word hist_find
    let h:Hist time dir in
        h.db@ "samples" sq_rows time dir 0 < if __hist_back_from else __hist_from end let c in
            c sq-each time:int span:int in time span 1 ret end
        end
        0 0 0
    end
end

#hist_ends [* | h:Hist] -> [*, first:int, last:int | found:flag]
# The times of the first and the last sample.
word hist_ends
    let h:Hist in
        h.db@ "samples" __hist_first h.db@ "samples" __hist_last let first last in first last first 0 >= end
    end
end

#hist_step [* | window:int] -> [* | seconds:int]
# How long a point of a chart over so many seconds is.
word hist_step let window in window 1200 <= if 5 else window 239 + 240 / end end end

const __HIST_LINES 10           # what is kept of a point: its seconds, and
                                # the first nine numbers of its rows

#__hist_ring [*, t:Top | i:int] -> [* | ring:Ring]
# Where number i is drawn from, 0: it is not.
word __hist_ring
    let t:Top i in
        i match
            [0] => t.past_cpu@ [1] => t.past_most@ [3] => t.past_memory@ [4] => t.past_swap@
            [5] => t.past_read@ [6] => t.past_write@ [7] => t.past_in@ [8] => t.past_out@
            [_] => 0 as Ring
        end
    end
end

#__hist_charts [*, h:Hist, t:Top, hi:int | window:int] -> [*]
# Fills the Top's rings with the seconds before hi.
word __hist_charts
    let h:Hist t:Top hi window in
        window hist_step let step in
        window step / hi let n end_at in
        n __HIST_LINES * cells halloc end_at n step * - let acc lo in
            acc n __HIST_LINES * cells memzero
            # (a row can begin up to an hour before)
            h.db@ "samples" sq_rows lo 3600 - __hist_from sq-each c time:int span:int in
                time hi >= if break end
                time lo max time span + hi min let at stop in
                    while at stop < do
                        at lo - step / let k in
                            lo k 1 + step * + stop min let next in
                                acc k __HIST_LINES * cells + next at - let to:ptr w in
                                    to to @ w + !
                                    __HIST_LINES 1 - for i in
                                        to i 1 + cells + c i 3 + sq_int
                                        i __HIST_MOST == if to i 1 + cell@ max else w * to i 1 + cell@ + end !
                                    end
                                end
                                next at!
                            end
                        end
                    end
                end
            end
            t.past_most@ 0 == if TOP_HISTORY ring_new t.past_most! end
            __HIST_LINES 1 - for i in
                t i __hist_ring let ring:Ring in
                    ring if
                        ring ring_clear
                        n for k in
                            acc k __HIST_LINES * cells + let from:ptr in
                                ring
                                from @ 0 == if TOP_UNKNOWN
                                else from i 1 + cell@ i __HIST_MOST != if from @ / end end
                                ring_push
                            end
                        end
                    end
                end
            end
            acc hfree
        end end end
    end
end

#__hist_machine [*, h:Hist, t:Top | time:int] -> [*]
# What the machine was then.
word __hist_machine
    let h:Hist t:Top time in
        "" 0 0 0 0 let host:str booted cores memory swap in
            h.db@ "machine" sq_rows sq-each c in
                # (the first one also counts for what is before it)
                c 0 sq_int time > host.len and if break end
                host.len if host str_free end
                c 1 sq_int booted! c 2 sq_text str_copy host! c 3 sq_int cores! c 4 sq_int memory! c 5 sq_int swap!
            end
            t.host@ if t.host@ t.host_len@ str_free else "" str_copy t.container_len! t.container! end
            host.len if host else "" str_copy end t.host_len! t.host!
            cores t.core_count! memory t.memory! swap t.swap!
            time booted - 0 max t.uptime!
        end
    end
end

#__hist_spaces [*, h:Hist, t:Top | time:int] -> [*]
# How full the file systems were at that time or some time before.
word __hist_spaces
    let h:Hist t:Top when_ in
        -1 let at in
            h.db@ "disks" sq_rows when_ __hist_back_from sq-each time:int path:str size:int used:int available:int in
                at 0 < if time at! end
                time at != if break end
                t path top_add_mount let m:TopMount in size m.size! used m.used! available m.available! end
            end
        end
    end
end

#hist_show [*, h:Hist, t:Top, lo:int, hi:int | window:int] -> [*]
# Makes t (a top_new of its own) the machine from lo to before hi, with the
# window seconds before hi in its charts.
word hist_show
    let h:Hist t:Top lo hi window in
        t top_forget
        lo t.at! hi lo - t.span!
        h.db@ sq_hold
        try
            h lo hi hist_sum let row:HistRow uses in
                row.cpu@ t.cpu! 0 row.load@ t.loads![] 1 -1 t.loads![] 2 -1 t.loads![]
                row.memory@ t.memory_used! row.swap@ t.swap_used! -1 t.memory_cached!
                row.disk_read@ t.disk_read! row.disk_write@ t.disk_write!
                row.net_in@ t.net_in! row.net_out@ t.net_out!
                row.processes@ t.count! row.running@ t.running! row.threads@ t.threads!
                h.db@ "programs" sq_rows let c:SqRows in
                    uses HistUses.foreach let u:HistUse in
                        c u.program@ sq_find if
                            t c 1 sq_int as Pid c 3 sq_text c 4 sq_text c 5 sq_null? if c 4 else c 5 end sq_text top_add let p:TopProc in
                                c 2 sq_int p.start! u.cpu@ p.cpu! u.memory@ p.memory!
                                u.read@ p.read_rate! u.write@ p.write_rate!
                            end
                        end
                    end end
                    c sq_rows_free
                end
                row hfree uses hist_uses_free
            end
            h t hi 1 - __hist_machine
            h t hi 1 - __hist_spaces
            t "all" top_add_net let n:TopNet in t.net_in@ n.in_rate! t.net_out@ n.out_rate! end
            h t hi window __hist_charts
        finally
            h.db@ sq_release
        end
    end
end

# ---------------------------------------------------------------------------
#  A time as people write it
# ---------------------------------------------------------------------------

#__hist_two [* | s:str] -> [*, n:int | ok:flag]
# A number of one or two digits.
word __hist_two let s:str in s.len 1 < s.len 2 > or if 0 0 else s parse_int end end end

#__hist_clock [* | s:str] -> [*, seconds:int | ok:flag]
# `3:00`, `23:59:59`: the seconds since midnight.
word __hist_clock
    let s:str in
        s ':' split_char let parts in
            defer parts strlist_free end
            parts strlist_len let n in
                n 2 < n 3 > or if 0 0 ret end
                0 let sum in
                    n for i in
                        parts i strlist_get __hist_two let x ok in
                            ok not x i if 59 else 23 end > or if 0 0 ret end
                            sum 60 * x + sum!
                        end
                    end
                    sum n 2 == if 60 * end 1
                end
            end
        end
    end
end

#__hist_day [* | s:str] -> [*, days:int | ok:flag]
# `2026-12-26`: the days since 1970.
word __hist_day
    let s:str in
        s '-' split_char let parts in
            defer parts strlist_free end
            parts strlist_len 3 != if 0 0 ret end
            parts 0 strlist_get parse_int parts 1 strlist_get __hist_two parts 2 strlist_get __hist_two
            let y yok m mok d dok in
                yok mok and dok and y 1970 >= and y 9999 <= and m 1 >= and m 12 <= and d 1 >= and not if 0 0 ret end
                y m d days_from_civil let days in
                    # (not 31 February)
                    days civil_from_days let y2 m2 d2 in m2 m == d2 d == and end if days 1 else 0 0 end
                end
            end
        end
    end
end

#__hist_unix [*, days:int | seconds:int] -> [* | time:int]
# That day and clock time in the user's zone.
word __hist_unix
    let days seconds in
        days 86400 * seconds + let local in
            local local local_offset - let time in local time local_offset - end
        end
    end
end

#hist_time [*, text:str | now:int] -> [*, time:int | ok:flag]
# A time that is over: `3:00` (the last one there was), `yesterday 3:00`,
# `today 3:00`, `2026-12-26`, `2026-12-26 3:00:05`, or how long ago: `-90s`,
# `-30m`, `-2h`, `-3d`.  0 0 when it is none of these.
word hist_time
    let text:str now in
        text trim text!
        text.len 2 > if text.ptr u8@ '-' == else 0 end if
            text.ptr 1 + text.len 2 - parse_int text.ptr text.len 1 - + u8@ let n ok unit in
                unit match ['s'] => 1 ['m'] => 60 ['h'] => 3600 ['d'] => 86400 [_] => 0 end let each in
                    ok n 0 >= and n 100000000 < and each and if now n each * - 1 else 0 0 end ret
                end
            end
        end
        now now local_offset + 86400 / let today in
            text ' ' str_cut drop let first:str rest:str in
                rest trim rest!
                first __hist_clock if
                    let clock in
                        rest.len if 0 0 ret end
                        today clock __hist_unix let time in time now > if today 1 - clock __hist_unix else time end 1 ret end
                    end
                end drop
                first "today" streq_ci if today 1
                elif first "yesterday" streq_ci if today 1 - 1
                else first __hist_day end
                let day ok in
                    ok not if 0 0 ret end
                    rest.len 0 == if day 0 __hist_unix 1 ret end
                    rest __hist_clock let clock known in known if day clock __hist_unix 1 else 0 0 end end
                end
            end
        end
    end
end
