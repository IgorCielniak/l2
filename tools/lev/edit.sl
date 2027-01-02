# tools/lev/edit - registers, changes to the text, the operators (a part of
# tools/lev/main.sl).

# ---------------------------------------------------------------------------
#  Registers
# ---------------------------------------------------------------------------

# A file in lev's state directory: $XDG_STATE_HOME/lev/NAME, else
# ~/.local/state/lev/NAME (a new string; "" with neither set).
[*, name:ptr | name_len:int] -> [*, addr:ptr | len:int]
word state-path
    let na nn in
        "XDG_STATE_HOME" getenv drop dup 0 > if
            "lev" path_join
        else
            2drop "HOME" getenv drop dup 0 == if 2drop "" str_copy ret end
            ".local/state/lev" path_join
        end
        2dup na nn path_join 2swap str_free
    end
end

# LEV_CLIPBOARD=internal: the clipboard is lev's own, not the system's.
[*] -> [* | bool]
word clip-internal? "LEV_CLIPBOARD" getenv drop "internal" streq end

# The system clipboard's program: 2 wl-copy (Wayland), 3 xclip, 4 xsel
# (X); 1 none (found once).
[*] -> [* | tool:any]
word clip-tool
    g_clip_tool @ if g_clip_tool @ ret end
    1
    clip-internal? not if
        "WAYLAND_DISPLAY" getenv drop nip 0 > if
            "wl-copy" which if str_free drop 2 else 2drop end
        end
        dup 1 == "DISPLAY" getenv drop nip 0 > and if
            "xclip" which if str_free drop 3 else 2drop end
            dup 1 == if "xsel" which if str_free drop 4 else 2drop end end
        end
    end
    dup g_clip_tool!
end

# The shell line that puts its stdin on the system clipboard (the
# program's helper left running with its output nowhere).
[* | tool:any] -> [*, addr:ptr | len:int]
word clip-copy-sh
    dup 2 == if drop "exec wl-copy >/dev/null 2>&1" ret end
    3 == if "exec xclip -selection clipboard >/dev/null 2>&1" ret end
    "exec xsel --clipboard --input >/dev/null 2>&1"
end

# The command that prints the system clipboard.
[* | tool:any] -> [* | cmd:ptr]
word clip-paste-cmd
    dup 2 == if drop "wl-paste" cmd_new "--no-newline" cmd_arg ret end
    3 == if "xclip" cmd_new "-selection" cmd_arg "clipboard" cmd_arg "-o" cmd_arg ret end
    "xsel" cmd_new "--clipboard" cmd_arg "--output" cmd_arg
end

# The text to the clipboard: lev's own file (for the other lev's, with its
# kind: characters, lines, a block), and the system's when there is one
# (else the terminal's, OSC 52).  An error when no other program gets it.
[*, addr:ptr, len:int | kind:int] -> [*]
word clip-write
    0 let a n l err:Err in
        "clipboard" state-path
        let pa pn in
            defer pa pn str_free end
            pn if
                pa pn path_dir mkdir_p ignore
                n 32 + strbuf_new "lev-clipboard " strbuf_append l strbuf_append_int 10 strbuf_append_char
                a n strbuf_append strbuf_detach
                let ta tn in pa pn ta tn file_write_atomic err! ta tn str_free end
            end
            clip-tool
            let t in
                t 1 == if g_headless @ not clip-internal? not and if a n tui_clipboard end else
                    "sh" cmd_new "-c" cmd_arg t clip-copy-sh cmd_arg a n cmd_stdin 2000 cmd_timeout
                    dup cmd_run 0 == if 0 as Err err! end cmd_free
                end
            end
            # (the register has it: nothing failed for the keys or the script)
            err if pa pn err strerror "the clipboard is only this lev's: cannot write %s: %s" sprintf say-str 1 g_msg_err! end
        end
    end
end

# The system clipboard's text (a new string), when there is a system
# clipboard and it has some.
[*] -> [*, addr:ptr|0, len:int | ok:bool]
word clip-system
    clip-tool
    let t in
        t 1 == if 0 0 0 ret end
        t clip-paste-cmd 1000 cmd_timeout
        dup cmd_capture
        let c oa on ea en code in
            ea en str_free c cmd_free
            code 0 != on 0 == or if oa on str_free 0 0 0 ret end
            oa on 1
        end
    end
end

