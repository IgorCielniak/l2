# l2cache - what L2 keeps in the user's folder for the next time, and the
# limit of it
#
#   ~/.cache/l2/run/HASH        a program of l2 run, and its build cache
#   ~/.cache/l2/find/HASH       a program of l2 find
#   ~/.cache/l2/mux/HASH        a script of l2 mux
#   ~/.cache/l2s/build-HASH     a build script's program, and its cache
#   ~/.cache/l2s/helper-HASH    what calls C functions at compile time
#
# ($XDG_CACHE_HOME for ~/.cache.)  All of it is made again when it is missing.
# One limit is for all of it together: $L2_CACHE_MAX_MB, 512 when it is not
# set, as for a project's build cache.  Who uses an entry says so:
#
#   dir cache_use                # the folder, made, marked as used and held
#   cache_clean_sometimes        # at most once an hour: the limit kept
#
# When the entries take more than the limit, those not used for the longest
# time go, until 80% of it is left.  None goes that a process has in use: a
# lock (flock) on it, which ends with the process, one used in the last ten
# minutes, and one that a program runs from.  Two that clean at once do not
# disturb each other, nor does one that is killed: an entry is renamed before
# it is removed, so nobody finds half of one.
#
# The same cleaning takes files that only earlier versions of L2 made, the
# sockets of --live programs that were killed and the compiler's temporary
# files of runs that were.  A name that L2 never gives is left alone, and so
# is what belongs to another user.
#
# `l2 run`, `l2 find`, `l2 mux`, `l2 clean`, `l2 doctor` and the compiler use it.

import stdlib.sl
import str.sl
import strbuf.sl
import linux.sl
import fs.sl
import dyn_arr.sl
import math.sl only INT_MAX
import quot.sl

const CACHE_MAX_MB 512          # the limit when L2_CACHE_MAX_MB is not set
const CACHE_CLEAN_EVERY 3600    # seconds between two cleanings
const CACHE_GRACE 600           # what was used in so many seconds stays

# A thing that is kept.
struct CacheEntry
    field path ptr              # (the first compiler of a build knows no fields of kind str)
    field path_n int
    field used int              # when it was used last (seconds since 1970)
    field size int              # the bytes of its files
    field old flag              # of an earlier version, or half removed: not needed
end

#entry_path [* | e:CacheEntry] -> [* | path:str]
word entry_path let e:CacheEntry in e.path@ e.path_n@ end end

# ---------------------------------------------------------------------------
#  What a path is
# ---------------------------------------------------------------------------

sized_global _cache_st 144     # a struct stat
sized_global __cache_ts 16      # a struct timespec

#lstat [* | path:str] -> [* | ok:flag]
# What the path itself is, for the words below.
word lstat
    0 _fs_cpath let z in
        z 0 < if 0 ret end
        z _cache_st syscall.lstat 0 ==
    end
end

word st-mode _cache_st 24 + u32@ end
word st-uid _cache_st 28 + u32@ end
word st-size _cache_st 48 + @ end
word st-mtime _cache_st 88 + @ end
word st-dir? st-mode S_IFMT band S_IFDIR == end
word st-socket? st-mode S_IFMT band 0o140000 == end

#__now [*] -> [* | seconds:int]
word __now
    0 __cache_ts syscall.clock_gettime drop
    __cache_ts @
end

# ---------------------------------------------------------------------------
#  The folder and the limit
# ---------------------------------------------------------------------------

#cache_home [*] -> [* | dir:str]
# $XDG_CACHE_HOME, else ~/.cache; "" when there is no home folder.
word cache_home
    "XDG_CACHE_HOME" getenv over 0 > and if ret end
    2drop "HOME" getenv over 0 > and if ".cache" path_join else 2drop "" end
end

#cache_limit [*] -> [* | bytes:int]
# How much may be kept; 0: any amount.
word cache_limit
    "L2_CACHE_MAX_MB" getenv over 0 > and if parse_int not if drop CACHE_MAX_MB end else 2drop CACHE_MAX_MB end
    0 max 1048576 *
end

# ---------------------------------------------------------------------------
#  Entries in use
# ---------------------------------------------------------------------------

const __LOCK_SH 1
const __LOCK_EX 2
const __LOCK_NB 4

