# tools/lev/insert - insert mode (a part of tools/lev/main.sl).

# Types the text at the cursor.
[*, addr:ptr | len:int] -> [*]
word ins-text let a n in cpos dup a n ins n + cpos! end end

# Enter: a new line, indented as this one (autoindent, not while pasting).
[*] -> [*]
word ins-newline
    # (only what is before the cursor of it)
    cline lstart cline first-nonblank cpos min over - slice
    ai-drop
    # (with autoindent, the spaces at the cursor do not add to the indentation)
    g_autoindent @ g_pasting @ not and if
        cpos dup
        let p e in
            while e tlen < and-if ctb e tb_byte is? [32 | 9] end do 1 e+! end
            e p > if p e p - del end
        end
    end
    let ia in_ in
        "\n" ins-text
        g_autoindent @ g_pasting @ not and if ia in_ ins-text in_ ai-set end
        ia in_ str_free
    end
end

# Backspace: the character before the cursor deleted (the line joined to
# the one above at its start); in indentation of spaces, back to the tab
# stop before with expandtab.
[*] -> [*]
word ins-backspace
    cpos
    let p in
        p 0 == if ret end
        cline lstart
        let ls in
            p ls == if p 1 - 1 del p 1 - cpos! ret end
            g_expand @ g_pasting @ not and if
                ls p ls - slice
                let a n in
                    a n trim nip 0 ==
                    let allsp in
                        allsp if
                            n 1 - g_sw @ / g_sw @ *
                            let to in a n str_free ls to + p ls to + - del ls to + cpos! ret end
                        end
                    end
                    a n str_free
                end
            end
            p prev-char
            let q in q p q - del q cpos! end
        end
    end
end

# Tab: spaces to the next stop of sw columns (expandtab), or a tab.
[*] -> [*]
word ins-tab
    g_expand @ not g_pasting @ or if "\t" ins-text ret end
    " " g_sw @ cur-col g_sw @ % - str_repeat
    2dup ins-text str_free
end

# Ctrl-W: the word before the cursor deleted.
[*] -> [*]
word ins-word-back
    cpos cline lstart
    let p ls in
        p ls == if ins-backspace ret end
        near-text drop
        let a n in
            a n p g_near @ - word-back g_near @ + ls max
            a n str_free
            let q in q p q - del q cpos! end
        end
    end
end

# Whether the byte goes on a word completion completes: in an L2 file
# anything but a space (an L2 name), else a letter, digit, _ or a byte
# past ASCII.
[*, buf:Buf | byte:int] -> [* | bool]
word name-byte-in?
    byte-class swap l2-file? if 0 != else 1 == end
end

# Where the word being typed (before the cursor) starts.
[*] -> [* | pos:int]
word cmp-prefix-start
    cline lstart cpos
    let ls p in
        while p ls > and-if cbuf ctb p 1 - tb_byte name-byte-in? end do -1 p+! end
        p
    end
end

# The word on the list (once) when it starts with the prefix and is
# longer.
[*, sm:ptr, sl:List(str), addr:ptr, len:int, prefix:ptr | prefix_len:int] -> [*, sm:ptr | sl:List(str)]
word cmp-add
    let sm sl a n pa pn in
        n pn > and-if a n pa pn starts_with? end if
            sm a n smap_find nip not if
                sm a n 1 smap_set sm!
                sl a n str_copy strlist_push sl!
            end
        end
        sm sl
    end
end

# The words of the buffer's text that complete the prefix, on the list.
[*, sm:ptr, sl:List(str), buf:Buf, prefix:ptr | prefix_len:int] -> [*, sm:ptr | sl:List(str)]
word cmp-words
    let sm sl b pa pn in
        b near-words
        0
        let a n i in
            while i n < do
                b a i + u8@ name-byte-in? if
                    i
                    let st in
                        while i n < and-if b a i + u8@ name-byte-in? end do 1 i+! end
                        sm sl a st + i st - pa pn cmp-add sl! sm!
                    end
                else
                    1 i+!
                end
            end
            a n str_free
        end
        sm sl
    end
end

# What completes the prefix: the current buffer's words, the other
# buffers', then (in an L2 file) the names the analysis knows (the
# stdlib's and the imports'): a list of new strings.
[*, prefix:ptr | prefix_len:int] -> [* | sl:List(str)]
word cmp-candidates
    let pa pn in
        64 smap_new strlist_new
        let sm sl in
            sm sl cbuf pa pn cmp-words sl! sm!
            g_bufs @ da_len for j in
                j g_bufs @ swap da_get
                let b in
                    b cbuf != b term? not and if sm sl b pa pn cmp-words sl! sm! end
                end
            end
            cbuf l2-file? if
                ana-quick if
                    ll_ndefs for j in
                        j ll_def_name
                        let da dn in sm sl da dn pa pn cmp-add sl! sm! end
                    end
                end
            end
            sm smap_free
            sl
        end
    end
