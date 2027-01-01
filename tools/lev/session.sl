# tools/lev/session - sessions (:mksession) (a part of tools/lev/main.sl).

# A session's start: the current window the only one.
[*] -> [*]
word ses-start
    ex-tabonly
    cmd-only
    g_ses @ da_clear drop
end

# A fold of the file's buffer.
[*, path:ptr, path_len:int, first:int, last:int | closed:int] -> [*]
word ses-fold
    let pa pn l1 l2 cl in
        pa pn buf-open
        let b:Buf in
            b.tb@ tb_line_count 1 -
            let last in
                l1 0 >= l1 l2 <= and l2 last <= and if b l1 l2 cl fold-add-to end
            end
        end
    end
end

# Whether the node has a window a session makes again (a file's).
[* | node:Node] -> [* | bool]
word ses-win?
    let n:Node in
        n.kind@ NK_WIN == if n.win@ Win.buf@ git-file? ret end
        n.kids@ da_len for j in j n.kids@ swap da_get ses-win? if 1 ret end end
        0
    end
end

# A buffer of the file (open, not shown).
[*, path:ptr | path_len:int] -> [*]
word ses-buffer buf-open drop end

# The current window split into n (NK_ROWS: top to bottom; NK_COLS: left
# to right), their shares the weights (the first deepest): the first of
# them made the current one, the next ones for ses-next.
[*, weights ..., n:int | kind:any] -> [*]
word ses-divide
    layout-all
    let n kind in
        g_win @ 8 da_new
        let w0 fr in
            fr 0 da_push fr!
            n 1 - for
                g_win w0 !
                kind w0 Win.buf@ win-split
                fr g_win @ da_push fr!
            end
            fr w0 da_push fr!
            # (the weights: the last one on top)
            n for j in
                j n swap - fr swap da_get Win.node@ swap Node.wt!
            end
            g_win fr 1 da_get !
            g_ses @ fr da_push g_ses!
        end
    end
end

[*, weights ... | n:int] -> [*]
word ses-rows NK_ROWS ses-divide end

[*, weights ... | n:int] -> [*]
word ses-cols NK_COLS ses-divide end

# The next window of the last ses-divide made the current one.
[*] -> [*]
word ses-next
    g_ses @ da_last
    let fr in
        fr 0 da_get 1 +
        let i in
            fr 0 i da_set_at
            g_win fr i 1 + da_get !
        end
    end
end

# The last ses-divide's windows all made.
[*] -> [*]
word ses-done g_ses @ da_pop da_free drop end

# The current window on the file, the cursor at the line and the byte in
# it (from 0), its first line shown top.
[*, path:ptr, path_len:int, line:int, col:int | top:int] -> [*]
word ses-edit
    let pa pn l c t in
        pa pn show-file
        l 0 max nlines 1 - min
        let ln in ln lstart c 0 max + ln lend min cpos! end
        clamp-normal set-want
        g_win @ t 0 max nlines 1 - min Win.top!
    end
end

# The file, a large one, in the current window: the cursor and the window's
# top line where they were, in bytes.
[*, path:ptr, path_len:int, pos:int | top:int] -> [*]
word ses-large
    let pa pn p t in
        pa pn show-file
        p tlen min cpos! clamp-normal set-want
        g_win @ t tlen min line-of Win.top!
    end
end

# The windows under the node, in the order the layout has them, pushed on
# the list.
[*, list:ptr | node:Node] -> [* | list:ptr]
word leaf-wins
    let l n in
        n Node.kind@ NK_WIN == if l n Node.win@ da_push ret end
        n Node.kids@ da_len for j in j n Node.kids@ swap da_get l swap leaf-wins l! end
        l
    end
end

# A session's next tab page: one window, on the current buffer until
# ses-edit shows its file.
[*] -> [*]
word ses-tab cbuf tab-new end

# Window i (in the layout's order) made the current one.
[* | i:int] -> [*]
word ses-focus
    8 da_new g_root @ leaf-wins
    let i l in
        i 0 >= i l da_len < and if g_win l i da_get ! end
        l da_free
    end
end

# The text as an L2 string literal, on the strbuf.
[*, sb:ptr, addr:ptr | len:int] -> [* | sb:ptr]
word l2-string
    let sb a n in
        sb 34 strbuf_append_char drop
        n for j in
            j a swap + u8@
            let ch in
                ch is? [34 | 92] if sb 92 strbuf_append_char drop end
                ch 10 == if sb "\\n" strbuf_append drop else sb ch strbuf_append_char drop end
            end
        end
        sb 34 strbuf_append_char
    end
end

