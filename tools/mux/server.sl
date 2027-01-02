# tools/mux/server - the server of `l2 mux`, which keeps the shells when a terminal
# goes away, and what a program says to it
#
# The server is a process of its own without a terminal.  It listens on a Unix
# socket in a directory that only its user can read (mux_socket_dir), and
# takes nothing from anyone else (SO_PEERCRED).  A client connects, says what
# it is and gives a command; its terminal goes along as a descriptor.  When
# the command is to show a session, the server reads and draws the terminal
# itself from then on, and the client waits: for its terminal's signals, which
# it tells the server of, and for the end.  So either sees to the terminal
# when the other one dies.
#
# A message: the length of what follows the header (u32), its kind (u16), the
# protocol's version (u16), all little-endian.  The header stays as it is in
# every version; a server that gets another version than its own answers with
# VERSION and closes.  Texts end with a 0.
#
#   client -> server
#     RUN      TERM, COLORTERM, the directory, the terminal's name, the pane it
#              is in, the number of the command's words, the words, and the
#              environment (NAME=value) to the end; the terminal as SCM_RIGHTS
#     RESIZE   the terminal has another size
#     WAKE     the client goes on after SUSPEND
#     LEAVE    the client is to end: give the terminal back
#   server -> client
#     OUT      text for its stdout
#     ERR      text for its stderr
#     EXIT     one byte: the exit status; the client ends
#     ATTACHED the terminal is the server's now
#     DETACHED the terminal is as it was; a text to print, then the end
#     SUSPEND  the terminal is as it was: stop, and say WAKE afterwards
#     VERSION  the server's version and process id, as text: `1 4711`

import stdlib.sl
import core/linux.sl
import str.sl
import strbuf.sl
import dyn_arr.sl
import hma.sl
import core/io.sl
import fs.sl
import fmt.sl
import net.sl
import time.sl
import termios.sl
import process.sl
import evloop.sl
import except.sl
import fault.sl
import model.sl
import draw.sl
import commands.sl
import loop.sl
import scripts.sl

const MUX_PROTOCOL 1
const MUX_FRAME_MAX 4194304     # a message that is longer is not read

enum MuxSays
    run resize wake leave
    out err exit attached detached suspend version
end

const __FULL_NS 100000000       # without a descriptor for a client, until the next try
const __FD_ROOM 24              # a control message with one descriptor
const __SIGWINCH 28

# ---------------------------------------------------------------------------
#  The socket's place
# ---------------------------------------------------------------------------

# $L2MUX_TMPDIR/l2mux-UID, or in /tmp (a new string): made when it is not
# there.  An error (else "") when it is not this user's own directory, or
# others may do anything in it.
[*] -> [*, dir:str | error:str]
word mux_socket_dir
    syscall.geteuid let uid in
        "L2MUX_TMPDIR" getenv let base:str given in
            given base.len 0 > and not if "/tmp" base! end
            uid "l2mux-%d" sprintf let name:str in
                base name path_join name str_free
            end
        end let dir:str in
            # (mkdir does not follow a link that someone else put there, and lstat tells)
            dir 448 mkdir_mode ignore
            144 halloc let st in
                dir "\0" str_cat drop let z in
                    z st syscall.lstat z hfree
                    0 != if "cannot be made"
                    elif st 24 + u32@ 61440 band 16384 != if "is not a directory"
                    elif st 28 + u32@ uid != if "belongs to someone else"
                    elif st 24 + u32@ 63 band if "can be used by others (chmod 700 it)"
                    else "" end
                end
                st hfree
            end let why:str in
                dir why
            end
        end
    end
end

# Whether the other end is this user, or root.
[* | fd:Fd] -> [* | bool]
word mux_peer_ok?
    let fd in
        24 halloc let buf in
            buf 24 memzero buf 16 + 12 u32!
            fd 1 17 buf buf 16 + syscall.getsockopt 0 == buf 4 + u32@ dup syscall.geteuid == swap 0 == or and
            buf hfree
        end
    end
end

# ---------------------------------------------------------------------------
#  Messages
# ---------------------------------------------------------------------------

[*, sb:ptr, kind:MuxSays | s:str] -> [* | sb:ptr]
word mux_append_frame
    let sb kind s:str in
        8 halloc let head in
            head s.len u32! head 4 + kind as int u16! head 6 + MUX_PROTOCOL u16!
            sb head 8 strbuf_append s strbuf_append
            head hfree
        end
    end
