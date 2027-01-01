# tools/lev/normal - normal mode's commands (a part of tools/lev/main.sl).

# A count before i a I A o O: where typing begins kept (kind 0 text, 1
# lines), the text typed then put count times at Esc.
[*, pos:int | kind:int] -> [*]
word ins-count-begin
    g_ins_mark @ if ctb g_ins_mark @ tb_mark_free 0 g_ins_mark! end
    count1 mc? if drop 1 end g_ins_count!
    g_ins_kind!
    g_ins_count @ 1 > if ctb swap 0 tb_mark_new g_ins_mark! else drop end
end

# Esc after a count: the text typed put count-1 more times.
[*] -> [*]
word ins-count-end
    g_ins_mark @ 0 == if 0 g_ins_count! ret end
    g_ins_mark @ tb_mark_pos
    ctb g_ins_mark @ tb_mark_free 0 g_ins_mark!
    g_ins_count @ 1 - 0 g_ins_count!
    let st k in
        cpos st < g_ins_kind @ not and if ret end
        g_ins_kind @ if
            # (o and O: the lines typed, as many times below them)
            ctb st cline lstart min line-of lstart cline lend over - tb_slice
            let ta tn in
                k for cline lend dup "\n" ins 1 + dup ta tn ins tn + cpos! end
                ta tn str_free
            end
        else
            ctb st cpos st - tb_slice
            let ta tn in
                k for cpos ta tn ins cpos tn + cpos! end
                ta tn str_free
            end
        end
    end
end

# Where i (0) a (1) I (2) A (3) begin typing.
[* | how:int] -> [* | pos:any]
word insert-pos
    let h in
        h 0 == if cpos ret end
        h 1 == if cpos next-char ret end
        h 2 == if cline first-nonblank ret end
        cline lend
    end
end

# i (0) a (1) I (2) A (3); with a count the text typed that many times.
[* | how:int] -> [*]
word c-insert
    insert-pos dup 0 ins-count-begin enter-insert
end

# The line, or for one in a closed fold the fold's last line (last 1) or
# its first (0).
[*, line:int | last:int] -> [* | line:int]
word fold-end-line
    let l last in
        cbuf l fold-closed-at
        if last if nip else drop end else 2drop l end
    end
end

# o (1) and O (0): a new line below or above, indented as this one (on a
# closed fold: below or above the fold).
[* | below:int] -> [*]
word c-open
    cline indent-of
    let b ia in_ in
        cline b fold-end-line lstart cpos!
        b if
            cline lend
            let p in
                p "\n" ins
                g_autoindent @ if p 1 + ia in_ ins end
                p 1 + 1 ins-count-begin
                p 1 + in_ g_autoindent @ * + enter-insert
                in_ ai-set
            end
        else
            cline lstart
            let p in
                p "\n" ins
                g_autoindent @ if p ia in_ ins end
                p 1 ins-count-begin
                p in_ g_autoindent @ * + enter-insert
                in_ ai-set
            end
        end
        ia in_ str_free
    end
end

# The operator on the motion (x is d and l).
[*, op:int | q:Quot] -> [*]
word c-op-motion swap start-op run-motion end

# p (1) and P (0): the register's text after or before the cursor (its
# lines below or above the cursor's).
[* | after:int] -> [*]
word c-paste
    reg-get
    let af a n l in
        n 0 == if ret end
        l 2 == if a n af paste-block ret end
        a n count1 str_repeat
        let ta tn in
            l if
                # (on a closed fold: below or above the fold)
                af if cline 1 fold-end-line 1 + else cline 0 fold-end-line end
                let tl in
                    tl nlines >= if
                        # (after the last line: a newline before it)
                        tlen
                        let e in
                            e 0 > and-if ctb e 1 - tb_byte 10 != end if
                                e "\n" ins e 1 + ta tn 1 - ins e 1 + line-of first-nonblank cpos!
                            else
                                e ta tn ins e line-of first-nonblank cpos!
                            end
                        end
                    else
                        tl lstart ta tn ins tl first-nonblank cpos!
                    end
                end
            else
                af if cpos next-char else cpos end
                let p in
                    p ta tn ins
                    p tn + 1 - p max cpos!
                    p tn + prev-char p max cpos!
                end
            end
            ta tn str_free
        end
        clamp-normal
    end
