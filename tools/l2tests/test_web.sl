# web/routes.sl: which word answers which address, with which values, what a request that
# no line answers gets, forms, cookies and requests from other sites; and the errors
# of wrong routes, at their place.
#
#   tools/l2tests/run.sh tools/l2tests/test_web.sl

import ./support.sl
import web/routes.sl
import web/multipart.sl
import core/linux.sl
import process.sl

# ---------------------------------------------------------------------------
#  A site
# ---------------------------------------------------------------------------

page hello-page(name:str)
    <p title="{name}">Hello {name}</p>
end

[* | x:HttpExchange] -> [*]
word home "home" resp_write end

[*, x:HttpExchange | name:str] -> [*]
word hello let x:HttpExchange name:str in name x resp_html hello-page end end

[*, x:HttpExchange, a:str | b:str] -> [*]
word two let x:HttpExchange a:str b:str in x "two " resp_write x a resp_write x "|" resp_write x b resp_write end end

[*, x:HttpExchange | n:int] -> [*]
word number let x:HttpExchange n in x "number " resp_write x resp_buffer n strbuf_append_int drop end end

[* | x:HttpExchange] -> [*]
word newest "newest" resp_write end

[*, x:HttpExchange | path:str] -> [*]
word rest let x:HttpExchange path:str in x "rest " resp_write x path resp_write end end

[* | x:HttpExchange] -> [*]
word readme "readme" resp_write end

[* | x:HttpExchange] -> [*]
word asked
    let x:HttpExchange in
        x "q" req_param let q:str found in x found if q else "none" end resp_write end
    end
end

[* | x:HttpExchange] -> [*]
word sent
    let x:HttpExchange in
        x "a" form_field drop let a:str in
            x "b" form_field drop let b:str in x a resp_write x "|" resp_write x b resp_write end
        end
    end
end

[* | x:HttpExchange] -> [*]
word cookies
    let x:HttpExchange in
        x "b" req_cookie let v:str found in x found if v else "none" end resp_write end
        x "one" "1" 0 resp_cookie x "two" "2" 60 resp_cookie x "three" "" -1 resp_cookie
    end
end

[*, x:HttpExchange | n:int] -> [*]
word changed let x:HttpExchange n in x "changed" resp_write end end

# Each part of a form with files: [name file TYPE FILE: its content].
[* | x:HttpExchange] -> [*]
word taken
    let x:HttpExchange in
        x multipart_open 7 alloc let m:Multipart buf in
            defer buf 7 free end
            while m multipart_next do
                x "[" resp_write x m.name@ resp_write
                m.is_file@ if x " file " resp_write x m.type@ resp_write x " " resp_write x m.file_name@ resp_write end
                x ": " resp_write
                m.name@ "small" streq if x m 5 multipart_text resp_write
                elif m.name@ "skip" streq not if begin m buf 7 multipart_read let n in n 0 == if break end x buf n resp_write end again end
                x "]" resp_write
            end
        end
    end
end

routes site
    # it's in any order
    GET    /{a}/{b}             two
    GET    /                    home
    GET    /hello/{name}        hello
    GET    /n/{id:int}          number
    GET    /n/new               newest
    PUT    /n/{id:int}          changed
    DELETE /n/{id:int}          changed
    GET    /f/{path...}         rest
    GET    /f/README            readme
    GET    /ask                 asked
    POST   /send                sent
    PATCH  /send                sent
    POST   /files               taken
    GET    /cookies             cookies
end

global the_port
global the_server_pid

before-all
    http_server_new let s:HttpServer in
        s "127.0.0.1" 0 &site http_listen_new let l:HttpListener in
            l http_listener_open 0 assert=
            l http_listener_port the_port!
        end
        fork 0 assert= let pid in
            pid 0 == if
                # (it does not outlive its test: PR_SET_PDEATHSIG)
                1 SIGKILL 0 0 0 syscall.prctl drop
                s http_run exit
            end
            pid the_server_pid!
        end
    end