end

# Bytes, and with them a descriptor (-1: none): how many were sent.
[*, sock:Fd, s:str | fd:Fd] -> [* | n:int]
word mux_send_fd
    let sock s:str fd in
        128 halloc let b in
            b 128 memzero
            # an iovec at 0, the control message at 16, the msghdr at 40
            b s.ptr ! b 8 + s.len !
            b 56 + b ! b 64 + 1 !
            fd 0 >= if
                b 16 + 20 ! b 24 + 1 u32! b 28 + 1 u32! b 32 + fd u32!
                b 72 + b 16 + ! b 80 + __FD_ROOM !
            end
            sock b 40 + 0x4000 syscall.sendmsg                      # MSG_NOSIGNAL
            b hfree
        end
    end
end

# Bytes and the descriptor that came with them, or -1.
[*, sock:Fd, buf:ptr | len:int] -> [*, n:int | fd:Fd]
word mux_recv_fd
    let sock buf len in
        192 halloc let b in
            b 192 memzero
            b buf ! b 8 + len !
            b 128 + b ! b 136 + 1 !
            # (room for four: more than one is no client of ours, and they are closed)
            b 144 + b 16 + ! b 152 + 40 !
            sock b 112 + 0x40000000 syscall.recvmsg let n in        # MSG_CMSG_CLOEXEC
                -1 let fd in
                    n 0 > b 152 + @ 20 >= and if
                        b 24 + u32@ 1 == b 28 + u32@ 1 == and if
                            b 16 + @ 16 - 4 / 6 min for i in
                                b 32 + i 4 * + i32@ let one in
                                    fd 0 < if one fd! else one as Fd close ignore end
                                end
                            end
                        end
                    end
                    b hfree
                    n fd as Fd
                end
            end
        end
    end
end

# ---------------------------------------------------------------------------
#  The server
# ---------------------------------------------------------------------------

struct MuxServer
    field m Mux*
    field listen Fd
    field path str
    field node i64              # the socket's inode: whether it is still this server's
    field links List(MuxLink)   # MuxLinks
    field watch ptr
    field full_to i64           # no descriptor was left for a client: nobody is taken until then
    field settled bool          # the scripts have been read, or take too long
    field met bool              # someone was here: without sessions it ends
end

struct MuxLink
    field sv MuxServer*
    field fd Fd
    field watch ptr
    field in ptr                # strbufs
    field out ptr
    field sent i64
    field full bool
    field tty Fd                # what came along, until a client takes it
    field c MuxClient*          # shows a session
    field over bool             # closed when `out` is gone
    field gone bool             # the other end is
    field asleep bool
    field wait MuxWait*         # an answer that comes later
    field waits bool            # its command waits for the server's settings
    field later str
end

[*, l:MuxLink, kind:MuxSays | s:str] -> [*]
word __link_say let l:MuxLink kind s:str in l.out@ kind s mux_append_frame l.out! end end

# The client's exit status, and the end.
[*, l:MuxLink | code:int] -> [*]
word __link_exit
    let l:MuxLink code in
        8 halloc let b in b code u8! l MuxSays.exit b 1 __link_say b hfree end
        1 l.over!
    end
end

[* | l:MuxLink] -> [*]
word __link_flush
    let l:MuxLink in
        begin
            l.out@ strbuf_len l.sent@ - let left in
                left 0 == l.gone@ or if l.out@ strbuf_reset drop 0 l.sent! break end
                l.fd@ l.out@ strbuf_data l.sent@ + left 0x4000 0 0 syscall.sendto let n in
                    n EINTR neg == if continue end
                    n EAGAIN neg == if break end
                    n 0 <= if 1 l.gone! continue end
                    n l.sent+!
                end
            end
        again
        l.out@ strbuf_len 0 != let full in
            full l.full@ != if
                full l.full!
                l.watch@ full if EPOLLIN EPOLLOUT bor else EPOLLIN end ev_events
            end
        end
    end
end

[* | l:MuxLink] -> [*]
word __link_free
    let l:MuxLink in
        l.watch@ ev_cancel l.fd@ close ignore
        l.wait@ if 0 as ptr l.wait@ MuxWait.data! end
        l.tty@ 0 >= if l.tty@ close ignore end
        l.in@ strbuf_free l.out@ strbuf_free l MuxLink.later.addr "" mux_reset_str l.later@ str_free
        l.sv@ let sv:MuxServer in sv.links@ dup l da_find da_remove drop sv.links! end
        l hfree
    end
