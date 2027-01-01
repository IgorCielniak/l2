# web/debug_pages - a web application that shows its pages as their files are now
#
#   l2 run --debug                  # in the project's directory, or with the file
#
# That is all: web/server.sl imports this file by itself then, and no other build has any
# of it.  While the program runs, the files it was made from are watched.  When one is
# saved,
#
#   - its words, pages and components are compiled by the program itself, by the
#     compiler's library, and take the place of those that run.  Nothing is
#     started again: who is logged in and what is kept in memory stays.
#   - every browser that shows a page fetches it again.  With web/live_pages.sl in the page
#     only what is different changes, and what is typed, opened and scrolled stays;
#     without it the page is loaded again.
#   - what is wrong in the file is shown over the page and in the terminal, as the
#     compiler says it; the words from before go on working until it is right.
#
# A file that a page's word has with `embed`, as a style, counts too.  A change that the
# running program cannot take, as a struct with another field, builds the program anew
# beside it, and then it starts again in its place, with the same arguments; when
# that fails, the old one goes on and the page says why.
#
# Caches are off (Cache-Control: no-store), and http_run_workers serves in this process
# alone.  The addresses /-l2/debug and /-l2/debug.js are taken.  A page needs the end of a
# head, </head>, written in a `page`: the script comes there.
#
# (The parts: live.sl takes new words into a running program and says what can and
# what cannot be changed; docs/tools.md has more of it.)

import ../stdlib.sl
import ../str.sl
import ../strbuf.sl
import ../dyn_arr.sl
import ../hma.sl
import ../hash.sl
import ../time.sl
import ../fs.sl
import ../lang/gvars.sl
import ../json.sl
import ../core/linux.sl
import ../inotify.sl
import ../process.sl
import ../async.sl
import ../taskgroup.sl
import ../live_client.sl
import server.sl
import ../lang/short_circuit.sl

embed __WD_JS "debug_pages.js"

const __WD_QUIET_MS 60          # files saved together are looked at together
const __WD_SEND_MS 25000        # after which something is sent, so that nobody cuts the line

# A file the program was made from.
struct __WdFile
    field path str              # absolute
    field crc int               # of the text the program has
    field user __WdFile*        # for one that is no L2: the file that embeds it
    field waits bool            # its text is another one, and not in the program yet
end

global __wd_files               # a da of them
global __wd_dirs                # the directories watched, a strlist
global __wd_watch               # their inotify descriptor
global __wd_listeners           # a da of the exchanges that listen
global __wd_start               # tells this start of the program from another
global __wd_version             # how many times something was taken in
global __wd_whole               # the browsers load the whole page again
global __wd_busy                # it is being built
global __wd_error               # what is wrong (a strbuf)
global __wd_exe                 # the program's file (a C string)

# ---- What was built in ---------------------------------------------------------------------

# The table that --live leaves in the program: its directory, its file, the defines, the import
# directories, the plugins, each a count and so many texts, and the files with their text.
[*] -> [* | table:ptr]
:asm __wd_info {
extern l2_live_info
    sub r12, 8
    lea rax, [rel l2_live_info]
    mov [r12], rax
}
;

[* | path:str] -> [* | f:__WdFile|0]
word __wd_file
    let path:str in
        __wd_files @ as List(__WdFile) foreach let f in f.path@ path streq if f ret end end end
        0 as __WdFile
    end
end

# The path as it is said: from the current directory on.
[* | path:str] -> [* | path:str]
word __wd_said
    "." path_abs let path:str here:str in
        defer here str_free end
        path here starts_with? and-if path.len here.len > end and-if path.ptr here.len + u8@ '/' == end if
            path here.len 1 + __wd_behind
        else path end
    end
end

# The text from its n-th byte on.
[*, s:str | n:int] -> [* | s:str]
word __wd_behind let s:str n in s.ptr n + s.len n - end end

# Without its quotes.
[* | s:str] -> [* | s:str]
word __wd_plain "\"" strip_prefix drop "\"" strip_suffix drop end

