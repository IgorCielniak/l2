# tools/lev/cmdline - the command line (a part of tools/lev/main.sl).

# While / or ? is typed (incsearch): the cursor at the next match of what
# is typed so far, from where the search began (none: it stays there).
[*] -> [*]
word incsearch-show
    g_incsearch @ not if ret end
    g_cmd @ tui_input_text
    let a n in
        n 0 == if ret end
        a n 2dup search-flags vre-compile
        let re in
            re 0 == if ret end
            # (in a large file as far as it gets meanwhile)
            clarge? if monotonic_ns 150000000 + g_big_until! end
            g_sdir @ 0 > if
                ctb g_is_pos @ 1 + tlen min re tb_regex_find drop
                dup 0 < if drop ctb 0 g_is_pos @ 1 + re tb_regex_find_to drop end
            else
                # (back: the last match before where it began, round the end)
                re g_is_pos @ search-back drop
            end
            g_big_until @ if 0 g_big_until! 0 g_big_stop! end
            dup 0 >= if cpos! else drop end
            re regex_free
        end
    end
end

# Back from the command line to the mode before it.
[*] -> [*]
word cmd-done
    g_mode g_charq_arg @ dup M_CMD == if drop M_NORMAL end !
    g_mode @ M_NORMAL == if clamp-normal end
end

# The command line's completions forgotten.
[*] -> [*]
word cc-reset
    g_cc @ 0 == if ret end
    g_cc @ strlist_len for j in j g_cc @ swap strlist_get str_free end
    g_cc @ strlist_free 0 g_cc!
    g_cc_tail @ if g_cc_tail @ g_cc_tailn @ str_free 0 g_cc_tail! end
end

# A candidate (copied) when it starts with the prefix.
[*, addr:ptr | len:int] -> [*]
word cc-add
    2dup g_cc_pa @ g_cc_pn @ starts_with? if str_copy g_cc @ -rot strlist_push g_cc! else 2drop end
end

# smap_each's word for the : commands' names.
[*, addr:ptr, len:int | value:any] -> [*]
word cc-add-cmd drop cc-add end

# The files and directories the prefix starts the name of (a / after a
# directory's; dot files only for a prefix with a dot there).
[*] -> [*]
word cc-files
    g_cc_pa @ g_cc_pn @
    let a n in
        a n 47 last_index_of_byte 1 +
        let dl in
            dl 0 == if "." str_copy else
                a dl "~/" starts_with? if
                    "HOME" getenv drop a 1 + dl 1 - str_cat
                else a dl str_copy end
            end
            let da dn in
                da dn listdir
                dup 0 >= if
                    let l in
                        l dl_len for j in
                            j l swap dl_name
                            let na nn in
                                a dl + n dl -
                                let ba bn in
                                    na nn ba bn starts_with?
                                    bn 0 > and-if ba u8@ 46 == end na u8@ 46 != or and if
                                        a dl na nn str_cat
                                        da dn na nn path_join 2dup is_dir? -rot str_free
                                        if 2dup "/" str_cat 2swap str_free end
                                        g_cc @ -rot strlist_push g_cc!
                                    end
                                end
                            end
                        end
                        l dl_free
                    end
                else drop end
                da dn str_free
            end
        end
    end
end

# What a command's argument completes: 1 files, 2 buffers, 3 help
# topics, 4 options, 0 nothing.
[*, addr:ptr | len:int] -> [* | kind:int]
word cc-kind
    let a n in
        " e edit open sp split vs vsplit tabe tabedit tabnew r read w write wq x source so mksession mks hex "
        let la ln in
            32 strbuf_new 32 strbuf_append_char a n strbuf_append 32 strbuf_append_char
            dup strbuf_str la ln 2swap contains? swap strbuf_free if 1 ret end
        end
        a n is? ["b" | "bd" | "bdelete"] if 2 ret end
        a n is? ["h" | "help"] if 3 ret end
        a n "set" streq if 4 ret end
        0
    end
end

# The candidates for the prefix (kind 0: the : commands' names).
[*, kind:int, addr:ptr | len:int] -> [*]
word cc-gather
    let k a n in
        g_cc_pa a ! g_cc_pn n !
        strlist_new g_cc!
        k 0 == if g_cmds @ q( cc-add-cmd ) smap_each g_cc @ strlist_sort drop ret end
        k 1 == if cc-files ret end
        k 2 == if
            g_bufs @ da_len for j in
                j g_bufs @ swap da_get buf-name 2dup a n contains? if str_copy g_cc @ -rot strlist_push g_cc! else 2drop end
            end
            ret
        end
        k 3 == if
            g_help_topics @ 0 == if ret end
            g_help_topics @ da_len for j in j g_help_topics @ swap da_get dup @ swap 8 + @ cc-add end
            ret
        end
        # (options, with no before them too)
        OPT_COUNT for j in j 1 + opt-name cc-add end
        a n "no" starts_with? if
            OPT_COUNT for j in j 1 + opt-name "no" 2swap str_cat 2dup cc-add str_free end
        end
    end
end

# How long the candidates' common start is.
[*] -> [* | len:int]
word cc-common
    g_cc @ 0 strlist_get
    let a n in
        g_cc @ strlist_len for j in
            j g_cc @ swap strlist_get
            let b m in
                0
                while dup n < and-if dup m < end and-if a over + u8@ b 2 pick + u8@ == end do 1 + end
                n!
            end
        end
        n
    end
