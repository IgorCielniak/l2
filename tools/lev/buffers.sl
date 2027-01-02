# tools/lev/buffers - messages, the text's lines and characters, buffers and windows (a
# part of tools/lev/main.sl).

# ---------------------------------------------------------------------------
#  Messages
# ---------------------------------------------------------------------------

# Shows the text under the windows.
[*, addr:ptr | len:int] -> [*]
word say g_msg @ strbuf_reset -rot strbuf_append drop 0 g_msg_err! end

# Shows the text as an error.
[*, addr:ptr | len:int] -> [*]
word say-err say 1 g_msg_err! 1 g_failed! end

# Shows the text and frees it.
[*, addr:ptr | len:int] -> [*]
word say-str 2dup say str_free end

# Shows the text as an error and frees it.
[*, addr:ptr | len:int] -> [*]
word say-err-str 2dup say-err str_free end

# ---------------------------------------------------------------------------
#  The current window, its buffer, positions and lines
# ---------------------------------------------------------------------------

[*] -> [* | buf:Buf]
word cbuf g_win@ Win.buf@ end

[*] -> [* | tb:ptr]
word ctb g_win@ Win.buf@ Buf.tb@ end

# The cursor.
[*] -> [* | pos:int]
word cpos g_win@ Win.cur@ tb_mark_pos end

# Moves the cursor (kept in the text).
[* | pos:int] -> [*]
word cpos! 0 max ctb tb_len min g_win@ Win.cur@ swap tb_mark_set end

[*] -> [* | n:int]
word tlen ctb tb_len end

# The lines shown: a newline at the very end ends the last line (it does
# not start another).
[*] -> [* | n:int]
word nlines
    ctb dup tb_line_count swap
    dup tb_len dup 0 > if 1 - tb_byte 10 == if 1 - end else 2drop end
    1 max
end

[* | pos:int] -> [* | line:any]
word line-of ctb swap tb_line_of end

[* | line:int] -> [* | pos:any]
word lstart ctb swap tb_line_start end

# Where the line's text ends (its newline).
[* | line:int] -> [* | pos:any]
word lend ctb swap tb_line_end end

# The line's text, a new string.
[* | line:int] -> [*, addr:ptr | len:int]
word ltext ctb swap tb_line end

[*] -> [* | line:any]
word cline cpos line-of end

[* | line:int] -> [* | bool]
word blank-line? dup lend swap lstart == end

# Whether the editor is in visual mode (characters, lines or a block).
[*] -> [* | bool]
word visual? g_mode @ M_VISUAL == g_mode @ M_VLINE == or g_mode @ M_VBLOCK == or end

# The count, 1 for none.
[*] -> [* | n:int]
word count1 g_count @ 1 max end

# ---------------------------------------------------------------------------
#  Characters in a line: grapheme clusters, columns
# ---------------------------------------------------------------------------

# The offset after the character at off (len at the end).
[*, addr:ptr, len:int | off:int] -> [* | off:int]
word g-next
    let a n off in
        off n >= if n ret end
        a off + n off - grapheme_len off +
    end
end

# The start of the character before off (0 at the start).
[*, addr:ptr, len:int | off:int] -> [* | off:int]
word g-prev
    0 let a n off p in
        off 0 <= if 0 ret end
        begin
            a n p g-next
            dup off >= if drop p ret end
            p!
        again
    end
end

# The columns the character at off takes when it starts at col: a tab
# goes to the next tab stop, a control character shows as ^X.
[*, addr:ptr, len:int, off:int | col:int] -> [* | w:any]
word g-width
    let a n off col in
        a off + u8@
        dup 9 == if drop g_tabstop @ col g_tabstop @ % - ret end
        dup 32 < swap 127 == or if 2 ret end
        a off + a n off g-next off - grapheme_width 1 max
    end
end

# The column the character at off starts at.
[*, addr:ptr, len:int | off:int] -> [* | col:int]
word off-col
    0 0 let a n off p col in
        while p off < p n < and do
            a n p col g-width col+!
            a n p g-next p!
        end
        col
    end
end

