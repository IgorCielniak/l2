# tools/lev/lsp_client - language servers: lev as their client, the messages (a part of
# tools/lev/main.sl).

# ---------------------------------------------------------------------------
#  Language servers: lev as a client of the Language Server Protocol
#  (JSON-RPC 2.0, Content-Length framed, on each server's stdin and stdout)
# ---------------------------------------------------------------------------

# A language's server, as configured: the files it is for (their
# extensions), the files that mark a project's root, the command.
struct LsConf
    field name                  # (strings it owns)
    field namen
    field exts                  # a strlist of new strings (".c", ".h", ...)
    field markers               # a strlist of new strings ("Cargo.toml", ...)
    field cmd                   # "": none
    field cmdn
    field said                  # 1 once lev said it could not start it
end

# A server running (or that ran) for a configuration and a root.
struct Ls
    field conf
    field root                  # the project's directory (a string it owns)
    field rootn
    field pid Pid
    field infd                  # its stdin, stdout and stderr (-1: closed)
    field outfd
    field errfd
    field rpos                  # ... how much of rbuf is done with
    field rbuf                  # what it wrote, not yet a whole message (a strbuf)
    field wbuf                  # what is to be written to it, it not reading yet (a strbuf)
    field queue                 # the messages held until initialize is answered (a strbuf)
    field state                 # LS_...
    field next_id
    field reqs                  # the requests not answered yet (Lreq records)
    field init                  # initialize's answer (a JSON root; 0 before it)
    field caps                  # ... its capabilities
    field sync                  # how the texts' changes go: 0 not at all, 1 whole, 2 the changes
    field enc                   # its positions' characters: 8 UTF-8 bytes, 16 UTF-16 units
    field w_out                 # the loop's watchers: its output, its errors, its input's room,
    field w_err                 # ... its end, the start again after a pause
    field w_in
    field w_child
    field timer
    field deaths                # how many times it ended without being asked to
    field log                   # what it wrote on stderr and logged (its last 16 KiB; a strbuf)
    field synced                # 0 after a notification: :sync's round trip wanted (without a terminal)
end

# A request sent, until its answer comes: what it was for, the buffer
# and the text's changes and the cursor then, and what it needs after.
struct Lreq
    field id
    field kind
    field buf
    field chg
    field pos
    field data
    field datan
end

global g_lsp_confs              # the configurations (LsConf records), the first one for an extension wins
global g_lsp_servers            # the servers started (Ls records)
global g_lsp_on                 # 1: files get their language's server (:set lsp)
global g_lsp_l2                 # 1: L2 files too, through `l2 lsp` (:set l2lsp); 0: lev's own analysis
global g_lsp_hints              # 1: the servers' inlay hints shown (:set hints)
global g_lsp_sem                # 1: the servers' semantic tokens colour the text (:set semantic)
global g_lsp_keep               # 1: the message being handled is kept (not freed after)
global g_lsp_timer              # the changes sent after a pause (a watcher; 0: none)
global g_lsp_pipe               # 1 once SIGPIPE has its handler

# SIGPIPE, a server gone while lev writes to it: nothing (the write fails).
[* | sig:any] -> [*]
word lsp-sigpipe drop end
callback void lsp-sigpipe(int sig)

# A space, a tab or a comma.
[* | byte:int] -> [* | bool]
word lsp-sep? is? [32 | 9 | 44] end

# The text's words between spaces, tabs and commas (a strlist of new
# strings).
[*, addr:ptr | len:int] -> [* | sl:List(str)]
word lsp-words
    let a n in
        strlist_new 0
        let sl i in
            while i n < do
                while i n < and-if a i + u8@ lsp-sep? end do 1 i+! end
                i
                let st in
                    while i n < and-if a i + u8@ lsp-sep? not end do 1 i+! end
                    i st > if sl a st + i st - str_copy strlist_push sl! end
                end
            end
            sl
        end
    end
end

# A strlist and its strings freed.
[* | sl:List(str)] -> [*]
word lsp-sl-free
    dup strlist_len for j in j over swap strlist_get str_free end
    strlist_free
end

# The strings between spaces (a new string).
[* | sl:List(str)] -> [*, addr:ptr | len:int]
word lsp-sl-join
    64 strbuf_new
    let sl sb in
        sl strlist_len for j in
            j dup if sb 32 strbuf_append_char drop end
            sl swap strlist_get sb -rot strbuf_append drop
        end
        sb strbuf_detach
    end
end

# The configuration of that name, 0 for none.
[*, name:ptr | name_len:int] -> [* | conf:any]
word lsp-conf-find
    let a n in
        g_lsp_confs @ da_len for j in
            j g_lsp_confs @ swap da_get
            dup LsConf.name@ over LsConf.namen@ a n streq if ret end
            drop
        end
        0
    end
end

# The configuration of that name, made (for no files, with no command)
# when there is none.
[*, name:ptr | name_len:int] -> [* | conf:any]
word lsp-conf-new
    2dup lsp-conf-find dup if nip nip ret end drop
    LsConf.size halloc
    let a n c:LsConf in
        a n str_copy c swap LsConf.namen! c swap LsConf.name!
        c strlist_new LsConf.exts! c strlist_new LsConf.markers!
        "" str_copy c swap LsConf.cmdn! c swap LsConf.cmd!
        0 c.said!
        g_lsp_confs c push
        c
    end
end

# The strings of sl that other does not have (a new strlist; sl's strings
# not in it freed, sl freed).
[*, sl:List(str), other:ptr | conf:any] -> [* | sl:List(str)]
word lsp-sl-without
    drop
    let sl o in
        strlist_new
        sl strlist_len for j in
            j sl swap strlist_get
            o 2 pick 2 pick strlist_index_of 0 < if strlist_push else str_free end
        end
        sl strlist_free
    end
end

