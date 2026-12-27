# l2leftovers - what L2's programs left behind when they were killed
#
#   leftovers let l in ... l da_len ...   # a dyn_arr of Leftover
#
# Temporary files and folders whose process is gone, sockets nobody listens
# on, and files in ~/.cache/l2 that only earlier versions of L2 made.
# `l2 doctor` tells of them and `l2 clean --leftovers` removes them.
#
#   "l2-bench-" scratch_dir               # [*, dir:str | res:int]
#
# makes a temporary folder with the process id in its name, and removes those
# of earlier runs that were killed.

import stdlib.sl
import str.sl
import strbuf.sl
import linux.sl
import fs.sl
import dyn_arr.sl
import time.sl only realtime
import ./l2cache.sl
import ./proc.sl

# How counts, sizes and times are told.

#counted [*, n:int, one:str | many:str] -> [* | text:str]
# `1 file`, `3 files`.
word counted
    let n one:str many:str in n int>str " " str_cat n 1 == if one else many end str_cat end
end

#bytes [* | n:int] -> [* | text:str]
word bytes
    let n in
        n 1000 < if n "byte" "bytes" counted
        elif n 1000000 < if n 500 + 1000 / int>str " KB" str_cat
        elif n 1000000000 < if n 500000 + 1000000 / int>str " MB" str_cat
        else n 50000000 + 100000000 / let t in t 10 / int>str "." str_cat t 10 % int>str str_cat " GB" str_cat end end
    end
end

#days [* | seconds:int] -> [* | text:str]
word days
    let s in
        s 172800 >= if s 86400 / "day" "days" counted
        elif s 7200 >= if s 3600 / "hour" "hours" counted
        else s 60 / 1 max "minute" "minutes" counted end
    end
end

# Things of one kind that were left.
struct Leftover
    field name str              # the pattern of their names, or whose they are
    field what str              # `left by l2 docs`
    field sockets flag          # they are sockets
    field paths ptr             # a string list
    field disk int              # the bytes they take
    field oldest int            # when the first was made (seconds since 1970)
end

# Names in the folder for temporary files: a # is a process id, a * twelve random
# letters and digits (mkdtemp's).
const SCRATCH "l2find*|l2 find
l2fuzz*|l2 fuzz
l2extract*|l2 extract
l2merge-*|l2 merge
l2migrate-*|tools/migrate.sl
l2-learn-*|l2 learn
l2-verify-*|l2 learn --verify
l2-tree-sitter-*|l2 editor
l2-emacs-*|l2 editor
l2-vscode-*|l2 editor
l2-doctor-*|l2 doctor
l2-reduce-#-*|l2 reduce
l2-bench-#-*|the benchmarks
l2-bench-run-#-*|the benchmarks
l2-speed-#-*|the benchmarks
l2-bench-*|the benchmarks
l2-bench-run-*|the benchmarks
l2-speed-*|the benchmarks
asm_same.#-*|tools/asm_same.sl
asm_same.*|tools/asm_same.sl
lev-same*|lev
l2rewrite-#.sl|l2 rewrite
l2docs-run-#|l2 docs
lev-run-#|lev
lev-live-#|lev
lev-hex-#|lev
l2s-ct-#.s|l2s
l2s-ct-#.bin|l2s
l2s-ct-#.bin.tmp|l2s
l2s-deps-#|l2s"

#__random? [* | s:str] -> [* | flag:flag]
# What mkdtemp puts after its prefix.
word __random?
    let s:str in
        s.len 12 != if 0 ret end
        12 for k in s.ptr k + u8@ let c in c is_digit? c 'a' >= c 'z' <= and or not if 0 ret end end end
        1
    end
end

