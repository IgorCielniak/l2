# web/server_log - what web/server.sl answered: a line in a file for each
# request, and numbers
#
#   word main
#       http_server_new let s:HttpServer in
#           s "0.0.0.0" 80 &answer http_listen
#           s "access.log" http_log_to drop
#           s http_count
#           s 0 http_run_workers
#       end
#   end
#
# THE FILE has the lines that other servers write (the "combined" log format)
# and programs for them read, with the seconds the answer took behind them:
#
#   192.0.2.7 - - [01/Jan/2027:10:00:00 +0000] "GET /a HTTP/2.0" 200 5120 "-" "Mozilla/5.0" 0.002104
#
# A byte that is no plain character, a quote and a backslash are written as
# \x22, so that no client can make a line of its own.  What follows the '?' of
# an address is left out (it may be a secret, or what somebody searched for):
# with `1 log.query!` it is written too.  A path that is a secret itself is left
# out by a word of yours: `&without-keys log.address!`.  A line is written when its answer is
# out, at once and as a whole, by each process of the server.
#
# When the file is longer than `most` bytes it becomes access.log.1, what was
# that access.log.2, and so on; `kept` of them stay.  Another program may
# move the file away as well: a new one is begun soon after.  A file that
# cannot be written is told once on stderr, and the site goes on.
#
# THE NUMBERS are added up over the processes of web/workers.sl (without it,
# of this process), and begin anew with a SIGHUP.  http_numbers gives them,
# http_numbers_text as Prometheus reads them.  Who may see them is for the
# program to decide: give them an address of their own on 127.0.0.1, or ask
# for a password.
#
# Both are done for HttpServer.log.  A word of your own that was there before
# goes on being called.

import ../stdlib.sl
import ../core/linux.sl
import ../str.sl
import ../strbuf.sl
import ../fs.sl
import ../math.sl
import ../time.sl
import ../hma.sl
import ../lang/short_circuit.sl
import server.sl

struct HttpLog
    field path str
    field most i64              # bytes of a file (10 MB)
    field kept i64              # old ones that stay (5)
    field query bool            # what follows the '?' is written too
    field address ptr(HttpExchange -> str)  # gives the path that is written, for a program with
                                # secrets in some; 0: the one that was sent
    field fd Fd                 # -1: it is not open
    field told bool             # that it cannot be written
    field left i64              # bytes until the file is looked at again
    field line ptr              # a string buffer
    field second i64            # the one that `time` is of
    field time u8 32
end

# So many steps for how long an answer took: four for each doubling, from 1 us to 33 s.
const HTTP_STEPS 96

struct HttpNumbers
    field since i64             # when counting began (seconds since 1970)
    field answers i64
    field sent i64              # bytes of the answers' bodies
    field took_ns i64           # all of them together
    field longest_ns i64
    field open i64              # connections, now
    field by_class i64 6        # answers with a status from 100 on, 200 on, ...: 1 to 5
    field steps i64 96          # how many took so long (http_step_us)
end

global __hl_log                 # HttpLog, 0: no file
global __hl_own                 # this process's HttpNumbers, 0: nothing is counted
global __hl_before              # the program's own HttpServer.log

# ---------------------------------------------------------------------------
#  The file
# ---------------------------------------------------------------------------

[* | l:HttpLog] -> [*]
word __hl_open
    let l:HttpLog in
        l.most@ 16 / 65536 min 1 max l.left!
        l.path@ O_WRONLY O_CREAT bor O_APPEND bor O_CLOEXEC bor 0o640 open_file let fd:Fd err in
            err 0 == if fd l.fd! 0 as bool l.told! ret end
            -1 as Fd l.fd!
            l.told@ not if "http: the log cannot be written: " ewrite_buf l.path@ ewrite_buf "\n" ewrite_buf 1 as bool l.told! end
        end
    end
end

# PATH.3
[*, path:str | n:int] -> [* | own s:str]
word __hl_old let path:str n in path.len 24 + strbuf_new path strbuf_append '.' strbuf_append_char n strbuf_append_int strbuf_detach end end

# Looks at the file again: a new one is begun when it is long enough, or was moved away.
[* | l:HttpLog] -> [*]
word __hl_turn
    144 alloc 144 alloc let l:HttpLog mine there in
        defer mine 144 free there 144 free end
        l.most@ 16 / 65536 min 1 max l.left!
        l.fd@ mine syscall.fstat drop
        # (the inode at 8, the size at 48)
        l.path@ drop there syscall.stat 0 < or-if there 8 + @ mine 8 + @ != end if l.fd@ close ignore l __hl_open ret end
        mine 48 + @ l.most@ < if ret end
        # (one of the processes does it: 2 is LOCK_EX, 4 LOCK_NB)
        l.fd@ as int 6 syscall.flock 0 < if ret end
        l.path@ drop there syscall.stat 0 == and-if there 8 + @ mine 8 + @ == end if
            l.kept@ while dup 1 > do
                let n in
                    l.path@ n 1 - __hl_old l.path@ n __hl_old let from:str to:str in from to rename ignore from str_free to str_free end
                    n 1 -
                end
            end drop
            l.kept@ 0 > if l.path@ 1 __hl_old let to:str in l.path@ to rename ignore to str_free end
            else l.path@ unlink ignore end
        end
        l.fd@ close ignore
        l __hl_open
    end
