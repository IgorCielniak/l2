# lev_ctdebug - :debug --ct, compile-time code debugged in lev's windows (a
# part of tools/lev.sl): macros, compile-time words, event handlers and
# rewrites, line by line as the compiler runs them.
#
# All of it is lev_debug.sl's, with its keys and its panel, but the program
# under it is `l2 db --ct` (tools/l2db_ct.sl).  Here is what a compile has and
# a program has not: a second place, the user's line the compiler is reading.
# It has a window of its own above the code's, and the sign ▷; the panel has
# the token read, what a text macro expands to, and the text emitted.

import stdlib.sl
import json.sl
import short_circuit.sl

global g_dbg_ct                 # 1: what is debugged is the compile of the file
global g_cdb_win                # the window of the line being read (0: not made)
global g_cdb_at                 # its buffer and the line in the text compiled, from 0
global g_cdb_atl

#cdb-take [*, args | args_len] -> [*, args | args_len]
# :debug's arguments without a --ct before them, which says what is debugged.
word cdb-take
    let a n in
        a n "--ct" streq a n "--ct " starts_with? or g_dbg_ct!
        g_dbg_ct @ if a 4 + n 4 - trim else a n end
    end
end

#cdb-source [*] -> [* | place]
# The token of the user's file the compiler is at (a json node; 0: none).
word cdb-source
    g_dbg_ct @ g_dbg_st @ 0 != and if g_dbg_st @ "source" json_get else 0 end
    dup if dup "line" json-num 0 == if drop 0 end end
end

#cdb-line? [*, buf:ptr | line:int] -> [* | flag]
# Whether the compiler is reading the line.
word cdb-line?
    let b l in
        b g_cdb_at @ == b 0 != and and-if cdb-source end and-if b g_cdb_atl @ dbg-now-line l == end
    end
end

#cdb-signs? [* | buf:ptr] -> [* | flag]
word cdb-signs? g_cdb_at @ == g_cdb_at @ 0 != and and-if cdb-source 0 != end end

#cdb-live-window [*] -> [* | win]
# The line's window, when it is still there.
word cdb-live-window
    g_cdb_win @ if g_wins @ g_cdb_win @ da_find 0 < if 0 g_cdb_win! end end
    g_cdb_win @
end

#cdb-not-window? [* | win] -> [* | flag]
# Whether the window is the line's: the code is shown in another.
word cdb-not-window? dup 0 != swap cdb-live-window == and end

#cdb-show [*] -> [*]
# At a stop: the line being read shown in its window.
word cdb-show
    cdb-source dup 0 == if drop 0 g_cdb_at! ret end
    let s in
        s "file" json-text 2dup is_file? not if 2drop 0 g_cdb_at! ret end
        buf-open g_cdb_at! s "line" json-num 1 - g_cdb_atl!
        # (nothing moves under what is being typed)
        g_mode @ M_NORMAL != if ret end
        g_win @
        let w in
            cdb-live-window 0 == if
                g_cdb_at @ dbg-window g_win!
                NK_ROWS win-room? not if w g_win! ret end
                NK_ROWS g_cdb_at @ win-split
                g_win @ g_cdb_win!
                NK_ROWS g_scr @ tui_rows 6 / 3 max win-resize layout-all
            else g_cdb_win @ g_win! end
            g_cdb_at @ cbuf != if g_win @ g_cdb_at @ win-show end
            g_cdb_at @ dup g_cdb_atl @ dbg-now-line
            let b l in
                l lstart s "col" json-num 1 - 0 max + cpos! clamp-normal set-want
                b l folds-open-at
            end
            scroll-to-cursor
            w g_win!
        end
    end
end

#cdb-close [*] -> [*]
# The debugger is let go: the line's window too.
word cdb-close
    cdb-live-window if g_wins @ da_len 1 > if g_cdb_win @ win-close end end
    0 g_cdb_win! 0 g_cdb_at!
end

#cdb-put-lines [*, sb, addr | len] -> [* | sb]
# The text's lines in the panel (the first 12).
word cdb-put-lines
    lines
    let sb ls in
        ls strlist_len 12 min for i in sb "  " strbuf_append ls i strlist_get strbuf_append DR_NONE 0 dbg-row sb! end
        ls strlist_len 12 > if sb "  ..." strbuf_append DR_NONE 0 dbg-row sb! end
        ls strlist_free
        sb
    end
end

#cdb-panel [* | sb] -> [* | sb]
# What the panel has of a compile, after the calls.
word cdb-panel
    cdb-source
    let sb s in
        g_dbg_ct @ g_dbg_st @ 0 != and not if sb ret end
        s if
            sb "READING" dbg-head sb!
            sb "  " strbuf_append s "token" json-text first-line strbuf_append "  " strbuf_append
            s "file" json-text rel-path strbuf_append 58 strbuf_append_char
            s "file" json-text buf-find dup if s "line" json-num 1 - dbg-now-line 1 + else drop s "line" json-num end strbuf_append_int
            DR_NONE 0 dbg-row sb!
            # (a token of an expansion)
            g_dbg_st @ "reading" json_get
            let r in
                r if sb "  now " strbuf_append r "token" json-text first-line strbuf_append ", of its expansion" strbuf_append DR_NONE 0 dbg-row sb! end
            end
        end
        g_dbg_st @ "expansion" json_get
        let x in
            x if
                sb "EXPANDS TO" dbg-head sb!
                x "text" json-text x "at" json-num x "len" json-num
                let a n at len in
                    # (the token it is at in [ ])
                    n 8 + strbuf_new a at strbuf_append
                    len if "[" strbuf_append a at + len strbuf_append "]" strbuf_append end
                    a at + len + n at - len - 0 max strbuf_append
                    let t in sb t strbuf_str trim cdb-put-lines sb! t strbuf_free end
                end
            end
        end
        g_dbg_st @ "emitted" json-text dup if sb "EMITTED" dbg-head sb! sb -rot cdb-put-lines sb! else 2drop end
        g_dbg_st @ "input" json-text trim dup if sb "READ NEXT" dbg-head sb! sb -rot cdb-put-lines sb! else 2drop end
        sb
    end
end
