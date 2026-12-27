# request - what a request asks for: its method, path, range and dates
#
# The part of serve that only reads text: no word here opens, reads or
# writes anything, so each is tested beside its definition.  `end test`
# makes a word a test of a build with the test plugin:
#
#   l2s -p test examples/serve/serve.sl --run
#
# and in every other build it is a word nothing calls.

import stdlib.sl
import enum.sl
import str.sl
import strbuf.sl
import encoding.sl
import time.sl
import test.sl

enum Method get head other end

# The answers serve gives.  A member's number is what goes on the wire.
enum Status
    ok 200 partial 206
    moved 301 not_modified 304
    bad_request 400 forbidden 403 not_found 404 not_allowed 405 timeout 408
    bad_range 416 head_too_big 431
    broken 500 busy 503
end

#method_of [*, name:str] -> [* | m:Method]
word method_of
    match
        ["GET"] => Method.get
        ["HEAD"] => Method.head
        [_] => Method.other
    end
end
pure

#status_line [* | s:Status] -> [* | line:str]
# The status as the first line of the answer has it.  There is no [_]
# clause: the compiler names the members that are missing one.
word status_line
    match
        [Status.ok] => "200 OK"
        [Status.partial] => "206 Partial Content"
        [Status.moved] => "301 Moved Permanently"
        [Status.not_modified] => "304 Not Modified"
        [Status.bad_request] => "400 Bad Request"
        [Status.forbidden] => "403 Forbidden"
        [Status.not_found] => "404 Not Found"
        [Status.not_allowed] => "405 Method Not Allowed"
        [Status.timeout] => "408 Request Timeout"
        [Status.bad_range] => "416 Range Not Satisfiable"
        [Status.head_too_big] => "431 Request Header Fields Too Large"
        [Status.broken] => "500 Internal Server Error"
        [Status.busy] => "503 Service Unavailable"
    end
end

# ---------------------------------------------------------------------------
#  Paths
# ---------------------------------------------------------------------------

#segment_status [*, name:str | hidden:flag] -> [* | s:Status]
# Whether a decoded piece of a path may be asked for.  A piece holds no
# slash of its own: one that was written %2F would be a separator to the
# system and none to whoever checked the path.
word segment_status
    let name:str hidden in
        name 0 index_of_byte 0 >= if Status.bad_request ret end
        name '/' index_of_byte 0 >= if Status.bad_request ret end
        name ".." streq if Status.forbidden ret end
        name "." starts_with? hidden not and if Status.not_found ret end
        Status.ok
    end
end

#append_file_path [*, sb, path:str | hidden:flag] -> [*, sb | s:Status]
# The path of a request, from its slash on, as a path under the served
# directory: "/a//b%20c/" gives "a/b c", and "/" gives ".".  When the status
# is not Status.ok what was appended means nothing.  hidden allows names
# that start with a dot.
#
# This is the first of two locks: files.sl opens the result with a call that
# cannot leave the directory whatever the path says.
word append_file_path
    let sb path:str hidden in
        path "/" starts_with? not if sb Status.bad_request ret end
        sb strbuf_len
        let start in
            while path.len 0 > do
                # (the next piece, and what comes after its slash)
                path '/' str_cut drop path!
                url_decode
                let name:str valid in
                    defer name str_free end
                    valid not if sb Status.bad_request ret end
                    # (nothing between two slashes, or a dot: the same place)
                    name.len 0 == name "." streq or if continue end
                    name hidden segment_status
                    dup Status.ok != if sb swap ret end drop
                    sb strbuf_len start != if sb '/' strbuf_append_char drop end
                    sb name strbuf_append drop
                end
            end
            sb strbuf_len start == if sb '.' strbuf_append_char drop end
        end
        sb Status.ok
    end
end

#file_path_is [*, path, path_len, hidden, want:str | status:Status] -> [*]
# Checks append_file_path (want: the path, when the status is Status.ok).
word file_path_is
    let path:str hidden want:str status in
        64 strbuf_new
        let sb in
            defer sb strbuf_free end
            sb path hidden append_file_path nip status assert=
            status Status.ok == if sb strbuf_str want assert-str= end
        end
    end
end