# The character at column col (the one covering it), n past the end.
[*, addr:ptr, len:int | col:int] -> [* | off:int]
word col-off
    0 0 let a n want p col in
        while p n < do
            a n p col g-width col +
            dup want > if drop p ret end
            col!
            a n p g-next p!
        end
        n
    end
end

# The cursor's column.
[*] -> [* | col:int]
word cur-col
    cline dup ltext rot lstart
    let a n ls in a n cpos ls - off-col a n str_free end
end

# The line's first character that is not a space or a tab.
[* | line:int] -> [* | pos:any]
word first-nonblank
    dup ltext rot lstart
    0 let a n ls i in
        while i n < do
            a i + u8@ dup 32 != swap 9 != and if break end
            1 i+!
        end
        a n str_free
        ls i +
    end
end

# The start of the line's last character (its start when it is empty).
[* | line:int] -> [* | pos:any]
word last-char
    dup ltext rot lstart
    let a n ls in a n a n n g-prev ls + a n str_free nip nip end
end

# The columns of the grapheme cluster at off in the line's text (a new
# string, freed; 1 for a control character or the line's end).
[*, addr:ptr, len:int | off:int] -> [* | w:int]
word cur-cluster-width
    let a n off in
        off n < and-if a off + u8@ 32 >= end if
            a off + a n off g-next off - grapheme_width 1 max
        else 1 end
        a n str_free
    end
end

# The position after the character at pos, in its line (the line's end
# at most).
[* | pos:int] -> [* | pos:int]
word next-char
    dup line-of dup ltext rot lstart
    let p a n ls in
        a n p ls - g-next ls +
        a n str_free
    end
end

# The start of the character before pos in its line (the line's start at
# least).
[* | pos:int] -> [* | pos:int]
word prev-char
    dup line-of dup ltext rot lstart
    let p a n ls in
        a n p ls - g-prev ls +
        a n str_free
    end
end

# In normal mode the cursor is on a character: not past the line's last
# one, not past the last line.
[*] -> [*]
word clamp-normal
    cline nlines >= if nlines 1 - last-char cpos! end
    cline dup lstart swap lend
    let ls le in
        cpos le >= le ls > and if cline last-char cpos! end
    end
end

# The position on the line at the column (want: -1 for the line's end),
# on a character outside insert mode.
[*, line:int | col:int] -> [* | pos:any]
word goto-col
    let l c in
        l ltext l lstart
        let a n ls in
            c 0 < if n else a n c col-off end
            g_mode @ M_INSERT != g_op @ 0 == and if
                dup n >= n 0 > and if drop a n n g-prev end
            end
            ls +
            a n str_free
        end
    end
end

# The column j and k keep: the cursor's.
[*] -> [*]
word set-want g_win@ g_want_end @ if -1 else cur-col end Win.want! end

# ---------------------------------------------------------------------------
#  Buffers and windows
# ---------------------------------------------------------------------------

# A buffer of the text; its changes counted and the last one's place kept.
[* | tb:ptr] -> [* | buf:Buf]
word buf-new
    Buf.size halloc
    let tb b:Buf in
        tb b.tb!
        0 b.last!
        0 b.hl_line! 0 b.hl_state! 0 b.hl_marks! 0 b.hl_dirty!
        b 240 halloc dup 240 0 memset Buf.marks!
        b 4 da_new Buf.diags! -1 b.diag_chg!
        0 b.term! 0 b.name! 0 b.namen! 0 b.seen! 0 b.folds!
        0 b.dir! 0 b.dirn! 0 b.lastpos! -1 b.lastins! -1 b.rec_seq! 0 b.rec_on! 0 b.ro!
        0 b.git_base! 0 b.git_basen! 0 b.git_state! 0 b.git_signs! -1 b.git_chg!
        0 b.lsp! 0 b.big_said! 0 b.unread!
        b buf-listen
        g_bufs b push
        b
    end
end

# The buffer's text tells it of its changes: their place kept, the
# highlighting told, the changes counted.
[* | buf:Buf] -> [*]
word buf-listen
    let b in
        b Buf.tb@ q( b | b Buf.lsp@ if b 4 pick 4 pick 4 pick 4 pick lsp-changed end 2drop drop dup b swap Buf.last! b swap hl-touch 1 g_changes+! b dup Buf.chgs@ 1 + Buf.chgs! g_changed_at monotonic_ns ! ) tb_listen
    end