end

# u (0) and Ctrl-R (1), count times.
[* | redo:int] -> [*]
word c-undo
    let r in
        0
        count1 for
            r if ctb tb_redo else ctb tb_undo end
            dup if swap 1 + swap end
            not if break end
        end
        0 == if r if "already at newest change" else "already at oldest change" end say ret end
        cbuf Buf.last@ cpos! clamp-normal set-want
    end
end

# How long ago a time was (seconds since 1970), appended: "12 s ago".
[*, strbuf:ptr | seconds:int] -> [* | strbuf:ptr]
word ago
    realtime drop swap - 0 max
    let sb t in
        t 60 < if sb t strbuf_append_int " s ago" strbuf_append ret end
        t 3600 < if sb t 60 / strbuf_append_int " min ago" strbuf_append ret end
        t 86400 < if sb t 3600 / strbuf_append_int " h ago" strbuf_append ret end
        sb t 86400 / strbuf_append_int " days ago" strbuf_append
    end
end

# The change the text is at, as the message: its number and when.
[*] -> [*]
word say-change
    ctb tb_undo_seq
    let k in
        64 strbuf_new
        cbuf Buf.tb@ tb_group_end_keep @ 0 == if "the text as opened, " strbuf_append else
            "change #" strbuf_append k strbuf_append_int ", " strbuf_append
        end
        ctb k tb_undo_time ago strbuf_detach say-str
    end
end

# n steps back (dir -1) or on (1) in the order the changes were made, on
# whichever branch (g- g+, :earlier, :later).
[*, n:int | dir:int] -> [*]
word undo-steps
    let n d in
        0
        n for ctb d tb_undo_step if 1 + else break end end
        0 == if d 0 < if "already at oldest change" else "already at newest change" end say ret end
        cbuf Buf.last@ cpos! clamp-normal set-want say-change
    end
end

# g- (-1) and g+ (1), count times.
[* | dir:int] -> [*]
word c-undo-step count1 swap undo-steps end

# To the last change made at or before the time (seconds since 1970).
[* | seconds:int] -> [*]
word undo-at-time
    # (before the text was opened: the text as opened)
    ctb swap tb_undo_at_time 0 max
    let k in
        k ctb tb_undo_seq == if say-change ret end
        ctb k tb_undo_goto drop
        cbuf Buf.last@ cpos! clamp-normal set-want say-change
    end
end

# :earlier and :later: N steps (1 without N), or Ns, Nm, Nh, Nd: the
# text as it was that long before the change it is at (or after it).
[* | dir:int] -> [*]
word ex-earlier-later
    ex-arg
    let d a n in
        n 0 == if 1 d undo-steps ret end
        a n + 1 - u8@
        let u in
            u is? [115 | 109 | 104 | 100] if
                a n 1 - parse_int not if drop "a time: Ns, Nm, Nh or Nd" say-err ret end
                u 109 == if 60 * end u 104 == if 3600 * end u 100 == if 86400 * end
                ctb ctb tb_undo_seq tb_undo_time swap d * + undo-at-time
            else
                a n parse_int not if drop "a count, or Ns, Nm, Nh or Nd" say-err ret end
                d undo-steps
            end
        end
    end
end