word paths_test
    "/" 0 "." Status.ok file_path_is
    "/a/b.txt" 0 "a/b.txt" Status.ok file_path_is
    "//a/./b//" 0 "a/b" Status.ok file_path_is
    "/a%20b/%C5%82" 0 "a b/ł" Status.ok file_path_is
    "/a+b" 0 "a+b" Status.ok file_path_is
    # out of the directory, however it is written
    "/.." 0 "" Status.forbidden file_path_is
    "/a/../../etc/passwd" 0 "" Status.forbidden file_path_is
    "/%2e%2E/x" 0 "" Status.forbidden file_path_is
    "/.%2e/x" 1 "" Status.forbidden file_path_is
    "/..%2fetc%2fpasswd" 0 "" Status.bad_request file_path_is
    "/a%2Fb" 0 "" Status.bad_request file_path_is
    # a NUL would end the name early in a system call
    "/a.txt%00.png" 0 "" Status.bad_request file_path_is
    "/%" 0 "" Status.bad_request file_path_is
    "/%zz" 0 "" Status.bad_request file_path_is
    "a" 0 "" Status.bad_request file_path_is
    "" 0 "" Status.bad_request file_path_is
    # hidden files, and names that only look like them
    "/.git/config" 0 "" Status.not_found file_path_is
    "/.git/config" 1 ".git/config" Status.ok file_path_is
    "/..." 1 "..." Status.ok file_path_is
    "/a..b" 0 "a..b" Status.ok file_path_is
end test

#append_url [*, sb, path:str] -> [* | sb]
# A file's path as a URL has it: each byte that could mean something there
# percent-encoded, the slashes kept.
word append_url
    let path:str in
        while path.len 0 > do
            path '/' str_cut
            let slash in path! end
            url_encode
            let piece:str in
                piece strbuf_append
                piece str_free
            end
            path.len 0 > if '/' strbuf_append_char end
        end
    end
end

# ---------------------------------------------------------------------------
#  Content types
# ---------------------------------------------------------------------------

#content_type [*, path:str] -> [* | type:str]
# By the name's extension; bytes nobody knows are saved, not shown.
word content_type
    path_ext to_lower
    let ext:str in
        defer ext str_free end
        ext match
            [".html" | ".htm"] => "text/html; charset=utf-8"
            [".css"] => "text/css; charset=utf-8"
            [".js" | ".mjs"] => "text/javascript; charset=utf-8"
            [".json" | ".map"] => "application/json"
            [".txt" | ".md" | ".log" | ".csv" | ".sl" | ".c" | ".h" | ".py" | ".sh"] => "text/plain; charset=utf-8"
            [".xml"] => "text/xml; charset=utf-8"
            [".svg"] => "image/svg+xml"
            [".png"] => "image/png"
            [".jpg" | ".jpeg"] => "image/jpeg"
            [".gif"] => "image/gif"
            [".webp"] => "image/webp"
            [".avif"] => "image/avif"
            [".ico"] => "image/x-icon"
            [".pdf"] => "application/pdf"
            [".wasm"] => "application/wasm"
            [".woff"] => "font/woff"
            [".woff2"] => "font/woff2"
            [".mp3"] => "audio/mpeg"
            [".ogg"] => "audio/ogg"
            [".wav"] => "audio/wav"
            [".flac"] => "audio/flac"
            [".mp4"] => "video/mp4"
            [".webm"] => "video/webm"
            [".zip"] => "application/zip"
            [".gz" | ".tgz"] => "application/gzip"
            [_] => "application/octet-stream"
        end
    end
end

word content_types_test
    "a/page.HTML" content_type "text/html; charset=utf-8" assert-str=
    "photo.jpeg" content_type "image/jpeg" assert-str=
    "notes.tar.gz" content_type "application/gzip" assert-str=
    "Makefile" content_type "application/octet-stream" assert-str=
end test

# ---------------------------------------------------------------------------
#  Ranges: Range: bytes=FIRST-LAST
# ---------------------------------------------------------------------------

# What a Range header asks for: the whole file (there is none, or one that
# is to be ignored), a part of it, or bytes it does not have.
enum Extent whole part outside end

#number? [*, text:str] -> [*, value:int | ok:flag]
# Decimal digits only (parse_int takes signs and 0x too).
word number?
    let text:str in
        text.len 0 == if 0 0 ret end
        text.len for i in
            text.ptr i + u8@ is_digit? not if 0 0 ret end
        end
        text parse_int
    end
end

