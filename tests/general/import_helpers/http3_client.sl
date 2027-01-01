# A client for the tests of HTTP/3, over the QUIC of OpenSSL: it sends frames as it likes.
#
# What it sends is written so: one frame a line, or parts of a line with ';' between:
#
#   STREAM FLAGS TYPE TEXT        0, 4, 8 ... are requests, 2, 6, 10 ... go one way; FLAGS: 1 the
#     =abc                        last, 2 given up after that; TYPE a number, or - for bytes as
#     #0a0b                       they are; the text is these characters, these bytes, or a head
#     @GET /path a=b c=d          with these headers
#   N* ...                        N times the same
#
# and what comes back: `0=200` a head, `0+text` a piece of a body, `0.` the end of an
# answer, `0!2` a request ended with an error (256 less), `leaving`, `closed 0` the end
# and why.
import stdlib.sl
import web/http3.sl
import web/hpack.sl
import web/qpack.sl
import tls.sl
import encoding.sl
import test.sl

extern int SSL_set_alpn_protos(void* ssl, void* protos, unsigned int n)
extern void* OSSL_QUIC_client_method()
extern int SSL_set1_initial_peer_addr(void* ssl, void* addr)
extern int SSL_get_stream_read_error_code(void* ssl, void* code)

global the_port

# ---------------------------------------------------------------------------
#  The client
# ---------------------------------------------------------------------------

struct Stream
    field next Stream*
    field id i64
    field ssl ptr
    field in ptr                # what came and was not looked at yet
    field at i64
    field over bool
end

struct Client
    field fd Fd
    field ctx ptr
    field ssl ptr
    field streams Stream*
    field told ptr              # what came, as text
    field memory ptr
    field bytes i64             # of bodies
    field quiet bool            # bodies are counted only
    field deaf bool             # nothing is read
    field over bool
end

[*, c:Client, ssl:ptr | id:int] -> [* | s:Stream]
word stream_new
    Stream.size halloc as Stream let c:Client ssl id s:Stream in
        s Stream.size memzero
        ssl s.ssl!  id s.id!  256 strbuf_new s.in!
        c.streams@ s.next!  s c.streams!
        s
    end
end

[*] -> [*]
word a_while 300000 sleep_ns end

[*] -> [* | c:Client]
word client_new
    Client.size halloc as Client let c:Client in
        c Client.size memzero
        256 strbuf_new c.told!  4096 arena_new_heap c.memory!
        OSSL_QUIC_client_method SSL_CTX_new c.ctx!
        c.ctx@ 0 0 SSL_CTX_set_verify
        c.ctx@ SSL_new c.ssl!
        BIO_ADDR_new let address in
            address "127.0.0.1" the_port @ sockaddr_ip! drop
            AF_INET SOCK_DGRAM sock_open ignore as Fd c.fd!
            c.fd@ address sock_connect 0 assert=
            c.fd@ set_nonblocking ignore
            c.ssl@ c.fd@ as int SSL_set_fd 1 assert=
            c.ssl@ address SSL_set1_initial_peer_addr 1 assert=
            address BIO_ADDR_free
        end
        c.ssl@ "\x02h3" SSL_set_alpn_protos 0 assert=
        c.ssl@ 0 SSL_set_blocking_mode drop
        c.ssl@ SSL_set_connect_state
        # (a first packet that is lost is sent again after a second: this is for five)
        15000 for
            c.ssl@ SSL_do_handshake 1 == if break end
            a_while
        end
        c.ssl@ SSL_is_init_finished assert-true
        c.ssl@ 0 SSL_set_default_stream_mode drop
        c.ssl@ 1 0 SSL_set_incoming_stream_policy drop
        c
    end
end

[* | c:Client] -> [*]
word client_free
    let c:Client in
        c.streams@ let s:Stream in
            while s do s.ssl@ SSL_free s.in@ strbuf_free s s.next@ s! hfree end
        end
        c.over@ not if c.ssl@ 7 0 0 SSL_shutdown_ex drop end
        c.ssl@ SSL_free c.ctx@ SSL_CTX_free c.fd@ sock_close
        c.told@ strbuf_free c.memory@ arena_free
        ERR_clear_error
        c hfree
    end
end

[*, sb:ptr | n:int] -> [* | sb:ptr]
word number+
    let n in
        n 64 < if n strbuf_append_char
        elif n 16384 < if n 8 shr 64 bor strbuf_append_char n 255 band strbuf_append_char
        else n 24 shr 128 bor strbuf_append_char 3 for i in n 2 i - 8 * shr 255 band strbuf_append_char end end
    end
