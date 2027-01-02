# web/http3 - HTTP/3 for web/server.sl (RFC 9114), over QUIC (OpenSSL 3.5 or newer)
#
#   http_server_new let s:HttpServer in
#       s http2_serve
#       s http3_serve
#       s "0.0.0.0" 443 "cert.pem" "key.pem" &answer https_listen
#
# Every address with TLS is served over UDP too, with the same certificate and handler:
# the port has to be open for UDP.  Clients learn of it from the answers they get over
# TCP (Alt-Svc), and come that way the next time; whose network lets no UDP through
# goes on as before.
#
# Handlers stay as they are: each request is a task of its own, and one that is slow or
# lost on the way holds up none of the others.  A client may use up no more than with
# HTTP/1.1: the fields of HttpServer count for each request, and for a connection, beside
# that, the requests at once, those it gives up faster than they are answered, and what
# waits for it because it does not read.  A new client has to show first that it is
# where it says (QUIC's Retry), so a flood under false addresses keeps no memory.
#
# How it works: one task reads the packets of a socket, another lets OpenSSL work on them
# and sends what comes of it, and wakes the tasks of the connections and the requests,
# which wait for that alone.
#
# In several processes (web/workers.sl) each has a socket of its own for the address, and
# the kernel gives a client's packets always to the same one.  A new process takes the
# socket of the one before it, and sends on what is still for that one.
#
# Pushing is not done, and what a client says about priorities is not looked at.
#
# Tested with h3spec 0.1.15 (2026-12-31, OpenSSL 3.5.10): all cases of HTTP/3 and QPACK.  Of
# those of QUIC 16 fail, all of them below this file, in OpenSSL:
#
# - a handshake that is refused ends without a word, so the client waits until its own time
#   is up: wrong transport parameters (11 cases), no protocol in common (1)
# - transport parameters that are missing are noticed only at the handshake's end (1, which
#   sometimes passes)
# - a packet without frames, HANDSHAKE_DONE from a client, and RETIRE_CONNECTION_ID with a
#   number that was never given are not taken as mistakes (3)
#
# One more, about data sent before the handshake (0-RTT), cannot be run: that is not offered.

import ../stdlib.sl
import ../core/linux.sl
import ../hma.sl
import ../math.sl
import ../lang/enum.sl
import ../errno.sl
import ../arena.sl
import ../str.sl
import ../strbuf.sl
import ../smap.sl
import ../time.sl
import ../net.sl
import ../except.sl
import ../async.sl
import ../lang/quot.sl
import ../taskgroup.sl
import ../tls.sl
import http_head.sl
import server.sl
import server_tls.sl
import http_fields.sl
import hpack.sl
import qpack.sl
import ../lang/short_circuit.sl

extern void* OSSL_QUIC_server_method()
extern void* SSL_new_listener(void* ctx, unsigned long flags)
extern int SSL_listen(void* ssl)
extern int SSL_set_blocking_mode(void* ssl, int blocking)
extern int SSL_set_value_uint(void* ssl, unsigned int class, unsigned int id, unsigned long value)
extern int SSL_get_value_uint(void* ssl, unsigned int class, unsigned int id, void* value)
extern void SSL_set_bio(void* ssl, void* rbio, void* wbio)
extern int SSL_handle_events(void* ssl)
extern int SSL_get_event_timeout(void* ssl, void* tv, void* is_infinite)
extern void* SSL_accept_connection(void* ssl, unsigned long flags)
extern int SSL_is_init_finished(void* ssl)
extern int SSL_set_default_stream_mode(void* ssl, unsigned int mode)
extern int SSL_set_incoming_stream_policy(void* ssl, int policy, unsigned long aec)
extern void* SSL_accept_stream(void* ssl, unsigned long flags)
extern void* SSL_new_stream(void* ssl, unsigned long flags)
extern unsigned long SSL_get_stream_id(void* ssl)
extern int SSL_get_stream_type(void* ssl)
extern int SSL_get_stream_read_state(void* ssl)
extern int SSL_get_stream_write_state(void* ssl)
extern int SSL_read_ex(void* ssl, void* buf, unsigned long num, void* readbytes)
extern int SSL_peek_ex(void* ssl, void* buf, unsigned long num, void* readbytes)
extern int SSL_write_ex2(void* ssl, void* buf, unsigned long num, unsigned long flags, void* written)
extern int SSL_stream_conclude(void* ssl, unsigned long flags)
extern int SSL_stream_reset(void* ssl, void* args, unsigned long args_len)
extern int SSL_shutdown_ex(void* ssl, unsigned long flags, void* args, unsigned long args_len)
extern int SSL_get_conn_close_info(void* ssl, void* info, unsigned long info_len)
extern void* SSL_CTX_get0_privatekey(void* ctx)
extern int BIO_new_bio_dgram_pair(void* bio1, unsigned long room1, void* bio2, unsigned long room2)
extern long BIO_ctrl(void* bio, int cmd, long larg, void* parg)
extern int BIO_sendmmsg(void* bio, void* msg, unsigned long stride, unsigned long n, unsigned long flags, void* processed)
extern int BIO_recvmmsg(void* bio, void* msg, unsigned long stride, unsigned long n, unsigned long flags, void* processed)
extern int BIO_free(void* bio)
extern void* BIO_ADDR_new()
extern void BIO_ADDR_free(void* addr)
extern unsigned long ERR_peek_error()

# So many packets may wait on their way to OpenSSL, in bytes, and from it: a burst that is
# larger is more than many a client can take at once.
const __H3_PAIR 1048576
const __H3_PAIR_OUT 65536
# A packet, and how many are read before others have their turn, so many at once.
const __H3_PACKET 65536
const __H3_PACKETS 64
const __H3_AT_ONCE 32
# So many packets are sent together, and so many bytes.
const __H3_TOGETHER 64
const __H3_TOGETHER_BYTES 64000
# How many packets OpenSSL takes each time it is let work.
const __H3_TICK 32
# What is read of a stream at least, for the small pieces that are asked for.
const __H3_NEAR 512
# Packets that may begin a connection and wait for their turn.
const __H3_WAITING 256
# What is written and has not arrived yet, of the answers of a connection; each may
# have the small part in any case.
const __H3_OUT_MOST 1048576
const __H3_OUT_SMALL 16384
# Requests given up that are too many at once; each that is answered makes up for one.
const __H3_CALM 200
# Frames and streams in a second that do nothing.
const __H3_IDLE_FRAMES 1000
# How often connections are looked at to which nothing came.
const __H3_LOOK_MS 200
# OpenSSL's BIO_MSG: the bytes, how many, to or from whom, our address, flags.
const __H3_BIO_MSG 40
# The largest number a stream or a frame has.
const __H3_NUMBER_MOST 4611686018427387903

# The mistakes (RFC 9114, 8.1; RFC 9204, 6).
const __H3_NO_ERROR 256
const __H3_INTERNAL 258
const __H3_STREAMS_WRONG 259
const __H3_CLOSED_CRITICAL 260
const __H3_UNEXPECTED 261
const __H3_FRAME_WRONG 262
const __H3_CALM_DOWN 263
const __H3_ID_WRONG 264
const __H3_SETTINGS_WRONG 265
const __H3_NO_SETTINGS 266
const __H3_REJECTED 267
const __H3_CANCELLED 268
const __H3_INCOMPLETE 269
const __H3_MESSAGE_WRONG 270
const __H3_NOT_PACKED 512
const __H3_ENCODER_WRONG 513
const __H3_DECODER_WRONG 514

enum __H3Type data headers two cancel_push settings push six goaway eight nine end

# A socket, OpenSSL's listener for it, and what goes between them.
struct Http3
    field listener HttpListener*
    field over HttpListener*    # the one over TCP that this one goes with
    field cert_of ptr           # its context, whose certificate `ctx` has
    field ctx ptr
    field ssl ptr
    field side ptr              # our side of the pair of BIOs
    field timer Fd
    field pump ptr              # the task that lets OpenSSL work
    field due bool              # there is work for it
    field looked i64            # when all connections were looked at (monotonic ms)
    field conns Http3Conn*
    field by_address ptr        # a map: a client's address -> its connection
    field packet ptr            # the packet that is looked at, one of `packets`,
    field from Http3Path*       # and where it came from, one of `paths`
    field packets ptr           # room for __H3_AT_ONCE of them,
    field paths ptr
    field messages ptr          # and what the kernel wants to know: a mmsghdr of each, an iovec of each
    field fed i64               # packets that OpenSSL has not taken yet
    field begins bool           # one of them may begin a connection
    field asking ptr            # Http3Path-s: clients without a connection whose packets
    field asking_n i64          # OpenSSL gets now
    field opens Http3Path*      # the one that has begun a connection, 0: none
    field waiting Http3Packet*  # those that may begin one: each has its turn,
    field waiting_last Http3Packet*
    field waiting_n i64         # and too many are not kept
    field asked ptr             # a map: who has asked here since `placed`, 0 when that is long ago
    field placed i64            # when this process took the place of an older one (monotonic ms)
    field reader TaskCall*      # the task that reads the packets; 0: another process does
    field out Http3Out*         # 0: in use
    field together bool         # the kernel takes several packets at once
    field out_to ptr            # a BIO_ADDR
    field in_from ptr           # one, too
    field given u8 40           # a BIO_MSG
    field alarm_at i64          # when the timer goes off (monotonic us), 0: it does not
