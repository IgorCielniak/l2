# web/http_head - the head of an HTTP/1.1 request, read strictly
#
#   HttpHead.size alloc as HttpHead let h:HttpHead in
#       h bytes http_head_parse         # 200: h tells what is asked
#       h.method@ h.path@ h.query@      # pieces of `bytes`, nothing is copied
#       h "User-Agent" http_head_field  # value 1, or "" 0
#   end
#
# For servers that face the internet.  Two programs that read one request
# differently (a proxy and a server, say) can be made to disagree on where it
# ends, and what one took for a body is the next request to the other.  So what
# the standard (RFC 9112) lets a server guess at is refused here:
#
# - a line that ends in \n alone, a \r anywhere else, a NUL or another control
#   character
# - blanks before a header's colon, a header that goes on in the next line
# - more than one Host, Content-Length or Transfer-Encoding; a Content-Length
#   that is not digits only; one beside a Transfer-Encoding
# - a Transfer-Encoding other than chunked, or in an HTTP/1.0 request
# - no Host in an HTTP/1.1 request, or one with characters no host has
# - a target that is neither a path nor an http URL, or not plain ASCII
#
# http_head_parse's result is the status to answer with, 200 when all is well,
# or 0 when the head has not ended yet: call it again with more bytes.
# http_head_end alone finds the end, without looking twice at what it has seen.
#
# HTTP/2 and 3 send a head in pieces that are unpacked already: http_head_start,
# http_head_add for each header and http_head_ready read one from these, with the
# same rules.
#
# http_chunks_next takes a chunked body apart, as strictly, in pieces as they
# come.
#
# web/client.sl's words read requests more leniently, for programs on a network of
# their own.

import ../stdlib.sl
import ../str.sl
import ../lang/short_circuit.sl
import spans.sl

# One header: both pieces of the request's bytes, the value without the blanks
# around it.
struct HttpField
    field name str
    field value str
end

# The most headers a request may have.
const HTTP_FIELDS_MAX 64

struct HttpHead
    field method str
    field target str            # as it was sent
    field path str              # up to its '?', still percent-encoded
    field query str             # after it, "" without one
    field host str              # with its port when it was sent, "" without one
    field minor i64             # 1: HTTP/1.1, 0: HTTP/1.0
    field bytes i64             # the head's, with its blank line
    field length i64            # the body's Content-Length, 0 without one
    field chunked bool          # the body comes in chunks, length is 0
    field keep bool             # the client may send another request
    field expects bool          # it waits for "100 Continue" before the body
    field count i64             # how many headers
    field fields HttpField 64
end

# ---------------------------------------------------------------------------
#  Characters
# ---------------------------------------------------------------------------

# The sets of characters are 128 bits, as spans.sl has them.
const __HTTP_TOKEN_LOW 0x3ff6cfa00000000
const __HTTP_TOKEN_HIGH 0x57ffffffc7fffffe

# A character of a method's or a header's name.
[* | c:int] -> [* | bool]
word http_token_char?
    let c in
        c 64 u< if __HTTP_TOKEN_LOW c shr 1 band else c 128 u< if __HTTP_TOKEN_HIGH c 64 - shr 1 band else 0 end end
    end
end

# 1 for a header's name or a method.
[* | text:str] -> [* | bool]
word http_token?
    let text:str in
        text.len 0 > if text __HTTP_TOKEN_LOW __HTTP_TOKEN_HIGH _span text.len == else 0 end
    end
end

# 1 for what a Host header may be: names, addresses, a port.
[* | text:str] -> [* | bool]
word __http_host?
    let text:str in
        text.len 0 > if text 0x2fff7ff200000000 0x47fffffeaffffffe _span text.len == else 0 end
    end
end

# 1 when no byte is a control character (a tab is none here): what may be sent
# as a header's value.
[* | text:str] -> [* | bool]
word http_value? let text:str in text _span_value text.len >= end end

# 1 for what a target may be made of: visible ASCII, no '#'.
[* | text:str] -> [* | bool]
word __http_target?
    let text:str in text 0xfffffff600000000 0x7fffffffffffffff _span text.len >= end
end

# ---------------------------------------------------------------------------
#  Where a head ends
# ---------------------------------------------------------------------------

const HTTP_MORE -1              # not yet
const HTTP_BROKEN -2            # never: a line ends in \n alone