end

# The current L2 buffer's analysis, made again for a text that changed
# only when it is small (else the one there is, a little old): 1 when
# there is one of the buffer.
[*] -> [* | ok:bool]
word ana-quick
    cbuf l2-file? not if 0 ret end
    ctb tb_len 100000 < if analyse ret end
    g_ana_buf @ cbuf == if 1 ret end
    analyse
end

# The candidate chosen (what was typed for -1) in the text, the cursor
# after it.
[*] -> [*]
word cmp-show
    g_cmp_i @ 0 < if g_cmp_typed @ strbuf_str else g_cmp @ g_cmp_i @ strlist_get end
    let a n in
        ctb g_cmp_start @ cpos g_cmp_start @ - a n tb_replace
        g_cmp_start @ n + cpos!
    end
end

# Completion over: what is in the text stays.
[*] -> [*]
word cmp-end
    lsp-cmp-free
    g_cmp @ 0 == if ret end
    g_cmp @ strlist_len for j in j g_cmp @ swap strlist_get str_free end
    g_cmp @ strlist_free 0 g_cmp!
end

# Ctrl-N (1) and Ctrl-P (-1): the next or the one before of the
# candidates (round through what was typed), a completion started first.
[* | dir:int] -> [*]
word cmp-step
    let d in
        g_cmp @ 0 == if
            cmp-prefix-start
            let st in
                st cpos st - slice
                let pa pn in
                    pa pn cmp-candidates
                    let sl in
                        sl strlist_len 0 == if
                            sl strlist_free pa pn str_free
                            pn if "no completion" else "nothing to complete" end say-err ret
                        end
                        g_cmp sl ! g_cmp_start st ! -1 g_cmp_i!
                        g_cmp_typed @ strbuf_reset pa pn strbuf_append drop
                    end
                    pa pn str_free
                end
            end
        end
        g_cmp_i @ d + 1 +
        g_cmp @ strlist_len 1 + % dup 0 < if g_cmp @ strlist_len 1 + + end 1 -
        g_cmp_i!
        cmp-show
    end
end

# Ctrl-N (1) and Ctrl-P (-1) in insert mode: the language server's
# completion when the buffer has one that completes, else the words'.
[* | dir:int] -> [*]
word ins-complete
    let d in
        cbuf "completionProvider" lsp-cap
        dup if d 0 lsp-complete ret end
        drop d cmp-step
    end
end

# A key while a completion runs: Ctrl-N, Ctrl-P another candidate,
# Ctrl-Y keeps the one chosen, Ctrl-E puts back what was typed (1 for
# those); any other key keeps it and goes on as typed (0).
[* | key:any] -> [* | done:int]
word cmp-key
    let k in
        k 14 == if 1 cmp-step 1 ret end
        k 16 == if -1 cmp-step 1 ret end
        k 25 == if 1 lsp-cmp-accept cmp-end 1 ret end
        k 5 == if -1 g_cmp_i! cmp-show cmp-end 1 ret end
        0 lsp-cmp-accept cmp-end 0
    end
end

# In an L2 file: the word before the cursor (or being typed) and its
# effect, as the analysis knows it (a new string; "" for none).
[*] -> [*, addr:ptr | len:int]
word insert-hint
    cbuf l2-file? not if "" str_copy ret end
    g_ana_buf @ cbuf != if "" str_copy ret end
    cpos cline lstart
    let p ls in
        while p ls > and-if ctb p 1 - tb_byte byte-class 0 == end do -1 p+! end
        p
        let e in
            while p ls > and-if ctb p 1 - tb_byte byte-class 0 != end do -1 p+! end
            e p == if "" str_copy ret end
            p e p - slice
            let a n in
                a n ll_named
                let d in
                    d 0 < if a n str_free "" str_copy ret end
                    d ll_effect
                    let ea en in
                        en 0 == if a n ret end
                        a n "  " str_cat a n str_free
                        2dup ea en str_cat 2swap str_free
                    end
                end
            end
        end
    end
end

# The register a key names (Ctrl-R's), borrowed: ok 0 for none.
[* | key:int] -> [*, addr:ptr|0, len:int | ok:bool]
word reg-text
    reg-index dup 0 < if drop 0 0 0 ret end
    g_regsel @ swap g_regsel!
    reg-get drop
    rot g_regsel!
    1
end

# Ctrl-R {register} in insert mode: its text typed in.
[* | key:int] -> [*]
word ins-register
    reg-text not if 2drop ret end
    let a n in
        n if cpos a n ins cpos n + cpos! end
    end
