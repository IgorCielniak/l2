# mux_scripts - the scripts of `l2 mux`: programs in L2 (mux_api.sl) that the
# server compiles, starts and hears
#
#   m mux_scripts_on                    # a Mux with a loop can have scripts
#   m "/home/me/.config/l2/mux.sl" mux_script_start
#   m mux_scripts_tick                  # what is due; how long the loop may sleep
#
# Each file is a process of its own with a socket to the server (what they say
# is in mux_wire.sl); the server never waits for one.  A script changes things
# by asking; what it changed is noted (MuxUndo), and taken back when the file
# is read again, or when its own code fails.  One that ends later, crashes, or
# does not come back takes along its keys and commands; the options stay.
#
# The program of a file is kept in ~/.cache/l2/mux (l2cache.sl), and compiled
# anew when one of the files it was made of has changed.  When that fails, or
# the new one does not come to the end of its file, the one before goes on, or
# the last that worked is used, and that is said.

import stdlib.sl
import linux.sl
import str.sl
import strbuf.sl
import fmt.sl
import io.sl
import fs.sl
import hma.sl
import hash.sl
import dyn_arr.sl
import enum.sl
import process.sl
import net.sl
import time.sl
import evloop.sl
import l2cache.sl
import mux_wire.sl
import mux_keys.sl
import mux.sl
import mux_cmd.sl

const __COMPILE_NS 60000000000      # so long the compiler may take
const __ANSWER_NS 12000000000       # and a script for a call (its own clock ends it at 5 s)
const __HELD_NS 100000000           # and so long the user's next keys wait for it
const __STEADY_NS 60000000000       # one that ran so long and crashed is started again
const __LOOK_NS 200000000           # how often one that works is measured
const __SCRIPT_KB 524288            # the memory it may have
const __SAID_MAX 65536              # of what it prints in one call
const __OWED_MAX 1048576            # answers that it does not take
const __DEEP 20

enum MuxRun compiling waits running ready over end

struct MuxScript
    field m Mux*
    field id i64
    field path str
    field exe str
    field kept Fd               # holds the program's folder in the cache
    field last flag             # it runs the one that worked last (EXE.last)
    field state MuxRun
    field pid Pid
    field child ptr             # watches the process
    field fd Fd                 # the socket
    field watch ptr
    field said_fd Fd            # what it prints: a pipe
    field said_watch ptr
    field in ptr                # strbufs
    field out ptr
    field full flag             # `out` waits for room
    field said ptr              # printed, and nobody told yet
    field note str              # what is said along with the answer
    field until i64             # when it is ended if nothing comes, 0: never
    field look i64              # when its memory is measured
    field began i64
    field calls ptr             # MuxScriptCalls it has not answered, the first runs
    field wait MuxWait*         # who asked for it to be read
    field undo ptr              # MuxUndos
    field hooks ptr             # a dyn_arr: MuxEvent, quotation, ...
    field late flag             # events were lost, and that was said
    field stays flag
    field once flag             # `l2 CODE`: its files go when it has run
    field again flag            # it was started again after a crash
    field deep i64              # files that read files
    field busy i64              # in use: not to be freed
    field why str               # why the server ended it
end

struct MuxScriptCall
    field id i64
    field client i64
    field wait MuxWait*
    field failed flag           # it said an error
    field session i64           # what it is about: numbers
    field window i64
    field pane i64
    field deep i64
end

global __deep                   # what is done now is done for a call so deep
global __ids                    # the numbers of scripts and calls

#__new_id [*] -> [* | n:int]
word __new_id 1 __ids+! __ids @ end

#__script_name [* | s:MuxScript] -> [* | name:str]
word __script_name let s:MuxScript in s.once@ if "l2" else s.path@ path_base end end end

#__named [*, s:MuxScript | text:str] -> [* | text:str]
# With the script's name before it, unless it is there (a new string).
word __named
    let s:MuxScript text:str in
        text s __script_name starts_with? if text str_copy else s __script_name text "%s: %s" sprintf end
    end
end

#__script_at [*, m:Mux | i:int] -> [* | s:MuxScript]
word __script_at let m:Mux i in m.scripts@ i da_get as MuxScript end end

#__script_of [*, m:Mux | id:int] -> [* | s:MuxScript]
word __script_of
    let m:Mux id in
        m.scripts@ da_len for i in m i __script_at let s:MuxScript in s.id@ id == if s ret end end end
        0 as MuxScript
    end
end

# ---------------------------------------------------------------------------
#  Its program
# ---------------------------------------------------------------------------

#__compiler [*] -> [* | path:str]
# l2s: $L2_COMPILER, the one of the tree or installation in $L2_ROOT or that
# this program is in, or in PATH (a new string); "" when it is nowhere.
word __compiler
    "L2_COMPILER" getenv let given:str has in
        has given.len 0 != and if
            given '/' index_of_byte 0 >= if given str_copy else given which not if 2drop "" str_copy end end ret
        end
    end
    "L2_ROOT" getenv let root:str has in
        has root.len 0 != and if
            2 for j in
                root j if "l2s" else "selfhost/l2s" end path_join let one:str in one is_file? if one ret end one str_free end
            end
        end
    end
    "/proc/self/exe" realpath ignore let me:str in
        me path_dir let at:str in
            6 for i in
                at.len 1 <= if break end
                2 for j in
                    at j if "l2s" else "selfhost/l2s" end path_join let one:str in
                        one is_file? if me str_free one ret end
                        one str_free
                    end
                end
                at path_dir at!
            end
        end
        me str_free
    end
    "l2s" which if else 2drop "" str_copy end
end

#__cache [*] -> [*, dir:str | why:str]
# Where the programs are kept: the user's own directory, which others cannot
# write (what is in it is run).
word __cache
    "XDG_CACHE_HOME" getenv let dir:str has in
        has dir "/" starts_with? and if dir "l2/mux" path_join else "HOME" getenv drop ".cache/l2/mux" path_join end
    end let dir:str in
        # (its own, whatever the umask)
        dir path_dir mkdir_p drop dir 448 mkdir_mode drop
        144 halloc let st in
            dir "\0" str_cat drop let z in
                z st syscall.stat z hfree
                0 != if "cannot be made"
                elif st 28 + u32@ syscall.geteuid != if "belongs to someone else"
                elif st 24 + u32@ 18 band if "can be written by others"
                else "" end
            end
            st hfree
        end let why:str in dir why end
    end
