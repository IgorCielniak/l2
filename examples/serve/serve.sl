# serve - the files of a directory over HTTP
#
#   l2s -O3 examples/serve/serve.sl -o serve
#   ./serve                        # this directory, at http://127.0.0.1:8000/
#   ./serve -p 9000 ~/Videos       # another one, on another port
#   ./serve -b 0.0.0.0 dist        # for the whole network, not only this machine
#   ./serve --help
#
# What it does: a page for each directory (or its index.html), content
# types, parts of files (so a video can be sought and a download resumed),
# 304 for what the browser has already, an access log, and at /_status what
# the server is doing, at /_metrics the same for Prometheus (both for this
# machine only).  Ctrl-C lets the transfers end, a second one cuts them.
#
# How it does it: one thread; each connection is a task of async.sl, code
# that reads as if it waited for its client while the others run.  A file
# goes out with sendfile(2), so it is never in the program's memory, however
# large it is.  A `keeper` task closes the connections whose time is up.
#
# The program in four files:
#   request.sl   reads what a request says (its path, range, dates)
#   files.sl     opens files so that none outside the directory can be
#   pages.sl     the HTML
#   serve.sl     the connections, the answers and the command line

import stdlib.sl
import linux.sl
import errno.sl
import gvars.sl
import enum.sl
import net.sl
import async.sl
import http.sl
import http_async.sl
import signalfd.sl
import quot.sl
import process.sl
import argparse.sl
import term.sl
import metrics.sl
import metrics_http.sl
import tz.sl
import ./request.sl
import ./files.sl
import ./pages.sl

kind Socket Fd

# ---------------------------------------------------------------------------
#  The server and its connections
# ---------------------------------------------------------------------------

struct Limits
    field head i64              # bytes of a request's first lines
    field connections i64       # at once; one more is told to come back
    field read_ms i64           # for the whole request to arrive
    field idle_ms i64           # for the client to take the next bytes
end

const HEAD_LIMIT 16384
const READ_LIMIT_MS 10000

enum Phase reading answering closing end

struct Conn
    field next Conn*            # the list of the open ones
    field socket Socket
    field phase Phase
    field deadline i64          # when the keeper ends it (monotonic ms)
    field late flag             # it did
    field began i64             # when the request was there (monotonic ns)
    field request ptr           # http.sl's
    field method Method
    field status Status
    field file File             # what is being sent, -1 for none
    field size i64              # the answer's bytes, and those sent
    field sent i64
    field here flag             # the client is on this machine
    field peer u8 64            # its address and port, as text
    field peer_len i64
end

struct Server
    field limits Limits
    field root File
    field hidden flag
    field quiet flag
    field colour flag
    field listener Socket
    field interrupt File        # readable when SIGINT has come, and SIGTERM
    field terminate File
    field stopping flag
    field conns Conn*
    field open i64
    field began i64             # monotonic ns
    field answers Counter       # by their status
    field sent Counter          # bytes
    field took Histogram        # from a request's last line to its answer's end
end

# (one server: its record is made by main and lives as long as it runs)
global the_server

#server [*] -> [* | s:Server]
inline word server the_server @ as Server end

#now_ms [*] -> [* | ms:int]
word now_ms monotonic_ns 1000000 / end

#allow [*, c:Conn | ms] -> [*]
# Gives the connection that long from now.
word allow now_ms + Conn.deadline! end

#conn_new [* | s:Socket] -> [* | c:Conn]
# The record of a new connection, on the server's list.
word conn_new
    Conn.size halloc
    let s:Socket c:Conn in
        c Conn.size memzero
        s c.socket!
        -1 as File c.file!
        server Server.limits.head@ http_request_new c.request!
        c server Server.limits.read_ms@ allow
        SOCKADDR_SIZE halloc
        let address in
            defer address hfree end
            address SOCKADDR_SIZE memzero
            s address sock_peer 0 >= if
                address c.peer.addr sockaddr_format nip c.peer_len!
                address loopback? c.here!
            end
        end
        server Server.conns@ c.next!
        server c Server.conns!
        server Server.open.addr 1 +!
        c
    end
