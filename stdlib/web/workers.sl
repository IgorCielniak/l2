# web/workers - web/server.sl in several processes, and new ones without a
# lost request
#
#   word main
#       http_server_new let s:HttpServer in
#           s "0.0.0.0" 80 &answer http_listen
#           "www" http_run_as               # when started as root (optional)
#           s 0 http_run_workers            # one process a core, until SIGTERM
#       end
#   end
#
# The process that is started opens the addresses, gives root's rights up when
# http_run_as says so, and starts the workers: the same program, run again,
# whose http_run_workers serves.  So `main` runs in each of them: what it does
# before (open a database, read a file) each worker does for itself.  This one
# only watches them.
#
#   SIGTERM, SIGINT   the end: answers under way are finished first; a second
#                     one cuts them
#   SIGHUP            new workers.  They run the program's file as it is now,
#                     so this is also how a new version or a new certificate
#                     starts.  The old ones go when all of the new ones serve;
#                     when a new one does not start, the old ones stay.
#
# The addresses stay open all the time, and a connection that nobody has taken
# yet waits for the next worker: no request is lost by a SIGHUP.  A worker that
# crashes takes its own connections with it and is started again.
#
# Workers share nothing: what one keeps in memory the others do not see.  What
# one says with http_tell (web/server.sl) all of them are told.

import ../stdlib.sl
import ../core/linux.sl
import ../errno.sl
import ../except.sl
import ../lang/quot.sl
import ../str.sl
import ../strbuf.sl
import ../dyn_arr.sl
import ../math.sl
import ../hma.sl
import ../time.sl
import ../async.sl
import ../taskgroup.sl
import ../process.sl
import ../signalfd.sl
import ../users.sl
import ../secret.sl
import server.sl
import ../lang/short_circuit.sl

[*] -> [* | name:str]
inline word __hw_env "L2_HTTP_WORKER" end

struct __Worker
    field pid Pid
    field ready Fd              # a byte comes when it serves; -1 once that is known
    field line Fd               # what it tells the others, and they it; -1: closed
    field passes Fd             # where the one after it sends what is for this one
    field slot i64              # which of the listeners' own sockets it has, from 0
    field round i64             # which start it belongs to
    field began i64             # monotonic ms
    field serves bool
    field going bool            # it was told to end
end

struct __Master
    field server HttpServer*
    field count i64
    field workers List(__Worker)
    field path str              # the program's file
    field round i64
    field file Fd               # what the processes of this round share (__hw_shared); -1: nothing
    field shared ptr
    field stopping bool
    field renewing bool         # a SIGHUP is being done
    field again bool            # another one came meanwhile
    field code i64              # the exit code
end

global __hw_master:__Master
global __hw_user
global __hw_user_len
global __hw_ready:Fd
global __hw_own_ready:ptr( -> )  # the program's HttpServer.ready
global __hw_line:Fd

[*] -> [* | m:__Master]
inline word __hw __hw_master@ end

# The user the workers and this process run as, once the addresses are open.
# Nothing happens when the program was not started as root.
[* | name:str] -> [*]
word http_run_as __hw_user_len! __hw_user! end

[*] -> [* | ms:int]
word __hw_now monotonic_ns 1000000 / end

# The file this program was started from, by its name: it may be another file
# by the time a worker is started.
[*] -> [* | path:str]
word __hw_program
    4096 halloc let buf in
        "/proc/self/exe\0" drop buf 4096 syscall.readlink 0 max buf swap
    end
end

# How many processors this process may use.
[*] -> [* | n:int]
word __hw_cpus
    128 blk_alloc0 let m in
        defer m 128 blk_free end
        m 128 memzero
        0 128 m syscall.sched_getaffinity 0 <= if 1 ret end
        0 16 for i in m i 8 * + @ popcount + end
        1 max
    end
end