end

after-all
    the_server_pid @ 0 > if the_server_pid @ SIGTERM kill ignore the_server_pid @ wait_code drop end
end

# The answer to a request: its first line, more header lines, a body.
[*, line:str, headers:str | body:str] -> [* | answer:str]
word ask
    1024 strbuf_new INADDR_LOOPBACK the_port @ tcp_connect 0 assert= let line:str headers:str body:str sb fd:Fd in
        defer fd sock_close end
        sb line strbuf_append " HTTP/1.1\r\nHost: here:80\r\nConnection: close\r\nContent-Length: " strbuf_append body.len strbuf_append_int
        "\r\n" strbuf_append headers strbuf_append "\r\n" strbuf_append body strbuf_append drop
        fd sb strbuf_str sock_send_all ignore
        sb strbuf_reset drop
        while fd 2000 sock_readable? do
            sb 65536 strbuf_reserve drop
            fd sb strbuf_data sb strbuf_len + 65536 syscall.read
            dup 0 <= if drop break end
            sb 8 + swap +!
        end
        sb strbuf_detach
    end
end

[* | answer:str] -> [* | status:int]
word status_of drop 9 + 3 parse_int drop end

# What follows the first part of the text that is that.
[*, s:str | part:str] -> [* | rest:str]
word after_first
    let s:str part:str in
        s part index_of part.len + let i in s.ptr i + s.len i - end
    end
end

test-each "an address and its word"
    ( "GET /" 200 "home" )
    ( "GET /?a=b" 200 "home" )
    ( "GET /x/y" 200 "two x|y" )
    ( "GET /x%20%2f/%C3%A9?q" 200 "two x /|é" )
    ( "GET /a+b/c" 200 "two a+b|c" )
    ( "GET /hello/%3Cb%3E" 200 "<p title=\"&lt;b&gt;\">Hello &lt;b&gt;</p>" )
    ( "GET /n/42" 200 "number 42" )
    ( "GET /n/0" 200 "number 0" )
    ( "GET /n/007" 200 "two n|007" )
    ( "GET /n/new" 200 "newest" )
    ( "GET /n/news" 200 "two n|news" )
    ( "GET /n/1234567890123456789" 200 "two n|1234567890123456789" )
    ( "PUT /n/1" 200 "changed" )
    ( "GET /f/README" 200 "readme" )
    ( "GET /f/a/b%2Fc/" 200 "rest a/b/c/" )
    ( "GET /f/" 200 "rest " )
    ( "GET /ask?p=1&q=a+b%26&q=2" 200 "a b&" )
    ( "GET /ask?q" 200 "" )
    ( "GET /ask?q=" 200 "" )
    ( "GET /ask?qq=1" 200 "none" )
    ( "GET /f" 404 "404 Not Found\n" )
    ( "GET //x" 404 "404 Not Found\n" )
    ( "GET /x/" 404 "404 Not Found\n" )
    ( "GET /x/y/z" 404 "404 Not Found\n" )
    ( "GET /1/2/3/4/5/6/7/8/9/1/2/3/4/5/6/7/8/9/1/2/3/4/5/6/7/8/9/1/2/3/4/5/6/7/8/9" 404 "404 Not Found\n" )
    ( "GET /x/%zz" 400 "400 Bad Request\n" )
    ( "GET /x/%00" 400 "400 Bad Request\n" )
    ( "GET /ask?q=%4" 400 "400 Bad Request\n" )
    let line:str status body:str in
        line "" "" ask let got:str in
            got status_of status assert=
            got "\r\n\r\n" after_first body assert-str=
        end
    end
end

