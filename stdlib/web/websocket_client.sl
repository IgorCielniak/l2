# web/websocket_client - the client's end of a WebSocket (RFC 6455), at ws:// addresses
#
#   import web/websocket_client.sl
#
#   "ws://localhost:8080/chat" "" 10000 ws_connect let c:WsClient err in
#       err if err wsc_error eputs 1 exit end
#       c "hello" wsc_send
#       begin
#           c wsc_next let text:str what in
#               what WsEvent.text == if text puts
#               elif what WsEvent.closed == if break end
#           end
#       again
#       c wsc_free
#   end
#
# web/websocket_client_tls.sl's wss_connect takes wss:// addresses too; all else is the same.
#
# The words wait, so in a program with tasks give the connection a thread of its own.  One
# that has more to wait for asks poll or epoll about the connection's c.fd@, and takes what has come with
# wsc_look until that is WsEvent.quiet.
#
# When nothing is heard for a while the server is asked whether it is there still: a
# connection that is gone without a word ends after twice c.ask_ms@.  (Only wsc_next and wsc_look notice.)
#
# Messages are sent and read compressed when the server can do that (permessage-deflate,
# RFC 7692).

import ../stdlib.sl
import ../errno.sl
import ../str.sl
import ../strbuf.sl
import ../net.sl
import ../url.sl
import ../dns.sl
import ../encoding.sl
import ../compress.sl
import ../lang/enum.sl
import ../lang/short_circuit.sl
import client.sl
import websocket_frames.sl

# The answer was no beginning of a WebSocket.
const E_WS_ANSWER -1160
# The server refused: E_WS_STATUS less its status (403: -2403).
const E_WS_STATUS -2000

struct WsClient
    field fd Fd
    field most int                  # bytes of a message: a longer one ends it (16 MiB)
    field quiet_ms int              # wsc_next returns when nothing came for so long; 0: it waits on
    field ask_ms int                # the server is asked when it was quiet for that long (30 s)
    field move_ms int               # the server has to take what is sent within that time (the connect's ms)
    field pack_from int             # a message of so many bytes is sent compressed (200); WS_NEVER: none
    field code int                  # why it was closed: 1000 and up, 1006: without a word
    field reason str                # and what the server said to it
    field data ptr                  # the program's own
    # the library's own
    field link ptr                  # the TLS connection, and the words that read, write and free it
    field link_read ptr(c:WsClient buf:ptr n:int ms:int -> got:int)
    field link_write ptr(c:WsClient a:ptr n:int -> ok:bool)
    field link_free ptr(link:ptr -> )
    field closed bool               # nothing is sent any more
    field gone bool                 # and nothing comes
    field asked bool                # and no answer yet
    field heard int                 # when the last bytes came (monotonic ms)
    field in ptr                    # string buffers: what came,
    field at int                    # (read up to here)
    field out ptr                   # the frame that is sent,
    field message ptr               # the message so far,
    field bye ptr                   # and the reason's text
    field kind int                  # the message's opcode, 0: none has begun
    field packs bool                # the server takes compressed messages
    field packed bool               # the message is compressed
end

const __WSC_PIECE 65536
const __WSC_HEAD_MOST 16384

[*] -> [* | ms:int]
word __wsc_now monotonic_ns 1000000 / end

# ---------------------------------------------------------------------------
#  The connection's bytes
# ---------------------------------------------------------------------------

# Waits ms for one of the events: 1, 0 when none came, -1 when the connection is gone.
[*, fd:Fd, events:int | ms:int] -> [* | n:int]
word _wsc_wait
    let fd events ms in
        __wsc_now ms + let until_ in
            begin
                fd events ms sock_wait let got err in
                    err 0 == if got 0 != ret end
                    err EINTR neg != if -1 ret end
                end
                until_ __wsc_now - 0 max ms!
            again
        end
    end
end

# Reads up to n bytes: how many, 0 when nothing came for ms, -1 when the connection is gone.
[*, c:WsClient, buf:ptr, n:int | ms:int] -> [* | got:int]
word __wsc_read
    let c:WsClient buf n ms in
        c.link_read@ if c buf n ms c.link_read@ call ret end
        c.fd@ 1 ms _wsc_wait dup 0 <= if ret end drop
        c.fd@ buf n sock_recv let got err in err got 0 == or if -1 else got end end
    end
end

# Sends the bytes: 0 when the connection is gone.
[*, c:WsClient, a:ptr | n:int] -> [* | ok:bool]
word __wsc_write
    let c:WsClient a n in
        c.link_write@ if c a n c.link_write@ call ret end
        c.fd@ a n sock_send_all 0 ==
    end
