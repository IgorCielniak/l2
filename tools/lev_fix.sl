# lev_fix - the fixes that the messages on the code know (a part of
# tools/lev.sl): g. and :fix at a line, :fixall for the file.
#
# A fix is a code action as language servers give them (an object with a
# title, perhaps isPreferred, and an edit).  A server's are asked for
# (textDocument/codeAction, quick fixes only); those of an L2 file without a
# server are made from the compiler's messages by the same code as l2 lsp's
# (ls_fix_list).  isPreferred says that the fix is the one to make: g. makes
# it at once and shows a list otherwise, and :fixall makes no others.
#
# :fixall goes by rounds: the preferred fixes whose edits do not touch each
# other are made, the file is checked again (by the compiler, or by the
# server, which sends its messages anew) and asked for the fixes that are
# left, until there are none.  All of it is one change for u.

import stdlib.sl

const FIX_ROUNDS 25             # :fixall ends after so many (fixes that undo each other)

# What a run waits for (g_fix_wait)
const FXW_NONE 0
const FXW_CHECK 1               # the compiler
const FXW_ANSWER 2              # the server's fixes
const FXW_RESOLVE 3             # ... their edits
const FXW_DIAGS 4               # ... its messages for the text as it is now

global g_fix_wait
global g_fix_buf                # the buffer it is for,
global g_fix_chg                # ... the change its text is at,
global g_fix_l1                 # ... and the lines
global g_fix_l2
global g_fix_all                # 1 for :fixall
global g_fix_round              # ... its rounds with a fix made
global g_fix_n                  # ... the fixes made
global g_fix_acts               # the actions (an array of its own; 0: none)
global g_fix_srv                # their server, 0 for the compiler's
global g_fix_left               # the edits not come yet
global g_fix_ls                 # what stands for a server when there is none (positions in UTF-16)
global g_fix_timer

global g_fxl_buf                # the line whose fixes a server was asked for, for the mark:
global g_fxl_line
global g_fxl_chg
global g_fxl_diags              # ... and how many messages there were
global g_fxl_n                  # ... how many it has
global g_fxl_timer

#fix-free [*] -> [*]
word fix-free g_fix_acts @ if g_fix_acts @ json_free 0 g_fix_acts! end end

#fix-stop [*] -> [*]
# Nothing is waited for any more.
word fix-stop
    fix-free FXW_NONE g_fix_wait!
    g_fix_timer @ if g_fix_timer @ ev_cancel 0 g_fix_timer! end
end

#fix-same? [*] -> [* | flag]
# Whether the buffer and its text are as the run left them; else it ends.
word fix-same?
    g_mode @ M_INSERT != if cbuf g_fix_buf @ == else 0 end
    if cbuf buf-seq g_fix_chg @ == else 0 end
    dup not if
        fix-stop
        g_fix_n @ if "fixall: the text changed meanwhile, not all are made" else "fix: the text changed meanwhile" end say-err
    end
end

#fix-usable? [* | action] -> [* | flag]
# Whether an action is a fix that can be made.
word fix-usable?
    let a in
        a "disabled" json_get if 0 ret end
        a "kind" json_get json_str let ka kn in
            kn 0 == if 1 ret end
            ka kn "quickfix" starts_with?
        end
    end
end

#fix-certain? [* | action] -> [* | flag]
word fix-certain?
    let a in a fix-usable? if a "isPreferred" json_get dup if json_bool end else 0 end end
end

#fix-count [* | certain] -> [* | n]
# How many of the actions can be made (1: of the preferred ones).
word fix-count
    let c in
        0 g_fix_acts @ json_len for i in
            g_fix_acts @ i json_at c if fix-certain? else fix-usable? end if 1 + end
        end
    end
end

#fix-uri-here? [*, uri | uri_len] -> [* | flag]
# Whether the URI is the buffer's.
word fix-uri-here?
    let ua un in
        g_fix_srv @ 0 == if 1 ret end
        ua un lsp-uri-buf cbuf ==
    end
end

