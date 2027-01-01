# tools/lev/git_lines - the lines changed since git's index, :blame, :gdiff, :git (a part
# of tools/lev/main.sl).

# Whether the buffer is a file's (not a terminal's, the help's, the
# quickfix list's or one with no file).
[* | buf:Buf] -> [* | bool]
word git-file?
    let b:Buf in
        b term? b help? or b qf? or if 0 ret end
        b.name@ if 0 ret end
        b.tb@ tb_path nip 0 >
    end
end

# A git command run in the directory of the buffer's file.
[* | buf:Buf] -> [* | cmd:ptr]
word git-cmd
    Buf.tb@ tb_path path_abs
    let pa pn in
        "git" cmd_new pa pn path_dir cmd_cwd
        pa pn str_free
    end
end

# The buffer's file's name (in its directory; a part of its path).
[* | buf:Buf] -> [*, addr:ptr | len:int]
word git-name Buf.tb@ tb_path path_base end

# What git said of the buffer forgotten (asked again when it is drawn).
[* | buf:Buf] -> [*]
word git-forget
    let b:Buf in
        b.git_base@ if b.git_base@ b.git_basen@ str_free end
        0 b.git_base! 0 b.git_basen! 0 b.git_state! -1 b.git_chg!
        b.git_signs@ if b.git_signs@ da_free 0 b.git_signs! end
    end
end

[*] -> [*]
word git-forget-all g_bufs @ da_len for j in j g_bufs @ swap da_get git-forget end end

# The buffer's file as git's index has it (git show :./NAME), once: none
# when it is not in one (or git is not there).
[* | buf:Buf] -> [*]
word git-fetch
    let b:Buf in
        b.git_state@ if ret end
        1 b.git_state!
        g_git @ not if ret end
        b git-file? not b large? or if ret end
        b git-cmd "show" cmd_arg
        ":./" b git-name str_cat
        let xa xn in xa xn cmd_arg xa xn str_free end
        dup cmd_capture
        let cmd oa on ea en code in
            cmd cmd_free ea en str_free
            code 0 == if oa b.git_base! on b.git_basen! else oa on str_free end
        end
    end
end

# Each line's sign (a dyn_arr of GS_ values, 0 for none; 0 when the file
# is not in git's index), made again when the text changed.
[* | buf:Buf] -> [* | signs:ptr|0]
word git-signs
    let b:Buf in
        b git-fetch
        b.git_base@ 0 == if 0 ret end
        b.git_chg@ g_changes @ == b.git_signs@ 0 != and if b.git_signs@ ret end
        b git-signs-guess if b.git_signs@ ret end
        monotonic_ns g_git_took!
        b.git_signs@ if b.git_signs@ da_free end
        b.tb@ tb_text
        let ta tn in
            b.git_base@ b.git_basen@ lines ta tn lines
            let la lb in
                lb strlist_len 1 max dup da_new
                let n signs in
                    n for signs 0 da_push signs! end
                    la lb diff_lines
                    let ed in
                        # (a run of removed and added lines between kept ones:
                        # as many changed as both, the rest added, or a
                        # deletion's mark on the line before)
                        0 0 0
                        let bi dels adds in
                            ed diff_len 1 + for i in
                                i ed diff_len < if ed i diff_kind else DIFF_SAME end
                                let k in
                                    k DIFF_DEL == if 1 dels+! end
                                    k DIFF_ADD == if 1 adds+! end
                                    k DIFF_SAME == if
                                        adds for j in
                                            bi adds - j +
                                            let l in
                                                l 0 >= l n < and if signs j dels < if GS_CHANGE else GS_ADD end l swap da_set_at end
                                            end
                                        end
                                        dels adds > if
                                            adds 0 == if
                                                bi 0 == if signs 0 GS_DEL_TOP da_set_at else signs bi 1 - n 1 - min GS_DEL da_set_at end
                                            end
                                        end
                                        0 dels! 0 adds!
                                    end
                                    k DIFF_DEL != if 1 bi+! end
                                end
                            end
                        end
                        ed diff_free
                    end
                    la strlist_free lb strlist_free
                    b signs Buf.git_signs!
                end
            end
            ta tn str_free
        end
        b g_changes @ Buf.git_chg! b b buf-chgs Buf.git_seq!
        monotonic_ns g_git_took @ - g_git_took!
        b.git_signs@
    end
end