end

# Where packets come from, and the address here that they were sent to: answers have
# to leave from that.
struct Http3Path
    field address u8 32         # a sockaddr
    field len i64
    field control u8 40         # IP_PKTINFO or IPV6_PKTINFO, as the kernel gave it
    field control_len i64
end

# Packets on their way out: one client's that are equally long (the last may be shorter) are
# given to the kernel together, which makes the packets of them (UDP_SEGMENT).
struct Http3Out
    field to u8 88              # an Http3Path,
    field next u8 88            # and of the packet that is to go after these
    field message u8 72
    field control u8 64
    field bio u8 40             # a BIO_MSG
    field bytes u8 131072       # room for those, and one more
end

struct Http3Packet
    field next Http3Packet*
    field path Http3Path*
    field bytes ptr
    field n i64
end

struct Http3Conn
    field next Http3Conn*
    field engine Http3*
    field same Http3Conn*       # another one from the same address
    field path Http3Path*
    field conn HttpConn*
    field ssl ptr
    field streams Http3Stream*
    field count i64             # requests under way
    field begun bool            # the handshake is over
    field touched bool          # something came
    field code i64              # why it ends, when it has to (0: it does not)
    field gone bool             # the client is, or has closed it
    field out i64               # bytes sent that have not arrived, of all streams
    field leaving i64           # 1: the server ends, soon; 2: no new requests
    field newest i64            # the next request's number, at least
    field last_taken i64        # when leaving is 2: the first that does not count
    field control ptr           # our stream with settings (0: not open yet)
    field over Http3Stream*     # streams that are kept until the client was told why it ends
    field heard i64             # bits: the streams that the client may have once
    field push_most i64         # -1: not said
    field calm i64
    field idle_frames i64       # in the second that began then
    field idle_from i64
end

struct Http3Stream
    field next Http3Stream*
    field conn Http3Conn*
    field http HttpConn*        # the request's record; 0: not one
    field ssl ptr
    field id i64
    field task ptr
    field work ptr              # a string buffer: what is sent next
    field left i64              # of the frame that is being read
    field length i64            # the body's, -1: not said
    field came i64              # of it, so far
    field trailed bool          # the headers behind the body were there
    field ended bool            # no more comes
    field closed bool           # all was sent
    field gone bool             # nobody waits for the answer
    field reading bool          # the task waits for bytes,
    field writing bool          # or for room to send
    field used i64              # bytes sent that have not arrived
    field near_at i64           # what was read and is not used yet: from here
    field near_n i64            # so many bytes of
    field near u8 512           # (__H3_NEAR; the last field)
end

[*] -> [* | ms:int]
word __h3_ms monotonic_ns 1000000 / end

global __h3_transport:HttpTransport
global __h3_hearing           # there is a task for what another process sends

# ---------------------------------------------------------------------------
#  Packets
# ---------------------------------------------------------------------------

# OpenSSL remembers no mistake.  (To clear what is clear takes it longer than a small read.)
[*] -> [*]
word __h3_clear ERR_peek_error if ERR_clear_error end end

# There is work for the task that lets OpenSSL work.
[* | e:Http3] -> [*]
word __h3_due
    let e:Http3 in
        1 e.due!
        e.pump@ if e.pump@ task_wake end
    end
end

# Fills in a msghdr (56 bytes) and its one iovec behind it.
[*, m:ptr, path:Http3Path, buf:ptr | n:int] -> [*]
word __h3_message
    let m path:Http3Path buf n in
        m 72 memzero
        m path.address.addr !
        m 8 + path.len@ !
        m 16 + m 56 + !
        m 24 + 1 !
        m 32 + path.control_len@ if path.control.addr else 0 end !
        m 40 + path.control_len@ !
        m 56 + buf !
        m 64 + n !
    end
end

# (alloc's own mapping for each would cost a request more than all else)
[* | n:int] -> [* | own p:ptr]
word __h3_zeroed let n in n halloc dup n memzero end end

# Sends n bytes to o's client, as packets of `each` bytes: it waits while the socket is full.
# What cannot be sent is lost, as others are on their way; the error then, else not below 0.
[*, e:Http3, o:Http3Out, bytes:ptr, n:int | each:int] -> [* | res:int]
word __h3_send_bytes
    let e:Http3 o:Http3Out bytes n each in
        o.message.addr o.to.addr as Http3Path let m path:Http3Path in
            m path bytes n __h3_message
            n each > if
                # (beside the address: UDP_SEGMENT, 18 bytes long, and the length)
                o.control.addr path.control.addr path.control_len@ memcpy 2drop
                path.control_len@ 7 + -8 band let at in
                    o.control.addr at + let c in c 18 !  c 8 + 17 u32!  c 12 + 103 u32!  c 16 + each ! end
                    m 32 + o.control.addr !
                    m 40 + at 24 + !
                end
            end
            begin
                e.listener@ HttpListener.socket@ m MSG_NOSIGNAL syscall.sendmsg let res in
                    res EAGAIN neg == if e.listener@ HttpListener.socket@ await_writable
                    elif res EINTR neg != if res ret end
                end
            again
        end
    end
end

# As __h3_send_bytes, for what begins o's bytes: where they cannot go together each goes by itself.
[*, e:Http3, o:Http3Out, n:int | each:int] -> [*]
word __h3_send_out
    let e:Http3 o:Http3Out n each in
        e o o.bytes.addr n each __h3_send_bytes let res in
            res 0 >= n each <= or if ret end
            # (a card that cannot do it)
            res EIO neg == if 0 e.together! end
        end
        0 let at in
            while at n < do
                e o o.bytes.addr at + n at - each min each __h3_send_bytes drop
                each at+!
            end
        end
    end
end

# Prepares for the i-th packet of those that are read at once.
[*, e:Http3 | i:int] -> [*]
word __h3_ready
    let e:Http3 i in
        e.messages@ i 64 * + e.paths@ i Http3Path.size * + as Http3Path e.messages@ __H3_AT_ONCE 64 * + i 16 * + let m path:Http3Path piece in
            m 64 memzero
            m path.address.addr !
            m 8 + 32 !
            m 16 + piece !
            m 24 + 1 !
            m 32 + path.control.addr !
            m 40 + 40 !
            piece e.packets@ i __H3_PACKET * + !
            piece 8 + __H3_PACKET !
        end
    end
end

# Takes the i-th packet that was read: it is in `packet`, and where it came from in `from`.
[*, e:Http3 | i:int] -> [* | n:int]
word __h3_take
    let e:Http3 i in
        e.messages@ i 64 * + e.paths@ i Http3Path.size * + as Http3Path let m path:Http3Path in
            path e.from!
            e.packets@ i __H3_PACKET * + e.packet!
            m 8 + u32@ path.len!
            m 40 + @ 40 min path.control_len!
            m 8 + 32 !  m 40 + 40 !
            # (not which card it came by: the way back may be another one)
            path.control.addr path.control_len@ 28 >= if
                path.address.addr sockaddr_family AF_INET6 == if
                    # (but an address that is good for one card only)
                    dup 16 + u16@ 0xc0ff band 0x80fe != if dup 32 + 0 u32! end
                else dup 16 + 0 u32! end
            end drop
            m 56 + u32@
        end
    end
end

# The key of an address in `by_address`.
[* | path:Http3Path] -> [* | key:str]
inline word __h3_key dup Http3Path.address.addr swap Http3Path.len@ end

# The connection of the client at that address, 0: there is none.
[*, e:Http3 | path:Http3Path] -> [* | h:Http3Conn|0]
word __h3_of let e:Http3 path:Http3Path in e.by_address@ path __h3_key smap_find not if drop 0 end as Http3Conn end end

# Where a packet to that address goes to, 0: nobody asked from there.
[*, e:Http3 | to:ptr] -> [* | path:Http3Path|0]
word __h3_way
    let e:Http3 to in
        e.asking_n@ for i in
            e.asking@ i Http3Path.size * + as Http3Path let path:Http3Path in
                to path.address.addr path.len@ memeq if path ret end
            end
        end
        e.by_address@ to dup sockaddr_len smap_find if as Http3Conn Http3Conn.path@ else drop 0 as Http3Path end
    end
end