#__hold [*, path:str | how:int] -> [* | fd:int]
# The file or folder locked, as long as the descriptor is open: a negative
# errno when it is not there (-ENOENT) or another has it (-EAGAIN).  What it
# is stands in _cache_st.
word __hold
    let p:str how in
        p O_RDONLY O_CLOEXEC bor O_NONBLOCK bor O_NOFOLLOW bor 0 open_file as int let fd in
            fd 0 < if fd ret end
            # (a file system without locks: the time it was used has to do)
            fd how syscall.flock -11 == if fd syscall.close drop -11 ret end
            # (removed while this waited, and perhaps made anew)
            p lstat _cache_st 8 + @ fd _cache_st syscall.fstat drop _cache_st 8 + @ == and not if
                fd syscall.close drop -2 ret
            end
            fd
        end
    end
end

#__touch [* | fd:int] -> [*]
word __touch 0 0 0 syscall.utimensat drop end

#cache_use [* | dir:str] -> [* | fd:int]
# The folder, made when it is missing, marked as used now; it is not removed
# while the descriptor is open, which a program started by this one does not
# get.  A negative errno when it cannot be made.
word cache_use
    let d:str in
        100 for
            d mkdir_p dup 0 < if ret end drop
            d __LOCK_SH __hold let fd in
                fd 0 >= if fd __touch fd ret end
                fd -2 != if fd ret end
            end
        end
        -2
    end
end

#cache_use_file [* | path:str] -> [* | fd:int]
# The same of a file that has to be there.
word cache_use_file
    __LOCK_SH __LOCK_NB bor __hold let fd in
        fd 0 >= if fd __touch end
        fd
    end
end

# ---------------------------------------------------------------------------
#  What is kept
# ---------------------------------------------------------------------------

#__hex? [*, s:str | from:int] -> [* | n:int]
# How many hexadecimal digits are there.
word __hex?
    let s:str from in
        from while dup s.len < if s.ptr over + u8@ let c in c is_digit? c 'a' >= c 'f' <= and or end else 0 end do 1 + end
        from -
    end
end

#__kind [*, name:str, prefix:str | digits:int] -> [* | kind:int]
# Of a name in a folder of ours: 0 one L2 never gives, 1 an entry's (the
# prefix and the digits), 2 what is left of one that was being removed or made.
word __kind
    let n:str p:str digits in
        n p starts_with? not if 0 ret end
        n p.len __hex? digits != if 0 ret end
        p.len digits + let k in
            n.ptr k + n.len k - let rest:str in
                rest.len 0 == if 1 ret end
                rest ".gone" streq if 2 ret end
                # (a helper is made as helper-HASH.PID)
                rest "." starts_with? if rest.ptr 1 + rest.len 1 - parse_int nip if 2 ret end end
                0
            end
        end
    end
end

#__measure [*, path:str | e:CacheEntry] -> [*]
word __measure
    let p:str e:CacheEntry in
        p lstat not if ret end
        st-mtime e.used@ max e.used!
        st-dir? not if st-size e.size@ + e.size! ret end
        p listdir let dl in
            dl 0 < if ret end
            dl dl_len for i in
                p dl i dl_name path_join let q:str in q e __measure q str_free end
            end
            dl dl_free
        end
    end
end

#__entries [*, list:ptr, dir:str | kind:Quot] -> [* | list:ptr]
# The user's own entries of the folder: kind [*, name:ptr | len:int] -> [* | k:int] as __kind.
word __entries
    let l d:str kind:Quot in
        d listdir let dl in
            dl 0 < if l ret end
            dl dl_len for i in
                dl i dl_name kind qcall let k in
                    k 0 == if continue end
                    d dl i dl_name path_join let p:str in
                        p lstat if st-uid syscall.geteuid == else 0 end if
                            CacheEntry.size halloc as CacheEntry let e:CacheEntry in
                                p e.path_n! e.path! 0 e.used! 0 e.size! k 2 == e.old!
                                p e __measure
                                l e da_push l!
                            end
                        else p str_free end
                    end
                end
            end
            dl dl_free
        end
        l
    end
end

#cache_entries [*] -> [* | list:ptr]
# All that is kept, a dyn_arr of CacheEntry, the one not used for the longest
# time first.
word cache_entries
    64 da_new
    cache_home let base:str in
        base.len 0 == if ret end
        base "l2/run" path_join q( "" 16 __kind ) __entries
        base "l2/find" path_join q( "" 16 __kind ) __entries
        base "l2/mux" path_join q( "" 16 __kind ) __entries
        base "l2s" path_join q( "build-" 16 __kind ) __entries
        base "l2s" path_join q( "helper-" 16 __kind ) __entries
        base "l2" path_join q( cache_old_name? 2 * ) __entries
    end
    q( swap CacheEntry.used@ swap CacheEntry.used@ - ) da_sort_by