end

# The buffer's text replaced by another (the old one freed): the windows
# on it at its start, its marks a-z unset, its places in the jump list
# kept where they were (as far as the new text goes).
[*, buf:Buf | tb:ptr] -> [*]
word buf-retext
    let b:Buf tb in
        all-wins
        let ws in
            ws da_len for j in
                j ws swap da_get
                dup Win.buf@ b == if dup Win.buf@ Buf.tb@ over Win.cur@ tb_mark_free dup 0 Win.cur! end
                drop
            end
        end
        28 for j in j 8 * b.marks@ + dup @ if b.tb@ over @ tb_mark_free end 0 ! end
        # (the jump list's marks go with the old text: new ones in the new)
        g_jumps @ da_len 2 / for j in
            j 2 *
            let i in
                g_jumps @ i da_get b == if
                    g_jumps @ tb g_jumps @ i 1 + da_get tb_mark_pos 0 tb_mark_new i 1 + swap da_set_at
                end
            end
        end
        g_group_tb @ b.tb@ == if 0 g_group_tb! end
        g_mc_buf@ b == if mc-clear end
        # (a selection in the old text: let go)
        g_vanchor @ cbuf b == and if 0 g_vanchor! visual? if g_mode M_NORMAL ! end end
        b folds-clear
        b bps-lines b lv-lines
        b.tb@ tb_free
        tb b.tb!
        b swap lv-relist
        b swap bps-relist
        1 b.hl_dirty!
        b buf-listen
        b lsp-retext
        1 g_changes+! 1 b.chgs+!
        all-wins
        let ws in
            ws da_len for j in
                j ws swap da_get
                dup Win.buf@ b == if dup tb 0 0 tb_mark_new Win.cur! dup 0 Win.top! dup 0 Win.left! end
                drop
            end
        end
    end
end

# Its file, "[No Name]" for none.
[* | buf:Buf] -> [*, addr:ptr | len:int]
word buf-name
    dup Buf.name@ if dup Buf.name@ swap Buf.namen@ ret end
    Buf.tb@ tb_path dup 0 == if 2drop "[No Name]" end
end

# The buffer of the file, 0 for none.
[*, addr:ptr | len:int] -> [* | buf:ptr]
word buf-find
    let a n in
        g_bufs@ da_len for j in
            j g_bufs@ swap da_get
            dup Buf.tb@ tb_path a n streq if ret end
            drop
        end
        # (the same file by another path)
        a n realpath if 2drop 0 ret end
        let ra rn in
            g_bufs@ da_len for j in
                j g_bufs@ swap da_get
                dup Buf.tb@ tb_path dup if realpath not else 2drop 0 0 0 end
                if
                    let pa pn in pa pn ra rn streq pa pn str_free end
                    if ra rn str_free ret end
                else
                    2drop
                end
                drop
            end
            ra rn str_free
        end
        0
    end
end

# Whether the buffer is a directory's listing.
[* | buf:Buf] -> [* | bool]
word dir? dup if Buf.dir@ 0 != end end

# A directory's listing as a buffer shows it: ../, the directories (with
# a / after them), then the files, by name; a new string.
[*, addr:ptr | len:int] -> [*, addr:ptr|0, len:int | ok:bool]
word dir-listing
    let a n in
        a n listdir ignore
        dup 0 == if drop 0 0 0 ret end
        256 strbuf_new "../\n" strbuf_append
        256 strbuf_new
        let dl ds fs in
            dl dl_len for i in
                dl i dl_name
                let na nn in
                    dl i dl_type
                    dup DT_DIR == if drop 1 else
                        is? [DT_UNKNOWN | DT_LNK] and-if
                            a n na nn path_join 2dup is_dir? -rot str_free
                        end
                    end
                    if ds na nn strbuf_append "/\n" strbuf_append drop
                    else fs na nn strbuf_append 10 strbuf_append_char drop end
                end
            end
            dl dl_free
            ds fs strbuf_str strbuf_append drop
            fs strbuf_free
            ds strbuf_detach 1
        end
    end
