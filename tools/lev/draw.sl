# tools/lev/draw - drawing (a part of tools/lev/main.sl).

[* | n:int] -> [* | k:int]
word digits 1 swap while dup 9 > do 10 / swap 1 + swap end drop end

# The columns of the line numbers (0 without them).
[* | win:Win] -> [* | cols:int]
word gutter
    # (without numbers: the breakpoints' column alone, when there is one)
    g_number @ not if Win.buf@ dup dbg-signs? swap ms-signs? or if 2 else 0 end ret end
    # (a terminal's window: the program's columns, none for numbers; the
    # help's, a directory's listing's, :hex's and the lessons': none either)
    Win.buf@ dup dup term? swap help? or over dir? or over dbg-panel? or over hex? or over le? or if drop 0 ret end
    # (a column for git's signs, when the file is in git's index, and for
    # the breakpoints)
    dup git-signs 0 != over dbg-signs? or swap ms-signs? or if 1 else 0 end
    clarge? if lines-guess else nlines end digits 1 + 3 max +
end

# The window's top line and first column moved so that the cursor shows.
[*] -> [*]
word scroll-to-cursor
    g_mode @ M_INSERT == if cbuf cline folds-open-at end
    g_win @ cline cur-col
    let w:Win l c in
        w cbuf w.top@ disp-start Win.top!
        l w.top@ < if w cbuf l disp-start Win.top! end
        cbuf w.top@ l disp-rows w.h@ > if w cbuf l w.h@ 1 - disp-back Win.top! end
        w.w@ w gutter - 1 max
        let tw in
            # (the cursor's character all in view: a wide one's two columns)
            cpos tlen < if cline ltext cpos cline lstart - cur-cluster-width else 1 end
            let cw in
                c w.left@ < if c w.left! end
                c cw + w.left@ tw + > if w c cw + tw - Win.left! end
            end
        end
    end
end

# Visual mode's selection (positions, end not included), -1 -1 outside.
[*] -> [*, start:any | end:any]
word sel-range
    g_mode @ M_VISUAL == g_mode @ M_VLINE == or not if -1 -1 ret end
    g_vanchor @ tb_mark_pos cpos
    g_mode @ M_VLINE == if range-lines ret end
    2dup min -rot max next-char
end

# The row of a terminal's screen the line of its buffer shows (-1: none;
# the line went off the screen, or the buffer is no terminal's).
[*, buf:Buf | line:int] -> [* | row:int]
word term-row
    let b:Buf l in
        b term? not if -1 ret end
        b.term@
        let t:Term in
            l b.tb@ t.hist@ tb_line_of -
            dup 0 < over t.vt@ vt_rows >= or if drop -1 end
        end
    end
end

# A vt.sl attribute as tui.sl's: the colours, bold, dim, italic, reverse,
# crossed out and the underlines tui.sl has.
[* | vt_attr:int] -> [* | attr:int]
word vt-attr
    let a in
        a 0x1ff band 8 shl a 9 shr 0x1ff band 17 shl bor a 18 shr 31 band bor
        a VT_STRIKE band if TUI_STRIKE bor end
        a VT_UNDERLINE_MASK band let kind in
            kind VT_UNDERLINE_CURLY == if TUI_UNDERLINE bxor TUI_UNDERCURL bor
            elif kind VT_UNDERLINE_DOUBLE == if TUI_UNDERLINE bxor TUI_UNDERLINE2 bor end
        end
    end
end

# The pattern of a command line being typed that is :s/PAT or :g/PAT (its
# range before), as far as it is typed; "" for another.
[*, addr:ptr | len:int] -> [*, addr:ptr | len:int]
word cmd-pattern
    0 let a n i in
        # (the range: N . $ % 'x , ; + - and spaces)
        while i n < and-if a i + u8@ "0123456789.$%,;+- " rot index_of_byte 0 >= a i + u8@ 39 == or end do
            a i + u8@ 39 == if 2 i+! else 1 i+! end
        end
        i n min
        while i n < and-if a i + u8@ is? [97..122] end do 1 i+! end
        let ns in
            a ns + i ns -
            let na nn in
                na nn sub-name? na nn "g" streq or na nn "global" streq or
                na nn "v" streq or na nn "vglobal" streq or
                not if "" ret end
            end
        end
        i n < and-if a i + u8@ sub-delim? end not if "" ret end
        a i + u8@ i 1 +
        let d j in
            j
            while dup n < and-if a over + u8@ d != end do
                a over + u8@ 92 == if 2 + else 1 + end
            end
            n min
            a j + swap j -
        end
    end