end

#__made_of [* | list:str] -> [*, stamp:str | newest:int]
# The compiler and the files in the list, each with its time and size (a new
# string), and the latest time.
word __made_of
    let list:str in
        0 256 strbuf_new let newest sb in
            sb __compiler let l2s:str in l2s __stamp l2s str_free end
            list lines let l in
                l strlist_len for i in
                    l i strlist_get let one:str in one.len if one __stamp one file_mtime_ns newest max newest! end end
                end
                l strlist_free
            end
            strbuf_detach newest
        end
    end
end

#__stamp [*, sb:ptr | path:str] -> [* | sb:ptr]
word __stamp
    let path:str in
        path file_mtime_ns strbuf_append_int ' ' strbuf_append_char path file_size strbuf_append_int ' ' strbuf_append_char path strbuf_append '\n' strbuf_append_char
    end
end

#__beside [*, s:MuxScript | end:str] -> [* | path:str]
word __beside let s:MuxScript end_:str in s.exe@ end_ str_cat end end

#__text_beside [*, s:MuxScript | end:str] -> [* | text:str]
word __text_beside let s:MuxScript end_:str in s end_ __beside let p:str in p file_read ignore p str_free end end end

#__fresh? [* | s:MuxScript] -> [* | flag:flag]
# Its program is there, and of these very files.
word __fresh?
    let s:MuxScript in
        s.exe@ is_file? not if 0 ret end
        s ".files" __text_beside s ".stamp" __text_beside let list:str stamp:str in
            list.len if list __made_of drop else "" str_copy end let now:str in
                stamp.len 0 != now stamp streq and
                now str_free list str_free stamp str_free
            end
        end
    end
end

#__compile [* | s:MuxScript] -> [*]
# Starts the compiler; __compiled is called when it has ended.
word __compile
    let s:MuxScript in
        __compiler let l2s:str in
            l2s.len 0 == if s "there is no compiler: L2_COMPILER can say where l2s is, or L2_ROOT where L2 is" __not_compiled ret end
            "l2mux" drop 1 syscall.memfd_create as Fd let out in
                s ".new" __beside let new:str in s ".newfiles" __beside let files:str in
                    l2s cmd_new s.path@ cmd_arg "-o" cmd_arg new cmd_arg "L2MUX_FILES" files cmd_env cmd_tied let cmd in
                        "/dev/null" O_RDWR O_CLOEXEC bor 0 open_file let null in
                            realtime_ns let began in
                                cmd null out out cmd_spawn_fds let pid in
                                    null close ignore
                                    pid 0 < if out close ignore s "the compiler cannot be started" __not_compiled
                                    else
                                        pid s.pid!
                                        s.m@ Mux.now@ __COMPILE_NS + s.until!
                                        s.m@ Mux.loop@ pid q( s out began | s @ as MuxScript out @ as Fd began @ __compiled ) ev_child s.child!
                                    end
                                end
                            end
                        end
                        cmd cmd_free
                    end
                    files str_free
                end new str_free end
            end
            l2s str_free
        end
    end
end

#__compiled [*, code:int, s:MuxScript, out:Fd | began:int] -> [*]
word __compiled
    let code s:MuxScript out began in
        0 s.pid! 0 as ptr s.child! 0 s.until!
        out 0 0 syscall.lseek drop
        out fd_read_all ignore out close ignore let text:str in
            code if
                s ".newfiles" __beside let p:str in p unlink ignore p str_free end
                s s.why@ nip if s.why@ else text end __not_compiled
            else
                s ".new" __beside s ".newfiles" __beside s ".files" __beside s ".stamp" __beside let new:str newfiles:str files:str stamp:str in
                    # (the list first: a program without its stamp is made again)
                    stamp unlink ignore
                    newfiles files rename drop
                    new s.exe@ rename drop
                    files file_read ignore let list:str in
                        # (a file that was written meanwhile: nobody knows which one is in it)
                        list __made_of let now:str newest in newest began 20000000 - < if stamp now file_write ignore end now str_free end
                        list str_free
                    end
                    new str_free newfiles str_free files str_free stamp str_free
                end
                MuxRun.waits s.state!
                s.m@ __advance
            end
            text str_free
        end
    end
end

#__not_compiled [*, s:MuxScript | why:str] -> [*]
# The file is no program (now): the one that runs goes on, else the last that
# worked is taken.
word __not_compiled
    let s:MuxScript why:str in
        s MuxScript.why.addr "" mux_reset_str
        why str_copy rtrim why!
        s __other let o:MuxScript in
            o 0 != if o.state@ MuxRun.over != else 0 end if
                s why "(what was read before stays as it is)" __gives_up
            elif s __last_one? if
                1 s.last!
                256 strbuf_new why strbuf_append "\n(the last one that worked is used)" strbuf_append let sb in
                    s MuxScript.note.addr sb strbuf_str mux_reset_str sb strbuf_free
                end
                MuxRun.waits s.state!
                s.m@ __advance
            else s why "" __gives_up end
        end
        why str_free
    end
end

#__last_one? [* | s:MuxScript] -> [* | flag:flag]
# Whether there is a program that came to the end of its file, and not the
# one that was tried now.
word __last_one?
    let s:MuxScript in
        s ".last" __beside let p:str in p __node s.exe@ __node p str_free end let last now in last 0 != s.last@ not and last now != s.state@ MuxRun.compiling == or and end
    end
end

#__node [* | path:str] -> [* | n:int]
# Its inode, 0: it is not there.
word __node
    let path:str in
        144 halloc let st in
            path 0 _fs_cpath st syscall.stat 0 == if st 8 + @ else 0 end st hfree
        end
    end
end

#__link [*, from:str | to:str] -> [* | res:int]
# Another name of the file.
word __link let from:str to:str in from 0 _fs_cpath to 1 _fs_cpath syscall.link end end

#__other [* | s:MuxScript] -> [* | o:MuxScript]
# The one that was started before from the same file, 0: none.
word __other
    let s:MuxScript in
        s.m@ let m:Mux in
            m.scripts@ da_len for i in m i __script_at let o:MuxScript in o s != if o.path@ s.path@ streq if o ret end end end end
        end
        0 as MuxScript
    end
end

