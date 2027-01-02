# http_server: a conversation over a socket

You build a small web server. A browser can show its pages:

```
$ http_server 9000
listening on http://127.0.0.1:9000
GET /
GET /hello
GET /shutdown
served 3 requests, shutting down
```

Here you learn how to write a program that talks to another one, and how to test it: the tests are
the other one, a client. First the two sit in one program with a wire between them, later there is
a real port. There are six steps. You need the tutorials
[Network programs](../tutorials/networking.md) and [Systems programming](../tutorials/systems.md).

## Step 1: an answer for a path

A browser asks for a *path*, such as `/hello`. The answer has three parts: a *status*, `200 OK` when
all is well and `404 Not Found` when there is no such page, the kind of the text, and the text, which
is called the *body*. For a page the kind is `text/html`, for plain text `text/plain`.

Which answer belongs to which path does not depend on sockets. So it is a word of its own.

### To do

<!-- exercise: pages -->

`page` shall leave the three strings for `/` (that is `index_page`) and for `/hello`. All other
paths are not found.

```l2 start
import stdlib.sl
import lang/fill.sl
import web/client.sl
import str.sl
import strbuf.sl
import time.sl

const REQ_CAP 8192

struct Server
    field request ptr       # the request it is at (http_request_new)
    field text ptr          # a strbuf for a page made at runtime
    field served int        # how many requests it has answered
    field running int       # 0 once it shall stop
end

[*] -> [* | s:Server]
word server_new
    Server.size halloc
    Server{ request: REQ_CAP http_request_new  text: 64 strbuf_new  served: 0  running: 1 }
end

[* | s:Server] -> [*]
word server_free
    let s:Server in s.request@ http_request_free s.text@ strbuf_free s hfree end
end

[*] -> [* | html:str]
word index_page
    "<!doctype html>
<html><head><title>L2 HTTP server</title></head>
<body style=\"font-family: sans-serif; max-width: 40em; margin: 3em auto\">
<h1>Hello from L2</h1>
<p>This page is served by a native x86-64 binary compiled from L2,
talking to the kernel through raw syscalls: no libc, no runtime.</p>
<ul>
<li><a href=\"/hello\">/hello</a> plain text</li>
<li><a href=\"/stats\">/stats</a> request counter</li>
<li><a href=\"/echo\">/echo</a> your request, sent back</li>
<li><a href=\"/shutdown\">/shutdown</a> stop the server</li>
</ul>
</body></html>
"
end

# The answer for a path.
[*, s:Server | path:str] -> [*, status:str, kind:str | body:str]
word page
    let s:Server path:str in
        "501 Not Implemented" "text/plain" "to do\n"
    end
end

word main 0 end
```

```l2 tests
import test.sl

test "the pages"
    server_new let s:Server in
        s "/" page let status:str kind:str body:str in
            status "200 OK" assert-str= kind "text/html; charset=utf-8" assert-str=
            body "<!doctype html>" assert-starts-with body "Hello from L2" assert-contains
        end
        s "/hello" page let status:str kind:str body:str in
            status "200 OK" assert-str= kind "text/plain" assert-str= body "Hello from L2!\n" assert-str=
        end
        s server_free
    end
end

test-each "not there" ( "/nope" ) ( "/hello/" ) ( "/Hello" ) ( "" )
    server_new let path:str s:Server in
        s path page let status:str kind:str body:str in
            status "404 Not Found" assert-str= kind "text/plain" assert-str= body "not found\n" assert-str=
        end
        s server_free
    end
end
```

<details>
<summary>Hints</summary>

1. `match` works with strings: `["/hello"] => "200 OK" "text/plain" "Hello from L2!\n"`.
2. `index_page` leaves one string, like a string written there.
3. `[_]` is for all the others.

</details>

<details>
<summary>Solution</summary>