end

# The pattern whose matches are highlighted: the one typed while / or ?
# is (with incsearch; :s/PAT and :g/PAT's too), else the last search
# (with hls, not after :noh); "" for none.
[*] -> [*, addr:ptr | len:int]
word hl-pattern
    g_mode @ M_CMD == g_incsearch @ and if
        g_cmd @ tui_input_text
        g_cmdkind @ 58 == if cmd-pattern end
        dup if ret end 2drop
    end
    g_hls @ g_hls_on @ and if g_search @ strbuf_str ret end
    ""
end

# hl-pattern compiled (kept while it is the same), 0 for none or one that
# does not compile.
[*] -> [* | re:any]
word hl-regex
    hl-pattern
    let a n in
        n 0 == if 0 ret end
        g_hl_pat @ strbuf_str a n streq if g_hl_re @ ret end
        g_hl_re @ if g_hl_re @ regex_free end
        g_hl_pat @ strbuf_reset a n strbuf_append drop
        a n 2dup search-flags vre-compile dup g_hl_re!
    end
end

# g_shl: where hl-regex matches in the line's text.
[*, addr:ptr | len:int] -> [*]
word line-matches
    g_shl @ da_clear drop
    hl-regex
    let a n re in
        re 0 == if ret end
        0
        let from in
            while from n <= do
                re a n from regex_search_from not if break end
                re 0 regex_group
                let ms me in
                    me ms > if g_shl ms push g_shl me push end
                    me ms 1 + max from!
                end
            end
        end
    end
end

# Whether the line's byte at off is in a match (g_shl).
[* | off:int] -> [* | bool]
word in-match?
    let o in
        0 g_shl @ da_len 2 / for j in
            j 2 * dup g_shl @ swap da_get swap 1 + g_shl @ swap da_get
            let ms me in o ms >= o me < and if drop 1 ret end end
        end
    end
end

# A text after a line's end, two columns on, as far as the window goes; the
# column after it ("": x again).
[*, row:int, a, xe:int, addr:ptr, len:int | attr:int] -> [* | a]
word draw-note
    let r x xe a n at in
        n 0 == x 2 + xe >= or if x ret end
        2 x+!
        a n tui_width xe x - min
        let w in g_scr @ r x a n at w tui_put_pad x w + end
    end
end

# What is known of the line, after its end, dim: the debugger's values, its
# share of the time, the results of what is marked.  The column after it.
[*, buf:Buf, line:int, row:int, a | xe:int] -> [* | a]
word draw-notes
    let b l r x xe in
        r x xe b l dbg-note TUI_BRIGHT TUI_BLACK + tui_color TUI_ITALIC bor draw-note x!
        r x xe b l ms-note dup if tui_color else drop TUI_BRIGHT TUI_BLACK + tui_color end TUI_ITALIC bor draw-note x!
        r x xe b l lv-note dup if tui_color else drop TUI_BRIGHT TUI_BLACK + tui_color end TUI_ITALIC bor draw-note
    end
end