# The language server for the files with the extensions (".c .h", between
# spaces or commas; they leave the other servers' lists): the command lev
# runs for them, in the project's root (split at spaces; "" for none).
[*, name:ptr, name_len:int, exts:ptr, exts_len:int, cmd:ptr | cmd_len:int] -> [*]
word lsp-server
    let na nn ea en ca cn in
        na nn lsp-conf-new
        let c:LsConf in
            ea en lsp-words
            let exts in
                g_lsp_confs @ da_len for j in
                    j g_lsp_confs @ swap da_get
                    dup c != if dup LsConf.exts@ exts 0 lsp-sl-without LsConf.exts! else drop end
                end
                c.exts@ lsp-sl-free exts c.exts!
            end
            c.cmd@ c.cmdn@ str_free
            ca cn trim str_copy c swap LsConf.cmdn! c swap LsConf.cmd!
            0 c.said!
        end
    end
end

# The files that mark the root of a project of the language server's
# (between spaces or commas): its nearest directory, from the file's up,
# that has one of them or .git (else the file's directory).
[*, name:ptr, name_len:int, markers:ptr | markers_len:int] -> [*]
word lsp-root
    let na nn ma mn in
        na nn lsp-conf-new
        dup LsConf.markers@ lsp-sl-free
        ma mn lsp-words LsConf.markers!
    end
end

# The servers lev knows: l2 lsp, clangd, rust-analyzer, pyright,
# gopls, typescript-language-server.
[*] -> [*]
word lsp-conf-defaults
    "l2" ".sl" "l2 lsp" lsp-server
    "c" ".c .h .cc .cpp .cxx .c++ .hpp .hh .hxx .h++ .m .mm" "clangd" lsp-server
    "c" "compile_commands.json compile_flags.txt .clangd" lsp-root
    "rust" ".rs" "rust-analyzer" lsp-server
    "rust" "Cargo.toml" lsp-root
    "python" ".py .pyi" "pyright-langserver --stdio" lsp-server
    "python" "pyproject.toml setup.py setup.cfg requirements.txt pyrightconfig.json" lsp-root
    "go" ".go" "gopls" lsp-server
    "go" "go.work go.mod" lsp-root
    "typescript" ".ts .tsx .js .jsx .mjs .cjs .mts .cts" "typescript-language-server --stdio" lsp-server
    "typescript" "package.json tsconfig.json jsconfig.json" lsp-root
end

# The buffer's file's extension, with its dot ("" for none; a part of its
# path).
[* | buf:Buf] -> [*, addr:ptr | len:int]
word lsp-ext Buf.tb@ tb_path path_base path_ext end

# The languageId of a file with the extension (the configuration's name
# when lev knows none).
[*, ext:ptr, ext_len:int, conf:ptr | conf_len:int] -> [*, addr:ptr | len:int]
word lsp-lang-id
    let ea en ca cn in
        ea en is? [".c" | ".h"] if "c" ret end
        ea en ".m" streq if "objective-c" ret end
        ea en ".mm" streq if "objective-cpp" ret end
        ca cn "c" streq if "cpp" ret end
        ea en ".tsx" streq if "typescriptreact" ret end
        ea en ".jsx" streq if "javascriptreact" ret end
        ea en is? [".js" | ".mjs" | ".cjs"] if "javascript" ret end
        ca cn
    end
end

# Whether the configuration is L2's (its files lev's analysis knows, but
# with :set l2lsp).
[* | conf:LsConf] -> [* | bool]
word lsp-l2-conf? dup LsConf.name@ swap LsConf.namen@ "l2" streq end

# Whether the buffer may have a server: a file's (not a terminal's, a
# directory's listing, the help or the quickfix list).
[* | buf:Buf] -> [* | bool]
word lsp-buf-ok?
    let b:Buf in
        b 0 == if 0 ret end
        b term? b dir? or b help? or b qf? or if 0 ret end
        b.name@ b large? or if 0 ret end
        b.tb@ tb_path nip 0 >
    end
end

# The configuration the buffer's file has (by its extension), 0 for none
# (or with :set nolsp; an L2 file's only with :set l2lsp).
[* | buf:Buf] -> [* | conf:LsConf|0]
word lsp-conf-for
    let b in
        g_lsp_on @ not if 0 ret end
        b lsp-buf-ok? not if 0 ret end
        b lsp-ext
        let ea en in
            en 0 == if 0 ret end
            g_lsp_confs @ da_len for j in
                j g_lsp_confs @ swap da_get
                let c:LsConf in
                    c.exts@ ea en strlist_index_of 0 >= if
                        c.cmdn@ 0 == if 0 ret end
                        c lsp-l2-conf? g_lsp_l2 @ not and if 0 ret end
                        c ret
                    end
                end
            end
            0
        end
    end
end

# The project's root for the file (an absolute path): the nearest
# directory up from its own with one of the configuration's markers or
# .git, else its own (a new string).
[*, conf:LsConf, path:ptr | path_len:int] -> [*, addr:ptr | len:int]
word lsp-root-of
    let c:LsConf pa pn in
        pa pn path_dir str_copy
        let da dn in
            da dn
            begin
                let xa xn in
                    c.markers@ strlist_len 1 +
                    for j in
                        j dup c.markers@ strlist_len < if c.markers@ swap strlist_get else drop ".git" end
                        xa xn 2swap path_join
                        2dup exists? -rot str_free
                        if xa xn str_copy da dn str_free ret end
                    end
                    xn 1 <= if da dn ret end
                    xa xn path_dir
                end
            again
        end
    end
end

# ---------------------------------------------------------------------------
#  Language servers: the messages

# Text on the server's log (its last 16 KiB kept).
[*, ls:Ls, addr:ptr | len:int] -> [*]
word lsp-log-add
    let s:Ls a n in
        s.log@ a n strbuf_append
        dup strbuf_len 16384 > if
            dup strbuf_len 16384 -
            let sb cut in
                sb strbuf_data dup cut + sb strbuf_len cut - memmove
                sb sb strbuf_len cut - strbuf_truncate drop
            end
        else drop end
    end
