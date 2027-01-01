# tools/lev/lsp_show - language servers: inlay hints, semantic tokens, symbols (a part of
# tools/lev/main.sl).

# ---------------------------------------------------------------------------
#  Language servers: inlay hints, semantic tokens, symbols

global g_semb                   # a line's semantic classes, a byte each (a strbuf)
global g_lsp_syms               # the symbols in the picker: their text (a strlist),
global g_lsp_syms_uri           # ... URIs (a strlist), places (line, character; a dyn_arr)
global g_lsp_syms_pos
global g_lsp_syms_ls            # ... their server

# The Range of the buffer's whole text.
[* | buf:Buf] -> [* | node:ptr]
word lsp-whole-range Buf.tb@ tb_line_count 0 0 rot 0 lsp_range end

# The buffer's hints and tokens asked for (their earlier requests let go).
[* | buf:Buf] -> [*]
word lsp-refresh-doc
    let b in
        b lsp-doc
        let d:Ldoc in
            0 d.dirty!
            d.ls@
            let s:Ls in
                g_lsp_hints @ s.caps@ "inlayHintProvider" json_get lsp-cap-on? and if
                    s LQ_HINTS b lsp-cancel
                    json_new_object "textDocument" d lsp-td json_set "range" b lsp-whole-range json_set
                    let p in s LQ_HINTS "textDocument/inlayHint" p b lsp-ask drop end
                end
                g_lsp_sem @ s.caps@ "semanticTokensProvider" json_get "full" json_get lsp-cap-on? and if
                    s LQ_SEM b lsp-cancel
                    json_new_object "textDocument" d lsp-td json_set
                    let p in s LQ_SEM "textDocument/semanticTokens/full" p b lsp-ask drop end
                end
            end
        end
    end
end

# The hints and tokens of the documents changed since asked for again.
[*] -> [*]
word lsp-refresh-all
    g_lsp_hints @ g_lsp_sem @ or not if ret end
    g_bufs @ da_len for j in
        j g_bufs @ swap da_get
        let b in
            b lsp-doc
            let d:Ldoc in
                d if d.open@ d.dirty@ and d.ls@ Ls.state@ LS_READY == and if
                    b lsp-refresh-doc
                end end
            end
        end
    end
end

# An inlay hint's text, its parts joined (a new string).
[* | hint:ptr] -> [*, addr:ptr | len:int]
word lsp-label
    "label" json_get
    let l in
        l json_type JSON_STRING == if l json_str str_copy ret end
        64 strbuf_new
        l json_len for j in j l swap json_at "value" json_get json_str strbuf_append end
        strbuf_detach
    end
end

# The hints kept (line, byte column, text; by line), shown at their
# lines' ends.
[*, ls:Ls, req:Lreq | result:ptr] -> [*]
word lsp-on-hints
    let s r:Lreq res in
        r.chg@ g_changes @ != if ret end
        r.buf@ lsp-doc
        let d:Ldoc in
            d 0 == if ret end
            d lsp-hints-clear
            16 da_new
            let keys_ in
                res json_len for i in
                    res i json_at "position" json_get "line" json_get json_int 20 shl i bor
                    keys_ swap da_push keys_!
                end
                keys_ da_sort keys_!
                d.hints@
                keys_ da_len for j in
                    j keys_ swap da_get 1048575 band res swap json_at
                    let h in
                        s r.buf@ h "position" json_get lsp-jbyte
                        let p in
                            r.buf@ Buf.tb@ p tb_line_of da_push
                            p da_push
                            h lsp-label let ha hn in ha da_push hn da_push end
                        end
                    end
                end
                d swap Ldoc.hints!
                keys_ da_free
            end
        end
    end
end

