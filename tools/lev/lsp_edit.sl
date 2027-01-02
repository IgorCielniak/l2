# tools/lev/lsp_edit - language servers: completion, signature help, rename, code actions
# (a part of tools/lev/main.sl).

# ---------------------------------------------------------------------------
#  Language servers: edits, completion (snippets), signature help

global g_lsp_cmp_root             # the completion's answer (a JSON root kept; 0: none)
global g_lsp_cmp_items:List(ptr)  # ... its items, in the order shown (nodes)
global g_lsp_cmp_disp:List(str)   # ... what the list shows of each (new strings)
global g_lsp_cmp_dir              # the completion asked for: 1 Ctrl-N, -1 Ctrl-P, 0 a trigger character
global g_snip:List(ptr)           # a snippet's places (start and end marks, in their order; 0: none)
global g_snip_i                   # ... the one the cursor is at
global g_snip_tb                  # ... the text they are marks of
global g_snip_sel                 # 1: what is typed replaces the place's text (its placeholder)
global g_snip_out                 # the snippet's text as it is parsed (a strbuf), and its
global g_snip_stops:List(int)     # ... places: number, offset, length (3 cells each)
global g_lsp_sig                  # the signature shown in insert mode (a strbuf; empty: none)
global g_lsp_sig_s                # ... the active parameter's bytes in it
global g_lsp_sig_e

# The place in the text of a Position.
[*, ls:Ls, tb:ptr | position:ptr] -> [* | pos:any]
word lsp-tbyte
    let s:Ls tb p in s.enc@ tb p lsp-jpos lsp-byte end
end

# The TextEdits applied to the text (from the last place to the first;
# group 1: one change for u): how many.
[*, ls:Ls, tb:ptr, edits:ptr | group:int] -> [* | n:int]
word lsp-apply-edits
    let s b es grp in
        es json_len 0 == if 0 ret end
        16 da_new
        let keys_ in
            es json_len for i in
                s b es i json_at "range" json_get "start" json_get lsp-tbyte
                20 shl i bor keys_ swap da_push keys_!
            end
            keys_ da_sort keys_!
            grp if b tb_group_begin end
            keys_ da_len
            let i in
                while i 0 > do
                    -1 i+!
                    es keys_ i da_get 1048575 band json_at
                    let e in
                        s b e "range" json_get "start" json_get lsp-tbyte
                        s b e "range" json_get "end" json_get lsp-tbyte
                        let p q in b p q p - 0 max e "newText" json_get json_str tb_replace end
                    end
                end
            end
            grp if b tb_group_end end
            keys_ da_len keys_ da_free
        end
    end
end

# Where the } that closes the ${ before from is (len for none).
[*, addr:ptr, len:int | from:int] -> [* | index:int]
word lsp-snip-close
    1
    let a n i depth in
        while i n < do
            a i + u8@
            let c in
                c 92 == if 2 i+! continue end
                c 36 == i 1 + n < and if a i + 1 + u8@ 123 == if 1 depth+! 2 i+! continue end end
                c 125 == if -1 depth+! depth 0 == if i ret end end
                1 i+!
            end
        end
        n
    end
end

# The decimal number from there and where it ends.
[*, addr:ptr, len:int | from:int] -> [*, n:int | after:int]
word lsp-snip-num
    0
    let a n i v in
        while i n < and-if a i + u8@ is_digit? end do
            v 10 * a i + u8@ 48 - + v!
            1 i+!
        end
        v i
    end
end

# A place of the snippet (its text from start to end of the output).
[*, num:int, start:int | end:int] -> [*]
word lsp-snip-stop
    let k s e in
        g_snip_stops@ k da_push s da_push e s - da_push g_snip_stops!
    end
end