end

# The text up to the 0, and what follows.
[* | s:str] -> [*, word:str | rest:str]
word __cstr
    let s:str in
        s 0 index_of_byte let at in
            at 0 < if s s.ptr s.len + 0 else s.ptr at s.ptr at + 1 + s.len at - 1 - end
        end
    end
end

# The answer that the shell waits for.
[* | w:MuxWait] -> [*]
word __link_answered
    let w:MuxWait in
        w.data@ as MuxLink let l:MuxLink in
            l 0 == if ret end
            0 as MuxWait l.wait!
            w.out@ strbuf_len if l w.failed@ if MuxSays.err else MuxSays.out end w.out@ strbuf_str __link_say end
            l w.failed@ __link_exit
            l __link_flush
        end
    end
end

# RUN: the command, its answer, and whether the terminal stays.
[*, l:MuxLink | s:str] -> [*]
word __link_run
    let l:MuxLink s:str in
        l.sv@ MuxServer.m@ let m:Mux in
            s __cstr s! let term:str in s __cstr s! let more:str in s __cstr s! let cwd:str in
            s __cstr s! let tty:str in s __cstr s! let pane:str in s __cstr s! let count:str in
                m 0 as MuxClient mux_call_new let k:MuxCall in
                    1 k.shell! cwd k.cwd! l.tty@ 0 >= k.tty!
                    l.tty@ 0 >= if l.tty@ term_size let rows cols in rows if rows k.rows! cols k.cols! end end end
                    256 strbuf_new let line in
                        count parse_int drop 0 max for
                            s.len 0 == if break end
                            s __cstr s! let one:str in
                                one ";" streq if line ";" strbuf_append line!
                                else one mux_quoted let q:str in line q strbuf_append ' ' strbuf_append_char line! q str_free end end
                            end
                        end
                        line strbuf_len 0 == if line "new-session" strbuf_append line! end
                        s k.env!
                        pane "%" starts_with? if
                            pane.ptr 1 + pane.len 1 - parse_int if m swap mux_pane_id let p:MuxPane in p if k p mux_call_from end end else drop end
                        end
                        k line strbuf_str mux_run_in
                        line strbuf_free
                    end
                    k.wait@ if
                        k.wait@ let w:MuxWait in
                            # (one that shows a session now sees it there)
                            k.attach@ k.failed@ not and if 0 w.done! else l w.data! &__link_answered w.done! w l.wait! end
                        end
                    elif k.out@ strbuf_len if l k.failed@ if MuxSays.err else MuxSays.out end k.out@ strbuf_str __link_say end
                    k.attach@ k.failed@ not and m.sessions@ k.attach@ da_find 0 >= and if
                        m 24 80 term more mux_term_colors tty mux_client_new let c_:MuxClient in
                            c_ l.tty@ mux_tty_open if
                                c_ l.c!
                                l MuxSays.attached "" __link_say
                                k.attach@ s mux_session_env
                                c_ k.attach@ mux_show
                                c_ mux_tty_on
                            else
                                c_ mux_client_free
                                l MuxSays.err "cannot use the terminal\n" __link_say l 1 __link_exit
                            end
                        end
                    elif k.wait@ 0 == if
                        l k.failed@ __link_exit
                    end
                    k.wait@ if l.c@ if k.wait@ l.c@ MuxClient.id@ MuxWait.client! end k.wait@ k.out@ strbuf_str k.failed@ mux_wait_end end
                    k mux_call_free
                end
            end end end end end end
        end
        l.tty@ 0 >= if l.tty@ close ignore -1 as Fd l.tty! end
    end
end

[*, l:MuxLink, kind:int, version:int | s:str] -> [*]
word __link_frame
    let l:MuxLink kind version s:str in
        version MUX_PROTOCOL != if
            MUX_PROTOCOL syscall.getpid "%d %d" sprintf let t:str in l MuxSays.version t __link_say t str_free end
            1 l.over! ret
        end
        l.c@ let c_:MuxClient in
            kind as MuxSays match
                [MuxSays.run] => c_ 0 == if
                    # (what the settings say is to count for the first session)
                    l.sv@ let sv:MuxServer in sv.settled@ sv.m@ mux_scripts_busy? not or let now in
                        now if l s __link_run else l MuxLink.later.addr s mux_reset_str 1 l.waits! end
                    end end
                end
                [MuxSays.resize] => c_ if l.asleep@ not if c_ mux_tty_size end end
                [MuxSays.wake] => c_ l.asleep@ and if 0 l.asleep! c_ mux_tty_size c_ mux_tty_on end
                [MuxSays.leave] => c_ if c_ "ended by a signal" mux_client_leave end
                [_] => 1 l.over!
            end
        end
    end