# The line's hints after its end (dim, italic), as far as the window
# goes: a language server's inlay hints, or the stack hints.
[*, buf:Buf, line:int, row:int, int | xe:int] -> [*]
word draw-hints
    let b l r x xe in
        b l buf-vhints dup 0 == if drop ret end
        let hs in
            hs da_len 4 / for k in
                k 4 *
                let j in
                    hs j da_get l == x 1 + xe < and if
                        hs j 2 + da_get hs j 3 + da_get
                        let ha hn in
                            g_scr @ r x 1 + ha hn TUI_BRIGHT TUI_BLACK + tui_color TUI_ITALIC bor xe x - 1 - tui_put_pad
                            1 ha hn tui_width + x+!
                        end
                    end
                end
            end
        end
    end
end

# The highlighting class of a token type of the server's legend.
[*, ls:Ls | type:int] -> [* | class:int]
word lsp-sem-class
    let s:Ls t in
        s.caps@ "semanticTokensProvider" json_get "legend" json_get "tokenTypes" json_get t json_at json_str
        let a n in
            a n is? ["keyword" | "modifier"] if HL_KEYWORD ret end
            a n is? ["string" | "regexp"] if HL_STRING ret end
            a n "number" streq if HL_NUMBER ret end
            a n "comment" streq if HL_COMMENT ret end
            a n "macro" streq if HL_MACRO ret end
            a n is? ["parameter" | "local"] if HL_LOCAL ret end
            a n "compileTime" streq if HL_CT ret end
            a n "asm" streq if HL_ASM ret end
            a n is? ["function" | "method"] if HL_NAME ret end
            "type class struct enum interface typeParameter namespace" a n word-in? if HL_EFFECT ret end
            0
        end
    end
end

# The tokens kept (line, byte column, bytes, class), with the index of
# each line's first, for draw-line.
[*, ls:Ls, req:Lreq | result:ptr] -> [*]
word lsp-on-sem
    let s:Ls r:Lreq res in
        r.chg@ g_changes @ != if ret end
        r.buf@ dup lsp-doc swap Buf.tb@
        let d:Ldoc tb in
            d 0 == if ret end
            d.sem@ da_clear d.semx@ da_clear
            res "data" json_get 0 0 0 0
            let ts ix data line ch_ la ln in
                data json_len 5 / for k in
                    k 5 *
                    let j in
                        data j json_at json_int
                        let dl in
                            dl if dl line+! 0 ch_! end
                            line 0 < if 0 line! end
                            data j 1 + json_at json_int ch_+!
                            # (the line's text, once a line)
                            dl j 0 == or if
                                la if la ln str_free end
                                line tb tb_line_count < if tb line tb_line else "" str_copy end ln! la!
                                # (the lines up to it start at the tokens so far)
                                while ix da_len line <= do ix ts da_len 4 / da_push ix! end
                            end
                            s.enc@ 8 == if ch_ else la ln ch_ lsp-u16-off end
                            s.enc@ 8 == if ch_ data j 2 + json_at json_int + else la ln ch_ data j 2 + json_at json_int + lsp-u16-off end
                            let b0 b1 in
                                s data j 3 + json_at json_int lsp-sem-class
                                let c in
                                    c if ts line da_push b0 da_push b1 b0 - da_push c da_push ts! end
                                end
                            end
                        end
                    end
                end
                ix ts da_len 4 / da_push ix!
                la if la ln str_free end
                d ts Ldoc.sem! d ix Ldoc.semx!
            end
        end
    end
end

# g_semb set to the line's semantic classes (len bytes): 1 when it has
# tokens.
[*, buf:Buf, line:int | len:int] -> [* | bool]
word lsp-sem-line
    let b l n in
        b lsp-doc 0 == if b l n kinds-line ret end
        g_lsp_sem @ not if 0 ret end
        b lsp-doc dup 0 == if drop 0 ret end
        let d:Ldoc in
            d.semx@
            let ix in
                l 1 + ix da_len >= if 0 ret end
                ix l da_get ix l 1 + da_get
                let t0 t1 in
                    t0 t1 >= if 0 ret end
                    g_semb @ 0 == if 256 strbuf_new g_semb! end
                    g_semb @ strbuf_reset drop
                    n for g_semb @ 0 strbuf_append_char drop end
                    t1 t0 - for m in
                        m t0 + 4 *
                        let j in
                            d.sem@ j 1 + da_get d.sem@ j 2 + da_get d.sem@ j 3 + da_get
                            let c0 k c in
                                k for j in
                                    j c0 + dup n < if g_semb @ strbuf_data swap + c u8! else drop end
                                end
                            end
                        end
                    end
                    1
                end
            end
        end
    end