[* | path:str] -> [* | crc:int]
word __wd_crc
    file_read let text:str err in err if -1 else text crc32 text str_free end end
end

[* | dir:str] -> [*]
word __wd_watched
    let dir:str in
        __wd_dirs @ as List(str) dir strlist_contains? if ret end
        __wd_dirs @ as List(str) dir strlist_push __wd_dirs!
        __wd_watch @ as Fd dir IN_CLOSE_WRITE IN_MOVED_TO bor inotify_add ignore drop
    end
end

# One more file: what is kept of it is a copy.
[*, path:str, crc:int | user:__WdFile|0] -> [* | f:__WdFile]
word __wd_add
    __WdFile.size halloc as __WdFile let path:str crc user:__WdFile f:__WdFile in
        path str_copy f.path! crc f.crc! user f.user! 0 f.waits!
        __wd_files @ f da_push __wd_files!
        path path_dir __wd_watched
        f
    end
end

# What the file's text names: other files of the program, which are watched from now on.
[*, f:__WdFile | text:str] -> [*]
word __wd_named
    let f:__WdFile text:str in
        text lines let all:List(str) in
            defer all strlist_free end
            all foreach let line:str in
                line "import " starts_with? line "embed " starts_with? let imported embedded in
                    imported embedded or if
                        line split_ws let words:List(str) in
                            defer words strlist_free end
                            embedded if 2 else 1 end let at in
                                words strlist_len at > if
                                    f.path@ path_dir words at strlist_get __wd_plain path_join let path:str in
                                        defer path str_free end
                                        path path_abs let whole:str in
                                            defer whole str_free end
                                            whole is_file? and-if whole __wd_file 0 == end if
                                                whole whole __wd_crc embedded if f else 0 as __WdFile end __wd_add drop
                                            end
                                        end
                                    end
                                end
                            end
                        end
                    end
                end
            end end
        end
    end
end

# ---- What the browsers hear ------------------------------------------------------------------

[*] -> [*]
word __wd_tell __wd_listeners @ as List(HttpExchange) foreach let x in x http_wake end end end

# What is wrong, for the pages and the terminal ("": nothing).
[* | text:str] -> [*]
word __wd_wrong
    let text:str in
        __wd_error @ strbuf_reset text strbuf_append __wd_error!
        text.len if text ewrite_buf "\n" ewrite_buf end
    end
end

[* | text:str] -> [*]
word __wd_note "debug: " ewrite_buf ewrite_buf "\n" ewrite_buf end

# How it is, as a line of the answer that goes on.
[* | x:HttpExchange] -> [*]
word __wd_say
    256 strbuf_new let x:HttpExchange sb in
        defer sb strbuf_free end
        sb "data: {\"at\":\"" strbuf_append __wd_start @ strbuf_append_int '.' strbuf_append_char __wd_version @ strbuf_append_int
        "\",\"whole\":" strbuf_append __wd_whole @ if "true" else "false" end strbuf_append
        ",\"busy\":" strbuf_append __wd_busy @ if "true" else "false" end strbuf_append
        ",\"error\":" strbuf_append __wd_error @ strbuf_str json_emit_string "}\n\n" strbuf_append sb!
        x sb strbuf_str resp_write
    end
end

# The answer that goes on: a line now, and one each time something changed.
[* | x:HttpExchange] -> [*]
word __wd_listen
    let x:HttpExchange in
        __wd_listeners @ x da_push __wd_listeners!
        defer
            __wd_listeners @ da_len for i in
                __wd_listeners @ i da_get x == if __wd_listeners @ i da_remove drop __wd_listeners! break end
            end
        end
        x "text/event-stream" resp_type
        x "retry: 300\n\n" resp_write
        x __wd_say
        begin
            x resp_flush
            x __WD_SEND_MS http_wait if x __wd_say else x ":\n\n" resp_write end
            http_stopping? if break end
        again
    end
end