# A snippet's text (LSP's syntax: $1, ${1:text}, ${1|a,b|}, $NAME,
# ${NAME:text}, \ escapes) onto g_snip_out, its places onto g_snip_stops.
[*, addr:ptr | len:int] -> [*]
word lsp-snip-parse
    0
    let a n i in
        while i n < do
            a i + u8@
            let c in
                c 92 == i 1 + n < and if
                    g_snip_out @ a i + 1 + u8@ strbuf_append_char drop 2 i+!
                elif c 36 == i 1 + n < and if
                    a i + 1 + u8@
                    let c2 in
                        c2 is_digit? if
                            a n i 1 + lsp-snip-num i!
                            g_snip_out @ strbuf_len dup lsp-snip-stop
                        elif c2 123 == if
                            a n i 2 + lsp-snip-close
                            let e in
                                a n i 2 + lsp-snip-num
                                let k j in
                                    j i 2 + > if
                                        a j + u8@
                                        let c3 in
                                            c3 58 == if
                                                g_snip_out @ strbuf_len
                                                a j + 1 + e j - 1 - 0 max lsp-snip-parse
                                                k swap g_snip_out @ strbuf_len lsp-snip-stop
                                            elif c3 124 == if
                                                # (a choice: its first)
                                                g_snip_out @ strbuf_len
                                                j 1 +
                                                let st q in
                                                    while q e < and-if a q + u8@ dup 44 != swap 124 != and end do 1 q+! end
                                                    g_snip_out @ a j + 1 + q j - 1 - strbuf_append drop
                                                    k st g_snip_out @ strbuf_len lsp-snip-stop
                                                end
                                            else
                                                k g_snip_out @ strbuf_len dup lsp-snip-stop
                                            end
                                        end
                                    else
                                        # (${NAME:default}: the default)
                                        a i + 2 + e i - 2 - 0 max 58 index_of_byte
                                        dup 0 >= if
                                            i 2 + + 1 +
                                            let ds in a ds + e ds - 0 max lsp-snip-parse end
                                        else drop end
                                    end
                                end
                                e 1 + i!
                            end
                        elif c2 is_alpha? c2 95 == or if
                            1 i+!
                            while i n < and-if a i + u8@ dup is_alnum? swap 95 == or end do 1 i+! end
                        else
                            g_snip_out @ 36 strbuf_append_char drop 1 i+!
                        end
                    end
                else
                    g_snip_out @ c strbuf_append_char drop 1 i+!
                end
            end
        end
    end
end

# A snippet's text without its syntax (a new string) and its places, in
# the order Tab goes through them (1, 2, ..., then 0; each number's first;
# a dyn_arr of offset, length pairs).
[*, addr:ptr | len:int] -> [*, addr:ptr, len:int | stops:ptr]
word lsp-snippet
    g_snip_out @ 0 == if 256 strbuf_new g_snip_out! 16 da_new g_snip_stops! end
    g_snip_out @ strbuf_reset drop g_snip_stops@ da_clear drop
    lsp-snip-parse
    g_snip_out @ strbuf_str str_copy
    16 da_new 16 da_new
    let keys_ out_ in
        # (by number, 0 last; a number's first place)
        g_snip_stops@ da_len 3 / for i in
            g_snip_stops@ i 3 * da_get dup 0 == if drop 1000000 end 20 shl i bor
            keys_ swap da_push keys_!
        end
        keys_ da_sort keys_!
        -1
        keys_ da_len for k in
            k keys_ swap da_get 1048575 band 3 *
            let j in
                g_snip_stops@ j da_get
                2dup == if drop else
                    nip
                    out_ g_snip_stops@ j 1 + da_get da_push g_snip_stops@ j 2 + da_get da_push out_!
                end
            end
        end
        drop
        keys_ da_free
        out_
    end
end

# The snippet's places let go.
[*] -> [*]
word snip-end
    g_snip@ 0 == if ret end
    g_snip@ da_len for j in j g_snip_tb @ g_snip@ rot da_get tb_mark_free end
    g_snip@ da_free 0 g_snip! 0 g_snip_sel!
end