# Sends the packets that OpenSSL has made: how many.
[* | e:Http3] -> [* | n:int]
word __h3_drain
    # (another task may wait with `out` for room in the socket)
    dup Http3.out@ dup 0 == if drop Http3Out.size halloc as Http3Out end
    0 0 0 0 let e:Http3 o:Http3Out used each count done in
        0 as Http3Out e.out!
        defer e.out@ if o hfree else o e.out! end end
        o.bio.addr let m in
            m 16 + 0 !  m 24 + e.out_to@ !  m 32 + 0 !
            begin
                m o.bytes.addr used + !
                m 8 + __H3_PACKET !
                0 done!
                e.side@ m __H3_BIO_MSG 1 0 &done BIO_recvmmsg 0 <= done 0 == or if break end
                1 count+!
                e e.out_to@ __h3_way m 8 + @ let path:Http3Path n in
                    path 0 == if continue end
                    used 0 > and-if
                        n each > used n + __H3_TOGETHER_BYTES > or used each __H3_TOGETHER * >= or
                        or-if path o.to.addr Http3Path.size memeq not end
                    end if
                        # (a copy: the connection may end while this waits)
                        o.next.addr path Http3Path.size memcpy 2drop
                        o.next.addr as Http3Path path!
                        e o used each __h3_send_out
                        o.bytes.addr o.bytes.addr used + n memmove
                        0 used!
                    end
                    used 0 == if o.to.addr path Http3Path.size memcpy 2drop  n each! end
                    n used+!
                    # (a shorter one is the last)
                    n each < e.together@ not or if e o used each __h3_send_out 0 used! end
                end
            again
        end
        used 0 > if e o used each __h3_send_out end
        count
    end
end

# Gives OpenSSL a packet that came from there.
[*, e:Http3, path:Http3Path, bytes:ptr | n:int] -> [*]
word __h3_feed
    0 let e:Http3 path:Http3Path bytes n done in
        1 e.fed+!
        bytes u8@ 128 band if 1 e.begins! end
        # (a BIO_ADDR is a union of the kernel's kinds of address)
        e.in_from@ path.address.addr path.len@ memcpy 2drop
        e.given.addr let m in
            m bytes !
            m 8 + n !
            m 16 + 0 !
            m 24 + e.in_from@ !
            m 32 + 0 !
            # (when there is no room it is lost)
            e.side@ m __H3_BIO_MSG 1 0 &done BIO_sendmmsg not if __h3_clear end
        end
    end
end

# Gives OpenSSL a packet of a client that has no connection yet.
[*, e:Http3, path:Http3Path, bytes:ptr | n:int] -> [*]
word __h3_feed_new
    let e:Http3 path:Http3Path bytes n in
        e.asking_n@ __H3_PACKETS > if ret end
        e.asking@ e.asking_n@ Http3Path.size * + path Http3Path.size memcpy 2drop
        e.asking_n@ 1 + e.asking_n!
        e path bytes n __h3_feed
    end
end

# Whether the packet may begin a connection: it is of the kind a client begins with, and
# shows what OpenSSL has answered to its first one (a token).
[*, bytes:ptr | n:int] -> [* | bool]
word __h3_opens?
    let bytes n in
        n 1200 < bytes u8@ 0xf0 band 0xc0 != or if 0 ret end
        # (the version; the two names of the connection; the token's length)
        5 let at in
            2 for bytes at + u8@ 1 + at+! at n >= if 0 ret end end
            bytes at + u8@ 0 !=
        end
    end
end

# Keeps the packet until it has its turn.
[*, e:Http3 | n:int] -> [*]
word __h3_wait
    let e:Http3 n in
        e.waiting_n@ __H3_WAITING >= if ret end
        Http3Packet.size halloc as Http3Packet Http3Path.size halloc as Http3Path n halloc let w:Http3Packet path:Http3Path bytes in
            path e.from@ Http3Path.size memcpy 2drop
            bytes e.packet@ n memcpy 2drop
            0 as Http3Packet w.next!  path w.path!  bytes w.bytes!  n w.n!
            e.waiting@ if e.waiting_last@ w Http3Packet.next! else w e.waiting! end
            w e.waiting_last!
            e.waiting_n@ 1 + e.waiting_n!
        end
    end
end

[* | e:Http3] -> [*]
word __h3_forget_opens
    let e:Http3 in e.opens@ if e.opens@ hfree 0 as Http3Path e.opens! end end
end

# Gives OpenSSL the next packet that waits: one at a time, so that it is known from where
# the connection is that it begins.  However many come, those that have one go on.
[* | e:Http3] -> [*]
word __h3_next_waiting
    let e:Http3 in
        e __h3_forget_opens
        e.waiting@ let w:Http3Packet in
            w 0 == if ret end
            w.next@ e.waiting!
            e.waiting_n@ 1 - e.waiting_n!
            w.path@ e.opens!
            e w.path@ w.bytes@ w.n@ __h3_feed_new
            w.bytes@ hfree w hfree
            e.waiting@ if 1 e.due! end
        end
    end
end

# ---------------------------------------------------------------------------
#  Ending
# ---------------------------------------------------------------------------

# Ends the connection because of a mistake; its task does it.
[*, h:Http3Conn | code:int] -> [*]
word __h3_fail
    let h:Http3Conn code in
        h.code@ 0 == if code h.code! end
        h.conn@ HttpConn.task@ let task in task if task task_wake end end
    end
end

# Counts a frame that does nothing, and a request that was given up.
[* | h:Http3Conn] -> [*]
word __h3_idle_frame
    __h3_ms let h:Http3Conn now in
        now h.idle_from@ - 1000 > if now h.idle_from! 0 h.idle_frames! end
        h.idle_frames@ 1 + h.idle_frames!
        h.idle_frames@ __H3_IDLE_FRAMES > if h __H3_CALM_DOWN __h3_fail end
    end
end

[* | h:Http3Conn] -> [*]
word __h3_given_up
    let h:Http3Conn in
        h.calm@ 1 - h.calm!
        h.calm@ 0 < if h __H3_CALM_DOWN __h3_fail end
    end
end

# Says that no more comes for the request, and why.
[*, st:Http3Stream | code:int] -> [*]
word __h3_reset
    let st:Http3Stream code in
        st.closed@ if ret end
        1 st.closed!
        st.ssl@ &code 8 SSL_stream_reset drop
        st.conn@ Http3Conn.engine@ __h3_due
    end
end

# Nobody waits for the request's answer any more: its task ends.
[* | st:Http3Stream] -> [*]
word __h3_drop
    let st:Http3Stream in
        st.gone@ if ret end
        1 st.gone!
        # (a task that has not begun looks at `gone`)
        st.task@ if st.task@ cancel_task end
    end
end

# The client made a mistake with this request: 0, for the word that reads.
[*, st:Http3Stream | code:int] -> [* | n:int]
word __h3_refuse
    let st:Http3Stream code in
        st code __h3_reset
        1 st.gone!
        st.conn@ __h3_given_up
        -1
    end
end

# The client made a mistake that ends the connection.
[*, st:Http3Stream | code:int] -> [* | n:int]
word __h3_refuse_all let st:Http3Stream code in 1 st.gone! st.conn@ code __h3_fail -1 end end

# ---------------------------------------------------------------------------
#  The bytes of a stream
# ---------------------------------------------------------------------------

const __H3_WANT_READ 2
const __H3_WANT_WRITE 3
const __H3_AT_END 6

# Up to n bytes: how many; 0 at the end, -1 when the client is gone or gave up.
[*, st:Http3Stream, buf:ptr | n:int] -> [* | n:int]
word __h3_get
    let st:Http3Stream buf n in
        st.near_n@ 0 == if
            n __H3_NEAR >= if st buf n __h3_read_on ret end
            # (frames begin with single bytes: what is there of the next ones is read with them)
            st st.near.addr __H3_NEAR __h3_read_on let got in
                got 0 <= if got ret end
                0 st.near_at!  got st.near_n!
            end
        end
        st.gone@ if -1 ret end
        n st.near_n@ min n!
        buf st.near.addr st.near_at@ + n memcpy 2drop
        n st.near_at+!  n neg st.near_n+!
        n
    end
end

# As __h3_get, past what was read already.
[*, st:Http3Stream, buf:ptr | n:int] -> [* | n:int]
word __h3_read_on
    0 let st:Http3Stream buf n got in
        begin
            st.gone@ if -1 ret end
            st.ended@ if 0 ret end
            __h3_clear
            st.ssl@ buf n &got SSL_read_ex let res in
                # (the client may be told that it can send more)
                res 0 > if st.conn@ Http3Conn.engine@ __h3_due got ret end
                st.ssl@ res SSL_get_error let why in
                    why __H3_AT_END == if 1 st.ended! 0 ret end
                    # (the client gave it up)
                    why __H3_WANT_READ != if 1 st.gone! st.conn@ __h3_given_up -1 ret end
                end
            end
            1 st.reading!
            task_park
            0 st.reading!
        again
    end
end

# Exactly n bytes: 1; 0 at the end, -1 as above, and also for an end in the middle.
[*, st:Http3Stream, buf:ptr | n:int] -> [* | res:int]
word __h3_get_all
    0 let st:Http3Stream buf n have in
        while have n < do
            st buf have + n have - __h3_get let got in
                got 0 < if -1 ret end
                got 0 == if have if -1 else 0 end ret end
                got have+!
            end
        end
        1
    end
end

# A number as QUIC has them, 1 to 8 bytes: with 1, 0 or -1 as above.
[* | st:Http3Stream] -> [*, value:int | res:int]
word __h3_number
    0 0 let st:Http3Stream first rest in
        st &first 1 __h3_get_all dup 1 != if 0 swap ret end drop
        1 first 6 shr shl 1 - let more in
            more 0 == if first 1 ret end
            st &rest more __h3_get_all 1 != if 0 -1 ret end
            first 63 band
            more for i in 8 shl &rest i + u8@ bor end
            1
        end
    end