# A line of text in the window's row: highlighted, the selection reversed.
[*, win:Win, row:int, line:int, sel_s:int | sel_e:int] -> [*]
word draw-line
    let w:Win r l ss se in
        w.col@ w gutter + w.col@ w.w@ + w.left@
        l ltext l lstart
        let x0 xe left a n ls in
            w.buf@ help? g_hf_at @ 0 >= and g_hls @ and if a n hf-line-matches else a n line-matches end
            w.buf@ l2-file?
            dup if l hl-state-at a n rot hl-line drop end
            w.buf@ help? if drop a n help-hl 1 end
            w.buf@ hex? if drop w.buf@ l n hx-hl 1 end
            w.buf@ le? if drop a n l w.buf@ g_le_list @ == le-hl 1 end
            w.buf@ l term-row
            w.buf@ l n lsp-sem-line
            w.buf@ ws-here? dup if a n ws-line end
            let hl tr sm ws in
                0 0
                let p col in
                    # (up to the window's edge, or just past it)
                    while p n < col left - x0 + xe <= and do
                        a n p col g-width
                        a n p g-next
                        let cw np in
                            col left >= col cw + left - x0 + xe <= and
                            # (of a tab with its signs also a part)
                            ws if a p + u8@ 9 == if drop col cw + left > col left - x0 + xe < and end end if
                                sm if g_semb @ strbuf_data p + u8@ else 0 end
                                dup if hl-attr else drop
                                    hl if g_hl @ strbuf_data p + u8@ hl-attr else
                                        tr 0 >= if w.buf@ Buf.term@ Term.vt@ tr col vt_cell vt_cell_attr vt-attr else 0 end
                                    end
                                end
                                ls p + ss >= ls p + se < and if TUI_REVERSE bor end
                                p in-match? if TUI_BLACK tui_fg TUI_YELLOW tui_bg end
                                ls p + mc-cell
                                l p rot diag-attr
                                let at in
                                    col left - x0 + ws if a n p ws-char else 0 end
                                    let x sign in
                                        a p + u8@
                                        dup 9 == if
                                            drop ws if r x cw x0 xe at ws-attr ws-tab else g_scr @ r x 1 cw 32 at tui_fill end
                                        elif sign if
                                            drop g_scr @ r x sign at ws-attr tui_set
                                        else
                                            dup 32 < over 127 == or if
                                                g_scr @ r x 94 at tui_set
                                                64 + 127 band
                                                let cc in g_scr @ r x 1 + cc at tui_set end
                                            else
                                                # (the whole grapheme cluster in its cell)
                                                drop g_scr @ r x a p + np p - at tui_set_text
                                                cw 2 == if g_scr @ r x 1 + 0 at tui_set end
                                            end
                                        end
                                    end
                                end
                            end
                            cw col+!
                            np p!
                        end
                    end
                    # (a selected line's end shows as one cell)
                    ls n + ss >= ls n + se < and col left >= and if
                        col left - x0 + dup xe < if g_scr @ r rot 32 TUI_REVERSE tui_set else drop end
                    end
                    # (another cursor at the line's end)
                    g_mc_draw @ and-if g_mc_dpos @ ls n + sorted-has? col left >= and end if
                        col left - x0 + dup xe < if g_scr @ r rot 32 0 TUI_BLACK tui_fg TUI_CYAN tui_bg tui_set else drop end
                    end
                    ws if
                        r x0 xe col left - x0 + left ls n + ss >= ls n + se < and if TUI_REVERSE else TUI_BRIGHT TUI_BLACK + tui_color end ws-ends
                        col+!
                    end
                    # (a language server's inlay hints after the end)
                    w.buf@ l r w.buf@ l r col left - x0 + x0 max xe draw-notes xe draw-hints
                end
            end
            a n str_free
        end
    end
end

# The columns the status line needs for the file's name without its
# directory and the marks after it ([+] [dos] [RO]).
[* | win:Win] -> [* | n:int]
word status-need
    Win.buf@
    let b:Buf in
        b buf-name path_base_of tui_width 2 +
        b.tb@ tb_modified? if 4 + end
        b.tb@ tb_crlf? if 6 + end
        b.ro@ if 5 + end
    end
end

# The window's status line's text, a new string: the name cut at its start
# (to "…" and its end) when the text would be wider, left out when there
# is no room for more than its marks ([+] [dos] [RO]), which stay.
[*, win:Win | width:int] -> [*, addr:ptr | len:int]
word status-text
    let w:Win wd in
        w.buf@ buf-name
        1 w.buf@ Buf.tb@ tb_modified? if 4 + end w.buf@ Buf.tb@ tb_crlf? if 6 + end
        w.buf@ Buf.ro@ if 5 + end
        let a n extra in
            # (the columns left for the name, one kept free after it)
            wd extra - 1 - 0 max
            let room in
                64 strbuf_new 32 strbuf_append_char
                n room <= if a n strbuf_append else
                    room 2 >= if
                        # (the bytes of its end that fit: whole characters)
                        n room 1 - - 0 max
                        while dup n < and-if a over + u8@ 192 band 128 == end do 1 + end
                        let from in "…" strbuf_append a from + n from - strbuf_append end
                    end
                end
            end
            # (no name: its marks right after the space)
            dup strbuf_len 1 == extra 1 > and if strbuf_reset end
            w.buf@ Buf.tb@ tb_modified? if " [+]" strbuf_append end
            w.buf@ Buf.tb@ tb_crlf? if " [dos]" strbuf_append end
            w.buf@ Buf.ro@ if " [RO]" strbuf_append end
            strbuf_detach
        end
    end
end