# The script that makes the node's windows again in the current one.
[*, sb:ptr | node:Node] -> [* | sb:ptr]
word ses-emit
    let sb n:Node in
        n.kind@ NK_WIN == if
            n.win@
            let w:Win in
                w.buf@ git-file? not if sb "# (a window of no file)\n" strbuf_append ret end
                w.buf@ Buf.tb@ w.cur@ tb_mark_pos
                let tb p in
                    # (a large file's places in bytes)
                    w.buf@ large? if
                        tb tb_path ses-path
                        let pa pn in sb pa pn l2-string drop pa pn str_free end
                        sb 32 strbuf_append_char p strbuf_append_int 32 strbuf_append_char
                        tb w.top@ tb_line_start strbuf_append_int " ses-large\n" strbuf_append ret
                    end
                    tb p tb_line_of
                    let l in
                        tb tb_path ses-path
                        let pa pn in sb pa pn l2-string drop pa pn str_free end
                        sb 32 strbuf_append_char
                        l strbuf_append_int 32 strbuf_append_char
                        p tb l tb_line_start - strbuf_append_int 32 strbuf_append_char
                        w.top@ strbuf_append_int " ses-edit\n" strbuf_append
                    end
                end
            end
            ret
        end
        # (the windows of no file left out: a split of one is that one)
        8 da_new
        n.kids@ da_len for j in j n.kids@ swap da_get dup ses-win? if da_push else drop end end
        let kids in
            kids da_len 0 == if kids da_free sb ret end
            kids da_len 1 == if sb kids 0 da_get ses-emit kids da_free ret end
            kids da_len for j in j kids swap da_get Node.wt@ sb swap strbuf_append_int 32 strbuf_append_char drop end
            sb kids da_len strbuf_append_int
            n.kind@ NK_ROWS == if " ses-rows\n" else " ses-cols\n" end strbuf_append drop
            kids da_len for i in
                i if sb "ses-next\n" strbuf_append drop end
                sb kids i da_get ses-emit drop
            end
            kids da_free
            sb "ses-done\n" strbuf_append
        end
    end
end

# A file's path as a session has it: from the working directory when it
# is under it, else absolute (a new string).
[*, addr:ptr | len:int] -> [*, addr:ptr | len:int]
word ses-path
    path_abs getcwd
    let a n ca cn in
        a n ca cn path-under?
        ca cn str_free
        if a cn + 1 + n cn - 1 - str_copy a n str_free ret end
        a n
    end
end

# The session as a script (a new string).
[*] -> [*, addr:ptr | len:int]
word ses-text
    1024 strbuf_new
    "# lev's session: lev -S FILE, or :source FILE\nses-start\n" strbuf_append
    g_bufs @ da_len for j in
        j g_bufs @ swap da_get
        let b:Buf in
            b git-file? if
                b.tb@ tb_path ses-path
                let pa pn in
                    pa pn l2-string " ses-buffer\n" strbuf_append
                    b ses-breaks-text
                    # (its folds)
                    b.folds@ if
                        b.folds@ da_len for k in
                            k b.folds@ swap da_get
                            let f:Fold in
                                pa pn l2-string 32 strbuf_append_char
                                b f fold-lines
                                let f1 f2 in f1 strbuf_append_int 32 strbuf_append_char f2 strbuf_append_int 32 strbuf_append_char end
                                f.closed@ strbuf_append_int " ses-fold\n" strbuf_append
                            end
                        end
                    end
                    pa pn str_free
                end
            end
        end
    end
    tabs? if tab-save end
    ses-watches-text
    # (tab pages of no file's window left out; the current one's number
    # among those made)
    0 0
    let made cur in
        tabs? if g_tabs @ da_len else 1 end for i in
            tabs? if g_tabs @ i da_get dup Tab.root@ swap Tab.win@ else g_root @ g_win @ end
            let r w in
                r ses-win? made 0 == or if
                    tabs? if i g_tab @ == if made cur! end end
                    made if "ses-tab\n" strbuf_append end
                    1 made+!
                    r ses-emit
                    8 da_new r leaf-wins
                    let l in
                        # (its place among the windows made)
                        0 l da_len for j in j l swap da_get dup w == if drop break end git-file? if 1 + end end
                        w git-file? not if drop 0 end
                        strbuf_append_int " ses-focus\n" strbuf_append l da_free
                    end
                end
            end
        end
        made 1 > if cur strbuf_append_int " tab-go\n" strbuf_append end
    end
    "\"set ts=" strbuf_append g_tabstop @ strbuf_append_int " sw=" strbuf_append g_sw @ strbuf_append_int
    g_expand @ if " et" else " noet" end strbuf_append
    g_number @ if " nu" else " nonu" end strbuf_append
    g_autoindent @ if " ai" else " noai" end strbuf_append
    g_hls @ if " hls" else " nohls" end strbuf_append
    g_incsearch @ if " is" else " nois" end strbuf_append
    g_git @ if " git" else " nogit" end strbuf_append
    g_mouse @ if " mouse" else " nomouse" end strbuf_append
    "\" ex-run\n" strbuf_append
    strbuf_detach
end

# :mksession [FILE]: the session written to the file (Session.sl by
# default; one already there only with !).
[*] -> [*]
word ex-mksession
    ex-arg dup 0 == if 2drop "Session.sl" end str_copy
    let fa fn in
        fa fn exists? g_bang @ not and if
            "mksession: " fa fn str_cat " is there (add ! to write over it)" str_cat say-err-str
            fa fn str_free ret
        end
        ses-text
        let ta tn in
            fa fn ta tn file_write 0 < if
                "mksession: cannot write " fa fn str_cat say-err-str
            else
                "session written to " fa fn str_cat say-str
            end
            ta tn str_free
        end
        fa fn str_free
    end
end command "mksession" command "mks"

# -S's session, after the init script.
[*] -> [*]
word load-session
    g_session @ 0 == if ret end
    g_session @ g_session_n @ source drop
end