# Whether the request is one of the two that are answered here; the others' answers are
# kept by no cache.
[* | x:HttpExchange] -> [* | bool]
word web_debug_answers?
    let x:HttpExchange in
        x "Cache-Control" "no-store" resp_header
        x req_path "/-l2/debug.js" streq if
            x "text/javascript; charset=utf-8" resp_type
            x __WD_JS trim resp_write
            x "(\"" resp_write x __wd_start @ int>str resp_write x "." resp_write x __wd_version @ int>str resp_write x "\");\n" resp_write
            1 ret
        end
        x req_path "/-l2/debug" streq if x __wd_listen 1 ret end
        0
    end
end

# ---- Into the running program -------------------------------------------------------------------

# All that comes from the descriptor, which is closed; the server goes on meanwhile.
[* | fd:Fd] -> [* | own text:str]
word __wd_all
    256 strbuf_new 4096 halloc let fd:Fd sb room in
        begin
            fd await_readable
            fd room 4096 async_read ignore let n in
                n 0 <= if break end
                sb room n strbuf_append sb!
            end
        again
        room hfree
        fd close ignore
        sb strbuf_detach
    end
end

enum __WdTaken taken wrong unfit end

# The file as it is now, into the program: whether it is in force, wrong, or a
# change that a running program cannot take; with what the compiler says.
[*, f:__WdFile | text:str] -> [*, own said:str | how:__WdTaken]
word __wd_take
    let f:__WdFile text:str in
        getpid as int f.path@ 1 text live_connect let fd err in
            err if "the program takes no changes: is XDG_RUNTIME_DIR set, to a directory only you can write in?\n" str_copy __WdTaken.wrong ret end
            fd __wd_all let said:str in
                defer said str_free end
                said "ok\n" strip_prefix let rest:str ok in
                    # (words of other files have a constant's value from before in them)
                    ok if rest str_copy rest "live: warning: the constant '" contains? if __WdTaken.unfit else __WdTaken.taken end ret end
                end
                said "error\n" strip_prefix drop let why:str in
                    why str_copy
                    why "live: " starts_with? why "]: live: " contains? or if __WdTaken.unfit else __WdTaken.wrong end
                end
            end
        end
    end
end

# ---- The program built anew -------------------------------------------------------------------------

# The program started again in this process's place: it is the new one's file by now.
[*] -> [*]
word __wd_restart
    "/proc/self/cmdline" file_read let all:str err in
        err if ret end
        all.len 1 + 8 * halloc 0 0 let args n from in
            all.len for i in
                all.ptr i + u8@ 0 == if args n 8 * + all.ptr from + ! 1 n+! i 1 + from! end
            end
            args n 8 * + 0 !
            # (what it has open is not the new one's: at this call it is closed)
            3 0x7fffffff 4 syscall.close_range drop
            __wd_exe @ args envp execve ignore
        end
    end
end

# Builds the program as `l2 run --debug` did.  When that goes well it does not come back.
[* | why:str] -> [*]
word __wd_build
    "L2_RUN_BUILD" getenv let why:str command:str known in
        known not if
            1024 strbuf_new let sb in
                sb why strbuf_append "\nThis needs a new build: end the program, build it and start it again (`l2 run --debug` does it by itself).\n" strbuf_append strbuf_str __wd_wrong
                sb strbuf_free
            end
            ret
        end
        "the running program cannot take this: building it anew" __wd_note
        1 __wd_busy! __wd_tell
        open_pipe ignore let out:Fd in_:Fd in
            "/bin/sh" cmd_new "-c" cmd_arg command cmd_arg let cmd in
                cmd -1 as Fd in_ in_ cmd_spawn_fds let pid:Pid err in
                    in_ close ignore cmd cmd_free
                    out __wd_all let said:str in
                        defer said str_free end
                        err if "sh cannot be started" __wd_wrong
                        elif pid wait_code 0 == if "built: starting again" __wd_note __wd_restart "The program was built, but it cannot be started again: do it by hand." __wd_wrong
                        else said __wd_wrong end
                    end
                end
            end
        end
        0 __wd_busy!
    end