# "http: " and a line on stderr.
[*, what:str, pid:int | why:str] -> [*]
word __hw_say
    let what:str pid why:str in
        128 strbuf_new let sb in
            defer sb strbuf_free end
            sb "http: " strbuf_append what strbuf_append
            pid if ' ' strbuf_append_char pid strbuf_append_int end
            why.len if ": " strbuf_append why strbuf_append end
            '\n' strbuf_append_char strbuf_str ewrite_buf
        end
    end
end

# ---------------------------------------------------------------------------
#  In a worker
# ---------------------------------------------------------------------------

# http_tell's text, to the one that watches.  It waits while that one is behind.
[*, text:ptr | n:int] -> [*]
word __hw_tell
    let text n in __hw_line@ text n async_write_all ignore end
end

# Hears what the other workers say.
[*] -> [*]
word __hw_hear
    HTTP_TELL_MOST halloc let buf in
        defer buf hfree end
        begin
            __hw_line@ buf HTTP_TELL_MOST async_read ignore let n in
                n 0 <= if break end
                http_server HttpServer.told@ let told in told if buf n told call end end
            end
        again
    end
end

# Tells the process that started this one that requests are taken.
[*] -> [*]
word __hw_tell_ready
    q( __hw_hear ) task_start
    1 let one in __hw_ready@ &one 1 syscall.write drop end
    __hw_ready@ close ignore
    __hw_own_ready@ let own in own if own call end end
end

# The next number of a text "12 13 ...", and what is behind it.
[* | text:str] -> [*, rest:str | n:int]
word __hw_number ' ' str_cut drop 2swap parse_int drop end

const __HW_TICKETS 80

# What the processes of a round share: a file in memory with HttpServer's tickets, board and
# numbers; so large is it.
[* | count:int] -> [* | size:int]
word __hw_shared_size 8 _HTTP_NUMBERS + * __HW_TICKETS + end
[*, file:Fd | count:int] -> [* | p:int]
word __hw_shared let file:Fd count in 0 as ptr count __hw_shared_size 3 MAP_SHARED file 0 syscall.mmap as int end end

# Takes the one that was handed over: "FILE SLOT COUNT".
[*, s:HttpServer | said:str] -> [*]
word __hw_take_shared
    let s:HttpServer said:str in
        said __hw_number as Fd let file:Fd in
            __hw_number s.slot! __hw_number s.board_n! 2drop
            # (the one that watches may be an older program, that shares less)
            file 0 2 syscall.lseek s.board_n@ __hw_shared_size < if file close ignore ret end
            file s.board_n@ __hw_shared let p in
                p 0 > if p as ptr s.tickets!  p __HW_TICKETS + as ptr s.board!  s.board@ s.slot@ 8 * + 0 !
                    s.board@ s.board_n@ 8 * + s.numbers!
                    s.counts@ if s.numbers@ s.slot@ _HTTP_NUMBERS * + s.counts@ call end
                end
            end
            file close ignore
        end
    end
end

# Serves on the sockets that were handed over: "PARENT READY LINE PASSED ELDER SOCKET... kSHARED"
# (an older program that watches says nothing of the last).
[*, s:HttpServer | said:str] -> [* | exit_code:int]
word __hw_work
    let s:HttpServer said:str in
        said 'k' cut_char let file:str in said! file.len if s file __hw_take_shared end end
        said rtrim said!
        said __hw_number drop said!
        said __hw_number as Fd __hw_ready! said!
        said __hw_number as Fd __hw_line! said!
        said __hw_number as Fd s.passed! said!
        said __hw_number as Fd s.elder! said!
        &__hw_tell s.tell!
        s.listeners@ let l:HttpListener in
            while l do
                # (the new program has more addresses than the one that watches)
                said.len 0 == if
                    "a new address needs a whole restart" 0 "" __hw_say 1 ret
                end
                said __hw_number as Fd l.socket! said!
                l.next@ l!
            end
        end
        # (it goes when the one that watches is gone: PR_SET_PDEATHSIG)
        1 SIGTERM 0 0 0 syscall.prctl drop
        s.ready@ __hw_own_ready! &__hw_tell_ready s.ready!
        s http_run
    end