# The clipboard register (27) made the clipboard's text: the system's when
# it has some (lines when it ends a line; lev's kind when it is what lev
# put there), else what a lev put in its file, else as it is.
[*] -> [*]
word clip-read
    0 0 -1
    let la ln lk in
        "clipboard" state-path
        let pa pn in
            pn if
                pa pn file_read
                let fa fn err in
                    err 0 == if
                        fa fn "lev-clipboard " starts_with? if
                            fa fn 10 index_of_byte
                            let nl in
                                nl 14 > if
                                    fa nl + 1 + fn nl - 1 - str_copy ln! la!
                                    fa 14 + nl 14 - parse_int not if drop 0 end lk!
                                end
                            end
                        end
                        fa fn str_free
                    end
                end
            end
            pa pn str_free
        end
        clip-system if
            let sa sn in
                lk 0 >= and-if sa sn la ln streq end
                if
                    sa sn str_free
                else
                    sn 0 > and-if sa sn + 1 - u8@ 10 == end lk!
                    la if la ln str_free end
                    sa la! sn ln!
                end
            end
        else
            2drop
        end
        lk 0 >= if
            g_regs@ 27 da_get strbuf_reset la ln strbuf_append drop
            g_reglines@ 27 lk da_set_at
        end
        la if la ln str_free end
    end
end

# The register a character names: 0 the unnamed one ("), 1-26 a-z (A-Z
# too: appended to), 27 the clipboard (+ and *), 28 the last yank (0), 29
# the black hole (_); -1 for none.
[* | char:int] -> [* | index:int]
word reg-index
    let c in
        c 34 == if 0 ret end
        c is? [97..122] if c 96 - ret end
        c is? [65..90] if c 64 - ret end
        c is? [43 | 42] if 27 ret end
        c 48 == if 28 ret end
        c 95 == if 29 ret end
        -1
    end
end

# The text in the register (after what it has, with append).
[*, reg:int, addr:ptr, len:int | lines:int] -> [*]
word reg-put
    let r a n l in
        g_regapp @ r 1 >= and r 26 <= and g_regs@ r da_get strbuf_len 0 > and if
            g_regs@ r da_get
            let sb in
                # (lines after characters, or the other way: lines)
                l g_reglines@ r da_get or
                let k in
                    k if
                        sb strbuf_len 0 > if sb strbuf_str + 1 - u8@ 10 != if sb 10 strbuf_append_char drop end end
                    end
                    sb a n strbuf_append drop
                    k if sb strbuf_str + 1 - u8@ 10 != if sb 10 strbuf_append_char drop end end
                    g_reglines@ k 1 min l 2 == if drop 2 end r swap da_set_at
                end
            end
            ret
        end
        g_regs@ r da_get strbuf_reset a n strbuf_append drop
        g_reglines@ r l da_set_at
    end
end

# Puts the text in the register the command names and in the unnamed one
# (a yank in "0 too; the clipboard's on the system's clipboard; "_ keeps
# nothing).  With clipboard=unnamed what has no register goes to the
# clipboard too.
[*, addr:ptr, len:int | lines:int] -> [*]
word reg-set
    let a n l in
        # (a large file's lines that end in CR LF: without the CRs, as others')
        clarge? and-if ctb tb_crlf? a n 13 index_of_byte 0 >= and end if
            a n "\r\n" "\n" replace let ca cn in ca cn l reg-put-all ca cn str_free end ret
        end
        a n l reg-put-all
    end
end

# The same with the text as it is.
[*, addr:ptr, len:int | lines:int] -> [*]
word reg-put-all
    let a n l in
        g_regsel @
        let r_ in
            r_ 29 == if ret end
            r_ 0 < g_clip_unnamed @ and if 27 r_! end
            r_ 0 max a n l reg-put
            r_ 27 == if g_regs@ 27 da_get strbuf_str g_reglines@ 27 da_get clip-write end
            # (the unnamed register: what the named one has now)
            r_ 0 > if
                g_regs@ r_ da_get strbuf_str str_copy
                let ca cn in 0 ca cn g_reglines@ r_ da_get reg-put ca cn str_free end
            end
            g_yanking @ r_ 0 <= r_ 27 == or and if 28 a n l reg-put end
        end
    end
end

# The register the command names (borrowed): the clipboard's read from
# the system first; "_ empty.  With clipboard=unnamed no register is the
# clipboard.
[*] -> [*, addr:ptr, len:int | lines:any]
word reg-get
    g_regsel @
    dup 29 == if drop "" 0 ret end
    dup 0 < g_clip_unnamed @ and if drop 27 end
    0 max
    dup 27 == if clip-read end
    dup g_regs@ swap da_get strbuf_str rot g_reglines@ swap da_get
end

# ---------------------------------------------------------------------------
#  Changing the text
# ---------------------------------------------------------------------------

[*, pos:int, addr:ptr | len:int] -> [*]
word ins let p a n in ctb p a n tb_insert end end

[*, pos:int | len:int] -> [*]
word del dup 0 > if ctb -rot tb_delete else 2drop end end

# The text from pos, a new string.
[*, pos:int | len:int] -> [*, addr:ptr | len:int]
word slice ctb -rot tb_slice end