end

#loopback? [* | sockaddr] -> [* | flag]
# 127.0.0.0/8 or ::1, or the former in an IPv6 socket's form.
word loopback?
    let address in
        address sockaddr_family AF_INET == if address sockaddr_ip4 24 shr 127 == ret end
        address sockaddr_ip6
        let ip in
            ip @ 0 != if 0 ret end
            ip 8 + be32@ ip 12 + be32@
            let high low in
                high 0 == low 1 == and high 0xffff == low 24 shr 127 == and or
            end
        end
    end
end

#each_conn [* | q] -> [*]
# Calls the quotation [* | c:Conn] -> [*] with each open connection.
word each_conn
    server Server.conns@
    let q c:Conn in
        while c 0 != do
            c c.next@ c! q qcall
        end
    end
end

#conn_free [* | c:Conn] -> [*]
# Closes what the connection has open and takes it off the list.
word conn_free
    let c:Conn in
        # (the cell that points at c: the list's head, or a next)
        server Server.conns.addr
        while dup @ c != do @ Conn.next.addr end
        c.next@ !
        server Server.open.addr -1 +!
        c.file@ 0 >= if c.file@ close ignore end
        c.socket@ sock_close
        c.request@ http_request_free
        c hfree
    end
end

# ---------------------------------------------------------------------------
#  Sending
# ---------------------------------------------------------------------------

const TEXT_PIECE 16384
const FILE_PIECE 262144

#count_sent [*, c:Conn | n] -> [*]
# n more bytes are out: the client gets time for the next ones.
word count_sent
    let c:Conn n in
        c.sent.addr n +!
        server Server.sent@ n counter_add
        c server Server.limits.idle_ms@ allow
    end
end

#send_text [*, c:Conn, text:str] -> [* | ok:flag]
# A text made here, in pieces: each one that is taken buys time for the next.
word send_text
    let c:Conn text:str in
        while text.len 0 > do
            text.len TEXT_PIECE min
            let n in
                c.socket@ text.ptr n async_write_all n != if 0 ret end
                c n count_sent
                text n - swap n + swap text!
            end
        end
        1
    end
end

#send_file [*, c:Conn, first:int | count:int] -> [* | ok:flag]
# A part of the connection's file, from the system's memory to the socket:
# none of it passes through the program's.
word send_file
    let c:Conn start count in
        # (a let name is its value, a with name the cell it is in, which is
        # what sendfile wants: it moves `first` on by itself)
        start with first in
            while count 0 > do
                c.socket@ c.file@ first count FILE_PIECE min syscall.sendfile
                dup EAGAIN neg == if
                    drop c.socket@ await_writable
                elif dup EINTR neg == if
                    drop
                elif dup 0 <= if
                    # (an error; or the file has become shorter than was said)
                    drop 0 ret
                else
                    count over - count!
                    c swap count_sent
                    yield
                end
            end
        end
        1
    end
end

# ---------------------------------------------------------------------------
#  Answers
# ---------------------------------------------------------------------------

# The bytes of a file an answer has.
struct Part
    field first i64
    field count i64
    field size i64              # the whole file's
    field modified i64          # Unix time
    field whole flag
end

# What a request comes to: decide makes one, send_reply sends it.  (type is
# one of content_type's texts, which end with a NUL.)
variant Reply
    case refuse status:Status
    case moved to:ptr                   # a string buffer: the address
    case page text:ptr type:ptr         # another: the HTML, or plain text
    case file part:Part type:ptr        # the file is Conn.file
    case unchanged part:Part type:ptr
    case no_range size:int
end

#reply_room [*] -> [* | ptr]
# Room for any Reply, in the request's arena.
word reply_room arena_current Reply.size arena_alloc end