#__gives_up [*, s:MuxScript, why:str | more:str] -> [*]
# It never ran, or not to the end of its file: said, and forgotten.
word __gives_up
    let s:MuxScript why:str more:str in
        256 strbuf_new
        # (what the compiler had against it, when this is an old one)
        s.note@ let note:str in note.len if note strbuf_append '\n' strbuf_append_char end end
        s why rtrim __named let t:str in t strbuf_append t str_free end more.len if '\n' strbuf_append_char more strbuf_append end '\n' strbuf_append_char let sb in
            s sb strbuf_str 1 __told
            sb strbuf_free
        end
        s.m@ s __script_drop __advance
    end
end

#__told [*, s:MuxScript, text:str | failed:flag] -> [*]
# To the one who had it read, else to whom it may concern.
word __told
    let s:MuxScript text:str failed in
        s.wait@ if s.wait@ 0 as MuxWait s.wait! text failed mux_wait_end
        elif text.len if s.m@ text mux_tell end
    end
end

# ---------------------------------------------------------------------------
#  Its process
# ---------------------------------------------------------------------------

#__advance [* | m:Mux] -> [*]
# Starts the next one: they run one after the other, in the order they were
# asked for, up to the end of their files.
word __advance
    let m:Mux in
        m.scripts@ da_len for i in
            m i __script_at let s:MuxScript in
                s.state@ match
                    [MuxRun.compiling | MuxRun.running] => ret
                    [MuxRun.waits] => s __run ret
                    [_] =>
                end
            end
        end
    end
end

#__run [* | s:MuxScript] -> [*]
word __run
    let s:MuxScript in
        s.m@ let m:Mux in
            # (what the file had made before goes now, not earlier)
            s __other let o:MuxScript in o if m o __script_drop drop end end
            SOCK_STREAM SOCK_CLOEXEC bor socketpair let ours theirs in
                16 halloc let two in
                    ours 0 < if -1 else two O_CLOEXEC syscall.pipe2 end 0 < if two hfree s "no more descriptors" "" __gives_up ret end
                    two u32@ as Fd two 4 + u32@ as Fd two hfree
                end let said says in
                    s.last@ if s ".last" __beside else s.exe@ str_copy end let program:str in program cmd_new program str_free end cmd_tied theirs as int int>str let n:str in "L2MUX_SCRIPT" n cmd_env end
                    m.socket@ nip if "L2MUX" m.socket@ cmd_env end s.once@ if "L2MUX_ONCE" "1" cmd_env end
                    # (it works where its file is)
                    s.once@ if "HOME" getenv drop else s.path@ path_dir end let dir:str in dir is_dir? if dir cmd_cwd end end let cmd in
                        "/dev/null" O_RDWR O_CLOEXEC bor 0 open_file let null in
                            theirs F_SETFD 0 syscall.fcntl drop
                            cmd null says says cmd_spawn_fds let pid in
                                null close ignore theirs close ignore says close ignore cmd cmd_free
                                pid 0 < if
                                    ours close ignore said close ignore
                                    s pid strerror "" __gives_up ret
                                end
                                pid s.pid!
                            end
                        end
                    end
                    ours F_SETFL O_RDWR O_NONBLOCK bor syscall.fcntl drop said F_SETFL O_NONBLOCK syscall.fcntl drop
                    ours s.fd! said s.said_fd!
                    MuxRun.running s.state!
                    m.now@ s.began! m.now@ __ANSWER_NS + s.until! m.now@ s.look!
                    m.loop@ s.pid@ q( s | s @ as MuxScript __ended ) ev_child s.child!
                    m.loop@ ours EPOLLIN q( s | drop s @ as MuxScript __heard ) ev_on_fd s.watch!
                    m.loop@ said EPOLLIN q( s | drop s @ as MuxScript __printed drop ) ev_on_fd s.said_watch!
                end
            end
        end
    end
end

#__script_end [*, s:MuxScript | why:str] -> [*]
# The server ends it (__ended is called then).
word __script_end
    let s:MuxScript why:str in
        s.pid@ 0 == s.why@ nip or if ret end
        s MuxScript.why.addr why mux_reset_str
        s.pid@ SIGKILL kill ignore
    end
end

#__hang_up [* | s:MuxScript] -> [*]
# No process and no socket any more.
word __hang_up
    let s:MuxScript in
        s.child@ if s.child@ ev_cancel 0 as ptr s.child! end
        s.pid@ if s.pid@ SIGKILL kill ignore s.pid@ wait_code ignore 0 s.pid! end
        s.watch@ if s.watch@ ev_cancel 0 as ptr s.watch! end
        s.said_watch@ if s.said_watch@ ev_cancel 0 as ptr s.said_watch! end
        s.fd@ 0 >= if s.fd@ close ignore -1 as Fd s.fd! end
        s.said_fd@ 0 >= if s.said_fd@ close ignore -1 as Fd s.said_fd! end
        0 s.until!
    end
end

#__take_back [*, s:MuxScript | all:flag] -> [*]
# Its keys and commands; all: whatever it changed.
word __take_back
    let s:MuxScript all in
        s.m@ let m:Mux in
            s.hooks@ 0 da_truncate s.hooks! m __hooks_changed
            m s.id@ mux_parts_drop
            all if m s.undo@ "" mux_undo_all s.undo!
            else s.id@ "call-script %d " sprintf let only:str in m s.undo@ only mux_undo_all s.undo! only str_free end end
            _mux_commands @ let l in
                0 let i in
                    while i l da_len < do
                        l i da_get as MuxCommand let q:MuxCommand in
                            q.script@ s.id@ == if q.name@ str_free q.usage@ str_free q hfree l i da_remove drop l! else i 1 + i! end
                        end
                    end
                end
                _mux_commands l !
            end
            m mux_changed
        end
    end
end

#__calls_end [*, s:MuxScript | why:str] -> [*]
# Those that wait for it are told why nothing comes.
word __calls_end
    let s:MuxScript why:str in
        while s.calls@ da_len do
            s.calls@ 0 da_get as MuxScriptCall let r:MuxScriptCall in
                s.calls@ 0 da_remove drop s.calls!
                r.wait@ if r.wait@ why 1 mux_wait_end end
                s.m@ r.client@ mux_client_of let c_:MuxClient in c_ if c_ mux_let_go end end
                r hfree
            end
        end
    end
end