end

[* | l:MuxLink] -> [*]
word __link_read
    let l:MuxLink in
        l.sv@ MuxServer.m@ let m:Mux in
            l.fd@ m.buf@ MUX_READ mux_recv_fd let n fd in
                n EINTR neg == n EAGAIN neg == or if ret end
                n 0 <= if 1 l.gone! ret end
                fd 0 >= if l.tty@ 0 >= if fd close ignore else fd l.tty! end end
                l.in@ m.buf@ n strbuf_append l.in!
            end
        end
        begin
            l.in@ strbuf_str let s:str in
                s.len 8 < l.over@ or if break end
                s.ptr u32@ s.ptr 4 + u16@ s.ptr 6 + u16@ let len kind version in
                    len MUX_FRAME_MAX > if 1 l.gone! break end
                    s.len 8 len + < if break end
                    s.ptr 8 + len str_copy let body:str in
                        l kind version body __link_frame
                        body str_free
                    end
                    l.in@ strbuf_str let t:str in
                        t.ptr 8 + len + t.len 8 - len - str_copy let rest:str in l.in@ strbuf_reset rest strbuf_append l.in! rest str_free end
                    end
                end
            end
        again
    end
end

[*, events:int | l:MuxLink] -> [*]
word __link_event
    let ev l:MuxLink in
        l.sv@ MuxServer.m@ monotonic_ns Mux.now!
        ev EPOLLOUT band if l __link_flush end
        ev EPOLLOUT bnot band if l __link_read end
    end
end

[* | sv:MuxServer] -> [*]
word __accept
    let sv:MuxServer in
        sv.listen@ 0 0 O_NONBLOCK O_CLOEXEC bor syscall.accept4 let fd in
            fd EAGAIN neg == fd EINTR neg == fd ECONNABORTED neg == or or if ret end
            # (who waits goes on waiting, and would be told of each round)
            fd 0 < if sv.watch@ 0 ev_events monotonic_ns __FULL_NS + sv.full_to! ret end
            1 sv.met!
            fd as Fd mux_peer_ok? not if fd as Fd close ignore ret end
            MuxLink.size halloc dup MuxLink.size memzero as MuxLink let l:MuxLink in
                sv l.sv! fd as Fd l.fd! -1 as Fd l.tty!
                256 strbuf_new l.in! 256 strbuf_new l.out!
                sv.m@ Mux.loop@ fd as Fd EPOLLIN q( l | l as MuxLink __link_event ) ev_on_fd ignore l.watch!
                sv.links@ l da_push sv.links!
            end
        end
    end
end

[* | sv:MuxServer] -> [*]
word __sv_listens
    let sv:MuxServer in
        sv.m@ Mux.loop@ sv.listen@ EPOLLIN q( sv | drop sv as MuxServer __accept ) ev_on_fd ignore sv.watch!
        sv.path@ __node sv.node!
    end
end

# 0 when it is not there.
[* | path:str] -> [* | inode:int]
word __node
    "\0" str_cat drop let z in
        144 halloc let st in z st syscall.stat 0 == if st 8 + @ else 0 end st hfree end
        z hfree
    end
end

# SIGUSR1: the socket made anew, after something had cleaned it away.
[* | sv:MuxServer] -> [*]
word __again
    let sv:MuxServer in
        sv.path@ __node sv.node@ == if ret end
        sv.path@ mux_listen let fd err in
            err if ret end
            sv.watch@ ev_cancel sv.listen@ close ignore
            fd sv.listen! sv __sv_listens
        end
    end
end

# A socket there that only its user can use, in place of an old one.
[* | path:str] -> [*, fd:Fd | err:Err]
word mux_listen
    let path:str in
        path unlink ignore
        127 syscall.umask let was in path 128 unix_listen was syscall.umask drop end
    end
end

