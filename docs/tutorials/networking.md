# Networking: a server and a client

This tutorial builds two programs that talk to each other. `guestbook` is an HTTP server
that keeps what visitors write. `guest` is its client. First you see what is under them:
sockets, connections and bytes.

The programs are
[examples/tutorials/guestbook.sl](../../examples/tutorials/guestbook.sl) and
[examples/tutorials/guest.sl](../../examples/tutorials/guest.sl). You need
[strings.md](strings.md) and [errors.md](errors.md).

## A connection

A server *listens* on a port. A client *connects* to the port. The server *accepts* the
connection, and then each side has a file descriptor. What one side writes, the other side
reads. `net.sl` has a word for each step:

| Word | Effect |
|---|---|
| `tcp_listen` | `[*, ip:int, port:int \| backlog:int] -> [*, fd:Fd \| err:Err]`: port 0 takes any free port; `backlog` clients can wait to be accepted (with a small number one more is kept waiting for a second or longer) |
| `sock_local_port` | `[* \| fd:Fd] -> [*, port:int \| err:Err]`: the port it got |
| `tcp_accept` | `[* \| fd:Fd] -> [*, client:Fd \| err:Err]`: waits for the next client |
| `tcp_connect` | `[*, ip:int \| port:int] -> [*, fd:Fd \| err:Err]` |
| `sock_send_all` | `[*, fd:Fd \| data:str] -> [* \| err:Err]` |
| `sock_recv` | `[*, fd:Fd, buf:ptr \| len:int] -> [*, n:int \| err:Err]`: how many bytes came, 0 when the other side closed |
| `sock_close` | `[* \| fd:Fd] -> [*]` |

All but `sock_close` can fail, and leave an error on top. `INADDR_LOOPBACK` is 127.0.0.1, the
machine itself. `127 0 0 1 ipv4` makes the same address.

This program is both sides. `fork` splits it in two processes. The child is the client:

```l2
import stdlib.sl
import net.sl
import process.sl
import bufio.sl
import str.sl

# Sends a line and prints the answer.
[*, fd:Fd, reader:BufReader | line:str] -> [*]
word ask
  let fd reader line:str in
    fd line sock_send_all ignore
    reader br_line if "client: " write_buf puts else 2drop end
  end
end

# Sends two lines, each after the answer to the one before.
[* | port:int] -> [*]
word client
  INADDR_LOOPBACK swap tcp_connect if "cannot connect" die end
  let fd in
    fd 4096 br_new let reader in
      fd reader "hello\n" ask
      fd reader "how are you\n" ask
      fd SHUT_WR sock_shutdown ignore        # nothing more to say
      reader br_free
    end
    fd sock_close
  end
end

# Accepts one client and sends each of its lines back in upper case.
[* | server:Fd] -> [*]
word serve-one
  tcp_accept if "cannot accept" die end
  let fd in
    fd 4096 br_new let reader in
      reader foreach let line:str in
        "server: " write_buf line puts
        line to_upper! 2drop
        fd line sock_send_all ignore
        fd "\n" sock_send_all ignore
      end end
      reader br_free
    end
    fd sock_close
  end
end

word main
  INADDR_LOOPBACK 0 4096 tcp_listen if "cannot listen" die end
  let server in
    fork if "cannot start a process" die end
    let pid in
      pid 0 == if server sock_local_port ignore client 0 exit end
      server serve-one
      pid wait_code ignore
    end
    server sock_close
  end
  0
end
```

```output
server: hello
client: HELLO
server: how are you
client: HOW ARE YOU
```

The connection is a stream of bytes. It has no messages in it. One `sock_recv` may return
half of what the other side sent, or two pieces at once. So both sides must agree where a
message ends. Here it is the end of the line, and the reader of `bufio.sl` puts the lines
together. In HTTP it is an empty line after the headers, and then a length.

`sock_shutdown` with `SHUT_WR` tells the server that no more lines come. Its `foreach` then
ends, as at the end of a file.

### Try it: say hello

<!-- exercise: greet -->

`greet` shall connect to a port of this machine, send the line "hello" with its line break,
and close the connection. The test is the server.

```l2 start
import stdlib.sl
import net.sl

[* | port:int] -> [*]
word greet
  drop
  # your code goes here
end
```