# :undolist: the last change of each branch of the undo tree, oldest
# first: its number, the changes from the text as opened, when.
[*] -> [*]
word ex-undolist
    ctb tb_undo_leaves
    let ls in
        ls da_len 0 == if "no changes" say ls da_free ret end
        128 strbuf_new "number  changes  when" strbuf_append
        ls da_len 3 / for j in
            j 3 *
            let i in
                10 strbuf_append_char
                ls i da_get int>str
                let na nn in na nn strbuf_append 8 nn - 1 max for 32 strbuf_append_char end end
                ls i 1 + da_get int>str
                let na nn in na nn strbuf_append 9 nn - 1 max for 32 strbuf_append_char end end
                ls i 2 + da_get ago
            end
        end
        strbuf_detach
        let a n in a n popup a n str_free end
        ls da_free
    end
end command "undolist"

# J: count lines (two at least) joined, a space between them.
[*] -> [*]
word c-join
    count1 1 - 1 max
    for
        cline 1 + nlines >= if ret end
        cline lend cline 1 + first-nonblank
        let e nb in
            e nb e - del
            # (a space between, but before a ) or after a space, or for an empty line)
            e tlen < and-if e brk-len 0 == end e cline lstart > and if
                ctb e tb_byte 41 != ctb e 1 - tb_byte 32 != and if e " " ins end
            end
            e cpos!
        end
    end
    clamp-normal
end

# The character after r: replaces count characters.
[* | key:int] -> [*]
word c-replace-char
    let k in
        k TUI_KEY_ESC == if ret end
        cpos count1 0
        let p cnt got_ in
            p cnt for dup next-char tuck != if 1 got_+! end end
            let e in
                got_ cnt < if ret end
                k TUI_KEY_ENTER == if
                    p e p - del p cpos!
                    ins-newline ai-drop
                    ret
                end
                8 alloc
                let buf in
                    buf k utf8_encode
                    let bl in
                        buf bl cnt str_repeat
                        let ra rn in
                            ctb p e p - ra rn tb_replace
                            p rn + bl - cpos!
                            ra rn str_free
                        end
                    end
                    buf 8 free
                end
            end
        end
    end
end

# ~: the case of count characters swapped, the cursor after them.
[*] -> [*]
word c-tilde
    cpos dup count1 for next-char end
    let p e in
        p e 0 op-case
        e cpos! clamp-normal
    end
end

# Ctrl-E (1) and Ctrl-Y (0): the window's text count lines up or down,
# the cursor kept in it.
[* | down:int] -> [*]
word c-scroll-lines
    scroll-to-cursor
    let d in
        g_win @ Win.top@
        count1 for
            d if
                cbuf over disp-next dup nlines < if nip else drop end
            else
                cbuf swap 1 disp-back
            end
        end
        g_win @ swap Win.top!
        # (the cursor on a line still shown)
        cline g_win @ Win.top@ < if g_win @ Win.top@ first-nonblank cpos! ret end
        cbuf g_win @ Win.top@ cline disp-rows g_win @ Win.h@ > if
            g_win @ Win.top@ g_win @ Win.h@ 1 - for cbuf swap disp-next end
            nlines 1 - min first-nonblank cpos!
        end
    end
end

# Ctrl-D (0) Ctrl-U (1) Ctrl-F (2) Ctrl-B (3): half a window or a window,
# the cursor moving as much.
[* | how:int] -> [*]
word c-scroll
    let h in
        g_win @ Win.h@
        h 2 < if 2 / 1 max end
        h is? [1 | 3] if neg end
        let k in
            g_win @ g_win @ Win.top@ k + nlines 1 - min 0 max Win.top!
            cline k + 0 max nlines 1 - min first-nonblank cpos!
        end
    end
end

# zz (0) zt (1) zb (2): the cursor's line in the middle, at the top, at
# the bottom.
[* | how:int] -> [*]
word c-z
    let h in
        cline
        h 0 == if g_win @ Win.h@ 2 / - end
        h 2 == if g_win @ Win.h@ 1 - - end
        0 max g_win @ swap Win.top!
    end
end