# Those that are to leave, and what they are told.
[* | sv:MuxServer] -> [*]
word __clients_go
    let sv:MuxServer in
        sv.links@ da_len let n in
            while n 0 > do
                -1 n+!
                sv.links@ n da_get let l:MuxLink in
                    l.c@ let c_:MuxClient in
                        c_ if
                            l.gone@ if c_ "lost" mux_client_leave end
                            c_.left@ nip if
                                c_ mux_tty_off
                                64 strbuf_new "[" strbuf_append c_.left@ strbuf_append
                                c_.s@ c_.left@ "detached" streq and if " (from session " strbuf_append c_.s@ MuxSession.name@ strbuf_append ")" strbuf_append end
                                "]\n" strbuf_append let sb in l MuxSays.detached sb strbuf_str __link_say sb strbuf_free end
                                c_ mux_client_free 0 as MuxClient l.c! 1 l.over!
                                # (the others may have more room now)
                                sv.m@ mux_fit_all
                            elif c_.sleep@ if
                                0 c_.sleep!
                                1 l.asleep! c_ mux_tty_pause l MuxSays.suspend "" __link_say
                            end
                        end
                    end
                    l __link_flush
                    l.gone@ l.over@ l.out@ strbuf_len 0 == and or if l __link_free end
                end
            end
        end
    end
end

const __IDLE_NS 10000000000     # so long a server without a session waits for one
const __SETTLE_NS 2000000000    # the first session waits so long for the scripts
const __GOING_NS 2000000000     # and one that is told to end for the last to read that
const __GONE_S 15

# The commands that waited for the settings.
[* | sv:MuxServer] -> [*]
word __settle
    let sv:MuxServer in
        1 sv.settled!
        sv.m@ mux_scripts_busy? if sv.m@ "the scripts are not ready yet: they are read while the shells run" mux_tell end
        sv.links@ da_len for i in
            sv.links@ i da_get let l:MuxLink in
                l.waits@ if 0 l.waits! l l.later@ __link_run l __link_flush end
            end
        end
    end
end

# The server, until its last session ends or it is told to.  config: the file
# of its settings, needed: it has to be there.
[*, path:str, listen:Fd, config:str | needed:bool] -> [*]
word mux_serve
    let path:str fd config:str needed in
        ev_new ?fail "no event loop" let loop in
            loop mux_new let m:Mux in
                m mux_commands
                m Mux.socket.addr path mux_reset_str
                m mux_scripts_on
                config.len if m config needed mux_settings end
                MuxServer.size halloc dup MuxServer.size memzero as MuxServer let sv:MuxServer in
                    m sv.m! fd sv.listen! path str_copy sv.path! 8 da_new sv.links!
                    fd F_SETFL O_RDWR O_NONBLOCK bor syscall.fcntl drop
                    sv __sv_listens
                    # (blocked, not ignored: the programs in the panes start with a clean mask)
                    # (HUP INT QUIT PIPE TSTP TTIN TTOU)
                    1 2 3 13 20 21 22 7 for let sig in loop sig q( drop ) ev_signal ignore drop end end
                    loop SIGTERM q( m | drop m 1 Mux.stop! ) ev_signal ignore drop
                    loop SIGUSR1 q( sv | drop sv as MuxServer __again ) ev_signal ignore drop
                    # (somebody who is connected and says nothing, or does not read
                    # what he is told, does not keep a server that has nothing to do)
                    monotonic_ns 0 let started since in
                        begin
                            m mux_turn let wait in
                                m.stop@ if m.clients@ da_len for i in m.clients@ i da_get as MuxClient "server exited" mux_client_leave end end
                                sv.settled@ not if
                                    m mux_scripts_busy? not m.now@ started - __SETTLE_NS > or if sv __settle 0 wait!
                                    else wait 0 < if 50 else wait 50 min end wait! end
                                end
                                sv __clients_go
                                m.stop@ sv.links@ da_len 0 == and if break end
                                m.sessions@ da_len sv.links@ da_len or 0 == if sv.met@ m.now@ started - __IDLE_NS > or if break end end
                                m.stop@ m.sessions@ da_len 0 == or if
                                    since 0 == if m.now@ since! end
                                    m.now@ since - m.stop@ if __GOING_NS else __IDLE_NS end > if break end
                                    wait 0 < if 500 else wait 500 min end wait!
                                else 0 since! end
                                sv.full_to@ if
                                    m.now@ sv.full_to@ >= if 0 sv.full_to! sv.watch@ EPOLLIN ev_events
                                    else wait 0 < if 100 else wait 100 min end wait! end
                                end
                                loop wait ev_run_once ignore drop
                            end
                        again
                    end
                    # (in any case it is gone then, whatever it waits for)
                    __GONE_S syscall.alarm drop
                    # (a new one can start from here on)
                    path __node sv.node@ == if path unlink ignore end
                    sv.watch@ ev_cancel sv.listen@ close ignore
                    while sv.links@ da_len do
                        sv.links@ 0 da_get let l:MuxLink in l.c@ if l.c@ mux_client_free end l __link_free end
                    end
                    m mux_scripts_off
                    m mux_end
                    sv.path@ str_free sv.links@ da_free sv hfree
                end
                m mux_free_commands m mux_free
            end
            loop ev_free
        end
    end