end

# The server is gone: what is sent from here on is dropped.
[* | c:WsClient] -> [*]
word __wsc_gone
    let c:WsClient in
        1 c.gone!
        c.closed@ not if 1 c.closed! 1006 c.code! "" c.reason! end
    end
end

# ---------------------------------------------------------------------------
#  Sending
# ---------------------------------------------------------------------------

[*, c:WsClient, op:int | text:str] -> [*]
word __wsc_frame
    let c:WsClient op text:str in
        c.closed@ if ret end
        c.out@ strbuf_reset op text.len 1 _ws_frame_head text strbuf_append let sb in
            sb strbuf_str let all alln in
                all alln text.len - + let from in
                    from 4 - 4 0 syscall.getrandom drop
                    from text.len from 4 - u32@ _ws_twice _ws_mask drop
                end
                c all alln __wsc_write not if c __wsc_gone end
            end
            # (one large message does not keep its memory)
            sb strbuf_cap __WSC_PIECE 2 * > if sb strbuf_free 256 strbuf_new c.out! end
        end
    end
end

# A message, compressed when the server takes that and it is shorter so.
[*, c:WsClient, op:int | text:str] -> [*]
word __wsc_message
    let c:WsClient op text:str in
        c.closed@ if ret end
        c.packs@ text.len c.pack_from@ >= and if
            text.len 2 / 64 + strbuf_new text 15 _deflate_message let sb in
                defer sb strbuf_free end
                # (its last four bytes are known to the other side)
                sb strbuf_len 4 - text.len < if c op _WS_PACKED bor sb strbuf_data sb strbuf_len 4 - __wsc_frame ret end
            end
        end
        c op text __wsc_frame
    end
end

# Sends a message of text, which has to be UTF-8.  After the end nothing is sent, and nothing
# said about that: wsc_next tells it.
[*, c:WsClient | text:str] -> [*]
word wsc_send let c text:str in c _WS_TEXT text __wsc_message end end

# Sends a message of bytes.
[*, c:WsClient | bytes:str] -> [*]
word wsc_send_bytes let c text:str in c _WS_BINARY text __wsc_message end end

# Ends it: the code (1000: all is well; 4000 to 4999: the program's own) and the reason's
# first 123 bytes are told to the server.
[*, c:WsClient, code:int | reason:str] -> [*]
word wsc_close
    let c:WsClient code reason:str in
        c.closed@ if ret end
        reason.len 123 > if reason.ptr 123 utf8_whole 0 max reason.len! end
        128 blk_alloc let buf in
            defer buf 128 blk_free end
            buf code be16!
            buf 2 + reason memcpy 2drop
            c _WS_CLOSE buf reason.len 2 + __wsc_frame
        end
        c.closed@ not if 1 c.closed! code c.code! "" c.reason! end
    end
end

# ---------------------------------------------------------------------------
#  Reading
# ---------------------------------------------------------------------------

# The server made a mistake: it is told, and that was all.
[*, c:WsClient, code:int | reason:str] -> [* | what:int]
word __wsc_wrong
    let c:WsClient code reason:str in
        c code reason wsc_close
        reason c.reason!
        WsEvent.closed as int
    end
end

# The server said that it is over.
[*, c:WsClient | text:str] -> [* | what:int]
word __wsc_over
    1005 let c:WsClient text:str code in
        text.len 1 == if c 1002 "a goodbye of one byte" __wsc_wrong ret end
        text.len 2 >= if
            text.ptr be16@ code!  text.ptr 2 + text.ptr! text.len 2 - text.len!
            code _ws_code? not if c 1002 "a goodbye with a code that does not exist" __wsc_wrong ret end
            text utf8_valid? not if c 1007 "a reason that is not UTF-8" __wsc_wrong ret end
        end
        c code 1005 == if 1000 else code end "" wsc_close
        c.bye@ strbuf_reset text strbuf_append drop
        code c.code! c.bye@ strbuf_str c.reason!
        WsEvent.closed as int
    end
end

# The message is whole: one of WsEvent.
[* | c:WsClient] -> [* | what:int]
word __wsc_whole
    let c:WsClient in
        c.packed@ if
            0 c.packed!
            c.message@ "\x00\x00\xff\xff" strbuf_append strbuf_str c.most@ _inflate_message let text:str ok in
                ok 0 > if c.message@ strbuf_reset text strbuf_append drop end
                text str_free
                ok 0 < if c 1009 "The message is too long." __wsc_wrong ret end
                ok not if c 1007 "a compressed message that is broken" __wsc_wrong ret end
            end
        end
        c.kind@ 0 c.kind! _WS_BINARY == if WsEvent.binary as int ret end
        c.message@ strbuf_str utf8_valid? not if c 1007 "a text that is not UTF-8" __wsc_wrong ret end
        WsEvent.text as int
    end