end

# The directory's listing (an absolute path) in the buffer (read again),
# or in a new one for 0; 0 when it cannot be read.
[*, buf:Buf, addr:ptr | len:int] -> [* | buf:Buf|0]
word dir-load
    let b a n in
        a n dir-listing not if 2drop 0 ret end
        let la ln in
            la ln tb_from dup tb_mark_saved
            b if
                b Buf.dir@ b Buf.dirn@ str_free b Buf.name@ b Buf.namen@ str_free
                b swap buf-retext
            else
                buf-new b!
            end
            la ln str_free
        end
        a n str_copy b swap Buf.dirn! b swap Buf.dir!
        a n "/" ends_with? if a n str_copy else a n "/" str_cat end
        b swap Buf.namen! b swap Buf.name!
        b
    end
end

# The buffer of a directory's listing: the one already made (read again)
# or a new one; when it cannot be read, the current buffer (an empty one
# at the start).
[*, addr:ptr | len:int] -> [* | buf:Buf]
word dir-buf
    path_abs
    let a n in
        0
        g_bufs@ da_len for j in
            j g_bufs@ swap da_get
            dup dir? and-if dup Buf.dir@ over Buf.dirn@ a n streq end
            if nip break end drop
        end
        a n dir-load
        dup 0 == if
            drop "cannot read the directory " a n str_cat say-err-str
            g_win@ if cbuf else "" tb_from buf-new end
        end
        a n str_free
    end
end

# The buffer of the file (one already open, or a new one: empty for a file
# that is not there yet, which saving makes).
[*, addr:ptr | len:int] -> [* | buf:ptr]
word buf-open
    2dup is_dir? if dir-buf ret end
    2dup buf-find dup if nip nip ret end
    drop
    2dup text-open
    let a n tb err in
        err -2 == if "\"" a n str_cat "\" [New]" str_cat say-str end
        err 0 < err -2 != and if
            "cannot read " a n str_cat ": " str_cat err strerror str_cat say-str
            1 g_msg_err!
        end
        tb buf-new
        # (:w would put what is typed now in the place of what the file has)
        dup err 0 < err -2 != and Buf.unread!
    end
end

# A window on the buffer, its cursor at the start.
[* | buf:Buf] -> [* | win:Win]
word win-new
    Win.size halloc
    let b:Buf w:Win in
        b w.buf!
        w b.tb@ 0 0 tb_mark_new Win.cur!
        0 w.want! 0 w.top! 0 w.left!
        0 w.row! 0 w.col! 1 w.h! 1 w.w! 0 w.alt!
        g_wins w push
        w
    end
end

# Shows the buffer in the window, the cursor where it was when a window
# last left it (the buffer it showed: its alternate, Ctrl-^).
[*, win:Win | buf:Buf] -> [*]
word win-show
    let w:Win b:Buf in
        w.buf@ b != if
            w.buf@ w.cur@ tb_mark_pos Buf.lastpos!
            w.buf@ dup g_help@ != swap g_qf_buf@ != and if w w.buf@ Win.alt! end
        end
        w.buf@ Buf.tb@ w.cur@ tb_mark_free
        b w.buf!
        w b.tb@ b.lastpos@ 0 max b.tb@ tb_len min 0 tb_mark_new Win.cur!
        0 w.want! 0 w.top! 0 w.left!
        w buf-shown
        # (its file written by something else meanwhile: read again, or said)
        b disk-check
    end
end

[*, kind:int | win:Win] -> [* | node:Node]
word node-new
    Node.size halloc
    let k w:Win n:Node in
        k n.kind! w n.win! n 4 da_new Node.kids! 0 n.up!
        1 n.wt! 0 n.row! 0 n.col! 0 n.h! 0 n.w!
        w if n w.node! end
        n
    end
end

# Puts the node new where old is in the layout.
[*, old:Node | new:Node] -> [*]
word node-replace
    let o:Node n in
        n o.up@ Node.up!
        o.up@ 0 == if g_root n ! ret end
        o.up@ Node.kids@
        let kids in kids n kids o da_find swap da_set_at end
    end
end