#scratch_fits [*, name:str | pattern:str] -> [* | pid:Pid]
# Whether the name is one of the pattern: the process id in it, 0 with none, -1 when it is not.
word scratch_fits
    let n:str pat:str in
        pat '#' index_of_byte let i in
            i 0 >= if
                n pat.ptr i starts_with? not if -1 as Pid ret end
                i while dup n.len < if n.ptr over + u8@ is_digit? else 0 end do 1 + end let e in
                    e i == if -1 as Pid ret end
                    n.ptr e + n.len e - pat.ptr i 1 + + pat.len i 1 + - let rest:str want:str in
                        want "-*" streq if
                            rest "-" starts_with? if rest.ptr 1 + rest.len 1 - __random? else 0 end
                        else
                            # (lev-live-PID and lev-hex-PID have an ending)
                            rest want streq want.len 0 == rest "." starts_with? and or
                        end
                        not if -1 as Pid ret end
                    end
                    n.ptr i + e i - parse_int drop as Pid
                end
                ret
            end
        end
        pat.len 1 - let i in
            n pat.ptr i starts_with? if n.ptr i + n.len i - __random? else 0 end if 0 else -1 end as Pid
        end
    end
end

#__uses [*] -> [* | sb:ptr]
# What the user's processes were started with and stand in, a line each (a strbuf).
word __uses
    65536 strbuf_new "" proc_new 256 da_new let sb r pids in
        r pids proc_pids pids!
        pids da_len for i in
            pids i da_get int>str "/proc/" 2swap str_cat let d:str in
                d "/cmdline" str_cat let p:str in r p proc_text if proc_command sb -rot strbuf_append "\n" strbuf_append sb! else 2drop end p str_free end
                d "/cwd" str_cat let p:str in r p proc_link if sb -rot strbuf_append "\n" strbuf_append sb! else 2drop end p str_free end
                d str_free
            end
        end
        sb
    end
end

# What the path takes on the disk (after l2cache.sl's lstat).
word st-disk _cache_st 64 + @ 512 * end

#disk_of [* | path:str] -> [* | bytes:int]
# What the file, or the folder with all in it, takes.
word disk_of
    let p:str in
        p lstat not if 0 ret end
        st-disk
        st-dir? if
            p listdir let dl in
                dl 0 < if ret end
                dl dl_len for i in p dl i dl_name path_join let q:str in q disk_of + q str_free end end
                dl dl_free
            end
        end
    end
end

#__leave [*, list:ptr, name:str, what:str, sockets:flag | paths:ptr] -> [* | list:ptr]
# One more kind, when there is any of it.
word __leave
    let list name:str what:str sockets paths in
        paths strlist_len 0 == if paths strlist_free list ret end
        Leftover.size halloc as Leftover let l:Leftover in
            name l.name! what l.what! sockets l.sockets! paths l.paths!
            paths 0 strlist_get lstat drop st-mtime 0 let oldest disk in
                paths strlist_len for i in
                    paths i strlist_get lstat drop st-mtime oldest min oldest!
                    paths i strlist_get disk_of disk + disk!
                end
                disk l.disk! oldest l.oldest!
            end
            list l da_push
        end
    end
end

