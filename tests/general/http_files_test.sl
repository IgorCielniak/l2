# Files and packed answers (stdlib/web/files.sl), asked over real connections.
import stdlib.sl
import web/server.sl
import web/files.sl
import web/http2.sl
import net.sl
import fs.sl
import process.sl
import compress.sl
import fmt.sl
import test.sl

global the_folder
global the_folder_len
global the_port
global the_server_pid

[*] -> [* | path:str]
word folder the_folder @ the_folder_len @ end

const PATTERN "All of this is said again and again. "

[* | x:HttpExchange] -> [*]
word answer
    let x:HttpExchange in
        x req_path let path:str in
            path "/css" streq if x PATTERN "text/css" resp_embedded ret end
            path "/embedded" streq if x the_text @ the_text_len @ "text/css" resp_embedded ret end
            path "/page" streq if x "text/html" resp_type 100 for x PATTERN resp_write end x resp_pack ret end
            path "/picture" streq if x "image/png" resp_type 100 for x PATTERN resp_write end x resp_pack ret end
            path "/packed-before" streq if
                x "text/html" resp_type x "content-encoding" "br" resp_header 100 for x PATTERN resp_write end x resp_pack ret
            end
            path "/short" streq if x "short" resp_write x resp_pack ret end
            path "/typed" streq if
                x "Cache-Control" "public, max-age=60" resp_header x "text/x-own" resp_type x folder "small.txt" resp_from ret
            end
            # (as web/routes.sl gives a path: decoded)
            path "/dots" streq if x folder "../secret" resp_from ret end
            path "/zero" streq if x folder "small.txt\0.html" resp_from ret end
            path "/no-folder" streq if x "/nothing/here" "small.txt" resp_from ret end
            x folder path.ptr 1 + path.len 1 - resp_from
        end
    end
end

global the_text
global the_text_len

# Until files are looked for again.
[*] -> [*]
word seen_anew 150 sleep_ms end

[*, name:str | bytes:str] -> [*]
word put
    let name:str bytes:str in
        folder name path_join let p:str in p bytes file_write 0 assert= p str_free end
    end
end

# (`to` ends with a 0)
[*, to:str | name:str] -> [*]
word links_to
    folder 2swap path_join let to:str p:str in
        to.ptr p "\0" str_cat drop syscall.symlink 0 assert=
    end
end

[*] -> [*]
word begin_server
    "l2files" mkdtemp 0 assert= let top:str in
        top "pub" path_join the_folder_len! the_folder!
        folder mkdir 0 assert=
        top "secret" path_join "the secret" file_write 0 assert=
    end
    4096 strbuf_new let sb in
        100 for sb PATTERN strbuf_append drop end
        sb strbuf_detach the_text_len! the_text!
    end
    "small.txt" "0123456789" put
    "text.CSS" the_text @ the_text_len @ put
    "data.bin" the_text @ the_text_len @ put
    "with space.txt" "spaced" put
    ".hidden" "hidden" put
    folder "sub" path_join mkdir 0 assert=
    folder "sub/.git" path_join mkdir 0 assert=
    "sub/.git/config" "hidden" put
    "sub/index.html" "<p>the folder's page" put
    folder "empty" path_join mkdir 0 assert=
    "../secret\0" "out" links_to
    "small.txt\0" "in.txt" links_to
    http_server_new let s:HttpServer in
        s http2_serve
        s "127.0.0.1" 0 &answer http_listen_new let l:HttpListener in
            l http_listener_open 0 assert=
            l http_listener_port the_port!
        end
        fork if "no fork" die end let pid in
            pid 0 == if
                # (it does not outlive its test: PR_SET_PDEATHSIG)
                1 SIGKILL 0 0 0 syscall.prctl drop
                "/dev/null\0" drop 1 0 syscall.open 2 syscall.dup2 drop
                s http_run exit
            end
            pid the_server_pid!
        end
    end
end

[*] -> [*]
word end_server
    the_server_pid @ SIGTERM kill ignore
    the_server_pid @ wait_code 0 assert=
    folder path_dir rm_tree ignore
end