end

# The command line with the word replaced by the text.
[*, addr:ptr | len:int] -> [*]
word cc-put
    let a n in
        64 strbuf_new g_cmd @ tui_input_text drop g_cc_start @ strbuf_append
        a n strbuf_append g_cc_tail @ g_cc_tailn @ strbuf_append
        dup strbuf_str g_cmd @ -rot tui_input_set strbuf_free
    end
end

# The candidates over the windows, the one shown marked.
[*] -> [*]
word cc-show
    256 strbuf_new
    g_cc @ strlist_len 30 min for i in
        i g_cc_i @ == if "> " else "  " end strbuf_append
        g_cc @ i strlist_get strbuf_append 10 strbuf_append_char
    end
    g_cc @ strlist_len 30 > if "  ..." strbuf_append end
    strbuf_detach 2dup popup str_free
end

# Tab (1) and Shift-Tab (-1) on the : line: the word at the cursor
# completed (a command's name, a file, a buffer, a help topic, an option),
# the next or the one before on the next.
[* | dir:int] -> [*]
word cmd-complete
    let d in
        g_cc @ if
            g_cc_i @ d + g_cc @ strlist_len + g_cc @ strlist_len % g_cc_i!
            g_cc @ g_cc_i @ strlist_get cc-put cc-show ret
        end
        g_cmd @ tui_input_text g_cmd @ tui_input_cursor
        let a n cur in
            # (past the range: . $ % , ; 'x + - digits and spaces)
            0
            begin
                dup cur >= if break end
                a over + u8@
                dup 39 == if drop 2 + continue end
                ".,;$%+- 0123456789" rot index_of_byte 0 < if break end
                1 +
            again
            cur min
            dup
            while dup cur < and-if a over + u8@ over 3 pick > name-byte? end do 1 + end
            let ns ne in
                ne cur >= if
                    0 a ns + ne ns - ns
                else
                    a ns + ne ns - cc-kind
                    dup 0 == if drop ret end
                    a cur + 0
                    # (the word's start: after the last space before the cursor)
                    begin dup cur ne - >= if break end over over 1 + - u8@ 32 == if break end 1 + again
                    nip
                    let k wl in
                        k a cur wl - + wl cur wl -
                    end
                end
                let k pa pn st in
                    k pa pn str_copy 2dup >r >r cc-gather r> r>
                    st g_cc_start!
                    a cur + n cur - str_copy g_cc_tailn! g_cc_tail!
                    let ta tn in
                        g_cc @ strlist_len 0 == if cc-reset ta tn str_free "no match" say-err ret end
                        g_cc @ strlist_len 1 == if g_cc @ 0 strlist_get cc-put cc-reset ta tn str_free ret end
                        cc-common
                        dup tn > if
                            g_cc @ 0 strlist_get drop swap cc-put cc-reset
                        else
                            drop 0 g_cc_i! g_cc @ 0 strlist_get cc-put cc-show
                        end
                        ta tn str_free
                    end
                end
            end
        end
    end
end

# A key on the command line.
[* | key:any] -> [*]
word cmd-key
    let k in
        k TUI_KEY_BACKSPACE == g_cmd @ tui_input_text nip 0 == and if TUI_KEY_ESC k! end
        # (Ctrl-C as Esc; Ctrl-R {register} or Ctrl-W: its text typed)
        k 3 == if TUI_KEY_ESC k! end
        # (Tab, Shift-Tab: completion; any other key ends it)
        g_cmdkind @ 58 == k is? [TUI_KEY_TAB | TUI_KEY_BACKTAB] and g_creg @ not and if
            k TUI_KEY_TAB == if 1 else -1 end cmd-complete ret
        end
        cc-reset
        g_creg @ if 0 g_creg! k 1114112 < if k cmd-register end g_is_pos @ 0 >= if incsearch-show end ret end
        k 18 == if 1 g_creg! ret end
        g_cmdkind @ 58 == if
            k is? [TUI_KEY_UP | TUI_KEY_DOWN] if
                g_hist_at @ k TUI_KEY_UP == if 1 - else 1 + end 0 max g_hist @ strlist_len min
                dup g_hist_at!
                dup g_hist @ strlist_len < if g_hist @ swap strlist_get g_cmd @ -rot tui_input_set else drop g_cmd @ "" tui_input_set end
                ret
            end
        end
        g_cmd @ k tui_input_key
        let res in
            # (/ and ?: the cursor back where the search began before it
            # runs, or shown at the match of what is typed so far)
            g_cmdkind @ 58 != g_is_pos @ 0 >= and if
                g_is_pos @ cpos!
                res is? [TUI_INPUT_CANCEL | TUI_INPUT_SUBMIT] if -1 g_is_pos! else incsearch-show end
            end
            res TUI_INPUT_CANCEL == if cmd-done reset-op ret end
            res TUI_INPUT_SUBMIT == if
                g_cmd @ tui_input_text str_copy
                let a n in
                    cmd-done
                    g_cmdkind @ 58 == if
                        # (the history keeps a copy of its own)
                        n 0 > if g_hist @ a n str_copy strlist_push g_hist! end
                        a n ex-run
                    else
                        n 0 > if g_search @ strbuf_reset a n strbuf_append drop end
                        cpos g_sdir @ search-from motion-finish
                    end
                    a n str_free
                end
            end
        end
    end
end
