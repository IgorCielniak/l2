# tools/lev/picker - a list narrowed by what is typed (a part of tools/lev/main.sl).

[* | byte:int] -> [* | byte:int]
word low dup is? [65..90] if 32 + end end

# The candidates that match what was typed, the best first (ties: the
# shorter, then the first; nothing typed: the shortest first), the first one chosen.
[*] -> [*]
word pick-filter
    g_pick_hits @ da_free
    g_pick_q @ strbuf_len if g_pick @ g_pick_q @ strbuf_str fuzzy_order
    else
        g_pick @ strlist_len dup da_new let hits in
            for i in hits g_pick @ i strlist_get nip 20 shl i bor da_push hits! end
            hits da_sort hits!
            hits da_len for i in hits i over i da_get 1048575 band da_set_at end
            hits
        end
    end g_pick_hits!
    0 g_pick_sel!
end

# The picker opened on the list (a strlist of new strings, which it
# takes): the quotation [*, addr:ptr | len:int] -> [*] gets the one chosen.
[*, list:ptr, title:ptr, title_len:int | q:Quot] -> [*]
word pick-from
    let sl ta tn fn in
        pick-close
        g_pick sl ! g_pick_fn fn !
        g_pick_title @ strbuf_reset ta tn strbuf_append drop
        g_pick_q @ strbuf_reset drop
        pick-filter
    end
end

[*] -> [*]
word pick-close
    g_pick @ 0 == if ret end
    g_pick @ strlist_len for j in j g_pick @ swap strlist_get str_free end
    g_pick @ strlist_free 0 g_pick!
end

# A key in the picker: typed text narrows it, Backspace and Ctrl-U take
# back, Up Down (Ctrl-P Ctrl-N, Ctrl-K Ctrl-J, Tab) choose, Enter takes the
# one chosen, Esc closes it.
[* | key:int] -> [*]
word pick-key
    let k in
        k is? [TUI_KEY_ESC | 3] if pick-close ret end
        k TUI_KEY_ENTER == if
            g_pick_hits @ da_len 0 == if pick-close ret end
            g_pick @ g_pick_hits @ g_pick_sel @ da_get strlist_get str_copy g_pick_fn @
            pick-close
            let a n fn in a n fn qcall a n str_free end
            ret
        end
        k is? [TUI_KEY_UP | 16 | 11] if g_pick_sel g_pick_sel @ 1 - 0 max ! ret end
        k is? [TUI_KEY_DOWN | 14 | 10 | 9] if
            g_pick_sel g_pick_sel @ 1 + g_pick_hits @ da_len 1 - 0 max min ! ret
        end
        k is? [TUI_KEY_BACKSPACE | 8] if
            g_pick_q @ strbuf_len if
                g_pick_q @ strbuf_str utf8-last-start g_pick_q @ swap strbuf_truncate drop pick-filter
            end
            ret
        end
        k 21 == if g_pick_q @ strbuf_reset drop pick-filter ret end
        k 32 >= k 1114112 < and if g_pick_q @ k strbuf_append_utf8 drop pick-filter end
    end
end

# Where the text's last UTF-8 character starts.
[*, addr:ptr | len:int] -> [* | pos:int]
word utf8-last-start
    let a n in
        n 0 == if 0 ret end
        n 1 -
        while dup 0 > and-if a over + u8@ 192 band 128 == end do 1 - end
    end
end

# The picker: a box in the middle, what was typed on its first line (the
# cursor after it), the candidates under it (the one chosen reversed, the
# letters matched in bold).
[*, rows:int | cols:int] -> [*]
word draw-pick
    let rows cols in
        cols 4 - 90 min 20 max cols min rows 4 - 24 min 5 max rows min
        let w h in
            rows h - 2 / cols w - 2 /
            h 3 -
            let r c lines in
                64 strbuf_new 32 strbuf_append_char g_pick_title @ strbuf_str strbuf_append
                32 strbuf_append_char g_pick_hits @ da_len strbuf_append_int 47 strbuf_append_char
                g_pick @ strlist_len strbuf_append_int 32 strbuf_append_char
                let sb in g_scr @ r c h w sb strbuf_str 0 tui_popup sb strbuf_free end
                g_scr @ r 1 + c 1 + "> " TUI_BOLD tui_put
                g_scr @ r 1 + rot g_pick_q @ strbuf_str 0 w 4 - tui_put_pad
                g_scr @ r 1 + c 3 + g_pick_q @ strbuf_str tui_width + w c + 2 - min tui_cursor
                # (a window of the candidates that has the chosen one)
                g_pick_sel @ lines - 1 + 0 max
                let first in
                    lines for i in
                        first i + g_pick_hits @ da_len < if
                            g_pick @ g_pick_hits @ first i + da_get strlist_get
                            first i + g_pick_sel @ == if TUI_REVERSE else 0 end
                            let a n at in
                                g_scr @ r i + 2 + c 1 + "  " at tui_put
                                g_scr @ r i + 2 + rot a n at w 4 - tui_put_pad
                                r i + 2 + c 3 + a n at w 4 - pick-bold
                            end
                        end
                    end
                end
            end
        end
    end