# The node's height (NK_ROWS) or width (NK_COLS), as layout gave it.
[*, node:Node | axis:int] -> [* | n:int]
word node-ext swap dup Node.h@ swap Node.w@ rot NK_ROWS == if drop else nip end end

[*, node:Node, axis:any | n:int] -> [*]
word node-ext!
    let n:Node ax v in ax NK_ROWS == if v n.h! else v n.w! end end
end

# The node's least height (NK_ROWS) or width (NK_COLS): its windows' least
# sizes, and the │ between the ones side by side.
[*, node:Node | axis:any] -> [* | n:int]
word node-min
    let n:Node ax in
        n.kind@ NK_WIN == if ax NK_ROWS == if WIN_MIN_H else WIN_MIN_W end ret end
        n.kids@ 0
        let kids m in
            kids da_len for j in
                j kids swap da_get ax node-min
                n.kind@ ax == if m + else m max end m!
            end
            n.kind@ NK_COLS == ax NK_COLS == and if m kids da_len 1 - + ret end
            m
        end
    end
end

# The windows the node has one above another (NK_ROWS) or side by side
# (NK_COLS), at the most.
[*, node:Node | axis:any] -> [* | n:int]
word node-count
    let n:Node ax in
        n.kind@ NK_WIN == if 1 ret end
        n.kids@ 0
        let kids m in
            kids da_len for j in
                j kids swap da_get ax node-count
                n.kind@ ax == if m + else m max end m!
            end
            m
        end
    end
end

# The node's children's shares made the room each has now.
[* | node:Node] -> [*]
word shares-fix
    let n:Node in
        n.kind@ NK_WIN == if ret end
        n.kids@
        let kids in
            kids da_len for j in j kids swap da_get dup n.kind@ node-ext 1 max Node.wt! end
        end
    end
end

# Each child under its least size raised to it, what that takes taken from
# the others' room over theirs (when the room holds every least size).
[*, kids:ptr, axis:int | room:int] -> [*]
word share-mins
    let kids ax room in
        0 kids da_len for j in j kids swap da_get ax node-min + end
        room > if ret end
        kids da_len for j in
            j kids swap da_get
            let kid in
                kid ax node-min kid ax node-ext -
                let need in
                    need 0 > if
                        kid ax kid ax node-min node-ext!
                        kids da_len for k in
                            k kids swap da_get
                            let o in
                                o ax node-ext o ax node-min - need min 0 max
                                let t in
                                    o ax o ax node-ext t - node-ext!
                                    need t - need!
                                end
                            end
                        end
                    end
                end
            end
        end
    end
end

# The rows' (columns') room shared out among the children as their shares
# say, each given its least size when the room holds them all: each
# child's height (width) set.
[*, node:Node | room:int] -> [*]
word share-out
    let n:Node room in
        n.kids@ n.kind@ 0 0 0
        let kids ax tot cum prev in
            kids da_len for j in j kids swap da_get Node.wt@ 1 max tot+! end
            kids da_len for j in
                j kids swap da_get
                let kid:Node in
                    kid.wt@ 1 max cum+!
                    room cum * tot /
                    let to in kid ax to prev - node-ext! to prev! end
                end
            end
            kids ax room share-mins
        end
    end
end

# Gives the node's windows their places: rows share the height (each
# window's last row its status line), columns the width (a column of │
# between two).
[*, node:Node, row:int, col:int, h:int | w:int] -> [*]
word layout
    let n:Node r c h w in
        r n.row! c n.col! h n.h! w n.w!
        n.kind@ NK_WIN == if
            n.win@
            let win:Win in
                r win.row! c win.col!
                win h 1 - 1 max Win.h! win w 1 max Win.w!
            end
            ret
        end
        n.kids@
        let kids in
            n.kind@ NK_ROWS == if
                n h share-out
                r
                let at in
                    kids da_len for j in
                        j kids swap da_get
                        let kid:Node in
                            kid at c kid.h@ w layout
                            kid.h@ at+!
                        end
                    end
                end
            else
                n w kids da_len 1 - - 0 max share-out
                c
                let at in
                    kids da_len for j in
                        j kids swap da_get
                        let kid:Node in
                            kid r at h kid.w@ layout
                            kid.w@ 1 + at+!
                        end
                    end
                end
            end
        end
    end