# v and V: visual mode, or out of it, or the other kind.
[* | mode:int] -> [*]
word c-visual
    let m in
        g_mode @ m == if visual-end clamp-normal ret end
        g_mode @ M_NORMAL == if ctb cpos 0 tb_mark_new g_vanchor! end
        g_mode m !
    end
end

# Out of visual mode.
[*] -> [*]
word visual-end
    # (the selection kept: '< and '>, gv)
    g_vanchor @ visual? and if
        cbuf Buf.marks@
        let m in
            m 208 + @ if ctb m 208 + @ tb_mark_free end
            m 216 + @ if ctb m 216 + @ tb_mark_free end
            m 208 + ctb g_vanchor @ tb_mark_pos 0 tb_mark_new !
            m 216 + ctb cpos 0 tb_mark_new !
            cbuf g_mode @ Buf.vmode!
        end
    end
    g_vanchor @ if ctb g_vanchor @ tb_mark_free 0 g_vanchor! end
    visual? if g_mode M_NORMAL ! end
end

# gv: the last selection again.
[*] -> [*]
word c-gv
    cbuf Buf.marks@
    let m in
        m 208 + @ 0 == if "no selection yet" say-err ret end
        visual? if visual-end end
        ctb m 208 + @ tb_mark_pos 0 tb_mark_new g_vanchor!
        m 216 + @ tb_mark_pos cpos! set-want
        g_mode cbuf Buf.vmode@ !
    end
end

# An operator on the selection.
[* | op:int] -> [*]
word v-op
    dup 122 == g_mode @ M_VBLOCK == and if
        drop g_vanchor @ tb_mark_pos line-of cline visual-end fold-create ret
    end
    dup CM_OP == g_mode @ M_VBLOCK == and if
        drop g_vanchor @ tb_mark_pos line-of cline visual-end 2dup min -rot max cm-op ret
    end
    g_mode @ M_VBLOCK == if blk-op ret end
    g_mode @ M_VLINE == if MK_LINE else MK_INCL end
    g_vanchor @ tb_mark_pos cpos
    let op kind a b in
        # (an empty line at its end is taken with its newline)
        kind MK_INCL == and-if a b max line-of let l in l lstart l lend == l 1 + nlines < and end end if
            a b min a b max 1 + b! a! MK_EXCL kind!
        end
        visual-end
        g_op op !
        a b kind apply-op
    end
end

# The column of the character at pos.
[* | pos:int] -> [* | col:int]
word pos-col
    dup line-of dup ltext rot lstart
    let p a n ls in a n p ls - off-col a n str_free end
end

# The column after the character at pos (one past its start on an empty
# line or at the line's end).
[* | pos:int] -> [* | col:int]
word pos-col-end
    dup pos-col swap dup next-char
    2dup == if 2drop 1 + else nip pos-col nip end
end

# Visual block's lines (first, last) and columns (from, to: not included;
# a large number when $ took it to each line's end).
[*] -> [*, line1:any, line2:any, col1:any | col2:any]
word blk-rect
    g_vanchor @ tb_mark_pos cpos
    let a b in
        a line-of b line-of 2dup min -rot max
        a pos-col b pos-col min
        g_win @ Win.want@ 0 < if 1 40 shl else a pos-col-end b pos-col-end max end
    end
end

# The line's characters between the columns: their positions (the same
# one twice when the line is too short).
[*, line:int, col1:int | col2:int] -> [*, start:any | end:any]
word blk-span
    let l c1 c2 in
        l ltext l lstart
        let a n ls in
            a n c1 col-off ls +
            c2 1 40 shl >= if n else a n c2 col-off end ls +
            a n str_free
        end
    end
end

# The block's text: its lines' parts, a newline after each but the last
# (a new string).
[*] -> [*, addr:ptr | len:int]
word blk-text
    blk-rect
    let l1 l2 c1 c2 in
        64 strbuf_new
        l2 l1 - 1 + for j in
            j l1 +
            let l in
                l l1 > if 10 strbuf_append_char end
                l c1 c2 blk-span over - slice
                let ta tn in ta tn strbuf_append ta tn str_free end
            end
        end
        strbuf_detach
    end
