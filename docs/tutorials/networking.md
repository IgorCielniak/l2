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
| `tcp_listen` | `[*, ip, port \| backlog] -> [* \| fd]`: port 0 takes any free port |
| `sock_local_port` | `[* \| fd] -> [* \| port]`: the port it got |
| `tcp_accept` | `[* \| fd] -> [* \| client]`: waits for the next client |
| `tcp_connect` | `[*, ip \| port] -> [* \| fd]` |
| `sock_send_all` | `[*, fd, buf \| len] -> [* \| res]` |
| `sock_recv` | `[*, fd, buf \| len] -> [* \| n]`: 0 when the other side closed |
| `sock_close` | `[* \| fd] -> [*]` |

All of them give a negative errno on failure. `INADDR_LOOPBACK` is 127.0.0.1, the machine
itself. `127 0 0 1 ipv4` makes the same address.

This program is both sides. `fork` splits it in two processes. The child is the client:

```l2
import stdlib.sl
import net.sl
import process.sl
import bufio.sl
import str.sl

#ask [*, fd, reader, line | len] -> [*]
# Sends a line and prints the answer.
word ask
  let fd reader line:str in
    fd line sock_send_all ignore
    reader br_line if "client: " write_buf puts else 2drop end
  end
end

#client [* | port] -> [*]
# Sends two lines, each after the answer to the one before.
word client
  INADDR_LOOPBACK swap tcp_connect
  let fd in
    fd 0 < if "cannot connect" die end
    fd 4096 br_new
    let reader in
      fd reader "hello\n" ask
      fd reader "how are you\n" ask
      fd SHUT_WR sock_shutdown ignore        # nothing more to say
      reader br_free
    end
    fd sock_close
  end
end

#serve-one [* | server] -> [*]
# Accepts one client and sends each of its lines back in upper case.
word serve-one
  tcp_accept
  let fd in
    fd 0 < if "cannot accept" die end
    fd 4096 br_new
    let reader in
      while reader br_line do
        let line:str in
          "server: " write_buf line puts
          line to_upper! 2drop
          fd line sock_send_all ignore
          fd "\n" sock_send_all ignore
        end
      end
      2drop
      reader br_free
    end
    fd sock_close
  end
end

word main
  INADDR_LOOPBACK 0 16 tcp_listen
  let server in
    server 0 < if "cannot listen" die end
    fork
    let pid in
      pid 0 == if server sock_local_port client 0 exit end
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

`sock_shutdown` with `SHUT_WR` tells the server that no more lines come. Its `br_line` then
gives 0, as at the end of a file.

## A web server

An HTTP request is text: a line `POST / HTTP/1.1`, some headers, an empty line and perhaps
a body. `http.sl` reads one and writes the answer:

| Word | Effect |
|---|---|
| `http_request_new` | `[* \| capacity] -> [* \| req]`: room for the request line and the headers |
| `http_read` | `[*, req \| fd] -> [* \| ok]` |
| `http_method`, `http_path`, `http_query` | `[* \| req] -> [*, addr \| len]`: views into the request |
| `http_header` | `[*, req, name \| name_len] -> [*, addr, len \| found]` |
| `http_read_body` | `[*, req, fd \| max] -> [*, addr, len \| ok]`: a new string |
| `http_respond` | `[*, fd, status, status_len, type, type_len, body, body_len \| with_body] -> [* \| n]` |

`guestbook` answers a `GET` with the entries and a `POST` by adding one. The word for one
request reads almost like that sentence:

```l2
# docs:skip-check (a part of examples/tutorials/guestbook.sl)
#handle [*, req | fd] -> [*]
# Reads one request and answers it.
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
#add-entry [*, req | fd] -> [*]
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
      entries @ -rot strlist_push entries!
      fd "201 Created" "thank you\n" answer
    end
  end