end

# ---------------------------------------------------------------------------
#  In the process that watches
# ---------------------------------------------------------------------------

# A descriptor that a program started from here gets too.
[* | fd:Fd] -> [*]
word __hw_hand_over F_SETFD 0 syscall.fcntl drop end

# The new process becomes a worker.
[*, m:__Master, slot:int, ready:Fd, line:Fd, passed:Fd | elder:Fd] -> [*]
word __hw_become
    let m:__Master slot ready:Fd line:Fd passed:Fd elder:Fd in
        # (a group of its own: Ctrl-C is for the one that watches, which tells)
        0 0 syscall.setpgid drop
        SIGTERM sig_unblock ignore SIGINT sig_unblock ignore SIGHUP sig_unblock ignore SIGCHLD sig_unblock ignore
        64 strbuf_new getppid as int strbuf_append_int
        ' ' strbuf_append_char ready as int strbuf_append_int ' ' strbuf_append_char line as int strbuf_append_int
        ' ' strbuf_append_char passed as int strbuf_append_int ' ' strbuf_append_char elder as int strbuf_append_int
        let said in
            ready __hw_hand_over line __hw_hand_over passed __hw_hand_over
            elder 0 >= if elder __hw_hand_over end
            m.server@ HttpServer.listeners@ let l:HttpListener in
                while l do
                    l.sockets@ if l.sockets@ slot 8 * + @ as Fd else l.socket@ end let socket:Fd in
                        socket __hw_hand_over
                        said ' ' strbuf_append_char socket as int strbuf_append_int drop
                    end
                    l.next@ l!
                end
            end
            m.file@ 0 >= if
                m.file@ __hw_hand_over
                said " k" strbuf_append m.file@ as int strbuf_append_int ' ' strbuf_append_char slot strbuf_append_int
                ' ' strbuf_append_char m.count@ strbuf_append_int drop
            end
            m.path@ cmd_new
            argc 1 - for i in i 1 + arg cmd_arg end
            __hw_env said strbuf_str cmd_env
            cmd_exec let err in
                "cannot start" 0 err strerror __hw_say
            end
        end
        127 exit
    end
end
noreturn

# What the worker says is said to the others, until it ends.
[* | w:__Worker] -> [*]
word __hw_pass_on
    HTTP_TELL_MOST halloc __hw let w:__Worker buf m:__Master in
        w.line@ let line:Fd in
            defer buf hfree line close ignore end
            begin
                line buf HTTP_TELL_MOST async_read ignore let n in
                    n 0 <= if break end
                    0 let i in
                        while i m.workers@ da_len < do
                            m.workers@ i da_get let o:__Worker in
                                # (one that has ended does not take it)
                                o w != o.line@ 0 >= and if o.line@ buf n async_write_all ignore end
                            end
                            1 i+!
                        end
                    end
                end
            again
            # (its record is freed when it is taken off the list)
            m.workers@ da_len for i in m.workers@ i da_get w == if -1 as Fd w.line! end end
        end
    end
end

# The first slot that no worker of this round has.
[* | m:__Master] -> [* | slot:int]
word __hw_free_slot
    0 let m:__Master slot in
        begin
            0 m.workers@ da_len for i in
                m.workers@ i da_get let w:__Worker in w.slot@ slot == w.round@ m.round@ == and w.going@ not and or end
            end
            not if slot ret end
            1 slot+!
        again
    end
end

# Where what is for the worker that had the slot before is sent to, -1: there is none.
[*, m:__Master | slot:int] -> [* | to:Fd]
word __hw_elder
    -1 as Fd let m:__Master slot to:Fd in
        m.workers@ da_len for i in m.workers@ i da_get let w:__Worker in w.slot@ slot == if w.passes@ to! end end end
        to
    end
end

