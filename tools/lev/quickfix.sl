# tools/lev/quickfix - the quickfix list: places to go through (a part of
# tools/lev/main.sl).

# The list emptied, for what the title says made it next.
[*, title:ptr | title_len:int] -> [*]
word qf-clear
    g_qf @ da_len for j in
        j g_qf @ swap da_get
        let e:Qf in e.path@ e.pathn@ str_free e.text@ e.textn@ str_free e hfree end
    end
    g_qf @ da_clear drop 0 g_qf_i!
    g_qf_title @ strbuf_reset -rot strbuf_append drop
end

# An entry at the end of the list (the strings copied; the text's spaces
# at its ends cut).
[*, path:ptr, path_len:int, line:int, col:int, text:ptr | text_len:int] -> [*]
word qf-add
    let pa pn l c ta tn in
        Qf.size halloc
        let e:Qf in
            pa pn str_copy
            let xa xn in xa e.path! xn e.pathn! end
            ta tn trim str_copy
            let xa xn in xa e.text! xn e.textn! end
            l e.line! c e.col!
            g_qf e push
        end
    end
end

[* | buf:Buf] -> [* | bool]
word qf? dup 0 != swap g_qf_buf @ == and end

# A path under the working directory from there (a part of the path),
# else as short-path makes it.
[*, addr:ptr | len:int] -> [*, addr:ptr | len:int]
word rel-path
    getcwd
    let a n ca cn in
        a n ca cn path-under?
        ca cn str_free
        if a cn + 1 + n cn - 1 - ret end
        a n short-path
    end
end

# The list as its buffer shows it: FILE:LINE:COL: TEXT lines (a new
# string).
[*] -> [*, addr:ptr | len:int]
word qf-text
    256 strbuf_new
    g_qf @ da_len for j in
        j g_qf @ swap da_get
        let e:Qf in
            e.path@ e.pathn@ rel-path strbuf_append 58 strbuf_append_char
            e.line@ strbuf_append_int 58 strbuf_append_char e.col@ strbuf_append_int
            ": " strbuf_append e.text@ e.textn@ strbuf_append 10 strbuf_append_char
        end
    end
    strbuf_detach
end

# The list's buffer (when there is one) made the list again.
[*] -> [*]
word qf-refresh
    g_qf_buf @ 0 == if ret end
    qf-text
    let a n in
        a n tb_from dup tb_mark_saved
        g_qf_buf @ swap buf-retext
        a n str_free
    end
end

# The list's buffer, made the first time.
[*] -> [* | buf:ptr]
word qf-buf
    g_qf_buf @ if g_qf_buf @ ret end
    qf-text
    let a n in
        a n tb_from dup tb_mark_saved buf-new
        let b:Buf in
            "[Quickfix List]" str_copy
            let xa xn in xa b.name! xn b.namen! end
            g_qf_buf b !
        end
        a n str_free
        g_qf_buf @
    end
end

# The window that shows the list, 0 for none.
[*] -> [* | win:any]
word qf-window
    g_wins @ da_len for j in j g_wins @ swap da_get dup Win.buf@ qf? if ret end drop end
    0
end

# The window an entry is shown in: the current one, unless it is the
# list's (or a terminal's): then another that shows a file.
[*] -> [* | win:any]
word qf-target
    g_win @ Win.buf@ dup qf? swap term? or not if g_win @ ret end
    g_wins @ da_len for j in
        j g_wins @ swap da_get
        dup Win.buf@ dup qf? swap term? or not if ret end
        drop
    end
    g_win @
end

# To entry i of the list (its file in a window that shows files), the
# list's buffer's cursor on its line.
[* | i:int] -> [*]
word qf-go
    let i in
        g_qf @ da_len 0 == if "the quickfix list is empty" say-err ret end
        i g_qf @ da_len >= if "no entry after the last" say-err ret end
        i 0 < if "no entry before the first" say-err ret end
        g_qf_i i !
        qf-window dup if
            let qw:Win in qw.cur@ qw.buf@ Buf.tb@ i tb_line_start tb_mark_set end
        else drop end
        g_qf @ i da_get
        let e:Qf in
            # (the jump in the window the entry is shown in: Ctrl-O there
            # goes back in it, not to the list)
            qf-target g_win!
            jump-push
            e.path@ e.pathn@ show-file
            e.line@ 1 - 0 max nlines 1 - min
            let l in l lstart e.col@ 1 max 1 - + l lend min cpos! end
            clamp-normal set-want
            64 strbuf_new 40 strbuf_append_char i 1 + strbuf_append_int " of " strbuf_append
            g_qf @ da_len strbuf_append_int ") " strbuf_append e.text@ e.textn@ strbuf_append
            strbuf_detach say-str
        end
    end
end