end

# The server's name (its configuration's; a part of it).
[* | ls:Ls] -> [*, addr:ptr | len:int]
word lsp-name Ls.conf@ dup LsConf.name@ swap LsConf.namen@ end

# "lsp (NAME): TEXT" as the message.
[*, ls:Ls, addr:ptr | len:int] -> [*]
word lsp-say
    let s a n in
        64 strbuf_new "lsp (" strbuf_append s lsp-name strbuf_append "): " strbuf_append
        a n strbuf_append strbuf_detach say-str
    end
end

# lsp-say as an error.
[*, ls:Ls, addr:ptr | len:int] -> [*]
word lsp-say-err lsp-say 1 g_msg_err! end

# lsp-say of a new string, then freed.
[*, ls:Ls, addr:ptr | len:int] -> [*]
word lsp-say-str let s a n in s a n lsp-say a n str_free end end

# lsp-say-err of a new string, then freed.
[*, ls:Ls, addr:ptr | len:int] -> [*]
word lsp-say-err-str let s a n in s a n lsp-say-err a n str_free end end

global g_lsp_wait_ms            # without a terminal: how long a server may take to answer

# When (monotonic_ns) a server that did nothing since now counts as hung.
[*] -> [* | ns:int]
word lsp-deadline monotonic_ns g_lsp_wait_ms @ 1000000 * + end

# Without a terminal: a server that does not answer, or does not read,
# killed and not started again, so that the keys after it do not each wait
# for it.
[* | ls:Ls] -> [*]
word lsp-hung
    let s:Ls in
        s.pid@ 0 > if s.pid@ SIGKILL kill ignore s.pid@ 1000 lsp-reap drop end
        LS_OFF s.state!
        s 0 lsp-ended
        LS_FAILED s.state!
        s "it does not answer: stopped (:lsp restart starts it again)" lsp-say-err
    end
end

# As much of what waits for the server as its stdin takes now (the rest
# when it has room: the loop's watcher; without a terminal, waited for).
[* | ls:Ls] -> [*]
word lsp-try-write
    lsp-deadline
    let s dl in
        begin
            s Ls.wbuf@ strbuf_len 0 == if break end
            s Ls.infd@ 0 < if s Ls.wbuf@ strbuf_reset drop break end
            s Ls.infd@ s Ls.wbuf@ strbuf_str syscall.write
            let w in
                w 0 > if
                    lsp-deadline dl!
                    s Ls.wbuf@
                    let sb in
                        sb strbuf_data dup w + sb strbuf_len w - memmove
                        sb sb strbuf_len w - strbuf_truncate drop
                    end
                elif w EAGAIN neg == if
                    g_headless @ if
                        monotonic_ns dl >= if s lsp-hung break end
                        # (the server may be writing to lev: read while waiting)
                        s lsp-read-avail
                        s Ls.infd@ 0 >= if s Ls.infd@ POLLOUT 100 wait_fd ignore drop end
                    else
                        s Ls.w_in@ 0 == if
                            s g_loop @ s Ls.infd@ EPOLLOUT q( s | drop s lsp-on-room ) ev_on_fd ignore Ls.w_in!
                        end
                        break
                    end
                elif w -4 != if
                    # (it is gone: what waited dropped)
                    s Ls.wbuf@ strbuf_reset drop break
                end
            end
        again
    end
end

# The server's stdin has room: more written; the watcher ends with the
# text.
[* | ls:Ls] -> [*]
word lsp-on-room
    let s:Ls in
        s.w_in@ dup if ev_cancel else drop end
        0 s.w_in!
        s lsp-try-write
    end
end

# The message (taken) as JSON-RPC frames it: Content-Length, a blank
# line, the JSON.
[*, sb:ptr | node:ptr] -> [* | sb:ptr]
word lsp-frame
    let sb m in
        256 strbuf_new m json_emit
        let js in
            sb "Content-Length: " strbuf_append js strbuf_len strbuf_append_int "\r\n\r\n" strbuf_append
            js strbuf_str strbuf_append
            js strbuf_free
        end
        m json_free
    end
end

# The message (a JSON node, taken) written to the server.
[*, ls:Ls | node:ptr] -> [*]
word lsp-send-now
    let s:Ls m in
        s.infd@ 0 < if m json_free ret end
        s.wbuf@ m lsp-frame drop
        s lsp-try-write
    end
end

# The message (taken) to the server, held until initialize is answered.
[*, ls:Ls | node:ptr] -> [*]
word lsp-send
    let s:Ls m in
        s.state@ LS_READY == if s m lsp-send-now ret end
        s.state@ LS_INIT == if s.queue@ m lsp-frame drop ret end
        m json_free
    end
end

# {"jsonrpc": "2.0"}.
[*] -> [* | node:ptr]
word lsp-msg json_new_object "jsonrpc" "2.0" json_new_str json_set end

# A notification (the params a node, taken; 0 for none).
[*, ls:Ls, method:ptr, method_len:int | params:ptr] -> [*]
word lsp-notify
    let s:Ls a n p in
        lsp-msg "method" a n json_new_str json_set
        p if "params" p json_set end
        s swap lsp-send
        0 s.synced!
    end
end

# The answer to the server's request (the id a node of the request's, copied;
# the result a node, taken; 0: null).
[*, ls:Ls, id:ptr | result:ptr] -> [*]
word lsp-reply-to
    let s id r in
        lsp-msg
        id json_type JSON_INT == if "id" id json_int json_new_int json_set else "id" id json_str json_new_str json_set end
        "result" r dup 0 == if drop json_new_null end json_set
        s swap lsp-send
    end
end