# While text is typed into a long file: its signs moved with the lines, the
# line changed marked as such, and found anew after a pause.
[* | buf:Buf] -> [* | done:int]
word git-signs-guess
    let b:Buf in
        b.git_signs@ 0 == g_headless @ or g_git_took @ 500000 < or if 0 ret end
        # (another buffer's text changed)
        b.git_seq@ b buf-chgs == b.git_chg@ 0 >= and if b g_changes @ Buf.git_chg! 1 ret end
        monotonic_ns g_changed_at @ - 200000000 > b.git_chg@ 0 < or if 0 ret end
        b.tb@ b.last@ b.tb@ tb_len min tb_line_of b.tb@ tb_line_count 1 max b.git_signs@ da_len -
        let l more in
            more abs 100 > if 0 ret end
            b.git_signs@
            more 0 max for l 1 + over da_len min GS_ADD da_insert end
            more neg 0 max for l 1 + over da_len 1 - min da_remove drop end
            more 0 == l 2 pick da_len < and if dup l da_get 0 == if dup l GS_CHANGE da_set_at end end
            b.git_signs!
        end
        b g_changes @ Buf.git_chg! b b buf-chgs Buf.git_seq!
        g_git_timer @ 0 == if git-signs-later end
        1
    end
end

# The signs guessed found anew once nothing was typed for a while.
[*] -> [*]
word git-signs-later
    g_loop @ 250 0 q( drop
        0 g_git_timer!
        monotonic_ns g_changed_at @ - 200000000 < if git-signs-later else
            g_bufs @ da_len for i in g_bufs @ i da_get -1 Buf.git_chg! end
            draw g_scr @ tui_render
        end
    ) ev_timer ignore g_git_timer!
end

[*, buf:Buf | line:int] -> [* | sign:any]
word git-sign-at
    let b l in
        b git-signs
        dup 0 == if ret end
        dup da_len l <= l 0 < or if drop 0 ret end
        l da_get
    end
end

# How a git sign is drawn.
[* | sign:any] -> [*, addr:ptr, len:int | color:int]
word sign-look
    dup GS_ADD == if drop "+" TUI_GREEN ret end
    dup GS_CHANGE == if drop "~" TUI_YELLOW ret end
    GS_DEL == if "_" TUI_RED ret end
    "‾" TUI_RED
end

# The line's sign in the gutter's first column.
[*, win:Win, row:int | line:int] -> [*]
word draw-sign
    let w:Win r l in
        cbuf l dbg-sign
        let a n co in n if g_scr @ r w.col@ a n co tui_color TUI_BOLD bor tui_put drop ret end end
        cbuf l ms-sign
        let a n co in n if g_scr @ r w.col@ a n co tui_color tui_put drop ret end end
        cbuf l git-sign-at
        let sg in
            sg 0 == if ret end
            sg sign-look tui_color TUI_BOLD bor
            let a n at in g_scr @ r w.col@ a n at tui_put drop end
        end
    end
end

# ]c (1) [c (-1): to the start of the next change below, of the one above
# (count of them); -1 for none.
[* | dir:int] -> [* | pos:any]
word git-hunk
    let d in
        cbuf git-signs
        let sg in
            sg 0 == if -1 ret end
            cline
            count1 for
                d +
                while dup 0 >= over sg da_len < and and-if
                    # (past lines without a sign, and the rest of a change)
                    sg over da_get 0 == over 0 > and-if sg 2 pick 1 - da_get sg 3 pick da_get == end or
                end do d + end
                dup 0 < over sg da_len >= or if drop -1 ret end
            end
            g_mkind MK_LINE !
            nlines 1 - min first-nonblank
        end
    end
end

# :blame: who changed the cursor's line last, when, and the commit's
# summary (git blame on the text as it is now).
[*] -> [*]
word ex-blame
    cbuf git-file? not if "blame: not a file" say-err ret end
    cbuf git-cmd "blame" cmd_arg "--porcelain" cmd_arg "-L" cmd_arg
    cline 1 + int>str "," str_cat cline 1 + int>str str_cat
    let xa xn in xa xn cmd_arg xa xn str_free end
    "--contents" cmd_arg "-" cmd_arg "--" cmd_arg cbuf git-name cmd_arg
    ctb tb_text
    let c ta tn in
        c ta tn cmd_stdin cmd_capture
        let oa on ea en code in
            code 0 != if
                "blame: " ea en dup 0 == if 2drop "git failed" end 10 split_char dup 0 strlist_get str_copy
                let sl ra rn in sl strlist_free ra rn str_cat ra rn str_free end
                say-err-str
            else
                oa on blame-text popup
            end
            oa on str_free ea en str_free
        end
        c cmd_free ta tn str_free
    end