# The cursor to the snippet's place i (its text then replaced by what is
# typed); past the last, the snippet ends.
[* | i:int] -> [*]
word snip-go
    let i in
        i 2 * g_snip@ da_len >= g_snip_tb @ ctb != or if snip-end ret end
        i g_snip_i!
        g_snip@ i 2 * da_get tb_mark_pos g_snip@ i 2 * 1 + da_get tb_mark_pos
        let p q in
            p cpos!
            q p > g_snip_sel!
            # (the last place, with nothing to replace: the snippet ends there)
            i 1 + 2 * g_snip@ da_len >= q p == and if snip-end end
        end
    end
end

# A snippet typed at the position (the text that long): Tab goes through
# its places, from the first.
[*, at:int, stops:ptr | text_len:int] -> [*]
word snip-start
    let at stops tn in
        snip-end
        stops da_len 0 == if stops da_free ret end
        ctb g_snip_tb!
        8 da_new
        stops da_len 2 / for k in
            k 2 *
            let j in
                ctb at stops j da_get + 0 tb_mark_new da_push
                ctb at stops j da_get + stops j 1 + da_get + 1 tb_mark_new da_push
            end
        end
        g_snip!
        stops da_free
        0 snip-go
    end
end

# Insert mode with a snippet's place chosen: what is typed takes the
# place of its text (Backspace deletes it: done 1); other keys keep it.
[* | key:int] -> [* | done:bool]
word snip-typing
    let k in
        g_snip_sel @ not if 0 ret end
        0 g_snip_sel!
        g_snip@ 0 == if 0 ret end
        k is? [TUI_KEY_BACKSPACE | 8]
        let bs in
            k 32 >= k 1114112 < and bs or not if 0 ret end
            g_snip@ g_snip_i @ 2 * da_get tb_mark_pos g_snip@ g_snip_i @ 2 * 1 + da_get tb_mark_pos
            let p q in
                q p > if p q p - del p cpos! end
            end
            bs
        end
    end
end

# What the completion's list shows of candidate i.
[* | i:int] -> [*, addr:ptr | len:int]
word cmp-label
    g_lsp_cmp_disp@ if g_lsp_cmp_disp@ swap strlist_get ret end
    g_cmp@ swap strlist_get
end

# The server's completion let go (its answer, its list).
[*] -> [*]
word lsp-cmp-free
    g_lsp_cmp_root @ if g_lsp_cmp_root @ json_free 0 g_lsp_cmp_root! end
    g_lsp_cmp_items@ if g_lsp_cmp_items@ da_free 0 g_lsp_cmp_items! end
    g_lsp_cmp_disp@ if g_lsp_cmp_disp@ lsp-sl-free 0 g_lsp_cmp_disp! end
end

# The server's candidate kept (the completion ends): its other edits made
# (an import ...), and with snippet 1 (Ctrl-Y) its snippet's places to go
# through with Tab.
[* | snippet:int] -> [*]
word lsp-cmp-accept
    let snip in
        g_lsp_cmp_items@ 0 == g_cmp_i @ 0 < or if ret end
        g_lsp_cmp_items@ g_cmp_i @ da_get
        let it in
            cbuf lsp-of
            let s in
                s 0 == if ret end
                snip it "insertTextFormat" json_get json_int 2 == and if
                    it lsp-item-text lsp-snippet
                    let sa sn stops in
                        g_cmp_start @ stops sn snip-start
                        sa sn str_free
                    end
                end
                it "additionalTextEdits" json_get
                let es in
                    es json_len if
                        s ctb es 0 lsp-apply-edits drop
                    end
                end
            end
        end
    end
end

# What a completion item puts in the text (its textEdit's, its
# insertText, its label; a part of it).
[* | item:ptr] -> [*, addr:ptr | len:int]
word lsp-item-text
    dup "textEdit" json_get dup if nip "newText" json_get json_str ret end drop
    dup "insertText" json_get dup if nip json_str ret end drop
    "label" json_get json_str
end

# lsp-item-text as typed (a snippet's without its syntax; a new string).
[* | item:ptr] -> [*, addr:ptr | len:int]
word lsp-item-plain
    dup lsp-item-text rot "insertTextFormat" json_get json_int 2 == if
        lsp-snippet da_free
    else
        str_copy
    end
end