```l2 tests
import test.sl
import bufio.sl

test "a client comes and says hello"
  INADDR_LOOPBACK 0 4096 tcp_listen 0 assert= let server in
    server 200 sock_set_timeout ignore
    server sock_local_port 0 assert= greet
    server tcp_accept let fd err in
      err 0 assert=
      err if ret end
      fd 500 sock_set_timeout ignore
      fd 64 br_new let r in
        r br_line drop "hello" assert-str=
        r br_line 0 assert= 2drop          # nothing more, and closed
        r br_free
      end
      fd sock_close
    end
    server sock_close
  end
end
```

<details>
<summary>Hints</summary>

1. `INADDR_LOOPBACK port tcp_connect` leaves the connection's descriptor and an error. The port
   is on the stack already, so `INADDR_LOOPBACK swap tcp_connect` will do.
2. Give both a name: `let fd err in ... end`. Nobody may be listening: `err if ret end`.
   Then `fd "hello\n" sock_send_all ignore`, and `fd sock_close`.

</details>

<details>
<summary>Solution</summary>

```l2 solution
import stdlib.sl
import net.sl

[* | port:int] -> [*]
word greet
  INADDR_LOOPBACK swap tcp_connect let fd err in
    err if ret end
    fd "hello\n" sock_send_all ignore
    fd sock_close
  end
end
```

Worth keeping: the client connects, the server accepts. After that both sides are alike: each has a
descriptor to write to and to read from.

</details>

### Try it: half a message

<!-- exercise: get-line -->

`get-line` shall leave the first line that comes, as a new string. It works when the line
comes in one piece. But a slow sender's line comes in two, and then half of it is missing.
Mend it.

```l2 start
import stdlib.sl
import net.sl
import bufio.sl
import str.sl

[* | fd:Fd] -> [* | own line:str]
word get-line
  256 alloc let fd:Fd buf in
    defer buf 256 free end
    fd buf 256 sock_recv ignore let n in
      buf n '\n' str_cut drop 2drop str_copy
    end
  end
end
```

```l2 tests
import test.sl
import process.sl
import time.sl

# What get-line makes of two pieces, the second a little later.
[*, first:str | second:str] -> [* | line:str]
word line-of
  SOCK_STREAM socketpair 0 assert= let a:str b:str us:Fd them:Fd in
    fork 0 assert= let pid in
      pid 0 == if
        them a sock_send_all ignore
        b.len if 60 sleep_ms them b sock_send_all ignore end
        0 exit
      end
      them sock_close
      us 1000 sock_set_timeout ignore
      us get-line
      us sock_close
      pid wait_code ignore
    end
  end
end

test "in one piece"
  "hello\n" "" line-of let s:str in s "hello" assert-str= s str_free end
end

test "in two pieces"
  "good mor" "ning\n" line-of let s:str in s "good morning" assert-str= s str_free end
end
```

<details>
<summary>Hints</summary>

1. `sock_recv` gives what has come so far. A loop could go on until there is a line break,
   but a reader of `bufio.sl` does just that.
2. `fd 256 br_new` makes the reader, and `reader br_line` leaves the line and a flag. The
   line lies in the reader's buffer, so copy it with `str_copy` before `br_free`.

</details>

<details>
<summary>Solution</summary>

```l2 solution
import stdlib.sl
import net.sl
import bufio.sl
import str.sl

[* | fd:Fd] -> [* | own line:str]
word get-line
  256 br_new let reader in
    defer reader br_free end
    reader br_line drop str_copy
  end
end
```

Worth keeping: a connection is a stream of bytes. Where a message ends, you have to find
yourself, and a reader does it for lines.

</details>

## A web server

An HTTP request is text: a line `POST / HTTP/1.1`, some headers, an empty line and perhaps
a body. `web/client.sl` reads one and writes the answer:

| Word | Effect |
|---|---|
| `http_request_new` | `[* \| capacity:int] -> [* \| req:ptr]`: room for the request line and the headers |
| `http_read` | `[*, req:ptr \| fd:Fd] -> [* \| ok:bool]` |
| `http_method`, `http_path`, `http_query` | `[* \| req:ptr] -> [* \| text:str]`: views into the request |
| `http_header` | `[*, req:ptr \| name:str] -> [*, value:str \| found:bool]` |
| `http_read_body` | `[*, req:ptr, fd:Fd \| max:int] -> [*, own text:str \| ok:bool]` |
| `http_respond` | `[*, fd:Fd, status:str, type:str, body:str \| with_body:bool] -> [* \| err:Err]` |

`guestbook` answers a `GET` with the entries and a `POST` by adding one. The word for one
request reads almost like that sentence:

```l2
# docs:skip-check (a part of examples/tutorials/guestbook.sl)
# Reads one request and answers it.
[*, req:ptr | fd:Fd] -> [*]
word handle
  let req fd in
    req fd http_read not if fd "400 Bad Request" "bad request\n" answer ret end
    req http_method req http_path "%s %s\n" printf
    req http_path "/" streq not if fd "404 Not Found" "not here\n" answer ret end
    req http_method match
      ["GET"] => fd show-entries
      ["POST"] => req fd add-entry
      [_] => fd "405 Method Not Allowed" "GET or POST\n" answer
    end
  end
end
```

Everything in the request comes from outside. The server does not trust it. `http_read_body`
takes at most `MAX_ENTRY` bytes, an empty entry is refused, and line breaks are removed:

```l2
# docs:skip-check (a part of examples/tutorials/guestbook.sl)
[*, req:ptr | fd:Fd] -> [*]
word add-entry
  let req fd in
    req fd MAX_ENTRY http_read_body not if
      2drop fd "400 Bad Request" "no text, or too much\n" answer ret
    end
    let text:str in
      text trim nip 0 == if
        text str_free fd "400 Bad Request" "an empty entry\n" answer ret
      end
      # (a line break in it would look like two entries)
      text "\n" " " replace text str_free
      entries@ -rot strlist_push entries!
      fd "201 Created" "thank you\n" answer
    end
  end
end
```

The server accepts, handles and closes, for ever:

```l2
# docs:skip-check (a part of examples/tutorials/guestbook.sl)
# Answers clients for ever.
[* | server:Fd] -> [*]
word serve
  MAX_HEAD http_request_new
  let server req in
    begin
      server tcp_accept if drop 100 sleep_ms continue end
      let fd in
        fd 5000 sock_set_timeout ignore       # a client that says nothing
        req fd handle
        fd sock_close
      end
    again
  end
end
```

Three details matter in any server. When `tcp_accept` fails, for want of a descriptor say, the next
call fails at once too: the pause keeps the loop from using a whole processor. `sock_set_timeout`
gives up on a client that connects and stays silent. Without it, one such client would stop the
server for all others. And `main` calls `SIGPIPE signal_ignore`. Otherwise a write to a client that
has gone would end the program.

### Try it: which page

<!-- exercise: page -->

`page` shall find the answer for a path: for "/" the status "200 OK" and the text
"welcome\n", for "/help" "200 OK" and "ask away\n", and for all others "404 Not Found" and
"not here\n". There is only the effect yet. Write the whole word.

```l2 start
import stdlib.sl
import str.sl

[* | path:str] -> [*, status:str | body:str]
```

```l2 tests
import test.sl

test-each "page" ( "/" "200 OK" "welcome\n" ) ( "/help" "200 OK" "ask away\n" )
  ( "/secret" "404 Not Found" "not here\n" ) ( "" "404 Not Found" "not here\n" )
  let path:str status:str body:str in
    path page body assert-str= status assert-str=
  end
end
```

<details>
<summary>Hints</summary>

1. `match` takes strings too, as in `handle` above. Each arm leaves two strings.
2. `match ["/"] => "200 OK" "welcome\n" ... [_] => "404 Not Found" "not here\n" end`.

</details>

<details>
<summary>Solution</summary>

```l2 solution
import stdlib.sl
import str.sl

[* | path:str] -> [*, status:str | body:str]
word page
  match
    ["/"] => "200 OK" "welcome\n"
    ["/help"] => "200 OK" "ask away\n"
    [_] => "404 Not Found" "not here\n"
  end
end
```

Worth keeping: keep what to answer apart from the sending. A word like this one is tested
without any network.

</details>

### Try it: answer one client

<!-- exercise: answer-one -->

`answer-one` shall read one request from the connection and send an answer: "200 OK" and the
path that was asked for, as "text/plain". When the request cannot be read, it shall send
nothing. The request's memory is freed already.

```l2 start
import stdlib.sl
import net.sl
import web/client.sl

[* | fd:Fd] -> [*]
word answer-one
  4096 http_request_new let fd:Fd req in
    defer req http_request_free end
    # your code goes here
  end
end
```

```l2 tests
import test.sl

[* | request:str] -> [* | answer:str]
word told
  SOCK_STREAM socketpair 0 assert= let request:str us:Fd them:Fd in
    us request sock_send_all ignore us SHUT_WR sock_shutdown ignore
    them answer-one them sock_close
    2048 alloc let buf in
      us buf 2048 sock_recv ignore buf swap str_copy
      buf 2048 free
    end
    us sock_close
  end
end

test "the path comes back"
  "GET /tea HTTP/1.1\r\nHost: here\r\n\r\n" told let s:str in
    s "HTTP/1.1 200 OK\r\n" assert-starts-with
    s "\r\n\r\n/tea" assert-ends-with
    s str_free
  end
end

test "no request, no answer"
  "what?\r\n\r\n" told let s:str in s "" assert-str= s str_free end
end
```