```l2 solution
# The answer for a path.
[*, s:Server | path:str] -> [*, status:str, kind:str | body:str]
word page
    let s:Server path:str in
        path
        match
            ["/"] => "200 OK" "text/html; charset=utf-8" index_page
            ["/hello"] => "200 OK" "text/plain" "Hello from L2!\n"
            [_] => "404 Not Found" "text/plain" "not found\n"
        end
    end
end
```

Worth keeping: find out first what to say, and then how to send it.

</details>

## Step 2: a request over a wire

A client sends lines of text. The first one is the request itself, `GET /hello HTTP/1.1`. Then come
*headers*, a name and a value each, and an empty line ends it all. `http_read` reads that, and
`http_method` and `http_path` are the parts of the first line. `http_respond` sends an answer: it
wants the descriptor, the three strings, and 1.

How does one test that? `SOCK_STREAM socketpair` makes two sockets that are connected with each
other: what is written to one is read from the other. The test holds one end and is the client. Your
word gets the other end and sees no difference to a connection from far away.

### To do

<!-- exercise: handle -->

`handle` shall read a request, count it in `served`, print its method and path, and send the answer.
When `http_read` leaves 0 the request makes no sense: then answer `400 Bad Request`, `text/plain`,
`bad request\n`. But one who sent nothing at all gets nothing.

```l2 start
# Reads a request from the connection, prints its first words, and answers.
[*, s:Server | fd:Fd] -> [*]
word handle 2drop end
```

```l2 tests
import test.sl

# The client: sends the text over a wire and reads what comes back (a new
# string).
[*, s:Server | request:str] -> [* | reply:str]
word ask
    SOCK_STREAM socketpair 0 assert=
    let s:Server request:str here there in
        here request sock_send_all ignore here SHUT_WR sock_shutdown ignore
        s there handle there sock_close
        here fd_read_all ignore
        here sock_close
    end
end

test "a page"
    "GET /hello\n" assert-stdout (
        server_new let s:Server in
            s "GET /hello HTTP/1.1\r\nHost: test\r\n\r\n" ask let reply:str in
                reply "HTTP/1.1 200 OK\r\n" assert-starts-with reply "\r\nContent-Type: text/plain\r\n" assert-contains
                reply "\r\nContent-Length: 15\r\n" assert-contains reply "\r\n\r\nHello from L2!\n" assert-ends-with
                reply str_free
            end
            s.served@ 1 assert=
            s server_free
        end
    )
end

test "one that is not there"
    server_new let s:Server in
        s "GET /x HTTP/1.1\r\n\r\n" ask let reply:str in reply "HTTP/1.1 404 Not Found\r\n" assert-starts-with reply str_free end
        s server_free
    end
end

test "nonsense, and nothing"
    server_new let s:Server in
        s "garbage\r\n\r\n" ask let reply:str in
            reply "HTTP/1.1 400 Bad Request\r\n" assert-starts-with reply "\r\n\r\nbad request\n" assert-ends-with reply str_free
        end
        s "" ask let reply:str in reply "" assert-str= reply str_free end
        s.served@ 0 assert=
        s server_free
    end
end
```

<details>
<summary>Hints</summary>

1. `s.request@ fd http_read not if`, with the answer for nonsense in it, and `ret`. `http_raw` is
   what was read: with a length of 0 there is no answer.
2. The line: `s.request@ http_method write_buf " " write_buf s.request@ http_path puts`.
3. `fd s s.request@ http_path page 1 http_respond ignore`: the descriptor lies below the three
   strings that `page` leaves.

</details>

<details>
<summary>Solution</summary>

```l2 solution
# Reads a request from the connection, prints its first words, and answers.
[*, s:Server | fd:Fd] -> [*]
word handle
    let s:Server fd in
        s.request@ fd http_read not if
            # (one that sent nothing gets no answer)
            s.request@ http_raw nip if fd "400 Bad Request" "text/plain" "bad request\n" 1 http_respond ignore end
            ret
        end
        1 s.served+!
        s.request@ http_method write_buf " " write_buf s.request@ http_path puts
        fd s s.request@ http_path page 1 http_respond ignore
    end
end
```