end

#cache_old_name? [* | name:str] -> [* | flag:flag]
# A file in ~/.cache/l2 that only earlier versions of L2 made.
word cache_old_name?
    let n:str in
        n ".pack" ends_with? not if 0 ret end
        n.ptr n.len 5 - let s:str in
            s "peephole-v1-" 12 __kind 1 == s "x86-code-v1-" 12 __kind 1 == or
        end
    end
end

#cache_free [* | list:ptr] -> [*]
word cache_free
    let l in
        l da_len for i in l i da_get as CacheEntry let e:CacheEntry in e entry_path str_free e hfree end end
        l da_free
    end
end

#cache_total [* | list:ptr] -> [* | bytes:int]
word cache_total
    0 let l n in
        l da_len for i in l i da_get CacheEntry.size@ n + n! end
        n
    end
end

# ---------------------------------------------------------------------------
#  Removing
# ---------------------------------------------------------------------------

#__running [*] -> [* | sb:ptr]
# The files that the user's processes run, a line each and one before (a strbuf).
word __running
    1024 strbuf_new "\n" strbuf_append
    "/proc" listdir 4096 halloc let sb dl buf in
        dl 0 >= if
            dl dl_len for i in
                dl i dl_name let n:str in
                    n parse_int nip not if continue end
                    "/proc/" n str_cat let d:str in
                        d "/exe" str_cat let p:str in
                            p 0 _fs_cpath buf 4096 syscall.readlink let k in
                                k 0 > if sb buf k strbuf_append "\n" strbuf_append sb! end
                            end
                            p str_free
                        end
                        d str_free
                    end
                end
            end
            dl dl_free
        end
        buf hfree
        sb
    end
end

#__run-from? [*, path:str | running:ptr] -> [* | flag:flag]
# Whether one of them is the file, or in the folder.
word __run-from?
    let p:str running in
        p realpath 0 < if str_free 0 ret end
        let r:str in
            "\n" r str_cat let q:str in
                q "/" str_cat let dir:str in
                    q "\n" str_cat let file:str in
                        running strbuf_str dir contains? running strbuf_str file contains? or
                        file str_free
                    end
                    dir str_free
                end
                q str_free
            end
            r str_free
        end
    end
end

#cache_remove [*, e:CacheEntry, running:ptr | all:flag] -> [* | gone:flag]
# The entry removed, unless somebody uses it; without all, also not one that
# was used a short while ago.
word cache_remove
    let e:CacheEntry running all in
        # (a time in the future says nothing)
        all not __now e.used@ - abs CACHE_GRACE < and if 0 ret end
        e entry_path running __run-from? if 0 ret end
        e entry_path __LOCK_EX __LOCK_NB bor __hold let fd in
            fd 0 < if 0 ret end
            defer fd syscall.close drop end
            # (used since it was looked at)
            all not st-dir? and st-mtime e.used@ > and if 0 ret end
            st-dir? not if e entry_path unlink 0 == ret end
            e entry_path let p:str in
                p ".gone" ends_with? if p rm_tree 0 == ret end
                p ".gone" str_cat let g:str in
                    # (what is left of an earlier one is in the way: both go)
                    p g rename 0 == if g rm_tree else p rm_tree end 0 ==
                    g str_free
                end
            end
        end
    end
end

#cache_shrink [*, limit:int | all:flag] -> [*, n:int | bytes:int]
# When what is kept takes more than the limit, entries removed until it is
# four fifths of it, so that the next one is not one too many again (with all:
# also those that were used a short while ago; limit -1: every one), and always
# what is not needed; how many that were and what they took.
word cache_shrink
    cache_entries let limit all l in
        l cache_total 0 0 0 let total n bytes running in
            total limit > if limit 0 > if limit 4 * 5 / limit! end else total limit! end
            l da_len for i in
                l i da_get as CacheEntry let e:CacheEntry in
                    e.old@ total limit > or if
                        running 0 == if __running running! end
                        e running all cache_remove if
                            total e.size@ - total! bytes e.size@ + bytes! n 1 + n!
                        end
                    end
                end
            end
            running if running strbuf_free end
            l cache_free
            n bytes
        end
    end
end

# ---------------------------------------------------------------------------
#  What killed programs left
# ---------------------------------------------------------------------------

#pid_gone? [* | pid:Pid] -> [* | flag:flag]
# No process has the id, of no user.
word pid_gone? 0 syscall.kill -3 == end