<details>
<summary>Hints</summary>

1. `req fd http_read` leaves 1 when a request came. So `if ... end` around the rest.
2. `http_respond` takes the descriptor, the status, the type, the text and a flag, which is 1
   for "with the text". The text is `req http_path`. The error that it leaves you can
   `ignore`.

</details>

<details>
<summary>Solution</summary>

```l2 solution
import stdlib.sl
import net.sl
import web/client.sl

[* | fd:Fd] -> [*]
word answer-one
  4096 http_request_new let fd:Fd req in
    defer req http_request_free end
    req fd http_read if
      fd "200 OK" "text/plain" req http_path 1 http_respond ignore
    end
  end
end
```

Worth keeping: a server is this word in a loop, after `tcp_accept` and before `sock_close`.

</details>

## The client

`http_get` (`[* | url:str] -> [*, own resp:ptr|0 | err:Err]`) fetches a URL. `http_fetch` sends
any method with a body. Both leave the response, and an error when there was none or it broke off:

```l2
# docs:skip-check (a part of examples/tutorials/guest.sl)
word main
  argc 2 < argc 3 > or if "usage: guest URL [TEXT]" eputs 2 ret end
  argc 3 == if
    "POST" 1 arg 2 arg http_fetch
  else
    1 arg http_get
  end
  let resp err in
    err if err strerror "guest: %s\n" eprintf 1 ret end
    defer resp http_resp_free end
    resp http_resp_body write_buf
    resp http_resp_status
    let status in
      status 200 >= status 300 < and if 0 ret end
      status "guest: the server said %d\n" eprintf
    end
  end
  1
end
```

No answer at all and an answer such as 404 are different failures. The client checks both.

`http_get` and `http_fetch` speak plain `http://`. `web/client_tls.sl` has `https_ask` for
`https://` too. It needs the OpenSSL library.

### Try it: the text or nothing

<!-- exercise: fetch -->

`fetch` shall leave the text at a URL, as a new string. When there is no answer, or when its
status is not 200, it shall leave an empty one.

```l2 start
import stdlib.sl
import web/client.sl
import str.sl

[* | url:str] -> [* | own text:str]
word fetch
  http_get let resp err in
    # your code goes here
    "" str_copy
  end
end
```

```l2 tests
import test.sl
import net.sl
import process.sl
import fmt.sl

# What fetch makes of a server's one answer.
[*, status:str | body:str] -> [* | text:str]
word from
  INADDR_LOOPBACK 0 4096 tcp_listen 0 assert= let status:str body:str server in
    fork 0 assert= let pid in
      pid 0 == if
        server tcp_accept ignore 4096 http_request_new let fd req in
          req fd http_read drop
          fd status "text/plain" body 1 http_respond ignore
          fd sock_close
        end
        0 exit
      end
      server sock_local_port 0 assert= "http://127.0.0.1:%d/" sprintf let url:str in
        server sock_close
        url fetch
        url str_free
      end
      pid wait_code ignore
    end
  end
end

test "a page"
  "200 OK" "good news" from let s:str in s "good news" assert-str= s str_free end
end

test "a page that is not there"
  "404 Not Found" "sorry" from let s:str in s "" assert-str= s str_free end
end

test "no server"
  "http://127.0.0.1:1/" fetch let s:str in s "" assert-str= s str_free end
end
```

<details>
<summary>Hints</summary>

1. There are three cases. `err` is not 0: no answer, and nothing to free. `resp http_resp_status`
   is not 200: free `resp`, and leave the empty string. Else the text.
2. The text of `http_resp_body` goes away with the response. So copy it, and then free the
   response: `resp http_resp_body str_copy resp http_resp_free`.

</details>

<details>
<summary>Solution</summary>

```l2 solution
import stdlib.sl
import web/client.sl
import str.sl

[* | url:str] -> [* | own text:str]
word fetch
  http_get let resp err in
    err if "" str_copy ret end
    defer resp http_resp_free end
    resp http_resp_status 200 == if resp http_resp_body else "" end str_copy
  end
end
```

Worth keeping: no answer and a bad answer are two failures. Look for both.

</details>