# The answer to one request with these header lines (each with its end).
[*, method:str, path:str | lines:str] -> [* | answer:str]
word ask
    INADDR_LOOPBACK the_port @ tcp_connect 0 assert= 1024 strbuf_new let method:str path:str lines:str fd:Fd sb in
        defer fd sock_close end
        fd 0 >= assert-true
        sb method strbuf_append " " strbuf_append path strbuf_append " HTTP/1.1\r\nHost: a\r\nConnection: close\r\n" strbuf_append
        lines strbuf_append "\r\n" strbuf_append drop
        fd sb strbuf_str sock_send_all ignore
        sb strbuf_reset drop
        while fd 5000 sock_readable? do
            sb 65536 strbuf_reserve drop
            fd sb strbuf_data sb strbuf_len + 65536 syscall.read
            dup 0 <= if drop break end
            sb 8 + swap +!
        end
        sb strbuf_detach
    end
end

[* | path:str] -> [* | answer:str]
word got "GET" 2swap "" ask end

[*, path:str | lines:str] -> [* | answer:str]
word got_with let path:str lines:str in "GET" path lines ask end end

const PACKED "Accept-Encoding: br, gzip\r\n"

[*, answer:str | status:int] -> [*]
word status_is
    let answer:str status in answer.ptr 9 + 3 parse_int drop status assert= end
end

[* | answer:str] -> [* | body:str]
word body_of
    let a:str in
        a "\r\n\r\n" index_of 4 + let from in a.ptr from + a.len from - end
    end
end

# A header's value.
[*, answer:str | name:str] -> [* | value:str]
word header_of
    let a:str name:str in
        a "\r\n\r\n" index_of a.len!
        while a.len do
            a '\n' cut_char a! ':' cut_char let key:str value:str in key name streq if value trim ret end end
        end
        ""
    end
end

# Unpacked, it is the long text.
[* | answer:str] -> [*]
word is_packed_text
    let a:str in
        a "Content-Encoding" header_of "gzip" assert-str=
        a "Vary" header_of "Accept-Encoding" assert-str=
        a body_of nip the_text_len @ < assert-true
        a body_of gunzip assert-true the_text @ the_text_len @ assert-str=
    end
end

suite "files"
before-all begin_server end
after-all end_server end

test "a small file"
    "/small.txt" got let a:str in
        a 200 status_is
        a body_of "0123456789" assert-str=
        a "Content-Type" header_of "text/plain; charset=utf-8" assert-str=
        a "Content-Length" header_of "10" assert-str=
        a "Cache-Control" header_of "no-cache" assert-str=
        a "Accept-Ranges" header_of "bytes" assert-str=
        a "Content-Encoding" header_of "" assert-str=
    end
    "HEAD" "/small.txt" "" ask let a:str in a 200 status_is a body_of "" assert-str= a "Content-Length" header_of "10" assert-str= end
    "POST" "/small.txt" "Content-Length: 0\r\n" ask let a:str in a 405 status_is a "Allow" header_of "GET, HEAD" assert-str= end
end

test-each "is not there" ( "/nothing" ) ( "/.hidden" ) ( "/sub/.git/config" ) ( "/out" ) ( "//small.txt" ) ( "/sub//index.html" ) ( "/small.txt/" ) ( "/small.txt/x" ) ( "/empty/" ) ( "/dots" ) ( "/zero" ) ( "/no-folder" )
    got let a:str in a 404 status_is a "secret" contains? assert-false end
end

test "a link that stays inside is followed"
    "/in.txt" got body_of "0123456789" assert-str=
end

test "a folder is its index.html, with a / at the end"
    "/sub/" got let a:str in
        a 200 status_is a body_of "<p>the folder's page" assert-str=
        a "Content-Type" header_of "text/html; charset=utf-8" assert-str=
    end
    "/sub" got let a:str in a 303 status_is a "Location" header_of "./sub/" assert-str= end
    "/sub?a=1" got "Location" header_of "./sub/?a=1" assert-str=
end

test "what the handler said before counts"
    "/typed" got let a:str in
        a "Cache-Control" header_of "public, max-age=60" assert-str=
        a "Content-Type" header_of "text/x-own" assert-str=
        a body_of "0123456789" assert-str=
    end
end