end

# The number in a text: 0 when there is none.
[* | text:str] -> [*, value:int, rest:str | ok:bool]
word __h3_number_in
    let text:str in
        text.len 0 == if 0 text 0 ret end
        text.ptr u8@ let first in
            1 first 6 shr shl let n in
                text.len n < if 0 text 0 ret end
                first 63 band
                1 n range i in 8 shl text.ptr i + u8@ bor end
                n text.ptr+! n neg text.len+!
                text 1
            end
        end
    end
end

[*, sb:ptr | n:int] -> [* | sb:ptr]
word __h3_put_number
    let n in
        n 64 < if n strbuf_append_char
        elif n 16384 < if n 8 shr 64 bor strbuf_append_char n 255 band strbuf_append_char
        elif n 1073741824 < if
            n 24 shr 128 bor strbuf_append_char
            n 16 shr 255 band strbuf_append_char n 8 shr 255 band strbuf_append_char n 255 band strbuf_append_char
        else
            n 56 shr 192 bor strbuf_append_char
            7 for i in n 6 i - 8 * shr 255 band strbuf_append_char end
        end
    end
end

# Whether more of the answer may be written before what went before has arrived.
[* | st:Http3Stream] -> [* | bool]
word __h3_room?
    0 let st:Http3Stream used in
        st.ssl@ 0 8 &used SSL_get_value_uint not if 1 ret end
        st.conn@ let h:Http3Conn in
            used st.used@ - h.out+!  used st.used!
            used __H3_OUT_SMALL < or-if h.out@ __H3_OUT_MOST < end
        end
    end
end

# Sends all of the text, and says that it was the last with `last`: 0 when nobody
# waits for it any more.
[*, st:Http3Stream, text:str | last:bool] -> [* | ok:bool]
word __h3_put
    0 let st:Http3Stream text:str last done in
        st.http@ if st.http@ _http_waits end
        begin
            st.gone@ if 0 ret end
            text.len 0 == if
                last if st.ssl@ 0 SSL_stream_conclude drop 1 st.closed! end
                break
            end
            st __h3_room? if
                __h3_clear
                # (a piece: the others are to have their turn)
                text.len 65536 min let n in
                    st.ssl@ text.ptr n last n text.len == and if 1 else 0 end &done SSL_write_ex2 let res in
                        res 0 > if
                            st.conn@ Http3Conn.engine@ __h3_due
                            done text.ptr+! done neg text.len+!
                            # (the requests of a connection share its speed)
                            st.http@ if st.http@ done st.conn@ Http3Conn.count@ 1 max * _http_moved end
                            text.len 0 == if last if 1 st.closed! end break end
                            yield
                            continue
                        end
                        st.ssl@ res SSL_get_error __H3_WANT_WRITE != if 0 ret end
                    end
                end
            end
            1 st.writing!
            task_park
            0 st.writing!
        again
        st.conn@ Http3Conn.engine@ __h3_due
        1
    end
end

# ---------------------------------------------------------------------------
#  Requests
# ---------------------------------------------------------------------------

# Packs one header into the buffer `work`.
[*, st:Http3Stream, name:str, value:str | how:HpackKeep] -> [*]
word __h3_pack
    let st:Http3Stream name:str value:str how:HpackKeep in
        st.work@ name value how qpack_put st.work!
    end
end

# Puts what was packed since `from` into a frame.
[*, st:Http3Stream | from:int] -> [*]
word __h3_frame_head
    let st:Http3Stream from in
        st.work@ strbuf_str from skip-text let text:str in
            text.len 16 + strbuf_new let copy in
                defer copy strbuf_free end
                copy text strbuf_append copy!
                st.work@ from strbuf_truncate
                __H3Type.headers as int __h3_put_number text.len __h3_put_number
                copy strbuf_str strbuf_append st.work!
            end
        end
    end
end

# What is behind the first n bytes.
[*, text:str | n:int] -> [* | text:str]
inline word skip-text let n in n - swap n + swap end end

# HttpCarrier's words for a request.
[*, x:HttpExchange, head:ptr, text:str | last:bool] -> [* | ok:bool]
word __h3_send
    let x:HttpExchange head text:str last in
        x.conn@ HttpConn.carried@ as Http3Stream let st:Http3Stream in
            st.gone@ if 0 ret end
            st.work@ strbuf_reset drop
            head if
                st.work@ qpack_begin st.work!
                x head strbuf_str st &__h3_pack _http_answer_fields
                st 0 __h3_frame_head
            end
            text.len 0 > if
                st.work@ __H3Type.data as int __h3_put_number text.len __h3_put_number st.work!
                text.len 4096 <= if st.work@ text strbuf_append st.work! "" text! end
            end
            st.work@ strbuf_len 0 > if
                st st.work@ strbuf_str last text.len 0 == and __h3_put not if 0 ret end
                text.len 0 == if 1 ret end
            end
            st text last __h3_put
        end
    end
end

# Reads the headers behind a body, which say nothing here but have to be right.
[*, st:Http3Stream | n:int] -> [* | res:int]
word __h3_trailers
    HpackReader.size __h3_zeroed as HpackReader let st:Http3Stream n r:HpackReader in
        defer r hfree end
        http_server HttpServer.head_most@ let most in
            n most > if st __H3_CALM_DOWN __h3_refuse_all ret end
            n 1 + halloc let buf in
                defer buf hfree end
                n and-if st buf n __h3_get_all 1 != end if st.gone@ if -1 else st __H3_FRAME_WRONG __h3_refuse_all end ret end
                r HpackReader.size memzero
                buf n r.text!  most r.most!  st.http@ HttpConn.exchange@ HttpExchange.memory@ r.memory!
                r qpack_open
                while r qpack_next do r.name@ ":" starts_with? if st __H3_MESSAGE_WRONG __h3_refuse ret end end
                r.wrong@ if st __H3_NOT_PACKED __h3_refuse_all ret end
                r.much@ if st __H3_CALM_DOWN __h3_refuse_all ret end
            end
        end
        1 st.trailed!
        1
    end
end

# Goes on to the next bytes of the body, `left` of them: 1; 0 at its end, -1 when nobody
# waits for the answer any more.
[* | st:Http3Stream] -> [* | res:int]
word __h3_next_data
    let st:Http3Stream in
        begin
            st __h3_number let type res in
                res 0 == if
                    st.length@ 0 >= st.came@ st.length@ != and if st __H3_MESSAGE_WRONG __h3_refuse ret end
                    0 ret
                end
                res 0 < if st.gone@ st.ended@ not or if -1 else st __H3_FRAME_WRONG __h3_refuse_all end ret end
                st __h3_number let n more in
                    more 1 != if st.gone@ st.ended@ not or if -1 else st __H3_FRAME_WRONG __h3_refuse_all end ret end
                    type __H3Type.data as int == if
                        st.trailed@ if st __H3_UNEXPECTED __h3_refuse_all ret end
                        st.came@ n + st.came!
                        st.length@ 0 >= st.came@ st.length@ > and if st __H3_MESSAGE_WRONG __h3_refuse ret end
                        n st.left!
                        n if 1 ret end
                        st.conn@ __h3_idle_frame
                    elif type __H3Type.headers as int == if
                        st.trailed@ if st __H3_UNEXPECTED __h3_refuse_all ret end
                        st n __h3_trailers dup 0 < if ret end drop
                    elif type 10 < type 13 == or if st __H3_UNEXPECTED __h3_refuse_all ret
                    else
                        st.conn@ __h3_idle_frame
                        st n __h3_skip dup 0 < if ret end drop
                    end
                end
            end
        again
    end
end

# Reads n bytes that are for nobody: 1, or -1.
[*, st:Http3Stream | n:int] -> [* | res:int]
word __h3_skip
    512 blk_alloc let st:Http3Stream n buf in
        defer buf 512 blk_free end
        while n 0 > do
            st buf n 512 min __h3_get let got in
                got 0 == if st __H3_FRAME_WRONG __h3_refuse_all ret end
                got 0 < if -1 ret end
                got neg n+!
            end
        end
        1
    end
end

[*, x:HttpExchange, buf:ptr | n:int] -> [* | n:int]
word __h3_read
    let x:HttpExchange buf n in
        x.conn@ HttpConn.carried@ as Http3Stream let st:Http3Stream in
            x.asked@ not if
                1 x.asked!
                st.came@ 0 == st.ended@ not and x.answer@ HttpAnswer.waiting == and if
                    st.work@ strbuf_reset qpack_begin st.work!
                    st ":status" "100" HpackKeep.keep __h3_pack
                    st 0 __h3_frame_head
                    st st.work@ strbuf_str 0 __h3_put drop
                end
            end
            st.left@ 0 == if
                st __h3_next_data let res in
                    res 0 <= if res 0 == if 0 x.left! end res ret end
                end
            end
            st.http@ _http_waits
            st buf n st.left@ min __h3_get let got in
                got 0 == if st __H3_FRAME_WRONG __h3_refuse_all ret end
                got 0 < if -1 ret end
                st.left@ got - st.left!
                st.http@ got st.conn@ Http3Conn.count@ 1 max * _http_moved
                got
            end
        end
    end