## Both at work

The server prints its address first. Port 0 lets the kernel choose a free port, and the
script reads the address from the file:

```bash
l2s examples/tutorials/guestbook.sl -o guestbook
l2s examples/tutorials/guest.sl -o guest
./guestbook 0 > server.txt &
until [ -s server.txt ]; do sleep 0.1; done
url=$(cat server.txt)
./guest "$url" "Hello from Ada"
./guest "$url" "Nice book"
./guest "$url"
./guest "$url" " "; echo "exit $?"
./guest "${url}about"; echo "exit $?"
kill $!
echo "-- the server's output"
tail -n +2 server.txt
```

```text
[info] built guestbook
[info] built guest
thank you
thank you
1. Hello from Ada
2. Nice book
an empty entry
guest: the server said 400
exit 1
not here
guest: the server said 404
exit 1
-- the server's output
POST /
POST /
GET /
POST /
GET /about
```

Any other HTTP client works too. Run `./guestbook` without an argument and try
`curl -d "Hello from curl" http://127.0.0.1:8080/`, or open the address in a browser.

## A site with pages

`guestbook` does by hand what every web server does. That shows how it works. For a site there
is `web/server.sl`, which serves many clients at once, sets limits for all of them, and keeps
connections open. Two other modules go with it: `web/routes.sl` says which word answers which
address, and `web/html.sl` makes pages:

<!-- file: site.sl -->

```l2
import stdlib.sl
import fmt.sl
import web/server.sl
import web/html.sl
import web/routes.sl

page home-page
  <!DOCTYPE html>
  <title>Hello</title>
  <p>Say hello to <a href="/hello/Ada">Ada</a>.</p>
end

page hello-page(name:str)
  <!DOCTYPE html>
  <title>Hello</title>
  <p>Hello, {name}!</p>
end

[* | x:HttpExchange] -> [*]
word home resp_html home-page end

[*, x:HttpExchange | name:str] -> [*]
word hello let x name:str in name x resp_html hello-page end end

routes site
  GET /              home
  GET /hello/{name}  hello
end

word main
  http_server_new let server in
    server "127.0.0.1" 0 &site http_listen_new let door in
      door http_listener_open if "cannot listen" die end
      door http_listener_port "http://127.0.0.1:%d/\n" printf
    end
    server http_run
    server http_server_free
  end
end
```

```bash
l2s site.sl -o site
./site > site.txt &
until [ -s site.txt ]; do sleep 0.1; done
url=$(cat site.txt)
./guest "$url"; echo
./guest "${url}hello/%3Cb%3E"; echo
./guest "${url}bye" > /dev/null
kill $!
```

```text
[info] built site
<!DOCTYPE html>
<title>Hello</title>
<p>Say hello to <a href="/hello/Ada">Ada</a>.</p>
<!DOCTYPE html>
<title>Hello</title>
<p>Hello, &lt;b&gt;!</p>
guest: the server said 404
```

- A `page` is text with L2 code in braces. Somebody called himself `<b>`, and the page shows
  just that: what is in braces is always text, never HTML.
- The compiler reads the pages. Leave out `</a>`, and it says so. Write a link that no line of
  `routes` answers, and it warns.
- `{name}` in an address is a value, which the word gets on the stack.
- `http_run` returns when the program is asked to stop.