#fix-edits [* | action] -> [* | edits]
# The action's edits, when all of them are in the buffer and it is nothing
# but edits; else 0.
word fix-edits
    let a in
        a "command" json_get if 0 ret end
        a "edit" json_get "documentChanges" json_get let dc in
            dc if
                dc json_len 1 != if 0 ret end
                dc 0 json_at "kind" json_get if 0 ret end
                dc 0 json_at "textDocument" json_get "uri" json_get json_str fix-uri-here?
                if dc 0 json_at "edits" json_get else 0 end ret
            end
        end
        a "edit" json_get "changes" json_get let ch in
            ch json_len 1 != if 0 ret end
            ch 0 json_key_at fix-uri-here? if ch 0 json_at else 0 end
        end
    end
end

#fix-server [*] -> [* | ls]
# The server for the positions.
word fix-server
    g_fix_srv @ dup if ret end drop
    g_fix_ls @ 0 == if Ls.size halloc g_fix_ls! g_fix_ls @ 16 Ls.enc! end
    g_fix_ls @
end

#fix-place [* | edit] -> [*, from | to]
# Where in the text the edit is.
word fix-place
    "range" json_get let r in
        fix-server ctb r "start" json_get lsp-tbyte
        fix-server ctb r "end" json_get lsp-tbyte
    end
end

#fix-clash? [*, edits | more] -> [* | flag]
# Whether an edit of one array touches one of the other: they overlap, or
# begin at the same place.
word fix-clash?
    let es ms in
        es json_len for i in
            es i json_at fix-place let a b in
                ms json_len for j in
                    ms j json_at fix-place let c d in
                        a c == if 1 ret end
                        a d < c b < and if 1 ret end
                    end
                end
            end
        end
        0
    end
end

#fix-write [* | edits] -> [*]
# The edits made; the cursor stays with its text (at the start of what
# replaces it).
word fix-write
    0 let es inside in
        es json_len for i in
            es i json_at fix-place let a b in a cpos <= cpos b < and if 1 inside! end end
        end
        ctb cpos inside if 0 else 1 end tb_mark_new let m in
            fix-server ctb es 1 lsp-apply-edits drop
            m tb_mark_pos cpos! ctb m tb_mark_free
        end
        clamp-normal set-want
    end
end

#fix-title [* | action] -> [*, addr | len]
# Its title on one line (a new string).
word fix-title "title" json_get json_str lsp-one-line end

#fix-make [* | i] -> [*]
# Action i made.
word fix-make
    g_fix_acts @ swap json_at let a in
        a fix-title let ta tn in
            a fix-edits let es in
                es if es fix-write else g_fix_srv @ if g_fix_srv @ a 1 lsp-act-run end end
            end
            ta tn "fix: " starts_with? if ta tn str_copy else "fix: " ta tn str_cat end say-str ta tn str_free
        end
    end
    fix-stop
end

#fix-names [*] -> [* | list]
# The titles for the menu (new strings); those that are there twice with
# their number.
word fix-names
    strlist_new let sl in
        g_fix_acts @ json_len for i in
            g_fix_acts @ i json_at let a in
                a fix-usable? if
                    a fix-title let ta tn in
                        sl ta tn strlist_index_of 0 >= if
                            64 strbuf_new ta tn strbuf_append "  (" strbuf_append i 1 + strbuf_append_int 41 strbuf_append_char strbuf_detach
                            ta tn str_free tn! ta!
                        end
                        sl ta tn strlist_push sl!
                    end
                else sl "" str_copy strlist_push sl! end
            end
        end
        sl
    end
end

#fix-chosen [*, title | title_len] -> [*]
# The menu's choice made.
word fix-chosen
    let ta tn in
        g_fix_acts @ 0 == if ret end
        fix-same? not if ret end
        fix-names let sl in
            sl ta tn strlist_index_of let i in
                sl lsp-sl-free
                i 0 >= if i fix-make else fix-stop end
            end
        end
    end
end

#fix-menu [*] -> [*]
word fix-menu
    fix-names strlist_new let all sl in
        all strlist_len for i in
            all i strlist_get let a n in n if sl a n str_copy strlist_push sl! end end
        end
        all lsp-sl-free
        sl "fixes" &fix-chosen quot pick-from
    end