#head_new [*, c:Conn, s:Status, type:str | size:int] -> [* | sb]
# The first lines of an answer of that many bytes, as a string buffer; the
# caller adds lines of its own and gives it to send_head.
word head_new
    let c:Conn s:Status type:str size in
        s c.status!
        size c.size!
        1024 strbuf_new s status_line type size http_response_head
        "X-Content-Type-Options: nosniff\r\n" strbuf_append
    end
end

#append_header [*, sb, name:str, value:str] -> [* | sb]
word append_header
    let name:str value:str in
        name strbuf_append ": " strbuf_append value strbuf_append "\r\n" strbuf_append
    end
end

#send_head [*, c:Conn | sb] -> [* | more:flag]
# Sends the lines and frees them.  0 when nothing is to be sent after them:
# the client is gone, asked with HEAD, or has the file already.
word send_head
    let c:Conn sb in
        defer sb strbuf_free end
        c.method@ Method.head == c.status@ Status.not_modified == or if 0 c.size! end
        sb "\r\n" strbuf_append strbuf_str
        let text:str in
            c.socket@ text async_write_all text.len == c.size@ 0 > and
        end
    end
end

#append_validity [*, sb | modified:int] -> [* | sb]
# When a file last changed, and that a browser is to ask before it shows
# the copy it has.
word append_validity
    let modified in
        "Accept-Ranges" "bytes" append_header
        "Cache-Control" "no-cache" append_header
        "Last-Modified: " strbuf_append modified append_http_date "\r\n" strbuf_append
    end
end

#append_content_range [*, sb | part:Part] -> [* | sb]
# Which bytes of the file these are.
word append_content_range
    let part:Part in
        "Content-Range: bytes " strbuf_append part.first@ strbuf_append_int
        '-' strbuf_append_char part.first@ part.count@ + 1 - strbuf_append_int
        '/' strbuf_append_char part.size@ strbuf_append_int "\r\n" strbuf_append
    end
end

#send_refusal [*, c:Conn | s:Status] -> [*]
# An answer that is only its status, as a line of text.
word send_refusal
    let c:Conn s:Status in
        s status_line
        let line:str in
            c s "text/plain; charset=utf-8" line.len 1 + head_new
            s Status.not_allowed == if "Allow" "GET, HEAD" append_header end
            s Status.busy == if "Retry-After" "5" append_header end
            c swap send_head if
                c line send_text if c "\n" send_text drop end
            end
        end
    end
end

#send_reply [*, c:Conn | r:Reply] -> [*]
# Sends the answer.  A client that goes away in the middle is no error:
# Conn.sent and Conn.size tell the log.
word send_reply
    let c:Conn reply:Reply in
        reply match
            [Reply.refuse status] => c status send_refusal
            [Reply.moved to] =>
                c Status.moved "text/plain" 0 head_new
                "Location" to strbuf_str append_header
                c swap send_head drop
            [Reply.page text type] =>
                c Status.ok type dup strlen text strbuf_len head_new
                "Cache-Control" "no-store" append_header
                c swap send_head if c text strbuf_str send_text drop end
            [Reply.file part type] =>
                c part.whole@ if Status.ok else Status.partial end
                type dup strlen part.count@ head_new
                part.modified@ append_validity
                part.whole@ not if part append_content_range end
                c swap send_head if c part.first@ part.count@ send_file drop end
            [Reply.unchanged part type] =>
                # (the first lines the file would have, and no file)
                c Status.not_modified type dup strlen part.size@ head_new
                part.modified@ append_validity
                c swap send_head drop
            [Reply.no_range size] =>
                c Status.bad_range "text/plain" 0 head_new
                "Content-Range: bytes */" strbuf_append size strbuf_append_int "\r\n" strbuf_append
                c swap send_head drop
        end
    end
end

# ---------------------------------------------------------------------------
#  From a request to its answer
# ---------------------------------------------------------------------------