The port is 0 here, so the kernel picks a free one. A real site says
`server "127.0.0.1" 8080 &site http_listen` in place of the block with `door`. The reference has
more: [forms, cookies, files and HTTPS](../reference/stdlib.md#a-web-server-webserversl),
[log-in](../reference/stdlib.md#logging-in-webloginsl) and
[pages that change in place](../reference/stdlib.md#pages-that-change-in-place-weblive_pagessl).
[examples/web](../../examples/web) has whole sites.

### Try it: a list of guests

<!-- exercise: guest-list -->

`guest-list` shall write a list with one `<li>` for each name. Now it writes only an empty list.

```l2 start
import stdlib.sl
import str.sl
import web/html.sl

page guest-list(names:List(str))
  <ul>
  </ul>
end
```

```l2 tests
import test.sl
import strbuf.sl

[* | names:List(str)] -> [* | own html:str]
word written
  64 strbuf_new let names sb in
    names sb guest-list
    sb strbuf_str str_copy
    sb strbuf_free
  end
end

test "two guests"
  strlist_new "Ada" strlist_push "Bo" strlist_push let names in
    names written let html:str in
      html "<li>Ada</li>" assert-contains
      html "<li>Bo</li>" assert-contains
      html str_free
    end
    names da_free
  end
end

test "a guest with a strange name"
  strlist_new "<script>" strlist_push let names in
    names written let html:str in
      html "<li>&lt;script&gt;</li>" assert-contains
      html str_free
    end
    names da_free
  end
end
```

<details>
<summary>Hints</summary>

1. The loop is L2 as always, each piece of it in braces:
   `{names foreach let name:str in}`, then the HTML for one, then `{end end}`.
2. In the HTML for one name, `{name}` writes it.

</details>

<details>
<summary>Solution</summary>

```l2 solution
import stdlib.sl
import str.sl
import web/html.sl

page guest-list(names:List(str))
  <ul>
    {names foreach let name:str in}<li>{name}</li>{end end}
  </ul>
end
```

Worth keeping: what people typed goes into a page as `{name}`, and can do no harm there.

</details>

## Names

The client took an address with a number in it, but `http_get` also takes names. `dns.sl`
resolves them. For your own connection, `dns_resolve_sa` fills in a socket address, and
`tcp_connect_sa` connects to it. It leaves a flag and an error: that a name does not exist is an
answer, and no name server to ask is a failure.

```l2
import stdlib.sl
import net.sl
import dns.sl

word main
  SOCKADDR_SIZE alloc
  let sa in
    "localhost" 80 sa dns_resolve_sa let found err in
      err if "nobody answers" elif found if "found" else "not found" end puts
    end
    sa sockaddr_port puti cr
    sa SOCKADDR_SIZE free
  end
  0
end
```

```output
found
80
```

## Many clients at once

`guestbook` serves one client at a time. For a page that is ready at once, this is enough.
When an answer takes long, other clients have to wait. `web/server.sl` has solved that. For a
protocol of your own there are three ways:

- a thread for each client, or a few that share the work: [threads.md](threads.md);
- `async.sl`, where each client is a cooperative task that waits without stopping the
  others: `examples/http_server_async.sl` shows only that, `examples/serve/` is a whole file
  server;
- `evloop.sl`, which calls you when a descriptor is ready: [systems.md](systems.md#an-event-loop).

## Exercises

1. Add `GET /count` to `guestbook`. It answers with the number of entries.
2. Write a UDP pair. The server prints one datagram and answers with its length. Use
   `udp_bind` (`[*, ip:int | port:int] -> [*, fd:Fd | err:Err]`), `sock_recvfrom`
   (`[*, fd:Fd, buf:ptr, len:int | sa:ptr] -> [*, n:int | err:Err]`) and `sock_sendto`
   (`[*, fd:Fd, buf:ptr, len:int | sa:ptr] -> [*, n:int | err:Err]`).

### Solutions

1. In `handle`, before the test of the path:

```l2
# docs:skip-check (an addition to examples/tutorials/guestbook.sl)
req http_path "/count" streq if
  entries@ strlist_len "%d\n" sprintf
  let text:str in fd "200 OK" text answer text str_free end
  ret
end
```

2.:

```l2
import stdlib.sl
import net.sl
import process.sl
import fmt.sl

[* | port:int] -> [*]
word client
  SOCKADDR_SIZE alloc 64 alloc
  let port sa buf in
    sa INADDR_LOOPBACK port sockaddr_in!
    INADDR_LOOPBACK 0 udp_bind if "no socket" die end
    let fd in
      fd "hello" sa sock_sendto ignore drop
      fd buf 64 sock_recv ignore
      let n in buf n "client got: %s\n" printf end
      fd sock_close
    end
    sa SOCKADDR_SIZE free
    buf 64 free
  end
end

word main
  INADDR_LOOPBACK 0 udp_bind if "no socket" die end
  SOCKADDR_SIZE alloc 64 alloc
  let fd sa buf in
    defer fd sock_close sa SOCKADDR_SIZE free buf 64 free end
    fork if "cannot start a process" die end
    let pid in
      pid 0 == if fd sock_local_port ignore client 0 exit end
      fd buf 64 sa sock_recvfrom ignore      # sa becomes the sender
      let n in
        buf n "server got: %s\n" printf
        n "%d" sprintf let text:str in fd text sa sock_sendto ignore drop text str_free end
      end
      pid wait_code ignore
    end
  end
  0
end
```

```output
server got: hello
client got: 5
```

## Next steps

- [threads.md](threads.md): doing several things at once.
- [systems.md](systems.md): the event loop, signals and the clock.
- `stdlib/net.sl`'s header: IPv6, Unix sockets and the socket options.