Worth keeping: what comes over a wire was written by a stranger. Look first whether it makes sense.

</details>

## Step 3: other methods

`GET` is the *method*. There are others. `HEAD` asks for the same answer without the body: a client
wants to know whether there is a page, and how long it is. The headers stay as they are, also
`Content-Length`. `http_respond` leaves the body out when its last argument is 0.

`POST` and the rest are refused with `405 Method Not Allowed`. That answer has to say what is
allowed, in a header `Allow`. `http_respond` cannot do this, so the answer is put together by hand:
`http_response_head` writes the first lines into a string buffer, then come your header, the empty
line and the body, and `http_send` sends it and frees the buffer.

### To do

<!-- exercise: methods -->

Write `refuse_method`, with the header `Allow: GET, HEAD` and the body
`only GET and HEAD are supported\n`. Then let `handle` look at the method.

```l2 start
# The answer to other methods than GET and HEAD, with the header that names
# these.
[* | fd:Fd] -> [*]
word refuse_method drop end
```

```l2 tests
import test.sl

[*, s:Server | request:str] -> [* | reply:str]
word ask
    SOCK_STREAM socketpair 0 assert=
    let s:Server request:str here there in
        here request sock_send_all ignore here SHUT_WR sock_shutdown ignore
        s there handle there sock_close
        here fd_read_all ignore
        here sock_close
    end
end

test "the head alone"
    server_new let s:Server in
        s "HEAD /hello HTTP/1.1\r\n\r\n" ask let reply:str in
            reply "HTTP/1.1 200 OK\r\n" assert-starts-with reply "\r\nContent-Length: 15\r\n" assert-contains
            reply "\r\n\r\n" assert-ends-with reply str_free
        end
        s "GET /hello HTTP/1.1\r\n\r\n" ask let reply:str in reply "Hello from L2!\n" assert-ends-with reply str_free end
        s.served@ 2 assert=
        s server_free
    end
end

test-each "refused" ( "POST" ) ( "DELETE" ) ( "get" )
    server_new let method:str s:Server in
        method " /hello HTTP/1.1\r\n\r\n" str_cat let request:str in
            s request ask let reply:str in
                reply "HTTP/1.1 405 Method Not Allowed\r\n" assert-starts-with reply "\r\nAllow: GET, HEAD\r\n" assert-contains
                reply "\r\nContent-Length: 32\r\n" assert-contains
                reply "\r\n\r\nonly GET and HEAD are supported\n" assert-ends-with reply str_free
            end
            request str_free
        end
        s server_free
    end
end
```

<details>
<summary>Hints</summary>

1. The buffer: `256 strbuf_new "405 Method Not Allowed" "text/plain" body.len http_response_head`.
   Then `"Allow: GET, HEAD\r\n\r\n" strbuf_append body strbuf_append`.
2. `fd` goes below the buffer: `fd 256 strbuf_new ... http_send ignore`.
3. In `handle` a `match` on `s.request@ http_method` has three lines: `"GET"`, `"HEAD"`, `_`.

</details>

<details>
<summary>Solution</summary>

```l2 solution
# The answer to other methods than GET and HEAD, with the header that names
# these.
[* | fd:Fd] -> [*]
word refuse_method
    let fd in
        "only GET and HEAD are supported\n"
        let body:str in
            fd
            256 strbuf_new "405 Method Not Allowed" "text/plain" body.len http_response_head
            "Allow: GET, HEAD\r\n\r\n" strbuf_append body strbuf_append
            http_send ignore
        end
    end
end

# Reads a request from the connection, prints its first words, and answers.
[*, s:Server | fd:Fd] -> [*]
word handle
    let s:Server fd in
        s.request@ fd http_read not if
            # (one that sent nothing gets no answer)
            s.request@ http_raw nip if fd "400 Bad Request" "text/plain" "bad request\n" 1 http_respond ignore end
            ret
        end
        1 s.served+!
        s.request@ http_method write_buf " " write_buf s.request@ http_path puts
        s.request@ http_path
        let path:str in
            s.request@ http_method
            match
                ["GET"] => fd s path page 1 http_respond ignore
                ["HEAD"] => fd s path page 0 http_respond ignore
                [_] => fd refuse_method
            end
        end
    end
end
```

