# tools/lev/tabs - tab pages (a part of tools/lev/main.sl).

# Whether there is more than one tab page (and so the tab line).
[*] -> [* | bool]
word tabs? g_tabs @ da_len 1 > end

# The current tab page's windows kept in its record.
[*] -> [*]
word tab-save
    g_tabs @ da_len 0 == if Tab.size halloc g_tabs @ swap da_push g_tabs! 0 g_tab! end
    g_tabs @ g_tab @ da_get
    let t in t g_root @ Tab.root! t g_wins @ Tab.wins! t g_win @ Tab.win! end
end

# Tab page i's windows made the editor's.
[* | i:int] -> [*]
word tab-load
    let i in
        g_tabs @ i da_get
        let t:Tab in g_root t.root@ ! g_wins t.wins@ ! g_win t.win@ ! end
        g_tab i !
    end
end

# To tab page i (round: past the last the first).
[* | i:int] -> [*]
word tab-go
    let i in
        tabs? not if ret end
        visual? if visual-end end
        0 g_mdrag!
        tab-save
        i g_tabs @ da_len % dup 0 < if g_tabs @ da_len + end tab-load
    end
end

# :tabnew [FILE]: a tab page after the current one, one window on the file
# (on a new empty buffer without one).
[*] -> [*]
word ex-tabnew
    ex-arg nip 0 > if ex-arg buf-open else "" tb_from buf-new end
    tab-new
end command "tabnew" command "tabe" command "tabedit"

# A tab page after the current one, one window on the buffer.
[* | buf:Buf] -> [*]
word tab-new
    visual? if visual-end end
    let b in
        tab-save
        Tab.size halloc
        let t in
            g_tabs @ g_tab @ 1 + t da_insert g_tabs!
            g_wins 8 da_new !
            b win-new
            let w in NK_WIN w node-new g_root! g_win w ! end
            1 g_tab+!
            tab-save
        end
        g_win @ buf-shown
    end
end

# A tab page's windows and layout freed.
[*, wins:ptr | root:Node] -> [*]
word wins-free
    let ws r in
        ws da_len for j in
            j ws swap da_get
            let w:Win in w win-forget w.buf@ Buf.tb@ w.cur@ tb_mark_free w hfree end
        end
        ws da_free
        r node-free
    end
end

[* | node:Node] -> [*]
word node-free
    let n:Node in
        n.kids@ da_len for j in j n.kids@ swap da_get node-free end
        n.kids@ da_free n hfree
    end
end

# Tab page i closed (not the last one), its windows with it.
[* | i:int] -> [*]
word tab-close
    let i in
        tabs? not if "the last tab page" say-err ret end
        tab-save
        g_tabs @ i da_get
        let t:Tab in
            t.wins@ t.root@ wins-free
            g_tabs @ i da_remove 2drop t hfree
        end
        # (the current one again; when it was the one closed, the one before
        # it, or the first)
        g_tab @ i > if -1 g_tab+! end
        g_tab @ i == if g_tab i 1 - 0 max ! end
        g_tab @ tab-load
        g_tabs @ da_len 1 == if g_tabs @ 0 da_get hfree g_tabs @ da_clear drop 0 g_tab! end
    end
end

# :tabclose [N]: the current tab page closed, or tab page N.
[*] -> [*]
word ex-tabclose
    ex-arg nip 0 == if g_tab @ tab-close ret end
    count-arg
    let n in
        tabs? not n 1 < or n g_tabs @ da_len > or if "no such tab page" say-err ret end
        n 1 - tab-close
    end
end command "tabclose" command "tabc"

# :tabonly: the other tab pages closed.
[*] -> [*]
word ex-tabonly
    while tabs? do
        g_tab @ 0 == if 1 else 0 end tab-close
    end
end command "tabonly" command "tabo"

# Every window of every tab page (a dyn_arr kept until the next call).
[*] -> [* | list:any]
word all-wins
    g_allw @ da_clear drop
    tabs? if tab-save end
    tabs? if
        g_tabs @ da_len for j in
            j g_tabs @ swap da_get Tab.wins@
            let ws in ws da_len for k in k ws swap da_get g_allw @ swap da_push g_allw! end end
        end
    else
        g_wins @ da_len for j in j g_wins @ swap da_get g_allw @ swap da_push g_allw! end
    end
    g_allw @
end

# Tab page i's label: its number, its current window's file (its name)
# and + when that buffer has changes (a new string).
[* | i:int] -> [*, addr:ptr | len:int]
word tab-name
    let i in
        g_tabs @ i da_get Tab.win@ Win.buf@
        let b:Buf in
            32 strbuf_new i 1 + strbuf_append_int 32 strbuf_append_char
            b buf-name path_base strbuf_append
            b.tb@ tb_modified? if " +" strbuf_append end
            strbuf_detach
        end
    end
end

# The tab line, on the screen's first row: where each label ends kept for
# the mouse.
[* | cols:int] -> [*]
word draw-tabline
    let cols in
        tab-save
        g_scr @ 0 0 1 cols 32 TUI_REVERSE tui_fill
        strlist_new
        g_tabs @ da_len for j in j tab-name strlist_push end
        let names in
            g_scr @ 0 0 names g_tab @ TUI_REVERSE TUI_BOLD tui_tabs drop
            names strlist_len for j in j names swap strlist_get str_free end
            names strlist_free
        end
    end
end

# The tab page whose label the tab line has at the column (-1 for none).
[* | col:int] -> [* | i:int]
word tab-at-col
    tab-save
    g_tab_ends @ da_clear drop
    0
    g_tabs @ da_len for j in
        j tab-name 2dup tui_width -rot str_free 3 + + dup g_tab_ends @ swap da_push g_tab_ends!
    end
    drop
    let c in
        g_tab_ends @ da_len for i in g_tab_ends @ i da_get c > if i ret end end
        -1
    end
end

# :tabs: the tab pages and their windows' files, over the windows.
[*] -> [*]
word ex-tabs
    tabs? if tab-save end
    256 strbuf_new
    tabs? not if "Tab page 1\n" strbuf_append g_wins @ tab-files else
        g_tabs @ da_len for i in
            "Tab page " strbuf_append i 1 + strbuf_append_int i g_tab @ == if " (current)" strbuf_append end
            10 strbuf_append_char
            g_tabs @ i da_get Tab.wins@ tab-files
        end
    end
    strbuf_detach 2dup popup str_free
end command "tabs"

[*, sb:ptr | wins:ptr] -> [* | sb:ptr]
word tab-files
    let sb ws in
        ws da_len for j in
            j ws swap da_get Win.buf@ buf-name
            let a n in sb "    " strbuf_append a n strbuf_append 10 strbuf_append_char drop end
        end
        sb
    end
end
