# tools/lev/cursors - more than one cursor (a part of tools/lev/main.sl).

# Whether there are cursors besides the main one.
[*] -> [* | bool]
word mc? g_mc @ da_len 0 > end

[* | rec:Mc] -> [*]
word mc-rec-free
    let c:Mc in
        g_mc_buf @ Buf.tb@ c.pos@ tb_mark_free
        c.anchor@ if g_mc_buf @ Buf.tb@ c.anchor@ tb_mark_free end
        c.reg@ if c.reg@ strbuf_free end
        c hfree
    end
end

# The last of the other cursors gone: their group closed (in insert mode
# the insert goes on as a change of its own).
[*] -> [*]
word mc-gone
    0 g_mc_buf! 0 g_mc_win!
    g_mc_grp @ if
        g_mc_grp @ tb_group_end 0 g_mc_grp!
        g_mode @ M_INSERT == g_replay @ 0 == and g_mc_play @ 0 == and if ctb dup tb_group_begin g_group_tb! end
    end
end

# The other cursors gone (the main one stays).
[*] -> [*]
word mc-clear
    g_mc @ da_len for j in j g_mc @ swap da_get mc-rec-free end
    g_mc @ da_clear drop
    mc-gone
    1 g_mc_gen+!
end

# The other cursors gone when the window or its buffer is not theirs.
[*] -> [*]
word mc-check
    mc? not if ret end
    g_win @ g_mc_win @ != cbuf g_mc_buf @ != or if mc-clear end
end

# The main cursor kept as one of the others (its selection's other end
# with it: visual mode gets another for the main one when it needs one).
[*] -> [*]
word mc-push
    mc? not if g_win @ g_mc_win! g_mc_buf cbuf ! end
    Mc.size halloc
    let c:Mc in
        c ctb cpos 0 tb_mark_new Mc.pos!
        c g_vanchor @ Mc.anchor! 0 g_vanchor!
        c g_win @ Win.want@ Mc.want!
        0 c.reg! 0 c.regl!
        g_mc @ c da_push g_mc!
    end
end

# The last of the other cursors made the main one (the main one gone).
[*] -> [*]
word mc-pop
    mc? not if ret end
    g_mc @ da_pop nip
    let c:Mc in
        c.pos@ tb_mark_pos cpos!
        g_vanchor @ if ctb g_vanchor @ tb_mark_free end
        g_vanchor c.anchor@ !
        g_vanchor @ 0 == visual? and if g_mode M_NORMAL ! end
        g_win @ c.want@ Win.want!
        0 c.anchor! c mc-rec-free
    end
    mc? not if mc-gone end
end

# Cursors at the same place made one (the main one kept).
[*] -> [*]
word mc-merge
    mc? not if ret end
    g_mc @ da_len
    let i in
        while i 0 > do
            -1 i+!
            g_mc @ i da_get Mc.pos@ tb_mark_pos
            let p in
                p cpos ==
                i for j in j g_mc @ swap da_get Mc.pos@ tb_mark_pos p == or end
                if g_mc @ i da_get mc-rec-free g_mc @ i da_remove 2drop end
            end
        end
    end
    mc? not if mc-gone end
end


# Whether the command's keys are one the main cursor alone runs: a :
# command, a search typed (/ ?), undo and redo, macros, marks, folds,
# windows and tab pages, the help, K, gd, gr, the jumps.
[* | keys:ptr] -> [* | bool]
word mc-global?
    let ks in
        0
        let i in
            # (past a count, a register, a count)
            ks &i mc-skip-count
            i ks da_len < and-if ks i da_get 34 == end if 2 i+! end
            ks &i mc-skip-count
            i ks da_len >= if 0 ret end
            ks i da_get
            let k in
                k is? [58 | 47 | 63 | 117 | 18] if 1 ret end
                k is? [113 | 64 | 23 | 122 | 90] if 1 ret end
                k is? [109 | 75 | 15 | 9 | TUI_KEY_F1] if 1 ret end
                k 103 == i 1 + ks da_len < and if
                    ks i 1 + da_get
                    let k2 in
                        k2 is? [45 | 43 | 116 | 84 | 100 | 114]
                    end
                    ret
                end
                0
            end
        end
    end
end