# These words run in the request's arena-scope: what they make there is gone
# with it, on every way out, and nobody frees it.  mem is that arena as an
# allocator, for string buffers.

#html_type [*] -> [*, type:str]
word html_type "text/html; charset=utf-8" end

#refuse [* | s:Status] -> [* | r:Reply]
word refuse reply_room Reply.refuse.at end

#header [*, c:Conn, name:str] -> [* | value:str]
# A line of the request, "" when it has none of that name.
word header
    let c:Conn name:str in c.request@ name http_header drop end
end

#asked_folder? [* | c:Conn] -> [* | flag]
# The path of the request ends as a directory's does.
word asked_folder? Conn.request@ http_path "/" ends_with? end

#reply_file [*, c:Conn, st:Stat, name:str] -> [* | r:Reply]
# The connection's file, a part of it, or word that it has not changed.
word reply_file
    arena_current Part.size arena_alloc
    let c:Conn st:Stat name:str part:Part in
        st.modified.sec@ st.size@
        let modified size in
            modified part.modified!
            size part.size!
            1 part.whole!
            0 part.first!
            size part.count!
            c "If-Modified-Since" header read_http_date modified >= if
                part name content_type drop reply_room Reply.unchanged.at ret
            end
            # (a download that goes on wants the rest of the same file: the
            # date it had then comes with it)
            c "If-Range" header
            let same:str in
                same.len 0 > if same read_http_date modified != else 0 end
                c.method@ Method.head == or if "" else c "Range" header end
            end
            size read_range match
                [Extent.outside] => 2drop size reply_room Reply.no_range.at ret
                [Extent.part] =>
                    part.count!
                    part.first!
                    0 part.whole!
                [Extent.whole] => 2drop
            end
            part name content_type drop reply_room Reply.file.at
        end
    end
end

#reply_moved [*, c:Conn, mem, path:str] -> [* | r:Reply]
# A directory asked for without the slash at its end, which the addresses
# on its page are relative to.  The new address is made from the path as it
# was understood, so `//elsewhere.org/..` cannot become another site's.
word reply_moved
    let c:Conn mem path:str in
        256 mem strbuf_new_in
        '/' strbuf_append_char path append_url '/' strbuf_append_char
        c.request@ http_query
        let query:str in
            query.len 0 > if '?' strbuf_append_char query strbuf_append end
        end
        reply_room Reply.moved.at
    end
end

#reply_index [*, c:Conn, mem, path:str] -> [*, r:Reply | found:flag]
# The directory's index.html, when it has one.
word reply_index
    let c:Conn mem path:str in
        256 mem strbuf_new_in path strbuf_append "/index.html" strbuf_append strbuf_str
        arena_current Stat.size arena_alloc
        let name:str st:Stat in
            server Server.root@ name READ_ONLY open_beneath
            dup 0 < if drop 0 0 ret end
            let index in
                index st syscall.fstat 0 == if st regular? else 0 end
                not if index close ignore 0 0 ret end
                c.file@ close ignore
                index as File c.file!
                c st name reply_file 1
            end
        end
    end
end

#reply_listing [*, c:Conn, mem, path:str] -> [* | r:Reply]
# The page of the directory that is open as the connection's file.
word reply_listing
    let c:Conn mem path:str in
        # (its descriptor's name: the directory that was opened, whatever has
        # its old name by now)
        64 mem strbuf_new_in "/proc/self/fd/" strbuf_append c.file@ as int strbuf_append_int strbuf_str
        listdir
        dup 0 < if open_error_status refuse ret end
        arena_current Listing.size arena_alloc
        let names l:Listing in
            defer names dl_free end
            server Server.root@ l.root!
            c.file@ l.folder!
            path.ptr l.path!
            path.len l.path_len!
            names l.names!
            server Server.hidden@ l.hidden!
            4096 mem strbuf_new_in l listing_page html_type drop reply_room Reply.page.at
        end
    end