#__scratch [* | list:ptr] -> [* | list:ptr]
# Folders and files of tools that ended without removing them.
word __scratch
    SCRATCH lines realtime drop let list patterns now_ in
        patterns strlist_len 8 * halloc dup patterns strlist_len 8 * memzero 0 let lists uses in
            # (the compiler's are always in /tmp)
            "TMPDIR" getenv over 0 > and not if 2drop "/tmp" end let t:str in
                strlist_new t strlist_push t "/tmp" streq not if "/tmp" strlist_push end let dirs in
                    dirs strlist_len for d in
                        dirs d strlist_get listdir let dl in
                            dl 0 < if continue end
                            dl dl_len for i in
                                dl i dl_name let n:str in
                                    n.ptr u8@ dup 'l' == swap 'a' == or not if continue end
                                    patterns strlist_len for k in
                                        n patterns k strlist_get '|' str_cut drop 2drop scratch_fits let pid in
                                            pid 0 < if continue end
                                            dirs d strlist_get n path_join let p:str in
                                                p lstat if st-uid syscall.geteuid == else 0 end if
                                                    pid if pid pid_gone? else
                                                        # (an hour old, and nobody's argument or folder)
                                                        now_ st-mtime - 3600 > if
                                                            uses 0 == if __uses uses! end
                                                            uses strbuf_str n contains? not
                                                        else 0 end
                                                    end
                                                    if lists k 8 * + dup @ dup 0 == if drop strlist_new end p strlist_push ! end
                                                end
                                            end
                                        end
                                        break
                                    end
                                end
                            end
                            dl dl_free
                        end
                    end
                end
            end
            patterns strlist_len for k in
                lists k 8 * + @ let l in
                    l if patterns k strlist_get '|' str_cut drop let pat:str who:str in list pat "left by " who str_cat 0 l __leave list! end end
                end
            end
            lists hfree uses if uses strbuf_free end
        end
        list
    end
end

#__sockets [* | list:ptr] -> [* | list:ptr]
# Those of --live programs and of l2 mux.
word __sockets
    let list in
        strlist_new "XDG_RUNTIME_DIR" getenv drop let gone d:str in
            d.len if d listdir else -1 end let dl in
                dl 0 >= if
                    dl dl_len for i in
                        dl i dl_name "l2-live-#" scratch_fits let pid in
                            pid 0 > if d dl i dl_name path_join let p:str in p pid live_dead? if gone p strlist_push gone! end end end
                        end
                    end
                    dl dl_free
                end
            end
            list "l2-live-#" "of --live programs that were killed" 1 gone __leave list!
        end
        strlist_new mux_dir let gone d:str in
            d listdir let dl in
                dl 0 >= if
                    dl dl_len for i in
                        d dl i dl_name path_join let p:str in
                            p lstat if st-socket? st-uid syscall.geteuid == and else 0 end if
                                p socket_refused? if gone p strlist_push gone! end
                            end
                        end
                    end
                    dl dl_free
                end
            end
            list "l2 mux" "of a server that was killed" 1 gone __leave
        end
    end
end

#mux_dir [*] -> [* | dir:str]
# Where l2 mux has its sockets.
word mux_dir
    "L2MUX_TMPDIR" getenv over 0 > and not if 2drop "/tmp" end
    "l2mux-" syscall.geteuid int>str str_cat path_join
end

#leftovers [*] -> [* | list:ptr]
# All of it.
word leftovers
    16 da_new __scratch __sockets
    cache_home strlist_new let list base:str old in
        base.len if
            base "l2" path_join let d:str in
                d listdir let dl in
                    dl 0 >= if
                        dl dl_len for i in
                            dl i dl_name cache_old_name? if old d dl i dl_name path_join strlist_push old! end
                        end
                        dl dl_free
                    end
                end
            end
        end
        list "old caches" "of an earlier version of L2" 0 old __leave
    end
end

#scratch_dir [* | name:str] -> [*, dir:str | res:int]
# A new folder NAMEPID-RANDOM (l2-bench-812-x3k...) for temporary files, as mkdtemp makes one.  Those
# of the same name and user whose process is gone are removed first.
word scratch_dir
    let name:str in
        name "#-*" str_cat "TMPDIR" getenv over 0 > and not if 2drop "/tmp" end let pat:str t:str in
            t listdir let dl in
                dl 0 >= if
                    dl dl_len for i in
                        dl i dl_name pat scratch_fits let pid in
                            pid 0 > if
                                t dl i dl_name path_join let p:str in
                                    pid pid_gone? p lstat and if st-uid syscall.geteuid == if p rm_tree ignore end end
                                    p str_free
                                end
                            end
                        end
                    end
                    dl dl_free
                end
            end
            name syscall.getpid int>str str_cat "-" str_cat mkdtemp
        end
    end
end