end

# A SymbolKind's name.
[* | kind:int] -> [*, addr:ptr | len:int]
word lsp-sym-kind
    1 - "file module namespace package class method property field constructor enum interface function variable constant string number boolean array object key null enumMember struct event operator typeParameter"
    32 split_char
    let k sl in
        k 0 >= k sl strlist_len < and if sl k strlist_get else "symbol" end
        str_copy sl strlist_free
    end
end

[*] -> [*]
word lsp-syms-free
    g_lsp_syms @ if g_lsp_syms @ lsp-sl-free g_lsp_syms_uri @ lsp-sl-free g_lsp_syms_pos @ da_free end
    0 g_lsp_syms! 0 g_lsp_syms_uri! 0 g_lsp_syms_pos!
end

# A symbol for the picker: "NAME (KIND) [PATH:]LINE", its place a Position.
[*, name:ptr, name_len:int, kind:int, uri:ptr, uri_len:int, container:ptr, container_len:int, show_path:int | pos:ptr] -> [*]
word lsp-sym-add
    let na nn k ua un ca cn sp p in
        64 strbuf_new
        cn if ca cn strbuf_append "." strbuf_append end
        na nn strbuf_append " (" strbuf_append k lsp-sym-kind let ka kn in ka kn strbuf_append ka kn str_free end ") " strbuf_append
        sp if
            ua un lsp_uri_to_path
            let pa pn in
                pa pn rel-path strbuf_append 58 strbuf_append_char
                pa pn str_free
            end
        end
        p "line" json_get json_int 1 + strbuf_append_int
        strbuf_detach
        let sa sn in g_lsp_syms @ sa sn strlist_push g_lsp_syms! end
        g_lsp_syms_uri @ ua un str_copy strlist_push g_lsp_syms_uri!
        g_lsp_syms_pos @ p "line" json_get json_int da_push p "character" json_get json_int da_push g_lsp_syms_pos!
    end
end

global g_lsp_pos0

# The Position 0:0 (kept).
[*] -> [* | node:any]
word lsp-pos0 g_lsp_pos0 @ 0 == if 0 0 lsp_pos g_lsp_pos0! end g_lsp_pos0 @ end

# DocumentSymbols (their children with the parent's name before) or
# SymbolInformations added.
[*, uri:ptr, uri_len:int, container:ptr, container_len:int | arr:ptr] -> [*]
word lsp-doc-syms
    let ua un ca cn arr in
        arr json_len for j in
            j arr swap json_at
            let y in
                y "location" json_get if
                    y "name" json_get json_str y "kind" json_get json_int
                    y "location" json_get "uri" json_get json_str
                    y "containerName" json_get json_str 1
                    y "location" json_get "range" json_get dup if "start" json_get else drop lsp-pos0 end
                    lsp-sym-add
                else
                    y "name" json_get json_str y "kind" json_get json_int ua un ca cn 0
                    y "selectionRange" json_get "start" json_get lsp-sym-add
                    y "children" json_get
                    let ch in
                        ch json_len if
                            64 strbuf_new cn if ca cn strbuf_append "." strbuf_append end
                            y "name" json_get json_str strbuf_append strbuf_detach
                            let pa pn in ua un pa pn ch lsp-doc-syms pa pn str_free end
                        end
                    end
                end
            end
        end
    end
end