#__script_drop [*, m:Mux | s:MuxScript] -> [* | m:Mux]
# Taken back and forgotten.
word __script_drop
    let m:Mux s:MuxScript in
        s __hang_up s __remove_once
        MuxRun.over s.state!
        s 1 __take_back
        m.scripts@ s da_find let i in i 0 >= if m.scripts@ i da_remove drop m.scripts! end end
        s "the script is gone\n" __calls_end
        s.wait@ if s.wait@ 0 as MuxWait s.wait! "the script is gone\n" 1 mux_wait_end end
        s.busy@ 0 == if s __script_free end
        m
    end
end

#__remove_once [* | s:MuxScript] -> [*]
# The files of `l2 CODE`.
word __remove_once
    let s:MuxScript in
        s.once@ if
            s.path@ unlink ignore
            s.exe@ unlink ignore
            3 for i in s i match [0] => ".files" [1] => ".stamp" [_] => ".newfiles" end __beside let p:str in p unlink ignore p str_free end end
            s.exe@ path_dir rmdir ignore
        end
    end
end

#__script_free [* | s:MuxScript] -> [*]
word __script_free
    let s:MuxScript in
        s.undo@ da_len for i in s.undo@ i da_get as MuxUndo let u:MuxUndo in u.table@ str_free u.before@ str_free u.after@ str_free u hfree end end
        s.kept@ 0 >= if s.kept@ close ignore end
        s.path@ str_free s.exe@ str_free s.note@ str_free s.why@ str_free
        s.in@ strbuf_free s.out@ strbuf_free s.said@ strbuf_free s.calls@ da_free s.undo@ da_free s.hooks@ da_free
        s hfree
    end
end

#__ended [*, code:int | s:MuxScript] -> [*]
# The process has ended by itself, or by the server.
word __ended
    let code s:MuxScript in
        s.m@ let m:Mux in
            0 s.pid! 0 as ptr s.child!
            # what it had said before
            s.busy@ 1 + s.busy!
            s __heard s __printed drop
            s.busy@ 1 - s.busy!
            m.scripts@ s da_find 0 < if s.busy@ 0 == if s __script_free end ret end
            s __hang_up
            s __remove_once
            s.state@ MuxRun.ready == s.stays@ not and if
                # (that was all of it)
                MuxRun.over s.state! m __advance
                # (what one line has set stays, and nobody reads it again)
                s.once@ if m.scripts@ dup s da_find da_remove drop m.scripts! s __script_free end
                ret
            end
            256 strbuf_new
            s.why@ nip if s.why@ strbuf_append
            elif code 142 == if "a piece of it ran for more than 5 seconds" strbuf_append
            elif code 128 > if "it was ended by the signal " strbuf_append code 128 - signal_name strbuf_append
            elif s.said@ strbuf_str trim nip s.state@ MuxRun.running == and if
            else "it ended itself" strbuf_append code if " with the status " strbuf_append code strbuf_append_int end end
            let sb in
                # (its last words are enough)
                s.said@ strbuf_str trim let last:str in last.len 2000 > if last.ptr last.len + 2000 - 2000 last! end last.len if sb strbuf_len if sb '\n' strbuf_append_char sb! end sb last strbuf_append sb! s.said@ strbuf_reset drop end end
                s.state@ MuxRun.running == if
                    s __last_one? if s sb strbuf_str __goes_back else s sb strbuf_str str_copy "" __gives_up_own end
                else
                    MuxRun.over s.state!
                    s 0 __take_back
                    s sb "\n" strbuf_append strbuf_str __calls_end
                    m.now@ s.began@ - __STEADY_NS > s.again@ not and let once in
                        256 strbuf_new s __script_name strbuf_append ": " strbuf_append sb strbuf_str rtrim strbuf_append
                        once if "\n(it is started again)" else "\n(its keys and commands are gone; source-file reads it again)" end strbuf_append let t in
                            m t strbuf_str mux_tell t strbuf_free
                        end
                        once if 1 s.again! m s __script_again end
                    end
                end
                sb strbuf_free
            end
        end
    end
end

#__goes_back [*, s:MuxScript | why:str] -> [*]
# It failed on its way: what it did is taken back, and the last one that did
# not is started in its place.
word __goes_back
    let s:MuxScript why:str in
        s 1 __take_back
        why "%s\n(the one before is used again)" sprintf let t:str in s MuxScript.note.addr t mux_reset_str t str_free end
        s.in@ strbuf_reset drop s.out@ strbuf_reset drop 0 s.full! s MuxScript.why.addr "" mux_reset_str
        1 s.last! MuxRun.waits s.state!
        s.m@ __advance
    end
end

#__gives_up_own [*, s:MuxScript, why:str | more:str] -> [*]
# (frees `why`)
word __gives_up_own let s:MuxScript why:str more:str in s why more __gives_up why str_free end end

#__script_again [*, m:Mux | s:MuxScript] -> [*]
word __script_again let m:Mux s:MuxScript in m s.path@ 0 as MuxWait 0 __script_new let n:MuxScript in 1 n.again! end m __advance end end

# ---------------------------------------------------------------------------
#  What it says
# ---------------------------------------------------------------------------

#__printed [* | s:MuxScript] -> [* | n:int]
# What it prints is an answer to the call that runs, else a message.
word __printed
    let s:MuxScript in
        s.said_fd@ 0 < if 0 ret end
        s.m@ Mux.buf@ let buf in
            s.said_fd@ buf 65536 MUX_READ min syscall.read let n in
                n 0 == if s.said_watch@ if s.said_watch@ ev_cancel 0 as ptr s.said_watch! end 0 ret end
                n 0 < if 0 ret end
                __SAID_MAX s.said@ strbuf_len - n min let room in room 0 > if s.said@ buf room strbuf_append s.said! end end
                # (outside of a call, a line that is whole is shown)
                s.state@ MuxRun.ready == s.calls@ da_len 0 == and if
                    s.said@ strbuf_str '\n' index_of_byte 0 >= if s.m@ s.said@ strbuf_str mux_tell s.said@ strbuf_reset drop end
                end
                n
            end
        end
    end
end