# A completion item as the list shows it: its label, its detail (or its
# kind; a new string).
[* | item:ptr] -> [*, addr:ptr | len:int]
word lsp-item-disp
    let it in
        64 strbuf_new it "label" json_get json_str strbuf_append
        it "detail" json_get json_str
        let da dn in
            dn if "  " strbuf_append da dn strbuf_append strbuf_detach ret end
        end
        it "kind" json_get json_int
        let k in k if "  " strbuf_append k lsp-kind-name strbuf_append end end
        strbuf_detach
    end
end

# A CompletionItemKind's name.
[* | kind:int] -> [*, addr:ptr | len:int]
word lsp-kind-name
    1 - "text method function constructor field variable class interface module property unit value enum keyword snippet color file reference folder enumMember constant struct event operator typeParameter"
    32 split_char
    let k sl in
        k 0 >= k sl strlist_len < and if sl k strlist_get else "" end
        sl strlist_free
    end
end

# The server's completion of the word before the cursor (Ctrl-N, Ctrl-P:
# dir 1, -1; a trigger character typed: dir 0 and the character).
[*, ls:Ls, dir:int | ch:int] -> [*]
word lsp-complete
    let s d ch in
        s LQ_COMPLETE cbuf lsp-cancel
        d g_lsp_cmp_dir!
        cbuf cpos lsp-tdpos
        "context" json_new_object
        ch if
            "triggerKind" 2 json_new_int json_set
            0 let buf in "triggerCharacter" &buf dup ch utf8_encode json_new_str json_set end
        else
            "triggerKind" 1 json_new_int json_set
        end
        json_set
        let p in s LQ_COMPLETE "textDocument/completion" p cbuf lsp-ask drop end
    end
end

# Whether the item's filterText (or label) starts with the prefix, ASCII
# case ignored.
[*, item:ptr, prefix:ptr | prefix_len:int] -> [* | bool]
word lsp-filter?
    let it pa pn in
        pn 0 == if 1 ret end
        it "filterText" json_get dup if json_str else drop it "label" json_get json_str end
        pa pn lsp-ci-prefix?
    end
end

# The server's candidates (those that start with what was typed, in their
# sortText's order): the completion's list, as Ctrl-N's; none: Ctrl-N's
# own (for a trigger character, nothing).
[*, ls:Ls, req:Lreq | result:ptr] -> [*]
word lsp-on-complete
    let s r res in
        g_mode @ M_INSERT != if ret end
        r lsp-stale? if ret end
        res json_type JSON_ARRAY == if res else res "items" json_get end
        cmp-prefix-start
        let items st in
            # (where the server's edit starts, when it is on the line before the cursor)
            items json_len if
                items 0 json_at "textEdit" json_get
                dup "range" json_get dup if nip else drop "insert" json_get end
                dup if
                    s cbuf rot "start" json_get lsp-jbyte
                    dup cline lstart >= over cpos <= and if st! else drop end
                else drop end
            end
            st cpos st - slice
            let pa pn in
                strlist_new
                let keys_ in
                    items json_len for i in
                        items i json_at pa pn lsp-filter? if
                            items i json_at
                            dup "sortText" json_get dup if nip json_str else drop "label" json_get json_str end
                            str_copy
                            let ka kn in
                                kn 8 + strbuf_new ka kn strbuf_append 1 strbuf_append_char
                                1000000 i + strbuf_append_int strbuf_detach
                                let xa xn in keys_ xa xn strlist_push keys_! end
                                ka kn str_free
                            end
                        end
                    end
                    keys_ strlist_len 0 == if
                        keys_ lsp-sl-free pa pn str_free
                        g_lsp_cmp_dir @ if g_lsp_cmp_dir @ cmp-step end
                        ret
                    end
                    keys_ strlist_sort keys_!
                    cmp-end
                    1 g_lsp_keep! g_lsp_msg @ g_lsp_cmp_root!
                    16 da_new g_lsp_cmp_items! strlist_new g_lsp_cmp_disp!
                    strlist_new
                    let sl in
                        keys_ strlist_len 200 min for j in
                            j keys_ swap strlist_get
                            let ka kn in ka kn + 7 - 7 parse_int drop 1000000 - end
                            items swap json_at
                            let it in
                                g_lsp_cmp_items@ it da_push g_lsp_cmp_items!
                                it lsp-item-plain
                                let xa xn in sl xa xn strlist_push sl! end
                                it lsp-item-disp
                                let xa xn in g_lsp_cmp_disp@ xa xn strlist_push g_lsp_cmp_disp! end
                            end
                        end
                        sl g_cmp! st g_cmp_start! -1 g_cmp_i!
                        g_cmp_typed @ strbuf_reset pa pn strbuf_append drop
                    end
                    keys_ lsp-sl-free
                end
                pa pn str_free
            end
        end
        g_lsp_cmp_dir @ if g_lsp_cmp_dir @ cmp-step end
    end