# The list made: its buffer made again, the first entry gone to, and the
# list's window opened when there is more than one.
[*] -> [*]
word qf-done
    qf-refresh
    g_qf @ da_len 0 == if "nothing found: " g_qf_title @ strbuf_str str_cat say-err-str ret end
    g_qf @ da_len 1 > qf-window 0 == and if ex-copen end
    0 qf-go
end

# :copen: the list in a window at the bottom, ten lines high (the window
# that shows it already, when there is one); the cursor stays.
[*] -> [*]
word ex-copen
    qf-window dup if drop ret end drop
    NK_ROWS win-room? not if "not enough room" say-err ret end
    g_win @
    let prev in
        NK_ROWS qf-buf win-split
        NK_ROWS 0 win-to-edge
        NK_ROWS g_qf @ da_len 10 min 2 max win-resize
        g_win @ Win.cur@ g_win @ Win.buf@ Buf.tb@ g_qf_i @ tb_line_start tb_mark_set
        g_win prev !
    end
end command "copen"

# :cclose: the list's window closed.
[*] -> [*]
word ex-cclose
    qf-window dup if win-close else drop end
end command "cclose"

# :clist: the list, over the windows.
[*] -> [*]
word ex-clist
    g_qf @ da_len 0 == if "the quickfix list is empty" say ret end
    qf-text
    let a n in
        g_qf_title @ strbuf_str "\n" str_cat 2dup a n str_cat 2swap str_free
        2dup popup str_free
        a n str_free
    end
end command "clist"

# Normal mode in the list's buffer: Enter goes to the entry on the line.
[* | key:int] -> [* | done:int]
word qf-key
    TUI_KEY_ENTER == if cline qf-go 1 ret end
    0
end

# The place of the text on the quickfix list, with its line.
[*, path:ptr, path_len:int, text:ptr, text_len:int | at:int] -> [*]
word ref-add
    let pa pn ta tn at in
        ta tn at line-end-of
        at while dup 0 > and-if ta over 1 - + u8@ 10 != end do 1 - end
        let le ls in
            0 ta at ls do-count-lines
            let ln in
                pa pn ln 1 + at ls - 1 + ta ls + le ls - qf-add
            end
        end
    end
end

# The places of the local at the cursor on the quickfix list (0: it is none).
[*] -> [* | done:int]
word local-refs
    0 cpos ll_local_places let places in
        places 0 == if 0 ret end
        cbuf buf-abs cbuf Buf.tb@ tb_text let fa fn ta tn in
            places da_len 2 / for k in fa fn ta tn places k 2 * da_get ref-add end
            ta tn str_free fa fn str_free
        end
        places da_free
        1
    end
end

# The tokens NAME (and &NAME) of the text on the quickfix list.
[*, path:ptr, path_len:int, text:ptr, text_len:int, name:ptr | name_len:int] -> [*]
word refs-in
    let pa pn ta tn na nn in
        ta tn ll_tokens
        let toks in
            0
            while dup toks ll_ntoks < do
                toks over 4 ll_tok LK_WORD == if
                    ta tn toks 3 pick ll_text na nn _ls_name_skip
                    dup 0 >= if toks 2 pick 0 ll_tok + let at in pa pn ta tn at ref-add end else drop end
                end
                1 +
            end
            drop
            toks da_free
        end
    end
end

# n plus the newlines of the text before pos (the line pos is on, from 0).
[*, n:int, addr:ptr, pos:int | from:int] -> [* | n:int]
word do-count-lines
    drop
    let n a p in
        n p for j in j a swap + u8@ 10 == if 1 + end end
    end
end

# gr: the places that name the word at the cursor on the quickfix list:
# in an L2 file, the tokens NAME and &NAME of the files the analysis read
# (the buffers' texts for those open) and of the other L2 buffers; else
# the word's whole-word matches in the buffers.
[*] -> [*]
word c-references
    cbuf "referencesProvider" lsp-cap dup if LQ_REFS lsp-goto ret end drop
    name-at-cursor
    over u8@ 38 == over 1 > and if
        let oa on in oa 1 + on 1 - str_copy oa on str_free end
    end
    cbuf l2-file? if analyse drop 2dup name-of-global 2swap str_free end
    let na nn in
        nn 0 == if "no word at the cursor" say-err na nn str_free ret end
        "references of " na nn str_cat 2dup qf-clear str_free
        cbuf l2-file? analyse and dup and-if local-refs end if drop
        elif if
            # (the files analysed, a buffer's text for one open)
            ll_paths @ strlist_len for i in
                ll_paths @ i strlist_get
                let fa fn in
                    fa fn buf-find
                    dup if whole-text else drop ll_texts @ i strlist_get str_copy end
                    let ta tn in fa fn ta tn na nn refs-in ta tn str_free end
                end
            end
            # (and the L2 buffers the analysis did not read)
            g_bufs @ da_len for j in
                j g_bufs @ swap da_get
                let b in
                    b term? not b l2-file? and if
                        b buf-abs
                        let fa fn in
                            ll_paths @ fa fn strlist_index_of 0 < if
                                b Buf.tb@ tb_text
                                let ta tn in fa fn ta tn na nn refs-in ta tn str_free end
                            end
                            fa fn str_free
                        end
                    end
                end
            end
        else
            na nn regex_escape
            let ea en in
                "\\b" ea en str_cat
                let xa xn in xa xn "\\b" str_cat xa xn str_free end
                ea en str_free
            end
            let ra rn in
                ra rn 0 regex_compile
                let re in
                    re if
                        g_bufs @ da_len for j in
                            j g_bufs @ swap da_get
                            let b in b git-file? if b re grep-buf end end
                        end
                        re regex_free
                    end
                end
                ra rn str_free
            end
        end
        na nn str_free
        qf-done
    end