#__heard [* | s:MuxScript] -> [*]
# From the socket: as much as one read gives.
word __heard
    let s:MuxScript in
        s.fd@ 0 < if ret end
        s.m@ Mux.buf@ s.fd@ over MUX_READ syscall.read let buf n in
            n EINTR neg == n EAGAIN neg == or if s __flush ret end
            n 0 <= if
                # (closed: it is on its way out, or is made to)
                s.watch@ if s.watch@ ev_cancel 0 as ptr s.watch! end
                s.pid@ if s.stays@ s.state@ MuxRun.running == or if s.m@ Mux.now@ 1000000000 + s.until! end end
                ret
            end
            s.in@ buf n strbuf_append s.in!
        end
        s.busy@ 1 + s.busy!
        0 let used in
            begin
                s.state@ MuxRun.over == if break end
                s.in@ strbuf_data used + s.in@ strbuf_len used - mux_wire_next let kind body:str whole in
                    whole 0 == if break end
                    whole 0 < if s "it does not speak as a script does" __script_end s.in@ strbuf_len used! break end
                    s kind as MuxWire body __asked
                    used whole + used!
                end
            again
            s.in@ strbuf_data used + s.in@ strbuf_len used - str_copy let rest:str in s.in@ strbuf_reset rest strbuf_append s.in! rest str_free end
        end
        s __flush
        s.busy@ 1 - s.busy!
        s.state@ MuxRun.over == s.m@ Mux.scripts@ s da_find 0 < and s.busy@ 0 == and if s __script_free end
    end
end

#__flush [* | s:MuxScript] -> [*]
word __flush
    let s:MuxScript in
        s.fd@ 0 < if ret end
        s.out@ strbuf_str let all:str in
            0 let sent in
                while sent all.len < do
                    s.fd@ all.ptr sent + all.len sent - 0x4000 0 0 syscall.sendto let n in
                        n EINTR neg == if continue end
                        n 0 <= if n EAGAIN neg != if all.len sent! end break end
                        sent n + sent!
                    end
                end
                all.ptr sent + all.len sent - str_copy let rest:str in s.out@ strbuf_reset rest strbuf_append s.out! rest str_free end
            end
        end
        s.out@ strbuf_len 0 != let full in
            full s.full@ != s.watch@ and if full s.full! s.watch@ EPOLLIN full if EPOLLOUT bor end ev_events end
        end
        s.out@ strbuf_len __OWED_MAX > if s "it does not take its answers" __script_end end
    end
end

#__answer [*, s:MuxScript, text:str | ok:flag] -> [*]
word __answer
    let s:MuxScript text:str ok in
        s.out@ MuxWire.answer mux_wire_begin let sb at in sb ok mux_wire_int text mux_wire_str at mux_wire_end s.out! end
    end
end

#__asked [*, s:MuxScript, kind:MuxWire | body:str] -> [*]
word __asked
    let s:MuxScript kind body:str in
        s.m@ let m:Mux in
            body mux_wire_take_int body! let id in
                0 as MuxScriptCall s.calls@ da_len if s.calls@ 0 da_get as MuxScriptCall MuxScriptCall.id@ id == if drop s.calls@ 0 da_get as MuxScriptCall end end let r:MuxScriptCall in
                    kind match
                        [MuxWire.done] => body mux_wire_take_int mux_wire_take_str 2drop let ok why:str in s r why ok __done end ret
                        [MuxWire.ready] => s body mux_wire_take_int 2drop __ready ret
                        [_] =>
                    end
                    # what it does is noted
                    m.undo@ __deep @ s.undo@ m.undo! r if r.deep@ else 0 end 1 + __deep!
                    s r kind body __do_asked let text:str ok in
                        __deep!
                        # (the list may have moved)
                        m.undo@ s.undo! m.undo!
                        s.state@ MuxRun.over != if s text ok __answer end
                        text str_free
                    end
                end
            end
        end
    end
end

#__ok [*] -> [*, text:str | ok:flag]
word __ok "" str_copy 1 end

#__no [*, a:str | b:str] -> [*, text:str | ok:flag]
word __no str_cat 0 end

#__do_asked [*, s:MuxScript, r:MuxScriptCall, kind:MuxWire | body:str] -> [*, text:str | ok:flag]
# One thing that it asks for, in the call or (0) outside of one.
word __do_asked
    let s:MuxScript r:MuxScriptCall kind body:str in
        s.m@ let m:Mux in
            kind match
                [MuxWire.command] =>
                    s r __call_for let k:MuxCall in
                        k body mux_wire_take_str 2drop mux_run_in
                        # (what another script answers is shown to the user)
                        k.wait@ if k.wait@ "" 0 mux_wait_end end
                        k.out@ strbuf_str str_copy k.failed@ not
                        k mux_call_free
                    end
                [MuxWire.bind] =>
                    body mux_wire_take_str mux_wire_take_str mux_wire_take_int mux_wire_take_int 2drop let table:str name:str repeat q in
                        name mux_key_parse let key in
                            key 0 == if "there is no key " name __no
                            else
                                s.id@ q "call-script %d %d" sprintf let line:str in m table key line repeat mux_bind line str_free end
                                m table key mux_binding let b:MuxBinding in s __script_name b MuxBinding.doc.addr -rot mux_reset_str end
                                __ok
                            end
                        end
                    end
                [MuxWire.define] => body mux_wire_take_str mux_wire_take_int 2drop let name:str q in s name q __define end
                [MuxWire.doc] =>
                    body mux_wire_take_str mux_wire_take_str mux_wire_take_str 2drop let what:str name:str text:str in s what name text __document end
                [MuxWire.say] =>
                    body mux_wire_take_int mux_wire_take_str 2drop let how text:str in
                        # (there is no client yet, or the one of the call)
                        # (what is asked for from a shell is answered there)
                        r if r.wait@ 0 != r.client@ 0 == and else 0 end if
                            s.said@ text strbuf_append '\n' strbuf_append_char s.said! how as MuxSaid MuxSaid.error == if 1 r.failed! end
                        else m r if r.client@ else 0 end mux_client_of let c_:MuxClient in c_ if c_ text mux_show_answer else m text mux_tell end end end
                        __ok
                    end
                [MuxWire.type] =>
                    body mux_wire_take_int mux_wire_take_str 2drop let pane text:str in
                        m pane mux_pane_id let p:MuxPane in
                            p if p text mux_pane_write __ok else "there is no such pane" "" __no end
                        end
                    end
                [MuxWire.on] =>
                    body mux_wire_take_str mux_wire_take_int 2drop let name:str q in
                        mux_event_names split_ws let l in
                            l name strlist_index_of l strlist_free
                        end let what in
                            what 0 < if "there is no event " name __no ret end
                            s.hooks@ what da_push q da_push s.hooks! m __hooks_changed __ok
                        end
                    end
                [MuxWire.part] =>
                    body mux_wire_take_str mux_wire_take_str 2drop let name:str text:str in m name text s.id@ mux_part_set __ok end
                [MuxWire.keys] => s r body mux_wire_take_str 2drop __press
                [_] => "there is no such question" "" __no
            end
        end
    end
