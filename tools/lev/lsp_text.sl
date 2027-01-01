# tools/lev/lsp_text - language servers: the buffers' documents, positions, K, gd, gD, gr
# (a part of tools/lev/main.sl).

# ---------------------------------------------------------------------------
#  Language servers: the buffers' documents

# A buffer's document in its server: its URI, language, version, the text
# as the server has it and the changes not sent yet.
struct Ldoc
    field ls
    field uri                   # (a string it owns)
    field urin
    field lang                  # the languageId (a string it owns)
    field langn
    field ver
    field open                  # 1 while the server has it open
    field shadow                # the text as the server has it (a strbuf; changes sent one by one)
    field pend                  # the changes not sent yet (a JSON array; 0: none)
    field npend
    field full                  # 1: the whole text is sent next
    field dirty                 # 1: its inlay hints and semantic tokens to ask for again
    field sem                   # its semantic tokens: line, column, length, colour (4 cells each; a dyn_arr)
    field semx                  # ... the first of each line's (a dyn_arr, a cell a line, and one more)
    field hints                 # its inlay hints: line, column, text, text length (a dyn_arr, 4 cells each)
    field djs                   # its diagnostics as the server sent them (JSON, a strbuf)
end

# The buffer's document, 0 for none.
[* | buf:Buf] -> [* | doc:Ldoc]
word lsp-doc dup if Buf.lsp@ end end

# The buffer's server, 0 for none.
[* | buf:Buf] -> [* | ls:Ls]
word lsp-of lsp-doc dup if Ldoc.ls@ end end

# The buffer given to its language's server (started on its first file;
# one for each project root), unless it has one or none is for it.
[* | buf:Buf] -> [*]
word lsp-attach
    let b:Buf in
        b 0 == if ret end
        b.lsp@ b large? or if ret end
        b lsp-conf-for
        let c:LsConf in
            c 0 == if ret end
            b buf-abs
            let pa pn in
                c pa pn lsp-root-of
                let ra rn in
                    c ra rn lsp-server-at
                    ra rn str_free
                end
                Ldoc.size halloc
                let s:Ls d:Ldoc in
                    s d.ls!
                    pa pn lsp_path_to_uri d swap Ldoc.urin! d swap Ldoc.uri!
                    b lsp-ext c.name@ c.namen@ lsp-lang-id str_copy d swap Ldoc.langn! d swap Ldoc.lang!
                    0 d.ver! 0 d.open! d 64 strbuf_new Ldoc.shadow!
                    0 d.pend! 0 d.npend! 0 d.full! 1 d.dirty!
                    d 16 da_new Ldoc.sem! d 16 da_new Ldoc.semx! d 8 da_new Ldoc.hints!
                    d 64 strbuf_new Ldoc.djs!
                    d b.lsp!
                    s.state@ LS_READY == if b lsp-doc-open end
                end
                pa pn str_free
            end
        end
    end
end

# The document's inlay hints dropped.
[* | doc:Ldoc] -> [*]
word lsp-hints-clear
    Ldoc.hints@
    let hs in
        hs da_len 4 / for j in j 4 * 2 + hs over da_get hs rot 1 + da_get str_free end
        hs da_clear drop
    end
end

# The buffer's document closed in its server (didClose) and dropped.
[* | buf:Buf] -> [*]
word lsp-detach
    let b:Buf in
        b lsp-doc
        let d:Ldoc in
            d 0 == if ret end
            d.open@ d.ls@ Ls.state@ LS_READY == and if
                d.ls@ "textDocument/didClose"
                json_new_object "textDocument" json_new_object "uri" d.uri@ d.urin@ json_new_str json_set json_set
                lsp-notify
            end
            d.uri@ d.urin@ str_free d.lang@ d.langn@ str_free
            d.shadow@ strbuf_free d.pend@ if d.pend@ json_free end
            d lsp-hints-clear d.hints@ da_free d.sem@ da_free d.semx@ da_free
            d.djs@ strbuf_free
            d hfree
            0 b.lsp!
        end
    end
end

# The buffers whose documents are the server's (a new dyn_arr).
[* | ls:Ls] -> [* | arr:ptr]
word lsp-docs-of
    8 da_new
    let s arr in
        g_bufs @ da_len for j in
            j g_bufs @ swap da_get
            dup lsp-of s == if arr swap da_push arr! else drop end
        end
        arr
    end
end