end

#reply_path [*, c:Conn, mem, path:str] -> [* | r:Reply]
# The answer for a path under the served directory.
word reply_path
    arena_current Stat.size arena_alloc
    let c:Conn mem path:str st:Stat in
        server Server.root@ path READ_ONLY open_beneath
        dup 0 < if open_error_status refuse ret end
        # (from here on it is closed with the connection)
        as File c.file!
        c.file@ st syscall.fstat 0 < if Status.broken refuse ret end
        st folder? if
            c asked_folder? not if c mem path reply_moved ret end
            c mem path reply_index if ret end drop
            c mem path reply_listing ret
        end
        # (a pipe, a socket, a device: not to be read by anyone who asks)
        st regular? not if Status.forbidden refuse ret end
        c asked_folder? if Status.not_found refuse ret end
        c st path reply_file
    end
end

#decide [*, c:Conn | mem] -> [* | r:Reply]
word decide
    let c:Conn mem in
        c.request@ http_method method_of c.method!
        c.method@ Method.other == if Status.not_allowed refuse ret end
        c.request@ http_path "/_status" streq if
            c may_see_status? if 4096 mem strbuf_new_in status_page html_type drop reply_room Reply.page.at ret end
        end
        c.request@ http_path "/_metrics" streq if
            c may_see_status? if 4096 mem strbuf_new_in metrics_text metrics_type drop reply_room Reply.page.at ret end
        end
        256 mem strbuf_new_in c.request@ http_path server Server.hidden@ append_file_path
        let path status in
            status Status.ok != if status refuse ret end
            c mem path strbuf_str reply_path
        end
    end
end

#answer [* | c:Conn] -> [*]
word answer
    let c:Conn in
        arena-scope
            arena_current arena_allocator
            let mem in
                defer mem allocator_free end
                c c mem decide send_reply
            end
        end
    end
end

# ---------------------------------------------------------------------------
#  The status page and the log
# ---------------------------------------------------------------------------

#may_see_status? [* | c:Conn] -> [* | flag]
# Only someone at this machine: the page has the others' addresses.  A
# proxy here speaks for someone else, and says so.
word may_see_status?
    let c:Conn in
        c.here@ c "X-Forwarded-For" header nip 0 == and c "Forwarded" header nip 0 == and
    end
end

#append_seconds [*, sb | ns] -> [* | sb]
word append_seconds
    1000000000 / let s in
        s 3600 / strbuf_append_int " h " strbuf_append
        s 60 / 60 % strbuf_append_int " min " strbuf_append
        s 60 % strbuf_append_int " s" strbuf_append
    end
end

#append_conn_row [*, sb | c:Conn] -> [* | sb]
word append_conn_row
    let c:Conn in
        "<tr><td>" strbuf_append c.peer.addr c.peer_len@ append_html
        "</td><td>" strbuf_append c.phase@ Phase.name strbuf_append
        "</td><td>" strbuf_append
        c.phase@ Phase.reading != if c.request@ http_path append_html end
        "</td><td class=n>" strbuf_append c.sent@ append_size
        " of " strbuf_append c.size@ append_size
        "</td></tr>\n" strbuf_append
    end
end

#append_report [* | sb] -> [* | sb]
# The metrics as a person reads them.
word append_report
    4096 strbuf_new chart_new
    let text c:Chart in
        defer text strbuf_free c chart_free end
        # (a browser's characters, whatever this terminal's are)
        0 c.ascii! 0 c.color!
        text c metrics_report strbuf_str append_html
    end
end

#append_status [*, s:Server | sb] -> [* | sb]
word append_status
    let s:Server sb in
        sb "<meta http-equiv=refresh content=2>\n<p>Up " strbuf_append
        monotonic_ns s.began@ - append_seconds
        ".</p>\n<pre>" strbuf_append append_report "</pre>\n" strbuf_append
        "<table>\n<tr><th>Client</th><th>Is</th><th>Path</th><th class=n>Sent</th></tr>\n" strbuf_append
        q( append_conn_row ) each_conn
        "</table>" strbuf_append
    end