# An error as the answer to the server's request.
[*, ls:Ls, id:ptr, code:int, message:ptr | message_len:int] -> [*]
word lsp-reply-err
    let s id c a n in
        lsp-msg
        id json_type JSON_INT == if "id" id json_int json_new_int json_set else "id" id json_str json_new_str json_set end
        "error" json_new_object "code" c json_new_int json_set "message" a n json_new_str json_set json_set
        s swap lsp-send
    end
end

[* | req:Lreq] -> [*]
word lsp-req-free
    dup Lreq.data@ if dup Lreq.datan@ 0 > if dup Lreq.data@ over Lreq.datan@ str_free end end
    hfree
end

# A request to the server (the params taken), its answer handled when it
# comes (lsp-answer; without a terminal, waited for): its id (0 when the
# server is not running).
[*, ls:Ls, kind:int, method:ptr, method_len:int, params:ptr | buf:Buf] -> [* | id:any]
word lsp-request
    g_lsp_rdata @ g_lsp_rdatan @ 0 g_lsp_rdata! 0 g_lsp_rdatan!
    let s:Ls k a n p b da dn in
        # (the buffer's changes first)
        b if b lsp-flush-doc end
        s.state@ dup LS_READY != swap LS_INIT != and k LQ_INIT != and if
            p if p json_free end
            da if da dn str_free end
            0 ret
        end
        s.next_id@ 1 + s over Ls.next_id!
        Lreq.size halloc
        let id r:Lreq in
            id r.id! k r.kind! b r.buf! r g_changes @ Lreq.chg!
            r b if b cbuf == if cpos else -1 end else -1 end Lreq.pos!
            da r.data! dn r.datan!
            s.reqs@ r da_push s swap Ls.reqs!
            lsp-msg "id" id json_new_int json_set "method" a n json_new_str json_set
            p if "params" p json_set end
            k LQ_INIT == if s swap lsp-send-now else s swap lsp-send end
            id
        end
    end
end

# The index of the request waiting with that id, -1 for none.
[*, ls:Ls | id:int] -> [* | index:int]
word lsp-req-find
    let s:Ls id in
        s.reqs@ da_len for j in
            j s.reqs@ over da_get Lreq.id@ id == if ret end
            drop
        end
        -1
    end
end

# A string (copied) the answer of the request needs.
[*, ls:Ls, id:int, addr:ptr | len:int] -> [*]
word lsp-req-data
    let s:Ls id a n in
        s id lsp-req-find
        dup 0 < if drop ret end
        s.reqs@ swap da_get
        a n str_copy
        let r:Lreq xa xn in xa r.data! xn r.datan! end
    end
end

# The requests of that kind for the buffer not answered yet: cancelled
# ($/cancelRequest), their answers not waited for.
[*, ls:Ls, kind:int | buf:Buf] -> [*]
word lsp-cancel
    let s:Ls k b in
        s.reqs@ da_len
        let i in
            while i 0 > do
                -1 i+!
                s.reqs@ i da_get
                let r:Lreq in
                    r.kind@ k == r.buf@ b == and if
                        s.reqs@ i da_remove 2drop
                        s "$/cancelRequest" json_new_object "id" r.id@ json_new_int json_set lsp-notify
                        r lsp-req-free
                    end
                end
            end
        end
    end
end

# The server's output read and handled until the request is answered, or
# the server ends; one that takes longer than g_lsp_wait_ms is stopped.
[*, ls:Ls | id:int] -> [*]
word lsp-wait
    let s:Ls id in
        s id g_lsp_wait_ms @ lsp-wait-ms
        s id lsp-req-find 0 >= s.outfd@ 0 >= and if s lsp-hung end
    end
end

# lsp-wait, for up to ms milliseconds.
[*, ls:Ls, id:int | ms:int] -> [*]
word lsp-wait-ms
    let s:Ls id ms in
        id 0 == if ret end
        monotonic_ns ms 1000000 * +
        let dl in
            begin
                s id lsp-req-find 0 < if break end
                s.outfd@ 0 < if break end
                dl monotonic_ns - 1000000 / 1 +
                dup 1 < if drop break end
                s.outfd@ POLLIN rot wait_fd ignore drop
                s lsp-read-avail
            again
        end
    end
end

# lsp-request, and without a terminal its answer waited for.
[*, ls:Ls, kind:int, method:ptr, method_len:int, params:ptr | buf:Buf] -> [* | id:any]
word lsp-ask
    let s:Ls k a n p b in
        s k a n p b lsp-request
        # (asked while a message is handled: the round trip after the key waits)
        g_lsp_in @ if 0 s.synced! ret end
        g_headless @ if s over lsp-wait end
    end
end

global g_lsp_msg                # the message being handled (its JSON root)
global g_lsp_in                 # > 0 while a message is handled

# Whether the text starts with the prefix, ASCII case ignored.
[*, addr:ptr, len:int, prefix:ptr | prefix_len:int] -> [* | bool]
word lsp-ci-prefix?
    let a n pa pn in
        pn n > if 0 ret end
        pn for i in a i + u8@ low pa i + u8@ low != if 0 ret end end
        1
    end
end

# A message's header's Content-Length, -1 for none.
[*, addr:ptr | len:int] -> [* | n:int]
word lsp-clen
    let a n in
        a n lines
        let sl in
            -1
            sl strlist_len for j in
                j sl swap strlist_get trim
                let la ln in
                    la ln "content-length:" lsp-ci-prefix? if
                        drop la 15 + ln 15 - trim parse_int not if drop -1 end
                    end
                end
            end
            sl strlist_free
        end
    end
end

# What is done with of what the server wrote dropped.
[* | ls:Ls] -> [*]
word lsp-rbuf-cut
    let s:Ls in
        s.rbuf@
        let sb in
            s.rpos@ 0 > if
                sb strbuf_data dup s.rpos@ + sb strbuf_len s.rpos@ - memmove
                sb sb strbuf_len s.rpos@ - 0 max strbuf_truncate drop
                0 s.rpos!
            end
        end
    end
end

const LSP_HEAD_MAX 65536        # a message's header is shorter