# The server's documents not open in it (it ended).
[* | ls:Ls] -> [*]
word lsp-docs-closed
    lsp-docs-of
    let arr in
        arr da_len for j in
            j arr swap da_get lsp-doc
            let d:Ldoc in
                0 d.open!
                d.pend@ if d.pend@ json_free end 0 d.pend! 0 d.npend!
            end
        end
        arr da_free
    end
end

# The server's documents' hints and tokens to ask for again.
[* | ls:Ls] -> [*]
word lsp-docs-dirty
    lsp-docs-of
    let arr in
        arr da_len for j in j arr swap da_get lsp-doc 1 Ldoc.dirty! end
        arr da_free
    end
end

# The server's documents opened in it (it is ready).
[* | ls:Ls] -> [*]
word lsp-open-docs
    lsp-docs-of
    let arr in
        arr da_len for j in j arr swap da_get lsp-doc-open end
        arr da_free
    end
end

# Without a terminal: a round trip to the server after notifications (a
# request it answers, if only with an error: what it sent before is read
# then, its diagnostics as they are).
[* | ls:Ls] -> [*]
word lsp-sync
    let s:Ls in
        s.synced@ s.state@ LS_READY != or if ret end
        1 s.synced!
        s LQ_SYNC "lev/sync" 0 0 lsp-ask drop
    end
end

# Without a terminal, after each key: the changes sent, the servers that
# were told something waited for, the hints and tokens asked for again.
[*] -> [*]
word lsp-pump
    g_lsp_servers @ da_len 0 == if ret end
    # (one that ended: started again now, where a terminal's loop would after a pause)
    g_lsp_servers @ da_len for j in j g_lsp_servers @ swap da_get dup Ls.state@ LS_DEAD == if lsp-start else drop end end
    lsp-flush-all
    g_lsp_servers @ da_len for j in j g_lsp_servers @ swap da_get lsp-sync end
    lsp-refresh-all
    fix-look
end

[* | ls:Ls] -> [*, addr:ptr | len:int]
word lsp-state-name
    Ls.state@
    dup LS_OFF == if drop "stopped" ret end
    dup LS_INIT == if drop "starting" ret end
    dup LS_READY == if drop "running" ret end
    LS_DEAD == if "ended (started again soon)" else "not running (:lsp restart)" end
end

# The servers started and those configured, as :lsp shows them (a new
# string).
[*] -> [*, addr:ptr | len:int]
word lsp-status
    256 strbuf_new
    let sb in
        g_lsp_servers @ da_len for j in
            j g_lsp_servers @ swap da_get
            let s:Ls in
                sb s lsp-name strbuf_append ": " strbuf_append s lsp-state-name strbuf_append
                s.pid@ if " (pid " strbuf_append s.pid@ as int strbuf_append_int 41 strbuf_append_char end
                " in " strbuf_append s.root@ s.rootn@ strbuf_append 10 strbuf_append_char drop
            end
        end
        g_lsp_servers @ da_len 0 == if sb "no server started\n" strbuf_append drop end
        sb "servers (:set " strbuf_append g_lsp_on @ not if "no" strbuf_append end "lsp, :set " strbuf_append
        g_lsp_l2 @ not if "no" strbuf_append end "l2lsp):\n" strbuf_append drop
        g_lsp_confs @ da_len for j in
            j g_lsp_confs @ swap da_get
            let c:LsConf in
                sb "  " strbuf_append c.name@ c.namen@ strbuf_append " (" strbuf_append
                c.exts@ lsp-sl-join
                let ja jn in ja jn strbuf_append ja jn str_free end
                "): " strbuf_append
                c.cmdn@ if c.cmd@ c.cmdn@ else "none" end strbuf_append 10 strbuf_append_char drop
            end
        end
        sb strbuf_detach
    end
end

# :lsp restart: the server stopped and started again.
[* | ls:Ls] -> [*]
word lsp-restart
    let s:Ls in
        s 0 == if "lsp: no server for this buffer" say-err ret end
        s lsp-stop 0 s.deaths! s.conf@ 0 LsConf.said!
        s lsp-start
    end
end

# :lsp log: what the server wrote on stderr and logged, over the windows.
[* | ls:Ls] -> [*]
word lsp-show-log
    let s:Ls in
        s 0 == if "lsp: no server for this buffer" say-err ret end
        s.log@ strbuf_len 0 == if "lsp: the log is empty" say ret end
        s.log@ strbuf_str popup
    end