end

# The block's text into the register, as a block.
[*] -> [*]
word blk-yank blk-text let ta tn in ta tn 2 reg-set ta tn str_free end end

# The block's text deleted from each of its lines (into the register,
# as a block), the cursor at its top left.
[*] -> [*]
word blk-delete
    blk-yank
    blk-rect
    let l1 l2 c1 c2 in
        l2 l1 - 1 + for
            l1 r@ 1 - + c1 c2 blk-span over - del
        end
        l1 c1 goto-col cpos!
    end
end

# The position at the column on the line; a line too short for it padded
# with spaces up to it (pad 1), or -1 (pad 0).
[*, line:int, col:int | pad:int] -> [* | pos:any]
word col-pos-pad
    let l c pad in
        l ltext l lstart
        let a n ls in
            a n n off-col
            let w in
                a n str_free
                w c >= if l ltext 2dup c col-off ls + -rot str_free ret end
                pad not if -1 ret end
                " " c w - str_repeat
                let pa pn in ls n + pa pn ins pa pn str_free end
                ls n + c w - +
            end
        end
    end
end

# Insert mode at pos, for an insert on many lines: what is typed there
# goes on lines line1 to line2 too, at the column (-1: each line's end)
# when Esc ends it.
[*, line1:any, line2:any, col:int, pad:int | pos:int] -> [*]
word bi-start
    let l1 l2 c pad p in
        1 g_bi! g_bi_l1 l1 ! g_bi_l2 l2 ! g_bi_col c ! g_bi_pad pad ! 0 g_bi_first!
        ctb p 0 tb_mark_new g_bi_start!
        p enter-insert
    end
end

# Esc after an insert on many lines: the text typed on the first line
# (none when it went past it) on the others too.
[*] -> [*]
word bi-finish
    0 g_bi!
    g_bi_start @ tb_mark_pos
    let st in
        ctb g_bi_start @ tb_mark_free
        cpos st < st line-of cline != or if ret end
        st cpos st - slice
        let ta tn in
            tn 0 > if
                g_bi_l2 @ g_bi_l1 @ - for
                    g_bi_l1 @ r@ +
                    let l in
                        g_bi_first @ if l first-nonblank else
                            g_bi_col @ 0 < if l lend else l g_bi_col @ g_bi_pad @ col-pos-pad end
                        end
                        dup 0 >= if ta tn ins else drop end
                    end
                end
            end
            ta tn str_free
        end
    end
end

# An operator on visual block's selection: d y c ~ U u on each line's
# part, > and < on its lines.
[* | op:int] -> [*]
word blk-op
    let op in
        blk-rect
        let l1 l2 c1 c2 in
            op 100 == if blk-delete visual-end clamp-normal ret end
            op 121 == if blk-yank visual-end l1 c1 goto-col cpos! ret end
            op 99 == if
                blk-delete visual-end
                l1 l2 c1 0 l1 c1 1 col-pos-pad bi-start
                ret
            end
            op is? [62 | 60] if
                visual-end l1 l2 op 62 == if 1 else -1 end shift-lines l1 first-nonblank cpos! ret
            end
            op is? [126 | 85 | 117] if
                op 126 == if 0 elif op 85 == if 1 else 2 end
                let how in
                    l2 l1 - 1 + for j in j l1 + c1 c2 blk-span how op-case end
                end
                visual-end l1 c1 goto-col cpos!
            end
        end
    end
end