end

#status_page [* | sb] -> [* | sb]
word status_page server swap "serve" q( append_status ) append_page end

#status_colour [* | s:Status] -> [* | sgr]
word status_colour
    match
        [200..299] => SGR_GREEN
        [300..399] => SGR_CYAN
        [400..499] => SGR_YELLOW
        [_] => SGR_RED
    end
end

#append_plain [*, sb, text:str] -> [* | sb]
# A client's text for the terminal: only what prints, and not all day.
word append_plain
    let text:str in
        text.len 200 min for i in
            text.ptr i + u8@ dup 33 < over 126 > or if drop '?' end strbuf_append_char
        end
        text.len 200 > if "..." strbuf_append end
    end
end

#count_answer [* | s:Status] -> [*]
word count_answer
    let s in server Server.answers@ "status" s as int int>str counter_with counter_inc end
end

#log_answer [* | c:Conn] -> [*]
# Counts the answer and, unless --quiet, writes a line for it:
# 12:34:56 127.0.0.1:50312 GET /a.txt 200 1.2 kB 0.4 ms
word log_answer
    let c:Conn in
        c.status@ count_answer
        server Server.took@ c.began@ histogram_since
        server Server.quiet@ if ret end
        realtime_ns 1000000000 /
        let now in 256 strbuf_new "%T " now now local_offset strbuf_append_time end
        c.peer.addr c.peer_len@ strbuf_append ' ' strbuf_append_char
        # (a request that was not understood has neither)
        c.request@ http_method append_plain ' ' strbuf_append_char
        c.request@ http_path append_plain ' ' strbuf_append_char
        server Server.colour@ if c.status@ status_colour strbuf_append_sgr end
        c.status@ as int strbuf_append_int
        server Server.colour@ if SGR_RESET strbuf_append_sgr end
        ' ' strbuf_append_char c.sent@ append_size
        c.sent@ c.size@ < if " (cut, of " strbuf_append c.size@ append_size ')' strbuf_append_char end
        ' ' strbuf_append_char
        monotonic_ns c.began@ - 100000 / 1 strbuf_append_fixed " ms\n" strbuf_append
        let sb in
            sb strbuf_str write_buf
            sb strbuf_free
        end
    end
end

# ---------------------------------------------------------------------------
#  The tasks
# ---------------------------------------------------------------------------

#read_request [* | c:Conn] -> [*, s:Status | answer:flag]
# Reads the first lines.  Status.ok: they are there and make sense; answer 0:
# the client went away without asking (browsers open connections early).
word read_request
    let c:Conn in
        c.request@
        let request in
            request c.socket@ http_read_async
            let parsed in
                request http_raw nip 0 == if 0 as Status 0 ret end
                c.late@ if Status.timeout 1 ret end
                request http_headers_done? not if
                    request http_room nip 0 == if Status.head_too_big 1 ret end
                    0 as Status 0 ret
                end
                parsed if Status.ok else Status.bad_request end 1
            end
        end
    end
end

#drain [* | c:Conn] -> [*]
# After a refusal the client may still be sending.  Closing with its bytes
# unread would throw away the answer on its way to it, so they are read,
# for a second.
word drain
    let c:Conn in
        Phase.closing c.phase!
        c.socket@ SHUT_WR sock_shutdown ignore
        c 1000 allow
        while c.socket@ c.request@ http_buf HEAD_LIMIT async_read 0 > do end
    end
end

#client [* | c:Conn] -> [*]
# The task of a connection: one request, one answer.
word client
    let c:Conn in
        defer c conn_free end
        c read_request
        let status:Status wanted in
            wanted not if ret end
            Phase.answering c.phase!
            monotonic_ns c.began!
            c server Server.limits.idle_ms@ allow
            status Status.ok == if c answer else c status send_refusal end
            c log_answer
            c.status@ 400 >= if c drain end
        end
    end