end

# The current buffer's server (the buffer given one first), 0 for none.
[*] -> [* | ls:Ls]
word lsp-cur cbuf lsp-attach cbuf lsp-of end

# :lsp: the servers (configured, started); :lsp restart, :lsp stop (the
# current buffer's), :lsp log (what it wrote on stderr and logged);
# :lsp server NAME EXTS [CMD], :lsp root NAME MARKERS (see lsp-server,
# lsp-root).
[*] -> [*]
word ex-lsp
    ex-arg trim split_ws
    let parts in
        parts strlist_len 0 == if lsp-status 2dup popup str_free parts strlist_free ret end
        parts 0 strlist_get
        let va vn in
            va vn "server" streq parts strlist_len 3 >= and if
                ex-arg trim
                let a n in
                    parts 2 strlist_get drop a - n over -
                    let off rest in
                        a off + rest 32 index_of_byte
                        dup 0 < if drop rest end
                        let el in
                            parts 1 strlist_get a off + el a off + el + rest el - lsp-server
                        end
                    end
                end
            elif va vn "root" streq parts strlist_len 3 >= and if
                parts 1 strlist_get parts 2 strlist_get lsp-root
            elif va vn "restart" streq if
                lsp-cur lsp-restart
            elif va vn "stop" streq if
                cbuf lsp-of dup 0 == if drop "lsp: no server for this buffer" say-err else lsp-stop end
            elif va vn "log" streq if
                cbuf lsp-of lsp-show-log
            else
                "lsp: restart, stop, log, server NAME EXTS [CMD] or root NAME MARKERS" say-err
            end
        end
        parts strlist_free
    end
end command "lsp"

# :action: the language server's code actions here, in a menu.
[*] -> [*]
word ex-action
    cbuf "codeActionProvider" lsp-cap
    dup 0 == if drop "action: no language server with code actions" say-err ret end
    lsp-actions
end command "action"

# After :set lsp or l2lsp: the buffers that should not have a server let
# go of theirs (their diagnostics too), those shown that should given one.
[*] -> [*]
word lsp-reconsider
    g_bufs @ da_len for j in
        j g_bufs @ swap da_get
        let b:Buf in
            b.lsp@ if
                b lsp-conf-for 0 == if b lsp-detach b diags-clear end
            elif b.seen@ if
                b lsp-attach
            end
        end
    end
end

# ---------------------------------------------------------------------------
#  Language servers: positions (lines from 0, characters in UTF-8 bytes or
#  UTF-16 units as the server counts them), the texts' changes

# The bytes of the UTF-8 character the byte starts (1 for one that does
# not start one).
[* | byte:int] -> [* | n:int]
word lsp-u8len
    dup 240 >= if drop 4 ret end
    dup 224 >= if drop 3 ret end
    192 >= if 2 else 1 end
end

# The UTF-16 units of the UTF-8 text.
[*, addr:ptr | len:int] -> [* | n:int]
word lsp-u16-count
    0 0
    let a n p c_ in
        while p n < do
            a p + u8@
            let b in
                b 240 >= if 2 c_+! else 1 c_+! end
                b lsp-u8len p+!
            end
        end
        c_
    end
end

# The byte offset of the UTF-16 unit in the UTF-8 text (its length past
# its end).
[*, addr:ptr, len:int | units:int] -> [* | offset:int]
word lsp-u16-off
    0 0
    let a n ch p u in
        while p n < u ch < and do
            a p + u8@
            let b in
                b 240 >= if 2 u+! else 1 u+! end
                b lsp-u8len p+!
            end
        end
        p n min
    end
end

# The position's character on its line (in the server's units).
[*, enc:int, tb:ptr, line:int | pos:int] -> [* | character:any]
word lsp-col
    let enc tb l p in
        tb l tb_line_start
        let ls in
            enc 8 == if p ls - ret end
            tb ls p ls - tb_slice
            let a n in a n lsp-u16-count a n str_free end
        end
    end
end

# The server's position of a place in the text.
[*, enc:int, tb:ptr | pos:int] -> [*, line:any | character:any]
word lsp-pos-of
    let enc tb p in
        tb p tb_line_of
        dup enc tb rot p lsp-col
    end
end