Worth keeping: a refusal should say what would have been right.

</details>

## Step 4: pages that are made when asked for

The pages so far are always the same. `/stats` tells how many requests there were, this one
included. `/echo` sends back what the client sent, all of it: `http_raw`. And `/shutdown` says
`bye\n` and stops the server.

A text that is made anew needs a place. It has to live until it is sent, and somebody has to free
it. Here the server owns one buffer, `text`, that is used again for each request.

Stopping is not a matter of `page`: a `HEAD /shutdown` asks for the page and must not change
anything. So `handle` does it, for `GET`.

### To do

<!-- exercise: stats -->

Write `stats_page`, and add the three paths to `page`. `running` shall become 0 after
`GET /shutdown`.

```l2 start
# Good until the next request.
[* | s:Server] -> [* | text:str]
word stats_page drop "" end
```

```l2 tests
import test.sl

[*, s:Server | request:str] -> [* | reply:str]
word ask
    SOCK_STREAM socketpair 0 assert=
    let s:Server request:str here there in
        here request sock_send_all ignore here SHUT_WR sock_shutdown ignore
        s there handle there sock_close
        here fd_read_all ignore
        here sock_close
    end
end

# The answer to the request is all well and has the body.
[*, s:Server, request:str | body:str] -> [*]
word says
    let s:Server request:str body:str in
        s request ask let reply:str in
            reply "HTTP/1.1 200 OK\r\n" assert-starts-with
            "\r\n\r\n" body str_cat let want:str in reply want assert-ends-with want str_free end
            reply str_free
        end
    end
end

test "it counts"
    server_new let s:Server in
        s "GET /stats HTTP/1.1\r\n\r\n" "requests served: 1\n" says
        s "GET /hello HTTP/1.1\r\n\r\n" "Hello from L2!\n" says
        s "GET /stats HTTP/1.1\r\n\r\n" "requests served: 3\n" says
        s server_free
    end
end

test "it repeats"
    server_new let s:Server in
        s "GET /echo?x=1 HTTP/1.1\r\nHost: me\r\n\r\n" "GET /echo?x=1 HTTP/1.1\r\nHost: me\r\n\r\n" says
        s server_free
    end
end

test "it stops, but not for HEAD"
    server_new let s:Server in
        s "HEAD /shutdown HTTP/1.1\r\n\r\n" "" says s.running@ 1 assert=
        s "GET /shutdown HTTP/1.1\r\n\r\n" "bye\n" says s.running@ 0 assert=
        s server_free
    end
end

test "nothing is left behind"
    halloc_count let before in
        server_new let s:Server in
            5 for s "GET /stats HTTP/1.1\r\n\r\n" ask str_free end
            s server_free
        end
        halloc_count before assert=
    end
end
```

<details>
<summary>Hints</summary>

1. `s.text@ strbuf_reset` empties the buffer and leaves it. Then `strbuf_append` for text and
   `strbuf_append_int` for the number.
2. The buffer can move when it grows. So put it back: `dup s.text! strbuf_str`.
3. In `handle`, after the answer to `GET`: `path "/shutdown" streq if 0 s.running! end`.

</details>

<details>
<summary>Solution</summary>

