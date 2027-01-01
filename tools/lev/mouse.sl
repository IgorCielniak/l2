# tools/lev/mouse - the mouse (a part of tools/lev/main.sl).

[* | key:int] -> [* | bool]
word mouse-key?
    tui_key_base
    let k in
        k is? [TUI_KEY_CLICK | TUI_KEY_WHEEL_UP | TUI_KEY_WHEEL_DOWN | TUI_KEY_DRAG | TUI_KEY_RELEASE |
            TUI_KEY_RCLICK | TUI_KEY_MCLICK]
    end
end

# The window at the cell and what of it: 1 its text, 2 its status line, 3
# the separator at its right; 0 0 for none.
[*, row:int | col:int] -> [*, win:Win|0 | part:int]
word win-under
    let r c in
        g_wins @ da_len for j in
            j g_wins @ swap da_get
            let w:Win in
                r w.row@ >= c w.col@ >= and if
                    r w.row@ w.h@ + < c w.col@ w.w@ + < and if w 1 ret end
                    r w.row@ w.h@ + == c w.col@ w.w@ + < and if w 2 ret end
                    c w.col@ w.w@ + == r w.row@ w.h@ + <= and if w 3 ret end
                end
            end
        end
        0 0
    end
end

# Where in the current window's text the cell is (the window's text area:
# rows past the end on the last line, columns past a line's end at it).
[*, row:int | col:int] -> [* | pos:any]
word mouse-pos
    let r c in
        cbuf g_win @ Win.top@ disp-start
        r g_win @ Win.row@ - 0 max for dup nlines 1 - < if cbuf swap disp-next else end end
        nlines 1 - min
        c g_win @ Win.col@ - g_win @ gutter - 0 max g_win @ Win.left@ +
        goto-col
    end
end

# A left click: its window made the current one; in its text the cursor
# there (visual mode ended), on its status line or separator a drag that
# resizes it.
[*] -> [*]
word mouse-click
    tui_mouse_row tui_mouse_col
    let r c in
        r c win-under
        let w part in
            w 0 == if ret end
            g_mdrag part ! g_mdrag_win w !
            part 1 != if ret end
            w g_win @ != g_bi @ or if mouse-leave-modes end
            cmp-end
            g_win w !
            cbuf term? if ret end
            visual? if visual-end end
            c w Win.col@ w gutter + < if r margin-click if 0 g_mdrag! ret end end
            r c mouse-pos cpos!
            g_mode @ M_NORMAL == if clamp-normal end
            set-want
            0 g_count! reset-op
        end
    end
end

# The mouse moved with the button down: what the click started goes on.
[*] -> [*]
word mouse-drag
    tui_mouse_row tui_mouse_col
    let r c in
        g_mdrag @ 0 == if ret end
        g_mdrag_win @ g_wins @ over da_find 0 < if drop 0 g_mdrag! ret end
        let w:Win in
            g_mdrag @ 2 == if
                g_win @ g_win w ! NK_ROWS r w.row@ - 1 max win-resize g_win!
                ret
            end
            g_mdrag @ 3 == if
                g_win @ g_win w ! NK_COLS c w.col@ - 1 max win-resize g_win!
                ret
            end
            w g_win @ != if ret end
            cbuf term? if ret end
            # (in the text: a selection from the click, as v makes one)
            visual? not g_mode @ M_NORMAL == and if M_VISUAL c-visual end
            r w.row@ max w.row@ w.h@ + 1 - min c mouse-pos cpos!
            set-want
        end
    end
end

# The window under the mouse scrolled (down for more than 0), its cursor
# kept on a line it shows.
[* | lines:int] -> [*]
word mouse-wheel
    tui_mouse_row tui_mouse_col win-under drop
    let d w in
        w 0 == if ret end
        w Win.buf@ hx-bytes? if w Win.buf@ hx-of let h in h if h d hx-scroll end end ret end
        g_win @ g_win w !
        let saved in
            d 0 > if
                cbuf g_win @ Win.top@ disp-start d for dup nlines 1 - < if cbuf swap disp-next end end
            else
                cbuf g_win @ Win.top@ 0 d - disp-back
            end
            nlines 1 - min 0 max
            g_win @ swap Win.top!
            # (the cursor onto the lines shown)
            cline g_win @ Win.top@ < if g_win @ Win.top@ first-nonblank cpos! end
            cbuf g_win @ Win.top@ cline disp-rows g_win @ Win.h@ > if
                cbuf g_win @ Win.top@ disp-start g_win @ Win.h@ 1 - for cbuf swap disp-next end
                nlines 1 - min first-nonblank cpos!
            end
            g_mode @ M_NORMAL == if clamp-normal end
            g_win saved !
        end
    end
end

# The window or tab page about to change under the mouse: insert mode (a
# block insert, a completion) and visual mode ended as Esc ends them.
[*] -> [*]
word mouse-leave-modes
    g_mode @ M_INSERT == if g_rec TUI_KEY_ESC push TUI_KEY_ESC insert-key end
    visual? if visual-end end
end

# A mouse key, in any mode.
[* | key:int] -> [*]
word mouse-event
    let k in
        g_mouse @ not if ret end
        # (the command line being typed: the mouse waits; a completion ends)
        g_mode @ M_CMD == if ret end
        cmp-end
        # (where the windows are now)
        layout-all
        # (Ctrl- or Alt-click in the window's text: a cursor there, or not)
        k tui_key_base TUI_KEY_CLICK == k TUI_MOD_CTRL TUI_MOD_ALT bor band 0 != and if
            tui_mouse_row tui_mouse_col win-under
            let w part in
                w g_win @ == part 1 == and cbuf term? not and if tui_mouse_row tui_mouse_col mouse-pos mc-toggle-at end
            end
            ret
        end
        k TUI_KEY_CLICK == tabs? and tui_mouse_row 0 == and if
            tui_mouse_col tab-at-col dup 0 >= if mouse-leave-modes tab-go else drop end ret
        end
        k TUI_KEY_CLICK == if mouse-click ret end
        k TUI_KEY_DRAG == if mouse-drag ret end
        k TUI_KEY_RELEASE == if 0 g_mdrag! ret end
        k TUI_KEY_WHEEL_UP == if -3 mouse-wheel ret end
        k TUI_KEY_WHEEL_DOWN == if 3 mouse-wheel ret end
    end
end