# I (0) and A (1) in visual mode: an insert on each of the selection's
# lines, before the block (I) or after it (A, at each line's end after
# $); for lines and characters at each line's first non-blank (I) or its
# end (A).
[* | append:int] -> [*]
word v-insert
    let ap in
        g_mode @ M_VBLOCK == if
            blk-rect
            let l1 l2 c1 c2 in
                visual-end
                ap if
                    c2 1 40 shl >= if
                        l1 l2 -1 0 l1 lend bi-start
                    else
                        l1 l2 c2 1 l1 c2 1 col-pos-pad bi-start
                    end
                else
                    l1 l2 c1 0 l1 c1 1 col-pos-pad bi-start
                end
            end
            ret
        end
        g_vanchor @ tb_mark_pos line-of cline 2dup min -rot max
        let l1 l2 in
            visual-end
            ap if
                l1 l2 -1 0 l1 lend bi-start
            else
                # (each line's own first non-blank)
                l1 l2 0 0 l1 first-nonblank bi-start
                1 g_bi_first!
            end
        end
    end
end

# The lines the selection is on (visual mode).
[*] -> [*, first:any | last:any]
word sel-lines g_vanchor @ tb_mark_pos line-of cline 2dup min -rot max end

# The selection's part of the line (not its newline): visual block's
# columns, or the characters or lines selected.
[* | line:int] -> [*, start:any | end:any]
word sel-span
    let l in
        g_mode @ M_VBLOCK == if blk-rect let l1 l2 c1 c2 in l c1 c2 blk-span end ret end
        sel-range
        let ss se in ss l lstart max se l lend min over max end
    end
end

# r{c} in visual mode: each character selected replaced (newlines kept).
[* | key:int] -> [*]
word v-replace-char
    let k in
        k is? [TUI_KEY_ESC | TUI_KEY_ENTER] if visual-end clamp-normal ret end
        sel-lines
        8 alloc
        let l1 l2 buf in
            buf k utf8_encode
            let bl in
                l2 l1 - 1 + for j in
                    j l1 + sel-span
                    let ps pe in
                        ps pe ps - slice
                        let ta tn in
                            0 0
                            let cnt p in
                                while p tn < do ta tn p g-next p! 1 cnt+! end
                                buf bl cnt str_repeat
                                let ra rn in ctb ps pe ps - ra rn tb_replace ra rn str_free end
                            end
                            ta tn str_free
                        end
                    end
                end
            end
            buf 8 free
            l1 sel-span drop
            visual-end cpos! clamp-normal
        end
    end
end

# O in visual block mode: the cursor to the other end of its line of the
# block (the anchor to the cursor's column).
[*] -> [*]
word blk-other-col
    g_mode @ M_VBLOCK != if v-other ret end
    g_vanchor @ tb_mark_pos
    let a in
        a line-of cur-col goto-col
        cline a pos-col goto-col
        let na nc in g_vanchor @ na tb_mark_set nc cpos! set-want end
    end
end

# p in visual block mode: the block replaced by the register (which gets
# the block).
[*] -> [*]
word blk-paste
    reg-get
    let a n l in
        a n str_copy l
        let ca cn cl in
            blk-delete visual-end
            g_regs @ 0 da_get strbuf_str str_copy g_reglines @ 0 da_get
            let da dn dl in
                ca cn cl reg-set
                0 c-paste
                da dn dl reg-set
                da dn str_free
            end
            ca cn str_free
        end
    end
end

# A block's text (lines between newlines) pasted at the cursor's column
# (after the cursor's character: after 1), a part on each line from the
# cursor's, lines added at the end and lines too short padded.
[*, addr:ptr, len:int | after:int] -> [*]
word paste-block
    let a n af in
        cline af if cpos pos-col-end else cur-col end
        a n 10 split_char
        let l0 c parts in
            parts strlist_len for i in
                l0 i + nlines >= if tlen "\n" ins end
                l0 i + c 1 col-pos-pad
                parts i strlist_get ins
            end
            parts strlist_free
            l0 c goto-col cpos!
        end
    end
end

# o in visual mode: the cursor to the selection's other end.
[*] -> [*]
word v-other
    g_vanchor @ tb_mark_pos cpos
    let a b in g_vanchor @ b tb_mark_set a cpos! set-want end