# The whole messages the server wrote, handled: how many.  (A message is
# passed over before it is handled: this word may run again meanwhile,
# see lsp-dispatch.)  A server that writes no messages is killed.
[* | ls:Ls] -> [* | n:int]
word lsp-parse
    0
    let s count_ in
        begin
            s Ls.rbuf@ strbuf_str s Ls.rpos@ - swap s Ls.rpos@ + swap
            let a n in
                a n LSP_HEAD_MAX min "\r\n\r\n" index_of
                dup 0 < if
                    drop
                    n LSP_HEAD_MAX >= if
                        s dup Ls.rbuf@ strbuf_len Ls.rpos!
                        s "what it writes are no messages: stopped" lsp-say-err
                        s LS_FAILED Ls.state!
                        s Ls.pid@ 0 > if s Ls.pid@ SIGKILL kill ignore end
                    end
                    break
                end
                let he in
                    a he lsp-clen
                    let len in
                        len 0 < if s dup Ls.rpos@ he 4 + + Ls.rpos! continue end
                        n he 4 + len + < if break end
                        s dup Ls.rpos@ he 4 + len + + Ls.rpos!
                        a he + 4 + len json_parse
                        dup if s swap lsp-dispatch 1 count_+! else drop end
                    end
                end
            end
        again
        s lsp-rbuf-cut
        count_
    end
end

# What the server wrote (until it would block, 4 MB at most: the rest the
# next time) read and its messages handled; at the end of its output, its
# end seen to (lsp-eof).
[* | ls:Ls] -> [*]
word lsp-read-avail
    0
    let s eof in
        s Ls.outfd@ 0 < if ret end
        64 for
            s Ls.rbuf@ 65536 strbuf_reserve drop
            s Ls.outfd@ s Ls.rbuf@ strbuf_data s Ls.rbuf@ strbuf_len + 65536 syscall.read
            let got in
                got 0 > if
                    s Ls.rbuf@ 8 + s Ls.rbuf@ strbuf_len got + !
                elif got 0 == if
                    1 eof! break
                elif got -4 != if
                    break
                end
            end
        end
        s lsp-parse
        g_headless @ not over 0 > and if draw g_scr @ tui_render end
        drop
        eof if s lsp-eof end
    end
end

# What the server wrote on stderr, on its log.
[* | ls:Ls] -> [*]
word lsp-on-err
    4096 alloc
    let s:Ls buf in
        begin
            s.errfd@ 0 < if break end
            s.errfd@ buf 4096 syscall.read
            let got in
                got 0 > if
                    s buf got lsp-log-add
                elif got 0 == if
                    s.w_err@ dup if ev_cancel else drop end 0 s.w_err!
                    s.errfd@ close ignore -1 s.errfd!
                    break
                elif got -4 != if
                    break
                end
            end
        again
        buf 4096 free
    end
end

[* | fd:any] -> [*]
word lsp-nonblock dup F_GETFL 0 syscall.fcntl O_NONBLOCK bor F_SETFL swap syscall.fcntl drop end

# The watchers of the server's descriptors cancelled, the descriptors
# closed.
[* | ls:Ls] -> [*]
word lsp-close-fds
    let s:Ls in
        s.w_out@ dup if ev_cancel else drop end 0 s.w_out!
        s.w_err@ dup if ev_cancel else drop end 0 s.w_err!
        s.w_in@ dup if ev_cancel else drop end 0 s.w_in!
        s.infd@ 0 >= if s.infd@ close ignore end -1 s.infd!
        s.outfd@ 0 >= if s.outfd@ close ignore end -1 s.outfd!
        s.errfd@ 0 >= if s lsp-on-err end
        s.errfd@ 0 >= if s.errfd@ close ignore end -1 s.errfd!
        s.wbuf@ strbuf_reset drop s.rbuf@ strbuf_reset drop 0 s.rpos! s.queue@ strbuf_reset drop
    end
end

# The server's requests not answered and its initialize's answer
# dropped; its documents not open in it any more.
[* | ls:Ls] -> [*]
word lsp-forget
    let s:Ls in
        s.reqs@ da_len for j in j s.reqs@ swap da_get lsp-req-free end
        s.reqs@ da_clear drop
        s.init@ if s.init@ json_free end
        0 s.init! 0 s.caps! 0 s.sync! 16 s.enc!
        s lsp-docs-closed
    end
end

# The child's exit code, waited for up to ms milliseconds; then it is
# killed.
[*, pid:Pid | ms:int] -> [* | code:int]
word lsp-reap
    let pid ms in
        monotonic_ns ms 1000000 * +
        let dl in
            begin
                pid WNOHANG waitpid
                if 2drop -1 ret end
                over pid == if nip exit_code ret end
                2drop
                monotonic_ns dl >= if
                    pid SIGKILL kill ignore pid wait_code ret
                end
                5000000 sleep_ns
            again
        end
    end
end

# The server's output ended: on a terminal the loop tells its end
# (lsp-ended); without one, waited for (one that runs on is stopped).
[* | ls:Ls] -> [*]
word lsp-eof
    let s:Ls in
        s.w_out@ dup if ev_cancel else drop end 0 s.w_out!
        s.outfd@ 0 >= if s.outfd@ close ignore end -1 s.outfd!
        s.w_child@ 0 == if
            s.pid@ 0 > if
                monotonic_ns
                s.pid@ 2000 lsp-reap
                let t0 code in
                    monotonic_ns t0 - 2000000000 < if s code lsp-ended else 0 s.pid! s lsp-hung end
                end
            end
        end
    end
end