end

#__call_for [*, s:MuxScript | r:MuxScriptCall] -> [* | k:MuxCall]
# A call of the multiplexer for the script's: the same client, session,
# window and pane, as long as they are there.
word __call_for
    let s:MuxScript r:MuxScriptCall in
        s.m@ let m:Mux in
            m m r if r.client@ else 0 end mux_client_of mux_call_new let k:MuxCall in
                k.c@ 0 == if 1 k.shell! end
                r if m r.pane@ mux_pane_id let p:MuxPane in p if k p mux_call_from end end end
                k
            end
        end
    end
end

#__plain? [* | name:str] -> [* | flag:flag]
# Letters, digits, - and _: nothing that a line of commands takes apart.
word __plain?
    let name:str in
        name.len for i in name.ptr i + u8@ let ch in ch is_alnum? ch '-' == or ch '_' == or ch 127 > or not if 0 ret end end end
        1
    end
end

#__define [*, s:MuxScript, name:str | q:int] -> [*, text:str | ok:flag]
word __define
    let s:MuxScript name:str q in
        name.len 0 == name '-' index_of_byte 0 == or name __plain? not or if name " is no name for a command" __no ret end
        _mux_commands @ da_len for i in
            _mux_commands @ i da_get as MuxCommand let o:MuxCommand in
                o.name@ name streq o.short@ name streq o.short@ nip and or if
                    o.script@ s.id@ == if q o.quotation! __ok ret end
                    "there is a command already: " name __no ret
                end
            end
        end
        name str_copy "" "" s __script_name str_copy 0 -1 &__do_script_command mux_command
        _mux_commands @ dup da_len 1 - da_get as MuxCommand let o:MuxCommand in s.id@ o.script! q o.quotation! end
        __ok
    end
end

#__document [*, s:MuxScript, what:str, name:str | text:str] -> [*, text:str | ok:flag]
word __document
    let s:MuxScript what:str name:str text:str in
        s __script_name text "%s: %s" sprintf let doc:str in
            0 let found in
                what "key" streq if
                    s.id@ "call-script %d " sprintf name mux_key_parse let mine:str key in
                        s.m@ let m:Mux in
                            m.tables@ da_len for i in
                                m.tables@ i da_get as MuxBinding let b:MuxBinding in
                                    b.key@ key == if b.command@ mine starts_with? if b MuxBinding.doc.addr doc mux_reset_str 1 found! end end
                                end
                            end
                        end
                        mine str_free
                    end
                else
                    _mux_commands @ da_len for i in
                        _mux_commands @ i da_get as MuxCommand let o:MuxCommand in
                            o.script@ s.id@ == if o.name@ name streq if o MuxCommand.usage.addr doc mux_reset_str 1 found! end end
                        end
                    end
                end
                doc str_free
                found if __ok else "it has not made " name __no end
            end
        end
    end
end

#__press [*, s:MuxScript, r:MuxScriptCall | names:str] -> [*, text:str | ok:flag]
# Keys, as if the user typed them.
word __press
    let s:MuxScript r:MuxScriptCall names:str in
        s.m@ let m:Mux in
            r if r.client@ else m mux_last_client let c_:MuxClient in c_ if c_.id@ else 0 end end end let id in
                names mux_split_words let l rest:str ok in
                    l strlist_len for i in
                        m id mux_client_of let c_:MuxClient in
                            c_ 0 == if l strs_free "nobody is there to press keys" "" __no ret end
                            l i strlist_get let name:str in
                                name mux_key_parse let key in
                                    key 0 == if l strs_free "there is no key " name __no ret end
                                    c_ mux_window_of let w:MuxWindow in
                                        w if 16 strbuf_new w.active@ as MuxPane MuxPane.vt@ key mux_append_key let sb in c_ key sb strbuf_str mux_key sb strbuf_free end end
                                    end
                                end
                            end
                        end
                    end
                    l strs_free __ok
                end
            end
        end
    end
end

#__ready [*, s:MuxScript | stays:flag] -> [*]
# Its file has run to the end.
word __ready
    let s:MuxScript stays in
        s.state@ MuxRun.running != if ret end
        MuxRun.ready s.state! stays s.stays! 0 s.until!
        while s __printed do end
        # (what it had to say, and what the compiler had)
        # (from now on this is the one that worked last)
        s.last@ s.once@ or not if s ".last" __beside let p:str in p unlink ignore s.exe@ p __link ignore p str_free end end
        s.note@ nip if s s.note@ __named else "" str_copy end let t:str in
            t t.len if "\n" else "" end str_cat t str_free t!
            t s.said@ strbuf_str str_cat let all:str in s all s.note@ nip __told all str_free end
            t str_free
        end
        s.said@ strbuf_reset drop
        s.m@ __advance
    end
end

#__done [*, s:MuxScript, r:MuxScriptCall, why:str | ok:flag] -> [*]
# A call is over: what it printed is its answer.
word __done
    let s:MuxScript r:MuxScriptCall why:str ok in
        r 0 == if ret end
        while s __printed s.said@ strbuf_len __SAID_MAX < and do end
        s.calls@ 0 da_remove drop s.calls!
        s.calls@ da_len 0 == if 0 s.late! end
        s.calls@ da_len if s.m@ Mux.now@ __ANSWER_NS + else 0 end s.until!
        ok not if s.said@ s __script_name strbuf_append ": " strbuf_append why strbuf_append '\n' strbuf_append_char s.said! end
        s.said@ strbuf_str str_copy let text:str in
            s.said@ strbuf_reset drop
            r.wait@ if r.wait@ text ok not r.failed@ or mux_wait_end end
            text str_free
        end
        s.m@ r.client@ mux_client_of let c_:MuxClient in r hfree c_ if c_ mux_let_go end end
    end
end

# ---------------------------------------------------------------------------
#  What is said to it
# ---------------------------------------------------------------------------