end

# Whether the JSON array of strings has the character.
[*, node:ptr | char:int] -> [* | bool]
word lsp-has-char?
    0 let arr c buf in
        &buf c utf8_encode
        let k in
            0
            arr json_len for j in j arr swap json_at json_str &buf k streq or end
        end
    end
end

[*] -> [*]
word lsp-sig-clear g_lsp_sig @ if g_lsp_sig @ strbuf_reset drop end end

# The server's signature help at the cursor.
[* | ls:Ls] -> [*]
word lsp-sig-ask
    let s in
        s LQ_SIG cbuf lsp-cancel
        s LQ_SIG "textDocument/signatureHelp" cbuf cpos lsp-tdpos cbuf lsp-ask drop
    end
end

# A character typed in insert mode: a trigger character of the server's
# asks for its completion or its signature help; ) lets the signature go.
[* | key:int] -> [*]
word lsp-typed
    let k in
        k 41 == if lsp-sig-clear end
        cbuf "signatureHelpProvider" lsp-cap
        dup if
            dup Ls.caps@ "signatureHelpProvider" json_get
            let s sh in
                sh "triggerCharacters" json_get k lsp-has-char?
                sh "retriggerCharacters" json_get k lsp-has-char? or
                if s lsp-sig-ask end
            end
        else drop end
        g_cmp@ if ret end
        cbuf "completionProvider" lsp-cap
        dup if
            dup Ls.caps@ "completionProvider" json_get "triggerCharacters" json_get k lsp-has-char?
            if 0 k lsp-complete else drop end
        else drop end
    end
end

# The signature shown under the windows while insert mode lasts, its
# active parameter in bold.
[*, ls:Ls, req:Lreq | result:ptr] -> [*]
word lsp-on-sig
    let s:Ls r res in
        g_mode @ M_INSERT != if ret end
        r lsp-stale? if ret end
        g_lsp_sig @ 0 == if 64 strbuf_new g_lsp_sig! end
        lsp-sig-clear
        res "signatures" json_get
        let sigs in
            sigs json_len 0 == if ret end
            sigs res "activeSignature" json_get json_int 0 max sigs json_len 1 - min json_at
            let sg in
                sg "label" json_get json_str
                let la ln in
                    g_lsp_sig @ la ln strbuf_append drop
                    0 g_lsp_sig_s! 0 g_lsp_sig_e!
                    sg "activeParameter" json_get dup 0 == if drop res "activeParameter" json_get end json_int
                    sg "parameters" json_get swap json_at "label" json_get
                    let pl in
                        pl json_type JSON_STRING == if
                            la ln pl json_str index_of
                            dup 0 >= if dup g_lsp_sig_s! pl json_str nip + g_lsp_sig_e! else drop end
                        elif pl json_type JSON_ARRAY == if
                            la ln pl 0 json_at json_int s.enc@ 8 == if nip nip else lsp-u16-off end g_lsp_sig_s!
                            la ln pl 1 json_at json_int s.enc@ 8 == if nip nip else lsp-u16-off end g_lsp_sig_e!
                        end
                    end
                end
            end
        end
    end
end