end

[* | c:HttpConn] -> [*]
word __h3_cut
    HttpConn.carried@ as Http3Stream let st:Http3Stream in
        st.gone@ if ret end
        st __H3_CANCELLED __h3_reset
        st __h3_drop
    end
end

# Sets when the connection's time is up, after a request has begun or ended.
[* | h:Http3Conn] -> [*]
word __h3_time
    http_server let h:Http3Conn server:HttpServer in
        h.conn@ let c:HttpConn in
            c.phase@ HttpPhase.closing == h.begun@ not or if ret end
            h.count@ if HttpPhase.answering else HttpPhase.idle end c.phase!
            h.leaving@ 1 == if ret end
            h.leaving@ 2 == h.count@ 0 == and if c.task@ if c.task@ task_wake end ret end
            # (the requests have times of their own)
            c h.count@ if 86400000 else server.idle_ms@ end _http_allow
        end
    end
end

# The frame with a request's head: its status, or 0 when nobody waits for the answer.
[* | st:Http3Stream] -> [* | status:int]
word __h3_head
    let st:Http3Stream in
        # (what comes before it may be anything new)
        begin
            st __h3_number let type res in
                res 0 == if st __H3_INCOMPLETE __h3_refuse drop 0 ret end
                res 0 < if st.gone@ st.ended@ not or not if st __H3_FRAME_WRONG __h3_refuse_all drop end 0 ret end
                st __h3_number let n more in
                    more 1 != if st.gone@ st.ended@ not or not if st __H3_FRAME_WRONG __h3_refuse_all drop end 0 ret end
                    type __H3Type.headers as int == if st n __h3_head_fields ret end
                    type 10 < type 13 == or if st __H3_UNEXPECTED __h3_refuse_all drop 0 ret end
                    st.conn@ __h3_idle_frame
                    st n __h3_skip 0 < if 0 ret end
                end
            end
        again
    end
end

[*, st:Http3Stream | n:int] -> [* | status:int]
word __h3_head_fields
    HpackReader.size __h3_zeroed as HpackReader 0 0 let st:Http3Stream n r:HpackReader byte got in
        defer r hfree end
        n http_server HttpServer.head_most@ > if 431 ret end
        n 1 + halloc let buf in
            defer buf hfree end
            n and-if st buf n __h3_get_all let res in res 1 != end end if
                st.gone@ st.ended@ not or not if st __H3_FRAME_WRONG __h3_refuse_all drop end 0 ret
            end
            # (whether that was all is known when its end came with it)
            st.near_n@ 0 == if
                __h3_clear
                st.ssl@ &byte 1 &got SSL_peek_ex let res in
                    res 0 <= and-if st.ssl@ res SSL_get_error __H3_AT_END == end if 1 st.ended! end
                end
            end
            r HpackReader.size memzero
            buf n r.text!  http_server HttpServer.head_most@ r.most!
            r qpack_open
            st.http@ HttpConn.exchange@ r &qpack_next st.ended@ _http_fields_read swap st.length! let status in
                status _HTTP_NO_REQUEST == if st __H3_MESSAGE_WRONG __h3_refuse drop 0 ret end
                status _HTTP_NOT_PACKED == if st __H3_NOT_PACKED __h3_refuse_all drop 0 ret end
                status
            end
        end
    end
end

# Takes the stream off its connection's list, and frees it.  When the connection ends for a
# reason it is only put aside: OpenSSL would tell the client to stop sending on it first, which
# for one that has to stay is a mistake by itself.
[* | st:Http3Stream] -> [*]
word __h3_free
    let st:Http3Stream in
        st.conn@ let h:Http3Conn in
            h.streams.addr while dup @ st != do @ Http3Stream.next.addr end st.next@ !
            st.used@ neg h.out+!
            st.work@ strbuf_free
            h.code@ if h.over@ st.next! st h.over! ret end
            st.ssl@ SSL_free
            h.engine@ __h3_due
            st hfree
        end
    end
end

# The task of a request.
[* | st:Http3Stream] -> [*]
word __h3_answer
    let st:Http3Stream in
        st.conn@ let h:Http3Conn in
            defer
                st.gone@ not if
                    st.closed@ not if st __H3_INTERNAL __h3_reset end
                    h.calm@ 1 + __H3_CALM min h.calm!
                end
                1 st.gone!
                st.http@ _http_conn_free
                st __h3_free
                h.count@ 1 - h.count!
                h __h3_time
            end
            st.http@ let c:HttpConn in
                current_task dup st.task! c.task!
                st.gone@ if ret end
                HttpPhase.reading c.phase!
                c http_server HttpServer.head_ms@ _http_allow
                st __h3_head let status in
                    status if c status _http_exchange drop end
                end
            end
        end
    end
end

# ---------------------------------------------------------------------------
#  Streams that go one way
# ---------------------------------------------------------------------------

# The frame with what the client wants: nothing of it changes anything here.
# (names that are not known are counted too; nobody has so many)
const __H3_SETTINGS_MOST 64

[*, st:Http3Stream | n:int] -> [* | ok:bool]
word __h3_settings
    __H3_SETTINGS_MOST 8 * halloc 0 let st:Http3Stream n known count in
        defer known hfree end
        n 4096 > if st.conn@ __H3_CALM_DOWN __h3_fail 0 ret end
        n 1 + halloc let buf in
            defer buf hfree end
            n and-if st buf n __h3_get_all 1 != end if 0 ret end
            buf n let text:str in
                while text.len 0 > do
                    text __h3_number_in let ok in text! ok end not if drop st.conn@ __H3_FRAME_WRONG __h3_fail 0 ret end let what in
                        text __h3_number_in let ok in text! drop ok end not if st.conn@ __H3_FRAME_WRONG __h3_fail 0 ret end
                        # (those of HTTP/2, and one that is said twice)
                        what 2 >= what 5 <= and what 0 == or if st.conn@ __H3_SETTINGS_WRONG __h3_fail 0 ret end
                        count for i in known i 8 * + @ what == if st.conn@ __H3_SETTINGS_WRONG __h3_fail 0 ret end end
                        count __H3_SETTINGS_MOST == if st.conn@ __H3_CALM_DOWN __h3_fail 0 ret end
                        known count 8 * + what ! 1 count+!
                    end
                end
            end
        end
        1
    end
end

# The client's control stream.
[* | st:Http3Stream] -> [*]
word __h3_control
    dup Http3Stream.conn@ 1 0 let st:Http3Stream h:Http3Conn first value in
        __H3_NUMBER_MOST let goaway in
            begin
                st __h3_number let type res in
                    res 0 <= if break end
                    st __h3_number let n more in
                        more 1 != if break end
                        first type __H3Type.settings as int != and if h __H3_NO_SETTINGS __h3_fail ret end
                        type match
                            [4] =>
                                first not if h __H3_UNEXPECTED __h3_fail ret end
                                st n __h3_settings not if break end
                            [3 | 7 | 13] =>
                                n 4096 > if h __H3_CALM_DOWN __h3_fail ret end
                                n 8 > n 0 == or if h __H3_FRAME_WRONG __h3_fail ret end
                                # (a number, and nothing else)
                                0 let bytes in
                                    st &bytes n __h3_get_all 1 != if break end
                                    &bytes n __h3_number_in let rest:str ok in value! ok rest.len 0 == and end
                                    not if h __H3_FRAME_WRONG __h3_fail ret end
                                end
                                type 3 == if h __H3_ID_WRONG __h3_fail ret end
                                type 7 == if
                                    value goaway > if h __H3_ID_WRONG __h3_fail ret end value goaway!
                                else
                                    value h.push_most@ < if h __H3_ID_WRONG __h3_fail ret end value h.push_most!
                                end
                                h __h3_idle_frame
                            [0 | 1 | 2 | 5 | 6 | 8 | 9] => h __H3_UNEXPECTED __h3_fail ret
                            [_] =>
                                st n __h3_skip 0 < if break end
                                h __h3_idle_frame
                        end
                        0 first!
                    end
                end
            again
        end
        h __H3_CLOSED_CRITICAL __h3_fail
    end
end

# What the client's side of QPACK says: a table is not kept here, so there is little to say.
[*, st:Http3Stream | encoder:bool] -> [*]
word __h3_table
    0 let st:Http3Stream encoder byte in
        st.conn@ let h:Http3Conn in
            begin
                st &byte 1 __h3_get_all 1 != if break end
                encoder if
                    # (a table of no size; a larger number goes on in the next byte)
                    byte 63 == and-if st &byte 1 __h3_get_all 1 != end if break end
                    byte 32 != if h __H3_ENCODER_WRONG __h3_fail ret end
                elif byte 0xc0 band 0x40 != if h __H3_DECODER_WRONG __h3_fail ret
                else
                    # (a request that was given up: its number)
                    byte 63 band 63 == if
                        begin
                            st &byte 1 __h3_get_all 1 != if h __H3_CLOSED_CRITICAL __h3_fail ret end
                            byte 128 band 0 == if break end
                        again
                    end
                end
                h __h3_idle_frame
            again
            h __H3_CLOSED_CRITICAL __h3_fail
        end
    end