end

#fix-none [*] -> [*]
# No fix at the line: why.
word fix-none
    fix-stop
    0 g_fix_l2 @ 1 + g_fix_l1 @ - for i in g_fix_l1 @ i + diag-at-line if 1 + end end
    if "fix: none is known for the message here" else "fix: no message on this line (]d goes to the next)" end say-err
end

#fix-one [*] -> [*]
# g.: the preferred one of the actions made, else a menu of them.
word fix-one
    0 fix-count 0 == if fix-none ret end
    1 fix-count 1 == if
        g_fix_acts @ json_len for i in g_fix_acts @ i json_at fix-certain? if i fix-make ret end end
    end
    fix-menu
end

# ---------------------------------------------------------------------------
#  :fixall

#fix-end [*] -> [*]
# :fixall's end: how many were made, and whether some are left to choose.
word fix-end
    g_fix_acts @ if 0 fix-count else 0 end
    let left in
        fix-stop
        64 strbuf_new
        g_fix_n @ if g_fix_n @ strbuf_append_int g_fix_n @ 1 == if " fix made" else " fixes made" end strbuf_append
        else "fixall: no certain fix" strbuf_append end
        left if ", others to choose at their lines (]d, then g.)" strbuf_append end
        strbuf_detach say-str
    end
end

#fix-write-all [*] -> [*]
# A round of :fixall: the preferred actions whose edits do not touch those
# before them made as one change, joined to the round's before.
word fix-write-all
    json_new_array 0 let es n in
        g_fix_acts @ json_len for i in
            g_fix_acts @ i json_at let a in
                a fix-certain? if
                    a fix-edits let ms in
                        ms json_len if
                            es ms fix-clash? not if
                                ms json_len for j in es ms j json_at lsp-clone json_push es! end
                                n 1 + n!
                            end
                        end
                    end
                end
            end
        end
        n 0 == g_fix_round @ FIX_ROUNDS >= or if es json_free fix-end ret end
        ctb tb_group_end
        es fix-write es json_free
        g_fix_round @ if ctb tb_undo_join drop end
        g_fix_round @ 1 + g_fix_round! g_fix_n @ n + g_fix_n!
    end
    cbuf buf-seq g_fix_chg!
    fix-free
    0 g_fix_l1! nlines 1 - g_fix_l2!
    g_fix_srv @ 0 == if fix-ask ret end
    # (the server's messages for the new text first)
    lsp-flush-all
    g_headless @ if g_fix_srv @ lsp-sync fix-ask ret end
    FXW_DIAGS g_fix_wait!
    g_fix_timer @ if g_fix_timer @ ev_cancel end
    g_loop @ 5000 0 q( drop 0 g_fix_timer! g_fix_wait @ FXW_DIAGS == if fix-end draw g_scr @ tui_render end ) ev_timer g_fix_timer!
end

#fix-lazy? [* | action] -> [* | flag]
# Whether its edit has to be asked for.
word fix-lazy?
    let a in a fix-certain? a "edit" json_get 0 == and a "command" json_get 0 == and end
end

#fix-resolve [*] -> [*]
# :fixall: the edits that the server gives only when asked, then the round.
word fix-resolve
    0 g_fix_left!
    g_fix_srv @ let s in
        s if s Ls.caps@ "codeActionProvider" json_get "resolveProvider" json_get dup if json_bool end else 0 end if
            FXW_RESOLVE g_fix_wait!
            # (all counted first: an answer may come while the next is asked for)
            g_fix_acts @ json_len for i in g_fix_acts @ i json_at fix-lazy? if g_fix_left @ 1 + g_fix_left! end end
            g_fix_left @ if
                g_fix_acts @ json_len for i in
                    g_fix_acts @ i json_at let a in
                        a fix-lazy? if
                            16 strbuf_new i strbuf_append_int strbuf_detach g_lsp_rdatan! g_lsp_rdata!
                            s LQ_FIXRES "codeAction/resolve" a lsp-clone cbuf lsp-ask drop
                        end
                    end
                end
                g_headless @ not if ret end
            end
        end
    end
    FXW_NONE g_fix_wait!
    fix-write-all