# Starts a worker: its record, or 0 when there can be none.
[* | m:__Master] -> [* | w:__Worker]
word __hw_start
    dup __hw_free_slot 2dup __hw_elder 0 0 0 let m:__Master slot elder:Fd fds pair mail in
        &fds O_CLOEXEC syscall.pipe2 0 < if 0 ret end
        &fds u32@ as Fd &fds 4 + u32@ as Fd let from:Fd to:Fd in
            # (messages, each read whole)
            AF_UNIX SOCK_SEQPACKET SOCK_CLOEXEC bor SOCK_NONBLOCK bor 0 &pair syscall.socketpair 0 < if
                from close ignore to close ignore 0 ret
            end
            AF_UNIX SOCK_DGRAM SOCK_CLOEXEC bor SOCK_NONBLOCK bor 0 &mail syscall.socketpair 0 < if
                from close ignore to close ignore
                &pair u32@ as Fd close ignore &pair 4 + u32@ as Fd close ignore 0 ret
            end
            &pair u32@ as Fd &pair 4 + u32@ as Fd &mail u32@ as Fd &mail 4 + u32@ as Fd let line:Fd its:Fd passes:Fd passed:Fd in
                fork let pid:Pid err in
                    err 0 == pid 0 == and if m slot to its passed elder __hw_become end
                    to close ignore its close ignore passed close ignore
                    err if from close ignore line close ignore passes close ignore 0 ret end
                    from set_nonblocking drop
                    __Worker.size halloc as __Worker let w:__Worker in
                        w __Worker.size memzero
                        pid w.pid!  from w.ready!  line w.line!  m.round@ w.round!  __hw_now w.began!
                        passes w.passes!  slot w.slot!
                        m.workers@ w da_push m.workers!
                        q( w | w __hw_pass_on ) task_start
                        w
                    end
                end
            end
        end
    end
end

# Waits until the worker serves: 0 when it ended before that.
[* | w:__Worker] -> [* | serves:bool]
word __hw_wait_ready
    0 let w:__Worker byte in
        w.ready@ &byte 1 async_read ignore 1 == let ok in
            w.ready@ close ignore
            -1 as Fd w.ready!
            ok w.serves!
            ok
        end
    end
end

# Tells the worker to end, once.
[* | w:__Worker] -> [*]
word __hw_dismiss
    let w:__Worker in
        w.going@ not if 1 w.going! w.pid@ SIGTERM kill ignore end
    end
end

# How many workers are there to stay.
[*] -> [* | n:int]
word __hw_staying
    0 __hw __Master.workers@ let all in
        all da_len for i in all i da_get __Worker.going@ not + end
    end
end

# Starts workers in the place of those that are missing.  When one ended right
# after it was started, the next is not started at once: the reason may last.  So it is when
# none can be started, for want of memory, processes or descriptors: that is said once.
[* | wait_ms:int] -> [*]
word __hw_replace
    __hw 0 let wait_ms m:__Master said in
        wait_ms async_sleep_ms
        # (while new ones are being started, __hw_renew does this at its end)
        while m.stopping@ m.renewing@ or not and-if __hw_staying m.count@ < end do
            m __hw_start let w:__Worker in
                w 0 == said not and if 1 said! "no worker can be started now" 0 "it is tried again each second" __hw_say end
                w and-if w __hw_wait_ready end not if 1000 async_sleep_ms end
            end
        end
    end
end

# Whether all is over: told to stop, and the last worker gone.
[*] -> [*]
word __hw_over?
    __hw let m:__Master in
        m.stopping@ m.workers@ da_len 0 == and if task_group_current task_group_cancel end
    end
end

# A worker has ended.
[*, w:__Worker | status:int] -> [*]
word __hw_ended
    __hw let w:__Worker status m:__Master in
        w.going@ m.stopping@ or not if
            "worker" w.pid@ as int status wifsignaled if status wtermsig signal_name else "it ended" end __hw_say
            # (one that never served is __hw_renew's or the start's affair)
            w.serves@ if
                __hw_now w.began@ - 1000 < if 1000 else 0 end let ms in
                    q( ms | ms __hw_replace ) task_start
                end
            end
        end
    end