end

# The task of a stream that only the client sends on.
[* | st:Http3Stream] -> [*]
word __h3_one_way
    let st:Http3Stream in
        defer st __h3_free end
        current_task st.task!
        st.gone@ if ret end
        st.conn@ let h:Http3Conn in
            st __h3_number let type res in
                # (one that ends before it says what it is means nothing)
                res 1 != if h __h3_idle_frame ret end
                type 1 == if h __H3_STREAMS_WRONG __h3_fail ret end
                # (OpenSSL tells the client to stop)
                type 3 > if h __h3_idle_frame ret end
                h.heard@ 1 type shl band if h __H3_STREAMS_WRONG __h3_fail ret end
                h.heard@ 1 type shl bor h.heard!
                type 0 == if st __h3_control else st type 2 == __h3_table end
            end
        end
    end
end

# ---------------------------------------------------------------------------
#  A connection
# ---------------------------------------------------------------------------

global __h3_request_words
global __h3_conn_words

[* | which:ptr] -> [* | w:HttpCarrier]
word __h3_words
    let which in
        which @ 0 == if HttpCarrier.size halloc dup HttpCarrier.size memzero which swap ! end
        which @ as HttpCarrier
    end
end

# A stream that has begun, on the connection's list.
[*, h:Http3Conn | ssl:ptr] -> [* | st:Http3Stream]
word __h3_stream_new
    Http3Stream.size halloc as Http3Stream let h:Http3Conn ssl st:Http3Stream in
        st Http3Stream.near.offset memzero
        h st.conn!  ssl st.ssl!
        ssl SSL_get_stream_id st.id!
        256 strbuf_new st.work!
        -1 st.length!
        h.streams@ st.next!  st h.streams!
        st
    end
end

# The streams that the client has begun.
[* | h:Http3Conn] -> [*]
word __h3_take_streams
    let h:Http3Conn in
        begin
            h.ssl@ 1 SSL_accept_stream let ssl in
                ssl 0 == if __h3_clear ret end
                h ssl __h3_stream_new let st:Http3Stream in
                    ssl SSL_get_stream_type 3 != if q( st | st __h3_one_way ) task_start continue end
                    h.leaving@ 2 == st.id@ h.last_taken@ >= and if st __H3_REJECTED __h3_reset st __h3_free continue end
                    st.id@ 4 + h.newest@ max h.newest!
                    h.conn@ __h3_request_words __h3_words _http_request_new st.http!
                    st.http@ st HttpConn.carried!
                    h.count@ 1 + h.count!
                    h __h3_time
                    q( st | st __h3_answer ) task_start
                end
            end
        again
    end
end

# Sends a frame with a number on our control stream.  It is small, and there is room.
[*, h:Http3Conn | id:int] -> [*]
word __h3_goaway
    32 strbuf_new 0 let h:Http3Conn id sb done in
        defer sb strbuf_free end
        h.control@ if
            sb __H3Type.goaway as int __h3_put_number id __h3_number_size __h3_put_number id __h3_put_number sb!
            h.control@ sb strbuf_str 0 &done SSL_write_ex2 drop
            __h3_clear
            h.engine@ __h3_due
        end
    end
end

# How many bytes __h3_put_number has for it.
[* | n:int] -> [* | bytes:int]
word __h3_number_size let n in n 64 < if 1 elif n 16384 < if 2 elif n 1073741824 < if 4 else 8 end end end

# The handshake is over: we say what a client may do.
[* | h:Http3Conn] -> [*]
word __h3_begin
    64 strbuf_new 0 let h:Http3Conn sb done in
        defer sb strbuf_free end
        1 h.begun!
        # (a stream of its own: only we send on it)
        h.ssl@ 7 SSL_new_stream h.control!
        h.control@ 0 == if h __H3_INTERNAL __h3_fail ret end
        # (how large a head may be; that no table is kept is what is meant when nothing is said)
        sb 0 __h3_put_number __H3Type.settings as int __h3_put_number
        1 http_server HttpServer.head_most@ __h3_number_size + __h3_put_number
        6 __h3_put_number http_server HttpServer.head_most@ __h3_put_number sb!
        h.control@ sb strbuf_str 0 &done SSL_write_ex2 drop
        __h3_clear
        h.engine@ __h3_due
        h __h3_time
        http_server HttpServer.stopping@ if h.conn@ __h3_stop end
    end
end

# A connection's time is up.
[* | c:HttpConn] -> [*]
word __h3_late
    let c:HttpConn in
        c.carried@ as Http3Conn let h:Http3Conn in
            c.phase@ HttpPhase.closing == h.begun@ not or if c _http_cut ret end
            h.leaving@ 1 == if
                2 h.leaving!
                h.newest@ h.last_taken!
                h h.last_taken@ __h3_goaway
                h __h3_time
                h.count@ if c 86400000 _http_allow ret end
            else h __H3_NO_ERROR __h3_fail end
            c 1000 _http_allow
        end
    end
end

# The server is to end: the client is told, and what it asks in the next second is
# still answered.
[* | c:HttpConn] -> [*]
word __h3_stop
    let c:HttpConn in
        c.carried@ as Http3Conn let h:Http3Conn in
            h.leaving@ h.begun@ not or if ret end
            1 h.leaving!
            h __H3_NUMBER_MOST 3 - __h3_goaway
            c 1000 _http_allow
        end
    end
end

# Whether OpenSSL has nothing more to do with the connection.
[* | h:Http3Conn] -> [* | bool]
word __h3_closed? 40 __h3_zeroed let h:Http3Conn info in h.ssl@ info 40 SSL_get_conn_close_info info hfree end end

# Does what there is to do for the connection, until it ends.
[* | h:Http3Conn] -> [*]
word __h3_serve
    let h:Http3Conn in
        begin
            h.code@ if break end
            h __h3_closed? if 1 h.gone! break end
            h.begun@ not and-if h.ssl@ SSL_is_init_finished end if h __h3_begin end
            h.begun@ if h __h3_take_streams end
            h.leaving@ 2 == h.count@ 0 == and if __H3_NO_ERROR h.code! break end
            h.code@ if break end
            task_park
        again
    end
end

# Says goodbye: OpenSSL sends what was written, and why it ends.
[* | h:Http3Conn] -> [*]
word __h3_goodbye
    16 __h3_zeroed let h:Http3Conn args in
        defer args hfree end
        args h.code@ !
        args 8 + "\0" drop !
        begin
            # (without waiting (4), and it is over when the client was told (1), not when it knows)
            h.ssl@ 5 args 16 SSL_shutdown_ex 0 != if break end
            h.engine@ __h3_due
            task_park
        again
    end
end

# Takes the connection off the lists, and frees it.
[* | h:Http3Conn] -> [*]
word __h3_conn_free
    16 __h3_zeroed let h:Http3Conn args in
        h.engine@ let e:Http3 in
            h.gone@ not if
                # (at once: nothing that was written is waited for)
                args h.code@ dup 0 == if drop __H3_NO_ERROR end !
                args 8 + "\0" drop !
                h.ssl@ 7 args 16 SSL_shutdown_ex drop
            end
            args hfree
            e.ssl@ SSL_handle_events drop
            e __h3_drain drop
            e __h3_due
            h.over@ let st:Http3Stream in while st do st.ssl@ SSL_free st.next@ st hfree st! end end
            h.control@ if h.control@ SSL_free end
            h.ssl@ SSL_free
            e.conns.addr while dup @ h != do @ Http3Conn.next.addr end h.next@ !
            e h.path@ __h3_of h == if
                h.same@ if e.by_address@ h.path@ __h3_key h.same@ smap_set drop else e.by_address@ h.path@ __h3_key smap_remove 2drop end
            else e h.path@ __h3_of Http3Conn.same.addr while dup @ h != do @ Http3Conn.same.addr end h.same@ ! end
            h.path@ hfree
            0 as HttpCarrier h.conn@ swap HttpConn.carrier!
            h.conn@ _http_conn_free
            h hfree
            __h3_clear
        end
    end
end

# The task of a connection.
[* | h:Http3Conn] -> [*]
word __h3_client
    let h:Http3Conn in
        defer h __h3_conn_free end
        h.conn@ let c:HttpConn in
            current_task c.task!
            task-group
                h __h3_serve
                HttpPhase.closing c.phase!
                h.streams@ let st:Http3Stream in while st do st __h3_drop st.next@ st! end end
                c 1000 _http_allow
            end
            h.gone@ not if h __h3_goodbye 1 h.gone! end
        end
    end
end