end

#turn_away [* | s:Socket] -> [*]
# One connection too many: a word and goodbye.  (Nothing was sent on it yet,
# so this little fits and does not wait.)
word turn_away
    let s:Socket in
        s Status.busy status_line "text/plain" "" 1 http_respond ignore
        s sock_close
        Status.busy count_answer
    end
end

#acceptor [*] -> [*]
# The task that takes connections, until the keeper shuts the listener.
word acceptor
    begin
        server Server.listener@ async_accept
        server Server.stopping@ if dup 0 >= if close ignore else drop end ret end
        # (out of descriptors: some will be back soon)
        dup 0 < if drop 100 async_sleep_ms continue end
        as Socket
        server Server.open@ server Server.limits.connections@ >= if turn_away continue end
        conn_new sched_current &client rot sched_spawn_arg drop
    again
end

#cut [* | c:Conn] -> [*]
# Ends a connection from outside its task.  Shutting the socket wakes the
# task, whose read or write then fails: it closes everything itself.
word cut Conn.socket@ SHUT_RDWR sock_shutdown ignore end

#stop [*] -> [*]
# Ctrl-C: no new connections, and those with no request yet end.
word stop
    server 1 Server.stopping!
    server Server.listener@ SHUT_RDWR sock_shutdown ignore
    q( dup Conn.phase@ Phase.answering != if cut else drop end ) each_conn
    server Server.open@ 0 > if "ending when the transfers do; Ctrl-C again cuts them" eputs end
end

#cut_late [* | c:Conn] -> [*]
# Ends a connection when its time is up.  One that did not finish its
# request can still be told so: only its reading is shut.
word cut_late
    let c:Conn in
        c.deadline@ now_ms >= if ret end
        c.phase@ Phase.reading == c.late@ not and if
            1 c.late!
            c.socket@ SHUT_RD sock_shutdown ignore
            c 1000 allow
        else
            c cut
        end
    end
end

const TICK_MS 200

#keeper [*] -> [*]
# The task that looks at the clock and the signals, five times a second.
word keeper
    while server Server.stopping@ server Server.open@ 0 == and not do
        server Server.interrupt@ signalfd_read 0 > server Server.terminate@ signalfd_read 0 > or if
            server Server.stopping@ if q( cut ) each_conn else stop end
        end
        q( cut_late ) each_conn
        TICK_MS async_sleep_ms
    end
end

# ---------------------------------------------------------------------------
#  The command line
# ---------------------------------------------------------------------------

#fail [*, what:str, why:str] -> [*]
# Says what went wrong and ends the program.
word fail
    let what:str why:str in
        "serve: " ewrite_buf what ewrite_buf ": " ewrite_buf why eputs
        1 exit
    end
end
noreturn

#checked [*, res:any | what:str] -> [* | res:any]
# The result of a call that must not fail.
word checked
    let res what:str in
        res 0 < if what res strerror fail end
        res
    end
end

#number_option [*, ap, name:str, default, low, high] -> [* | n]
word number_option
    let ap name:str default low high in
        ap name default ap_get_int
        let n valid in
            valid n low >= and n high <= and not if name "a bad number" fail end
            n
        end
    end
end

#listen_on [*, host:str | port] -> [* | s:Socket]
word listen_on
    let host:str port in
        host "localhost" streq if "127.0.0.1" host! end
        SOCKADDR_SIZE halloc
        let address in
            defer address hfree end
            address host port sockaddr_ip! not if host "not an address (such as 0.0.0.0 or ::1)" fail end
            address 4096 tcp_listen_sa host checked as Socket
        end
        dup set_nonblocking "the socket" checked drop
    end
end