end

# Every window given its place on the screen (all of it but the last row).
[*] -> [*]
word layout-all
    tabs? if g_root@ 1 0 g_scr@ tui_rows 2 - 1 max g_scr@ tui_cols layout ret end
    g_root@ 0 0 g_scr@ tui_rows 1 - 1 max g_scr@ tui_cols layout
end

# Rows in rows (columns in columns) given up: the node's children put in
# its place in its parent, sharing its share.
[* | node:Node] -> [*]
word node-merge
    let n:Node in
        n.kind@ NK_WIN == if ret end
        n.up@ dup 0 == if drop ret end
        let p:Node in
            p.kind@ n.kind@ != if ret end
            n.kids@ 0
            let kids tot in
                kids da_len for j in j kids swap da_get Node.wt@ 1 max tot+! end
                p.kids@ dup n da_find
                let at in
                    at da_remove 2drop
                    kids da_len for j in
                        kids j da_get
                        let kid:Node in
                            kid kid.wt@ 1 max n.wt@ * tot / 1 max Node.wt!
                            p kid.up!
                            p.kids@ at j + kid da_insert p swap Node.kids!
                        end
                    end
                end
                kids da_free n hfree
            end
        end
    end
end

# Takes the node (not the root) out of the layout: its room given to the
# next one beside it (the one before for the last), a parent left with one
# child replaced by it.
[* | node:Node] -> [*]
word node-detach
    layout-all
    let leaf:Node in
        leaf.up@
        let par:Node in
            par shares-fix
            par.kids@ dup leaf da_find
            let kids i in
                kids i da_remove 2drop
                kids i kids da_len 1 - min da_get
                dup Node.wt@ leaf.wt@ + par.kind@ NK_COLS == if 1 + end Node.wt!
            end
            par.kids@ da_len 1 == if
                par.kids@ 0 da_get
                let only in
                    only par.wt@ Node.wt!
                    par only node-replace
                    par.kids@ da_free par hfree
                    only node-merge
                end
            end
        end
        0 leaf.up!
    end
end

# 1 when the current window has room for two above one another (NK_ROWS)
# or side by side.
[* | kind:int] -> [* | bool]
word win-room?
    let kind in
        layout-all
        g_win@ Win.node@ kind node-ext
        kind NK_ROWS == if WIN_MIN_H 2 * else WIN_MIN_W 2 * 1 + end >=
    end
end

# A window on the buffer above the current one (NK_ROWS) or left of it
# (NK_COLS), made the current one, the two sharing its room: its cursor
# where the old one's is when the buffer is the same.  With no room for
# two, the buffer is shown in the current window instead.
[*, kind:int | buf:Buf] -> [*]
word win-split
    layout-all
    let kind b in
        kind win-room? not if
            b cbuf != if jump-push g_win@ b win-show end
            ret
        end
        b win-new
        let nw:Win in
            b cbuf == if
                nw.cur@ cpos tb_mark_set nw g_win@ Win.top@ Win.top!
                nw g_win@ Win.want@ Win.want! nw g_win@ Win.left@ Win.left!
            end
            g_win@ Win.node@
            let old:Node in
                old kind node-ext kind NK_COLS == if 1 - end 2 max
                NK_WIN nw node-new
                let room leaf:Node in
                    leaf room 2 / Node.wt!
                    old.up@ dup if Node.kind@ kind == else drop 0 end if
                        old.up@
                        let par:Node in
                            par shares-fix
                            par.kids@ dup old da_find leaf da_insert par swap Node.kids!
                        end
                        leaf old.up@ Node.up!
                    else
                        kind 0 node-new
                        let par:Node in
                            par old.wt@ Node.wt!
                            old par node-replace
                            par.kids@ leaf da_push old da_push par swap Node.kids!
                            par leaf.up! par old.up!
                        end
                    end
                    old room room 2 / - Node.wt!
                end
            end
            g_win nw !
        end
    end
end

