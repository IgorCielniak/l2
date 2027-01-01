# web/websocket_frames - what a WebSocket's two ends have in common (RFC 6455): a part of
# web/websocket.sl (the server's end) and web/websocket_client.sl

import ../stdlib.sl
import ../strbuf.sl
import ../encoding.sl
import ../hash.sl
import ../lang/enum.sl

# What ws_next and wsc_next have for their caller.
enum WsEvent
    closed      # it is over; code and reason say why
    text        # a message
    binary
    woken       # ws_wake was called
    quiet       # nothing came for quiet_ms
end

const _WS_MORE 0
const _WS_TEXT 1
const _WS_BINARY 2
const _WS_CLOSE 8
const _WS_PING 9
const _WS_PONG 10

# In a frame's first byte: its message is compressed.
const _WS_PACKED 0x40

# For pack_from.
const WS_NEVER 0x7fffffffffffffff

# A frame's head at the end of the buffer: its kind (with _WS_PACKED when its message is
# compressed), the length of its text and, for a client's (masked), room for the mask's 4 bytes.
[*, sb:ptr, op:int, len:int | masked:bool] -> [* | sb:ptr]
word _ws_frame_head
    let sb op len masked in
        sb op 0x80 bor strbuf_append_char
        masked if 128 else 0 end let bit in
            len 126 < if len bit bor strbuf_append_char
            elif len 65536 < if 126 bit bor strbuf_append_char len 8 shr strbuf_append_char len 255 band strbuf_append_char
            else
                127 bit bor strbuf_append_char
                8 for i in len 56 i 8 * - shr 255 band strbuf_append_char end
            end
        end
        masked if "\0\0\0\0" strbuf_append end
    end
end

# The four bytes of a mask twice.
[* | mask:int] -> [* | mask:int]
word _ws_twice dup 32 shl bor end
wrapping

# Puts the mask (its four bytes twice) on n bytes, or takes it off; the mask for the
# bytes after these.
[*, p:ptr, n:int | mask:int] -> [* | mask:int]
word _ws_mask
    let p n mask in
        while n 8 >= do p p @ mask bxor ! 8 p+! -8 n+! end
        n for i in p i + p i + u8@ mask i 8 * shr 255 band bxor u8! end
        n if mask n 8 * shr mask 64 n 8 * - shl bor else mask end
    end
end
wrapping

# Whether a goodbye may have that code.
[* | code:int] -> [* | bool]
word _ws_code?
    let code in
        code 1000 >= code 1003 <= and  code 1007 >= code 1014 <= and or  code 3000 >= code 4999 <= and or
    end
end

# What the answer has to say to the key, to show that it was understood: a new string.
[* | key:str] -> [*, own addr:ptr | len:int]
word ws_accept_key
    64 strbuf_new -rot strbuf_append "258EAFA5-E914-47DA-95CA-C5AB0DC85B11" strbuf_append 24 alloc let sb digest in
        defer digest 24 free sb strbuf_free end
        sb strbuf_str digest sha1
        digest 20 base64_encode
    end
end