# :symbols (LQ_DSYM) and :wsymbols [QUERY] (LQ_WSYM).
[*, ls:Ls, kind:int, query:ptr | query_len:int] -> [*]
word lsp-symbols
    let s k qa qn in
        k LQ_DSYM == if
            json_new_object "textDocument" cbuf lsp-doc lsp-td json_set
            let p in s k "textDocument/documentSymbol" p cbuf lsp-ask drop end
        else
            json_new_object "query" qa qn json_new_str json_set
            let p in s k "workspace/symbol" p cbuf lsp-ask drop end
        end
    end
end

# The symbols in a picker; the one chosen jumped to.
[*, ls:Ls, req:Lreq | result:ptr] -> [*]
word lsp-on-syms
    let s r:Lreq res in
        lsp-syms-free
        strlist_new g_lsp_syms! strlist_new g_lsp_syms_uri! 16 da_new g_lsp_syms_pos!
        s g_lsp_syms_ls!
        r.buf@ lsp-doc
        let d:Ldoc in d.uri@ d.urin@ 0 0 res lsp-doc-syms end
        g_lsp_syms @ strlist_len 0 == if lsp-syms-free "no symbols" say ret end
        strlist_new
        let sl in
            g_lsp_syms @ strlist_len for j in
                j g_lsp_syms @ swap strlist_get str_copy
                let xa xn in sl xa xn strlist_push sl! end
            end
            sl r.kind@ LQ_DSYM == if "symbols" else "workspace symbols" end &lsp-sym-chosen quot pick-from
        end
    end
end

[*, text:ptr | text_len:int] -> [*]
word lsp-sym-chosen
    let ta tn in
        g_lsp_syms @ 0 == if ret end
        g_lsp_syms @ ta tn strlist_index_of
        let i in
            i 0 >= if
                g_lsp_syms_uri @ i strlist_get lsp_uri_to_path
                let pa pn in
                    jump-push
                    pa pn show-file
                    g_lsp_syms_ls @ Ls.enc@ ctb g_lsp_syms_pos @ i 2 * da_get g_lsp_syms_pos @ i 2 * 1 + da_get lsp-byte
                    cpos! clamp-normal set-want
                    pa pn str_free
                end
            end
        end
        lsp-syms-free
    end
end

# :symbols: the buffer's symbols (its language server's) in a picker.
[*] -> [*]
word ex-symbols
    cbuf "documentSymbolProvider" lsp-cap
    dup 0 == if drop "symbols: no language server with symbols" say-err ret end
    LQ_DSYM 0 0 lsp-symbols
end command "symbols"

# :wsymbols [QUERY]: the project's symbols with QUERY in their names.
[*] -> [*]
word ex-wsymbols
    cbuf "workspaceSymbolProvider" lsp-cap
    dup 0 == if drop "wsymbols: no language server with symbols" say-err ret end
    LQ_WSYM ex-arg lsp-symbols
end command "wsymbols"

# lsp-answered's kinds after initialize's.
[*, ls:Ls, req:Lreq | result:ptr] -> [*]
word lsp-answered-more
    let s r:Lreq res in
        r.kind@
        dup LQ_HOVER == if drop s r res lsp-on-hover
        elif dup is? [LQ_DEF | LQ_DECL | LQ_REFS] if drop s r res lsp-on-locs
        elif dup LQ_COMPLETE == if drop s r res lsp-on-complete
        elif dup LQ_SIG == if drop s r res lsp-on-sig
        elif dup LQ_RENAME == if drop s r res lsp-on-rename
        elif dup LQ_FORMAT == if drop s r res lsp-on-format
        elif dup LQ_ACTION == if drop s r res lsp-on-actions
        elif dup LQ_RESOLVE == if drop s res 0 lsp-act-run
        elif dup LQ_FIX == if drop r res fix-on-actions
        elif dup LQ_FIXRES == if drop r res fix-on-resolved
        elif dup LQ_FIXLOOK == if drop r res fix-on-look
        elif dup LQ_HINTS == if drop s r res lsp-on-hints
        elif dup LQ_SEM == if drop s r res lsp-on-sem
        elif dup is? [LQ_DSYM | LQ_WSYM] if drop s r res lsp-on-syms
        else drop
        end
    end
end