```l2 solution
# Good until the next request.
[* | s:Server] -> [* | text:str]
word stats_page
    let s:Server in
        s.text@ strbuf_reset "requests served: " strbuf_append s.served@ strbuf_append_int "\n" strbuf_append
        dup s.text! strbuf_str
    end
end

# The answer for a path.
[*, s:Server | path:str] -> [*, status:str, kind:str | body:str]
word page
    let s:Server path:str in
        path
        match
            ["/"] => "200 OK" "text/html; charset=utf-8" index_page
            ["/hello"] => "200 OK" "text/plain" "Hello from L2!\n"
            ["/stats"] => "200 OK" "text/plain" s stats_page
            ["/echo"] => "200 OK" "text/plain" s.request@ http_raw
            ["/shutdown"] => "200 OK" "text/plain" "bye\n"
            [_] => "404 Not Found" "text/plain" "not found\n"
        end
    end
end

# Reads a request from the connection, prints its first words, and answers.
[*, s:Server | fd:Fd] -> [*]
word handle
    let s:Server fd in
        s.request@ fd http_read not if
            # (one that sent nothing gets no answer)
            s.request@ http_raw nip if fd "400 Bad Request" "text/plain" "bad request\n" 1 http_respond ignore end
            ret
        end
        1 s.served+!
        s.request@ http_method write_buf " " write_buf s.request@ http_path puts
        s.request@ http_path
        let path:str in
            s.request@ http_method
            match
                ["GET"] =>
                    fd s path page 1 http_respond ignore
                    path "/shutdown" streq if 0 s.running! end
                ["HEAD"] => fd s path page 0 http_respond ignore
                [_] => fd refuse_method
            end
        end
    end
end
```

Worth keeping: say who owns a text, and how long it is good. Here it is the server, until the next request.

</details>

## Step 5: a real port

Now the server gets a door. `tcp_listen` opens a port and leaves a descriptor, the *listener*.
`tcp_accept` waits until a client comes, and leaves another descriptor, the connection to that one.
Answer, close it, and take the next one. Both can fail, and leave an error on top of the descriptor.

A client can connect and then say nothing. The server would wait for it for ever, and all others
with it. `sock_set_timeout` sets how many milliseconds a connection may be silent.

The test forks: the child is your server, the parent asks with `http_get`. Port 0 means "any free
one", and `sock_local_port` says which it was.

### To do

<!-- exercise: serve -->

`serve` shall answer one client after the other as long as `running` is not 0.

```l2 start
const SILENCE_MS 5000       # a client that sends nothing is given up

# Answers one client after the other until it shall stop.
[*, s:Server | listener:Fd] -> [*]
word serve 2drop end
```

```l2 tests
import test.sl

import process.sl

# A client asks for the path and is given the body.
[*, port:int, path:str | body:str] -> [*]
word get
    let port path:str body:str in
        "http://127.0.0.1:" port int>str str_cat path str_cat http_get let reply err in
            err 0 assert= err if ret end
            reply http_resp_status 200 assert= reply http_resp_body body assert-str=
            reply http_resp_free
        end
    end
end

test "clients one after the other"
    INADDR_LOOPBACK 0 4096 tcp_listen 0 assert=
    let listener in
        listener sock_local_port 0 assert=
        fork 0 assert=
        let port pid in
            pid 0 == if server_new let s:Server in s listener serve s.served@ exit end end
            listener sock_close
            port "/hello" "Hello from L2!\n" get
            port "/stats" "requests served: 2\n" get
            port "/shutdown" "bye\n" get
            # (it has ended by itself, after three)
            pid wait_code 3 assert=
        end
    end
end
```

<details>
<summary>Hints</summary>

1. `while s.running@ do`, and in it `listener tcp_accept`.
2. With an error there is no connection: `if drop 100 sleep_ms continue end`, and after it `let fd in`. The
   pause is for an error that lasts: with no descriptor left, the loop would go round without a stop.
3. Then `fd SILENCE_MS sock_set_timeout ignore`, `s fd handle`, and `fd sock_close`.

</details>

<details>
<summary>Solution</summary>

```l2 solution
# Answers one client after the other until it shall stop.
[*, s:Server | listener:Fd] -> [*]
word serve
    let s:Server listener in
        while s.running@ do
            listener tcp_accept if drop 100 sleep_ms continue end    # (no descriptor is left, say)
            let fd in
                fd SILENCE_MS sock_set_timeout ignore
                s fd handle
                fd sock_close
            end
        end
    end
end
```