#read_range [*, range:str | size:int] -> [*, first:int, count:int | e:Extent]
# The bytes of a file of that size the header's value names.  Several
# ranges at once may be answered with the whole file, and are.
word read_range
    let range:str size in
        range "bytes=" strip_prefix not if 2drop 0 size Extent.whole ret end range!
        range '-' str_cut
        let from:str to:str dash in
            dash not if 0 size Extent.whole ret end
            from.len 0 == if
                # (-N: the last N bytes)
                to number? not if drop 0 size Extent.whole ret end
                size min
                dup 0 == if drop 0 size Extent.outside ret end
                size over - swap Extent.part ret
            end
            from number? not if drop 0 size Extent.whole ret end
            let first in
                size 1 -
                to.len 0 > if
                    to number? not if 2drop 0 size Extent.whole ret end
                    dup first < if 2drop 0 size Extent.whole ret end
                    min
                end
                first size >= if drop 0 size Extent.outside ret end
                first - 1 + first swap Extent.part
            end
        end
    end
end

#range_is [*, range:str, first:int, count:int | e:Extent] -> [*]
# Checks read_range for a file of 100 bytes.
word range_is
    let range:str first count extent in
        range 100 read_range extent assert= count assert= first assert=
    end
end

word ranges_test
    "bytes=0-9" 0 10 Extent.part range_is
    "bytes=90-" 90 10 Extent.part range_is
    "bytes=-7" 93 7 Extent.part range_is
    "bytes=-700" 0 100 Extent.part range_is
    "bytes=50-1000" 50 50 Extent.part range_is
    "bytes=99-99" 99 1 Extent.part range_is
    "bytes=100-" 0 100 Extent.outside range_is
    "bytes=-0" 0 100 Extent.outside range_is
    # not understood: the whole file
    "bytes=5-3" 0 100 Extent.whole range_is
    "bytes=0-1,5-6" 0 100 Extent.whole range_is
    "bytes=+1-5" 0 100 Extent.whole range_is
    "bytes=-" 0 100 Extent.whole range_is
    "bytes=99999999999999999999-" 0 100 Extent.whole range_is
    "lines=1-2" 0 100 Extent.whole range_is
    "" 0 100 Extent.whole range_is
end test

# ---------------------------------------------------------------------------
#  Dates: Sun, 06 Nov 1994 08:49:37 GMT
# ---------------------------------------------------------------------------

const HTTP_DATE_LEN 29

#append_http_date [*, sb | seconds:int] -> [* | sb]
word append_http_date "%a, %d %b %Y %H:%M:%S GMT" rot 0 strbuf_append_time end

#digits_at [*, text | n] -> [* | value]
# The number of n digits at text, or -1.
word digits_at number? not if drop -1 end end

#read_http_date [*, text:str] -> [* | seconds:int]
# The Unix time of a date in the form above, the only one that is sent
# today; -1 for any other text.
word read_http_date
    let text:str in
        text.len HTTP_DATE_LEN != if -1 ret end
        text " GMT" ends_with? not if -1 ret end
        "JanFebMarAprMayJunJulAugSepOctNovDec" text.ptr 8 + 3 index_of
        text.ptr 12 + 4 digits_at
        text.ptr 5 + 2 digits_at
        text.ptr 17 + 2 digits_at
        text.ptr 20 + 2 digits_at
        text.ptr 23 + 2 digits_at
        let month year day hour minute second in
            # (the least of them is -1 when one was not read)
            month year min day min hour min minute min second min 0 < if -1 ret end
            year month 3 / 1 + day hour minute second utc>unix
        end
    end
end

word dates_test
    "Sun, 06 Nov 1994 08:49:37 GMT" read_http_date 784111777 assert=
    "Thu, 01 Jan 1970 00:00:00 GMT" read_http_date 0 assert=
    "Sun, 06 Nov 1994 08:49:37 CET" read_http_date -1 assert=
    "Sun, 06 Nov 1994 0x:49:37 GMT" read_http_date -1 assert=
    "Sun, 06 Foo 1994 08:49:37 GMT" read_http_date -1 assert=
    "yesterday" read_http_date -1 assert=
    64 strbuf_new 784111777 append_http_date
    let sb in
        sb strbuf_str "Sun, 06 Nov 1994 08:49:37 GMT" assert-str=
        sb strbuf_free
    end
end test