# The signature on the last row: dim, its active parameter bold.
[*, row:int, col:int | width:int] -> [*]
word draw-sig
    let r c w in
        g_lsp_sig @ strbuf_str
        let a n in
            g_scr@ r c a n TUI_BRIGHT TUI_BLACK + tui_color w tui_put_pad
            g_lsp_sig_e @ g_lsp_sig_s @ > g_lsp_sig_e @ n <= and if
                g_scr@ r c a g_lsp_sig_s @ tui_width + a g_lsp_sig_s @ + g_lsp_sig_e @ g_lsp_sig_s @ - TUI_BOLD tui_put drop
            end
        end
    end
end

# ---------------------------------------------------------------------------
#  Language servers: workspace edits, rename, code actions, formatting

global g_lsp_files              # the files the last workspace edit changed
global g_lsp_acts_root          # the code actions offered (a JSON root kept; 0: none)
global g_lsp_acts               # ... their array
global g_lsp_acts_ls:Ls         # ... their server

# Whether a capability's value says yes (an object, or true).
[* | node:ptr] -> [* | bool]
word lsp-cap-on?
    dup 0 == if ret end
    dup json_type JSON_BOOL == if json_bool ret end
    drop 1
end

# A copy of the JSON value (a new root).
[* | node:ptr] -> [* | root:ptr]
word lsp-clone
    256 strbuf_new swap json_emit
    let sb in sb strbuf_str json_parse sb strbuf_free end
end

# The TextEdits made in the file: in its buffer (one change, for u), else
# in the file on the disk.
[*, ls:Ls, uri:ptr, uri_len:int | edits:ptr] -> [* | ok:bool]
word lsp-uri-edits
    let s ua un es in
        es json_len 0 == if 1 ret end
        1 g_lsp_files+!
        ua un lsp-uri-buf
        dup 0 == if drop ua un lsp_uri_to_path 2dup buf-find -rot str_free end
        dup if Buf.tb@ s swap es 1 lsp-apply-edits drop 1 ret end
        drop
        ua un lsp_uri_to_path
        let pa pn in
            pa pn file_read 0 ==
            if
                2dup tb_from -rot str_free
                let tb in
                    s tb es 0 lsp-apply-edits drop
                    tb tb_text
                    let ta tn in
                        pa pn ta tn other-write
                        ta tn str_free
                    end
                    tb tb_free
                    if "lsp: cannot write " pa pn str_cat say-err-str 0 else 1 end
                end
            else
                2drop "lsp: cannot read " pa pn str_cat say-err-str 0
            end
            pa pn str_free
        end
    end
end

# A CreateFile: an empty file (one there kept unless overwrite).
[* | op:ptr] -> [*]
word lsp-op-create
    let c in
        c "uri" json_get json_str lsp_uri_to_path
        let pa pn in
            pa pn exists? not c "options" json_get "overwrite" json_get json_bool or if
                pa pn "" file_write if "lsp: cannot make " pa pn str_cat say-err-str end
            end
            pa pn str_free
        end
        1 g_lsp_files+!
    end
end

# A RenameFile: the file renamed, its buffer with it.
[* | op:ptr] -> [*]
word lsp-op-rename
    let c in
        c "oldUri" json_get json_str lsp_uri_to_path
        c "newUri" json_get json_str lsp_uri_to_path
        let oa on na nn in
            oa on na nn rename if
                "lsp: cannot rename " oa on str_cat say-err-str
            else
                oa on buf-find
                let b:Buf in
                    b if b lsp-detach b.tb@ na nn tb_set_path b lsp-attach end
                end
            end
            oa on str_free na nn str_free
        end
        1 g_lsp_files+!
    end
end

# A DeleteFile.
[* | op:ptr] -> [*]
word lsp-op-delete
    let c in
        c "uri" json_get json_str lsp_uri_to_path
        let pa pn in
            pa pn unlink if "lsp: cannot delete " pa pn str_cat say-err-str end
            pa pn str_free
        end
        1 g_lsp_files+!
    end
end