Worth keeping: nobody may make the server wait for ever. Each wait for others needs an end.

</details>

## Step 6: the program

What is left is the start and the end. The port may be given as an argument. A port is a number from
1 to 65535; anything else is a mistake, and the user should hear about it.

One more thing about clients: they go away when they like. Writing to a connection that is gone
sends the program a signal, `SIGPIPE`, that ends it. `SIGPIPE signal_ignore` turns that off. The
write then fails, and the next client is served.

### To do

<!-- exercise: main -->

`port_number` shall leave the number, or 0. Then write `main`:

1. Ignore `SIGPIPE`, and find the port: the argument, else `DEFAULT_PORT`.
2. Listen at `INADDR_LOOPBACK`, which only this machine can reach. When that fails, `die` with a
   message: another program may have the port.
3. Print `listening on http://127.0.0.1:PORT`, and serve.
4. At the end close the listener, print `served N requests, shutting down`, and free the server.

Then try it: `l2 run FILE 9000`, and open `http://127.0.0.1:9000/` in a browser.

```l2 start
import process.sl

const DEFAULT_PORT 8080
const BACKLOG 4096

# The port that is meant, 0 when the text is none.
[* | text:str] -> [* | port:int]
word port_number 2drop 0 end
```

```l2 tests
import test.sl

test-each "ports" ( "80" 80 ) ( "1" 1 ) ( "65535" 65535 ) ( "9000" 9000 )
    let text:str want in text port_number want assert= end
end

test-each "none" ( "0" ) ( "65536" ) ( "-1" ) ( "http" ) ( "80x" ) ( "" )
    port_number 0 assert=
end
```

<details>
<summary>Hints</summary>

1. `parse_int` leaves the number and whether it is one.
2. `argc 1 > if 1 arg port_number else DEFAULT_PORT end`.
3. `INADDR_LOOPBACK port BACKLOG tcp_listen`, and then
   `if "could not listen (port already in use?)" die end`. What stays is the listener.

</details>

<details>
<summary>Solution</summary>

```l2 solution
# The port that is meant, 0 when the text is none.
[* | text:str] -> [* | port:int]
word port_number
    parse_int
    let n number in number n 1 >= and n 65535 <= and if n else 0 end end
end

word main
    # (a client that goes away early shall not end the server)
    SIGPIPE signal_ignore ignore
    argc 1 > if 1 arg port_number else DEFAULT_PORT end
    let port in
        port 0 == if "invalid port (expected 1-65535)" die end
        INADDR_LOOPBACK port BACKLOG tcp_listen
        if "could not listen (port already in use?)" die end
        let listener in
            "listening on http://127.0.0.1:" write_buf port puti cr
            server_new
            let s:Server in
                s listener serve
                listener sock_close
                "served " write_buf s.served@ puti " requests, shutting down" puts
                s server_free
            end
        end
    end
    0
end
```

Worth keeping: an error message names what was wrong and what would have been right.

</details>

## The program is done

[examples/http_server.sl](../../examples/http_server.sl) is the same program. Compare it with yours.

What you could add:

- `/hello?name=Ada`: `http_query` is what stands behind the question mark.
- `/time`, with `time.sl`.
- `POST` for something that changes. `http_read_body` reads what the client sends along.
- The project `kvstore` behind it: `GET /KEY` and `PUT /KEY`.

This server has one client at a time. How it goes on:

- [examples/http_server_async.sl](../../examples/http_server_async.sl) is the same server with a task
  for each connection. A slow client then holds up nobody.
- [examples/serve](../../examples/serve/serve.sl) is a server to use: it sends the files of a
  directory, parts of large ones too, to many clients at once, writes a log, and lets no request leave
  the directory. It is too large for a project, but its files `request.sl`, `files.sl` and `pages.sl`
  are good to read after this one.