#socket_refused? [* | path:str] -> [* | flag:flag]
# Nobody listens on the socket.
word socket_refused?
    let p:str in
        p.len 107 > if 0 ret end
        112 halloc let sa in
            sa 112 memzero sa AF_UNIX u16! sa 2 + p memcpy 2drop
            AF_UNIX SOCK_STREAM O_CLOEXEC bor O_NONBLOCK bor 0 syscall.socket let fd in
                fd sa p.len 3 + syscall.connect -111 ==
                fd 0 >= if fd syscall.close drop end
            end
            sa hfree
        end
    end
end

#live_dead? [*, path:str | pid:Pid] -> [* | flag:flag]
# The socket of a --live program with that process id is the user's, and the
# program is gone.  (The id may be another process's by now: nobody listens
# then.  A program that starts has its socket a moment before it listens.)
word live_dead?
    let p:str pid in
        p lstat if st-socket? st-uid syscall.geteuid == and else 0 end not if 0 ret end
        pid pid_gone? if p.len 107 > if 1 else p socket_refused? end ret end
        st-mtime __now - abs 60 > if p socket_refused? else 0 end
    end
end

#live_dead_remove [* | dir:str] -> [* | n:int]
# Those in the folder removed.
word live_dead_remove
    0 let d:str n in
        d listdir let dl in
            dl 0 < if 0 ret end
            dl dl_len for i in
                dl i dl_name let name:str in
                    name "l2-live-" starts_with? if name.ptr 8 + name.len 8 - parse_int else 0 0 end let pid ok in
                        ok not if continue end
                        d name path_join let p:str in
                            p pid as Pid live_dead? if p unlink 0 == if n 1 + n! end end
                            p str_free
                        end
                    end
                end
            end
            dl dl_free
        end
        n
    end
end

#__temp_dead_remove [* | dir:str] -> [*]
# The compiler's temporary files there (l2s-ct-PID.bin ...) whose process is gone.
word __temp_dead_remove
    let d:str in
        d listdir let dl in
            dl 0 < if ret end
            dl dl_len for i in
                dl i dl_name let name:str in
                    0 name "l2s-ct-" starts_with? if drop 7 end name "l2s-deps-" starts_with? if drop 9 end let k in
                        k 0 == if continue end
                        k while dup name.len < if name.ptr over + u8@ is_digit? else 0 end do 1 + end let e in
                            name.ptr k + e k - parse_int let pid ok in
                                ok if pid as Pid pid_gone? else 0 end not if continue end
                            end
                        end
                        d name path_join let p:str in
                            p lstat if st-uid syscall.geteuid == __now st-mtime - CACHE_GRACE > and if p rm_tree ignore end end
                            p str_free
                        end
                    end
                end
            end
            dl dl_free
        end
    end
end

# ---------------------------------------------------------------------------
#  Now and then
# ---------------------------------------------------------------------------

#cache_clean_sometimes [*] -> [*]
# At most once an hour, by the time of the file ~/.cache/l2/cleaned, the limit
# is kept and what killed programs left is removed; otherwise this is one
# system call.  Nothing with L2_CACHE_MAX_MB=0.
word cache_clean_sometimes
    cache_home let base:str in
        base.len 0 == cache_limit 0 == or if ret end
        base "l2/cleaned" path_join let stamp:str in
            stamp lstat let there in
                there if st-mtime __now - abs CACHE_CLEAN_EVERY < if ret end end
                base "l2" path_join mkdir_p drop
                stamp O_RDWR O_CREAT bor O_CLOEXEC bor O_NOFOLLOW bor 0o600 open_file as int let fd in
                    fd 0 < if
                        # (a full disk is a reason to go on; one that is not to be written to is none)
                        fd -28 == fd -122 == or not if ret end
                    else
                        # (another process cleans, or just has)
                        fd __LOCK_EX __LOCK_NB bor syscall.flock 0 < if fd syscall.close drop ret end
                        there if stamp lstat drop st-mtime __now - abs CACHE_CLEAN_EVERY < if fd syscall.close drop ret end end
                        fd __touch
                    end
                    l2_clean
                    fd 0 >= if fd syscall.close drop end
                end
            end
        end
    end
end

#l2_clean [*] -> [*]
# That cleaning, whenever it was done last.
word l2_clean
    cache_limit dup 0 == if drop INT_MAX end 0 cache_shrink 2drop
    "XDG_RUNTIME_DIR" getenv if live_dead_remove drop else 2drop end
    "TMPDIR" getenv over 0 > and not if 2drop "/tmp" end __temp_dead_remove
end