# One of documentChanges: a TextDocumentEdit or a file's creation,
# renaming, deletion.
[*, ls:Ls | change:ptr] -> [*]
word lsp-doc-change
    let s c in
        c "kind" json_get json_str
        let ka kn in
            kn 0 == if
                s c "textDocument" json_get "uri" json_get json_str c "edits" json_get lsp-uri-edits drop
            elif ka kn "create" streq if c lsp-op-create
            elif ka kn "rename" streq if c lsp-op-rename
            elif ka kn "delete" streq if c lsp-op-delete
            end
        end
    end
end

# A WorkspaceEdit made (documentChanges, else changes): in the buffers,
# and in the files on the disk not open; g_lsp_files counts them.
[*, ls:Ls | edit:ptr] -> [* | ok:bool]
word lsp-apply-wsedit
    let s e in
        0 g_lsp_files!
        e 0 == if 0 ret end
        e "documentChanges" json_get
        let dc in
            dc if
                dc json_len for j in j s dc rot json_at lsp-doc-change end
                1 ret
            end
        end
        e "changes" json_get
        let ch in
            ch json_len for i in s ch i json_key_at ch i json_at lsp-uri-edits drop end
        end
        1
    end
end

# "WHAT in N files" said.
[*, what:ptr | what_len:int] -> [*]
word lsp-files-say
    let wa wn in
        64 strbuf_new wa wn strbuf_append " in " strbuf_append g_lsp_files @ strbuf_append_int
        g_lsp_files @ 1 == if " file" else " files" end strbuf_append
        strbuf_detach say-str
    end
end

# :rename NEW through the server.
[*, ls:Ls, new:ptr | new_len:int] -> [*]
word lsp-rename
    let s na nn in
        cbuf cpos lsp-tdpos "newName" na nn json_new_str json_set
        let p in s LQ_RENAME "textDocument/rename" p cbuf lsp-ask drop end
    end
end

[*, ls:Ls, req:Lreq | result:ptr] -> [*]
word lsp-on-rename
    let s r res in
        res 0 == if "rename: nothing to rename here" say-err ret end
        s res lsp-apply-wsedit drop
        "renamed" lsp-files-say
    end
end

# The Range of the places in the buffer.
[*, buf:Buf, from:int | to:int] -> [* | node:ptr]
word lsp-range-of
    let b:Buf p q in
        b lsp-of Ls.enc@ b.tb@ p lsp-pos-of
        b lsp-of Ls.enc@ b.tb@ q lsp-pos-of
        lsp_range
    end
end

# The : command's lines' Range (none: the cursor's place).
[*] -> [* | node:ptr]
word lsp-ex-range
    g_ra @ 0 >= if cbuf g_ra @ lstart g_rb @ g_ra @ max lend lsp-range-of ret end
    cbuf cpos cpos lsp-range-of
end

# :fmt through the server (with a range of lines, those when it can).
[* | ls:Ls] -> [*]
word lsp-format
    let s:Ls in
        json_new_object "textDocument" cbuf lsp-doc lsp-td json_set
        "options" json_new_object "tabSize" g_tabstop @ json_new_int json_set
        "insertSpaces" g_expand @ 0 != json_new_bool json_set json_set
        let p in
            g_ra @ 0 >= s.caps@ "documentRangeFormattingProvider" json_get lsp-cap-on? and if
                p "range" lsp-ex-range json_set drop
                s LQ_FORMAT "textDocument/rangeFormatting" p cbuf lsp-ask drop
            else
                s LQ_FORMAT "textDocument/formatting" p cbuf lsp-ask drop
            end
        end
    end
end

# The server's edits made (one change; the cursor kept on its line).
[*, ls:Ls, req:Lreq | result:ptr] -> [*]
word lsp-on-format
    let s r:Lreq res in
        r.buf@ cbuf != r.chg@ g_changes @ != or if ret end
        res json_len 0 == if "already formatted" say ret end
        cline
        let l in
            s ctb res 1 lsp-apply-edits drop
            l nlines 1 - min first-nonblank cpos!
        end
    end
end