end

# p in visual mode: the selection replaced by the register (which gets the
# text replaced).
[*] -> [*]
word v-paste
    g_mode @ M_VBLOCK == if blk-paste ret end
    reg-get
    let a n l in
        # (characters over lines: put as a line of their own)
        g_mode @ M_VLINE == l 0 == and if
            n 2 + strbuf_new a n strbuf_append
            n 0 > if a n + 1 - u8@ 10 != else 1 end if 10 strbuf_append_char end
            strbuf_detach 1
        else
            a n str_copy l
        end
        sel-range
        let ca cn cl ss se in
            # (pasted after the cursor when the selection reached the line's
            # end, or for lines the text's end)
            g_mode @ M_VLINE == if se tlen >= else se se prev-char line-of lend >= end
            let atend in
                100 v-op
                g_regs @ 0 da_get strbuf_str str_copy g_reglines @ 0 da_get
                let da dn dl in
                    ca cn cl reg-set
                    cl g_mode @ M_NORMAL == and cl not or if atend c-paste end
                    da dn dl reg-set
                    da dn str_free
                end
            end
            ca cn str_free
        end
    end
end

# Whether the key is a count's digit (0 only after another).
[* | key:int] -> [* | bool]
word count-key? is? [48..57] end

# The last change's keys with the count in place of theirs (a new
# dyn_arr): the digits before the command, after a register ("x), and
# after an operator (d c y < > =) taken out, the count put first.
[*, keys:ptr | count:int] -> [* | keys:ptr]
word dot-keys
    let ks n in
        16 da_new 0 0
        let out i op in
            n int>str
            let ca cn in cn for j in j ca swap + u8@ &out swap push end end
            begin
                i ks da_len >= if break end
                ks i da_get
                let k in
                    k count-key? i 0 == op or k 48 != and and if
                        1 i+! continue
                    end
                    k 34 == if
                        &out k push
                        i 1 + ks da_len < if &out ks i 1 + da_get push end
                        2 i+! continue
                    end
                    &out k push
                    1 i+!
                    # (digits right after the first key, an operator: its count)
                    k is? [100 | 99 | 121 | 60 | 62 | 61] op!
                    op not if
                        # (the rest as it is)
                        while i ks da_len < do &out ks i da_get push 1 i+! end
                    end
                    op if
                        while i ks da_len < and-if ks i da_get count-key? end do 1 i+! end
                        while i ks da_len < do &out ks i da_get push 1 i+! end
                    end
                end
            again
            out
        end
    end
end

# .: the last change's keys again; a count given replaces the change's.
[*] -> [*]
word c-dot
    g_indot @ if ret end
    1 g_isdot!
    g_dot @ da_len 0 == if ret end
    g_count @ 0 g_count!
    let n in
        n if g_dot @ n dot-keys else g_dot @ da_clone end
    end
    let keys in
        1 g_replay+! 1 g_indot!
        # (at the main cursor: the others run the . again)
        keys da_len for j in j keys swap da_get handle-one end
        -1 g_replay+! 0 g_indot!
        keys da_free
    end
end

# The register after q: records the keys into it.
[* | key:int] -> [*]
word macro-char
    reg-index
    dup 1 < over 26 > or if drop reset-op ret end
    g_macro!
    g_macro_keys @ da_clear drop
end

# q: the recording ends, or one starts (with the register next).
[*] -> [*]
word c-q
    g_macro @ if
        # (the q that ends it is not part of it)
        g_macro_keys @ dup da_len 0 > if da_pop drop end drop
        g_macros @ g_macro @ da_get da_clear g_macro_keys @ da_data g_macro_keys @ da_len da_extend g_macros @ g_macro @ rot da_set_at
        0 g_macro!
        ret
    end
    g_charq &macro-char !
end