# A closed fold from the line: "+--  N lines: " and its first line, a
# line of dashes after (the number in the gutter).
[*, win:Win, row:int, line:int | gutter:int] -> [*]
word draw-fold-line
    let w r l gw in
        cbuf l fold-closed-at drop
        let l1 l2 in
            TUI_CYAN tui_color
            let at in
                g_scr @ r w Win.col@ 1 w Win.w@ 45 at tui_fill
                gw if
                    g_scr @ r w Win.col@ 1 gw 32 0 tui_fill
                    l1 1 + int>str
                    let na nn in g_scr @ r w Win.col@ gw nn - 1 - + na nn TUI_BRIGHT TUI_BLACK + tui_color tui_put drop end
                end
                64 strbuf_new "+--" strbuf_append
                l2 l1 - 10 < if 32 strbuf_append_char end
                l2 l1 - 1 + strbuf_append_int " lines: " strbuf_append
                l1 ltext
                let ta tn in ta tn trim strbuf_append ta tn str_free end
                32 strbuf_append_char
                strbuf_detach
                let fa fn in
                    g_scr @ r w Win.col@ gw + fa fn at w Win.w@ gw - fa fn tui_width min 0 max tui_put_pad
                    fa fn str_free
                end
            end
        end
    end
end

[* | win:Win] -> [*]
word draw-win
    let w:Win in
        g_win @
        w g_win!
        let saved in
            # (the quickfix list's window follows the entry it is at)
            w saved == if scroll-to-cursor mc-draw-prep elif 0 g_mc_draw! cbuf qf? if scroll-to-cursor end
            w gutter sel-range w saved != if 2drop -1 -1 end
            w saved == g_mode @ M_VBLOCK == and if blk-rect else -1 -1 0 0 end
            cbuf folds-fix
            cbuf w.top@ disp-start
            let gw ss se bl1 bl2 bc1 bc2 nl in
                w.h@ for i in
                    nl
                    let l in
                        cbuf l disp-next nl!
                        w.row@ i +
                        let r in
                            g_scr @ r w.col@ 1 w.w@ 32 0 tui_fill
                            l nlines < cbuf l fold-closed-at nip nip and if
                                w r l gw draw-fold-line
                            elif l nlines < if
                                gw if
                                    # (int>str's buffer is static: not freed)
                                    l label-of
                                    l diag-at-line dup if Diag.sev@ diag-color tui_color TUI_BOLD bor else drop TUI_BRIGHT TUI_BLACK + tui_color end
                                    # (the program's line stands out)
                                    cbuf l dbg-line? if drop TUI_REVERSE TUI_BOLD bor end
                                    let na nn at in
                                        g_number @ if g_scr @ r w.col@ gw nn - 1 - + na nn at tui_put drop end
                                    end
                                    w r l draw-sign
                                end
                                w r l
                                l bl1 >= l bl2 <= and if l bc1 bc2 blk-span else ss se end
                                draw-line
                            else
                                g_scr @ r w.col@ "~" TUI_BLUE tui_color tui_put drop
                            end
                        end
                    end
                end
            end
            # the status line
            w.row@ w.h@ +
            w saved == if TUI_REVERSE TUI_BOLD bor else TUI_REVERSE end
            let r at in
                g_scr @ r w.col@ 1 w.w@ 32 at tui_fill
                64 strbuf_new
                clarge? if ctb cpos line-label strbuf_append 58 strbuf_append_char else cline 1 + strbuf_append_int 58 strbuf_append_char end
                # (in a line too long to be one: the byte)
                clarge? and-if ctb cline lstart tb_soft? end if "byte " strbuf_append cpos else cur-col 1 + end strbuf_append_int
                "  " strbuf_append
                nlines w.h@ <= if "All" strbuf_append else
                    w.top@ 0 == if "Top" strbuf_append else
                        w.top@ w.h@ + nlines >= if "Bot" strbuf_append else
                            win-percent strbuf_append_int 37 strbuf_append_char
                        end
                    end
                end
                32 strbuf_append_char
                strbuf_detach
                let pa pn in
                    pa pn tui_width
                    let pw in
                        # (the position only where the file's own name and its marks fit too)
                        pw w status-need + w.w@ <= if g_scr @ r w.col@ w.w@ + pw - pa pn at tui_put drop else 0 pw! end
                        # (the name in what is left, cut to fit)
                        w w.w@ pw - status-text
                        let sa sn in g_scr @ r w.col@ sa sn at w.w@ pw - tui_put_pad sa sn str_free end
                    end
                    pa pn str_free
                end
            end
            g_win saved !
        end
    end
