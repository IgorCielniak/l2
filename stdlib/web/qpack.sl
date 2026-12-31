# web/qpack - the headers of HTTP/3, packed and unpacked (RFC 9204)
#
#   sb ":status" "200" HpackKeep.keep qpack_put     # after qpack_begin, which begins a head
#
#   r qpack_open                            # an HpackReader (hpack.sl) with text, memory and most
#   while r qpack_next do r.name@ r.value@ ... end
#   r.wrong@                                # 1: this was no QPACK
#
# As hpack.sl, but the requests of a connection may come in any order, so a table that
# both sides change is of less use and more work: none is kept here, and the other side is
# told so.  What is packed names the headers everyone knows, and has the others in full.

import ../stdlib.sl
import ../hma.sl
import ../str.sl
import ../strbuf.sl
import hpack.sl
import ../lang/short_circuit.sl

# The headers both sides know, 0 to 98.
const __QPACK_KNOWN ":authority
:path /
age 0
content-disposition
content-length 0
cookie
date
etag
if-modified-since
if-none-match
last-modified
link
location
referer
set-cookie
:method CONNECT
:method DELETE
:method GET
:method HEAD
:method OPTIONS
:method POST
:method PUT
:scheme http
:scheme https
:status 103
:status 200
:status 304
:status 404
:status 503
accept */*
accept application/dns-message
accept-encoding gzip, deflate, br
accept-ranges bytes
access-control-allow-headers cache-control
access-control-allow-headers content-type
access-control-allow-origin *
cache-control max-age=0
cache-control max-age=2592000
cache-control max-age=604800
cache-control no-cache
cache-control no-store
cache-control public, max-age=31536000
content-encoding br
content-encoding gzip
content-type application/dns-message
content-type application/javascript
content-type application/json
content-type application/x-www-form-urlencoded
content-type image/gif
content-type image/jpeg
content-type image/png
content-type text/css
content-type text/html; charset=utf-8
content-type text/plain
content-type text/plain;charset=utf-8
range bytes=0-
strict-transport-security max-age=31536000
strict-transport-security max-age=31536000; includesubdomains
strict-transport-security max-age=31536000; includesubdomains; preload
vary accept-encoding
vary origin
x-content-type-options nosniff
x-xss-protection 1; mode=block
:status 100
:status 204
:status 206
:status 302
:status 400
:status 403
:status 421
:status 425
:status 500
accept-language
access-control-allow-credentials FALSE
access-control-allow-credentials TRUE
access-control-allow-headers *
access-control-allow-methods get
access-control-allow-methods get, post, options
access-control-allow-methods options
access-control-expose-headers content-length
access-control-request-headers content-type
access-control-request-method get
access-control-request-method post
alt-svc clear
authorization
content-security-policy script-src 'none'; object-src 'none'; base-uri 'none'
early-data 1
expect-ct
forwarded
if-range
origin
purpose prefetch
server
timing-allow-origin *
upgrade-insecure-requests 1
user-agent
x-forwarded-for
x-frame-options deny
x-frame-options sameorigin"
const __QPACK_KNOWN_N 99

global __qpack_known_made

[* | i:int] -> [* | f:HpackField]
inline word __qpack_known __QPACK_KNOWN __QPACK_KNOWN_N __qpack_known_made _hpack_known end

# ---------------------------------------------------------------------------
#  Unpacking
# ---------------------------------------------------------------------------

# Reads what a head begins with; the text is all of it.
[* | r:HpackReader] -> [*]
word qpack_open
    let r:HpackReader in
        # (how much of the other side's table it needs: there is none, so nothing; then from
        # where in it is counted, which is of no use here, but cannot be before its start)
        r 8 _hpack_number if 1 r.wrong! ret end
        r.text@ nip and-if r.text@ drop u8@ 128 < end if r 7 _hpack_number 0 < else 1 end r.wrong!
    end
end

# Reads the next header, as hpack_next.
[* | r:HpackReader] -> [* | more:bool]
word qpack_next
    let r:HpackReader in
        r.wrong@ r.text@ nip 0 == or if r hpack_end 0 ret end
        r.text@ drop u8@ let c in
            c 0xc0 band 0xc0 == if
                r 6 _hpack_number let i in
                    i 0 >= i __QPACK_KNOWN_N < and if i __qpack_known let f:HpackField in r f.name@ f.value@ _hpack_tell ret end end
                end
            elif c 0xd0 band 0x50 == if
                r 4 _hpack_number let i in
                    i 0 >= i __QPACK_KNOWN_N < and if
                        r 7 0 _hpack_text if let value:str in r i __qpack_known HpackField.name@ value _hpack_tell ret end else 2drop end
                    end
                end
            elif c 0xe0 band 0x20 == if
                r 3 0 _hpack_text if let name:str in
                    r.work@ and-if name.ptr r.work@ strbuf_data == end let coded in
                        r 7 coded _hpack_text if let value:str in
                            coded if r.work@ strbuf_data name.ptr! end
                            r name value _hpack_tell ret
                        end else 2drop end
                    end
                end else 2drop end
            end
            # (the rest are of a table that is not there)
            1 r.wrong!
            r hpack_end
            0
        end
    end
end

# ---------------------------------------------------------------------------
#  Packing
# ---------------------------------------------------------------------------

# The number of the header among those everyone knows and 1, of one with its name
# and 0, or -1 and 0.
[*, name:str | value:str] -> [*, i:int | whole:bool]
word __qpack_find
    -1 let name:str value:str same in
        __QPACK_KNOWN_N for i in
            i __qpack_known let f:HpackField in
                f.name@ name streq if
                    f.value@ value streq if i 1 ret end
                    same 0 < if i same! end
                end
            end
        end
        same 0
    end
end

# Begins a head.
[* | sb:ptr] -> [* | sb:ptr]
word qpack_begin 0 strbuf_append_char 0 strbuf_append_char end

# The header at the end of the buffer; its name is in small letters.
[*, sb:ptr, name:str, value:str | how:HpackKeep] -> [* | sb:ptr]
word qpack_put
    let sb name:str value:str how:HpackKeep in
        how HpackKeep.secret == name value __qpack_find let secret i whole in
            whole secret not and if sb 0xc0 6 i _hpack_put_number ret end
            i 0 >= if sb secret if 0x70 else 0x50 end 4 i _hpack_put_number
            else sb secret if 0x30 else 0x20 end 3 name _hpack_put_text end
            0 7 value _hpack_put_text
        end
    end
end