# The index in the variable moved past the count's digits there.
[*, keys:ptr | var:ptr] -> [*]
word mc-skip-count
    let ks v in
        while v @ ks da_len < and-if
            ks v @ da_get dup is? [49..57] swap 48 == v @ 0 > and or
        end do v v @ 1 + ! end
    end
end


# At another cursor: the word being typed there made the one the main
# cursor's completion chose.
[*] -> [*]
word mc-cmp-apply
    cmp-prefix-start
    let st in
        ctb st cpos st - g_mc_word @ strbuf_str tb_replace
        st g_mc_word @ strbuf_len + cpos!
    end
end

# The main cursor's word (where its completion started to the cursor) the
# others' too.
[*] -> [*]
word mc-cmp-take
    g_mc_word @ strbuf_reset g_cmp_start @ cpos g_cmp_start @ - slice
    let a n in a n strbuf_append drop a n str_free end
    0 M_INSERT mc-replay
end

# Insert mode's completion with other cursors: Ctrl-N, Ctrl-P at the main
# cursor alone; the word chosen (Ctrl-Y, or another key typed) at the
# others too; 0 when the key still has to go to each.
[* | key:int] -> [* | done:int]
word mc-cmp-key
    let k in
        g_cmp @ 0 == k is? [14 | 16] or if k handle-one 1 ret end
        k is? [25 | 5] if k handle-one mc-cmp-take 1 ret end
        mc-cmp-take 0
    end
end

# The command's keys run again at each of the other cursors, in the mode
# it started in, each with its own place, selection, column and unnamed
# register; the main cursor's put back after.
[*, keys:ptr | mode:int] -> [*]
word mc-replay
    let ks m0 in
        ctb cpos 0 tb_mark_new g_vanchor @ g_win @ Win.want@ g_mode @
        g_regs @ 0 da_get strbuf_str str_copy g_reglines @ 0 da_get
        # (what the repeat of the main cursor's command keeps: as it was)
        g_rec @ da_clone g_incmd @ g_isdot @ g_changes_at @
        # (and what it ran in: a replay that leaves it, or that lets the
        # cursors go (a help link followed), stops there)
        ctb cbuf g_win @ g_mc_gen @ 0
        let mp ma mw mm ra rn rl rk ic id ca tb0 b0 w0 gen0 stop_ in
            1 g_mc_play! 1 g_replay+!
            g_mc @ da_len for j in
                j stop_ if drop continue end
                g_mc @ swap da_get
                let c:Mc in
                    c.pos@ tb_mark_pos cpos!
                    g_vanchor c.anchor@ !
                    g_win @ c.want@ Win.want!
                    g_mode m0 !
                    # (visual mode without a selection here: one of its character)
                    g_vanchor @ 0 == visual? and if ctb cpos 0 tb_mark_new g_vanchor! end
                    c.reg@ if
                        g_regs @ 0 da_get strbuf_reset c.reg@ strbuf_str strbuf_append drop
                        g_reglines @ 0 c.regl@ da_set_at
                    end
                    reset-op
                    ks if ks da_len for k in k ks swap da_get handle-one end else mc-cmp-apply end
                    reset-op
                    g_mc_gen @ gen0 != if 1 stop_! continue end
                    ctb tb0 != g_win @ w0 != or if mc-clear 1 stop_! continue end
                    c.pos@ cpos tb_mark_set
                    c g_vanchor @ Mc.anchor!
                    c g_win @ Win.want@ Mc.want!
                    c.reg@ 0 == if c 32 strbuf_new Mc.reg! end
                    c.reg@ strbuf_reset g_regs @ 0 da_get strbuf_str strbuf_append drop
                    c g_reglines @ 0 da_get Mc.regl!
                    g_regs @ 0 da_get strbuf_reset ra rn strbuf_append drop
                    g_reglines @ 0 rl da_set_at
                end
            end
            0 g_mc_play! -1 g_replay+!
            g_rec @ da_free g_rec rk ! g_incmd ic ! g_isdot id ! g_changes_at ca !
            g_regs @ 0 da_get strbuf_reset ra rn strbuf_append drop
            g_reglines @ 0 rl da_set_at
            # (the main cursor's place and selection again, when their text is)
            b0 Buf.tb@ tb0 == g_win @ w0 == and if
                mp tb_mark_pos cpos! tb0 mp tb_mark_free
                g_vanchor ma ! g_win @ mw Win.want! g_mode mm !
            else
                b0 Buf.tb@ tb0 == if tb0 mp tb_mark_free end
                0 g_vanchor! visual? if g_mode M_NORMAL ! end
            end
            # (a cursor's selection without its visual mode: let go)
            visual? not if
                g_mc @ da_len for j in
                    j g_mc @ swap da_get
                    let c:Mc in c.anchor@ if ctb c.anchor@ tb_mark_free 0 c.anchor! end end
                end
            end
            ra rn str_free
        end
    end