# The place in the text of the server's position (at most its line's end;
# past the last line, the text's end).
[*, enc:int, tb:ptr, line:int | character:int] -> [* | pos:any]
word lsp-byte
    let enc tb l ch in
        l 0 < if 0 ret end
        l tb tb_line_count >= if tb tb_len ret end
        tb l tb_line_start tb l tb_line_end
        let ls le in
            enc 8 == if ls ch 0 max + le min ret end
            tb ls le ls - tb_slice
            let a n in
                a n ch lsp-u16-off ls +
                a n str_free
            end
        end
    end
end

# The server's position of a byte offset in a text.
[*, enc:int, addr:ptr, len:int | offset:int] -> [*, line:any | character:any]
word lsp-text-pos
    let enc a n off in
        0 0 0
        let l ls i in
            while i off < i n < and do
                a i + u8@ 10 == if 1 l+! i 1 + ls! end
                1 i+!
            end
            l
            enc 8 == if off ls - else a ls + off ls - lsp-u16-count end
        end
    end
end

# The byte offset in a text of the server's position (at most its line's
# end; past the last line, the text's end).
[*, enc:any, addr:ptr, len:int, line:int | character:int] -> [* | offset:any]
word lsp-text-off
    let enc a n l ch in
        0 0
        let k i in
            while k l < i n < and do
                a i + u8@ 10 == if 1 k+! end
                1 i+!
            end
            k l < if n ret end
            a i + n i - 10 index_of_byte dup 0 < if drop n i - end
            let ll in
                enc 8 == if i ch 0 max ll min + ret end
                a i + ll ch lsp-u16-off i +
            end
        end
    end
end

# A Position's line and character.
[* | node:ptr] -> [*, line:int | character:int]
word lsp-jpos dup "line" json_get json_int swap "character" json_get json_int end

# The place in the buffer's text of a Position.
[*, ls:Ls, buf:Buf | position:ptr] -> [* | pos:any]
word lsp-jbyte
    let s:Ls b:Buf p in s.enc@ b.tb@ p lsp-jpos lsp-byte end
end

# {"uri": URI}.
[* | doc:Ldoc] -> [* | node:ptr]
word lsp-td let d:Ldoc in json_new_object "uri" d.uri@ d.urin@ json_new_str json_set end end

# {"uri": URI, "version": VERSION}.
[* | doc:Ldoc] -> [* | node:ptr]
word lsp-vtd let d:Ldoc in d lsp-td "version" d.ver@ json_new_int json_set end end

# The buffer whose document has the URI, 0 for none.
[*, uri:ptr | uri_len:int] -> [* | buf:ptr]
word lsp-uri-buf
    let ua un in
        g_bufs @ da_len for j in
            j g_bufs @ swap da_get
            dup lsp-doc dup if dup Ldoc.uri@ swap Ldoc.urin@ ua un streq else drop 0 end
            if ret end
            drop
        end
        0
    end
end

# The buffer's document opened in its server (didOpen, with its text).
[* | buf:Buf] -> [*]
word lsp-doc-open
    let b:Buf in
        b lsp-doc
        let d:Ldoc in
            d 0 == if ret end
            d.open@ d.ls@ Ls.state@ LS_READY != or if ret end
            d dup Ldoc.ver@ 1 + Ldoc.ver!
            b.tb@ tb_text
            let ta tn in
                d.shadow@ strbuf_reset ta tn strbuf_append drop
                d.ls@ "textDocument/didOpen"
                json_new_object "textDocument"
                    d lsp-vtd "languageId" d.lang@ d.langn@ json_new_str json_set
                    "text" ta tn json_new_str json_set
                json_set
                lsp-notify
                ta tn str_free
            end
            d.pend@ if d.pend@ json_free end
            1 d.open! 0 d.full! 0 d.pend! 0 d.npend! 1 d.dirty!
            lsp-arm
        end
    end
end

# On a terminal: the changes sent, and the hints and tokens asked for,
# 200 ms from now (unless that is set already).
[*] -> [*]
word lsp-arm
    g_headless @ g_lsp_timer @ or if ret end
    g_loop @ 200 0 q( drop 0 g_lsp_timer! lsp-flush-all lsp-refresh-all ) ev_timer ignore g_lsp_timer!
end

# The document's whole text sent next, not its changes.
[* | doc:Ldoc] -> [*]
word lsp-go-full
    let d:Ldoc in
        d.pend@ if d.pend@ json_free end
        0 d.pend! 0 d.npend! 1 d.full!
    end
end