# The server ended (the exit code): started again after a pause (250 ms,
# doubled each time, to 8 s; without a terminal at its next use), unless
# it was not found or it ended more than five times.
[*, ls:Ls | code:int] -> [*]
word lsp-ended
    let s code in
        s 0 Ls.w_child! s 0 Ls.pid!
        s Ls.state@
        let was in
            s lsp-close-fds
            s lsp-forget
            was is? [LS_OFF | LS_FAILED] if s LS_OFF Ls.state! ret end
            was LS_INIT == code 127 == and if
                s LS_FAILED Ls.state!
                s Ls.conf@ LsConf.said@ not if
                    s Ls.conf@ 1 LsConf.said!
                    s "could not start " s Ls.conf@ LsConf.cmd@ s Ls.conf@ LsConf.cmdn@ str_cat lsp-say-err-str
                end
                ret
            end
            s dup Ls.deaths@ 1 + Ls.deaths!
            s Ls.deaths@ 5 > if
                s LS_FAILED Ls.state!
                s "it ended too often (:lsp restart starts it again)" lsp-say-err
                ret
            end
            s LS_DEAD Ls.state!
            64 strbuf_new "it ended (exit code " strbuf_append code strbuf_append_int "); started again" strbuf_append
            dup strbuf_str s -rot lsp-say-err strbuf_free
            g_headless @ not if
                s g_loop @ 250 s Ls.deaths@ 1 - shl 8000 min 0 q( s | drop s 0 Ls.timer! s lsp-start ) ev_timer ignore Ls.timer!
            end
        end
    end
end

# initialize's params: lev, the root, what the client does.
[* | ls:Ls] -> [* | node:ptr]
word lsp-init-params
    let s:Ls in
        s.root@ s.rootn@ lsp_path_to_uri
        let ua un in
            json_new_object
            "processId" getpid as int json_new_int json_set
            "clientInfo" json_new_object "name" "lev" json_new_str json_set json_set
            "rootUri" ua un json_new_str json_set
            "rootPath" s.root@ s.rootn@ json_new_str json_set
            "workspaceFolders" json_new_array
                json_new_object "uri" ua un json_new_str json_set
                "name" s.root@ s.rootn@ path_base json_new_str json_set json_push
            json_set
            "capabilities" lsp-client-caps json_set
            ua un str_free
        end
    end
end

# A JSON array of the text's words (between spaces).
[*, addr:ptr | len:int] -> [* | node:ptr]
word lsp-strs
    lsp-words
    let sl in
        json_new_array
        sl strlist_len for j in j sl swap strlist_get json_new_str json_push end
        sl lsp-sl-free
    end
end

[*] -> [* | node:ptr]
word lsp-true 1 json_new_bool end

# What lev does of the protocol.
[*] -> [* | node:ptr]
word lsp-client-caps
    json_new_object
    "general" json_new_object "positionEncodings" "utf-8 utf-16" lsp-strs json_set json_set
    "workspace" json_new_object
        "applyEdit" lsp-true json_set
        "workspaceEdit" json_new_object "documentChanges" lsp-true json_set
            "resourceOperations" "create rename delete" lsp-strs json_set json_set
        "symbol" json_new_object json_set
        "executeCommand" json_new_object json_set
        "workspaceFolders" lsp-true json_set
        "configuration" lsp-true json_set
        "semanticTokens" json_new_object "refreshSupport" lsp-true json_set json_set
        "inlayHint" json_new_object "refreshSupport" lsp-true json_set json_set
    json_set
    "textDocument" json_new_object
        "synchronization" json_new_object "didSave" lsp-true json_set json_set
        "publishDiagnostics" json_new_object "versionSupport" lsp-true json_set json_set
        "hover" json_new_object "contentFormat" "plaintext markdown" lsp-strs json_set json_set
        "definition" json_new_object "linkSupport" lsp-true json_set json_set
        "declaration" json_new_object "linkSupport" lsp-true json_set json_set
        "references" json_new_object json_set
        "completion" json_new_object
            "completionItem" json_new_object "snippetSupport" lsp-true json_set json_set
            "contextSupport" lsp-true json_set
        json_set
        "signatureHelp" json_new_object
            "signatureInformation" json_new_object
                "parameterInformation" json_new_object "labelOffsetSupport" lsp-true json_set json_set
            json_set
            "contextSupport" lsp-true json_set
        json_set
        "rename" json_new_object json_set
        "codeAction" json_new_object
            "codeActionLiteralSupport" json_new_object
                "codeActionKind" json_new_object
                    "valueSet" "quickfix refactor refactor.extract refactor.inline refactor.rewrite source source.organizeImports" lsp-strs
                    "" json_new_str json_push json_set
                json_set
            json_set
            "resolveSupport" json_new_object "properties" "edit" lsp-strs json_set json_set
        json_set
        "formatting" json_new_object json_set
        "rangeFormatting" json_new_object json_set
        "inlayHint" json_new_object json_set
        "semanticTokens" json_new_object
            "requests" json_new_object "full" lsp-true json_set json_set
            "tokenTypes" "namespace type class enum interface struct typeParameter parameter variable property enumMember event function method macro keyword modifier comment string number regexp operator decorator" lsp-strs json_set
            "tokenModifiers" json_new_array json_set
            "formats" "relative" lsp-strs json_set
        json_set
        "documentSymbol" json_new_object "hierarchicalDocumentSymbolSupport" lsp-true json_set json_set
    json_set
end

# The command the server runs as, split at spaces (a strlist of new
# strings): l2's `l2 lsp` the tree's build/l2lsp when it has one.
[* | ls:Ls] -> [* | sl:List(str)]
word lsp-cmd-parts
    let s:Ls in
        s.conf@
        let c:LsConf in
            c lsp-l2-conf? c.cmd@ c.cmdn@ "l2 lsp" streq and if
                ll_root @ ll_root_n @ "build/l2lsp" path_join
                2dup is_file? if strlist_new -rot strlist_push ret end
                str_free
            end
            c.cmd@ c.cmdn@ lsp-words
        end
    end
end