test "methods"
    "POST /n/7" "" "" ask let got:str in
        got status_of 405 assert=
        got "\r\nAllow: GET, HEAD, PUT, DELETE, OPTIONS\r\n" assert-contains
    end
    "OPTIONS /send" "" "" ask let got:str in
        got status_of 204 assert=
        got "\r\nAllow: POST, PATCH, OPTIONS\r\n" assert-contains
    end
    "HEAD /n/7" "" "" ask let got:str in
        got status_of 200 assert=
        got "\r\nContent-Length: 8\r\n" assert-contains
        got "\r\n\r\n" ends_with? assert-true
    end
    "GET /send" "" "" ask status_of 405 assert=
end

test-each "a form"
    ( "Content-Type: application/x-www-form-urlencoded\r\n" "a=1+2&b=%C3%A9%3d" 200 "1 2|é=" )
    ( "Content-Type: Application/X-WWW-Form-Urlencoded; charset=utf-8\r\n" "b=x" 200 "|x" )
    ( "" "a=1" 415 "415 Unsupported Media Type\n" )
    ( "Content-Type: application/json\r\n" "{}" 415 "415 Unsupported Media Type\n" )
    ( "Content-Type: application/x-www-form-urlencoded\r\nSec-Fetch-Site: same-origin\r\n" "a=1" 200 "1|" )
    ( "Content-Type: application/x-www-form-urlencoded\r\nSec-Fetch-Site: none\r\n" "a=1" 200 "1|" )
    ( "Content-Type: application/x-www-form-urlencoded\r\nSec-Fetch-Site: cross-site\r\n" "a=1" 403 "403 Forbidden\n" )
    ( "Content-Type: application/x-www-form-urlencoded\r\nSec-Fetch-Site: same-site\r\n" "a=1" 403 "403 Forbidden\n" )
    ( "Content-Type: application/x-www-form-urlencoded\r\nOrigin: http://HERE:80\r\n" "a=1" 200 "1|" )
    ( "Content-Type: application/x-www-form-urlencoded\r\nOrigin: http://here\r\n" "a=1" 403 "403 Forbidden\n" )
    ( "Content-Type: application/x-www-form-urlencoded\r\nOrigin: null\r\n" "a=1" 403 "403 Forbidden\n" )
    let headers:str sent:str status body:str in
        "POST /send" headers sent ask let got:str in
            got status_of status assert=
            got "\r\n\r\n" after_first body assert-str=
        end
    end
end

const FORM "Content-Type: multipart/form-data; boundary=XbX\r\n"
const PART "--XbX\r\nContent-Disposition: form-data; name="

test-each "a form with files"
    ( "" "a\r\n\r\n1\r\n--XbX--\r\n" 200 "[a: 1]" )
    ( "" "\"a\"\r\n\r\n1\r\n--XbX\r\nContent-Type: x/y\r\nContent-Disposition: form-data; filename=\"n;=.txt\"; name=f\r\n\r\nq\r\n--Xb\r\n\r\n--XbX--" 200 "[a: 1][f file x/y n;=.txt: q\r\n--Xb\r\n]" )
    ( "" "\"a\\\"b\"; filename=\"\"\r\n\r\n\r\n--XbX--" 200 "[a\"b file  : ]" )
    ( "" "skip\r\n\r\nmuch of it\r\n--XbX\r\n\r\nno head\r\n--XbX--\r\nafter it" 200 "[skip: ][: no head]" )
    ( "" "small\r\n\r\n12345\r\n--XbX--" 200 "[small: 12345]" )
    ( "" "small\r\n\r\n123456\r\n--XbX--" 413 "413 Content Too Large\n" )
    ( "" "skip\r\n\r\nit ends\r\n--Xb" 400 "400 Bad Request\n" )
    ( "" "skip\r\n\r\nit ends\r\n--XbX?\r\n" 400 "400 Bad Request\n" )
    ( "" "skip\r\n" 400 "400 Bad Request\n" )
    ( "Content-Type: multipart/form-data\r\n" "a" 400 "400 Bad Request\n" )
    ( "Content-Type: application/x-www-form-urlencoded\r\n" "a" 415 "415 Unsupported Media Type\n" )
    let headers:str form:str status body:str in
        "POST /files" headers.len if headers else FORM end PART form str_cat ask let got:str in
            got status_of status assert=
            got "\r\n\r\n" after_first body assert-str=
        end
    end