end

#fix-on-resolved [*, req | result] -> [*]
# One of the edits (0: an error).
word fix-on-resolved
    let r:Lreq res in
        g_fix_wait @ FXW_RESOLVE != if ret end
        res if
            r.data@ r.datan@ parse_int drop let i in
                res "edit" json_get dup if
                    lsp-clone let e in g_fix_acts @ i json_at "edit" e json_set drop end
                else drop end
            end
        end
        g_fix_left @ 1 - g_fix_left!
        g_fix_left @ g_headless @ or if ret end
        FXW_NONE g_fix_wait!
        fix-same? if fix-write-all end
    end
end

# ---------------------------------------------------------------------------
#  Asking

#fix-have [*] -> [*]
# The actions are there.
word fix-have
    FXW_NONE g_fix_wait!
    fix-same? not if ret end
    g_fix_all @ if fix-resolve else fix-one end
end

#fix-params [*, buf, from, to | trigger] -> [* | node]
# The request for the quick fixes of the lines.
word fix-params
    let b l1 l2 tr in
        json_new_object "textDocument" b lsp-doc lsp-td json_set
        "range" b l1 lstart l2 lend lsp-range-of json_set
        "context" json_new_object
        "diagnostics" b l1 l2 lsp-ctx-diags json_set
        "only" json_new_array "quickfix" json_new_str json_push json_set
        "triggerKind" tr json_new_int json_set json_set
    end
end

#fix-ask [*] -> [*]
# The fixes of the lines asked for: the server, else the compiler's
# messages, the text checked first when it is not the one they are for.
word fix-ask
    fix-free
    cbuf "codeActionProvider" lsp-cap g_fix_srv!
    g_fix_srv @ if
        FXW_ANSWER g_fix_wait!
        lsp-flush-all
        g_fix_srv @ LQ_FIX "textDocument/codeAction" cbuf g_fix_l1 @ g_fix_l2 @ 1 fix-params cbuf lsp-ask drop
        g_headless @ if g_fix_acts @ if fix-have else FXW_NONE g_fix_wait! end end
        ret
    end
    cbuf lsp-of cbuf l2-file? not or if fix-stop "fix: no language server that has fixes" say-err ret end
    cbuf Buf.diag_chg@ cbuf buf-seq != if
        g_fix_wait @ FXW_CHECK == if fix-stop ret end
        FXW_CHECK g_fix_wait!
        g_headless @ not if "checking ..." say end
        check-start ret
    end
    json_new_array cbuf buf-abs ctb tb_text
    let arr pa pn ta tn in
        pa pn lsp_path_to_uri let ua un in
            cbuf Buf.diags@ da_len for i in
                cbuf Buf.diags@ i da_get let d:Diag in
                    d.rec@ if d.line@ g_fix_l1 @ >= d.line@ g_fix_l2 @ <= and if
                        arr ta tn ua un d.rec@ ls_fix_list arr!
                    end end
                end
            end
            ua un str_free
        end
        pa pn str_free ta tn str_free
        arr g_fix_acts!
    end
    fix-have
end

#fix-checked [*] -> [*]
# The compiler's check ended.
word fix-checked
    g_fix_wait @ FXW_CHECK != if ret end
    g_chk_buf @ g_fix_buf @ != if ret end
    # (it could not be run: what check-done said stays)
    g_chk_code @ 0 != g_chk_buf @ Buf.diags@ da_len 0 == and if fix-stop ret end
    fix-same? not if ret end
    "" say
    fix-ask
end

#fix-on-actions [*, req | result] -> [*]
# The server's answer, for g. and :fixall.
word fix-on-actions
    let r:Lreq res in
        g_fix_wait @ FXW_ANSWER != r.buf@ g_fix_buf @ != or if ret end
        fix-free
        res if res lsp-clone else json_new_array end g_fix_acts!
        g_headless @ not if fix-have end
    end
end