# The connections that have begun with the packet that was given.
[* | e:Http3] -> [*]
word __h3_accept
    http_server let e:Http3 s:HttpServer in
        begin
            e.ssl@ 1 SSL_accept_connection let ssl in
                ssl 0 == if __h3_clear ret end
                e.opens@ 0 == if ssl SSL_free continue end
                Http3Conn.size halloc as Http3Conn Http3Path.size halloc as Http3Path let h:Http3Conn path:Http3Path in
                    h Http3Conn.size memzero
                    path e.opens@ Http3Path.size memcpy 2drop
                    e h.engine!  ssl h.ssl!  path h.path!
                    -1 h.push_most!  __H3_CALM h.calm!
                    e.conns@ h.next!  h e.conns!
                    e path __h3_of h.same!
                    e.by_address@ path __h3_key h smap_set drop
                    ssl 0 SSL_set_default_stream_mode drop
                    ssl 1 0 SSL_set_incoming_stream_policy drop
                    # (it works when we say so, as the listener: else with each read and write)
                    ssl 0 6 2 SSL_set_value_uint drop
                    e.listener@ path.address.addr _http_conn_new_from let c:HttpConn in
                        c h.conn!
                        h c.carried!
                        __h3_conn_words __h3_words c.carrier!
                        c s.head_ms@ _http_allow
                        s.stopping@ s.open@ s.connections@ > or or-if c.address@ _http_from s.per_address@ > end if __H3_CALM_DOWN h.code! end
                        q( h | h __h3_client ) task_start
                    end
                end
            end
        again
    end
end

# ---------------------------------------------------------------------------
#  The tasks of a socket
# ---------------------------------------------------------------------------

# Wakes the tasks of a connection for which something may have changed.
[* | h:Http3Conn] -> [*]
word __h3_look
    let h:Http3Conn in
        0 h.touched!
        h.conn@ HttpConn.task@ let task in task if task task_wake end end
        h.streams@ let st:Http3Stream in
            while st do
                st.next@ let next:Http3Stream in
                    st.reading@ if st.task@ task_wake
                    elif st.http@ 0 != st.gone@ not and if
                        # (the client gave it up: 5, or 4 when OpenSSL has already agreed to that;
                        # or the connection is over: 6)
                        st.closed@ not and-if st.ssl@ SSL_get_stream_write_state 4 >= end
                        or-if st.ended@ not and-if st.ssl@ SSL_get_stream_read_state 5 >= end end if
                            st __h3_drop
                            h __h3_given_up
                        elif st.writing@ if st __h3_room? if st.task@ task_wake end end
                    end
                    next st!
                end
            end
        end
    end
end

# Sets the timer to when OpenSSL wants to go on, or to when we look at all connections.  One that
# goes off before that stays: most of the times are put off again and again.
[* | e:Http3] -> [*]
word __h3_set_timer
    32 __h3_zeroed 0 let e:Http3 t never in
        defer t hfree end
        e.ssl@ t &never SSL_get_event_timeout drop
        never if 0 else t @ 1000000 * t 8 + @ + 100 max end let us in
            e.conns@ if __H3_LOOK_MS 1000 * us if us min end us! end
            us 0 == if e.alarm_at@ 0 == if ret end 0 e.alarm_at!
            else
                monotonic_ns 1000 / us + let at in
                    e.alarm_at@ 0 != e.alarm_at@ at <= and if ret end
                    at e.alarm_at!
                end
            end
            t 32 memzero
            t 16 + us 1000000 / !
            t 24 + us 1000000 % 1000 * !
            e.timer@ 0 t 0 syscall.timerfd_settime drop
        end
    end
end

# Lets OpenSSL work whenever there is something to do, and sends what comes of it.
[* | e:Http3] -> [*]
word __h3_pump
    let e:Http3 in
        current_task e.pump!
        begin
            while e.due@ not do task_park end
            0 e.due!
            e __h3_next_waiting
            e.ssl@ SSL_handle_events drop
            e __h3_drain if 1 e.due! end
            e.fed@ __H3_TICK - 0 max e.fed!
            # (it lets OpenSSL work once more)
            e.begins@ e.fed@ or if
                0 e.begins!
                e __h3_accept
                e.fed@ __H3_TICK - 0 max e.fed!
                e.fed@ if 1 e.due! end
            end
            e.fed@ 0 == if 0 e.asking_n! end
            __h3_ms e.looked@ - __H3_LOOK_MS >= let all in
                all if __h3_ms e.looked! end
                e.conns@ let h:Http3Conn in
                    while h do
                        h.next@ let next:Http3Conn in
                            all h.touched@ or if h __h3_look end
                            next h!
                        end
                    end
                end
            end
            __h3_clear
            e __h3_set_timer
            # (those that were woken may have something to send: all of it goes together)
            yield
        again
    end
end

[* | e:Http3] -> [*]
word __h3_clock
    0 let e:Http3 times in
        begin
            e.timer@ await_readable
            e.timer@ &times 8 syscall.read drop
            0 e.alarm_at!
            e __h3_due
        again
    end
end

# The listener's certificate may be another one by now.
[* | e:Http3] -> [*]
word __h3_cert
    0 let e:Http3 chain in
        e.over@ HttpListener.data@ as HttpsData let d:HttpsData in
            d _https_look
            d.ctx@ e.cert_of@ == if ret end
            d.ctx@ e.cert_of!
            e.ctx@ d.ctx@ SSL_CTX_get0_certificate SSL_CTX_use_certificate drop
            e.ctx@ d.ctx@ SSL_CTX_get0_privatekey SSL_CTX_use_PrivateKey drop
            # (those it was signed with: SSL_CTRL_GET_CHAIN_CERTS, SSL_CTRL_CHAIN)
            d.ctx@ 115 0 &chain SSL_CTX_ctrl drop
            e.ctx@ 88 1 chain SSL_CTX_ctrl drop
            __h3_clear
        end
    end
end

# How long the older process may have sent an answer to a first packet, which only it can
# check when the client shows it (web/workers.sl lets it live so long).
const __H3_ELDER_MS 250

# Whether the first packet of a client, which is in `packet`, is the older process': it shows
# an answer that this one has not given.
[*, e:Http3 | opens:bool] -> [* | bool]
word __h3_elders?
    let e:Http3 opens in
        e.asked@ 0 == if 0 ret end
        __h3_ms e.placed@ - __H3_ELDER_MS > if e.asked@ smap_free 0 as ptr e.asked! 0 ret end
        opens if e.asked@ e.from@ __h3_key smap_find nip not
        else e.asked@ e.from@ __h3_key 1 smap_set drop 0 end
    end
end

# A packet has come: it is in `packet`, and from where in `from`.
[*, e:Http3 | n:int] -> [*]
word __h3_packet
    http_server let e:Http3 n s:HttpServer in
        e e.from@ __h3_of let h:Http3Conn in
            h if
                # (one more connection from there)
                h.begun@ and-if e.packet@ n __h3_opens? end if e n __h3_wait
                else e e.from@ e.packet@ n __h3_feed end
                while h do 1 h.touched! h.same@ h! end
            else
                e.packet@ u8@ 0xf0 band 0xc0 == e.packet@ n __h3_opens? let first opens in
                    # (one for a connection that is not known here may be the older process')
                    s.elder@ 0 >= and-if first s.stopping@ or not or-if first and-if e opens __h3_elders? end end end if e n __h3_pass_on ret end
                    s.stopping@ e.packet@ u8@ 128 band 0 == or if ret end
                    opens if e __h3_cert e n __h3_wait
                    else e e.from@ e.packet@ n __h3_feed_new end
                end
            end
        end
    end
end

# Reads the packets.
[* | e:Http3] -> [*]
word __h3_read_packets
    let e:Http3 in
        e.listener@ HttpListener.socket@ let socket:Fd in
            begin
                socket await_readable
                __H3_PACKETS __H3_AT_ONCE / for
                    socket e.messages@ __H3_AT_ONCE 0 0 syscall.recvmmsg let got in
                        got 0 > if got for i in e i __h3_take let n in n if e n __h3_packet end end end end
                        # (there are no more)
                        got __H3_AT_ONCE < if break end
                    end
                end
                e __h3_due
                yield
            again
        end
    end
end

[* | e:Http3] -> [*]
word __h3_begin_reading let e:Http3 in q( e | e __h3_read_packets 0 ) task_call e.reader! end end

# ---------------------------------------------------------------------------
#  Another process in the place of this one (web/workers.sl)
# ---------------------------------------------------------------------------

# Both have the socket, so one of them reads: the new one, from when it serves.  It sends
# on what belongs to connections of the older one, which are few and soon over.  What goes
# from one to the other is the number of the listener and where the packet came from, then
# the packet; only the number when the new process begins to read.

# The listener's place in the list, which is the same in both.
[* | l:HttpListener] -> [* | n:int]
word __h3_place
    0 http_server HttpServer.listeners@ let l:HttpListener n o:HttpListener in while o l != do 1 n+! o.next@ o! end n end
end

# Sends the packet that was read to the older process.
[*, e:Http3 | n:int] -> [*]
word __h3_pass_on
    8 Http3Path.size + let e:Http3 n head in
        head n + blk_alloc let m in
            m e.listener@ __h3_place !
            m 8 + e.from@ Http3Path.size memcpy 2drop
            m head + e.packet@ n memcpy 2drop
            # (as with every packet: when there is no room for it it is lost)
            http_server HttpServer.elder@ m head n + MSG_NOSIGNAL 0 0 syscall.sendto drop
            m head n + blk_free
        end
    end