end

# The │ between windows side by side.
[* | node:Node] -> [*]
word draw-seps
    let n:Node in
        n.kind@ NK_WIN == if ret end
        n.kids@
        let kids in
            kids da_len for j in
                j kids swap da_get
                let kid:Node in
                    kid draw-seps
                    n.kind@ NK_COLS == kid kids da_last != and if
                        g_scr @ kid.row@ kid.col@ kid.w@ + kid.h@ TUI_REVERSE tui_vline
                    end
                end
            end
        end
    end
end

# Under the windows in normal mode, when there is no message: the
# diagnostic on the cursor's line, else the stack at the cursor; in the help
# how to search it.
[*, rows:int | cols:int] -> [*]
word draw-info
    let rows cols in
        cbuf help? if
            g_scr @ rows 1 - 0 cols 76 >= if "/ search all the help  ? this page  Enter link  ^O back  q close" else "/ search the help  q close" end
            TUI_BRIGHT TUI_BLACK + tui_color cols 14 - 0 max tui_put_pad ret
        end
        cline diag-at-line
        dup if
            let d:Diag in
                # (that there is a fix always seen, the message cut before it)
                d fix-mark let fa fn in
                    cols 14 - 0 max fn if d.msg@ d.msgn@ tui_width swap fn - 0 max min end let mw in
                        g_scr @ rows 1 - 0 d.msg@ d.msgn@ d.sev@ diag-color tui_color mw tui_put_pad
                        fn if g_scr @ rows 1 - mw fa fn TUI_BRIGHT TUI_BLACK + tui_color cols 14 - mw - 0 max tui_put_pad end
                    end
                end
            end
            ret
        end
        drop
        g_showstack @ not if ret end
        cbuf l2-file? not if ret end
        stack-line
        let sa sn in
            sn if g_scr @ rows 1 - 0 sa sn TUI_BRIGHT TUI_BLACK + tui_color cols 14 - 0 max tui_put_pad end
        end
    end
end

# The mode, as the last row shows it.
[*] -> [*, addr:ptr | len:int]
word mode-label
    g_mode @ M_INSERT == if "-- INSERT --" ret end
    g_mode @ M_VISUAL == if "-- VISUAL --" ret end
    g_mode @ M_VLINE == if "-- VISUAL LINE --" ret end
    g_mode @ M_VBLOCK == if "-- VISUAL BLOCK --" ret end
    g_umode @ g_mode @ M_NORMAL == and if g_umode_label @ strbuf_str ret end
    ""
end

# K's text in a box by the cursor (below it, or above when there is no
# room), wrapped to fit.
[*, rows:int | cols:int] -> [*]
word draw-popup
    let rows cols in
        g_popup @ strbuf_str cols 8 - 76 min 10 max tui_wrap_text
        let ta tn in
            ta tn 10 split_char
            let ls in
                0 ls strlist_len for j in j ls swap strlist_get tui_width max end 2 +
                ls strlist_len 2 + rows 3 - min
                g_win @ cline over Win.top@ - swap Win.row@ +
                let w h cr in
                    cr 1 + h + rows 1 - <= if cr 1 + else cr h - 0 max end
                    g_win @ Win.col@ g_win @ gutter + cols w - 2 - min 0 max
                    let r c in
                        g_scr @ r c h w "" 0 tui_popup
                        ls strlist_len h 2 - min for i in g_scr @ r i + 1 + c 1 + ls i strlist_get 0 w 2 - tui_put_pad end
                    end
                end
                ls strlist_free
            end
            ta tn str_free
        end
    end
end

# The completion's candidates in a box under the word (above it when
# there is no room), the chosen one reversed: ten at most, around it.
[*, rows:int | cols:int] -> [*]
word draw-cmp
    let rows cols in
        g_win @ g_cmp_start @ line-of over Win.top@ - swap Win.row@ +
        let cr in
            # (below the word, or above it when there is more room there)
            rows 2 - cr - cr
            let below above in
                g_cmp @ strlist_len 10 min below above max 2 - 1 max min
                below over 2 + >= below above >= or
                let h under in
                    g_cmp_i @ 0 max h 2 / - 0 max g_cmp @ strlist_len h - 0 max min
                    let first in
                        0 h for j in j first + cmp-label tui_width max end 2 + cols min
                        g_win @ Win.col@ g_win @ gutter + g_cmp_start @ pos-col g_win @ Win.left@ - +
                        let w cc in
                under if cr 1 + else cr h - 2 - 0 max end
                cc cols w - min 0 max
                let r c in
                    g_scr @ r c h 2 + w "" 0 tui_popup
                    h for i in
                        first i + g_cmp_i @ == if TUI_REVERSE else 0 end
                        let at in
                            g_scr @ r i + 1 + c 1 + first i + cmp-label at w 2 - tui_put_pad
                        end
                    end
                end
                        end
                    end
                end
            end
        end
    end