end

# A whole frame: one of WsEvent, -1: nothing for the caller yet.
[*, c:WsClient, op:int, last:bool | text:str] -> [* | what:int]
word __wsc_take
    let c:WsClient op last text:str in
        op _WS_CLOSE == if c text __wsc_over ret end
        op _WS_PING == if c _WS_PONG text __wsc_frame -1 ret end
        op _WS_PONG == if -1 ret end
        c.message@ text strbuf_append drop
        last if c __wsc_whole else -1 end
    end
end

# The next frame, when it is there: one of WsEvent, -1: nothing for the caller in it, -2: more bytes
# are needed.
[* | c:WsClient] -> [* | what:int]
word __wsc_look
    let c:WsClient in
        c.in@ strbuf_data c.at@ + c.in@ strbuf_len c.at@ - let p n in
            n 2 < if -2 ret end
            p u8@ 15 band  p u8@ 128 band 0 !=  p 1 + u8@ 127 band  2  p u8@ 0x70 band let op last len used bits in
                bits _WS_PACKED == c.packs@ and op _WS_TEXT == op _WS_BINARY == or and bits 0 == or not if
                    c 1002 "a frame with an extension's bits" __wsc_wrong ret
                end
                p 1 + u8@ 128 band if c 1002 "a server's frame with a mask" __wsc_wrong ret end
                op 8 >= if
                    op _WS_PONG > if c 1002 "a frame of an unknown kind" __wsc_wrong ret end
                    last not len 125 > or if c 1002 "a control frame that is too long or in parts" __wsc_wrong ret end
                elif op _WS_BINARY > if c 1002 "a frame of an unknown kind" __wsc_wrong ret
                elif op _WS_MORE == c.kind@ 0 == == if c 1002 "a part of a message where none may be" __wsc_wrong ret end
                len 126 == if
                    n 4 < if -2 ret end
                    p 2 + be16@ len! 4 used!
                    len 126 < if c 1002 "a length written too long" __wsc_wrong ret end
                elif len 127 == if
                    n 10 < if -2 ret end
                    p 2 + be64@ len! 10 used!
                    len 65536 < if c 1002 "a length written too long" __wsc_wrong ret end
                end
                # (len may be anything: no sum of it)
                op 8 < and-if len c.most@ op _WS_MORE == if c.message@ strbuf_len - end > end if
                    c 1009 "The message is too long." __wsc_wrong ret
                end
                n used - len < if -2 ret end
                op 8 < op _WS_MORE != and if c.message@ strbuf_reset drop op c.kind! bits 0 != c.packed! end
                c.at@ used + len + c.at!
                c op last p used + len __wsc_take
            end
        end
    end
end

# Waits ms for more bytes.
[*, c:WsClient | ms:int] -> [*]
word __wsc_fill
    let c:WsClient ms in
        c.at@ if
            # (what was read goes)
            c.in@ strbuf_data c.in@ strbuf_data c.at@ + c.in@ strbuf_len c.at@ - dup c.in@ 8 + swap ! memmove
            0 c.at!
            c.in@ strbuf_len 0 == c.in@ strbuf_cap __WSC_PIECE 2 * > and if c.in@ strbuf_free 256 strbuf_new c.in! end
        end
        c.in@ __WSC_PIECE strbuf_reserve let sb in
            c sb strbuf_data sb strbuf_len + __WSC_PIECE ms __wsc_read let got in
                got 0 < if c __wsc_gone ret end
                got if sb 8 + got +! __wsc_now c.heard! 0 c.asked! end
            end
        end
    end
end