end

# One undo group for a command at every cursor.
[*] -> [*]
word mc-group-begin
    g_mc_grp @ if ret end
    ctb dup tb_group_begin g_mc_grp!
end

[*] -> [*]
word mc-group-end
    g_mc_grp @ 0 == if ret end
    g_mc_grp @ tb_group_end 0 g_mc_grp!
end

# A key while there are other cursors: the main cursor gets it; once the
# command is complete (or has gone into insert mode; in insert mode each
# key) it runs at the others too.  Esc in normal mode with nothing typed
# lets them go.
[* | key:int] -> [*]
word mc-handle
    let k in
        mc-check
        mc? not if k handle-one ret end
        # (a plain click: one cursor again, there; the wheel keeps them)
        k TUI_KEY_CLICK == if mc-clear end
        k mouse-key? g_pick @ or g_hf @ or if k handle-one ret end
        k TUI_KEY_ESC == g_mode @ M_NORMAL == and idle? and if
            mc-clear "one cursor again" say ret
        end
        g_mode @ M_INSERT == if
            mc-group-begin
            g_cmp @ k is? [14 | 16] or if k mc-cmp-key if ret end end
            g_mc_keys @ da_clear drop g_mc_keys @ k da_push g_mc_keys!
            k handle-one
            g_mc_keys @ M_INSERT mc-replay
            g_mode @ M_INSERT != if mc-group-end end
            mc-merge
            ret
        end
        idle? g_mode @ M_CMD != and
        if
            g_mc_keys @ da_clear drop g_mode @ g_mc_mode0! 0 g_mc_skip!
            mc-group-begin
        end
        g_mc_keys @ k da_push g_mc_keys!
        k handle-one
        mc-check
        idle? g_mode @ M_CMD != and g_mode @ M_INSERT == or if
            g_mc_skip @ not mc? and if
                g_mc_keys @ mc-global? not if g_mc_keys @ g_mc_mode0 @ mc-replay end
            end
            g_mode @ M_INSERT != if mc-group-end end
            g_mc_keys @ da_clear drop
            mc-merge
        end
    end
end

# The word at the cursor (in an L2 file a name: what is not a space; else
# letters, digits, _): where it starts and ends (not included).
[*] -> [*, start:int, end:int | found:int]
word mc-word-bounds
    cline lstart cline lend cpos
    let ls le p in
        p le < and-if cbuf ctb p tb_byte name-byte-in? end not if 0 0 0 ret end
        p p
        let s e in
            while s ls > and-if cbuf ctb s 1 - tb_byte name-byte-in? end do -1 s+! end
            while e le < and-if cbuf ctb e tb_byte name-byte-in? end do 1 e+! end
            s e 1
        end
    end
end

# Whether the text between is a whole word (no word byte just before or
# after it).
[*, start:int | end:int] -> [* | bool]
word mc-whole?
    let s e in
        s 0 > and-if cbuf ctb s 1 - tb_byte name-byte-in? end if 0 ret end
        e tlen < and-if cbuf ctb e tb_byte name-byte-in? end if 0 ret end
        1
    end
end

# Whether a cursor (the main one, or another) or a selection starts there.
[* | pos:int] -> [* | bool]
word mc-taken?
    let p in
        cpos p == g_vanchor @ if g_vanchor @ tb_mark_pos p == or end if 1 ret end
        g_mc @ da_len for j in
            j g_mc @ swap da_get
            let c:Mc in
                c.pos@ tb_mark_pos p ==
                c.anchor@ if c.anchor@ tb_mark_pos p == or end
                if 1 ret end
            end
        end
        0
    end
end

