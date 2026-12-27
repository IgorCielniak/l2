# l2reduce - a small program that still fails as a large one does
# (`l2 reduce`).  The usage text below has the options.
#
# libs/l2reduce.sl cuts and chooses; this says what is asked of each text it
# tries: a command's exit status, or one of the common questions (an error's
# code, a crash, a hang, two builds that differ), and that the reason is the
# one the whole program had.
#
# A program that was cut may do what the whole one never did: delete a path
# that is now shorter, or send a signal to every process.  So each try has a
# view of the system of its own (Linux's namespaces, for which it needs no
# rights): all files can only be read, but the program's folder and the
# temporary one, where what it writes goes into memory and is gone with it;
# it sees no processes but its own, and no network but itself.  Where the
# system does not give that, no program is run without --unsafe.

import stdlib.sl
import linux.sl
import str.sl
import strbuf.sl
import dyn_arr.sl
import fs.sl
import fmt.sl
import process.sl
import poll.sl
import time.sl
import quot.sl
import termios.sl
import threads.sl
import ../libs/l2source.sl
import ../libs/l2leftovers.sl
import ../libs/l2reduce.sl
import short_circuit.sl
import is.sl

#usage [*] -> [*, addr | len]
word usage
    "usage: l2 reduce FILE.sl [OPTIONS] -- COMMAND [ARGS]
       l2 reduce FILE.sl --error CODE [OPTIONS]
       l2 reduce FILE.sl --crash [OPTIONS] [-- PROGRAM'S ARGS]
       l2 reduce FILE.sl --hangs SECONDS [OPTIONS] [-- PROGRAM'S ARGS]
       l2 reduce FILE.sl --differs FLAGS FLAGS [OPTIONS] [-- PROGRAM'S ARGS]

Makes the program FILE as small as it gets while it still fails in the same
way, and prints it.  FILE itself is not changed.

  COMMAND            exit status 0: the smaller program still does it (any
                     other: it does not).  It runs in FILE's folder, where FILE
                     is the program being tried; {} stands for its path.  One
                     argument with spaces is a shell's line
  --error CODE       the compiler gives this error (a code, as in error[CODE], or
                     a part of the message of one without), with the same
                     message and no error of another kind
  --crash            the compiler or the program ends by a signal, the same one
                     and (of the program) in the same word
  --hangs SECONDS    the compiler or the program works for more than SECONDS of
                     CPU time, or waits for ever; in the same word
  --differs A B      built with the options A and with B (--differs -O0 -O3) it
                     does not print the same or end the same.  Each must do the
                     same when it runs twice, and nothing the checks find wrong

  --fine-with L2S    what this compiler makes of it must not fail: the surest
                     way to a compiler's bug (say, the last good version)
  --compiler L2S     the compiler that is asked (this installation's)
  --stdin FILE       the program's input
  --tries N          for what fails only now and then: a text that fails in one
                     of N tries still fails
  --pull             cut the library's words, too: those needed are put in FILE

  -o OUT             the program goes to the file OUT, not to stdout
  --jobs N           how many run at a time (half of the processors); the result
                     does not depend on it
  --time SECONDS     ends then, with the smallest so far (Ctrl-C does that too)
  --limit SECONDS    the CPU time one run may take (four times what it takes now)
  --memory MB        the memory one run may take (1024)
  --network          the program may use the network
  --with PATH        with --unsafe: a file or folder that is needed, too
  --unsafe           run it where the system cannot keep it from changing files
  -v, --verbose      tell of each step

Other options go to the compiler (-O3, -I DIR, -D NAME ...).  Exit status: 0
when it is done, 1 when FILE does not fail or not each time, 2 for a wrong use."
end

const ASK_COMMAND 0
const ASK_ERROR 1
const ASK_CRASH 2
const ASK_HANGS 3
const ASK_DIFFERS 4

# How something that ran ended.
const H_EXIT 0          # with a status
const H_SIGNAL 1        # by a signal
const H_WORKS 2         # it used up its CPU time
const H_WAITS 3         # it waited all that time, and for nothing that goes on
const H_MEMORY 4        # it took more memory than it may
const H_LATE 5          # not told: it did not end, but the machine was busy
const H_REFUSED 6       # it was not run: nothing keeps it from doing harm

global g_ask
global g_code           # --error's
global g_coden
global g_left           # --differs' options (string lists)
global g_right
global g_cmd            # COMMAND, or the program's arguments (a string list)
global g_flags          # the compiler's (a string list)
global g_l2s            # the compiler
global g_l2sn
global g_fine           # --fine-with's
global g_finen
global g_with           # (a string list)
global g_stdin          # the program's input
global g_stdinn
global g_tries
global g_limit          # seconds of CPU time
global g_memory         # MB
global g_unsafe
global g_network
global g_verbose
global g_jobs
global g_time
global g_pull
global g_out_file
global g_size           # how many tokens FILE and its own files have
global g_out_filen

global g_file           # FILE, an absolute path
global g_filen
global g_dir            # its folder
global g_dirn
global g_name           # its name there
global g_namen
global g_base           # a folder for temporary files
global g_basen
global g_boxed          # 1: each try can have a view of the system of its own
global g_place          # where a try writes what it builds
global g_placen
global g_source         # the text's path in the try
global g_sourcen
global g_r              # the Reducer
global g_shown_at       # when progress was shown last
global g_tty

# What the tries tell this program (memory they share).
struct Told
    field reason 2048       # how it failed: [length] text
    field chain 6144        # the words it was in, the innermost first
    field ms int            # the CPU time of the longest run
    field codes 2048        # the errors and warnings of the compiler
    field saw 1024          # what happened instead, when it did not fail so
end
global g_told

global g_reason         # how the whole program fails
global g_reasonn
global g_chain          # the words that it is always in (a string list)
global g_codes          # its errors and warnings: CODE CODE ... (a string list)

#fail [* | s:str] -> [*]
word fail let s:str in "l2 reduce: " ewrite_buf s eputs end cleanup 1 exit end
noreturn noinline

#wrong [* | s:str] -> [*]
word wrong let s:str in "l2 reduce: " ewrite_buf s ewrite_buf " (l2 reduce --help)" eputs end cleanup 2 exit end
noreturn noinline

#cleanup [*] -> [*]
word cleanup g_base @ if g_base @ g_basen @ rm_tree ignore 0 g_base! end end

#keep_text [*, at:ptr, room:int | s:str] -> [*]
word keep_text let at room s:str in s.len room 8 - min let n in at n ! at 8 + s.ptr n memcpy 2drop end end end

#kept_text [* | at:ptr] -> [* | s:str]
word kept_text let at in at 8 + at @ end end

# ---------------------------------------------------------------------------
#  A view of the system of its own
# ---------------------------------------------------------------------------

#cstr [* | s:str] -> [* | p:ptr]
word cstr "\0" str_cat drop end

#write_to [*, path:str | s:str] -> [* | ok]
word write_to
    let p:str s:str in
        p O_WRONLY 0 open_file let fd in
            fd 0 < if 0 ret end
            fd s write_all 0 >= fd close ignore
        end
    end
end

#mount_on [*, what:str, type:str, options:str | at:str] -> [* | ok]
word mount_on
    let what:str type:str opt:str at:str in
        what cstr at cstr type cstr 0 opt cstr syscall.mount 0 ==
    end
end

#over_folder [*, dir:str, base:str | which:str] -> [* | ok]
# From here on what is written in the folder goes to BASE/uWHICH.
word over_folder
    let d:str base:str w:str in
        base w "l" 2swap str_cat path_join let low:str in
            # (by a name without the , and : that the options are split at: MS_BIND)
            low mkdir ignore
            d cstr low cstr 0 0x1000 0 syscall.mount if 0 ret end
            "overlay" "overlay"
            "lowerdir=" low str_cat ",upperdir=" str_cat base "u" w str_cat path_join str_cat
            ",workdir=" str_cat base "w" w str_cat path_join str_cat ",userxattr" str_cat
            d mount_on
        end
    end
end

#loopback [*] -> [*]
# The network with nothing in it but the machine itself, turned on.
word loopback
    2 2 0 syscall.socket let s in
        s 0 < if ret end
        64 halloc let r in
            r 64 0 memset r "lo" memcpy 2drop r 16 + 0x41 u8!
            s 0x8914 r syscall.ioctl ignore
            r hfree
        end
        s close ignore
    end
end

#set_limit [*, what:int | n:int] -> [*]
word set_limit
    let what n in 16 halloc let lim in lim n ! lim 8 + n ! what lim syscall.setrlimit ignore lim hfree end end
end

#box [*] -> [* | ok]
# This process goes on as the first one of a system of its own: 1 there, and 0
# when it cannot be had.  The process that called it waits and ends as that
# one does.
word box
    syscall.getuid syscall.getgid let uid gid in
        # (user, mount, process, IPC and network namespaces)
        0x10000000 0x20000 bor 0x20000000 bor 0x08000000 bor g_network @ not if 0x40000000 bor end
        syscall.unshare 0 != if 0 ret end
        "/proc/self/setgroups" "deny" write_to drop
        "/proc/self/uid_map" "%d %d 1" uid uid 2swap sprintf write_to not if 0 ret end
        "/proc/self/gid_map" "%d %d 1" gid gid 2swap sprintf write_to not if 0 ret end
    end
    fork let pid in
        pid 0 < if 0 ret end
        pid if
            pid 0 waitpid nip exit_code exit
        end
    end
    1 9 0 0 0 syscall.prctl ignore
    # (what is mounted from here on is only seen here)
    "none" drop "/" drop 0 0x44000 0 syscall.mount if 0 ret end
    # (mount_setattr, AT_RECURSIVE: nothing can be written)
    32 halloc let attr in
        attr 32 0 memset attr 1 !
        -100 "/" drop 0x8000 attr 32 syscall.mount_setattr if 0 ret end
    end
    "proc" "proc" "" "/proc" mount_on not if 0 ret end
    "tmpfs" "tmpfs" "size=1g" g_base @ g_basen @ mount_on not if 0 ret end
    # (named by its descriptor: the folders laid over others may cover it)
    g_base @ g_basen @ 0x210000 0 open_file let fd in
        fd 0 < if 0 ret end
        "/proc/self/fd/%d" fd -rot sprintf let base:str in
            "ut wt ud wd" split_ws let l in l strlist_len for i in base l i strlist_get path_join mkdir ignore end end
            g_dir @ g_dirn @ "/tmp" streq g_dir @ g_dirn @ "/tmp/" starts_with? or not if
                g_dir @ g_dirn @ base "d" over_folder not if 0 ret end
            end
            # (last: it covers the folder above, too)
            "/tmp" base "t" over_folder not if 0 ret end
            # (MS_BIND)
            base cstr g_base @ g_basen @ cstr 0 0x1000 0 syscall.mount if 0 ret end
        end
        fd close ignore
    end
    "/dev/shm" is_dir? if "tmpfs" "tmpfs" "size=256m" "/dev/shm" mount_on drop end
    g_network @ not if loopback end
    # (RLIMIT_NPROC: what it may start)
    6 512 set_limit
    1
end

#limits [*] -> [*]
# What holds for all that this process starts.
word limits
    # (RLIMIT_CORE, FSIZE, CPU: of one process each; `run` looks at them together)
    4 0 set_limit 1 0x10000000 set_limit 0 g_limit @ 3 * 10 + set_limit
end

#copy_in [*, from:str | to:str] -> [*]
# The file or folder copied.
word copy_in
    let a:str b:str in
        a is_dir? if
            b mkdir_p ignore
            a listdir let l in
                l 0 >= if l dl_len for i in a l i dl_name path_join b l i dl_name path_join copy_in end l dl_free end
            end
        else b path_dir mkdir_p ignore a b copy_file ignore end
    end
end

#copy_locals [*, text:str, dir:str | to:str] -> [*]
# The local files that the text imports or embeds, at the same places from TO as
# they are from DIR.
word copy_locals
    let t:str d:str to:str in
        t split_ws let l in
            l strlist_len 1 - 0 max for i in
                l i strlist_get 2dup "import" streq -rot "embed" streq or if
                    # (embed NAME "path")
                    l i strlist_get "embed" streq if 2 else 1 end i + l strlist_len 1 - min let k in
                        l k strlist_get let p:str in
                            p.ptr u8@ '"' == p.len 2 > and if p.ptr 1 + -2 p.len+! p.ptr! end
                            p is_absolute? not d p path_join is_file? and if
                                to p path_join exists? not if
                                    d p path_join to p path_join copy_in
                                    d p path_join file_read if d p path_join path_dir to p path_join path_dir copy_locals else 2drop end
                                end
                            end
                        end
                    end
                end
            end
            l strlist_free
        end
    end
end

#settle [* | text:str] -> [* | ok]
# The process has a place for the text (a view of its own, or a folder), and
# the text is there: g_source.  0: it has not.
word settle
    let t:str in
        g_boxed @ if
            box not if 0 ret end
            g_base @ g_basen @ g_placen! g_place!
            g_file @ g_filen @ g_sourcen! g_source!
            # (the file as it is belongs to somebody: a new one in its place)
            g_source @ g_sourcen @ unlink ignore
        else
            g_base @ g_basen @ "w%d" getpid -rot sprintf path_join g_placen! g_place!
            g_place @ g_placen @ "src" path_join let d:str in
                d mkdir_p ignore
                t g_dir @ g_dirn @ d copy_locals
                g_with @ strlist_len for i in
                    g_with @ i strlist_get let w:str in
                        w path_abs d w path_abs g_dir @ g_dirn @ path_relative path_join copy_in
                    end
                end
                d g_name @ g_namen @ path_join g_sourcen! g_source!
            end
        end
        limits
        g_source @ g_sourcen @ path_dir chdir ignore
        g_source @ g_sourcen @ t file_write 0 >=
    end
end

# ---------------------------------------------------------------------------
#  Something runs
# ---------------------------------------------------------------------------

global g_who            # what ran (a string)
global g_whon
global g_how            # how it ended
global g_status         # its status, or the signal
global g_threads        # 1: it waited, and had more than one thread
global g_out            # what it wrote
global g_outn
global g_err
global g_errn

#others [*] -> [*, cpu_ms | mb]
# The CPU time and the memory of what this process started.
word others
    "/proc" listdir let l in
        0 0 let cpu mem in
            l 0 >= if
                l dl_len for i in
                    l i dl_name parse_int if
                        let pid in
                            pid getpid != if
                                pid process_cpu_ns 0 max 1000000 / cpu+!
                                "/proc/%d/statm" pid -rot sprintf 2dup file_read if
                                    2dup split_ws let w in
                                        w strlist_len 1 > if w 1 strlist_get parse_int drop 4 * 1024 / mem+! end
                                        w strlist_free
                                    end
                                end str_free str_free
                            end
                        end
                    else drop end
                end
                l dl_free
            end
            cpu mem
        end
    end
end

#run [* | cmd] -> [*]
# Runs the command to its end, or to that of its time or memory.
word run
    let cmd in
        "l2-out" drop 0 syscall.memfd_create "l2-err" drop 0 syscall.memfd_create let out err in
            cmd g_stdin @ g_stdinn @ cmd_stdin cmd_group -1 as Fd out err cmd_spawn_fds let pid in
                pid 0 < if H_EXIT g_how! 127 g_status! ret end
                pid pidfd_open monotonic_ns 0 let fd start cpu in
                    begin
                        fd 1 cpu 4 / 1 max 50 min wait_fd drop
                        pid 1 waitpid let got status in
                            got if
                                status wifexited if H_EXIT g_how! status wexitstatus g_status!
                                else H_SIGNAL g_how! status wtermsig g_status! end
                                break
                            end
                        end
                        g_boxed @ if others else pid process_cpu_ns 1000000 / 0 end let ms mb in
                            ms 1 max cpu!
                            monotonic_ns start - 1000000 / g_limit @ 1000 * let wall lim in
                                mb g_memory @ > if H_MEMORY
                                elif ms lim >= if H_WORKS
                                elif wall lim >= ms 10 * wall < and if pid process_waits? if H_WAITS else -1 end
                                elif wall lim 20 * 60000 + > if H_LATE
                                else -1 end
                            end
                        end let how in
                            how 0 >= if
                                how g_how! 0 g_status!
                                "/proc/%d/task" pid -rot sprintf listdir let l in l 0 >= if l dl_len 1 > g_threads! l dl_free else 0 g_threads! end end
                                # (a program with --crash-handler says where it is)
                                pid 11 kill ignore fd 1 2000 wait_fd drop
                                pid 9 kill_tree ignore pid 9 kill ignore pid 0 waitpid ignore ignore
                                break
                            end
                        end
                    again
                    fd close ignore
                    cpu g_told @ Told.ms@ max g_told @ swap Told.ms!
                end
            end
            # (what it left running; -1 is every process there is, so only as the
            # first one of a system of its own)
            g_boxed @ getpid 1 == and if -1 9 kill ignore end
            out 0 0 seek ignore out fd_read_all ignore g_outn! g_out! out close ignore
            err 0 0 seek ignore err fd_read_all ignore g_errn! g_err! err close ignore
            cmd cmd_free
        end
    end
end

#compile-time? [*] -> [* | flag]
# Whether the compiler runs code of the program: the text's or, as the text is
# in a folder of its own then, that of the local files beside it.
word compile-time?
    g_flags @ strlist_len for i in
        "--ct-run-main --script --build -p --plugin" g_flags @ i strlist_get _ll_word_in? if 1 ret end
    end
    g_source @ g_sourcen @ path_dir folder-ct?
end

#folder-ct? [* | dir:str] -> [* | flag]
word folder-ct?
    let d:str in
        d listdir let l in
            l 0 < if 1 ret end
            defer l dl_free end
            l dl_len for i in
                d l i dl_name path_join let p:str in
                    p is_dir? if p folder-ct? if 1 ret end
                    elif p ".sl" ends_with? if
                        p file_read not if 2drop 1 ret end
                        let t:str in t contains-ct? t str_free if 1 ret end end
                    end
                end
            end
        end
        0
    end
end

#contains-ct? [* | t:str] -> [* | flag]
word contains-ct?
    let t:str in t "compile-time" contains? t "immediate" contains? or t "compile-only" contains? or end
end

#harmless? [*] -> [* | flag]
# Whether a program may run here.
word harmless? g_boxed @ g_unsafe @ or end

#built [*] -> [*, addr | len]
word built g_place @ g_placen @ "p" path_join end

#compile [*, l2s:str, flags | artifact?] -> [*]
# Compiles the text, to `built`.
word compile
    let l:str flags art in
        "the compiler" g_whon! g_who!
        harmless? if 0 else compile-time? end if H_REFUSED g_how! ret end
        l cmd_new g_source @ g_sourcen @ path_base cmd_arg
        flags strlist_len for i in flags i strlist_get cmd_arg end
        "--no-cache" cmd_arg "--diagnostics-format" cmd_arg "json" cmd_arg
        "--temp-dir" cmd_arg g_place @ g_placen @ "t" path_join cmd_arg
        art if "-o" cmd_arg built cmd_arg else "--no-artifact" cmd_arg end
        run
    end
end

#start-program [*] -> [*]
# Runs what was built.
word start-program
    "the program" g_whon! g_who!
    harmless? not if H_REFUSED g_how! ret end
    built cmd_new g_cmd @ strlist_len for i in g_cmd @ i strlist_get cmd_arg end run
end

# ---------------------------------------------------------------------------
#  What the compiler says
# ---------------------------------------------------------------------------

#json-text [*, line:str | key:str] -> [* | s:str]
# The text of the key ("" for none), as it is written.
word json-text
    let l:str k:str in
        "\"" k str_cat "\":\"" str_cat let q:str in
            l q index_of let i in
                i 0 < if "" ret end
                q.len i+! i let e in
                    while e l.len < and-if l.ptr e + u8@ '"' != end do
                        l.ptr e + u8@ '\\' == if e 2 + else e 1 + end e!
                    end
                    l.ptr i + e l.len min i -
                end
            end
        end
    end
end

#without-numbers [* | s:str] -> [* | s:str]
# The message with a # for each number: they are mostly places.
word without-numbers
    let s:str in
        s.len 8 + strbuf_new let sb in
            s.len for i in
                s.ptr i + u8@ is_digit? if
                    i 0 == or-if s.ptr i + 1 - u8@ is_digit? not end if sb "#" strbuf_append drop end
                else sb s.ptr i + u8@ strbuf_append_char drop end
            end
            sb strbuf_detach
        end
    end
end

#look-at-messages [*] -> [*, message:str | new?]
# The message of the first error with --error's code ("" for none), and
# whether there is a kind of error or warning the whole program had not.  The
# kinds are noted (Told.codes).
word look-at-messages
    g_err @ g_errn @ lines let l in
        "" 0 256 strbuf_new let msg:str new codes in
            l strlist_len for i in
                l i strlist_get let s:str in
                    s "{\"severity\"" starts_with? if
                        s "code" json-text let c:str in
                            codes c strbuf_append " " strbuf_append codes!
                            c g_code @ g_coden @ streq msg.len 0 == and if s "message" json-text without-numbers msg.len! msg.ptr! end
                            g_codes @ if g_codes @ c strlist_contains? not s "\"severity\":\"error\"" contains? g_ask @ ASK_ERROR != or and if 1 new! end end
                        end
                    # (the assembler's or the linker's: those have no code)
                    elif msg.len 0 == g_coden @ 0 > and s "error" contains? and s g_code @ g_coden @ contains? and if
                        s without-numbers msg.len! msg.ptr!
                    end
                end
            end
            g_told @ Told.codes.addr 2048 codes strbuf_str keep_text
            codes strbuf_free
            msg new
        end
    end
end

#told-words [*] -> [* | s:str]
# The words of a crash report on stderr, the innermost first: "word next",
# "called from length" ... give `next length `.
word told-words
    g_err @ g_errn @ lines 128 strbuf_new let l sb in
        l strlist_len for i in
            l i strlist_get let s:str in
                s " in word " index_of let k in
                    s "error: " starts_with? k 0 >= and if
                        s.ptr k 9 + + s.len k 9 + - trim ' ' str_cut drop 2drop sb -rot strbuf_append " " strbuf_append drop
                    end
                end
                s "  called from " starts_with? if
                    s.ptr 14 + s.len 14 - trim ' ' str_cut drop 2drop sb -rot strbuf_append " " strbuf_append drop
                end
            end
        end
        sb strbuf_detach
    end
end

#how-text [* | who:str] -> [* | s:str]
# How it ended, in words.
word how-text
    let who:str in
        who g_how @ match
            [H_EXIT] => " ends with status " g_status @ int>str str_cat
            [H_SIGNAL] => " ends by " g_status @ signal_name str_cat
            [H_WORKS] => " works without an end"
            [H_WAITS] => g_threads @ if " waits for ever with its threads" else " waits for ever" end
            [H_MEMORY] => " takes more memory than --memory"
            [H_REFUSED] => " is not run"
            [_] => " was not done in time"
        end str_cat
    end
end

# ---------------------------------------------------------------------------
#  The questions
# ---------------------------------------------------------------------------

#say-reason [*, reason:str | chain:str] -> [*]
word say-reason
    let r:str c:str in
        g_told @ Told.reason.addr 2048 r keep_text g_told @ Told.chain.addr 6144 c keep_text
    end
end

#same-reason? [*] -> [* | flag]
# Whether the reason said is the whole program's (any, before that is known).
word same-reason?
    g_told @ Told.reason.addr kept_text let r:str in
        r.len 0 == if 0 ret end
        g_reason @ 0 == if 1 ret end
        r g_reason @ g_reasonn @ streq not if 0 ret end
        # (and in the same word)
        g_told @ Told.chain.addr kept_text split_ws let l in
            g_chain @ strlist_len 0 == if 1 ret end
            g_ask @ ASK_CRASH == if
                l strlist_len and-if l 0 strlist_get g_chain @ 0 strlist_get streq end
            else l g_chain @ 0 strlist_get strlist_contains? end
        end
    end
end

#fine? [*] -> [* | flag]
# Whether --fine-with's compiler, when there is one, does it right.
word fine?
    g_finen @ 0 == if 1 ret end
    g_ask @ ASK_DIFFERS == if
        g_fine @ g_finen @ g_left @ build-and-run drop g_how @ g_status @ g_out @ g_outn @ let how st a:str in
            how H_EXIT != if 0 ret end
            g_fine @ g_finen @ g_right @ build-and-run drop
            how g_how @ == st g_status @ == and a g_out @ g_outn @ streq and
        end
        ret
    end
    g_fine @ g_finen @ g_flags @ g_ask @ ASK_ERROR != compile
    g_how @ H_EXIT == g_status @ 0 == and not if 0 ret end
    g_ask @ ASK_ERROR == if 1 ret end
    start-program g_how @ H_EXIT ==
end

#with-flags [*, flags | more:str] -> [* | flags']
word with-flags let l m:str in l da_clone m split_ws strlist_extend end end

#build-and-run [*, l2s:str | flags] -> [* | built?]
word build-and-run
    1 compile
    g_how @ H_EXIT == g_status @ 0 == and and-if start-program 1 end
end

global g_made           # 1: --error's comes only when the program is made

#ask-error [*] -> [*]
word ask-error
    g_l2s @ g_l2sn @ g_flags @ g_made @ compile
    look-at-messages let m:str new in
        # (one that only comes when the program is made)
        m.len 0 == g_reason @ 0 == and g_how @ H_EXIT == and g_status @ 0 == and if
            g_l2s @ g_l2sn @ g_flags @ 1 compile look-at-messages new! m.len! m.ptr!
            g_told @ Told.chain.addr 6144 "made" keep_text
        end
        m.len new not and if "error[" g_code @ g_coden @ str_cat "] " str_cat m str_cat g_told @ Told.chain.addr kept_text say-reason
        elif g_how @ H_REFUSED == if "the compiler is not run" "" say-reason end
    end
end

#bad-end? [*] -> [* | flag]
# Whether it ended as --crash or --hangs asks.
word bad-end?
    g_ask @ ASK_CRASH == if g_how @ H_SIGNAL == ret end
    g_how @ H_WORKS == g_how @ H_WAITS == or
end

#ask-ends [*] -> [*]
# --crash and --hangs.
word ask-ends
    g_l2s @ g_l2sn @ g_flags @ "--crash-handler" with-flags 1 compile
    g_how @ H_REFUSED == bad-end? or if "the compiler" how-text "" say-reason ret end
    look-at-messages nip nip if ret end
    g_how @ H_EXIT == g_status @ 0 == and if
        start-program
        g_how @ H_REFUSED == bad-end? or if "the program" how-text told-words say-reason end
    end
end

#ends-text [* | built?] -> [* | s:str]
word ends-text not if "the compiler" else "the program" end how-text end

#ask-differs [*] -> [*]
word ask-differs
    g_l2s @ g_l2sn @ g_left @ build-and-run let ok in
        g_how @ H_REFUSED == if ok ends-text "" say-reason ret end
        ok not if ret end
        g_how @ H_EXIT != g_how @ H_SIGNAL != and if ret end
        ok ends-text g_how @ g_status @ g_out @ g_outn @ let ends:str how st out:str in
            # (the same each time, or it is no difference between the two)
            start-program g_how @ how == g_status @ st == and g_out @ g_outn @ out streq and not if ret end
            g_l2s @ g_l2sn @ g_right @ build-and-run let ok2 in
                g_how @ H_MEMORY == g_how @ H_LATE == or if ret end
                g_how @ how == g_status @ st == and let same in
                    same g_out @ g_outn @ out streq and if ret end
                    ok2 ends-text let ends2:str in
                        g_how @ g_status @ g_out @ g_outn @ let how2 st2 out2:str in
                            ok2 how2 is? [H_EXIT | H_SIGNAL] and if
                                start-program g_how @ how2 == g_status @ st2 == and g_out @ g_outn @ out2 streq and not if ret end
                            end
                            sound? not if ret end
                            "with " g_left @ " " join str_cat " " str_cat ends str_cat ", with " str_cat g_right @ " " join str_cat " " str_cat
                            same if "it prints something else" else ends2 end str_cat
                            "" say-reason
                        end
                    end
                end
            end
        end
    end
end

global g_unsound        # 1: the checks find something in the whole program, too

#sound? [*] -> [* | flag]
# Whether the checks of the memory and the stack find nothing: a program that
# reads what it never wrote may differ and nobody is to blame.
word sound?
    g_unsound @ if 1 ret end
    g_l2s @ g_l2sn @ g_left @ "--check-memory --check-dstack" with-flags build-and-run
    look-at-messages nip nip not and
    g_how @ H_EXIT == g_how @ H_SIGNAL == g_status @ 6 != and or and
    g_err @ g_errn @ "l2: " contains? not and
    dup not g_reason @ 0 == and if g_told @ Told.chain.addr 6144 "unsound" keep_text drop 1 end
end

#ask-command [*] -> [*]
word ask-command
    "the command" g_whon! g_who!
    harmless? not if "the command is not run" "" say-reason ret end
    g_cmd @ let l in
        l strlist_len 1 == and-if l 0 strlist_get " " contains? end if
            "/bin/sh" cmd_new "-c" cmd_arg l 0 strlist_get in-place cmd_arg
        else
            l 0 strlist_get in-place cmd_new
            l strlist_len 1 - for i in l i 1 + strlist_get in-place cmd_arg end
        end
    end
    g_boxed @ if "XDG_CACHE_HOME" "/tmp/.l2-cache" cmd_env "TMPDIR" "/tmp" cmd_env end
    run
    g_how @ H_EXIT == g_status @ 0 == and if "the command ends with status 0" "" say-reason end
end

#in-place [* | s:str] -> [* | s:str]
word in-place "{}" g_source @ g_sourcen @ replace end

#ask [*] -> [*]
word ask
    g_told @ Told.reason.addr 0 !
    g_ask @ match
        [ASK_COMMAND] => ask-command
        [ASK_ERROR] => ask-error
        [ASK_DIFFERS] => ask-differs
        [_] => ask-ends
    end
    g_told @ Told.reason.addr @ 0 == if
        g_told @ Told.saw.addr 1024 g_who @ g_whon @ how-text first-complaint str_cat keep_text
    end
end

#first-complaint [*] -> [* | s:str]
# The first line that what ran last wrote on stderr, or the compiler's first error.
word first-complaint
    g_err @ g_errn @ lines let l in
        l strlist_len for i in
            l i strlist_get let s:str in
                s "\"severity\":\"error\"" contains? if ": error[" s "code" json-text str_cat "] " str_cat s "message" json-text str_cat ret end
            end
        end
        l strlist_len for i in
            l i strlist_get let s:str in
                s "{\"severity\"" starts_with? s "[info]" starts_with? or s.len 0 == or not if ": " s str_cat ret end
            end
        end
    end
    ""
end

#still-fails? [* | text:str] -> [* | flag]
# The question, in a process of its own.
word still-fails?
    let t:str in
        # (while the first runs are looked at each has its own already)
        g_reason @ if Told.size halloc dup Told.size 0 memset g_told! end
        t settle not if 0 ret end
        g_tries @ for ask same-reason? if g_reason @ 0 == or-if fine? end ret end end
        0
    end
end

# ---------------------------------------------------------------------------
#  Before and after
# ---------------------------------------------------------------------------

#shared [* | size:int] -> [* | p:ptr]
word shared
    0 swap 3 33 -1 0 mmap dup 0 < if drop "no memory" fail 0 end
end

#boxed? [*] -> [* | flag]
# Whether the system gives a process a view of its own.
word boxed?
    fork let pid in
        pid 0 == if box if 0 else 1 end exit end
        pid 0 > and-if pid wait_code 0 == end
    end
end

#first-look [* | text:str] -> [*, reasons | told]
# The whole program is asked, a few times: how often it failed (a string list
# of the reasons, and the Told of each).
word first-look
    let t:str in
        g_tries @ dup 1 > if dup else 5 end let tries n in
            1 g_tries!
            n 8 * halloc n 8 * halloc 0 0 let pids tolds started ended in
                n for i in Told.size shared tolds i 8 * + swap ! end
                while ended n < do
                    while started n < started ended - g_jobs @ < and do
                        fork let pid in
                            pid 0 < if "cannot start a process" fail end
                            pid 0 == if
                                0 0 syscall.setpgid ignore 1 9 0 0 0 syscall.prctl ignore
                                tolds started 8 * + @ g_told! t still-fails? if 0 else 1 end exit
                            end
                            pids started 8 * + pid !
                        end
                        1 started+!
                    end
                    pids ended 8 * + @ wait_code ignore 1 ended+!
                    check-stop
                end
                strlist_new 0 let l ms in
                    n for i in
                        tolds i 8 * + @ let d:Told in
                            l d.reason.addr kept_text strlist_push l! d.ms@ ms max ms!
                        end
                    end
                    tries g_tries! g_told @ ms Told.ms! l tolds
                end
            end
        end
    end
end

#check-stop [*] -> [*]
word check-stop g_r @ let r:Reducer in r.stop@ if "interrupted" fail end end end

#on-stop [* | sig] -> [*]
word on-stop drop g_r @ dup if 1 Reducer.stop! else drop end end
callback void on-stop(int sig)

#words-in-all [*, tolds | n] -> [* | l]
# The words that it was in each time, the innermost first.
word words-in-all
    let tolds n in
        tolds @ Told.chain.addr kept_text split_ws strlist_new let first l in
            first strlist_len for i in
                1 let all in
                    n for k in
                        tolds k 8 * + @ Told.chain.addr kept_text split_ws let words_ in
                            words_ first i strlist_get strlist_contains? not if 0 all! end
                            words_ strlist_free
                        end
                    end
                    all if l first i strlist_get strlist_push l! end
                end
            end
            l
        end
    end
end

#tries-for [*, k | n] -> [* | tries]
# How many tries find once in twenty times nothing, when K of N failed.
word tries-for
    let k n in
        1000000 0 let left t in
            while left 50000 > do left n k - * n / left! 1 t+! end
            t
        end
    end
end

global g_rest           # 1 after the --

#next-arg [*, i | what:str] -> [* | s:str]
word next-arg
    let i what:str in
        i 1 + argc >= if what " needs a value" str_cat wrong end
        i 1 + argv@ dup strlen
    end
end

#next-number [*, i | what:str] -> [* | n]
word next-number
    let i what:str in
        i what next-arg parse_int let v ok in ok v 0 > and not if what " needs a number" str_cat wrong end v end
    end
end

#ask-for [* | what] -> [*]
word ask-for g_ask @ -1 != if "one question at a time: --error, --crash, --hangs, --differs or a command" wrong end g_ask! end

#options [*] -> [*]
word options
    -1 g_ask! strlist_new g_cmd! strlist_new g_flags! strlist_new g_with! "" g_finen! g_fine! "" g_stdinn! g_stdin! 1 g_tries! 1024 g_memory!
    cpu_count 2 / 1 max g_jobs! "" g_out_filen! g_out_file!
    1 let i in
        while i argc < do
            i argv@ dup strlen let a:str in
                g_rest @ if g_cmd @ a strlist_push g_cmd! 1 i+! continue end
                a match
                    ["--"] => 1 g_rest!
                    ["-h" | "--help"] => usage puts 0 exit
                    ["--error"] => ASK_ERROR ask-for i a next-arg g_coden! g_code! 1 i+!
                    ["--crash"] => ASK_CRASH ask-for
                    ["--hangs"] => ASK_HANGS ask-for i a next-number g_limit! 1 i+!
                    ["--differs"] =>
                        ASK_DIFFERS ask-for
                        i a next-arg split_ws g_left! i 1 + a next-arg split_ws g_right! 2 i+!
                    ["--fine-with"] => i a next-arg path_abs g_finen! g_fine! 1 i+!
                    ["--compiler"] => i a next-arg path_abs g_l2sn! g_l2s! 1 i+!
                    ["--stdin"] => i a next-arg 2dup file_read not if 2drop "cannot read " 2swap str_cat fail end g_stdinn! g_stdin! 2drop 1 i+!
                    ["--tries"] => i a next-number g_tries! 1 i+!
                    ["--jobs"] => i a next-number g_jobs! 1 i+!
                    ["--time"] => i a next-number g_time! 1 i+!
                    ["--limit"] => i a next-number g_limit! 1 i+!
                    ["--memory"] => i a next-number g_memory! 1 i+!
                    ["--with"] => g_with @ i a next-arg strlist_push g_with! 1 i+!
                    ["-o"] => i a next-arg g_out_filen! g_out_file! 1 i+!
                    ["--pull"] => 1 g_pull!
                    ["--network"] => 1 g_network!
                    ["--unsafe"] => 1 g_unsafe!
                    ["-v" | "--verbose"] => 1 g_verbose!
                    [_] =>
                        a "-" starts_with? if
                            g_flags @ a strlist_push g_flags!
                            # (those that take a value of their own)
                            "-I -D -U -L -l -W -p --plugin --stack-size --rstack-size --cc" a _ll_word_in? if
                                g_flags @ i a next-arg strlist_push g_flags! 1 i+!
                            end
                        elif g_filen @ if a " is one file too many" str_cat wrong
                        else a g_filen! g_file! end
                end
            end
            1 i+!
        end
    end
    g_filen @ 0 == if
        # (an option that is not one of these is the compiler's)
        g_flags @ strlist_len if "which program? " g_flags @ 0 strlist_get str_cat " is no option of l2 reduce (the compiler would get it), and no FILE.sl is given" str_cat wrong end
        usage eputs 2 exit
    end
    g_ask @ -1 == if
        g_cmd @ strlist_len 0 == if "what shall stay as it is? A command after --, or --error, --crash, --hangs or --differs" wrong end
        ASK_COMMAND g_ask!
        g_finen @ if "--fine-with is for --error, --crash, --hangs and --differs (a command can ask that itself)" wrong end
    end
end

#set-compiler [*] -> [*]
# This installation's, when --compiler names none.
word set-compiler
    g_l2sn @ if g_l2s @ g_l2sn @ is_file? not if "there is no compiler " g_l2s @ g_l2sn @ str_cat fail end ret end
    "/proc/self/exe" realpath ignore path_dir let d:str in
        d path_dir "selfhost/l2s" path_join let p:str in p is_file? if p g_l2sn! g_l2s! ret end end
        d path_dir "l2s" path_join let p:str in p is_file? if p g_l2sn! g_l2s! ret end end
        d "l2s" path_join let p:str in p is_file? if p g_l2sn! g_l2s! ret end end
    end
    "l2s" which not if 2drop "there is no l2s: --compiler PATH" fail end g_l2sn! g_l2s!
end

#progress [*] -> [*]
# How far it is, on a line of the terminal or with -v.
word progress
    g_r @ let r:Reducer in
        g_tty @ g_verbose @ or not if ret end
        monotonic_ns let now in
            g_verbose @ not now g_shown_at @ - 100000000 < and if ret end
            now g_shown_at!
        end
        128 strbuf_new g_verbose @ not if "\r\x1b[K" strbuf_append end
        r.text@ rd_tokens strbuf_append_int " tokens, " strbuf_append r.runs@ strbuf_append_int " runs: " strbuf_append r.pass@ strbuf_append
        g_verbose @ if "\n" strbuf_append end
        dup strbuf_str ewrite_buf strbuf_free
    end
end

#count-text [*, n | one:str] -> [* | s:str]
# `1 run`, `3 runs`.
word count-text let n one:str in n int>str " " str_cat one str_cat n 1 != if "s" str_cat end end end

#names-kept [*] -> [* | l]
# The names in the reason: they do not get shorter.
word names-kept
    strlist_new g_chain @ strlist_extend
    g_reason @ g_reasonn @ str_copy let s:str in
        s.len for i in s.ptr i + u8@ dup is_alnum? over '_' == or over '-' == or over '?' == or swap 127 > or not if s.ptr i + ' ' u8! end end
        s split_ws strlist_extend
    end
end

#other-end [*, reasons, tolds | reason:str] -> [* | s:str]
# How the first run ended that did not fail for this reason.
word other-end
    let l tolds r:str in
        l strlist_len for i in
            l i strlist_get let s:str in
                s r streq not if s.len if s else tolds i 8 * + @ Told.saw.addr kept_text end ret end
            end
        end
        ""
    end
end

#set-reason [* | text:str] -> [*]
# How the whole program fails; ends when it does not, or not each time.
word set-reason
    let t:str in
        t first-look let l tolds in
            l strlist_len 0 0 let n failed first in
                n 1 - for i in n 2 - i - let k in l k strlist_get nip if k first! end end end
                l first strlist_get nip 0 == if n 1 - first! end
                l first strlist_get let r:str in
                    n for i in l i strlist_get let s:str in s.len s r streq and if 1 failed+! end end end
                    r "not run" contains? if
                        "this system does not keep a cut program from changing your files (a user namespace with its own mounts is refused: see `sysctl kernel.apparmor_restrict_unprivileged_userns`, or the container's settings), so it runs no program and no code of compile time.  --unsafe runs them anyway, in a folder of their own" fail
                    end
                    failed 0 == if
                        "it does not fail so: " tolds @ Told.saw.addr kept_text str_cat
                        n 5 == g_tries @ 1 == and if " (looked at 5 times; --tries N when it fails only now and then)" str_cat end fail
                    end
                    failed n < g_tries @ 1 == and if
                        "it fails so in " failed int>str str_cat " of " str_cat n int>str str_cat " runs only: --tries " str_cat
                        failed n tries-for int>str str_cat " asks each text so often" str_cat
                        l tolds r other-end let o:str in o.len if " (else: " str_cat o str_cat ")" str_cat end end fail
                    end
                    r str_copy g_reasonn! g_reason!
                    g_ask @ ASK_ERROR == if tolds first 8 * + @ Told.chain.addr kept_text nip 0 != g_made! strlist_new g_chain!
                    elif g_ask @ ASK_DIFFERS == if tolds first 8 * + @ Told.chain.addr kept_text nip if 1 g_unsound! end strlist_new g_chain!
                    else
                        # (only of the runs that failed)
                        0 n for i in l i strlist_get nip if tolds over 8 * + tolds i 8 * + @ ! 1 + end end
                        tolds swap words-in-all g_chain!
                    end
                    tolds @ Told.codes.addr kept_text split_ws g_codes!
                    g_tries @ 1 > if "l2 reduce: it fails in " failed int>str str_cat " of " str_cat n int>str str_cat " runs" str_cat eputs end
                end
            end
            l strlist_free
        end
    end
end

word main
    options set-compiler _ll_set_root
    g_file @ g_filen @ realpath if "there is no file " g_file @ g_filen @ str_cat fail end g_filen! g_file!
    g_file @ g_filen @ path_dir g_dirn! g_dir! g_file @ g_filen @ path_base g_namen! g_name!
    g_out_filen @ if g_out_file @ g_out_filen @ realpath 0 == if g_file @ g_filen @ streq else 2drop 0 end if "-o names FILE itself, which is not changed" wrong end end
    g_file @ g_filen @ file_read not if "cannot read " g_file @ g_filen @ str_cat fail end
    let t:str in
        "l2-reduce-" scratch_dir if "cannot make a temporary folder" fail end g_basen! g_base!
        g_file @ g_filen @ t &still-fails? quot rd_new g_r!
        g_r @ let r:Reducer in
            SIGINT on-stop.cb signal_handle ignore SIGTERM on-stop.cb signal_handle ignore SIGHUP on-stop.cb signal_handle ignore
            g_unsafe @ not if boxed? g_boxed! end
            2 as Fd isatty g_tty!
            Told.size shared g_told!
            g_file @ g_filen @ t rd_size g_size!
            g_limit @ let given in
                given not if 20 g_limit! end
                t set-reason
                given not if g_told @ Told.ms@ 250 / 1 + 2 max g_limit! end
            end
            "l2 reduce: " g_reason @ g_reasonn @ str_cat g_chain @ strlist_len if " in " str_cat g_chain @ 0 strlist_get str_cat end eputs
            g_jobs @ r.jobs! g_pull @ r.pull! g_ask @ ASK_HANGS == r.loops! names-kept r.keep! &progress quot r.shown!
            monotonic_ns let start in
                g_time @ if start g_time @ 1000000000 * + r.until! end
                r rd_run
                g_tty @ g_verbose @ not and if "\r\x1b[K" ewrite_buf end
                g_out_filen @ if
                    g_out_file @ g_out_filen @ r.text@ file_write 0 < if "cannot write " g_out_file @ g_out_filen @ str_cat fail end
                else r.text@ write_buf end
                "l2 reduce: " g_size @ "token" count-text str_cat " down to " str_cat r.text@ rd_tokens int>str str_cat " in " str_cat
                r.runs@ "run" count-text str_cat ", " str_cat monotonic_ns start - 1000000000 / "second" count-text str_cat
                r.stop@ if " (interrupted: it may get smaller)" str_cat elif r.until@ if monotonic_ns r.until@ > if " (--time is over: it may get smaller)" str_cat end end eputs
            end
        end
    end
    cleanup
    0
end