# How many bytes the head at the start of text has, its blank line with them;
# HTTP_MORE or HTTP_BROKEN.  Bytes before `from` were looked at by an earlier
# call and had no end.  One empty line before the request is skipped.
[*, text:str | from:int] -> [* | n:int]
word http_head_end
    let text:str at in
        while at text.len < do
            text.ptr at + text.len at - 10 index_of_byte
            dup 0 < if drop break end
            at + let i in
                i 1 < if HTTP_BROKEN ret end
                text.ptr i + 1 - u8@ 13 != if HTTP_BROKEN ret end
                i 1 > and-if text.ptr i + 2 - u8@ 10 == end if
                    # (a second empty line before any request)
                    i 3 == if HTTP_BROKEN else i 1 + end ret
                end
                i 1 + at!
            end
        end
        HTTP_MORE
    end
end

# ---------------------------------------------------------------------------
#  The request line
# ---------------------------------------------------------------------------

# Splits the target into host (of a whole URL only), path and query: 200 or 400.
[*, h:HttpHead | target:str] -> [* | status:int]
word __http_target
    let h:HttpHead target:str in
        target h.target!
        target __http_target? not if 400 ret end
        target "*" streq if
            h.method@ "OPTIONS" streq not if 400 ret end
            target h.path! 200 ret
        end
        target.len 7 > and-if target.ptr 7 "http://" streq_ci end if
            target.ptr 7 + target.len 7 - target!
            target '/' index_of_byte let slash in
                # ("http://host?q" has no path: nobody sends it)
                slash 0 <= if 400 ret end
                target.ptr slash h.host!
                target.ptr slash + target.len slash - target!
            end
        end
        target "/" starts_with? not if 400 ret end
        target '?' str_cut drop h.query! h.path!
        200
    end
end

# "METHOD TARGET HTTP/1.1", one space between each: 200 or the status to refuse
# it with.
[*, h:HttpHead | line:str] -> [* | status:int]
word __http_request_line
    let h:HttpHead line:str in
        line ' ' str_cut not if 2drop 2drop 400 ret end
        line! h.method!
        h.method@ http_token? not if 400 ret end
        line ' ' str_cut not if 2drop 2drop 400 ret end
        let version:str in
            let target:str in
                version.len 8 != or-if version "HTTP/" starts_with? not end if 400 ret end
                version.ptr 5 + u8@ is_digit? version.ptr 6 + u8@ '.' ==
                version.ptr 7 + u8@ is_digit? and and not if 400 ret end
                version.ptr 5 + u8@ '1' != if 505 ret end
                version.ptr 7 + u8@ '0' != h.minor!
                h.method@ "CONNECT" streq if 501 ret end
                h target __http_target
            end
        end
    end
end

# ---------------------------------------------------------------------------
#  Headers
# ---------------------------------------------------------------------------

# A header's value: the first one's of that name, in any case; "" and 0 when
# there is none.
[*, h:HttpHead | name:str] -> [*, value:str in h | found:bool]
word http_head_field
    let h:HttpHead name:str in
        h.count@ for i in
            i h.fields[] let f:HttpField in
                f.name@ nip name.len == and-if f.name@ name streq_ci end if f.value@ 1 ret end
            end
        end
        "" 0
    end
end

# 1 when a list ("a, b") has the item, in any case.
[*, rest:str | item:str] -> [* | bool]
word __http_list_has?
    let rest:str item:str in
        while rest.len 0 > do
            rest ',' str_cut drop rest!
            trim item streq_ci if 1 ret end
        end
        0
    end
end

# 1 when a header that is a list ("a, b") has the item, in any case, in one of
# its lines.
[*, h:HttpHead, name:str | item:str] -> [* | bool]
word http_head_lists?
    let h:HttpHead name:str item:str in
        h.count@ for i in
            i h.fields[] let f:HttpField in
                f.name@ nip name.len == and-if f.name@ name streq_ci end and-if f.value@ item __http_list_has? end if 1 ret end
            end
        end
        0
    end
end

[* | c:int] -> [* | bool]
inline word __http_blank? dup ' ' == swap '\t' == or end