#options [* | ap] -> [*, folder:str | host:str]
# The options into the server's record.
word options
    let ap in
        server ap "hidden" ap_flag? Server.hidden!
        server ap "quiet" ap_flag? Server.quiet!
        server 1 term_color? Server.colour!
        server HEAD_LIMIT Server.limits.head!
        server ap "connections" 200 1 10000 number_option Server.limits.connections!
        ap "timeout" 30 1 3600 number_option 1000 *
        let ms in
            server ms Server.limits.idle_ms!
            server ms READ_LIMIT_MS min Server.limits.read_ms!
        end
        ap ap_pos_len 1 > if ap 1 ap_pos "one directory is enough" fail end
        ap ap_pos_len if ap 0 ap_pos else "." end
        ap "bind" "127.0.0.1" ap_get_or
    end
end

#command_line [*] -> [* | ap]
word command_line
    "serve" "Serves the files of a directory over HTTP (DIR: the current one)." ap_new
    "port" 'p' "the port (default 8000; 0: any free one)" ap_option
    "bind" 'b' "the address to listen on (default 127.0.0.1: this machine only)" ap_option
    "hidden" 'a' "serve names that start with a dot too" ap_flag
    "quiet" 'q' "no line for each request" ap_flag
    "connections" 'c' "at once at most (default 200)" ap_option
    "timeout" 't' "seconds a client may keep the server waiting (default 30)" ap_option
end

#announce [*, folder:str, host:str] -> [*]
word announce
    let folder:str host:str in
        256 strbuf_new "serving " strbuf_append folder strbuf_append " at http://" strbuf_append
        host ":" contains? if '[' strbuf_append_char host strbuf_append ']' strbuf_append_char else host strbuf_append end
        ':' strbuf_append_char
        server Server.listener@ sock_local_port strbuf_append_int "/ (Ctrl-C ends)" strbuf_append
        let sb in sb strbuf_str puts sb strbuf_free end
    end
end

#make_metrics [*] -> [*]
word make_metrics
    server "http_answers_total" "Answers sent." counter_new Server.answers!
    server "http_sent_bytes_total" "Bytes sent." counter_new Server.sent!
    server "http_request_seconds" "Time to answer a request." METRIC_NS histogram_new Server.took!
    "http_open_connections" "Clients connected." METRIC_COUNT q( server Server.open@ ) gauge_call
end

#run_server [*] -> [*]
word run_server
    16 sched_new &acceptor sched_spawn &keeper sched_spawn
    sched_run sched_free
    server Server.took@ histogram_count puti " answers, " write_buf
    64 strbuf_new server Server.sent@ counter_value append_size
    let sb in sb strbuf_str write_buf " sent" puts sb strbuf_free end
end

word main
    command_line
    let ap in
        defer ap ap_free end
        ap ap_parse match
            [AP_HELP] => 0 ret
            [AP_ERROR] => 2 ret
        end
        Server.size halloc dup Server.size memzero the_server!
        defer server hfree end
        ap options
        let folder:str host:str in
            server folder O_PATH O_DIRECTORY bor O_CLOEXEC bor 0 open_file folder checked as File Server.root!
            arena-scope
                server Server.root@ "." READ_ONLY open_beneath "openat2 (Linux 5.6 has it)" checked close ignore
            end
            server host ap "port" 8000 0 65535 number_option listen_on Server.listener!
            server SIGINT signalfd_new "SIGINT" checked as File Server.interrupt!
            server SIGTERM signalfd_new "SIGTERM" checked as File Server.terminate!
            # (a client that is gone is an error of a write, not the end of us)
            SIGPIPE sig_block "SIGPIPE" checked drop
            server monotonic_ns Server.began!
            make_metrics
            defer metrics_free end
            folder host announce
            run_server
            server Server.listener@ sock_close
            server Server.interrupt@ close ignore
            server Server.terminate@ close ignore
            server Server.root@ close ignore
        end
    end
    0
end