# The server's diagnostics of the buffer on lines from to to (copies, an
# array), for a code action's context.
[*, buf:Buf, from:int | to:int] -> [* | node:ptr]
word lsp-ctx-diags
    let b l1 l2 in
        json_new_array
        b lsp-doc Ldoc.djs@
        let sb in
            sb strbuf_len 0 == if ret end
            sb strbuf_str json_parse
            let all in
                all json_len for j in
                    j all swap json_at
                    let d in
                        d "range" json_get "start" json_get "line" json_get json_int l2 <=
                        d "range" json_get "end" json_get "line" json_get json_int l1 >= and
                        if d lsp-clone json_push end
                    end
                end
                all json_free
            end
        end
    end
end

# :action: the server's code actions for the cursor's place (or the
# lines), in a menu.
[* | ls:Ls] -> [*]
word lsp-actions
    let s in
        lsp-ex-range
        let rg in
            json_new_object "textDocument" cbuf lsp-doc lsp-td json_set
            "range" rg json_set
            "context" json_new_object
            "diagnostics" cbuf rg "start" json_get "line" json_get json_int rg "end" json_get "line" json_get json_int lsp-ctx-diags json_set
            "triggerKind" 1 json_new_int json_set json_set
            let p in s LQ_ACTION "textDocument/codeAction" p cbuf lsp-ask drop end
        end
    end
end

[*] -> [*]
word lsp-acts-free
    g_lsp_acts_root @ if g_lsp_acts_root @ json_free 0 g_lsp_acts_root! end
    0 g_lsp_acts!
end

# The actions (those not disabled) in a menu; the one chosen made.
[*, ls:Ls, req:Lreq | result:ptr] -> [*]
word lsp-on-actions
    let s r:Lreq res in
        lsp-acts-free
        r.buf@ cbuf != if ret end
        strlist_new
        let sl in
            res json_len for j in
                j res swap json_at
                dup "disabled" json_get if drop else
                    "title" json_get json_str str_copy
                    let ta tn in sl ta tn strlist_push sl! end
                end
            end
            sl strlist_len 0 == if sl lsp-sl-free "no code actions" say ret end
            1 g_lsp_keep! g_lsp_msg @ g_lsp_acts_root! res g_lsp_acts! s g_lsp_acts_ls!
            sl "code actions" &lsp-act-chosen quot pick-from
        end
    end
end

# The menu's choice made.
[*, title:ptr | title_len:int] -> [*]
word lsp-act-chosen
    let ta tn in
        g_lsp_acts @ 0 == if ret end
        g_lsp_acts @ json_len for j in
            j g_lsp_acts @ swap json_at
            dup "disabled" json_get 0 == over "title" json_get json_str ta tn streq and if
                g_lsp_acts_ls@ swap 1 lsp-act-run
                lsp-acts-free ret
            end
            drop
        end
        lsp-acts-free
    end
end

# A Command run by the server (workspace/executeCommand).
[*, ls:Ls | command:ptr] -> [*]
word lsp-exec
    let s c in
        json_new_object "command" c "command" json_get json_str json_new_str json_set
        c "arguments" json_get dup if lsp-clone let ag in "arguments" ag json_set end else drop end
        let p in s LQ_EXEC "workspace/executeCommand" p 0 lsp-ask drop end
    end
end

# A code action made: its edit, then its command (one with neither asked
# for in full first, when the server can and resolve is 1).
[*, ls:Ls, action:ptr | resolve:int] -> [*]
word lsp-act-run
    let s:Ls a rs in
        a "command" json_get json_type JSON_STRING == if s a lsp-exec ret end
        a "edit" json_get 0 == a "command" json_get 0 == and if
            rs s.caps@ "codeActionProvider" json_get "resolveProvider" json_get json_bool and if
                s LQ_RESOLVE "codeAction/resolve" a lsp-clone cbuf lsp-ask drop
            end
            ret
        end
        a "edit" json_get dup if s swap lsp-apply-wsedit drop else drop end
        a "command" json_get dup if s swap lsp-exec else drop end
    end
end