end

# ---- The files -------------------------------------------------------------------------------------------

# Which files have another text now; whether there is one.
[*] -> [* | bool]
word __wd_look
    0 let any in
        # (what a file names comes to the end of the list meanwhile)
        __wd_files @ da_len for i in
            __wd_files @ i da_get as __WdFile let f:__WdFile in
                f.path@ __wd_crc let crc in
                    crc -1 != crc f.crc@ != and if
                        1 any!
                        crc f.crc!
                        f.user@ if
                            f.user@ 1 __WdFile.waits!
                            f.path@ ".js" ends_with? if 1 __wd_whole! end
                        else 1 f.waits! end
                    end
                end
            end
        end
        any
    end
end

# All that waits put into the program, in whatever order it can be: what one file needs
# may be in the next.
[*] -> [*]
word __wd_take_all
    __wd_files @ as List(__WdFile) 1024 strbuf_new 0 0 let files:List(__WdFile) sb some unfit in
        defer sb strbuf_free end
        begin
            0 0 let taken left in
                sb strbuf_reset sb! 0 unfit!
                files da_len for i in
                    files i da_get as __WdFile let f:__WdFile in
                        f.waits@ if
                            monotonic_ns f.path@ file_read let from text:str err in
                                err 0 == if
                                    f text __wd_take let said:str how in
                                        how match
                                            [__WdTaken.taken] =>
                                                0 f.waits! 1 taken!
                                                f text __wd_named
                                                "debug: " ewrite_buf f.path@ __wd_said ewrite_buf " is in the program (" ewrite_buf
                                                monotonic_ns from - 1000000 / int>str ewrite_buf " ms)\n" ewrite_buf
                                            [_] =>
                                                1 left+! how __WdTaken.unfit == if 1 unfit! end
                                                sb said strbuf_append sb!
                                        end
                                        said str_free
                                    end
                                    text str_free
                                else 1 left+! end
                            end
                        end
                    end
                end
                taken if 1 some! end
                taken not left 0 == or if break end
            end
        again
        some if 1 __wd_version+! end
        sb strbuf_str let why:str in
            unfit if why __wd_build elif why.len __wd_error @ strbuf_len or if why __wd_wrong end
        end
        __wd_tell
        0 __wd_whole!
    end
end

# The task beside the server: what is saved is taken in.
[*] -> [*]
word __wd_task
    4096 halloc let room in
        # (nothing, so that the compiler has read the program when the first change comes)
        getpid as int "<begin>" 1 "" live_connect let fd err in err 0 == if fd __wd_all str_free end end
        begin
            __wd_look if __wd_take_all end
            __wd_watch @ as Fd await_readable
            __WD_QUIET_MS async_sleep_ms
            while __wd_watch @ as Fd room 4096 inotify_read ignore 0 > do end
        again
    end
end

# As the server begins (http_run calls it).
[*] -> [*]
word web_debug_begin
    __wd_start @ if ret end
    realtime_ns 1000000 / __wd_start!
    32 da_new __wd_files! 8 da_new __wd_listeners! strlist_new __wd_dirs! 256 strbuf_new __wd_error!
    inotify_new ?fail "web: no watch for the files" as int __wd_watch!
    "/proc/self/exe" realpath ignore drop __wd_exe!
    # the files of the table: a path and a text each, after five shorter tables
    __wd_info 8 + 5 for dup @ 16 * + 8 + end let at in
        at @ for i in
            at 8 + i 32 * + let row in
                row @ row 8 + @ row 16 + @ row 24 + @ let path:str text:str in
                    path is_file? if path text crc32 0 as __WdFile __wd_add drop end
                end
            end
        end
    end
    # (and what they name beside them, once all are known)
    __wd_files @ da_len for i in
        __wd_files @ i da_get as __WdFile let f:__WdFile in
            f.path@ file_read ignore let text:str in text.ptr if f text __wd_named text str_free end end
        end
    end
    "the pages are shown as their files are now" __wd_note
    q( __wd_task ) task_start
end