end

# The text's bytes that the query matches (fuzzy_marks)
# drawn again in bold, on its row from col, in width cells.
[*, row:int, col:int, addr:ptr, len:int, attr:int | width:int] -> [*]
word pick-bold
    let r c a n at w in
        g_pick_q @ strbuf_str
        let qa qn in
            qn 0 == if ret end
            qa qn fuzzy_new let f in
                f a n fuzzy_marks let marks in
                # (a byte's cell: the characters that start before it)
                0 0
                let x k in
                    n for i in
                        a i + u8@ 192 band 128 != if
                            marks i da_find 0 >= x w < and if
                                g_scr @ r c x + a i + a n i utf8-len-at at TUI_BOLD bor TUI_YELLOW tui_fg tui_put drop
                            end
                            1 x+!
                        end
                    end
                end
                marks da_free
                end
                f fuzzy_free
            end
        end
    end
end

# The bytes of the UTF-8 character that starts at pos.
[*, addr:ptr, len:int | pos:int] -> [* | n:int]
word utf8-len-at
    let a n p in
        p 1 +
        while dup n < and-if a over + u8@ 192 band 128 == end do 1 + end
        p -
    end
end

# The files under the directory (not in grep-skip?'s), their paths from
# it after the prefix, on the list: 50000 at most.
[*, list:ptr, dir:ptr, dir_len:int, prefix:ptr | prefix_len:int] -> [* | list:ptr]
word files-under
    let sl da dn pa pn in
        da dn listdir ignore
        let dl in
            dl dl_len for i in
                sl strlist_len 50000 < if
                    dl i dl_name
                    let na nn in
                        da dn na nn path_join
                        pn if pa pn na nn path_join else na nn str_copy end
                        let p ppn r rn in
                            dl i dl_type DT_DIR == dl i dl_type DT_UNKNOWN == if p ppn is_dir? p ppn is_symlink? not and or end
                            if
                                na nn grep-skip? not if sl p ppn r rn files-under sl! end
                                r rn str_free
                            else
                                sl r rn strlist_push sl!
                            end
                            p ppn str_free
                        end
                    end
                end
            end
            dl dl_free
        end
        sl
    end
end

# A file the picker chose, in the window.
[*, addr:ptr | len:int] -> [*]
word open-picked
    let a n in jump-push g_win @ a n buf-open dup cbuf != if win-show else 2drop end end
end

# Ctrl-P, :files: the picker on the files under the working directory (not
# the hidden ones or build/'s), Enter opening the one chosen.
[*] -> [*]
word c-pick-files
    strlist_new "." "" files-under
    dup strlist_sort drop
    "files" &open-picked quot pick-from
end command "files"

# :buffers: the picker on the buffers' names, Enter showing the one chosen.
[*] -> [*]
word c-pick-buffers
    strlist_new
    g_bufs @ da_len for j in
        j g_bufs @ swap da_get
        let b in b help? b qf? or not if b buf-name str_copy strlist_push end end
    end
    "buffers" q( 2dup buf-by-name dup if jump-push g_win @ swap win-show 2drop else drop 2drop end ) pick-from
end command "buffers"

# The buffer buf-name names so, 0 for none.
[*, addr:ptr | len:int] -> [* | buf:ptr]
word buf-by-name
    let a n in
        g_bufs @ da_len for j in j g_bufs @ swap da_get dup buf-name a n streq if ret end drop end
        0
    end
end