end

# (more than is kept of it, with what looks like the line between two parts all over)
test "a large file in a form"
    200000 strbuf_new let sb in
        while sb strbuf_len 150000 < do sb "\r\n--XbY\r\n--Xb\r\r\n-" strbuf_append drop end
        sb strbuf_detach
    end let file:str in
        "POST /files" FORM PART "f; filename=x\r\n\r\n" str_cat file str_cat "\r\n--XbX--" str_cat ask let got:str in
            got status_of 200 assert=
            got "\r\n\r\n" after_first let body:str in
                body.len file.len 13 + assert=
                body file contains? assert-true
            end
        end
    end
end

test "cookies"
    "GET /cookies" "Cookie: a=1; b=x=y; bb=2\r\n" "" ask let got:str in
        got "\r\n\r\nx=y" ends_with? assert-true
        got "\r\nSet-Cookie: one=1; Path=/; HttpOnly; SameSite=Lax\r\n" assert-contains
        got "\r\nSet-Cookie: two=2; Path=/; HttpOnly; SameSite=Lax; Max-Age=60\r\n" assert-contains
        got "\r\nSet-Cookie: three=; Path=/; HttpOnly; SameSite=Lax; Max-Age=0\r\n" assert-contains
    end
    "GET /cookies" "Cookie: bb=1\r\n" "" ask "\r\n\r\nnone" ends_with? assert-true
    "GET /cookies" "" "" ask "\r\n\r\nnone" ends_with? assert-true
end

test "a page's headers"
    "GET /hello/a" "" "" ask let got:str in
        got "\r\nContent-Type: text/html; charset=utf-8\r\n" assert-contains
        got "\r\nContent-Security-Policy: default-src 'self'; " assert-contains
    end
end

# ---------------------------------------------------------------------------
#  Errors
# ---------------------------------------------------------------------------

test-each "wrong routes"
    ( "GET /a" "a line is a method, a path and a word" "3:1" )
    ( "GET /a h h" "a line is a method, a path and a word" "3:1" )
    ( "  GTE /a h" "a line starts with GET, POST, PUT, PATCH or DELETE" "3:3" )
    ( "GET a h" "a path starts with /" "3:5" )
    ( "GET /a//b h" "nothing stands between two / of this path" "3:5" )
    ( "GET /a{b} h" "a value is all there is between two /" "3:8" )
    ( "GET /{b}a h" "a value is all there is between two /" "3:9" )
    ( "GET /{b c} h" "a value is {name}, {name:int} or {name...}" "3:6" )
    ( "GET /{b:float} h" "'float' is no type of numbers or texts" "3:7" )
    ( "GET /{b...}/c h" "{name...} is the end of a path" "3:7" )
    ( "GET /a?b h" "a path does not have ? in it" "3:5" )
    ( "GET /%20 h" "a path does not have % in it" "3:5" )
    ( "GET /{b} h\n# it's\nGET /{c} h" "line 3 has these addresses already" "5:1" )
    ( "GET /a h\nPOST /a h\nGET /a h" "line 3 has these addresses already" "5:1" )
    let s:str m:str at:str in
        s compiled
        code 1 assert=
        err "error[routes-invalid]: " m str_cat assert-contains
        err "bad.sl:" at str_cat "\n" str_cat assert-contains
    end
end