# What comes until then (monotonic ms; 0: for as long as it takes).
[*, c:WsClient | until:int] -> [*, text:str | what:WsEvent]
word __wsc_until
    0 let c:WsClient until_ ms in
        # (one large message does not keep its memory)
        c.kind@ 0 == c.message@ strbuf_cap __WSC_PIECE 2 * > and if c.message@ strbuf_free 256 strbuf_new c.message! end
        begin
            c.closed@ if c.reason@ WsEvent.closed ret end
            c __wsc_look let what in
                what WsEvent.closed as int == what -1 == or if continue end
                what 0 >= if c.message@ strbuf_str what as WsEvent ret end
            end
            c.heard@ c.ask_ms@ + __wsc_now - ms!
            ms 0 <= if
                c.asked@ if c __wsc_gone continue end
                1 c.asked! __wsc_now c.heard!
                c _WS_PING "" __wsc_frame
                continue
            end
            until_ if until_ __wsc_now - 0 max ms min ms! end
            c ms __wsc_fill
            until_ and-if c.in@ strbuf_len 0 == c.closed@ not and __wsc_now until_ >= and end if "" WsEvent.quiet ret end
            until_ and-if __wsc_now until_ > end if
                # (a part of a frame is there, and no time is left)
                c __wsc_look let what in
                    what -2 == if "" WsEvent.quiet ret end
                    what 0 >= what WsEvent.closed as int != and if c.message@ strbuf_str what as WsEvent ret end
                end
            end
        again
    end
end

# Waits for the next message, or for what else there is to tell: see WsEvent.  The text is
# the message (or, at the end, the reason the server gave), and good until the next call.  After
# WsEvent.closed there is nothing more but that.
[* | c:WsClient] -> [*, text:str | what:WsEvent]
word wsc_next
    let c:WsClient in c c.quiet_ms@ if __wsc_now c.quiet_ms@ + else 0 end __wsc_until end
end

# The next message that is there already, WsEvent.quiet when none is.
[* | c:WsClient] -> [*, text:str | what:WsEvent]
word wsc_look __wsc_now __wsc_until end

# ---------------------------------------------------------------------------
#  Beginning and ending
# ---------------------------------------------------------------------------

[*, sb:ptr, url:ptr, headers:str | key:str] -> [* | sb:ptr]
word __wsc_request
    let sb url headers:str key:str in
        sb "GET " strbuf_append url url_path dup 0 == if 2drop "/" end strbuf_append
        url url_query nip if '?' strbuf_append_char url url_query strbuf_append end
        " HTTP/1.1\r\nHost: " strbuf_append url _http_host
        "\r\nUser-Agent: l2\r\nUpgrade: websocket\r\nConnection: Upgrade\r\nSec-WebSocket-Version: 13\r\nSec-WebSocket-Key: " strbuf_append
        key strbuf_append
        "\r\nSec-WebSocket-Extensions: permessage-deflate; server_no_context_takeover; client_no_context_takeover\r\n" strbuf_append
        headers strbuf_append "\r\n" strbuf_append
    end
end

# The answer's head: a copy, 0 0 when none came in time or it is too long.
[*, c:WsClient | ms:int] -> [* | own head:str]
word __wsc_answer
    __wsc_now over + let c:WsClient ms until_ in
        begin
            c.in@ strbuf_str "\r\n\r\n" index_of let at in
                at 0 >= if at 4 + c.at! c.in@ strbuf_data at 4 + str_copy ret end
            end
            until_ __wsc_now - ms!
            ms 0 <= c.closed@ or c.in@ strbuf_len __WSC_HEAD_MOST > or if 0 0 ret end
            c ms __wsc_fill
        again
    end
end

# One of the value's parts (with a comma between them) is that word.
[*, value:str | word:str] -> [* | bool]
word __wsc_lists?
    let value:str w:str in
        while value.len do value ',' cut_char value! trim w streq_ci if 1 ret end end
        0
    end
end

# What the server said to the offer of compression: 1 when it takes it, 0 when not, -1 when its answer
# was not asked for.
[* | value:str] -> [* | packs:int]
word __wsc_packs
    0 let value:str alone in
        value trim nip 0 == if 0 ret end
        value ';' cut_char value! trim "permessage-deflate" streq_ci not if -1 ret end
        while value.len do
            value ';' cut_char value! trim '=' cut_char 2drop trim match
                ["server_no_context_takeover"] => 1 alone!
                ["client_no_context_takeover" | "server_max_window_bits"] =>
                [_] => -1 ret
            end
        end
        alone if 1 else -1 end
    end
end

# Whether the answer begins the WebSocket that the key asked for.
[*, c:WsClient, head:str | key:str] -> [* | err:Err]
word __wsc_begun
    let c:WsClient head:str key:str in
        head _http_parse_resp if drop E_WS_ANSWER ret end
        let r in
            defer r http_resp_free end
            r http_resp_status 101 != if E_WS_STATUS r http_resp_status - as Err ret end
            r "Upgrade" http_resp_header drop "websocket" __wsc_lists? r "Connection" http_resp_header drop "upgrade" __wsc_lists? and not if E_WS_ANSWER ret end
            key ws_accept_key let accept:str in
                defer accept str_free end
                r "Sec-WebSocket-Accept" http_resp_header drop trim accept streq not if E_WS_ANSWER ret end
            end
            r "Sec-WebSocket-Extensions" http_resp_header drop __wsc_packs let packs in
                packs 0 < if E_WS_ANSWER ret end
                packs c.packs!
            end
        end
        0
    end