# The next place after from (round the end) where the cursors' text is
# (a whole word when it came from a word), not one a cursor is at; -1 for
# none.
[* | from:int] -> [* | pos:int]
word mc-find
    let from in
        g_mc_pat @ strbuf_len 0 == if -1 ret end
        g_mc_pat @ strbuf_str
        let pa pn in
            2 for round in
                round 0 == if from else 0 end
                let at in
                    begin
                        at tlen > if break end
                        ctb at pa pn tb_find
                        let s in
                            s 0 < if break end
                            round 1 == s from >= and if break end
                            g_mc_whole @ if s s pn + mc-whole? else 1 end s mc-taken? not and if s ret end
                            s 1 + at!
                        end
                    again
                end
            end
            -1
        end
    end
end

# The main cursor on the cursors' text at start, selected (visual mode).
[* | start:int] -> [*]
word mc-select
    let s in
        g_vanchor @ if ctb g_vanchor @ tb_mark_free end
        ctb s 0 tb_mark_new g_vanchor!
        g_mode M_VISUAL !
        s g_mc_pat @ strbuf_len + prev-char s max cpos! set-want
    end
end


[*] -> [*]
word mc-status
    g_mc @ da_len 1 + int>str " cursors (Ctrl-N the next, Ctrl-X skip it, Ctrl-P back; Esc, Esc: one again)" str_cat say-str
end

# Ctrl-N: in normal mode the word at the cursor selected (the first
# time), then each time another cursor on the next place with that text,
# selected too; in visual mode the selection's text the one looked for.
# In V or Ctrl-V's visual modes: a cursor on each of its lines.
[*] -> [*]
word c-mc-next
    1 g_mc_skip!
    mc-check
    g_mode @ M_VLINE == g_mode @ M_VBLOCK == or if mc-lines ret end
    g_mode @ M_VISUAL == if
        sel-range
        let s e in
            s e s - slice
            let ta tn in
                ta tn g_mc_pat @ strbuf_str streq not if
                    g_mc_pat @ strbuf_reset ta tn strbuf_append drop 0 g_mc_whole!
                end
                ta tn str_free
            end
            e mc-find
            let p in
                p 0 < if "no more places with it" say-err ret end
                mc-push p mc-select mc-status
            end
        end
        ret
    end
    mc? not if
        mc-word-bounds not if 2drop "no word at the cursor" say-err ret end
        let s e in
            s e s - slice let xa xn in g_mc_pat @ strbuf_reset xa xn strbuf_append drop xa xn str_free end
            1 g_mc_whole!
            s mc-select
            "1 cursor (Ctrl-N: one on the next place with it)" say
        end
        ret
    end
    cpos 1 + mc-find
    let p in
        p 0 < if "no more places with it" say-err ret end
        mc-push p cpos! set-want mc-status
    end
end

# Ctrl-X with other cursors: the main one to the next place instead (this
# one let go).
[*] -> [*]
word c-mc-skip
    1 g_mc_skip!
    g_mode @ M_VISUAL == if sel-range nip else cpos 1 + end mc-find
    let p in
        p 0 < if "no more places with it" say-err ret end
        g_mode @ M_VISUAL == if p mc-select else p cpos! set-want end
        mc-status
    end
end

# Ctrl-P with other cursors: the main one let go, the one before it the
# main one.
[*] -> [*]
word c-mc-back
    1 g_mc_skip!
    mc-pop
    mc? if mc-status else "one cursor again" say end
end

# Visual mode by lines or a block: a cursor on each of its lines (at the
# block's left column, or the cursor's), the main one on the cursor's
# line; visual mode ends.
[*] -> [*]
word mc-lines
    g_vanchor @ tb_mark_pos line-of cline
    g_mode @ M_VBLOCK == if blk-rect drop nip nip else g_win @ Win.want@ end
    let l1 l2 col in
        cline
        visual-end
        let lm in
            l1 l2 max 1 + l1 l2 min - for j in
                j l1 l2 min +
                let l in
                    l lm != if l col goto-col cpos! mc-push end
                end
            end
            lm col goto-col cpos!
        end
        g_win @ col Win.want!
    end
    mc-status
end

# Ctrl-Down (1), Ctrl-Up (-1): another cursor on the line below, above
# (at the column kept), the main one there.
[* | dir:int] -> [*]
word c-mc-line
    let d in
        1 g_mc_skip!
        mc-check
        visual? if visual-end end
        cline d +
        let l in
            l 0 < l nlines >= or if ret end
            mc-push
            l g_win @ Win.want@ goto-col cpos!
        end
        mc-status
    end
end