# The lines from from's to to's, whole: the start of the first and the
# start of the line after the last (the text's end for the last line).
[*, from:int | to:int] -> [*, start:any | end:any]
word range-lines
    let a b in
        a b min line-of lstart
        a b max line-of 1 + lstart
    end
end

# The line's indentation (its leading spaces and tabs), a new string.
[* | line:int] -> [*, addr:ptr | len:int]
word indent-of
    dup first-nonblank swap lstart tuck - slice
end

# Indentation of the width in columns: tabs and spaces, or spaces alone
# with expandtab (a new string).
[* | width:int] -> [*, addr:ptr | len:int]
word indent-text
    let w in
        32 strbuf_new
        g_expand @ not if w g_tabstop @ / for 9 strbuf_append_char end w g_tabstop @ % w! end
        w for 32 strbuf_append_char end
        strbuf_detach
    end
end

# The width in columns of the line's indentation.
[* | line:int] -> [* | width:int]
word indent-width
    dup lstart swap first-nonblank
    let s e in
        0 e s - 0 max for j in
            j s + ctb swap tb_byte 9 == if g_tabstop @ over g_tabstop @ % - + else 1 + end
        end
    end
end

# Indents the lines by sw columns (dir 1) or takes up to sw columns of
# indentation away (-1), counting columns (a tab is as wide as it shows),
# the indentation made again of tabs and spaces (spaces with expandtab);
# empty lines stay empty.
[*, first:int, last:int | dir:int] -> [*]
word shift-lines
    let l1 l2 d in
        l1
        while dup l2 <= do
            let l in
                l lend l lstart > if
                    l indent-width
                    let w in
                        d 0 > if w g_sw @ + else w g_sw @ - 0 max end
                        indent-text
                        let ia in_ in
                            l lstart l first-nonblank l lstart - 0 max
                            let s k in ctb s k ia in_ tb_replace end
                            ia in_ str_free
                        end
                    end
                end
                l 1 +
            end
        end
        drop
    end
end

# ---------------------------------------------------------------------------
#  Commands: their start and end (undo groups, the repeat)
# ---------------------------------------------------------------------------

# A command's first key: an undo group opens for its changes, its keys are
# kept for the repeat.
[*] -> [*]
word command-start
    # (a map's keys are a part of the command that typed it)
    g_maprun @ if ret end
    1 g_incmd!
    g_rec@ da_clear drop
    0 g_isdot!
    g_changes @ g_changes_at!
    g_replay @ 0 == g_mc_grp @ 0 == and if ctb dup tb_group_begin g_group_tb! end
    g_msg @ strbuf_reset drop
end

# The command is complete: its group ends; when it changed the text, its
# keys are what . repeats.
[*] -> [*]
word command-end
    g_maprun @ if ret end
    0 g_incmd!
    g_replay @ 0 == if
        g_group_tb @ g_mc_grp @ 0 == and if g_group_tb @ tb_group_end 0 g_group_tb! end
        # (j and k go on in the column the change left the cursor in)
        g_changes @ g_changes_at @ != visual? not and if 0 g_want_end! set-want end
        g_changes @ g_changes_at @ != g_isdot @ not and if
            g_dot@ da_clear drop
            g_rec@ da_len for j in j g_dot g_rec@ rot da_get push end
        end
    end
end

# 1 when no command is half typed.
[*] -> [* | bool]
word idle?
    g_pend@ da_len 0 == g_op @ 0 == and g_count @ 0 == and g_charq @ 0 == and
    g_regsel @ 0 < and g_ctrlw @ 0 == and
    g_mode @ M_NORMAL == visual? or and
end

# Forgets what was half typed.
[*] -> [*]
word reset-op
    0 g_op! 0 g_opcount! 0 g_count! 0 g_charq! g_pend@ da_clear drop 0 g_xheld!
    -1 g_regsel! 0 g_regapp! 0 g_ctrlw!
end

# ---------------------------------------------------------------------------
#  Operators
# ---------------------------------------------------------------------------

# Insert mode, the cursor at pos.
[* | pos:int] -> [*]
word enter-insert cpos! g_mode M_INSERT ! -1 g_ai_line! end

# The cursor's line counts as autoindented when autoindent gave it an
# indentation (its length): Esc or Enter with nothing after it there
# takes the indentation away.
[* | indent_len:int] -> [*]
word ai-set
    g_autoindent @ and if cline else -1 end g_ai_line!
end

# Whether the line is spaces and tabs only (and not empty).
[* | line:int] -> [* | bool]
word ws-line?
    ltext
    let a n in
        n 0 == if 0 ret end
        n for j in j a swap + u8@ dup 32 != swap 9 != and if 0 ret end end
        1
    end
end