# A change of the buffer's text (its listener's): for its server, as a
# range of the text as the server has it and the text there (once 64
# wait, or for a server that takes whole texts: the whole text).
[*, buf:Buf, pos:int, deleted:int, ins:ptr | ins_len:int] -> [*]
word lsp-changed
    let b:Buf pos dl ia na in
        b.lsp@
        let d:Ldoc in
            d.open@ not if ret end
            d.ls@ Ls.sync@
            let sy in
                sy 0 == if ret end
                lsp-arm
                1 d.dirty!
                d.full@ if ret end
                sy 1 == d.npend@ 64 >= or if d lsp-go-full ret end
                d.shadow@
                let sb in
                    d.ls@ Ls.enc@ sb strbuf_str pos lsp-text-pos
                    d.ls@ Ls.enc@ sb strbuf_str pos dl + lsp-text-pos
                    lsp_range
                    let r in json_new_object "range" r json_set "text" ia na json_new_str json_set end
                    d.pend@ dup 0 == if drop json_new_array end swap json_push d swap Ldoc.pend!
                    d dup Ldoc.npend@ 1 + Ldoc.npend!
                    # (the server's text as it will be)
                    pos sb strbuf_len min
                    let p in
                        p dl + sb strbuf_len min p -
                        let k in
                            sb strbuf_data p + dup k + sb strbuf_len p - k - memmove
                            sb sb strbuf_len k - strbuf_truncate drop
                        end
                        sb p ia na strbuf_insert drop
                    end
                end
            end
        end
    end
end

# The buffer's text replaced by another (:e!): the whole of it sent next.
[* | buf:Buf] -> [*]
word lsp-retext
    lsp-doc
    dup 0 == if drop ret end
    dup Ldoc.open@ if lsp-go-full lsp-arm else drop end
end

# The buffer's changes not sent yet sent (didChange).
[* | buf:Buf] -> [*]
word lsp-flush-doc
    let b:Buf in
        b lsp-doc
        let d:Ldoc in
            d 0 == if ret end
            d.open@ not if ret end
            d.full@ not d.pend@ 0 == and if ret end
            d dup Ldoc.ver@ 1 + Ldoc.ver!
            d.full@ if
                d.pend@ if d.pend@ json_free end
                b.tb@ tb_text
                let ta tn in
                    json_new_array json_new_object "text" ta tn json_new_str json_set json_push d swap Ldoc.pend!
                    d.shadow@ strbuf_reset ta tn strbuf_append drop
                    ta tn str_free
                end
            end
            d.ls@ "textDocument/didChange"
            json_new_object "textDocument" d lsp-vtd json_set "contentChanges" d.pend@ json_set
            lsp-notify
            0 d.pend! 0 d.npend! 0 d.full!
        end
    end
end

# Every buffer's changes not sent yet sent.
[*] -> [*]
word lsp-flush-all
    g_bufs @ da_len for j in j g_bufs @ swap da_get lsp-flush-doc end
end

# After :w: the buffer's server told (didSave; its text too when it asks
# for it), the buffer given one when its file is new.
[* | buf:Buf] -> [*]
word lsp-saved
    let b:Buf in
        b.lsp@ 0 == if b.seen@ if b lsp-attach end ret end
        b lsp-flush-doc
        b lsp-doc
        let d:Ldoc in
            d.open@ not if ret end
            json_new_object "textDocument" d lsp-td json_set
            d.ls@ Ls.caps@ "textDocumentSync" json_get "save" json_get "includeText" json_get json_bool if
                b.tb@ tb_text
                let ta tn in "text" ta tn json_new_str json_set ta tn str_free end
            end
            let ps in d.ls@ "textDocument/didSave" ps lsp-notify end
        end
    end
end

# The text with its newlines as spaces (a new string).
[*, addr:ptr | len:int] -> [*, addr:ptr | len:int]
word lsp-one-line
    str_copy
    let a n in
        n for j in j a swap + dup u8@ is? [10 | 13] if 32 u8! else drop end end
        a n rtrim
    end
end