# Ctrl- or Alt-click: a cursor there (the main one), or the one there let
# go.
[* | pos:int] -> [*]
word mc-toggle-at
    let p in
        mc-check
        visual? if visual-end end
        p cpos == if mc? if c-mc-back end ret end
        g_mc @ da_len for i in
            g_mc @ i da_get
            let c:Mc in
                c.pos@ tb_mark_pos p == if
                    c mc-rec-free g_mc @ i da_remove 2drop
                    mc? not if mc-gone end
                    mc? if mc-status else "one cursor again" say end
                    ret
                end
            end
        end
        mc-push p cpos! set-want mc-status
    end
end

# :mcall [RE]: a cursor at each match of the regex (without one: of the
# word at the cursor, or of what Ctrl-N looks for); the main one at the
# first from the cursor on.
[*] -> [*]
word ex-mcall
    mc-check
    visual? if visual-end end
    ex-arg nip 0 == if
        g_mc_pat @ strbuf_len 0 == if
            mc-word-bounds not if 2drop "mcall: no word at the cursor" say-err ret end
            let s e in s e s - slice let xa xn in g_mc_pat @ strbuf_reset xa xn strbuf_append drop xa xn str_free end 1 g_mc_whole! end
        end
        g_mc_pat @ strbuf_str regex_escape
        g_mc_whole @ if
            let ea en in
                "\\b" ea en str_cat ea en str_free
                let xa xn in xa xn "\\b" str_cat xa xn str_free end
            end
        end
    else
        # (a pattern as / takes it)
        ex-arg vre drop
    end
    let ra rn in
        ra rn REGEX_MULTILINE regex_compile
        ra rn str_free
    end
    let re in
        re 0 == if regex_error say-err ret end
        8 da_new 0
        let found at in
            begin
                ctb at re tb_regex_find
                let s e in
                    s 0 < if break end
                    found s da_push found!
                    e s 1 + max at!
                end
                at tlen > if break end
            again
            re regex_free
            found da_len 0 == if found da_free "mcall: no match" say-err ret end
            mc-clear
            # (the main one: the first match from the cursor on, else the first)
            -1
            found da_len for i in dup 0 < found i da_get cpos >= and if drop i end end
            dup 0 < if drop 0 end
            let m in
                found da_len for i in i m != if found i da_get cpos! mc-push end end
                found m da_get cpos! set-want
            end
            found da_free
            mc? if mc-status end
        end
    end
end command "mcall"


# The current window's other cursors, sorted, and their selections, for
# draw-line.
[*] -> [*]
word mc-draw-prep
    g_mc_dpos @ da_clear drop g_mc_dsel @ da_clear drop
    0 g_mc_draw!
    mc? not if ret end
    g_win @ g_mc_win @ != if ret end
    1 g_mc_draw!
    g_mc @ da_len for j in
        j g_mc @ swap da_get
        let c:Mc in
            c.pos@ tb_mark_pos
            let p in
                g_mc_dpos @ p da_push g_mc_dpos!
                c.anchor@ visual? and if
                    c.anchor@ tb_mark_pos
                    let a in
                        g_mode @ M_VLINE == if a p range-lines else a p min a p max next-char end
                        let s e in g_mc_dsel @ s da_push e da_push g_mc_dsel! end
                    end
                end
            end
        end
    end
    g_mc_dpos @ da_sort drop
end

# Whether the sorted dyn_arr has the value (a binary search).
[*, arr:ptr | int] -> [* | bool]
word sorted-has?
    let a x in
        0 a da_len
        let lo hi in
            while lo hi < do
                lo hi + 2 /
                let m in a m da_get x < if m 1 + lo! else m hi! end end
            end
            lo a da_len < and-if a lo da_get x == end
        end
    end
end


# A cell's attribute with the other cursors: one of them black on cyan,
# their selections reversed.
[*, attr:int | pos:int] -> [* | attr:int]
word mc-cell
    g_mc_draw @ 0 == if drop ret end
    let at p in
        g_mc_dpos @ p sorted-has? if at TUI_BLACK tui_fg TUI_CYAN tui_bg ret end
        g_mc_dsel @ da_len 2 / for j in
            j 2 *
            let i in
                g_mc_dsel @ i da_get p <= g_mc_dsel @ i 1 + da_get p > and if at TUI_REVERSE bor ret end
            end
        end
        at
    end
end