end

# Takes the ended workers off the list.
[*] -> [*]
word __hw_reap
    __hw let m:__Master in
        begin
            -1 as Pid WNOHANG waitpid ignore let pid status in
                pid 0 <= if break end
                -1 m.workers@ da_len for i in
                    m.workers@ i da_get __Worker.pid@ pid == if drop i end
                end
                let at in
                    at 0 >= if
                        m.workers@ at da_remove nip let w:__Worker in
                            w.passes@ close ignore
                            # (it has no share of what comes)
                            m.file@ 0 >= w.round@ m.round@ == and if m.shared@ __HW_TICKETS + w.slot@ 8 * + -1 ! end
                            w status __hw_ended
                            # (its task may still wait for its byte)
                            w.ready@ 0 < if w hfree end
                        end
                    end
                end
            end
        again
        __hw_over?
    end
end

# A new round shares something new.
[* | m:__Master] -> [*]
word __hw_share
    let m:__Master in
        m.count@ __hw_shared_size let size in
            m.file@ 0 >= if m.shared@ size syscall.munmap drop m.file@ close ignore end
            -1 as Fd m.file!
            "l2-web\0" drop 1 syscall.memfd_create let file in      # (MFD_CLOEXEC)
                file 0 < if ret end
                file size syscall.ftruncate drop
                file as Fd m.count@ __hw_shared let p in
                    p 0 < if file as Fd close ignore ret end
                    p as ptr __HW_TICKETS secret_bytes
                    m.count@ for i in p as ptr __HW_TICKETS + i 8 * + -1 ! end
                    p as ptr m.shared!  file as Fd m.file!
                end
            end
        end
    end
end

# Starts `count` workers, one after the other: 0 as soon as one does not serve.
[*] -> [* | ok:bool]
word __hw_start_all
    __hw let m:__Master in
        m __hw_share
        m.count@ for
            m.stopping@ if 0 ret end
            m __hw_start let w:__Worker in
                w 0 == if 0 ret end
                w __hw_wait_ready not if 0 ret end
            end
        end
        1
    end
end

# SIGHUP: new workers, then the old ones go.
[*] -> [*]
word __hw_renew
    __hw let m:__Master in
        m.renewing@ if 1 m.again! ret end
        1 m.renewing!
        begin
            0 m.again!
            m.round@ 1 + m.round!
            __hw_start_all let ok in
                m.stopping@ if ret end
                # (what clients have just been told over UDP only the old ones know: http3.sl)
                ok m.server@ HttpServer.http3@ 0 != and if 300 async_sleep_ms m.stopping@ if ret end end
                ok not if "the new program does not start, the old one goes on" 0 "" __hw_say end
                m.workers@ da_len for i in
                    m.workers@ i da_get let w:__Worker in
                        w.round@ m.round@ == ok != if w __hw_dismiss
                        elif ok not if w.passes@ "n" MSG_NOSIGNAL 0 0 syscall.sendto drop end
                    end
                end
            end
            m.again@ not if break end
        again
        0 m.renewing!
        0 __hw_replace
    end
end

# SIGTERM or SIGINT.
[*] -> [*]
word __hw_stop
    __hw let m:__Master in
        1 m.stopping!
        m.workers@ da_len for i in m.workers@ i da_get __Worker.pid@ SIGTERM kill ignore end
        __hw_over?
    end
end

# Calls the word for each of the signals that comes.
[*, fd:Fd | what:ptr( -> )] -> [*]
word __hw_on
    let fd:Fd what in
        defer fd close ignore end
        begin
            fd await_readable
            while fd signalfd_read ignore do what call end
        again
    end
end