#__call_put [*, s:MuxScript, q:int, c:MuxClient, of:MuxSession, w:MuxWindow, p:MuxPane | text:str] -> [* | r:MuxScriptCall]
# The script is told to run it, about these (0: none).
word __call_put
    let s:MuxScript q c_:MuxClient of:MuxSession w:MuxWindow p:MuxPane text:str in
        MuxScriptCall.size halloc as MuxScriptCall let r:MuxScriptCall in
            __new_id r.id! c_ if c_.id@ else 0 end r.client! 0 as MuxWait r.wait! 0 r.failed! __deep @ r.deep!
            of if of.id@ else -1 end r.session! w if w.id@ else -1 end r.window! p if p.id@ else -1 end r.pane!
            s.calls@ da_len 0 == if s.m@ Mux.now@ __ANSWER_NS + s.until! s.m@ Mux.now@ __LOOK_NS + s.look! end
            s.calls@ r da_push s.calls!
            s.out@ MuxWire.call mux_wire_begin let sb at in
                sb r.id@ mux_wire_int q mux_wire_int r.session@ mux_wire_int r.window@ mux_wire_int r.pane@ mux_wire_int text mux_wire_str at mux_wire_end s.out!
            end
            s __flush
            r
        end
    end
end

#__hooks_changed [* | m:Mux] -> [*]
# What the scripts want to know of.
word __hooks_changed
    let m:Mux in
        0 let all in
            m.scripts@ da_len for i in
                m i __script_at MuxScript.hooks@ let l in l da_len 2 / for j in all 1 l j 2 * da_get shl bor all! end end
            end
            all m.hooks! &__happened m.on_event!
        end
    end
end

#__happened [*, m:Mux, what:MuxEvent, s:MuxSession, w:MuxWindow, p:MuxPane | text:str] -> [*]
# Mux.on_event: the scripts that asked for it run what they gave; nothing here
# waits for them.
word __happened
    let m:Mux what of:MuxSession w:MuxWindow p:MuxPane text:str in
        # (what a hook does that makes it run again comes to an end)
        __deep @ __DEEP > if ret end
        m.scripts@ da_len for i in
            m i __script_at let s:MuxScript in
                s.pid@ s.fd@ 0 >= and if
                    s.hooks@ da_len 2 / for j in
                        s.hooks@ j 2 * da_get what as int == if
                            s.calls@ da_len 200 >= if
                                s.late@ not if 1 s.late! m s __script_name " does not keep up with what happens: it is not told of all" str_cat let t:str in t mux_tell t str_free end end
                            else s s.hooks@ j 2 * 1 + da_get m mux_last_client of w p text __call_put drop end
                        end
                    end
                end
            end
        end
    end
end

#mux_script_call [*, k:MuxCall, s:MuxScript, q:int | text:str] -> [*]
# Has it run what it gave the number q to; the call is answered when it did.
word mux_script_call
    let k:MuxCall s:MuxScript q text:str in
        s.state@ MuxRun.ready == s.state@ MuxRun.running == or s.pid@ 0 != and not if k "the script does not run" mux_fail ret end
        # (a key that presses itself)
        __deep @ let deep in
            deep __DEEP > s.calls@ da_len 1000 > or if k "calls call each other without end" mux_fail ret end
            s q k.c@ k.s@ k.w@ k.p@ text __call_put let r:MuxScriptCall in
                k mux_wait r.wait!
                k.c@ if k.c@ k.m@ Mux.now@ __HELD_NS + MuxClient.held! end
            end
        end
    end
end

#__do_call_script [* | k:MuxCall] -> [*]
# `call-script SCRIPT NUMBER`: what a key is bound to.
word __do_call_script
    let k:MuxCall in
        k.m@ k 0 mux_word parse_int drop __script_of let s:MuxScript in
            s 0 == if k "the script does not run" mux_fail ret end
            k s k 1 mux_word parse_int drop "" mux_script_call
        end
    end
end

#__do_script_command [* | k:MuxCall] -> [*]
word __do_script_command
    let k:MuxCall in
        k.command@ as MuxCommand let q:MuxCommand in
            k.m@ q.script@ __script_of let s:MuxScript in
                s 0 == if k "the script does not run" mux_fail ret end
                k mux_rest let text:str in k s q.quotation@ text mux_script_call text str_free end
            end
        end
    end
end

# ---------------------------------------------------------------------------
#  Reading one
# ---------------------------------------------------------------------------

#__script_new [*, m:Mux, path:str, wait:MuxWait | deep:int] -> [* | s:MuxScript]
word __script_new
    let m:Mux path:str wait:MuxWait deep in
        MuxScript.size halloc dup MuxScript.size memzero as MuxScript let s:MuxScript in
            m s.m! __new_id s.id! path str_copy s.path! wait s.wait! deep s.deep!
            -1 as Fd s.fd! -1 as Fd s.said_fd! -1 as Fd s.kept! "" str_copy s.note! "" str_copy s.why! "" str_copy s.exe!
            256 strbuf_new s.in! 256 strbuf_new s.out! 64 strbuf_new s.said! 4 da_new s.calls! 16 da_new s.undo! 4 da_new s.hooks!
            MuxRun.compiling s.state!
            m.scripts@ s da_push m.scripts!
            __cache let dir:str why:str in
                why.len if s dir why "%s %s" sprintf "" __gives_up_own dir str_free s ret end
                dir path fnv1a64 "%s/%016x" sprintf let folder:str in
                    folder cache_use as Fd s.kept!
                    folder path path_stem path_join let e:str in s MuxScript.exe.addr e mux_reset_str e str_free end
                    folder str_free
                end
                dir str_free
            end
            s __fresh? if MuxRun.waits s.state! else s __compile end
            s
        end
    end
end

#__do_script [*, k:MuxCall | path:str] -> [*]
# source-file with a file in L2: Mux.on_script.
word __do_script
    let k:MuxCall path:str in
        k.m@ path realpath 0 == if else 2drop path str_copy end let m:Mux full:str in
            0 let deep in
                m.scripts@ da_len for i in
                    m i __script_at let s:MuxScript in
                        s.state@ MuxRun.ready < if
                            # (a file that reads itself would never come to its end)
                            s.path@ full streq if k path " is being read" str_cat let t:str in t mux_fail t str_free end full str_free ret end
                            s.busy@ if s.deep@ 1 + deep! end
                        end
                    end
                end
                deep 5 > if k "files read each other without end" mux_fail full str_free ret end
                m full k mux_wait deep __script_new drop
                m __advance
            end
            full str_free
        end
    end
end