test-each "parts" ( "bytes=0-0" 206 "0" "bytes 0-0/10" ) ( "bytes=2-5" 206 "2345" "bytes 2-5/10" )
    ( "bytes=7-" 206 "789" "bytes 7-9/10" ) ( "bytes=-3" 206 "789" "bytes 7-9/10" ) ( "bytes=-30" 206 "0123456789" "bytes 0-9/10" )
    ( "bytes=5-100" 206 "56789" "bytes 5-9/10" ) ( "bytes=10-" 416 "" "bytes */10" ) ( "bytes=-0" 416 "" "bytes */10" )
    ( "bytes=99999999999999999999999-" 416 "" "bytes */10" )
    ( "bytes=5-2" 200 "0123456789" "" ) ( "bytes=0-1,3-4" 200 "0123456789" "" ) ( "bytes=-" 200 "0123456789" "" )
    ( "bytes=a-b" 200 "0123456789" "" ) ( "lines=1-2" 200 "0123456789" "" ) ( "bytes" 200 "0123456789" "" )
    let range:str status body:str says:str in
        64 strbuf_new "Range: " strbuf_append range strbuf_append "\r\n" strbuf_append strbuf_detach let line:str in
            "/small.txt" line got_with let a:str in
                a status status_is a body_of body assert-str= a "Content-Range" header_of says assert-str=
            end
        end
    end
end

[*, a:str, b:str | c:str] -> [* | s:str]
word joined 128 strbuf_new let a:str b:str c:str sb in sb a strbuf_append b strbuf_append c strbuf_append strbuf_detach end end

test "what the client has is not sent again"
    "/small.txt" got let a:str in
        a "ETag" header_of a "Last-Modified" header_of let mark:str date:str in
            "/small.txt" "If-None-Match: " mark "\r\n" joined got_with let b:str in
                b 304 status_is b body_of "" assert-str= b "ETag" header_of mark assert-str=
            end
            "/small.txt" "If-None-Match: \"x\", W/" mark "\r\n" joined got_with 304 status_is
            "/small.txt" "If-None-Match: *\r\n" got_with 304 status_is
            "/small.txt" "If-Modified-Since: " date "\r\n" joined got_with 304 status_is
            # (the mark is asked first)
            "/small.txt" "If-None-Match: \"x\"\r\nIf-Modified-Since: " date "\r\n" joined got_with 200 status_is
            "/small.txt" "Range: bytes=0-1\r\nIf-Range: " mark "\r\n" joined got_with 206 status_is
            "/small.txt" "Range: bytes=0-1\r\nIf-Range: \"x\"\r\n" got_with 200 status_is
        end
    end
end

test "a text is packed, and once more from what is kept"
    3 for "/text.CSS" PACKED got_with let a:str in a is_packed_text a "Content-Type" header_of "text/css; charset=utf-8" assert-str= end end
    "/text.CSS" got let a:str in
        a "Vary" header_of "Accept-Encoding" assert-str= a "Content-Encoding" header_of "" assert-str=
        a body_of the_text @ the_text_len @ assert-str=
        # (packed or not are two things)
        "/text.CSS" PACKED got_with "ETag" header_of a "ETag" header_of streq assert-false
    end
    "/text.CSS" PACKED "Range: bytes=0-2\r\n" "" joined got_with let a:str in a 206 status_is a body_of "All" assert-str= end
    "/data.bin" PACKED got_with let a:str in a "Content-Encoding" header_of "" assert-str= a "Vary" header_of "" assert-str= end
    "/small.txt" PACKED got_with "Content-Encoding" header_of "" assert-str=
end

test "a changed file is another one"
    "new.txt" the_text @ the_text_len @ put
    "/new.txt" PACKED got_with let a:str in
        a is_packed_text
        "new.txt" the_text @ the_text_len @ 7 - put
        seen_anew
        "/new.txt" PACKED got_with let b:str in
            b body_of gunzip assert-true the_text @ the_text_len @ 7 - assert-str=
            a "ETag" header_of b "ETag" header_of streq assert-false
        end
    end
end

test "a small file that is changed, replaced, taken away and there again"
    "turns.txt" "one" put
    2 for "/turns.txt" got body_of "one" assert-str= end
    "turns.txt" "two" put  seen_anew  "/turns.txt" got body_of "two" assert-str=
    "other.txt" "three" put
    folder "other.txt" path_join folder "turns.txt" path_join rename 0 assert=
    seen_anew  "/turns.txt" got body_of "three" assert-str=
    folder "turns.txt" path_join unlink 0 assert=
    seen_anew  "/turns.txt" got 404 status_is
    "turns.txt" "" put  "/turns.txt" got let a:str in a 200 status_is a body_of "" assert-str= end
end

test "more files than are kept, and large ones"
    300 for i in i "many%d.txt" sprintf let name:str in name name put end end
    2 for
        300 for i in i "/many%d.txt" sprintf let path:str in path got body_of path.ptr 1 + path.len 1 - assert-str= end end
    end
    4096 strbuf_new let sb in
        40 for sb the_text @ the_text_len @ strbuf_append drop end
        sb strbuf_detach let large:str in
            "large.bin" large put
            2 for "/large.bin" got body_of large assert-str= end
            "/large.bin" "Range: bytes=100000-100009\r\n" got_with body_of large.ptr 100000 + 10 assert-str=
        end
    end