# textDocument/publishDiagnostics: the buffer's diagnostics, as the
# compiler's are shown (the place underlined, the message under the
# windows, ]d [d).
[*, ls:Ls | params:ptr] -> [*]
word lsp-on-diags
    let s p in
        p "uri" json_get json_str lsp-uri-buf
        let b:Buf in
            b 0 == if ret end
            b lsp-of s != if ret end
            b diags-clear
            p "diagnostics" json_get
            let ds in
                ds json_len for j in
                    j ds swap json_at
                    let dj in
                        Diag.size halloc
                        let dg:Diag in
                            dj "range" json_get
                            let r in
                                s b r "start" json_get lsp-jbyte s b r "end" json_get lsp-jbyte
                                let sp ep in
                                    b.tb@ sp tb_line_of
                                    let l in
                                        l dg.line!
                                        dg sp b.tb@ l tb_line_start - Diag.col!
                                        ep b.tb@ l tb_line_end min sp - 1 max dg swap Diag.len!
                                    end
                                end
                            end
                            dj "severity" json_get json_int dup 0 == if drop 1 end 3 min dg swap Diag.sev!
                            dj "message" json_get json_str lsp-one-line dg swap Diag.msgn! dg swap Diag.msg!
                            0 dg.rec!
                            b.diags@ dg da_push b swap Buf.diags!
                        end
                    end
                end
                b lsp-doc Ldoc.djs@ strbuf_reset ds json_emit drop
            end
            b b buf-seq Buf.diag_chg!
            b p fix-on-diags
        end
    end
end

# ---------------------------------------------------------------------------
#  Language servers: K, gd, gD, gr

global g_lsp_rdata              # a string the next request keeps for its answer (0: none)
global g_lsp_rdatan

# The buffer's server when it does what the capability names (while it
# starts, any: the request waits), else 0.
[*, buf:Buf, name:ptr | name_len:int] -> [* | ls:Ls|0]
word lsp-cap
    let b ca cn in
        b lsp-buf-ok? not if 0 ret end
        b lsp-attach
        b lsp-of
        let s:Ls in
            s lsp-up? not if 0 ret end
            s.state@ LS_INIT == if s ret end
            s.caps@ ca cn json_get
            dup 0 == if drop 0 ret end
            lsp-cap-on? not if 0 ret end
            s
        end
    end
end

# {"textDocument": ..., "position": ...} of the place in the buffer.
[*, buf:Buf | pos:int] -> [* | node:ptr]
word lsp-tdpos
    let b:Buf p in
        b lsp-of Ls.enc@ b.tb@ p lsp-pos-of
        let l c in
            json_new_object "textDocument" b lsp-doc lsp-td json_set "position" l c lsp_pos json_set
        end
    end
end

# lsp-ask for the current buffer (the word at the cursor kept for the
# answer).
[*, ls:Ls, kind:int, method:ptr, method_len:int | params:ptr] -> [*]
word lsp-ask-cur
    let s k a n p in
        name-at-cursor g_lsp_rdatan! g_lsp_rdata!
        s k a n p cbuf lsp-ask drop
    end
end

# Whether the answer comes too late: the buffer, the cursor or the text
# not as they were when it was asked.
[* | req:Lreq] -> [* | bool]
word lsp-stale?
    let r:Lreq in
        r.buf@ cbuf != r.pos@ cpos != or r.chg@ g_changes @ != or
    end
end

# Markdown's text as lev shows it: the code fences' lines left out (a new
# string).
[*, addr:ptr | len:int] -> [*, addr:ptr | len:int]
word lsp-markdown
    lines
    let sl in
        256 strbuf_new
        sl strlist_len for j in
            j sl swap strlist_get
            2dup trim "```" starts_with? if 2drop else strbuf_append 10 strbuf_append_char end
        end
        sl strlist_free
        strbuf_detach
    end
end

# The text of hover's contents (MarkupContent, a MarkedString or an array
# of them) added.
[*, sb:ptr | node:ptr] -> [* | sb:ptr]
word lsp-markup
    let sb m in
        m json_type JSON_STRING == if sb m json_str strbuf_append ret end
        m json_type JSON_ARRAY == if
            m json_len for j in
                j dup if sb "\n" strbuf_append drop end
                sb m rot json_at lsp-markup drop
            end
            sb ret
        end
        m "value" json_get json_str
        m "kind" json_get json_str "markdown" streq m "language" json_get or if
            lsp-markdown
            let xa xn in sb xa xn strbuf_append xa xn str_free end
        else
            sb -rot strbuf_append
        end
    end
end

# K: the server's hover of the place at the cursor, in a box.
[* | ls:Ls] -> [*]
word lsp-hover
    let s in
        s LQ_HOVER cbuf lsp-cancel
        s LQ_HOVER "textDocument/hover" cbuf cpos lsp-tdpos lsp-ask-cur
    end