end

# What a client sent, or "-" for nothing; no more than 2000 bytes of it.
[*, sb:ptr | s:str] -> [* | sb:ptr]
word __hl_sent
    let sb s:str in
        s.len 0 == if sb '-' strbuf_append_char ret end
        0 let done in
            s.len 2000 min for i in
                s.ptr i + u8@ let c in
                    c 32 < c 126 > or c '"' == or c '\\' == or if
                        sb s.ptr done + i done - strbuf_append "\\x" strbuf_append c 16 / hex_char strbuf_append_char c 15 band hex_char strbuf_append_char sb!
                        i 1 + done!
                    end
                end
            end
            sb s.ptr done + s.len 2000 min done - strbuf_append
        end
    end
end

[*, l:HttpLog | x:HttpExchange] -> [*]
word __hl_line
    realtime_ns 1000000000 / let l:HttpLog x:HttpExchange now in
        l.fd@ 0 < if l __hl_open l.fd@ 0 < if ret end end
        l.second@ now != if
            32 strbuf_new "%d/%b/%Y:%H:%M:%S +0000" now 0 strbuf_append_time let text in l.time.addr text strbuf_str 31 min memcpy 2drop text strbuf_free end
            now l.second!
        end
        x.head@ let h:HttpHead in
            l.line@ strbuf_reset x req_peer strbuf_append " - - [" strbuf_append l.time.addr 26 strbuf_append "] \"" strbuf_append
            # (a request that could not be read has none of these)
            h.method@ nip if
                h.method@ __hl_sent ' ' strbuf_append_char l.address@ if x l.address@ call else h.path@ end __hl_sent
                l.query@ h.query@ nip 0 != and if '?' strbuf_append_char h.query@ __hl_sent end
                ' ' strbuf_append_char
                x.conn@ HttpConn.carrier@ let w:HttpCarrier in w if w.version@ elif h.minor@ if "HTTP/1.1" else "HTTP/1.0" end end strbuf_append
            else '-' strbuf_append_char end
            "\" " strbuf_append x.status@ strbuf_append_int ' ' strbuf_append_char x.sent@ strbuf_append_int
            " \"" strbuf_append x "Referer" req_field drop __hl_sent "\" \"" strbuf_append x "User-Agent" req_field drop __hl_sent
            "\" " strbuf_append monotonic_ns x.began@ - 1000 / 6 strbuf_append_fixed '\n' strbuf_append_char l.line!
        end
        l.fd@ l.line@ strbuf_str write_all ignore
        l.left@ l.line@ strbuf_len - l.left!
        l.left@ 0 <= if l __hl_turn end
    end
end

# ---------------------------------------------------------------------------
#  The numbers
# ---------------------------------------------------------------------------

# The step for so many microseconds.
[* | us:int] -> [* | step:int]
word __hl_step
    let us in
        us 4 < if us 0 max ret end
        us ilog2 let e in e 1 - 4 * us e 2 - shr 3 band + HTTP_STEPS 1 - min end
    end
end

# An answer of the step took less than this, in microseconds.
[* | step:int] -> [* | us:int]
word http_step_us
    let step in
        step 4 < if step 1 + else step 4 % 5 + step 4 / 1 - shl end
    end
end

[*, n:HttpNumbers | x:HttpExchange] -> [*]
word __hl_count
    monotonic_ns let n:HttpNumbers x:HttpExchange now in
        now x.began@ - 0 max let took in
            1 n.answers+!  x.sent@ n.sent+!  took n.took_ns+!
            n.longest_ns@ took max n.longest_ns!
            n.by_class.addr x.status@ 100 / 5 min 0 max 8 * + 1 +!
            n.steps.addr took 1000 / __hl_step 8 * + 1 +!
        end
    end
end

# The numbers of all processes together, now.
[*] -> [* | own n:HttpNumbers]
word http_numbers
    http_server HttpNumbers.size halloc as HttpNumbers let s:HttpServer all:HttpNumbers in
        all HttpNumbers.size memzero
        s 0 == or-if __hl_own @ 0 == end if all ret end
        s.numbers@ if s.board_n@ else 1 end for i in
            s.numbers@ if s.numbers@ i _HTTP_NUMBERS * + else __hl_own @ as ptr end as HttpNumbers let n:HttpNumbers in
                n.since@ 0 == if continue end
                all.since@ if all.since@ n.since@ min else n.since@ end all.since!
                all.longest_ns@ n.longest_ns@ max all.longest_ns!
                n.answers@ all.answers+!  n.sent@ all.sent+!  n.took_ns@ all.took_ns+!
                s.board@ if s.board@ i 8 * + @ 0 max else s.open@ end all.open+!
                6 for j in all.by_class.addr j 8 * + n.by_class.addr j 8 * + @ +! end
                HTTP_STEPS for j in all.steps.addr j 8 * + n.steps.addr j 8 * + @ +! end
            end
        end
        all
    end