end

# A fault: said in the file that stderr is, then the end it is.
[* | sig:int] -> [*]
word __mux_crashed
    let sig in
        "the server ended by signal " ewrite_buf sig int>str ewrite_buf
        fault_stack let s:str in s.len if " (no room on the " ewrite_buf s ewrite_buf ")" ewrite_buf end end "" eputs
        sig signal_default ignore sig raise ignore
    end
end
callback void __mux_crashed(int sig)

# In the new process: a session of its own, nothing open but the socket, what
# a crash says in a file beside it.
[*, path:str, listen:Fd, config:str | needed:bool] -> [*]
word __become_server
    let path:str fd config:str needed in
        syscall.setsid drop
        "/dev/null" O_RDWR 0 open_file if drop -1 as Fd end let null in
            null 0 syscall.dup2 drop null 1 syscall.dup2 drop
        end
        path ".log" str_cat let log:str in
            log O_WRONLY O_CREAT bor O_TRUNC bor 384 open_file if drop 1 as Fd end 2 syscall.dup2 drop
            log str_free
        end
        fd 3 syscall.dup2 drop
        4 0x7fffffff 0 syscall.close_range drop
        3 F_SETFD 1 syscall.fcntl drop
        "/" chdir ignore
        stack_guard ignore
        4 7 8 11 4 for __mux_crashed.cb signal_handle_fault ignore end                 # ILL BUS FPE SEGV
        path 3 as Fd config needed mux_serve
    end
end

# ---------------------------------------------------------------------------
#  The client
# ---------------------------------------------------------------------------

# A connection to the server there, which is started when there is none and it
# is asked for.  Two that start one at once: the lock lets the first do it,
# the second then finds it.
[*, path:str, start:bool, config:str | needed:bool] -> [*, fd:Fd | err:Err]
word mux_connect
    let path:str start config:str needed in
        path unix_connect let fd err in
            err 0 == start not or if fd err ret end
            err ENOENT neg == err ECONNREFUSED neg == or not if fd err ret end
        end
        path ".lock" str_cat let lock:str in
            lock O_RDWR O_CREAT bor O_CLOEXEC bor 384 open_file lock str_free
        end let held failed in
            failed if held failed ret end
            while held 2 syscall.flock EINTR neg == do end
            path unix_connect let fd err in
                err ENOENT neg == err ECONNREFUSED neg == or if
                    path mux_listen let sock no in
                        no if held close ignore sock no ret end
                        fork let pid no in
                            no 0 == pid 0 == and if path sock config needed __become_server 0 exit end
                            sock close ignore
                            no if held close ignore no fail-ret end
                        end
                    end
                    path unix_connect err! fd!
                end
                held close ignore
                fd err
            end
        end
    end
end

[*, sb:ptr | s:str] -> [* | sb:ptr]
inline word __put strbuf_append 0 strbuf_append_char end

# Of the terminal at stdin (a new string).
[*] -> [* | name:str]
word __tty_name
    512 halloc let b in
        "/proc/self/fd/0\0" drop b 512 syscall.readlink 0 max let n in b n str_copy end
        b hfree
    end
end

# RUN's texts, of this process.
[* | words:ptr] -> [* | sb:ptr]
word __run_text
    let words in
        4096 strbuf_new
        "TERM" getenv drop __put "COLORTERM" getenv drop __put
        getcwd let cwd:str in cwd __put cwd str_free end
        __tty_name let tty:str in tty __put tty str_free end
        "L2MUX_PANE" getenv drop __put
        words strlist_len strbuf_append_int 0 strbuf_append_char
        words strlist_len for i in words i strlist_get __put end
        envp let e in
            while e @ do
                # (a huge one is left out, not the message lost)
                e @ dup strlen dup 262144 < if __put else 2drop end
                8 e+!
            end
        end
    end