#fix-on-diags [*, buf | params] -> [*]
# The server's messages came: :fixall goes on when they are for the text as
# it is.
word fix-on-diags
    let b p in
        -1 g_fxl_line! b cbuf == if fix-look-soon end
        g_fix_wait @ FXW_DIAGS != b g_fix_buf @ != or if ret end
        p "version" json_get let v in
            v json_type JSON_INT == if v json_int b lsp-doc Ldoc.ver@ != if ret end end
        end
        g_fix_timer @ if g_fix_timer @ ev_cancel 0 g_fix_timer! end
        FXW_NONE g_fix_wait!
        fix-same? if fix-ask end
    end
end

#fix-start [*, from, to | all] -> [*]
word fix-start
    fix-stop
    g_fix_all! g_fix_l2! g_fix_l1!
    0 g_fix_round! 0 g_fix_n!
    cbuf g_fix_buf! cbuf buf-seq g_fix_chg!
    fix-ask
end

#c-fix [*] -> [*]
# g.: the fix of the line, in visual mode of the lines.
word c-fix
    g_mode @ M_NORMAL == if cline cline else
        g_vanchor @ tb_mark_pos line-of cline 2dup > if swap end
        visual-end
    end
    0 fix-start
end

word ex-fix
    g_ra @ 0 >= if g_ra @ g_rb @ g_ra @ max else cline cline end 0 fix-start
end command "fix"

word ex-fixall 0 nlines 1 - 1 fix-start end command "fixall"

# ---------------------------------------------------------------------------
#  The mark: that the message at the cursor has a fix

#fix-look? [*] -> [* | flag]
# Whether the server is to be asked about the cursor's line.
word fix-look?
    g_mode @ M_INSERT == g_fix_wait @ or if 0 ret end
    cbuf lsp-of 0 == if 0 ret end
    cbuf Buf.diags@ da_len 0 == if 0 ret end
    g_fxl_buf @ cbuf == g_fxl_line @ cline == and g_fxl_chg @ g_changes @ == and g_fxl_diags @ cbuf Buf.diags@ da_len == and if 0 ret end
    cline diag-at-line 0 !=
end

#fix-look [*] -> [*]
# The server asked how many fixes the cursor's line has.
word fix-look
    fix-look? not if ret end
    cbuf g_fxl_buf! cline g_fxl_line! g_changes @ g_fxl_chg! cbuf Buf.diags@ da_len g_fxl_diags! 0 g_fxl_n!
    cbuf "codeActionProvider" lsp-cap let s:Ls in
        s 0 == if ret end
        s.state@ LS_READY != if -1 g_fxl_line! ret end
        s LQ_FIXLOOK cbuf lsp-cancel
        s LQ_FIXLOOK "textDocument/codeAction" cbuf cline cline 2 fix-params cbuf lsp-ask drop
    end
end

#fix-on-look [*, req | result] -> [*]
word fix-on-look
    let r:Lreq res in
        r.buf@ g_fxl_buf @ != r.chg@ g_changes @ != or if ret end
        0 res json_len for i in res i json_at fix-usable? if 1 + end end
        g_fxl_n!
    end
end

#fix-look-soon [*] -> [*]
# On a terminal, after a key: asked when the cursor has rested a little.
word fix-look-soon
    g_headless @ if ret end
    g_fxl_timer @ fix-look? not or if ret end
    g_loop @ 200 0 q( drop 0 g_fxl_timer! fix-look ) ev_timer g_fxl_timer!
end

#fix-mark [* | diag] -> [*, addr | len]
# What stands after the message on the cursor's line: "g. fixes it" when
# it, or another one of the line, has a fix; else "".
word fix-mark
    let d:Diag in
        cbuf Buf.diags@ da_len for i in
            cbuf Buf.diags@ i da_get dup Diag.line@ d.line@ == if Diag.rec@ else drop 0 end if "  g. fixes it" ret end
        end
        g_fxl_n @ 0 != g_fxl_buf @ cbuf == and g_fxl_line @ cline == and g_fxl_chg @ g_changes @ == and
        if "  g. fixes it" else "" end
    end
end