# The server started (its program not found: said once), initialize sent
# (without a terminal, its answer waited for).
[* | ls:Ls] -> [*]
word lsp-start
    let s in
        s Ls.state@ is? [LS_INIT | LS_READY] if ret end
        s Ls.timer@ if s Ls.timer@ ev_cancel s 0 Ls.timer! end
        g_lsp_pipe @ not if SIGPIPE lsp-sigpipe.cb signal_handle ignore 1 g_lsp_pipe! end
        s lsp-cmd-parts
        let parts in
            parts strlist_len 0 == if parts lsp-sl-free s LS_FAILED Ls.state! ret end
            parts 0 strlist_get which
            if str_free else
                2drop
                s LS_FAILED Ls.state!
                s Ls.conf@ LsConf.said@ not if
                    s Ls.conf@ 1 LsConf.said!
                    s parts 0 strlist_get " not found" str_cat lsp-say-err-str
                end
                parts lsp-sl-free ret
            end
            open_pipe open_pipe open_pipe
            let in_r in_w why1 out_r out_w why2 err_r err_w why3 in
                why1 why2 or why3 or if
                    s LS_FAILED Ls.state! s "no pipe for the server" lsp-say-err
                    parts lsp-sl-free ret
                end
                parts 0 strlist_get cmd_new
                parts strlist_len 1 - for j in j parts swap 1 + strlist_get cmd_arg end
                s Ls.root@ s Ls.rootn@ cmd_cwd
                dup in_r out_w err_w cmd_spawn_fds
                rot cmd_free
                in_r close ignore out_w close ignore err_w close ignore
                let pid err in
                    err if
                        in_w close ignore out_r close ignore err_r close ignore
                        s LS_FAILED Ls.state!
                        s "cannot run " parts 0 strlist_get str_cat lsp-say-err-str
                        parts lsp-sl-free ret
                    end
                    in_w lsp-nonblock out_r lsp-nonblock err_r lsp-nonblock
                    s pid Ls.pid! s in_w Ls.infd! s out_r Ls.outfd! s err_r Ls.errfd!
                    s LS_INIT Ls.state! s 1 Ls.synced!
                    s Ls.rbuf@ strbuf_reset drop s 0 Ls.rpos! s Ls.wbuf@ strbuf_reset drop s Ls.queue@ strbuf_reset drop
                    g_headless @ not if
                        s g_loop @ out_r EPOLLIN q( s | drop s lsp-read-avail ) ev_on_fd ignore Ls.w_out!
                        s g_loop @ err_r EPOLLIN q( s | drop s lsp-on-err ) ev_on_fd ignore Ls.w_err!
                        s g_loop @ pid q( s | s swap lsp-ended ) ev_child ignore Ls.w_child!
                    end
                end
            end
            parts lsp-sl-free
        end
        s LQ_INIT "initialize" s lsp-init-params 0 lsp-ask drop
    end
end

# initialize answered: its capabilities kept, initialized sent, the
# documents opened, then what waited sent.
[*, ls:Ls | result:ptr] -> [*]
word lsp-on-init
    let s:Ls r in
        1 g_lsp_keep! s g_lsp_msg @ Ls.init!
        r "capabilities" json_get
        let caps in
            caps s.caps!
            caps "textDocumentSync" json_get
            dup json_type JSON_OBJECT == if "change" json_get end
            json_int s swap Ls.sync!
            caps "positionEncoding" json_get json_str "utf-8" streq if 8 else 16 end s swap Ls.enc!
        end
        LS_READY s.state!
        s "initialized" json_new_object lsp-notify
        s lsp-open-docs
        s.wbuf@ s.queue@ strbuf_str strbuf_append drop
        s.queue@ strbuf_reset drop
        s lsp-try-write
    end
end

# An error answer's message (a part of it).
[* | error:ptr] -> [*, addr:ptr | len:int]
word lsp-err-text "message" json_get json_str end

# The answer to a request (its result; 0 for null), done as its kind says.
[*, ls:Ls, req:Lreq | result:ptr] -> [*]
word lsp-answered
    let s r:Lreq res in
        r.kind@
        dup LQ_INIT == if drop s res lsp-on-init
        elif dup LQ_SYNC == if drop
        elif dup LQ_SHUTDOWN == if drop
        else drop s r res lsp-answered-more
        end
    end
end

# An answer from the server: done as the request it answers asked (an
# error said, but for a cancelled or stale request's).
[*, ls:Ls, id:int | message:ptr] -> [*]
word lsp-answer
    let s:Ls id m in
        s id lsp-req-find
        dup 0 < if drop ret end
        s.reqs@ swap da_remove nip
        let r:Lreq in
            m "error" json_get
            let e in
                e if
                    r.kind@ LQ_INIT == if
                        LS_FAILED s.state!
                        s "initialize failed: " e lsp-err-text str_cat lsp-say-err-str
                    else
                        e "code" json_get json_int
                        let c in
                            c -32800 != c -32801 != and r.kind@ LQ_SYNC != and if
                                s e lsp-err-text lsp-say-err
                            end
                        end
                        r.kind@ LQ_FIX == if fix-stop end
                        r.kind@ LQ_FIXRES == if r 0 fix-on-resolved end
                    end
                else
                    s r m "result" json_get dup json_type JSON_NULL == if drop 0 end lsp-answered
                end
            end
            r lsp-req-free
        end
    end
end

# A notification from the server: diagnostics, a message to show or to
# log.
[*, ls:Ls, method:ptr, method_len:int | params:ptr] -> [*]
word lsp-notified
    let s a n p in
        a n "textDocument/publishDiagnostics" streq if s p lsp-on-diags ret end
        a n "window/showMessage" streq if
            p "message" json_get json_str
            p "type" json_get json_int 2 <= if s -rot lsp-say-err else s -rot lsp-say end
            ret
        end
        a n "window/logMessage" streq if
            s p "message" json_get json_str lsp-log-add s "\n" lsp-log-add
        end
    end
end