end

struct MuxSelf
    field sock Fd
    field loop ptr
    field in ptr
    field code i64              # the exit status, -1: goes on
    field attached bool
    field was i64 8             # the terminal's settings
end

[*, me:MuxSelf | kind:MuxSays] -> [*]
word __self_say
    let me:MuxSelf kind in
        16 strbuf_new kind "" mux_append_frame let sb in me.sock@ sb strbuf_str -1 as Fd mux_send_fd drop sb strbuf_free end
    end
end

[*, me:MuxSelf, kind:int, version:int | s:str] -> [*]
word __self_frame
    let me:MuxSelf kind version s:str in
        kind as MuxSays match
            [MuxSays.out] => s write_buf
            [MuxSays.err] => "l2 mux: " ewrite_buf s ewrite_buf
            [MuxSays.exit] => s.len if s.ptr u8@ else 1 end me.code!
            [MuxSays.attached] =>
                1 me.attached!
                # signals are for the server from now on
                __SIGWINCH MuxSays.resize SIGCONT MuxSays.wake SIGTERM MuxSays.leave SIGINT MuxSays.leave 4 for
                    let sig say in me.loop@ sig q( me say | drop me as MuxSelf say as MuxSays __self_say ) ev_signal ignore drop end
                end
                # (it may have changed while nobody listened)
                me MuxSays.resize __self_say
            [MuxSays.detached] => 0 me.attached! s write_buf 0 me.code!
            [MuxSays.suspend] => 0 SIGSTOP kill ignore
            [MuxSays.version] =>
                s ' ' str_cut drop let v:str pid:str in
                    MUX_PROTOCOL v "l2 mux: the server speaks version %s of the protocol, this program version %d:\nuse the program that started it, or end it and all in it with `kill " sprintf ewrite_buf
                    pid ewrite_buf "`" eputs
                end
                1 me.code!
            [_] => 0 drop
        end
    end
end

[* | me:MuxSelf] -> [*]
word __self_read
    let me:MuxSelf in
        65536 halloc let buf in
            me.sock@ buf 65536 syscall.read let n in
                n 0 > if me.in@ buf n strbuf_append me.in!
                elif n EINTR neg != if
                    # it is gone without a word
                    me.attached@ if
                        MUX_TERM_END write_buf
                        0 21506 me MuxSelf.was.addr syscall.ioctl drop
                    end
                    me.attached@ if 3 else 2 end me.code!
                end
            end
            buf hfree
        end
        0 let at in
            begin
                me.in@ strbuf_data at + me.in@ strbuf_len at - let s:str in
                    s.len 8 < if break end
                    s.ptr u32@ let len in
                        s.len len 8 + < if break end
                        me s.ptr 4 + u16@ s.ptr 6 + u16@ s.ptr 8 + len __self_frame
                        len 8 + at+!
                    end
                end
            again
            at if me.in@ strbuf_data at + me.in@ strbuf_len at - str_copy let rest:str in me.in@ strbuf_reset rest strbuf_append me.in! rest str_free end end
        end
    end
end

# Gives the server a command and does what it says until the end: the exit
# status, 2 when it was gone before it said anything, 3 when it was lost
# while it had the terminal.
[*, sock:Fd | words:ptr] -> [* | code:int]
word mux_ask_server
    let sock words in
        MuxSelf.size halloc dup MuxSelf.size memzero as MuxSelf let me:MuxSelf in
            sock me.sock! ev_new ?fail "no event loop" me.loop! 256 strbuf_new me.in! -1 me.code!
            0 21505 me MuxSelf.was.addr syscall.ioctl let tty in
                words __run_text let text in
                    text strbuf_len 8 + strbuf_new MuxSays.run text strbuf_str mux_append_frame text strbuf_free
                end let frame in
                    sock frame strbuf_str tty 0 == if 0 else -1 end as Fd mux_send_fd let n in
                        n 0 > if n frame strbuf_len < if sock frame strbuf_data n + frame strbuf_len n - sock_send_all ignore end end
                    end
                    frame strbuf_free
                end
            end
            me.loop@ sock EPOLLIN q( me | drop me as MuxSelf __self_read ) ev_on_fd ignore drop
            while me.code@ 0 < do me.loop@ -1 ev_run_once ignore drop end
            me.code@
            me.loop@ ev_free me.in@ strbuf_free me hfree
        end
    end
end