test "the word that answers is looked at"
    "GET /{n:int} nosuch" compiled
    code 1 assert= err "bad.sl:3:14" assert-contains err "nosuch" assert-contains
    "GET /{n:int} h" compiled
    code 1 assert= err "bad.sl:3:14" assert-contains
    err "but this line needs one that is [*, HttpExchange | int] -> [*]" assert-contains
    "GET /{n} takes-id" compiled
    code 1 assert= err "bad.sl:3:10" assert-contains
    "GET /{n} gives" compiled
    code 1 assert= err "bad.sl:3:10" assert-contains
    "GET /{n:int} takes-id" compiled
    code 1 assert= err "bad.sl:3:14" assert-contains
    "GET /{n:Id} takes-id\nGET / h" compiled
    code 0 assert= err "" assert-str=
end

[* | lines:str] -> [*]
word compiled
    let s:str in
        "bad.sl" "import web/routes.sl\ntype Id int routes bad\n" s str_cat "\nend\n[* | x:HttpExchange] -> [*]\nword h drop end\n[*, x:HttpExchange | id:Id] -> [*]\nword takes-id 2drop end\n[*, x:HttpExchange | s:str] -> [* | int]\nword gives 2drop drop 1 end\nword main 0 end\n" str_cat write-scratch let p:str in
            scratch l2s-in p cmd_arg "--check" cmd_arg run
        end
    end
end

test-each "the addresses in pages: each has a line"
    ( "<a href=\"/\">x</a><a href=\"/a\">x</a><a href=\"/a?b=c#d\">x</a>" "" "" )
    ( "<a href=\"/n/7\">x</a><a href=\"/n/{n}\">x</a><a href=\"/{s}\">x</a><a href=\"{s}\">x</a>" "" "" )
    ( "<a href=\"/f/b/c\">x</a><a href=\"/f/{s}/c\">x</a><img src=\"/a\" alt=\"\">" "" "" )
    ( "<a href=\"https://a.org/b\">x</a><a href=\"//a.org/b\">x</a><a href=\"b\">x</a><a href=\"#b\">x</a>" "" "" )
    ( "<form method=\"post\" action=\"/p\"></form><form method=\"{s}\" action=\"/p\"></form>" "" "" )
    ( "<a href=\"/n{n if}/7{else}/x{end}\">x</a>" "" "" )
    ( "<a href=\"/b\">x</a>" "no line of routes answers GET /b\n" "5:6" )
    ( "<a href=\"/n/x\">x</a>" "no line of routes answers GET /n/x\n" "5:6" )
    ( "<a href=\"/f/{n}/x/y\">x</a><a href=\"/m/{s}\">x</a>" "no line of routes answers GET /m/{}\n" "5:32" )
    ( "<a href=\"/p\">x</a>" "no line of routes answers GET /p (only POST)\n" "5:6" )
    ( "<form action=\"/p\"></form>" "no line of routes answers GET /p (only POST)\n" "5:9" )
    ( "<form method=\"post\" action=\"/a\"></form>" "no line of routes answers POST /a (only GET)\n" "5:23" )
    ( "<img src=\"/b.png\" alt=\"\">" "no line of routes answers GET /b.png\n" "5:8" )
    let s:str m:str at:str in
        "bad.sl" "import web/routes.sl\n[* | x:HttpExchange] -> [*]\nword h drop end\npage p(n:int, s:str)\n  " s str_cat
        "\nend\n[*, x:HttpExchange | n:int] -> [*]\nword hn 2drop end\n[*, x:HttpExchange | s:str] -> [*]\nword hs 2drop drop end\nroutes r\n  GET / h\n  GET /a h\n  GET /n/{n:int} hn\n  POST /p h\n  GET /f/{p...} hs\nend\nword main 0 end\n" str_cat write-scratch let p:str in
            scratch l2s-in p cmd_arg "--check" cmd_arg run
        end
        code 0 assert=
        m.len 0 == if err "" assert-str= ret end
        err "warning[address-unanswered]: " m str_cat assert-contains
        err "bad.sl:" at str_cat "\n" str_cat assert-contains
        scratch l2s-in "bad.sl" cmd_arg "--check" cmd_arg "-W" cmd_arg "no-address-unanswered" cmd_arg run
        err "" assert-str=
    end
end