# The indentation autoindent gave the cursor's line taken away when the
# line has nothing else.
[*] -> [*]
word ai-drop
    g_ai_line @ cline == if
        cline ws-line? if
            cline lstart
            let s in s cline lend s - del s cpos! end
        end
    end
    -1 g_ai_line!
end

# Deletes the range, put in the register first.
[*, start:int, end:int | lines:bool] -> [*]
word op-delete
    let s e l in
        # (nothing for "_, which may be more than there is memory)
        g_regsel @ 29 != if s e s - slice l reg-set_lines end
        s e s - del
        s cpos!
        l if cline first-nonblank cpos! end
    end
end

[*, start:int, end:int | lines:bool] -> [*]
word op-yank
    let s e l in
        1 g_yanking! s e s - slice l reg-set_lines 0 g_yanking!
        # (lines yanked from the cursor's line on: the cursor stays)
        l s line-of cline == and not if s cpos! end
    end
end

# Deletes the range and goes to insert mode there; for lines the last
# newline stays (and the first line's indentation, with autoindent).
[*, start:int, end:int | lines:bool] -> [*]
word op-change
    let s e l in
        l if
            e tlen < e 0 > and if e 1 - ctb swap tb_byte 10 == if -1 e+! end end
            s e s - slice 1 reg-set_lines
            s line-of indent-of
            let ia in_ in
                s e s - del
                g_autoindent @ if s ia in_ ins end
                ia in_ str_free
                s in_ g_autoindent @ * + enter-insert
                in_ ai-set
            end
            ret
        end
        s e s - slice
        let a n in a n 0 reg-set a n str_free end
        s e s - del
        s enter-insert
    end
end

# reg-set for a string to free (a newline ended when it holds lines).
[*, addr:ptr, len:int | lines:int] -> [*]
word reg-set_lines
    let a n l in
        l n 0 > and if
            a n + 1 - u8@ 10 != if a n "\n" str_cat a n str_free n! a! end
        end
        a n l reg-set
        a n str_free
    end
end

# Changes the case of the range: 0 swaps it, 1 upper, 2 lower.
[*, start:int, end:int | how:int] -> [*]
word op-case
    let s e how in
        s e s - slice
        let a n in
            how 1 == if a n utf8_upper else
                how 2 == if a n utf8_lower else a n __lev_swapcase end
            end
            let ua un in
                ua un a n streq not if s n ctb -rot ua un tb_replace end
                ua un str_free
            end
            a n str_free
        end
        s cpos!
    end
end

# The text with each letter's case swapped, a new string.
[*, addr:ptr | len:int] -> [*, addr:ptr | len:int]
word __lev_swapcase
    let a n in
        n strbuf_new
        while n 0 > do
            a n utf8_decode
            let cp size in
                cp uc_upper cp == if cp uc_lower else cp uc_upper end
                strbuf_append_utf8
                size a+! n size - n!
            end
        end
        strbuf_detach
    end
end

# Runs the operator waiting on the text between the positions.
[*, from:int, to:int | kind:int] -> [*]
word apply-op
    let a b kind in
        a b min a b max
        let s e in
            kind MK_LINE == if s e range-lines e! s! end
            kind MK_INCL == if e next-char e! end
            kind MK_LINE ==
            let l in
                g_op @
                let op in
                    s e op op-too-big? if reset-op ret end
                    op 100 == if s e l op-delete end
                    op 121 == if s e l op-yank end
                    op 99 == if s e l op-change end
                    op is? [62 | 60] if
                        s line-of e 1 - s max line-of op 62 == if 1 else -1 end shift-lines
                        s line-of first-nonblank cpos!
                    end
                    op 126 == if s e 0 op-case end
                    op 85 == if s e 1 op-case end
                    op 117 == if s e 2 op-case end
                    op 122 == if s line-of e 1 - s max line-of fold-create end
                    op CM_OP == if s line-of e 1 - s max line-of cm-op end
                end
            end
        end
        0 g_op! 0 g_opcount! 0 g_count! -1 g_regsel! 0 g_jump!
        g_mode @ M_INSERT != if clamp-normal end
    end
end

# An operator: it waits for a motion (or itself again, for lines).
[* | op:int] -> [*]
word start-op
    g_op! g_count @ g_opcount! 0 g_count!
end

# The operator typed twice: count lines from the cursor's.
[*] -> [*]
word op-lines
    g_opcount @ 1 max g_count @ 1 max *
    cline
    let k l in
        cbuf any-closed? if
            # (a closed fold counts as one line, and goes whole)
            cbuf l disp-start l!
            l k 1 - for cbuf swap disp-next end
            nlines 1 - min
            cbuf over fold-closed-at if nip nip else 2drop end
            let l2 in l lstart l2 lstart MK_LINE apply-op end
            ret
        end
        l k + 1 - nlines 1 - min
        let l2 in l lstart l2 lstart MK_LINE apply-op end
    end
end