# The lines "Name: value" from p on, up to the empty one: 200 or the status to refuse them
# with.
[*, h:HttpHead, p:ptr | end_:ptr] -> [* | status:int]
word __http_field_lines
    0 let h:HttpHead p end_ count in
        begin
            end_ p - 2 < if 400 ret end
            p u16@ 0x0a0d == if 200 ret end
            count HTTP_FIELDS_MAX >= if 431 ret end
            count h.fields[] let f:HttpField in
                # (a name ends at the first byte no name has: that has to be its colon)
                p p end_ p - _span_letters + let colon in
                    colon end_ colon - __HTTP_TOKEN_LOW __HTTP_TOKEN_HIGH _span colon+!
                    colon p == or-if colon end_ >= end or-if colon u8@ ':' != end if 400 ret end
                    p colon p - f.name!
                    colon 1 + p!
                end
                # (a value at the first control character: that has to be the line's end)
                p p end_ p - _span_value + let stop in
                    end_ stop - 2 < or-if stop u16@ 0x0a0d != end if 400 ret end
                    while p stop < and-if p u8@ __http_blank? end do 1 p+! end
                    stop let last in
                        while last p > and-if last 1 - u8@ __http_blank? end do 1 last-! end
                        p last p - f.value!
                    end
                    stop 2 + p!
                end
            end
            count 1 + dup count! h.count!
        again
    end
end

# Digits only, few enough to fit: the number and 1.
[* | text:str] -> [*, n:int | ok:bool]
word __http_digits
    let text:str in
        text.len 0 == text.len 18 > or if 0 0 ret end
        0 text.len for i in
            text.ptr i + u8@ '0' - let d in
                d 10 u< not if drop 0 0 ret end
                10 * d +
            end
        end
        1
    end
end

# What the headers say about the message as a whole: 200 or the status to
# refuse it with.
[* | h:HttpHead] -> [* | status:int]
word __http_framing
    # (the headers it is about, each with how often it came; of them the first one counts)
    0 as HttpField 0 0 as HttpField 0 0 as HttpField 0 0 as HttpField 0 0
    let h:HttpHead host:HttpField hosts length:HttpField lengths coding:HttpField codings expect:HttpField close alive in
        h.count@ for i in
            i h.fields[] let f:HttpField in
                f.name@ let name:str in
                    name.len match
                        [4] => name "Host" streq_ci if hosts 0 == if f host! end 1 hosts+! end
                        [14] => name "Content-Length" streq_ci if lengths 0 == if f length! end 1 lengths+! end
                        [17] => name "Transfer-Encoding" streq_ci if codings 0 == if f coding! end 1 codings+! end
                        [6] => expect 0 == and-if name "Expect" streq_ci end if f expect! end
                        [10] => name "Connection" streq_ci if
                                f.value@ "close" __http_list_has? close bor close!
                                h.minor@ 0 == and-if f.value@ "keep-alive" __http_list_has? end if 1 alive! end
                            end
                        [_] =>
                    end
                end
            end
        end

        hosts 1 > hosts 0 == h.minor@ 0 != and or if 400 ret end
        hosts if
            host.value@ __http_host? not if 400 ret end
            # (a whole URL as the target goes before the header)
            h.host@ nip 0 == if host.value@ h.host! end
        end
        h.host@ nip 0 != and-if h.host@ __http_host? not end if 400 ret end

        lengths codings + 1 > if 400 ret end
        lengths if
            length.value@ __http_digits
            not if drop 400 ret end
            h.length!
        end
        codings if
            h.minor@ 0 == if 400 ret end
            coding.value@ "chunked" streq_ci not if 501 ret end
            1 h.chunked!
        end

        h.minor@ 0 != if
            close not h.keep!
            expect if
                expect.value@ "100-continue" streq_ci not if 417 ret end
                1 h.expects!
            end
        else
            alive close not and h.keep!
        end
        200
    end
end

# ---------------------------------------------------------------------------
#  The whole head
# ---------------------------------------------------------------------------

# Reads the head that text starts with, of `bytes` bytes (http_head_end's):
# 200, or the status to refuse it with (400, 417, 431, 501, 505).  What h holds
# are pieces of text: good as long as that is.
[*, h:HttpHead, text:str | bytes:int] -> [* | status:int]
word http_head_read
    let h:HttpHead text:str bytes in
        h HttpHead.fields.offset memzero
        bytes h.bytes!
        text.ptr bytes text!
        text "\r\n" starts_with? if text 2 - swap 2 + swap text! end
        # (every line has its \n, and a \r before it)
        text 10 str_cut drop text! 1 - let line:str in
            line.len 0 == if 400 ret end
            h line __http_request_line dup 200 != if ret end drop
        end
        h text.ptr text.ptr text.len + __http_field_lines dup 200 != if ret end drop
        h __http_framing
    end