end

# So many of a hundred answers took no longer than this, in microseconds (within a fourth of it).
[*, n:HttpNumbers | percent:int] -> [* | us:int]
word http_took_us
    0 let n:HttpNumbers percent seen in
        HTTP_STEPS for i in
            n.steps.addr i 8 * + @ seen+!
            seen 100 * n.answers@ percent * >= n.answers@ 0 > and if i http_step_us ret end
        end
        0
    end
end

# The numbers as Prometheus reads them.
[* | sb:ptr] -> [* | sb:ptr]
word http_numbers_text
    http_numbers let sb n:HttpNumbers in
        defer n hfree end
        sb "# HELP http_responses_total Answers, by the first digit of their status.\n# TYPE http_responses_total counter\n" strbuf_append
        1 6 range c in "http_responses_total{class=\"" strbuf_append c strbuf_append_int "xx\"} " strbuf_append n.by_class.addr c 8 * + @ strbuf_append_int '\n' strbuf_append_char end
        "# HELP http_response_bytes_total Bytes of the answers' bodies.\n# TYPE http_response_bytes_total counter\nhttp_response_bytes_total " strbuf_append n.sent@ strbuf_append_int
        "\n# HELP http_connections Connections that are open.\n# TYPE http_connections gauge\nhttp_connections " strbuf_append n.open@ strbuf_append_int
        "\n# HELP http_response_seconds From a request's head to the end of its answer.\n# TYPE http_response_seconds histogram\n" strbuf_append sb!
        0 let seen in
            HTTP_STEPS for i in
                n.steps.addr i 8 * + @ seen+!
                # (a line for each doubling)
                i 4 % 3 == if sb "http_response_seconds_bucket{le=\"" strbuf_append i http_step_us 6 strbuf_append_fixed "\"} " strbuf_append seen strbuf_append_int '\n' strbuf_append_char sb! end
            end
        end
        sb "http_response_seconds_bucket{le=\"+Inf\"} " strbuf_append n.answers@ strbuf_append_int
        "\nhttp_response_seconds_sum " strbuf_append n.took_ns@ 9 strbuf_append_fixed
        "\nhttp_response_seconds_count " strbuf_append n.answers@ strbuf_append_int '\n' strbuf_append_char
    end
end

# ---------------------------------------------------------------------------

[* | x:HttpExchange] -> [*]
word __hl_answered
    let x:HttpExchange in
        __hl_own @ as HttpNumbers let n:HttpNumbers in n if n x __hl_count end end
        __hl_log @ as HttpLog let l:HttpLog in l if l x __hl_line end end
        __hl_before @ as ptr let own in own if x own call end end
    end
end

[* | s:HttpServer] -> [*]
word __hl_hooked
    let s:HttpServer in
        s.log@ as int &__hl_answered as int == if ret end
        s.log@ __hl_before!
        &__hl_answered s.log!
    end
end

# A line in the file for each answer.  What is given back is for other settings than the usual
# ones, before the server runs: 50000000 log.most!
[*, s:HttpServer | path:str] -> [* | log:HttpLog]
word http_log_to
    HttpLog.size halloc as HttpLog let s:HttpServer path:str l:HttpLog in
        l HttpLog.size memzero
        path str_copy l.path!  10000000 l.most!  5 l.kept!  -1 as Fd l.fd!  512 strbuf_new l.line!
        l __hl_log!
        s __hl_hooked
        l
    end
end

# Counts the answers, for http_numbers.  web/workers.sl has room for it that all processes see.
[* | s:HttpServer] -> [*]
word http_count
    let s:HttpServer in
        __hl_own @ if ret end
        HttpNumbers.size _HTTP_NUMBERS > if "HttpNumbers is larger than its room" die end
        HttpNumbers.size halloc as HttpNumbers let n:HttpNumbers in
            n HttpNumbers.size memzero  realtime_ns 1000000000 / n.since!  n __hl_own!
        end
        s __hl_hooked
        &__hl_place s.counts!
    end
end

# In a worker: the numbers are where the others see them.
[* | room:ptr] -> [*]
word __hl_place
    as HttpNumbers let n:HttpNumbers in
        n HttpNumbers.size memzero  realtime_ns 1000000000 / n.since!
        __hl_own @ as ptr hfree n __hl_own!
    end
end
