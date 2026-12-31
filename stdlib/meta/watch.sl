# meta/watch.sl - builds again each time a file changes (--watch)
#
#   import meta/watch.sl
#
#   strlist_new "l2s" strlist_push "app.sl" strlist_push   # the build
#   "app.sl" strlist_new watch_build                       # until interrupted
#
# Followed are the .sl files under the source's directory and the other
# directories given (their hidden directories and `build` left out), the
# source, and the files the compiler said it embedded.
#
#   watch_snapshot    those files and their times
#   watch_changed     the first file two snapshots differ in

import stdlib.sl
import ../lang/short_circuit.sl
import str.sl
import strbuf.sl
import fs.sl
import process.sl
import time.sl

# A file's line of a snapshot, added: its path and the time of its last change,
# `-` when it is not there.
[*, sb:ptr | path:str] -> [* | sb:ptr]
word watch_line
    let sb p pn in
        sb p pn strbuf_append ' ' strbuf_append_char
        p pn file_mtime_ns let t in
            t 0 < if "-" strbuf_append else t int>str strbuf_append end
        end
        '\n' strbuf_append_char
    end
end

private
    # The .sl files under the directory (not through links).
    [*, sb:ptr | dir:str] -> [* | sb:ptr]
    word add-dir
        let sb d dn in
            d dn listdir let dl in
                dl 0 < if sb ret end
                dl dl_len for i in
                    dl i dl_name dl i dl_type let a n type in
                        a u8@ '.' == or-if type DT_DIR == and-if a n "build" streq end end not if
                            d dn a n path_join let p pn in
                                type DT_DIR == if sb p pn add-dir sb!
                                elif type DT_REG == and-if n 3 > and-if a n ".sl" ends_with? end end if sb p pn watch_line sb! end
                                p pn str_free
                            end
                        end
                    end
                end
                dl dl_free
            end
            sb
        end
    end

    # The line at the front of the lines, and what is after it.
    [* | lines:str] -> [*, line:str | rest:str]
    word next-line
        let a n in
            a n '\n' index_of_byte dup 0 < if drop n end let i in
                a i a i + 1 + n i - 1 - 0 max
            end
        end
    end

    # A snapshot's line without the time.
    [* | line:str] -> [* | path:str]
    word line-path let a n in a a n ' ' last_index_of_byte dup 0 < if drop n end end end

    # What the build told of the files it embedded; the file is empty after.
    [* | fd:int] -> [* | own lines:str]
    word told
        let fd in
            256 strbuf_new 4096 halloc let sb buf in
                fd 0 >= if
                    fd 0 0 syscall.lseek drop
                    begin
                        fd buf 4096 syscall.read let n in
                            n 1 < if break end
                            sb buf n strbuf_append drop
                        end
                    again
                    fd 0 syscall.ftruncate drop
                    fd 0 0 syscall.lseek drop
                end
                buf hfree
                sb strbuf_detach
            end
        end
    end

    # The build, waited for: its exit status, 128 and the signal's number when
    # one ended it.
    [*, args:List(str) | fd:int] -> [* | code:int]
    word build-once
        let args:List(str) fd in
            args 0 strlist_get cmd_new
            args strlist_len for i in i if args i strlist_get cmd_arg end end
            fd 0 >= if "L2S_WATCH_FD" fd int>str cmd_env end
            let cmd in
                syscall.fork let pid in
                    pid 0 == if cmd cmd_exec drop 127 syscall.exit drop end
                    cmd cmd_free
                    pid wait_code
                end
            end
        end
    end
end

# The files followed, a line for each: its path, a blank and its time.  lines:
# more such lines, whose files are followed too, by the times they have now.
[*, source:str, dirs:List(str) | lines:str] -> [* | own snapshot:str]
word watch_snapshot
    let source:str dirs:List(str) l ln in
        4096 strbuf_new source path_dir add-dir
        dirs strlist_len for i in dirs i strlist_get add-dir end
        # (the source, when it is not among them already)
        source " " str_cat let p pn in
            dup strbuf_str let a n in a n p pn starts_with? or-if "\n" p pn str_cat let q qn in a n q qn contains? q qn str_free end end end
            not if source watch_line end
            p pn str_free
        end
        while ln 0 > do l ln next-line ln! l! line-path watch_line end
        strbuf_detach
    end
end

# The path of the first file whose line in one is not in the other ("": they
# are the same).
[*, old:str | new:str] -> [* | path:str]
word watch_changed
    let old:str new:str in
        old new streq if "" ret end
        # (what is new or has another time, then what is gone)
        2 for turn in
            turn if new old else old new end let hay:str a n in
                while n 0 > do
                    a n next-line n! a! let l ln in
                        hay l ln 1 + contains? not if l ln line-path ret end
                    end
                end
            end
        end
        ""
    end
end

# Runs the build (its program and arguments), then again each time a followed
# file changes, and says so, until it is interrupted.
[*, args:List(str), source:str | dirs:List(str)] -> [*]
word watch_build
    "embeds" drop 0 syscall.memfd_create getcwd
    let args:List(str) source:str dirs:List(str) fd cwd:str in
        source path_abs let src:str in
            begin
                src dirs "" watch_snapshot args fd build-once
                let seen:str code in
                    # (the files it embedded, as they were when it read them)
                    fd told let embeds:str in
                        seen embeds str_cat let all:str in
                            code 0 == if "[watch] built; watching " write_buf else
                                "[watch] failed (" write_buf code puti "); watching " write_buf
                            end
                            all '\n' count_byte puti " file(s)\n" write_buf
                            begin
                                300000000 sleep_ns
                                src dirs embeds watch_snapshot let now:str in
                                    all now watch_changed let p pn in
                                        pn if
                                            p pn cwd starts_with? and-if pn cwd.len > and-if p cwd.len + u8@ '/' == end end if
                                                p cwd.len + 1 + p! pn cwd.len - 1 - pn!
                                            end
                                            "[watch] " write_buf p pn write_buf " changed; building again\n" write_buf
                                            now str_free break
                                        end
                                    end
                                    now str_free
                                end
                            again
                            all str_free
                        end
                        embeds str_free
                    end
                    seen str_free
                end
            again
        end
    end
end