# A window about to be freed: what points to it let go (the help's, a
# drag's, the other cursors', which go at the next key).
[* | win:Win] -> [*]
word win-forget
    let w in
        g_help_win@ w == if 0 g_help_win! 0 g_help_prev! end
        g_mdrag_win @ w == if 0 g_mdrag! 0 g_mdrag_win! end
        g_mc_win @ w == if -1 g_mc_win! end
    end
end

# The first window in the node.
[* | node:Node] -> [* | win:Win]
word node-first-win
    while dup Node.kind@ NK_WIN != do Node.kids@ 0 da_get end
    Node.win@
end

# Takes the window out of the layout and frees it (not the last one): its
# room given to the one next to it, which becomes the current one when it
# was.
[* | win:Win] -> [*]
word win-close
    let w:Win in
        g_wins@ da_len 2 < if ret end
        w.node@
        let leaf:Node in
            # (the window that gets the room)
            leaf.up@ Node.kids@
            let kids in
                kids leaf da_find
                dup 1 + kids da_len < if 1 + else 1 - end
                kids swap da_get node-first-win
            end
            g_win@ w == if g_win! else drop end
            leaf node-detach
            leaf.kids@ da_free leaf hfree
        end
        g_wins@ dup w da_find da_remove 2drop
        w win-forget
        w.buf@ Buf.tb@ w.cur@ tb_mark_free
        w hfree
    end
end

# The node in rows (NK_ROWS) or columns (NK_COLS) whose height (width) is
# the window's: its own node, or the columns (rows) it is in; 0 when the
# window has the whole height (width).
[*, win:Win | axis:int] -> [* | node:Node|0]
word win-axis-node
    let w:Win ax in
        w.node@
        while dup Node.up@ dup if Node.kind@ ax != else drop 0 end do Node.up@ end
        dup Node.up@ if ret end
        drop 0
    end
end

# Up to need taken from the node's share, down to its least size: the need
# left.
[*, node:Node, axis:any | need:int] -> [* | need:int]
word share-take
    let o:Node ax need in
        o.wt@ o ax node-min - need min 0 max
        let t in o o.wt@ t - Node.wt! need t - end
    end
end

# The node's height in rows (width in columns) made n, as far as its least
# size and the others' leave it: the room it takes taken from the ones
# after it first, the nearest first, then from the ones before; the room
# it gives up given to the next one (the one before, for the last).
[*, node:Node | n:int] -> [*]
word node-resize
    let c:Node n in
        c.up@ dup Node.kind@ over Node.kids@
        let p ax kids in
            p shares-fix
            kids c da_find kids da_len 0 0
            let i k others tot in
                k for j in
                    j kids swap da_get
                    dup Node.wt@ tot+!
                    dup c != if ax node-min others+! else drop end
                end
                n tot others - min c ax node-min max
                let to in
                    to c.wt@ -
                    to c.wt!
                    let d in
                        d 0 > if
                            k i 1 + - for j in j i 1 + + kids swap da_get ax d share-take d! end
                            i for j in j i 1 - swap - kids swap da_get ax d share-take d! end
                        end
                        d 0 < if
                            i k 1 - < if i 1 + else i 1 - end kids swap da_get
                            dup Node.wt@ d - Node.wt!
                        end
                    end
                end
            end
        end
    end
end

# The current window's height (NK_ROWS: its lines of text) or width made n.
[*, axis:int | n:int] -> [*]
word win-resize
    layout-all
    let ax n in
        g_win@ ax win-axis-node
        dup 0 == if drop ret end
        n ax NK_ROWS == if 1 + end node-resize
    end
end

# The current window's height (NK_ROWS) or width grown by n (shrunk, n
# below 0).
[*, axis:int | n:int] -> [*]
word win-grow
    layout-all
    let ax n in
        g_win@ ax win-axis-node
        dup 0 == if drop ret end
        dup ax node-ext n + node-resize
    end
end

# The windows under the node given the same room, as far as it goes: each
# child's share the windows it has along the node's way.
[* | node:Node] -> [*]
word node-equalize
    let n:Node in
        n.kind@ NK_WIN == if ret end
        n.kids@
        let kids in
            kids da_len for j in
                j kids swap da_get
                dup dup n.kind@ node-count Node.wt!
                node-equalize
            end
        end
    end
end