end
```

The server accepts, handles and closes, for ever:

```l2
# docs:skip-check (a part of examples/tutorials/guestbook.sl)
#serve [* | server] -> [*]
# Answers clients for ever.
word serve
  MAX_HEAD http_request_new
  let server req in
    begin
      server tcp_accept
      let fd in
        fd 0 < if continue end
        fd 5000 sock_set_timeout ignore       # a client that says nothing
        req fd handle
        fd sock_close
      end
    again
  end
end
```

Two details matter in any server. `sock_set_timeout` gives up on a client that connects and
stays silent. Without it, one such client would stop the server for all others. And `main`
calls `SIGPIPE signal_ignore`. Otherwise a write to a client that has gone would end the
program.

## The client

`http_get` (`[*, url | url_len] -> [* | resp]`) fetches a URL. `http_fetch` sends any method
with a body. The result is a response, or a negative number when there was none:

```l2
# docs:skip-check (a part of examples/tutorials/guest.sl)
word main
  argc 2 < argc 3 > or if "usage: guest URL [TEXT]" eputs 2 ret end
  argc 3 == if
    "POST" 1 arg 2 arg http_fetch
  else
    1 arg http_get
  end
  let resp in
    resp 0 < if resp strerror "guest: %s\n" eprintf 1 ret end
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

`http_fetch` speaks plain `http://`. For `https://` there is `tls.sl`, which needs the
OpenSSL library.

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

## Names

The client took an address with a number in it, but `http_get` also takes names. `dns.sl`
resolves them. For your own connection, `dns_resolve_sa` fills in a socket address, and
`tcp_connect_sa` connects to it:

```l2
import stdlib.sl
import net.sl
import dns.sl

word main
  SOCKADDR_SIZE alloc
  let sa in
    "localhost" 80 sa dns_resolve_sa 1 == if "found" else "not found" end puts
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
When an answer takes long, other clients have to wait. L2 has three ways to do better:

- a thread for each client, or a few that share the work: [threads.md](threads.md);
- `async.sl`, where each client is a cooperative task that waits without stopping the
  others: `examples/http_server_async.sl` shows only that, `examples/serve/` is a whole file
  server;
- `evloop.sl`, which calls you when a descriptor is ready: [systems.md](systems.md#an-event-loop).

## Exercises

1. Add `GET /count` to `guestbook`. It answers with the number of entries.
2. Write a UDP pair. The server prints one datagram and answers with its length. Use
   `udp_bind` (`[*, ip | port] -> [* | fd]`), `sock_recvfrom` (`[*, fd, buf, len | sa] -> [* | n]`)
   and `sock_sendto` (`[*, fd, buf, len | sa] -> [* | n]`).

### Solutions

1. In `handle`, before the test of the path:

```l2
# docs:skip-check (an addition to examples/tutorials/guestbook.sl)
req http_path "/count" streq if
  entries @ strlist_len "%d\n" sprintf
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

#client [* | port] -> [*]
word client
  SOCKADDR_SIZE alloc 64 alloc
  let port sa buf in
    sa INADDR_LOOPBACK port sockaddr_in!
    INADDR_LOOPBACK 0 udp_bind
    let fd in
      fd "hello" sa sock_sendto ignore
      fd buf 64 sock_recv
      let n in buf n "client got: %s\n" printf end
      fd sock_close
    end
    sa SOCKADDR_SIZE free
    buf 64 free
  end
end

word main
  INADDR_LOOPBACK 0 udp_bind
  SOCKADDR_SIZE alloc 64 alloc
  let fd sa buf in
    defer fd sock_close sa SOCKADDR_SIZE free buf 64 free end
    fork
    let pid in
      pid 0 == if fd sock_local_port client 0 exit end
      fd buf 64 sa sock_recvfrom             # sa becomes the sender
      let n in
        buf n "server got: %s\n" printf
        n "%d" sprintf let text:str in fd text sa sock_sendto ignore text str_free end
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
