# guestbook - a small HTTP server that keeps what visitors write
#
#   guestbook [PORT]          (default 8080; 0: any free port)
#
#   GET /       the entries, one in each line
#   POST /      adds the request's body as an entry
#
# It prints its address, then a line for each request.  The entries are in
# memory only.  It answers on 127.0.0.1, one client at a time.
#
# The program of docs/tutorials/networking.md; its client is guest.sl.

import stdlib.sl
import str.sl
import strbuf.sl
import fmt.sl
import net.sl
import web/client.sl
import process.sl
import errno.sl
import lang/gvars.sl

const MAX_HEAD 8192         # the longest request line and headers
const MAX_ENTRY 1000        # the longest entry

global entries

# A whole response of plain text.
[*, fd:Fd, status:ptr, status_len:int, text:ptr | text_len:int] -> [*]
word answer
  let fd status:str text:str in
    fd status "text/plain; charset=utf-8" text 1 http_respond ignore
  end
end

[* | fd:Fd] -> [*]
word show-entries
  256 strbuf_new
  let fd page in
    defer page strbuf_free end
    entries @ as List(str) foreach i in
      page i 1 + strbuf_append_int ". " strbuf_append drop
      page -rot strbuf_append "\n" strbuf_append drop
    end
    fd "200 OK" page strbuf_str answer
  end
end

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
      entries @ -rot strlist_push entries!
      fd "201 Created" "thank you\n" answer
    end
  end
end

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

# Answers clients for ever.
[* | server:Fd] -> [*]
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

word main
  8080 argc 2 >= if
    drop 1 arg parse_int not if "bad port" die end
  end
  let port in
    SIGPIPE signal_ignore ignore              # a client that went away
    strlist_new entries!
    INADDR_LOOPBACK port 4096 tcp_listen
    let server in
      server 0 < if server strerror "cannot listen: %s\n" dief end
      server sock_local_port "http://127.0.0.1:%d/\n" printf
      server serve
    end
  end
  0
end