# A request from the server answered: an edit applied, the configuration
# (none: nulls), what lev need not do (null), anything else an error.
[*, ls:Ls, id:ptr, method:ptr, method_len:int | params:ptr] -> [*]
word lsp-server-request
    let s:Ls id a n p in
        a n "workspace/applyEdit" streq if
            s p "edit" json_get lsp-apply-wsedit
            let ok in s id json_new_object "applied" ok json_new_bool json_set lsp-reply-to end
            ret
        end
        a n "workspace/configuration" streq if
            json_new_array
            p "items" json_get json_len for json_new_null json_push end
            s id rot lsp-reply-to ret
        end
        a n "workspace/workspaceFolders" streq if
            s.root@ s.rootn@ lsp_path_to_uri
            let ua un in
                json_new_array json_new_object "uri" ua un json_new_str json_set
                "name" s.root@ s.rootn@ path_base json_new_str json_set json_push
                ua un str_free
            end
            s id rot lsp-reply-to ret
        end
        a n is? ["workspace/semanticTokens/refresh" | "workspace/inlayHint/refresh"] if
            s lsp-docs-dirty s id 0 lsp-reply-to ret
        end
        a n "window/showMessageRequest" streq if
            s p "message" json_get json_str lsp-say
            s id 0 lsp-reply-to ret
        end
        a n is? ["client/registerCapability" | "client/unregisterCapability" |
            "window/workDoneProgress/create" | "workspace/diagnostic/refresh" |
            "workspace/codeLens/refresh"] if
            s id 0 lsp-reply-to ret
        end
        s id -32601 "lev does not do " a n str_cat 2dup >r >r lsp-reply-err r> r> str_free
    end
end

# A message from the server handled (then freed, unless it is kept).  One
# may come while another is handled (lsp-try-write reads while it waits).
[*, ls:Ls | message:ptr] -> [*]
word lsp-dispatch
    g_lsp_msg @ g_lsp_keep @
    let s m m0 k0 in
        1 g_lsp_in+!
        0 g_lsp_keep! m g_lsp_msg!
        m "method" json_get json_str m "id" json_get
        let ma mn id in
            mn 0 == if
                id json_type JSON_INT == if s id json_int m lsp-answer end
            elif id json_type is? [JSON_INT | JSON_STRING] if
                s id ma mn m "params" json_get lsp-server-request
            else
                s ma mn m "params" json_get lsp-notified
            end
        end
        g_lsp_keep @ not if m json_free end
        m0 g_lsp_msg! k0 g_lsp_keep!
        -1 g_lsp_in+!
    end
end

# A server's record (not started), on the list.
[*, conf:LsConf, root:ptr | root_len:int] -> [* | ls:Ls]
word lsp-new
    let c ra rn in
        Ls.size halloc
        let s:Ls in
            c s.conf!
            ra rn str_copy s swap Ls.rootn! s swap Ls.root!
            0 s.pid! -1 s.infd! -1 s.outfd! -1 s.errfd!
            s 4096 strbuf_new Ls.rbuf! 0 s.rpos! s 256 strbuf_new Ls.wbuf! s 256 strbuf_new Ls.queue!
            LS_OFF s.state! 0 s.next_id! s 8 da_new Ls.reqs!
            0 s.init! 0 s.caps! 0 s.sync! 16 s.enc!
            0 s.w_out! 0 s.w_err! 0 s.w_in! 0 s.w_child! 0 s.timer!
            0 s.deaths! s 256 strbuf_new Ls.log! 1 s.synced!
            g_lsp_servers s push
            s
        end
    end
end

# The configuration's server for the root: the one there is, else a new
# one, started.
[*, conf:LsConf, root:ptr | root_len:int] -> [* | ls:any]
word lsp-server-at
    let c ra rn in
        g_lsp_servers @ da_len for j in
            j g_lsp_servers @ swap da_get
            dup Ls.conf@ c == over Ls.root@ 2 pick Ls.rootn@ ra rn streq and if
                dup Ls.state@ LS_OFF == over Ls.state@ LS_DEAD == or if dup lsp-start end
                ret
            end
            drop
        end
        c ra rn lsp-new
        dup lsp-start
    end
end

# Whether the server takes requests (started again first when it ended;
# while it starts, they wait for it).
[* | ls:Ls] -> [* | bool]
word lsp-up?
    let s:Ls in
        s 0 == if 0 ret end
        s.state@ LS_DEAD == if s lsp-start end
        s.state@ is? [LS_READY | LS_INIT]
    end
end

# The server asked to end (shutdown, then exit), waited for a second,
# then killed.
[* | ls:Ls] -> [*]
word lsp-stop
    let s:Ls in
        s.timer@ if s.timer@ ev_cancel 0 s.timer! end
        s.state@ LS_READY == if
            s LQ_SHUTDOWN "shutdown" 0 0 lsp-request
            s swap 1000 lsp-wait-ms
            s "exit" 0 lsp-notify
        end
        s.w_child@ dup if ev_cancel else drop end 0 s.w_child!
        s.infd@ 0 >= if s.infd@ close ignore -1 s.infd! end
        s.pid@ 0 > if s.pid@ 1000 lsp-reap drop end
        0 s.pid!
        s lsp-close-fds
        s lsp-forget
        LS_OFF s.state!
    end
end

# Every server stopped (lev ends).
[*] -> [*]
word lsp-stop-all
    g_lsp_servers @ 0 == if ret end
    g_lsp_servers @ da_len for j in j g_lsp_servers @ swap da_get lsp-stop end
end

# The client's state, and the servers lev knows.
[*] -> [*]
word lsp-init
    8 da_new g_lsp_confs! 8 da_new g_lsp_servers!
    30000 g_lsp_wait_ms!
    1 g_lsp_on! 0 g_lsp_l2! 1 g_lsp_hints! 1 g_lsp_sem! 1 g_wordkinds!
    lsp-conf-defaults
    cm-defaults
    ws-default
end