#mux_settings [*, m:Mux, path:str | needed:flag] -> [*]
# The user's settings.  needed: this file, which was asked for; else it is the
# usual one, which may be missing, and what is in plugins/ beside it follows,
# in the order of the names.
word mux_settings
    let m:Mux path:str needed in
        needed if m path 1 mux_config ret end
        path path_dir let dir:str in
            path is_file? if m path 0 mux_config
            else
                dir "mux.conf" path_join let old:str in
                    old is_file? if
                        512 strbuf_new old strbuf_append " is not read by itself any more: the settings are in L2 now, in\n" strbuf_append path strbuf_append
                        ". These lines there read it as before:\n\nimport libs/mux_api.sl\n\"" strbuf_append old strbuf_append "\" source-tmux" strbuf_append let sb in
                            m sb strbuf_str mux_tell sb strbuf_free
                        end
                    end
                    old str_free
                end
            end
            dir "plugins" path_join let sub_:str in
                sub_ is_dir? if
                    sub_ listdir let dl in
                        dl 0 >= if
                            strlist_new let names in
                                dl dl_len for i in dl i dl_name let name:str in name ".sl" ends_with? if names name strlist_push names! end end end
                                names strlist_sort names!
                                names strlist_len for i in sub_ names i strlist_get path_join let one:str in m one 0 mux_config one str_free end end
                                names strlist_free
                            end
                            dl dl_free
                        end
                    end
                end
                sub_ str_free
            end
        end
        m Mux.config.addr path mux_reset_str
    end
end

#__do_l2 [* | k:MuxCall] -> [*]
# `l2 CODE`: a script of one line, which prints what it leaves on the stack.
word __do_l2
    let k:MuxCall in
        k mux_rest let code:str in
            __cache let dir:str why:str in
                why.len if k why mux_fail
                else
                    dir getpid __new_id "%s/l2-%d-%d.sl" sprintf let path:str in
                        "import libs/mux_api.sl\n" code str_cat let text:str in
                            path text file_write let res in
                                res 0 < if k res strerror mux_fail
                                else k.m@ path k mux_wait 0 __script_new let s:MuxScript in 1 s.once! end k.m@ __advance end
                            end
                            text str_free
                        end
                        path str_free
                    end
                end
                dir str_free
            end
            code str_free
        end
    end
end

#__do_unload [* | k:MuxCall] -> [*]
# A script ended, and what it made taken back.
word __do_unload
    let k:MuxCall in
        k.m@ let m:Mux in
            k 0 mux_word let name:str in
                m.scripts@ da_len for i in
                    m i __script_at let s:MuxScript in
                        s.path@ name streq s __script_name name streq or if m s __script_drop drop ret end
                    end
                end
                "there is no script " name str_cat let t:str in k t mux_fail t str_free end
            end
        end
    end
end

#__do_list_scripts [* | k:MuxCall] -> [*]
word __do_list_scripts
    let k:MuxCall in
        k.m@ let m:Mux in
            m.scripts@ da_len for i in
                m i __script_at let s:MuxScript in
                    64 strbuf_new s.path@ strbuf_append ": " strbuf_append
                    s.state@ match
                        [MuxRun.compiling] => "is compiled"
                        [MuxRun.waits] => "waits"
                        [MuxRun.running] => "is read"
                        [MuxRun.ready] => "runs"
                        [_] => s.stays@ if "ended" else "was read" end
                    end strbuf_append
                    s.pid@ s.state@ MuxRun.ready == and if s.pid@ " (process %d)" sprintf let t:str in t strbuf_append t str_free end end
                    let sb in k sb strbuf_str mux_say sb strbuf_free end
                end
            end
        end
    end
end

#mux_scripts_on [* | m:Mux] -> [*]
# Files in L2 can be read from now on.
word mux_scripts_on
    let m:Mux in
        8 da_new m.scripts! &__do_script m.on_script!
        "call-script" mux_command_named 0 == if
            "l2" "" "*" "code" 1 -1 &__do_l2 mux_command
            "call-script" "" "" "script number" 2 2 &__do_call_script mux_command
            "unload" "" "" "script" 1 1 &__do_unload mux_command
            "list-scripts" "" "" "" 0 0 &__do_list_scripts mux_command
        end
    end
end

#__sooner [*, wait_ms:int | ns:int] -> [* | wait_ms:int]
word __sooner let wait ns in ns 999999 + 1000000 / 1 max let ms in wait 0 < if ms else wait ms min end end end end

#mux_scripts_busy? [* | m:Mux] -> [* | flag:flag]
# Whether one has not come to the end of its file yet.
word mux_scripts_busy?
    let m:Mux in
        m.scripts@ 0 == if 0 ret end
        m.scripts@ da_len for i in m i __script_at MuxScript.state@ MuxRun.ready < if 1 ret end end
        0
    end
end

#mux_scripts_tick [* | m:Mux] -> [* | wait_ms:int]
# Those that take too long, or too much memory, are ended.
word mux_scripts_tick
    let m:Mux in
        -1 let wait in
            m.scripts@ da_len for i in
                m i __script_at let s:MuxScript in
                    s.until@ if
                        s.until@ m.now@ <= if s s.state@ MuxRun.compiling == if "the compiler does not come to an end" else "it did not answer" end __script_end 0 s.until!
                        else
                            s.state@ MuxRun.compiling != if
                                s.look@ m.now@ <= if
                                    m.now@ __LOOK_NS + s.look!
                                    s.pid@ __memory_kb __SCRIPT_KB > if s "it took more than 512 MB of memory" __script_end end
                                end
                                wait s.look@ m.now@ - __sooner wait!
                            else wait s.until@ m.now@ - __sooner wait! end
                        end
                    end
                end
            end
            wait
        end
    end
end

#__memory_kb [* | pid:Pid] -> [* | kb:int]
word __memory_kb
    "/proc/%d/statm" sprintf let path:str in
        path file_read ignore let t:str in
            t split_ws let l in l strlist_len 1 > if l 1 strlist_get parse_int drop 4 * else 0 end l strlist_free end
            t str_free
        end
        path str_free
    end
end

#mux_scripts_off [* | m:Mux] -> [*]
# All of them ended (before mux_free).
word mux_scripts_off
    let m:Mux in
        m.scripts@ 0 == if ret end
        while m.scripts@ da_len do m m 0 __script_at __script_drop drop end
        m.scripts@ da_free 0 as ptr m.scripts!
    end
end