end

# The text's lines the regex matches on the quickfix list (where on each
# the first match starts).
[*, path:ptr, path_len:int, text:ptr, text_len:int | re:ptr] -> [*]
word grep-text
    let pa pn ta tn re in
        0 0
        let ls ln in
            while ls tn < do
                ta tn ls line-end-of
                let le in
                    re ta ls + le ls - regex_search if
                        re 0 regex_group drop
                        let ms in pa pn ln 1 + ta ls + le ls - ms off-col 1 + ta ls + le ls - qf-add end
                    end
                    le 1 + ls! 1 ln+!
                end
            end
        end
    end
end

# The buffer's lines the regex matches on the quickfix list.
[*, buf:Buf | re:ptr] -> [*]
word grep-buf
    let b:Buf re in
        b whole-text
        let ta tn in
            b.tb@ tb_path dup 0 == if 2drop b buf-name end ta tn re grep-text
            ta tn str_free
        end
    end
end

# A directory :grep does not go into: one starting with a dot, build/,
# node_modules/.
[*, name:ptr | name_len:int] -> [* | bool]
word grep-skip?
    let a n in
        n 0 > and-if a u8@ 46 == end
        a n "build" streq or a n "node_modules" streq or
    end
end

# The file's matches (a buffer's text for one open; not a file with a NUL
# in its first 4096 bytes, taken as binary).
[*, path:ptr, path_len:int | re:ptr] -> [*]
word grep-file
    let pa pn re in
        pa pn buf-find
        dup if re grep-buf ret end
        drop
        pa pn file-text not if 2drop ret end
        let ta tn in
            ta tn 4096 min 0 index_of_byte 0 < if pa pn ta tn re grep-text end
            ta tn str_free
        end
    end
end

# The files under the directory (not grep-skip?'s), in order.
[*, dir:ptr, dir_len:int | re:ptr] -> [*]
word grep-tree
    let da dn re in
        da dn listdir
        dup 0 < if drop ret end
        let dl in
            dl dl_len for i in
                dl i dl_name
                let na nn in
                    dn 1 == and-if da u8@ 46 == end if na nn str_copy else da dn na nn path_join end
                    let p pn in
                        p pn is_dir? if
                            na nn grep-skip? not p pn is_symlink? not and if p pn re grep-tree end
                        else
                            p pn re grep-file
                        end
                        p pn str_free
                    end
                end
            end
            dl dl_free
        end
    end
end

# :grep RE [PATH...]: the lines the regex matches in the files (and the
# files under the directories) on the quickfix list; without a path, the
# files under the working directory.
[*] -> [*]
word ex-grep
    ex-arg dup 0 == if 2drop "grep: a pattern" say-err ret end
    32 split_char
    let parts in
        parts 0 strlist_get 2dup search-flags vre-compile
        let re in
            re 0 == if pat-error say-err parts strlist_free ret end
            "grep " ex-arg str_cat 2dup qf-clear str_free
            0 g_skipped!
            parts strlist_len 1 == if "." re grep-tree else
                parts strlist_len 1 - for j in
                    j 1 + parts swap strlist_get
                    let pa pn in
                        pn if
                            pa pn is_dir? if pa pn re grep-tree else pa pn re grep-file end
                        end
                    end
                end
            end
            re regex_free
        end
        parts strlist_free
    end
    qf-done
    g_skipped @ if "files over 1 GB, not searched: " g_skipped @ int>str str_cat say-err-str end
end command "grep"

# :cdiag: the buffer's diagnostics (from the last check) on the quickfix
# list.
[*] -> [*]
word ex-cdiag
    "diagnostics of " cbuf buf-name str_cat 2dup qf-clear str_free
    cbuf Buf.diags@
    let ds in
        ds da_len for j in
            j ds swap da_get
            let d:Diag in
                cbuf Buf.tb@ tb_path dup 0 == if 2drop cbuf buf-name end
                d.line@ 1 + d.col@ 1 + d.msg@ d.msgn@ qf-add
            end
        end
    end
    g_qf @ da_len 0 == if qf-refresh "no diagnostics (:check makes them)" say ret end
    qf-done
end command "cdiag"