end

[* | e:Http3] -> [*]
word __h3_take_place
    0 let e:Http3 place in
        e.listener@ __h3_place place!
        http_server HttpServer.elder@ 0 >= if
            http_server HttpServer.elder@ &place 8 MSG_NOSIGNAL 0 0 syscall.sendto drop
            64 smap_new e.asked!  __h3_ms e.placed!
        end
    end
end

# The process that took the place of this one did not stay (web/workers.sl says so).
[*] -> [*]
word __h3_go_on
    http_server HttpServer.listeners@ let l:HttpListener in
        while l do
            l.transport@ __h3_transport@ == if
                l.data@ as Http3 let e:Http3 in e.reader@ e.ssl@ 0 == or not if e __h3_begin_reading end end
            end
            l.next@ l!
        end
    end
end

# The listener with that place, when it is one of ours.
[* | place:int] -> [* | e:Http3|0]
word __h3_at
    http_server HttpServer.listeners@ let place l:HttpListener in
        while l place 0 > and do l.next@ l! -1 place+! end
        l 0 != and-if l.transport@ __h3_transport@ == end if l.data@ else 0 end as Http3
    end
end

# Takes what the process after this one sends.
[*] -> [*]
word __h3_hear
    http_server 8 Http3Path.size + dup __H3_PACKET + halloc let s:HttpServer head m in
        defer m hfree end
        begin
            s.passed@ m head __H3_PACKET + async_read ignore let n in
                n 0 <= if break end
                n 1 == if s.stopping@ not if __h3_go_on end continue end
                n 8 < if continue end
                m @ __h3_at let e:Http3 in
                    e 0 == or-if e.ssl@ 0 == end if continue end
                    n 8 == if e.reader@ if e.reader@ task_cancel 0 as ptr e.reader! end
                    elif n head > if
                        e.from@ m 8 + Http3Path.size memcpy 2drop
                        e.packet@ m head + n head - memcpy 2drop
                        e n head - __h3_packet
                        e __h3_due
                    end
                end
            end
        again
    end
end

# ---------------------------------------------------------------------------
#  Setting up
# ---------------------------------------------------------------------------

# OpenSSL asks which of the protocols the client names it is to be.
[*, ssl:ptr, out:ptr, out_len:ptr, names:ptr, n:int | arg:ptr] -> [* | result:int]
word __h3_protocol
    drop let ssl out out_len names n in
        while n 1 > do
            names u8@ let len in
                len n >= if break end
                names 1 + len "h3" streq if out names 1 + ! out_len len u8! 0 ret end
                len 1 + dup names + names! neg n + n!
            end
        end
        2                               # SSL_TLSEXT_ERR_ALERT_FATAL
    end
end
callback int __h3_protocol(void* ssl, void* out, void* out_len, void* names, unsigned int n, void* arg)

# Opens the UDP socket of the listener, at the port the one over TCP has got.
[* | l:HttpListener] -> [*, fd:Fd | err:Err]
word __h3_listen
    let l:HttpListener in
        l.data@ as Http3 let e:Http3 in
            l.address.addr sockaddr_port 0 == if l.address.addr 2 + e.over@ http_listener_port be16! end
        end
        l.address.addr sockaddr_family SOCK_DGRAM sock_open ?ret let fd:Fd in
            1 let one in
                # (each worker has its own for the same address: SO_REUSEPORT; [::] has no IPv4)
                fd SOL_SOCKET 15 &one 4 syscall.setsockopt drop
                l.address.addr sockaddr_family AF_INET6 == if fd IPPROTO_IPV6 IPV6_V6ONLY &one 4 syscall.setsockopt drop end
                fd l.address.addr sock_bind dup if fd close ignore fail-ret end drop
                # (to know which of our addresses it came to; and packets are not to be cut up)
                l.address.addr sockaddr_family AF_INET6 == if
                    fd 41 49 &one 4 syscall.setsockopt drop
                    3 one! fd 41 23 &one 4 syscall.setsockopt drop
                end
                1 one! fd 0 8 &one 4 syscall.setsockopt drop
                3 one! fd 0 10 &one 4 syscall.setsockopt drop
                # (room for what comes in bursts)
                4194304 one!
                fd 1 8 &one 4 syscall.setsockopt drop
                fd 1 7 &one 4 syscall.setsockopt drop
            end
            fd 0
        end
    end
end

# Makes OpenSSL's side: 0 when that fails.
[* | e:Http3] -> [* | ok:bool]
word __h3_open
    0 0 let e:Http3 inner outer in
        OSSL_QUIC_server_method SSL_CTX_new e.ctx!
        e.ctx@ 0 == if 0 ret end
        e.ctx@ _https_tickets
        # (a write may take a part, and be tried again with another copy of the text)
        e.ctx@ 33 3 0 SSL_CTX_ctrl drop
        e.ctx@ __h3_protocol.cb 0 SSL_CTX_set_alpn_select_cb
        e __h3_cert
        e.ctx@ 0 SSL_new_listener e.ssl!
        e.ssl@ 0 == if 0 ret end
        &inner __H3_PAIR_OUT &outer __H3_PAIR BIO_new_bio_dgram_pair not if 0 ret end
        # (both sides know from where and to where: BIO_CTRL_DGRAM_SET_CAPS,
        # BIO_CTRL_DGRAM_SET_LOCAL_ADDR_ENABLE)
        inner as ptr 87 15 0 BIO_ctrl drop
        outer as ptr 87 15 0 BIO_ctrl drop
        outer as ptr 84 1 0 BIO_ctrl drop
        outer as ptr e.side!
        e.ssl@ inner as ptr inner as ptr SSL_set_bio
        e.ssl@ 0 SSL_set_blocking_mode drop
        # (it works when we say so: SSL_VALUE_EVENT_HANDLING_MODE_EXPLICIT)
        e.ssl@ 0 6 2 SSL_set_value_uint drop
        e.ssl@ SSL_listen
    end
end

# Serves on the listener's socket.
[* | l:HttpListener] -> [*]
word __h3_start
    let l:HttpListener in
        l.data@ as Http3 let e:Http3 in
            e __h3_open not if
                "http3: OpenSSL cannot begin; the server goes on without HTTP/3" eputs
                __h3_clear
                ret
            end
            64 smap_new e.by_address!
            # (only what is used of it takes memory)
            __H3_AT_ONCE __H3_PACKET * map_alloc dup e.packets! e.packet!
            __H3_AT_ONCE Http3Path.size * halloc dup __H3_AT_ONCE Http3Path.size * memzero dup e.paths! as Http3Path e.from!
            __H3_AT_ONCE 80 * halloc e.messages!
            __H3_AT_ONCE for i in e i __h3_ready end
            0 4 let one len in e.listener@ HttpListener.socket@ 17 103 &one &len syscall.getsockopt 0 == e.together! end
            Http3Path.size __H3_PACKETS 1 + * halloc e.asking!
            BIO_ADDR_new e.out_to!  BIO_ADDR_new e.in_from!
            CLOCK_MONOTONIC 526336 syscall.timerfd_create as Fd e.timer!
            q( e | e __h3_pump ) task_start
            q( e | e __h3_clock ) task_start
            e __h3_take_place
            e __h3_begin_reading
            http_server HttpServer.passed@ 0 >= __h3_hearing @ not and if 1 __h3_hearing! q( __h3_hear ) task_start end
            http_server HttpServer.alt_svc@ nip 0 == if
                64 strbuf_new "h3=\":" strbuf_append l http_listener_port strbuf_append_int "\"; ma=86400" strbuf_append let sb in
                    sb strbuf_str str_copy http_server -rot HttpServer.alt_svc!
                    sb strbuf_free
                end
            end
        end
    end
end


# A listener over UDP beside one with TLS.
[*, s:HttpServer | over:HttpListener] -> [*]
word __h3_beside
    HttpListener.size halloc as HttpListener Http3.size halloc as Http3 let s:HttpServer over:HttpListener l:HttpListener e:Http3 in
        l over HttpListener.size memcpy 2drop
        e Http3.size memzero
        e l.data!  l e.listener!  over e.over!
        __h3_transport@ l.transport!
        l over.next!
    end
end

# Serves HTTP/3 too, wherever the server has TLS.
[* | s:HttpServer] -> [*]
word http3_serve
    __h3_request_words __h3_words let w:HttpCarrier in
        &__h3_send w.send!  &__h3_read w.read!  &__h3_cut w.cut!  &__h3_cut w.late!  "HTTP/3.0" w.version!
    end
    __h3_conn_words __h3_words let w:HttpCarrier in
        &__h3_late w.late!  &__h3_stop w.stop!
    end
    HttpTransport.size halloc as HttpTransport let s:HttpServer t:HttpTransport in
        t HttpTransport.size memzero
        &__h3_listen t.listen!  &__h3_start t.serve!
        t __h3_transport!
        s.http3@ if ret end
        &__h3_beside s.http3!
        s.listeners@ let l:HttpListener in
            while l do
                l.next@ let next:HttpListener in
                    l.transport@ if s l __h3_beside end
                    next l!
                end
            end
        end
    end
end