end

# Ctrl-R {register} on the command line: its text (its first line) put at
# the cursor; Ctrl-R Ctrl-W the word under the cursor.
[* | key:int] -> [*]
word cmd-register
    dup 23 == if
        drop
        # (the word at the cursor where the command line began)
        word-under
        let a n in a n cmd-type a n str_free end
        ret
    end
    reg-text not if 2drop ret end
    let a n in
        a n 10 index_of_byte dup 0 < if drop n end
        a swap cmd-type
    end
end

# The text typed on the command line, at its cursor.
[*, addr:ptr | len:int] -> [*]
word cmd-type
    let a n in
        0
        let i in
            while i n < do
                a i + n i - utf8_decode
                let cp sz in
                    g_cmd @ cp tui_input_key drop
                    sz i+!
                end
            end
        end
    end
end

# Shift or Ctrl with Left or Right.
[* | key:int] -> [* | bool]
word ins-word-key?
    TUI_MOD_SHIFT TUI_MOD_CTRL bor bnot band
    is? [TUI_KEY_LEFT | TUI_KEY_RIGHT]
end

# In insert mode, Shift or Ctrl with Left, Right: the cursor a word back,
# forward (Ctrl: words between spaces), as in vim.
[* | key:int] -> [*]
word ins-word-move
    let k in
        k TUI_MOD_CTRL band 0 != g_big!
        k TUI_MOD_SHIFT TUI_MOD_CTRL bor bnot band TUI_KEY_LEFT == if 2 m-words else 0 m-words end
        dup 0 >= if cpos! else drop end
        0 g_big!
        set-want
    end
end

# A key in insert mode.
[* | key:any] -> [*]
word insert-key
    let k in
        # (Ctrl-C: as Esc, but for a paste's)
        k 3 == g_pasting @ not and if TUI_KEY_ESC k! end
        # (Ctrl-R {register}: its text typed in)
        g_creg @ if 0 g_creg! k 1114112 < if k ins-register end ret end
        k 18 == g_pasting @ not and if 1 g_creg! ret end
        g_cmp @ if k cmp-key if ret end end
        k snip-typing if ret end
        k 14 == if 1 ins-complete ret end
        k 16 == if -1 ins-complete ret end
        k 11 == if cbuf "signatureHelpProvider" lsp-cap dup if lsp-sig-ask else drop end ret end
        k TUI_KEY_PASTE_START == if 1 g_pasting! ret end
        k TUI_KEY_PASTE_END == if
            0 g_pasting!
            # (a paste begun in normal mode: back to it, as Esc)
            g_paste_normal @ if 0 g_paste_normal! g_rec TUI_KEY_ESC push TUI_KEY_ESC insert-key end
            ret
        end
        k TUI_KEY_ESC == if
            snip-end lsp-sig-clear
            g_bi @ if bi-finish end
            g_ins_count @ if ins-count-end end
            cbuf cpos Buf.lastins!
            g_mode M_NORMAL !
            ai-drop
            cpos cline lstart > if cpos prev-char cpos! end
            clamp-normal set-want
            command-end
            ret
        end
        k TUI_KEY_ENTER == if ins-newline ret end
        k is? [TUI_KEY_BACKSPACE | 8] if ins-backspace ret end
        k TUI_KEY_TAB == if g_snip @ if g_snip_i @ 1 + snip-go ret end ins-tab ret end
        k 23 == if ins-word-back ret end
        k 21 == if cline first-nonblank cpos min dup cpos swap - swap dup cpos! swap del ret end
        k TUI_KEY_F1 == if TUI_KEY_ESC insert-key "" help-open ret end
        k TUI_KEY_DELETE == if
            cpos cline lend < if cpos dup next-char over - del elif cpos tlen < if cpos 1 del end ret
        end
        k TUI_KEY_LEFT == if cpos cline lstart > if cpos prev-char cpos! end set-want ret end
        k TUI_KEY_RIGHT == if cpos next-char cpos! set-want ret end
        k TUI_KEY_UP == if cline 0 > if cline 1 - g_win @ Win.want@ goto-col cpos! end ret end
        k TUI_KEY_DOWN == if cline 1 + nlines < if cline 1 + g_win @ Win.want@ goto-col cpos! end ret end
        k TUI_KEY_HOME == if cline lstart cpos! set-want ret end
        k TUI_KEY_END == if cline lend cpos! g_win @ -1 Win.want! ret end
        k ins-word-key? if k ins-word-move ret end
        k 32 >= k 1114112 < and if
            8 alloc
            let buf in buf k utf8_encode buf swap ins-text buf 8 free end
            set-want
            k lsp-typed
        end
    end
end