end

# "GET /path a=b": a head.
[*, sb:ptr | text:str] -> [* | sb:ptr]
word head+
    let sb text:str in
        sb qpack_begin sb!
        text ' ' cut_char text! let method:str in
            text ' ' cut_char text! let path:str in
                sb ":method" method HpackKeep.keep qpack_put sb!
                sb ":scheme" "https" HpackKeep.keep qpack_put sb!
                sb ":path" path HpackKeep.once qpack_put sb!
                sb ":authority" "a.dev" HpackKeep.keep qpack_put sb!
            end
        end
        while text.len do
            text ' ' cut_char text! '=' cut_char let name:str value:str in sb name value HpackKeep.secret qpack_put sb! end
        end
        sb
    end
end

# The client's stream with that number, begun when it is new: 0 when the connection is over.
[*, c:Client | id:int] -> [* | s:Stream|0]
word stream_of
    let c:Client id in
        c.streams@ let s:Stream in
            while s do s.id@ id == if s ret end s.next@ s! end
        end
        # (a server gives room for more as others end)
        200 for
            c.ssl@ id 2 band if 1 else 0 end SSL_new_stream let ssl in
                ssl if ssl SSL_get_stream_id id assert= c ssl id stream_new ret end
            end
            c.ssl@ SSL_handle_events drop
            a_while
        end
        ERR_clear_error
        0 as Stream
    end
end

[*, c:Client, s:Stream, text:str | last:bool] -> [*]
word send_all
    0 let c:Client s:Stream text:str last n in
        text.len 0 == if last if s.ssl@ 0 SSL_stream_conclude drop end ret end
        while text.len 0 > do
            s.ssl@ text.ptr text.len last if 1 else 0 end &n SSL_write_ex2 0 > if n text.ptr+! n neg text.len+! continue end
            s.ssl@ 0 SSL_get_error 3 != if ERR_clear_error ret end
            c.ssl@ SSL_handle_events drop
            c take
            a_while
        end
    end
end

# One frame, as above.
[*, c:Client | line:str] -> [*]
word frame
    trim let c:Client line:str in
        1 256 strbuf_new 256 strbuf_new let n sb all in
            defer sb strbuf_free all strbuf_free end
            line "* " index_of let star in
                star 0 >= if line.ptr star parse_int drop n! line.ptr star + 2 + line.len star - 2 - line! end
            end
            line ' ' cut_char line! parse_int drop
            line ' ' cut_char line! parse_int drop
            line ' ' cut_char line!
            let id flags type:str in
                line.len if
                    line.ptr 1 + line.len 1 - let text:str in
                        line.ptr u8@ '=' == if sb text strbuf_append sb! end
                        line.ptr u8@ '#' == if text from_hex let raw:str ok in sb raw strbuf_append sb! raw str_free end end
                        line.ptr u8@ '@' == if sb text head+ sb! end
                    end
                end
                n for
                    type "-" streq not if all type parse_int drop number+ sb strbuf_len number+ all! end
                    all sb strbuf_str strbuf_append all!
                end
                c id stream_of let s:Stream in
                    s 0 == if ret end
                    c s all strbuf_str flags 1 band send_all
                    flags 2 band if
                        268 let code in s.ssl@ &code 8 SSL_stream_reset drop end
                    end
                end
            end
        end
    end
end

[*, c:Client | lines:str] -> [*]
word frames
    let c:Client lines:str in
        while lines.len do lines ';' cut_char lines! c -rot frame end
        c.ssl@ SSL_handle_events drop
    end
end

[*, c:Client, id:int | text:str] -> [*]
word tell
    let c:Client id text:str in
        c.told@ strbuf_len if c.told@ " " strbuf_append c.told! end
        id 0 >= if c.told@ id strbuf_append_int c.told! end
        c.told@ text strbuf_append c.told!
    end
end

# Notes a frame that came.
[*, c:Client, s:Stream, type:int | text:str] -> [*]
word came
    let c:Client s:Stream type text:str in
        s.id@ let id in
            type 0 == if
                c.bytes@ text.len + c.bytes!
                text.len c.quiet@ not and if c id "+" tell c.told@ text strbuf_append c.told! end
            elif type 1 == if
                HpackReader.size alloc as HpackReader let r:HpackReader in
                    r HpackReader.size memzero
                    text r.text!  c.memory@ r.memory!  99999 r.most!
                    r qpack_open
                    while r qpack_next do
                        r.name@ ":status" streq if c id "=" tell c.told@ r.value@ strbuf_append c.told! end
                        r.name@ "x-two" streq r.name@ "set-cookie" streq or if c -1 r.name@ tell end
                    end
                    r.wrong@ assert-false
                    r HpackReader.size free
                end
            elif type 7 == if c -1 "leaving" tell end
        end
    end