# Ctrl-W x: the current window and the next one in its rows or columns
# (the one before, for the last; the nth with a count) change places and
# sizes, the cursor staying where it was on the screen, in the other one.
# Nothing when that one is split.
[* | n:int] -> [*]
word win-exchange
    let n in
        g_win@ Win.node@ dup Node.up@
        let leaf:Node p:Node in
            p 0 == if ret end
            p.kids@ dup leaf da_find over da_len
            let kids i k in
                n if n 1 - elif i k 1 - < if i 1 + else i 1 - end
                let j in
                    j 0 < j k >= or j i == or if ret end
                    kids j da_get
                    let o:Node in
                        o.kind@ NK_WIN != if ret end
                        leaf.win@ o.win@
                        let a:Win b:Win in
                            b leaf.win! leaf b.node!
                            a o.win! o a.node!
                            g_win b !
                        end
                    end
                end
            end
        end
    end
end

# Ctrl-W r (dir 1) and R (-1): the windows in the current one's rows or
# columns moved on by one place, n times, the last one becoming the first
# (the first the last), each keeping its size; none of them may be split.
[*, dir:int | n:int] -> [*]
word win-rotate
    let dir n in
        g_win@ Win.node@ Node.up@
        let p:Node in
            p 0 == if ret end
            p.kids@
            let kids in
                kids da_len for j in
                    j kids swap da_get Node.kind@ NK_WIN != if "cannot rotate: a window beside it is split" say-err ret end
                end
                n 1 max kids da_len % for
                    dir 0 > if
                        kids da_pop 0 swap da_insert kids!
                    else
                        kids 0 da_remove da_push kids!
                    end
                end
                p kids Node.kids!
            end
        end
    end
end

# Ctrl-W K J H L: the current window moved to the top (kind NK_ROWS, first
# 1), the bottom, the far left (NK_COLS, first 1) or the far right, the
# whole width (height) its own and half the height (width).
[*, kind:int | first:int] -> [*]
word win-to-edge
    let kind first in
        g_wins@ da_len 2 < if ret end
        g_win@ Win.node@
        let leaf:Node in
            leaf node-detach
            g_root@ Node.kind@ kind == if
                g_root@ shares-fix
                0 g_root@ Node.kids@ da_len for j in j g_root@ Node.kids@ swap da_get Node.wt@ + end
                leaf swap Node.wt!
                g_root@ Node.kids@ first if 0 else dup da_len end leaf da_insert g_root@ swap Node.kids!
                leaf g_root@ Node.up!
            else
                kind 0 node-new
                let par:Node in
                    g_root@
                    let old:Node in
                        1 leaf.wt! 1 old.wt!
                        par.kids@ first if leaf da_push old da_push else old da_push leaf da_push end
                        par swap Node.kids!
                        par leaf.up! par old.up!
                        g_root par !
                    end
                end
            end
        end
        g_count @ if kind g_count @ win-resize end
    end
end

# A key after Ctrl-W that sizes or moves the windows (a count before it
# for how much): 1 when it was one.
[* | key:int] -> [* | done:int]
word ctrlw-layout
    let k in
        g_count @ 1 max
        let n in
            k 43 == if NK_ROWS n win-grow 1 ret end
            k 45 == if NK_ROWS n neg win-grow 1 ret end
            k 62 == if NK_COLS n win-grow 1 ret end
            k 60 == if NK_COLS n neg win-grow 1 ret end
            k 61 == if g_root@ node-equalize 1 ret end
            k is? [95 | 31] if NK_ROWS g_count @ dup 0 == if drop 100000 end win-resize 1 ret end
            k 124 == if NK_COLS g_count @ dup 0 == if drop 100000 end win-resize 1 ret end
            k is? [120 | 24] if g_count @ win-exchange 1 ret end
            k is? [114 | 18] if 1 n win-rotate 1 ret end
            k 82 == if -1 n win-rotate 1 ret end
            k 75 == if NK_ROWS 1 win-to-edge 1 ret end
            k 74 == if NK_ROWS 0 win-to-edge 1 ret end
            k 72 == if NK_COLS 1 win-to-edge 1 ret end
            k 76 == if NK_COLS 0 win-to-edge 1 ret end
            0
        end
    end
end