# The first start: the end when it fails.
[*] -> [*]
word __hw_begin
    __hw_start_all not if
        __hw let m:__Master in
            m.stopping@ not if 1 m.code! __hw_stop end
        end
    end
end

# What is not over TCP needs a socket for each worker: the kernel always gives the packets
# of a client to the same one.  They are all open before the first comes, and as long as
# this process, as another number of them would send clients to others.  0: one cannot be
# opened.
[*, l:HttpListener | count:int] -> [* | ok:bool]
word __hw_own_sockets
    let l:HttpListener count in
        l.transport@ let t:HttpTransport in t and-if t.listen@ end not if 1 ret end end
        count 8 * halloc l.sockets!
        l.socket@ let first:Fd in
            l.sockets@ first !
            1 count range i in
                -1 as Fd l.socket!
                l _http_listener_open_or_say not if 0 ret end
                l.sockets@ i 8 * + l.socket@ !
            end
            first l.socket!
        end
        1
    end
end

# Watches the workers until they have ended: the exit code.
[*, s:HttpServer | count:int] -> [* | exit_code:int]
word __hw_watch
    __Master.size halloc as __Master let s:HttpServer count m:__Master in
        m __Master.size memzero
        m __hw_master!
        s m.server!  count m.count!  -1 as Fd m.file!
        8 da_new as List(__Worker) m.workers!
        __hw_program m.path!
        s.listeners@ let l:HttpListener in
            while l do
                l _http_listener_open_or_say not if 1 ret end
                l count __hw_own_sockets not if 1 ret end
                l.next@ l!
            end
        end
        __hw_user @ if
            syscall.geteuid 0 == if
                __hw_user @ as ptr __hw_user_len @ become_user let err in
                    err if "cannot become the user" 0 err strerror __hw_say 1 ret end
                end
            end
        end
        # (what it says may have nobody to read it)
        SIGPIPE signal_ignore ignore
        SIGCHLD signalfd_new SIGHUP signalfd_new SIGTERM signalfd_new SIGINT signalfd_new
        let ended:Fd no_ended hup:Fd no_hup term:Fd no_term interrupt:Fd no_interrupt in
            # (without one of them no worker would be started again, or nothing end this)
            no_ended no_hup or no_term or no_interrupt or if
                "cannot wait for a signal" 0
                no_ended if no_ended elif no_hup if no_hup elif no_term if no_term else no_interrupt end strerror __hw_say
                no_ended not if ended close ignore SIGCHLD sig_unblock ignore end
                no_hup not if hup close ignore SIGHUP sig_unblock ignore end
                no_term not if term close ignore SIGTERM sig_unblock ignore end
                no_interrupt not if interrupt close ignore SIGINT sig_unblock ignore end
                1 ret
            end
            task-group
                q( ended | ended &__hw_reap __hw_on ) task_start
                q( hup | hup &__hw_hup __hw_on ) task_start
                q( term | term &__hw_stop __hw_on ) task_start
                q( interrupt | interrupt &__hw_stop __hw_on ) task_start
                q( __hw_begin ) task_start
            end
        end
        m.code@
    end
end

# (a SIGHUP is done in a task of its own: signals are heard meanwhile)
[*] -> [*]
word __hw_hup q( __hw_renew ) task_start end

# Serves in `count` processes (0: one a processor) until SIGTERM or SIGINT: the
# exit code, 1 when an address cannot be opened, the signals not be waited for, or no worker
# starts.
[*, s:HttpServer | count:int] -> [* | exit_code:int]
word http_run_workers
    let s:HttpServer count in
ifdef L2_WEB_DEBUG
        # (what changes is given to one process)
        s http_run ret
endif
        # (a program that a worker starts has the variable too, but is no child
        # of the one that watches)
        __hw_env getenv let said:str known in
            known and-if said __hw_number nip nip getppid as int == end if s said __hw_work ret end
        end
        s count 0 <= if __hw_cpus else count end __hw_watch
    end
end