end

# A number at the front of a text: 0 when not all of it is there.
[* | text:str] -> [*, value:int, rest:str | ok:bool]
word number_of
    let text:str in
        text.len 0 == if 0 text 0 ret end
        text.ptr u8@ dup 63 band swap 6 shr 1 swap shl let value n in
            text.len n < if 0 text 0 ret end
            1 n range i in value 8 shl text.ptr i + u8@ bor value! end
            value text.ptr n + text.len n - 1
        end
    end
end

# Looks at what a stream has got: whole frames.
[*, c:Client | s:Stream] -> [*]
word look
    let c:Client s:Stream in
        # (the server's control stream says first that it is one)
        s.id@ 3 == s.at@ 0 == and s.in@ strbuf_len 0 > and if 1 s.at! end
        begin
            s.in@ strbuf_str s.at@ let all:str at in
                all.ptr at + all.len at - number_of not if 2drop drop ret end let type rest:str in
                    rest number_of not if 2drop drop ret end let n text:str in
                        text.len n < if ret end
                        c s type text.ptr n came
                        text.ptr n + all.ptr - s.at!
                    end
                end
            end
        again
    end
end

# Takes what has come.
[* | c:Client] -> [*]
word take
    65536 halloc 0 let c:Client buf n in
        defer buf hfree end
        c.ssl@ SSL_handle_events drop
        begin
            c.ssl@ 1 SSL_accept_stream let ssl in
                ssl 0 == if break end
                c ssl ssl SSL_get_stream_id stream_new drop
            end
        again
        c.streams@ let s:Stream in
            while s c.deaf@ not and do
                while s.over@ s.id@ 2 band 0 != s.id@ 1 band 0 == and or not do
                    s.ssl@ buf 65536 &n SSL_read_ex 0 > if s.in@ buf n strbuf_append s.in! c s look continue end
                    s.ssl@ 0 SSL_get_error let why in
                        why 6 == if c s.id@ "." tell 1 s.over!
                        elif why 2 != if
                            1 s.over!
                            s.ssl@ SSL_get_stream_read_state 5 == if
                                0 let code in
                                    s.ssl@ &code SSL_get_stream_read_error_code drop
                                    c s.id@ "!" tell c.told@ code 256 - strbuf_append_int c.told!
                                end
                            end
                        end
                    end
                    break
                end
                s.next@ s!
            end
        end
        ERR_clear_error
        c.over@ not if
            buf 40 memzero
            c.ssl@ buf 40 SSL_get_conn_close_info 1 == if
                1 c.over!
                c -1 "closed " tell
                # (a mistake of QUIC itself is told as it is)
                buf 32 + u32@ 2 band let of_quic in
                    of_quic if c.told@ "q" strbuf_append c.told! end
                    c.told@ buf @ of_quic not if 256 - end strbuf_append_int c.told!
                end
            end
        end
    end
end

# The client forgets a stream that is freed.
[*, c:Client | s:Stream] -> [*]
word stream_drop
    let c:Client s:Stream in
        c.streams.addr while dup @ s != do @ Stream.next.addr end s.next@ !
        s.in@ strbuf_free s hfree
    end
end

# Takes what comes until it was told `until`, the server closes, or so long has gone by.
[*, c:Client, until:str | ms:int] -> [*]
word listen
    1000000 * monotonic_ns + let c:Client until_:str end_ in
        begin
            c take
            until_ nip and-if c.told@ strbuf_str until_ contains? end if ret end
            c.over@ monotonic_ns end_ >= or if ret end
            a_while
        again
    end
end

# A connection of its own: opens the control stream (not when the lines begin with !) and
# sends these frames; what comes back.
[*, lines:str | ms:int] -> [* | told:str]
word asked_for
    client_new let lines:str ms c:Client in
        defer c client_free end
        lines "!" starts_with? if 1 lines.ptr+! -1 lines.len+! else c "2 0 - #000400" frames end
        c lines frames
        c "" ms listen
        c.told@ strbuf_str str_copy
    end
end

[* | lines:str] -> [* | told:str]
word asked 300 asked_for end

[*, got:str | want:str] -> [*]
word told_is
    let got:str want:str in got want assert-str= got str_free end
end
