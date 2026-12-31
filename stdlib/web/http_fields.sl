# web/http_fields - heads of requests and answers as HTTP/2 and HTTP/3 have them: a list of
# packed headers.  For http2.sl and http3.sl; a program has no use for it alone.
#
# - _http_fields_read reads a request's headers into its exchange, with their rules checked
# - _http_answer_fields gives the headers of an answer to a word that packs them

import ../stdlib.sl
import ../arena.sl
import ../str.sl
import ../strbuf.sl
import http_head.sl
import server.sl
import hpack.sl
import ../lang/short_circuit.sl

# What of a head goes before its headers.
struct __HttpFirst
    field method str
    field scheme str
    field path str
    field authority str
    field seen i64              # which of them came: 1, 2, 4, 8
    field cookie ptr            # a string buffer, 0 without one
end

# One that starts with a ':' ; 0 when there is none of that name, or it came before.
[*, f:__HttpFirst, name:str | value:str] -> [* | ok:bool]
word __http_first
    let f:__HttpFirst name:str value:str in
        0 let bit in
            name ":method" streq if 1 bit! value f.method!
            elif name ":scheme" streq if 2 bit! value f.scheme!
            elif name ":path" streq if 4 bit! value f.path!
            elif name ":authority" streq if 8 bit! value f.authority!
            else 0 ret end
            f.seen@ bit band if 0 ret end
            f.seen@ bit bor f.seen!
        end
        1
    end
end

# Whether it may be a header of HTTP/2 and 3: small letters, none of those that are about a
# connection of HTTP/1.1.
[*, name:str | value:str] -> [* | bool]
word __http_header?
    let name:str value:str in
        name http_token? value http_value? and not if 0 ret end
        name.len for i in name.ptr i + u8@ is_upper? if 0 ret end end
        value.len if
            value.ptr u8@ 33 < value.ptr value.len + 1 - u8@ 33 < or if 0 ret end
        end
        name "te" streq if value "trailers" streq ret end
        name "connection" streq name "transfer-encoding" streq or name "upgrade" streq or
        name "keep-alive" streq or name "proxy-connection" streq or not
    end
end

# What _http_fields_read says beside a status.
const _HTTP_NO_REQUEST -1       # the headers are none of a request
const _HTTP_NOT_PACKED -2       # they could not be unpacked

# Begins a head, once what goes before its headers is there: the status.
[*, h:HttpHead | f:__HttpFirst] -> [* | status:int]
word __http_fields_begin
    let h:HttpHead f:__HttpFirst in
        f.seen@ 7 band 7 != f.path@ nip 0 == or if _HTTP_NO_REQUEST ret end
        h f.method@ f.path@ http_head_start dup 200 != if ret end drop
        f.path@ "/" starts_with? f.path@ "*" streq or not if 400 ret end
        f.seen@ 8 band if h "host" f.authority@ http_head_add else 200 end
    end
end

# Reads a request's headers into the exchange's head: 200, the status to refuse it with, or
# one of the two above.  The reader has its table, text and `most`; `next` is hpack_next
# or qpack_next.  ended: no body comes.  length: what the head says of it, -1: nothing.
[*, x:HttpExchange, r:HpackReader, next:ptr(HpackReader -> bool) | ended:bool] -> [*, length:int | status:int]
word _http_fields_read
    __HttpFirst.size halloc as __HttpFirst let x:HttpExchange r:HpackReader next ended f:__HttpFirst in
        defer f.cookie@ if f.cookie@ strbuf_free end f hfree end
        f __HttpFirst.size memzero
        x.memory@ r.memory!
        x.head@ 0 200 let head:HttpHead begun status in
            # (to its end, whatever it is: the table has to be kept)
            while r next call do
                status _HTTP_NO_REQUEST == r.much@ or if continue end
                r.name@ r.value@ let name:str value:str in
                    name ":" starts_with? if
                        begun value http_value? not or if _HTTP_NO_REQUEST status!
                        elif f name value __http_first not if _HTTP_NO_REQUEST status! end
                        continue
                    end
                    begun not if
                        1 begun!
                        head f __http_fields_begin status!
                        status _HTTP_NO_REQUEST == if continue end
                    end
                    name value __http_header? not if _HTTP_NO_REQUEST status! continue end
                    name "host" streq f.seen@ 8 band and if
                        value f.authority@ streq_ci not if _HTTP_NO_REQUEST status! end
                    elif name "cookie" streq if
                        f.cookie@ if f.cookie@ "; " strbuf_append else 256 strbuf_new end value strbuf_append f.cookie!
                    elif status 200 == if
                        head name value http_head_add status!
                    end
                end
            end
            r.wrong@ if -1 _HTTP_NOT_PACKED ret end
            r.much@ if -1 431 ret end
            begun not status 200 == and if head f __http_fields_begin status! end
            f.cookie@ status 200 == and if head "cookie" x.memory@ f.cookie@ strbuf_str arena_strdup http_head_add status! end
            # (nobody is asked)
            status 200 == and-if head "host" http_head_field nip nip not end if -1 _HTTP_NO_REQUEST ret end
            status 200 == if head http_head_ready status! end
            status 200 != if -1 status ret end
            head "content-length" http_head_field nip nip if head.length@ else -1 end let length in
                ended length 0 > and if -1 _HTTP_NO_REQUEST ret end
                # (a body whose length is not said is read to its end)
                ended not length 0 < and head.chunked!
                1 head.keep!
                length 200
            end
        end
    end
end

[* | name:str] -> [* | how:HpackKeep]
word __http_keep
    let name:str in
        name "set-cookie" streq if HpackKeep.secret ret end
        name "content-length" streq name "etag" streq or name "last-modified" streq or
        name "location" streq or name "content-range" streq or if HpackKeep.once else HpackKeep.keep end
    end
end

# Gives each header of an answer's head, which is as HTTP/1.1 has it, to the word, the
# status first; those that are about a connection of HTTP/1.1 are left out.
[*, x:HttpExchange, head:str, data:ptr | put:ptr(ptr ptr int ptr int HpackKeep -> )] -> [*]
word _http_answer_fields
    let x:HttpExchange head:str data put in
        data ":status" head.ptr 9 + 3 HpackKeep.keep put call
        head '\n' cut_char head! 2drop
        begin
            head '\n' cut_char head! 1 - let line:str in
                line.len 0 <= if break end
                line ':' cut_char let name:str value:str in
                    name "connection" streq_ci name "transfer-encoding" streq_ci or name "keep-alive" streq_ci or not if
                        x.memory@ name arena_strdup to_lower! name!
                        data name value trim name __http_keep put call
                    end
                end
            end
        again
    end
end
