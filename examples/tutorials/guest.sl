# guest - reads or signs a guestbook (guestbook.sl)
#
#   guest URL             prints the entries
#   guest URL TEXT        adds one
#
# Exit status: 0, 1 when the server refused or could not be reached, 2 for a
# wrong command line.  The program of docs/tutorials/networking.md.

import stdlib.sl
import web/client.sl
import fmt.sl
import errno.sl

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