end

test "a file that is packed already"
    "own.txt" the_text @ the_text_len @ put
    "own.txt.gz" "not really packed" put
    "/own.txt" PACKED got_with let a:str in a body_of "not really packed" assert-str= a "Content-Encoding" header_of "gzip" assert-str= end
    "/own.txt" got body_of the_text @ the_text_len @ assert-str=
end

test-each "whether packed is wanted" ( "gzip" 1 ) ( "GZIP" 1 ) ( "br, gzip;q=0.5" 1 ) ( "gzip;q=0" 0 ) ( "gzip; q=0.000" 0 ) ( "x-gzip" 0 ) ( "br" 0 ) ( "" 0 )
    let how:str yes in
        "/embedded" "Accept-Encoding: " how "\r\n" joined got_with let a:str in
            a "Content-Encoding" header_of "gzip" streq yes assert=
        end
    end
end

test "bytes of the program"
    2 for "/embedded" PACKED got_with is_packed_text end
    "/embedded" got let a:str in
        a body_of the_text @ the_text_len @ assert-str= a "Content-Type" header_of "text/css" assert-str=
        "/embedded" "If-None-Match: " a "ETag" header_of "\r\n" joined got_with 304 status_is
    end
    "/css" PACKED got_with let a:str in a "Content-Encoding" header_of "" assert-str= a body_of PATTERN assert-str= end
end

test "an answer the handler wrote"
    "/page" PACKED got_with is_packed_text
    "/page" got let a:str in a body_of the_text @ the_text_len @ assert-str= a "Vary" header_of "Accept-Encoding" assert-str= end
    "HEAD" "/page" PACKED ask let a:str in a "Content-Encoding" header_of "gzip" assert-str= a body_of "" assert-str= end
    "/short" PACKED got_with let a:str in a body_of "short" assert-str= a "Content-Encoding" header_of "" assert-str= end
end

test "an answer that is no text, or packed already, stays as it is"
    "/picture" PACKED got_with let a:str in
        a body_of the_text @ the_text_len @ assert-str=
        a "Content-Encoding" header_of "" assert-str=
        a "Vary" header_of "" assert-str=
    end
    "/packed-before" PACKED got_with let a:str in
        a body_of the_text @ the_text_len @ assert-str=
        a "content-encoding" header_of "br" assert-str=
    end
end

# (the kernel cannot say that a `..` stays below the folder while anything is renamed on the
# machine: it is asked again.  Each link is a file of its own, as one that is known is not opened)
test "links up are followed while files are renamed"
    "moved" "x" put folder "steps" path_join mkdir 0 assert=
    "up.txt" "up here" put
    200 for i in "../up.txt\0" "steps/l" i int>str str_cat links_to end
    folder "moved" path_join folder "moved2" path_join let from:str to:str in
        from "\0" str_cat from! to "\0" str_cat to!
        getpid fork ignore let parent child in
            child 0 == if
                # (no longer than the test itself, which may be stopped)
                while getppid parent == do from.ptr to.ptr syscall.rename drop to.ptr from.ptr syscall.rename drop end
                0 exit
            end
            0 let wrong in
                200 for i in
                    "/steps/l" i int>str str_cat got let a:str in a.ptr 9 + 3 "200" streq not if 1 wrong+! end a str_free end
                end
                child SIGKILL kill ignore child wait_code ignore
                wrong 0 assert=
            end
        end
    end
end

test-each "who made the browser ask" ( "cross-site" 0 ) ( "same-site" 0 ) ( "same-origin" 1 ) ( "none" 1 )
    let from:str packed in
        "/page" "Accept-Encoding: gzip\r\nSec-Fetch-Site: " from str_cat "\r\n" str_cat got_with let a:str in
            packed if a is_packed_text else a body_of the_text @ the_text_len @ assert-str= end
        end
    end
end

test-each "types" ( "a.html" "text/html; charset=utf-8" ) ( "A.PNG" "image/png" ) ( "x/y.tar.gz" "application/gzip" )
    ( "x.d/y" "application/octet-stream" ) ( "a.js" "text/javascript; charset=utf-8" ) ( ".svg" "application/octet-stream" ) ( "" "application/octet-stream" )
    let path:str type:str in path http_type_of type assert-str= end
end