end

# http_head_end and http_head_read: 0 when the head has not ended.
[*, h:HttpHead | text:str] -> [* | status:int]
word http_head_parse
    let h:HttpHead text:str in
        text 0 http_head_end let n in
            n HTTP_MORE == if 0 ret end
            n HTTP_BROKEN == if 400 ret end
            h text n http_head_read
        end
    end
end

# ---------------------------------------------------------------------------
#  A head that comes in pieces
# ---------------------------------------------------------------------------

# Begins one: 200 or the status to refuse it with.
[*, h:HttpHead, method:str | target:str] -> [* | status:int]
word http_head_start
    let h:HttpHead method:str target:str in
        h HttpHead.fields.offset memzero
        1 h.minor!
        method h.method!
        method http_token? not if 400 ret end
        method "CONNECT" streq if 501 ret end
        h target __http_target
    end
end

# The next header; the host is one called Host.
[*, h:HttpHead, name:str | value:str] -> [* | status:int]
word http_head_add
    let h:HttpHead name:str value:str in
        h.count@ HTTP_FIELDS_MAX >= if 431 ret end
        name http_token? value http_value? and not if 400 ret end
        h.count@ h.fields[] let f:HttpField in name f.name! value trim f.value! end
        h.count@ 1 + h.count!
        200
    end
end

# All headers are there.
[* | h:HttpHead] -> [* | status:int]
word http_head_ready __http_framing end

# ---------------------------------------------------------------------------
#  Bodies in chunks
# ---------------------------------------------------------------------------

# How far a chunked body has been read.  All zero before its first byte.
struct HttpChunks
    field phase i64             # 0 a size's line, 1 its bytes, 2 the \r\n after
                                # them, 3 the lines after the last one, 4 done
    field left i64              # bytes of the chunk still to come
    field extra i64             # bytes of the last lines so far
end

# The longest line with a chunk's size, and the most of lines after the last.
const HTTP_CHUNK_LINE 256
const HTTP_TRAILER_MAX 4096

# A size's line, without its \r\n: the size, or -1.  What stands after a ';' is
# for nobody here.
[* | line:str] -> [* | n:int]
word __http_chunk_size
    let line:str in
        line http_value? not if -1 ret end
        line ';' str_cut drop 2drop rtrim line!
        line.len 0 == line.len 15 > or if -1 ret end
        0 line.len for i in
            line.ptr i + u8@ hex_digit_value let d in
                d 0 < if drop -1 ret end
                4 shl d +
            end
        end
    end
end

# The next piece of the body from the bytes that have come and were not used
# yet: `used` of them are done with, `piece` is a part of them (it may be ""
# while more is to come).  status: 200 the body is complete, 0 it is not (when
# nothing was used, only more bytes help), 400 it is broken.
[*, c:HttpChunks | text:str] -> [*, piece:str, used:int | status:int]
word http_chunks_next
    let c:HttpChunks text:str in
        0 let used in
            begin
                text.ptr used + text.len used - let rest:str in
                    c.phase@ 4 == if "" used 200 ret end
                    rest.len 0 == if "" used 0 ret end
                    c.phase@ 1 == if
                        rest.len c.left@ min let n in
                            c.left@ n - c.left!
                            c.left@ 0 == if 2 c.phase! end
                            rest.ptr n used n + 0 ret
                        end
                    end
                    rest 10 index_of_byte let i in
                        # (the most a line may have, whether it has ended or not)
                        i 0 < if rest.len else i end
                        c.phase@ 3 == if c.extra@ + HTTP_TRAILER_MAX else HTTP_CHUNK_LINE end
                        > if "" used 400 ret end
                        i 0 < if "" used 0 ret end
                        i 0 == or-if rest.ptr i + 1 - u8@ 13 != end if "" used 400 ret end
                        rest.ptr i 1 - let line:str in
                            i 1 + used+!
                            c.phase@ 2 == if
                                line.len 0 != if "" used 400 ret end
                                0 c.phase!
                            elif c.phase@ 3 == if
                                c.extra@ i 1 + + c.extra!
                                line http_value? not if "" used 400 ret end
                                line.len 0 == if 4 c.phase! end
                            else
                                line __http_chunk_size let n in
                                    n 0 < if "" used 400 ret end
                                    n c.left!
                                    n 0 == if 3 else 1 end c.phase!
                                end
                            end
                        end
                    end
                end
            again
        end
    end
end