end command "blame"

# The rest of the first line starting with "KEY " ("" for none; a part of
# the text).
[*, lines:ptr, key:ptr | key_len:int] -> [*, addr:ptr | len:int]
word blame-field
    let sl ka kn in
        sl strlist_len for j in
            j sl swap strlist_get
            let a n in
                n kn > and-if a n ka kn starts_with? a kn + u8@ 32 == and end
                if a kn + 1 + n kn - 1 - ret end
            end
        end
        ""
    end
end

# git blame --porcelain's lines for a line, as :blame shows them: the
# commit, its author and date, its summary (a new string).
[*, addr:ptr | len:int] -> [*, addr:ptr | len:int]
word blame-text
    lines
    let sl in
        256 strbuf_new
        sl 0 strlist_get 32 split_char
        let f in f 0 strlist_get 8 min f strlist_free end
        let ha hn in
            ha hn "00000000" streq if "not committed yet" strbuf_append else
                ha hn strbuf_append "  " strbuf_append
                sl "author" blame-field strbuf_append "  " strbuf_append
                sl "author-time" blame-field parse_int if date-text let da dn in da dn strbuf_append da dn str_free end else drop end
                10 strbuf_append_char
                sl "summary" blame-field strbuf_append
            end
        end
        sl strlist_free
        strbuf_detach
    end
end

# The day of a time (UTC), as YYYY-MM-DD (a new string).
[* | unix_time:int] -> [*, addr:ptr | len:int]
word date-text
    86400 /
    # (days since 1970 to a civil date: Howard Hinnant's algorithm)
    719468 +
    let z in
        z 0 >= if z else z 146096 - end 146097 /
        let era in
            z era 146097 * -
            let doe in
                doe doe 1460 / - doe 36524 / + doe 146096 / - 365 /
                let yoe in
                    yoe era 400 * +
                    doe 365 yoe * yoe 4 / + yoe 100 / - -
                    let y doy in
                        5 doy * 2 + 153 /
                        let mp in
                            doy 153 mp * 2 + 5 / - 1 +
                            mp 10 < if mp 3 + else mp 9 - end
                            let d m in
                                m 2 <= if y 1 + else y end
                                let yy in
                                    32 strbuf_new yy strbuf_append_int 45 strbuf_append_char
                                    m 10 < if 48 strbuf_append_char end m strbuf_append_int 45 strbuf_append_char
                                    d 10 < if 48 strbuf_append_char end d strbuf_append_int
                                    strbuf_detach
                                end
                            end
                        end
                    end
                end
            end
        end
    end
end

# :gdiff: the buffer's changes since git's index (as the text is now, not
# only what was written), in a window above.
[*] -> [*]
word ex-gdiff
    cbuf git-fetch
    cbuf Buf.git_base@ 0 == if "gdiff: the file is not in git's index" say-err ret end
    cbuf Buf.git_base@ cbuf Buf.git_basen@ ctb tb_text
    let ba bn ta tn in
        ba bn ta tn 3 diff_text
        ta tn str_free
        let da dn in
            dn 0 == if da dn str_free "gdiff: no changes" say ret end
            da dn tb_from dup tb_mark_saved buf-new
            let b:Buf in
                "[gdiff] " cbuf git-name str_cat
                let na nn in na b.name! nn b.namen! end
                NK_ROWS b win-split
            end
            da dn str_free
        end
    end
end command "gdiff"

# :git ARGS: git ARGS in a window (in the directory of the buffer's file);
# what git says of the buffers asked again after.
[*] -> [*]
word ex-git
    ex-arg dup 0 == if 2drop "git: what to run (:git status)" say-err ret end
    "git " 2swap str_cat
    let ca cn in
        cbuf git-file? if
            cbuf Buf.tb@ tb_path path_abs
            let pa pn in
                "cd " pa pn path_dir shell-quote-in str_cat " && " str_cat ca cn str_cat
                ca cn str_free cn! ca!
                pa pn str_free
            end
        end
        ca cn sh-cmd "[git]" str_copy term-start-named
        ca cn str_free
    end
    git-forget-all
end command "git"

# The text in single quotes for sh (a new string).
[*, addr:ptr | len:int] -> [*, addr:ptr | len:int]
word shell-quote-in
    let a n in
        64 strbuf_new 39 strbuf_append_char
        n for j in
            j a swap + u8@
            dup 39 == if drop "'\\''" strbuf_append else strbuf_append_char end
        end
        39 strbuf_append_char strbuf_detach
    end
end