end

[*, ls:Ls, req:Lreq | result:ptr] -> [*]
word lsp-on-hover
    let s r res in
        r lsp-stale? if ret end
        res 0 == if "no hover" say ret end
        256 strbuf_new res "contents" json_get lsp-markup strbuf_detach
        let oa on in
            oa on trim
            let a n in
                n 0 == if "no hover" say else a n popup end
            end
            oa on str_free
        end
    end
end

# gd, gD, gr: the server's definitions, declarations or references of the
# place at the cursor.
[*, ls:Ls | kind:int] -> [*]
word lsp-goto
    let s k in
        s k cbuf lsp-cancel
        cbuf cpos lsp-tdpos
        let p in
            k LQ_REFS == if
                p "context" json_new_object "includeDeclaration" lsp-true json_set json_set drop
                s k "textDocument/references" p lsp-ask-cur
            elif k LQ_DECL == if
                s k "textDocument/declaration" p lsp-ask-cur
            else
                s k "textDocument/definition" p lsp-ask-cur
            end
        end
    end
end

# The file's text: its buffer's (made 0), else read from the disk into a
# new text (made 1; an empty one when it cannot be read).
[*, path:ptr | path_len:int] -> [*, tb:ptr | made:int]
word lsp-text-of
    2dup buf-find dup if nip nip Buf.tb@ 0 ret end drop
    file_read 0 == if 2dup tb_from -rot str_free 1 ret end
    2drop "" tb_from 1
end

# A Location's or a LocationLink's URI and range (the target's
# selection's for a link).
[* | node:ptr] -> [*, uri:ptr, uri_len:int | range:ptr]
word lsp-loc
    dup "targetUri" json_get if
        dup "targetUri" json_get json_str rot
        dup "targetSelectionRange" json_get dup if nip else drop "targetRange" json_get end
        ret
    end
    dup "uri" json_get json_str rot "range" json_get
end

# A Location on the quickfix list: its file, line, column and the line's
# text.
[*, ls:Ls, uri:ptr, uri_len:int | range:ptr] -> [*]
word lsp-qf-add
    let s:Ls ua un r in
        ua un lsp_uri_to_path
        let pa pn in
            pa pn lsp-text-of
            let tb made in
                s.enc@ tb r "start" json_get lsp-jpos lsp-byte
                let p in
                    tb p tb_line_of
                    let l in
                        tb l tb_line
                        let ta tn in
                            pa pn l 1 + p tb l tb_line_start - 1 + ta tn qf-add
                            ta tn str_free
                        end
                    end
                end
                made if tb tb_free end
            end
            pa pn str_free
        end
    end
end

# To the Location (its file opened in the window; a jump, Ctrl-O back).
[*, ls:Ls, uri:ptr, uri_len:int | range:ptr] -> [*]
word lsp-jump
    let s:Ls ua un r in
        ua un lsp_uri_to_path
        let pa pn in
            jump-push
            pa pn show-file
            s.enc@ ctb r "start" json_get lsp-jpos lsp-byte cpos! clamp-normal set-want
            pa pn str_free
        end
    end
end

# How many Locations the answer has (one, an array of them, none).
[* | result:ptr] -> [* | n:int]
word lsp-locs-n dup json_type JSON_OBJECT == if drop 1 else json_len end end

[*, result:ptr | i:int] -> [* | node:ptr]
word lsp-locs-at over json_type JSON_OBJECT == if drop else json_at end end

# gd gD gr's answer: to the one place, or the places on the quickfix list
# (its window open for more than one).
[*, ls:Ls, req:Lreq | result:ptr] -> [*]
word lsp-on-locs
    let s r:Lreq res in
        r.kind@
        dup LQ_REFS == if drop "references" elif LQ_DECL == if "declarations" else "definitions" end
        let ka kn in
            res lsp-locs-n 0 == if
                "no " ka kn str_cat " found" str_cat say-err-str ret
            end
            r.kind@ LQ_REFS != res lsp-locs-n 1 == and if
                s res 0 lsp-locs-at lsp-loc lsp-jump ret
            end
            64 strbuf_new ka kn strbuf_append " of " strbuf_append r.data@ r.datan@ strbuf_append
            strbuf_detach 2dup qf-clear str_free
            res lsp-locs-n for j in j s res rot lsp-locs-at lsp-loc lsp-qf-add end
            qf-done
        end
    end
end