end

# The URL's parts and its connection made a WebSocket; secure: the word that puts TLS on it,
# 0 when there is none.
[*, url:ptr, headers:str, ms:int | secure:ptr(c:WsClient url:ptr -> err:Err)] -> [*, own c:WsClient|0 | err:Err]
word __wsc_open
    let url headers:str ms secure in
        url ms _http_dial ?ret let fd:Fd in
            WsClient.size halloc as WsClient let c:WsClient in
                c WsClient.size memzero
                fd c.fd!  16777216 c.most!  30000 c.ask_ms!  ms c.move_ms!  200 c.pack_from!  "" c.reason!
                256 strbuf_new c.in!  256 strbuf_new c.out!  256 strbuf_new c.message!  16 strbuf_new c.bye!
                __wsc_now c.heard!
                secure if
                    c url secure call let err in
                        err if 1 c.gone! c wsc_free err fail-ret end
                    end
                end
                16 halloc let bytes in
                    bytes 16 0 syscall.getrandom drop
                    bytes 16 base64_encode let key:str in
                        defer bytes hfree key str_free end
                        c.out@ url headers key __wsc_request strbuf_str let all alln in
                            c all alln __wsc_write not if c __wsc_gone end
                        end
                        c ms __wsc_answer let head:str in
                            head.ptr 0 == if c.closed@ if E_WS_ANSWER else ETIMEDOUT neg as Err end else c head key __wsc_begun end
                        end
                    end
                end
                let err in
                    err if 1 c.gone! c wsc_free err fail-ret end
                end
                c 0
            end
        end
    end
end

# The WebSocket at a ws:// address (with secure: or a wss:// one).
[*, address:str, headers:str, ms:int | secure:ptr(c:WsClient url:ptr -> err:Err)] -> [*, own c:WsClient|0 | err:Err]
word _wsc_connect
    let address:str headers:str ms secure in
        address url_parse let url in
            url 0 == if EINVAL fail-ret end
            defer url url_free end
            url url_host nip 0 == if EINVAL fail-ret end
            url url_scheme "wss" streq_ci if
                secure 0 == if EPROTONOSUPPORT fail-ret end
                url headers ms secure __wsc_open ret
            end
            url url_scheme "ws" streq_ci not if EPROTONOSUPPORT fail-ret end
            url headers ms 0 __wsc_open
        end
    end
end

# Connects to a ws:// address, waiting ms at each step; headers are lines "Name: value\r\n"
# beside those it always has, such as Sec-WebSocket-Protocol or Origin.  The errors: those of http_fetch, E_WS_ANSWER, and
# E_WS_STATUS less the status the server refused it with.  Free it with wsc_free.
[*, address:str, headers:str | ms:int] -> [*, own c:WsClient|0 | err:Err]
word ws_connect 0 _wsc_connect end

# What an error of ws_connect means.
[* | err:Err] -> [* | text:str]
word wsc_error
    let e in
        e E_WS_STATUS < if "the server refuses a WebSocket there"
        elif e E_WS_ANSWER == if "what answers there is no WebSocket"
        elif e DNS_E_NAME == if "there is no such host"
        elif e -1000 < if "the host's address cannot be found"
        else e strerror end
    end
end

# Ends it, when it is open still (with code 1000), and frees it.  What was sent before
# arrives: the server has 2 seconds to take it.
[* | own c:WsClient] -> [*]
word wsc_free
    let c:WsClient in
        c.gone@ not if
            c 1000 "" wsc_close
            # (bytes of the server's that nobody read would make the kernel drop ours)
            c.link@ 0 == if c.fd@ 1 sock_shutdown ignore end
            __wsc_now 2000 + let until_ in
                begin
                    c.gone@ __wsc_now until_ >= or if break end
                    c.in@ strbuf_reset drop 0 c.at!
                    c until_ __wsc_now - 1 max __wsc_fill
                again
            end
        end
        c.link@ if c.link@ c.link_free@ call end
        c.fd@ close ignore
        c.in@ strbuf_free c.out@ strbuf_free c.message@ strbuf_free c.bye@ strbuf_free
        c hfree
    end
end