# The register after @ (@ again: the last one played): its keys, count
# times.
[* | key:any] -> [*]
word play-char
    # (@: the last command line; @@ after it again)
    dup 64 == g_last_macro @ 99 == and if drop 58 end
    dup 58 == if drop 99 g_last_macro! ex-repeat ret end
    dup 64 == if drop g_last_macro @ else reg-index end
    dup 1 < over 26 > or if drop "no such macro" say-err ret end
    dup g_last_macro!
    g_macros @ swap da_get da_clone
    count1 0 g_count!
    # (one inside another: as deep as 100; an error, or a motion that
    # could not move, stops them all)
    g_play_depth @ 100 >= if drop da_free "macros nested too deep" say-err ret end
    let keys k in
        1 g_play_depth+! 0 g_failed!
        k for
            keys da_len for j in j g_failed @ if drop else keys swap da_get handle end end
        end
        -1 g_play_depth+!
        keys da_free
    end
end

# The letter after m: the mark at the cursor.
[* | key:int] -> [*]
word mark-set-char
    dup 97 < over 122 > or if drop ret end
    cpos mark-set-at
end

# Mark a-z at the position.
[*, char:int | pos:int] -> [*]
word mark-set-at
    swap 97 - 8 * cbuf Buf.marks@ +
    dup @ if dup @ ctb swap tb_mark_free end
    ctb rot 0 tb_mark_new !
end

# The register after ": the next command uses it (A-Z: appended to).
[* | key:int] -> [*]
word reg-char
    dup is? [65..90] g_regapp!
    reg-index dup 0 < if drop reset-op ret end
    g_regsel!
end

# :.
[*] -> [*]
word c-cmdline
    58 g_cmdkind! g_cmd @ "" tui_input_set g_mode @ g_charq_arg! g_mode M_CMD !
    g_hist @ strlist_len g_hist_at!
end

# The window with the cell (its text or its status line), 0 for none.
[*, row:int | col:int] -> [* | win:Win|0]
word win-at
    let r c in
        g_wins @ da_len for j in
            j g_wins @ swap da_get
            let w:Win in
                r w.row@ >= r w.row@ w.h@ + <= and
                c w.col@ >= and c w.col@ w.w@ + < and if w ret end
            end
        end
        0
    end
end

# Ctrl-W s and v: the window split, the buffer in both (refused when there
# is no room for two).
[* | kind:int] -> [*]
word user-split
    dup win-room? not if drop "not enough room" say-err ret end
    cbuf win-split
end

# The key after Ctrl-W.
[* | key:int] -> [*]
word ctrlw-char
    # (the windows' places as they are now: keys typed ahead come before a draw)
    layout-all
    let k in
        g_win @ dup Win.row@ over Win.col@ rot Win.h@
        let r c h in
            # (a count typed after Ctrl-W)
            k is? [49..57] k 48 == g_count @ 0 > and or if
                g_count g_count @ 10 * k 48 - + 99999999 min ! 1 g_ctrlw! ret
            end
            k ctrlw-layout if ret end
            k is? [115 | 19 | 83] if NK_ROWS user-split ret end
            k is? [118 | 22] if NK_COLS user-split ret end
            k is? [119 | 23] if
                g_wins @ g_win @ da_find 1 + g_wins @ da_len % g_wins @ swap da_get g_win! ret
            end
            k is? [99 | 113] if
                cmd-close ret
            end
            k 111 == if
                cmd-only
                ret
            end
            0 0
            let dr dc_ in
                k is? [104 | TUI_KEY_LEFT] if 0 dr! -2 dc_! end
                k is? [108 | TUI_KEY_RIGHT] if 0 dr! g_win @ Win.w@ 1 + dc_! end
                k is? [106 | TUI_KEY_DOWN] if h 1 + dr! 0 dc_! end
                k is? [107 | TUI_KEY_UP] if -2 dr! 0 dc_! end
                dr dc_ or if
                    r dr + c dc_ + win-at dup if g_win! else drop end
                end
            end
        end
    end
end