end

# Everything onto the screen (tui_render writes what changed).
[*] -> [*]
word draw
    g_scr @ tui_rows g_scr @ tui_cols
    let rows cols in
        large-sync
        layout-all
        # (a terminal's program told its window's size)
        g_wins @ da_len for j in j g_wins @ swap da_get dup Win.buf@ term? if term-resize else drop end end
        dbg-panel-sync hx-sync
        g_wins @ da_len for j in j g_wins @ swap da_get draw-win end
        g_root @ draw-seps
        tabs? if cols draw-tabline end
        g_popup @ strbuf_len if rows cols draw-popup end
        g_cmp @ g_mode @ M_INSERT == and if rows cols draw-cmp end
        # the last row: the command line, a message or the mode
        g_scr @ rows 1 - 0 1 cols 32 0 tui_fill
        g_mode @ M_CMD == if
            g_scr @ rows 1 - 0 g_cmdkind @ 0 tui_set
            g_cmd @ g_scr @ rows 1 - 1 cols 1 - 0 tui_input_draw
            ret
        end
        g_msg @ strbuf_len if
            g_scr @ rows 1 - 0 g_msg @ strbuf_str g_msg_err @ if TUI_RED tui_color else 0 end cols tui_put_pad
        else
            g_mode @ M_NORMAL == g_umode @ not and if rows cols draw-info end
            mode-label
            let ma mn in g_scr @ rows 1 - 0 ma mn TUI_BOLD tui_put drop end
            mc? if
                g_mc @ da_len 1 + int>str " cursors" str_cat
                let ca cn in g_scr @ rows 1 - cols 26 - 0 max ca cn TUI_BOLD tui_put drop ca cn str_free end
            end
            # (insert mode in an L2 file: the effect of the word typed)
            g_mode @ M_INSERT == g_lsp_sig @ 0 != and and-if g_lsp_sig @ strbuf_len end if
                rows 1 - 14 cols 26 - 0 max draw-sig
            elif g_mode @ M_INSERT == if
                insert-hint
                let ha hn in
                    hn if g_scr @ rows 1 - 14 ha hn TUI_BRIGHT TUI_BLACK + tui_color cols 26 - 0 max tui_put_pad end
                    ha hn str_free
                end
            end
            g_macro @ if
                g_scr @ rows 1 - 20 "recording @" TUI_BOLD tui_put
                let c in g_scr @ rows 1 - c g_macro @ 96 + TUI_BOLD tui_set end
            end
        end
        # the keys of a command half typed
        64 strbuf_new
        g_count @ if g_count @ strbuf_append_int end
        g_op @ if g_op @ strbuf_append_char end
        g_pend @ da_len for j in j g_pend @ swap da_get dup 127 < over 32 >= and if strbuf_append_char else drop end end
        g_ipend @ da_len for j in j g_ipend @ swap da_get dup 127 < over 32 >= and if strbuf_append_char else drop end end
        strbuf_detach
        let ka kn in
            kn 0 > if g_scr @ rows 1 - cols 12 - 0 max ka kn 0 tui_put drop end
            ka kn str_free
        end
        # the cursor
        g_win @ cbuf over Win.top@ cline disp-rows 1 - over Win.row@ + swap
        dup Win.col@ over gutter + cbuf cline fold-closed-at nip nip if over Win.left@ else cur-col end rot Win.left@ - +
        g_scr @ -rot tui_cursor
        g_scr @ g_mode @ M_INSERT == if TUI_CURSOR_BAR else TUI_CURSOR_BLOCK end tui_cursor_shape
        g_pick @ if rows cols draw-pick g_scr @ TUI_CURSOR_BAR tui_cursor_shape end
        g_hf @ if rows cols hf-draw g_scr @ TUI_CURSOR_BAR tui_cursor_shape end
    end
end
