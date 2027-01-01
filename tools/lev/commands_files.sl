# tools/lev/commands_files - the : commands on marks, registers, files, buffers and
# windows (a part of tools/lev/main.sl).

# ---------------------------------------------------------------------------
#  : commands on marks, registers, the jump list, undo
# ---------------------------------------------------------------------------

# :[line]ma[rk] {a-z} and :k{a-z}: the mark at the line's start (the
# cursor's line without one).
[*] -> [*]
word ex-mark
    ex-arg trim
    let a n in
        n 1 != if "mark: a letter, a-z" say-err ret end
        a u8@ dup 97 < swap 122 > or if "mark: a letter, a-z" say-err ret end
        a u8@ g_ra @ 0 < if cline else ex-range nip end lstart mark-set-at
    end
end command "k" command "ma" command "mark"

# :marks's line of the mark at pos: its name, line, column, the line's
# text.
[*, sb:ptr, char:int | pos:int] -> [* | sb:ptr]
word mark-row
    let sb c p in
        p line-of
        let l in
            sb 10 strbuf_append_char 32 strbuf_append_char c strbuf_append_char
            l label-of let na nn in 7 nn - 1 max sb-spaces na nn strbuf_append end
            p l lstart - int>str let na nn in 5 nn - 1 max sb-spaces na nn strbuf_append end
            32 strbuf_append_char
            l ltext let ta tn in ta tn trim 60 min strbuf_append ta tn str_free end
        end
    end
end

# :marks [CHARS]: the marks set (those of CHARS), over the windows.
[*] -> [*]
word ex-marks
    ex-arg
    let fa fn in
        32 strbuf_new "mark line  col text" strbuf_append 0
        let sb k in
            "'abcdefghijklmnopqrstuvwxyz<>"
            let ca cn in
                cn for j in
                    j ca swap + u8@
                    let c in
                        fn 0 == fa fn c index_of_byte 0 >= or if
                            c mark-of
                            dup 0 >= if sb c rot mark-row drop 1 k+! else drop end
                        end
                    end
                end
            end
            k 0 == if sb strbuf_free "no marks set" say-err ret end
            sb strbuf_detach 2dup popup str_free
        end
    end
end command "marks"

# :delm[arks] {marks}: the marks taken away (a-z; x-y for a span of them);
# :delm! all of them.
[*] -> [*]
word ex-delmarks
    g_bang @ if 97 122 marks-delete ret end
    ex-arg
    let a n in
        n 0 == if "delmarks: the marks (a-z), or ! for all" say-err ret end
        0
        let i in
            while i n < do
                a i + u8@
                let c in
                    c 32 == if 1 i+! continue end
                    c 97 < c 122 > or if "not a mark: " a i + 1 str_cat say-err-str ret end
                    i 2 + n < and-if a i + 1 + u8@ 45 == end if
                        c a i + 2 + u8@ marks-delete 3 i+!
                    else
                        c c marks-delete 1 i+!
                    end
                end
            end
        end
    end
end command "delm" command "delmarks"

# The buffer's marks from one letter to another taken away.
[*, from:int | to:int] -> [*]
word marks-delete
    let c1 c2 in
        c2 122 min 1 + c1 97 max - 0 max for j in
            j c1 97 max + 97 - 8 * cbuf Buf.marks@ +
            dup @ if dup @ ctb swap tb_mark_free 0 ! else drop end
        end
    end
end

# The text appended as a list shows it: a control character as ^X (a new
# line ^J), max bytes at most.
[*, sb:ptr, addr:ptr, len:int | max:int] -> [* | sb:ptr]
word sb-shown
    let sb a n mx in
        n mx min for j in
            j a + u8@
            dup 32 < if sb 94 strbuf_append_char swap 64 + strbuf_append_char drop else sb swap strbuf_append_char drop end
        end
        sb
    end
end

# A register's kind as :registers shows it: c (characters), l (lines), b
# (a block).
[* | kind:any] -> [* | char:int]
word reg-kind-char dup 1 == if drop 108 ret end 2 == if 98 else 99 end end

# :registers's line of a register: its kind (c l b), name and text.
[*, sb:ptr, char:int, kind:any, addr:ptr | len:int] -> [* | sb:ptr]
word reg-row
    let sb c k a n in
        n 0 == if sb ret end
        sb 10 strbuf_append_char "  " strbuf_append
        k reg-kind-char strbuf_append_char
        "  \"" strbuf_append c strbuf_append_char "   " strbuf_append
        a n 60 sb-shown
    end
end

# reg-row of the register the character names (: the last command line, /
# the last search).
[*, sb:ptr | char:int] -> [* | sb:ptr]
word reg-row-of
    let sb c in
        c 58 == if
            g_hist @ strlist_len 0 == if sb ret end
            sb c 0 g_hist @ dup strlist_len 1 - strlist_get reg-row ret
        end
        c 47 == if sb c 0 g_search @ strbuf_str reg-row ret end
        c reg-index
        let r in sb c g_reglines @ r da_get g_regs @ r da_get strbuf_str reg-row end
    end
end

# :reg[isters] [CHARS] and :di[splay]: the registers that have text (those
# of CHARS), over the windows: " 0 a-z + : (the last command line) and /
# (the last search).
[*] -> [*]
word ex-registers
    ex-arg
    let fa fn in
        64 strbuf_new "Type Name Content" strbuf_append
        let sb in
            "\"0abcdefghijklmnopqrstuvwxyz+:/"
            let ca cn in
                cn for j in
                    j ca swap + u8@
                    let c in
                        fn 0 == fa fn c index_of_byte 0 >= or if sb c reg-row-of drop end
                    end
                end
            end
            sb strbuf_str 10 index_of_byte 0 < if sb strbuf_free "the registers are empty" say ret end
            sb strbuf_detach 2dup popup str_free
        end
    end
end command "reg" command "registers" command "di" command "display"

# :ju[mps]: the jump list, oldest first: how far each entry is from where
# Ctrl-O and Ctrl-I are (>), its line and column, the line (another
# buffer's name).
[*] -> [*]
word ex-jumps
    64 strbuf_new " jump line  col file/text" strbuf_append
    let sb in
        jump-count for i in
            i jump-at
            let b:Buf pos in
                b.tb@ pos over tb_len min
                let tb p in
                    tb p tb_line_of
                    let l in
                        sb 10 strbuf_append_char i g_jidx @ == if 62 else 32 end strbuf_append_char
                        g_jidx @ i - abs int>str let na nn in 4 nn - 1 max sb-spaces na nn strbuf_append end
                        b large? if tb p line-label else l 1 + int>str end let na nn in 5 nn - 1 max sb-spaces na nn strbuf_append end
                        p tb l tb_line_start - int>str let na nn in 5 nn - 1 max sb-spaces na nn strbuf_append end
                        32 strbuf_append_char
                        b cbuf == if
                            tb l tb_line let ta tn in ta tn trim 60 min strbuf_append ta tn str_free end
                        else
                            b buf-name strbuf_append
                        end
                        drop
                    end
                end
            end
        end
        g_jidx @ jump-count >= if sb "\n>" strbuf_append drop end
        sb strbuf_detach 2dup popup str_free
    end
end command "ju" command "jumps"

# :u[ndo] [N]: undo (to the text as it was after change N, 0: as opened).
[*] -> [*]
word ex-undo
    0 g_count!
    ex-arg trim dup 0 == if 2drop 0 c-undo ret end
    parse_int not over 0 < or if drop "undo: a change's number" say-err ret end
    let k in
        ctb k tb_undo_goto not if "no change " k int>str str_cat say-err-str ret end
        cbuf Buf.last@ cpos! clamp-normal set-want say-change
    end
end command "u" command "undo"

# ---------------------------------------------------------------------------
#  : commands on files, buffers and windows
# ---------------------------------------------------------------------------

# Ctrl-G and :f[ile]: the buffer's name, whether it changed, its lines.
[*] -> [*]
word file-info
    64 strbuf_new 34 strbuf_append_char cbuf buf-name strbuf_append "\" " strbuf_append
    ctb tb_modified? if "[+] " strbuf_append end lines-info strbuf_detach say-str
end

# The buffer's recovery copy removed (its file is to be another).
[* | buf:Buf] -> [*]
word rec-forget
    let b:Buf in
        b.rec_on@ if b rec-path 2dup unlink ignore str_free 0 b.rec_on! -1 b.rec_seq! end
    end
end

# Whether the buffer may be a file's.
[* | buf:Buf] -> [* | bool]
word file-buf? view? not end

# :f[ile]: what Ctrl-G says; :f NAME: the buffer's file NAME from then on
# (a file there is written over only with :w!).
[*] -> [*]
word ex-file
    ex-arg nip 0 == if file-info ret end
    cbuf file-buf? not if "not a file's buffer" say-err ret end
    cbuf rec-forget
    ctb ex-arg tb_set_path
    cbuf Buf.name@ if cbuf Buf.name@ cbuf Buf.namen@ str_free cbuf 0 Buf.name! end
    cbuf git-forget
    file-info
end command "f" command "file"

# :sav[eas][!] FILE: the buffer written to FILE (one there already only
# with !), the buffer's file from then on.
[*] -> [*]
word ex-saveas
    ex-arg nip 0 == if "saveas FILE" say-err ret end
    cbuf file-buf? not if "not a file's buffer" say-err ret end
    g_bang @ not ex-arg exists? and if "the file exists (add ! to write over it)" say-err ret end
    ctb tb_path str_copy
    let oa on in
        ctb ex-arg tb_set_path
        cbuf buf-write not if ctb oa on tb_move_path oa on str_free ret end
        oa on str_free
    end
    cbuf Buf.name@ if cbuf Buf.name@ cbuf Buf.namen@ str_free cbuf 0 Buf.name! end
    cbuf rec-forget cbuf git-forget
    write-said "write" hooks-run check-written
end command "sav" command "saveas"

# Whether the path is of something in the directory.
[*, path:ptr, path_len:int, dir:ptr | dir_len:int] -> [* | bool]
word path-under?
    let a n ca cn in n cn > and-if a n ca cn starts_with? a cn + u8@ 47 == and end end
end

# An absolute path as seen from the working directory: the part under it,
# else the path itself (a new string).
[*, addr:ptr | len:int] -> [*, addr:ptr | len:int]
word path-from-cwd
    getcwd
    let a n ca cn in
        a n ca cn path-under?
        ca cn str_free
        if a cn + 1 + n cn - 1 - str_copy ret end
        a n str_copy
    end
end

# The buffers' files' absolute paths, in their order ("" for none), and
# then the quickfix list's (a strlist of new strings).
[*] -> [* | list:ptr]
word abs-paths
    strlist_new
    g_bufs @ da_len for j in
        j g_bufs @ swap da_get Buf.tb@ tb_path
        dup if path_abs else str_copy end strlist_push
    end
    g_qf @ da_len for j in
        j g_qf @ swap da_get dup Qf.path@ swap Qf.pathn@ path_abs strlist_push
    end
end

# The buffers' and the quickfix list's files given again from the new
# working directory (the list abs-paths made before, freed).
[* | list:ptr] -> [*]
word paths-moved
    let sl in
        g_bufs @ da_len for i in
            sl i strlist_get
            let a n in
                n if
                    a n path-from-cwd
                    let pa pn in g_bufs @ i da_get Buf.tb@ pa pn tb_move_path pa pn str_free end
                end
            end
        end
        g_qf @ da_len for i in
            g_qf @ i da_get
            let e:Qf in
                e.path@ e.pathn@ str_free
                sl g_bufs @ da_len i + strlist_get path-from-cwd
                let pa pn in pa e.path! pn e.pathn! end
            end
        end
        sl strlist_len for j in j sl swap strlist_get str_free end
        sl strlist_free
        g_qf_buf @ if qf-refresh end
    end
end

# :cd [DIR] (:lcd too): the working directory DIR (the home directory
# without one, the one before for -); the files open stay the same files.
[*] -> [*]
word ex-cd
    ex-arg
    let a n in
        n 0 == if "HOME" getenv drop n! a! end
        a n "-" streq if
            g_oldcwd @ 0 == if "no directory before" say-err ret end
            g_oldcwd @ g_oldcwd_n @ n! a!
        end
        n 0 == if "cd: a directory" say-err ret end
        a n str_copy
        let da dn in
            # (the tree, the compiler and the files from the new one: absolute)
            ll_root @ ll_root_n @ is_absolute? not if
                ll_root @ ll_root_n @ path_abs ll_root_n swap ! ll_root swap !
                "L2_ROOT" cstr ll_root @ ll_root_n @ cstr 0 setenv drop
            end
            g_compiler @ if
                g_compiler @ g_compiler_n @ is_absolute? not g_compiler @ g_compiler_n @ 47 index_of_byte 0 >= and if
                    g_compiler @ g_compiler_n @ path_abs g_compiler_n! g_compiler!
                end
            end
            abs-paths getcwd
            let sl oa on in
                da dn chdir
                dup if
                    sl strlist_len for j in j sl swap strlist_get str_free end sl strlist_free
                    oa on str_free
                    strerror "cannot go to " da dn str_cat ": " str_cat 2swap str_cat say-err-str
                    da dn str_free ret
                end
                drop
                g_oldcwd @ if g_oldcwd @ g_oldcwd_n @ str_free end
                g_oldcwd oa ! g_oldcwd_n on !
                sl paths-moved
            end
            da dn str_free
        end
    end
    getcwd say-str
end command "cd" command "lcd"

# :[range]w !CMD: the lines (all without a range) given to the command,
# its output shown.
[*] -> [*]
word ex-write-cmd
    ex-arg 1 - swap 1 + swap ltrim
    let a n in
        n 0 == if "w !CMD" say-err ret end
        range-or-all lines-text
        let ta tn in
            a n sh-cmd ta tn cmd_stdin 30000 cmd_timeout
            ta tn str_free
        end
        dup cmd_capture
        let c oa on ea en code in
            c cmd_free
            code 0 < if
                oa on str_free ea en str_free
                code -110 == if "the command took too long" else "the command failed: " code as Err strerror str_cat end
                say-err-str ret
            end
            oa on ea en str_cat
            oa on str_free ea en str_free
            let ta tn in
                ta tn trim nip 0 == code 0 != and if
                    ta tn str_free "the command's exit code: " code int>str str_cat say-err-str ret
                end
                ta tn code 0 != show-output
            end
        end
    end
end

# :[range]w FILE and :[range]w >> FILE: the lines (all without a range)
# written to the file, or appended to it (the buffer's own without FILE);
# a part of the buffer over its own file only with !.
[*] -> [* | ok:bool]
word ex-write-lines
    # (a large file's written in parts, below)
    clarge? if "" str_copy else range-or-all lines-text end
    ex-arg
    let ta tn a n in
        tn 0 > and-if ta tn + 1 - u8@ 10 != end if
            ta tn "\n" str_cat ta tn str_free tn! ta!
        end
        a n ">>" starts_with?
        let app in
            app if a n 2 - swap 2 + swap ltrim n! a! end
            n 0 == if ctb tb_path n! a! end
            n 0 == if ta tn str_free "no file name" say-err 0 ret end
            app not if
                a n ctb tb_path streq g_bang @ not and if
                    ta tn str_free "a part of the buffer: :w! writes it over its file" say-err 0 ret
                end
                g_bang @ not a n exists? and a n ctb tb_path streq not and if
                    ta tn str_free "the file exists (add ! to write over it)" say-err 0 ret
                end
            end
            clarge? if
                # (its lines end as the file's do)
                ctb tb_add_crs
                range-or-all range-ends
                let from to in
                    ta tn str_free
                    a n from to app part-write
                    let k err in
                        err if a n err write-err 0 ret end
                        64 strbuf_new 34 strbuf_append_char a n strbuf_append "\" " strbuf_append
                        k strbuf_append_int "L, " strbuf_append to from - strbuf_append_int
                        app if "B appended" else "B written" end strbuf_append
                        strbuf_detach say-str
                    end
                end
                1 ret
            end
            a n ta tn app if file_append else other-write end
            dup if a n rot write-err ta tn str_free 0 ret end
            drop
            64 strbuf_new 34 strbuf_append_char a n strbuf_append "\" " strbuf_append
            ta tn 10 count_byte strbuf_append_int "L, " strbuf_append tn strbuf_append_int
            app if "B appended" else "B written" end strbuf_append
            strbuf_detach say-str
            ta tn str_free
            1
        end
    end
end

# :ene[w]: a new empty buffer in the window (refused when this one has
# changes no other window shows, but with !).
[*] -> [*]
word ex-enew
    g_bang @ not modified-elsewhere? and if "no write since last change (add ! to override)" say-err ret end
    jump-push "" tb_from buf-new g_win @ swap win-show
end command "ene" command "enew"

# :new [FILE] and :vne[w] [FILE]: the window split, a new empty buffer (the
# file) in the new one.
[* | kind:int] -> [*]
word ex-new
    ex-arg nip if ex-split ret end
    g_vert @ if drop NK_COLS end
    dup win-room? not if drop "not enough room" say-err ret end
    "" tb_from buf-new win-split
end

# :sv[iew] FILE: the file in a new window above, read-only (as -R).
[*] -> [*]
word ex-sview
    ex-arg nip 0 == if "sview FILE" say-err ret end
    g_wins @ da_len
    NK_ROWS ex-split
    g_wins @ da_len < if cbuf 1 Buf.ro! end
end command "sv" command "sview"

# :hid[e]: the window closed, its buffer kept (changes and all); :hide
# CMD: the command.
[*] -> [*]
word ex-hide
    ex-arg dup if str_copy 2dup ex-run str_free ret end
    2drop
    cmd-close
end command "hid" command "hide"

# :winc[md] {c}: what Ctrl-W {c} does.
[*] -> [*]
word ex-wincmd
    ex-arg trim
    let a n in
        n 1 != if "wincmd: a key, as after Ctrl-W" say-err ret end
        0 g_count! a u8@ ctrlw-char 0 g_ctrlw!
    end
end command "winc" command "wincmd"

# :windo CMD: the command in each window of the tab page, in its order (an
# error stops it); the last one the current one then.
[*] -> [*]
word ex-windo
    ex-arg dup 0 == if 2drop "windo CMD" say-err ret end
    str_copy g_wins @ da_clone
    let a n ws in
        0 g_failed!
        ws da_len for j in
            j ws swap da_get
            let w in
                g_failed @ not g_wins @ w da_find 0 >= and if g_win w ! a n ex-run end
            end
        end
        ws da_free a n str_free
    end
end command "windo"

# :bufdo CMD: the command in each buffer of a file (or none), shown in the
# window in turn (an error stops it).
[*] -> [*]
word ex-bufdo
    ex-arg dup 0 == if 2drop "bufdo CMD" say-err ret end
    str_copy g_bufs @ da_clone
    let a n bs in
        0 g_failed!
        bs da_len for j in
            j bs swap da_get
            let b in
                g_failed @ not b buf-listed? and b file-buf? and if
                    b cbuf != if g_win @ b win-show end
                    a n ex-run
                end
            end
        end
        bs da_free a n str_free
    end
end command "bufdo"

# :tabdo CMD: the command in each tab page (an error stops it).
[*] -> [*]
word ex-tabdo
    ex-arg dup 0 == if 2drop "tabdo CMD" say-err ret end
    str_copy
    let a n in
        0 g_failed!
        tabs? if g_tabs @ da_len else 1 end
        for i in
            g_failed @ not tabs? if i g_tabs @ da_len < else i 0 == end and if
                i tab-go a n ex-run
            end
        end
        a n str_free
    end
end command "tabdo"

# Commands of a line each (command: plugins/registry.sl; the longer ones
# are the ex- words, with their names after their ends).
[*] -> [*]
word cmd-write ex-write drop end command "w" command "write"
[*] -> [*]
word cmd-wq ex-write if ex-quit end end command "wq"
[*] -> [*]
word cmd-x ctb tb_modified? if ex-write else 1 end if ex-quit end end command "x"
[*] -> [*]
word cmd-wa ex-wall drop end command "wa"
[*] -> [*]
word cmd-wqa ex-wall if 1 g_quit! end end command "wqa" command "xa"
[*] -> [*]
word cmd-split NK_ROWS ex-split end command "sp" command "split"
[*] -> [*]
word cmd-vsplit NK_COLS ex-split end command "vs" command "vsplit"
[*] -> [*]
word cmd-close g_wins @ da_len 1 > if g_win @ win-close else "the last window" say-err end end command "close"
[*] -> [*]
word cmd-only while g_wins @ da_len 1 > do g_wins @ 0 da_get dup g_win @ == if drop g_wins @ 1 da_get end win-close end end command "only"
[*] -> [*]
word cmd-bn 1 ex-buffer end command "bn"
[*] -> [*]
word cmd-bp -1 ex-buffer end command "bp"
[*] -> [*]
word cmd-b 0 ex-buffer end command "b"
[*] -> [*]
word cmd-global 0 ex-global end command "g" command "global"
[*] -> [*]
word cmd-vglobal 1 ex-global end command "v" command "vglobal"
[*] -> [*]
word cmd-cnext g_qf_i @ count-arg + qf-go end command "cn" command "cnext"
[*] -> [*]
word cmd-cprev g_qf_i @ count-arg - qf-go end command "cp" command "cprev"
[*] -> [*]
word cmd-cc ex-arg parse_int if 1 - else drop g_qf_i @ end qf-go end command "cc"
[*] -> [*]
word cmd-cfirst 0 qf-go end command "cfirst"
[*] -> [*]
word cmd-clast g_qf @ da_len 1 - qf-go end command "clast"
[*] -> [*]
word cmd-tabnext ex-arg parse_int if 1 - else drop g_tab @ 1 + end tab-go end command "tabn" command "tabnext"
[*] -> [*]
word cmd-tabprevious g_tab @ count-arg - tab-go end command "tabp" command "tabprevious"
[*] -> [*]
word cmd-tabfirst 0 tab-go end command "tabfirst"
[*] -> [*]
word cmd-tablast -1 tab-go end command "tablast"
[*] -> [*]
word cmd-earlier -1 ex-earlier-later end command "earlier"
[*] -> [*]
word cmd-later 1 ex-earlier-later end command "later"
[*] -> [*]
word cmd-noh 0 g_hls_on! -1 g_hf_at! end command "noh"
[*] -> [*]
word cmd-> ex-range 1 shift-lines end command ">"
[*] -> [*]
word cmd-< ex-range -1 shift-lines end command "<"
[*] -> [*]
word cmd-check cbuf l2-file? if check-start g_headless @ if diags-say end else "check: not an L2 file" say-err end end command "check"
[*] -> [*]
word cmd-stack stack-line dup if say else 2drop "no stack here" say end end command "stack"
[*] -> [*]
word cmd-source ex-arg dup 0 == if 2drop "source: a file" say-err else str_copy 2dup source drop str_free end end command "source" command "so"
[*] -> [*]
word cmd-l2 ex-arg str_copy 2dup run-l2 str_free end command "l2"
[*] -> [*]
word cmd-help ex-arg help-open end command "help" command "h"
# lines
[*] -> [*]
word cmd-left 0 ex-align end command "le" command "left"
[*] -> [*]
word cmd-right 1 ex-align end command "ri" command "right"
[*] -> [*]
word cmd-center 2 ex-align end command "ce" command "center"
[*] -> [*]
word cmd-=
    g_ra @ 0 < if clarge? if say-last-line ret end nlines else ex-range nip clarge? if label-of say ret end 1 + end int>str say
end command "="
# marks, registers, undo
[*] -> [*]
word cmd-redo 0 g_count! 1 c-undo end command "red" command "redo"
# files
[*] -> [*]
word cmd-update ctb tb_modified? if ex-write drop end end command "up" command "update"
[*] -> [*]
word cmd-pwd getcwd say-str end command "pwd"
# buffers and windows
[*] -> [*]
word cmd-bfirst g_win @ g_bufs @ 0 da_get win-show end command "bf" command "bfirst"
[*] -> [*]
word cmd-blast g_win @ g_bufs @ dup da_len 1 - da_get win-show end command "bl" command "blast"
[*] -> [*]
word cmd-new NK_ROWS ex-new end command "new"
[*] -> [*]
word cmd-vnew NK_COLS ex-new end command "vne" command "vnew"
[*] -> [*]
word cmd-cwindow g_qf @ da_len if ex-copen else ex-cclose end end command "cw" command "cwindow"
[*] -> [*]
word cmd-shell 0 g_argn! ex-term end command "sh" command "shell"
# maps
[*] -> [*]
word cmd-map XM_N XM_V bor XM_O bor 0 ex-map end command "map"
[*] -> [*]
word cmd-nmap XM_N 0 ex-map end command "nmap"
[*] -> [*]
word cmd-vmap XM_V 0 ex-map end command "vmap" command "xmap"
[*] -> [*]
word cmd-omap XM_O 0 ex-map end command "omap"
[*] -> [*]
word cmd-imap XM_I 0 ex-map end command "imap"
[*] -> [*]
word cmd-cmap XM_C 0 ex-map end command "cmap"
[*] -> [*]
word cmd-noremap XM_N XM_V bor XM_O bor 1 ex-map end command "noremap"
[*] -> [*]
word cmd-nnoremap XM_N 1 ex-map end command "nnoremap"
[*] -> [*]
word cmd-vnoremap XM_V 1 ex-map end command "vnoremap" command "xnoremap"
[*] -> [*]
word cmd-onoremap XM_O 1 ex-map end command "onoremap"
[*] -> [*]
word cmd-inoremap XM_I 1 ex-map end command "inoremap"
[*] -> [*]
word cmd-cnoremap XM_C 1 ex-map end command "cnoremap"
[*] -> [*]
word cmd-unmap XM_N XM_V bor XM_O bor ex-unmap end command "unmap"
[*] -> [*]
word cmd-nunmap XM_N ex-unmap end command "nunmap"
[*] -> [*]
word cmd-vunmap XM_V ex-unmap end command "vunmap" command "xunmap"
[*] -> [*]
word cmd-ounmap XM_O ex-unmap end command "ounmap"
[*] -> [*]
word cmd-iunmap XM_I ex-unmap end command "iunmap"
[*] -> [*]
word cmd-cunmap XM_C ex-unmap end command "cunmap"
[*] -> [*]
word cmd-mapclear XM_N XM_V bor XM_O bor ex-mapclear end command "mapclear"
[*] -> [*]
word cmd-nmapclear XM_N ex-mapclear end command "nmapclear"
[*] -> [*]
word cmd-vmapclear XM_V ex-mapclear end command "vmapclear" command "xmapclear"
[*] -> [*]
word cmd-omapclear XM_O ex-mapclear end command "omapclear"
[*] -> [*]
word cmd-imapclear XM_I ex-mapclear end command "imapclear"
[*] -> [*]
word cmd-cmapclear XM_C ex-mapclear end command "cmapclear"

# The : commands: the words with command "NAME" after them.
[*] -> [*]
word define-commands
    command-count for
        command-count r@ - dup command-name rot command-fn quot cmd-define
    end
end

# What the : commands of the names (a space between) do, shown as form, for
# the help's listing of the commands.
[*, names:ptr, names_len:int, form:ptr, form_len:int, text:ptr | text_len:int] -> [*]
word doc-cmd
    48 halloc
    let na nn fa fl ta tn r in
        r na ! r 8 + nn ! r 16 + fa ! r 24 + fl ! r 32 + ta ! r 40 + tn !
        g_cmddocs r push
    end
end

# A heading in the help's listing of the commands.
[*, title:ptr | title_len:int] -> [*]
word doc-cmd-head let ta tn in "" "" ta tn doc-cmd end end

# What the : commands do (the help lists each one the table has with what
# is said of it here).
[*] -> [*]
word define-command-docs
    16 da_new g_cmddocs!
    "FILES AND QUITTING" doc-cmd-head
    "w write" ":w [FILE]" "write the buffer to its file (to FILE, which it is the buffer of from then on).  A file something else wrote since it was read, or one opened with -R, is written over only with :w!.  :[range]w FILE writes the lines (over the buffer's own file only with !), :w >> FILE appends them, :w !CMD gives them to the command and shows its output.  In what is no file's (a list, the help, a diff) :w FILE writes a copy of the text, never over a file open here; the bytes of :hex are not written" doc-cmd
    "up update" ":up" "write the buffer when it has changes" doc-cmd
    "sav saveas" ":sav[!] FILE" "write the buffer to FILE (one there already only with !), its file from then on" doc-cmd
    "f file" ":f [NAME]" "the buffer's name, whether it changed, its lines (as Ctrl-G); with NAME its file from then on" doc-cmd
    "cd lcd" ":cd [DIR]" "the working directory DIR (the home directory without one, the one before for -); the files open stay the same files.  :lcd does the same" doc-cmd
    "pwd" ":pwd" "the working directory" doc-cmd
    "q quit" ":q" "close the window; the last one quits lev.  Refused while the buffer has changes not written and no other window shows it, and, in the last window, while any buffer has; in a terminal's window while its program runs: :q! closes all the same (and ends the program)" doc-cmd
    "wq" ":wq" "write, then :q" doc-cmd
    "x" ":x" "write when the buffer changed, then :q" doc-cmd
    "qa qall" ":qa" "quit, all windows closed (refused while a buffer has changes not written or a terminal's program runs, which it names: :qa! quits all the same)" doc-cmd
    "wa" ":wa" "write every changed buffer (an error for one without a file)" doc-cmd
    "wqa" ":wqa" "write the changed buffers, then quit (not when one could not be written)" doc-cmd
    "xa" ":xa" "the same as :wqa" doc-cmd
    "e edit" ":e [FILE]" "the file in the window, or a directory's listing; without FILE the buffer's file read again (refused when it has changes, which :e! drops); :e # the buffer the window showed before (Ctrl-^)" doc-cmd
    "recover" ":recover[!]" "the buffer's text made its recovery copy's (kept in ~/.local/state/lev/recover while it has changes not written; lev says when a file opened has one); :recover! drops the copy" doc-cmd
    "r read" ":r FILE, :r !CMD" "the file's lines, or the command's output, below the cursor's line" doc-cmd
    "!" ":!CMD, :{range}!CMD" "the shell command run in a terminal's window; with a range the lines given to it and replaced by its output (:%!sort)" doc-cmd
    "open" ":open [FILE|DIR]" "a new empty buffer in the window; with FILE the file there, with DIR its listing (Enter opens the line's file or directory, - goes up, R reads it again)" doc-cmd
    "WINDOWS AND BUFFERS" doc-cmd-head
    "sp split" ":sp [FILE]" "split the window: the file (or this buffer) in a new one above" doc-cmd
    "vs vsplit" ":vs [FILE]" "split it side by side: the new window on the left" doc-cmd
    "res resize" ":res [N]" "the window's height made N lines (+N, -N: grown, shrunk by N; without N: as high as it goes)" doc-cmd
    "vert vertical" ":vert CMD" "the command side by side: :vert res [N] sizes the width, :vert sp [FILE] splits as :vs" doc-cmd
    "close" ":close" "close the window (not the last one)" doc-cmd
    "only" ":only" "close the other windows" doc-cmd
    "bn" ":bn" "the next buffer in the window" doc-cmd
    "bp" ":bp" "the buffer before" doc-cmd
    "b" ":b N|NAME" "buffer N (as :ls numbers them), or the one whose name has NAME in it" doc-cmd
    "ls" ":ls" "the buffers: % the window's, # its alternate, + one with changes not written" doc-cmd
    "bd bdelete" ":bd[!] [N|NAME]" "the buffer deleted (the window's without N): its windows show another; one with changes only with !" doc-cmd
    "bw bwipeout" ":bw[!] [N|NAME]" "the same as :bd" doc-cmd
    "bf bfirst" ":bf" "the first buffer in the window" doc-cmd
    "bl blast" ":bl" "the last buffer in the window" doc-cmd
    "ene enew" ":ene[!]" "a new empty buffer in the window (refused when this one has changes no other window shows, but with !)" doc-cmd
    "new" ":new [FILE]" "split the window: a new empty buffer (the file) in a new one above" doc-cmd
    "vne vnew" ":vne [FILE]" "the same side by side" doc-cmd
    "sv sview" ":sv FILE" "split the window: the file in the new one, read-only (as -R)" doc-cmd
    "hid hide" ":hid [CMD]" "close the window, its buffer kept with its changes (not the last window); with CMD the command" doc-cmd
    "winc wincmd" ":winc {c}" "what Ctrl-W {c} does (:wincmd j, :wincmd =)" doc-cmd
    "windo" ":windo CMD" "the command in each window of the tab page, in turn (an error stops it)" doc-cmd
    "bufdo" ":bufdo CMD" "the command in each buffer of a file, shown in the window in turn (an error stops it)" doc-cmd
    "tabdo" ":tabdo CMD" "the command in each tab page, in turn (an error stops it)" doc-cmd
    "copen" ":copen" "the quickfix list in a window at the bottom (Enter on a line goes to its place)" doc-cmd
    "cclose" ":cclose" "the quickfix list's window closed" doc-cmd
    "cw cwindow" ":cw" "the quickfix list's window opened when the list has entries, closed when it has none" doc-cmd
    "clist" ":clist" "the quickfix list, over the windows" doc-cmd
    "cn" ":cn [N]" "the quickfix list's next entry (N on)" doc-cmd
    "cnext" ":cnext [N]" "the same as :cn" doc-cmd
    "cp" ":cp [N]" "the quickfix list's entry before (N back)" doc-cmd
    "cprev" ":cprev [N]" "the same as :cp" doc-cmd
    "cc" ":cc [N]" "the quickfix list's entry N (the one it is at again)" doc-cmd
    "cfirst" ":cfirst" "the quickfix list's first entry" doc-cmd
    "clast" ":clast" "the quickfix list's last entry" doc-cmd
    "files" ":files" "the files under the working directory in a picker (as Ctrl-P)" doc-cmd
    "buffers" ":buffers" "the buffers in a picker: Enter shows the one chosen" doc-cmd
    "mksession" ":mksession[!] [FILE]" "save the session, to go on with it next time: the buffers, the tab pages and windows (their files, cursors, sizes; not those of no file), the folds and the options written as a script (Session.sl by default) that lev -S FILE or :source FILE runs to restore them" doc-cmd
    "mks" ":mks[!] [FILE]" "the same as :mksession" doc-cmd
    "tabnew" ":tabnew [FILE]" "a tab page after this one, a window on the file (an empty buffer without one)" doc-cmd
    "tabe" ":tabe [FILE]" "the same as :tabnew" doc-cmd
    "tabedit" ":tabedit [FILE]" "the same as :tabnew" doc-cmd
    "tabclose" ":tabclose [N]" "the tab page (tab page N) closed, its windows with it (not the last one)" doc-cmd
    "tabc" ":tabc" "the same as :tabclose" doc-cmd
    "tabonly" ":tabonly" "the other tab pages closed" doc-cmd
    "tabo" ":tabo" "the same as :tabonly" doc-cmd
    "tabn" ":tabn [N]" "the next tab page, or tab page N (as gt)" doc-cmd
    "tabnext" ":tabnext [N]" "the same as :tabn" doc-cmd
    "tabp" ":tabp [N]" "the tab page before, N back (as gT)" doc-cmd
    "tabprevious" ":tabprevious [N]" "the same as :tabp" doc-cmd
    "tabfirst" ":tabfirst" "the first tab page" doc-cmd
    "tablast" ":tablast" "the last tab page" doc-cmd
    "tabs" ":tabs" "the tab pages and their windows' files" doc-cmd
    "mcall" ":mcall [RE]" "a cursor at each match of the pattern (without one: of the word at the cursor, or what Ctrl-N looks for)" doc-cmd
    "blame" ":blame" "who changed the cursor's line last, when, and the commit's summary" doc-cmd
    "gdiff" ":gdiff" "compare with git: the buffer's changes since what was last added or committed (git's index; the text as it is now), in a window" doc-cmd
    "git" ":git ARGS" "git ARGS in a window, in the file's directory" doc-cmd
    "fold" ":[range]fold" "a fold over the lines, closed" doc-cmd
    "folddefs" ":folddefs" "in an L2 file, each definition that takes more than its line folded, closed" doc-cmd
    "grep" ":grep RE [PATH...]" "find in files: the lines the pattern matches in all files under the working directory (or in the files and under the directories named) on the quickfix list" doc-cmd
    "cdiag" ":cdiag" "the buffer's diagnostics (from :check) on the quickfix list" doc-cmd
    "earlier" ":earlier [N|Ns|Nm|Nh|Nd]" "N changes back in the order they were made (g-), or the text as it was that long before (:earlier 10m: ten minutes ago, 1h: an hour)" doc-cmd
    "later" ":later [N|Ns|Nm|Nh|Nd]" "N changes on (g+), or the text as it was that long after" doc-cmd
    "undolist" ":undolist" "the last change of each branch of the undo tree: its number, how many changes, when" doc-cmd
    "u undo" ":u [N]" "undo (as u); with N the text as it was after change N (0: as opened)" doc-cmd
    "red redo" ":red" "redo (as Ctrl-R)" doc-cmd
    "EDITING" doc-cmd-head
    "s su substitute" ":[range]s/re/text/[flags] [count]" "search and replace: the matches of re (a vim pattern, as / takes it) replaced by text: in each line the first, each with g; the character after s is the delimiter (\\/ in re: the delimiter itself), an empty re the last search; in text & and \\0 the match, \\1 ... \\9 the groups, ~ the last text, \\r a new line, \\u \\l the next letter's case, \\U \\L the case until \\E; flags: g, c (each asked: y n a q l), n (the matches counted, none replaced), e (no error when none), i and I (case ignored, not), & (the last flags, first); count: that many lines from the range's last; :s [flags] the last again" doc-cmd
    "& ~" ":[range]&[&][flags] [count], :[range]~[&][flags]" "the last :s again on the range (&&: with its flags); ~: with the last search as its pattern" doc-cmd
    "d" ":[range]d [x] [N]" "delete the lines (into register x; N lines from the range's last)" doc-cmd
    "y yank" ":[range]y [x] [N]" "yank the lines (into register x; N lines from the range's last); the cursor stays" doc-cmd
    "pu put" ":[line]pu[!] [x]" "the register's text as lines below the line (above it with !; :0put above the first), the cursor on the last" doc-cmd
    "m move" ":[range]m {line}" "move the lines below the line (0: above the first; :m+1, :m-2, :m$)" doc-cmd
    "t co copy" ":[range]t {line}" "copy the lines below the line (:t. doubles the cursor's line, :t0 puts a copy first)" doc-cmd
    "j join" ":[range]j[!] [N]" "join the lines as J does (the cursor's line and the next without a range; N lines from the range's last); with ! nothing put between them, nothing taken away" doc-cmd
    "le left" ":[range]le [N]" "the lines' indentation made N columns (none without N)" doc-cmd
    "ri right" ":[range]ri [W]" "the lines' text put at the end of W columns (80 without W)" doc-cmd
    "ce center" ":[range]ce [W]" "the lines' text put in the middle of W columns (80 without W)" doc-cmd
    "ret retab" ":[range]ret[!] [N]" "the white space let tabs in the lines (all without a range) made again for tabstop N (spaces alone too with !; spaces only with expandtab), the text where it showed; tabstop is N then" doc-cmd
    "=" ":[range]=" "the number of the last line (of the range's last)" doc-cmd
    "g global" ":[range]g/RE/CMD" "CMD (a : command) on each line RE matches (the whole file without a range); :g! and :v the lines it does not match; without CMD the lines shown" doc-cmd
    "v vglobal" ":[range]v/RE/CMD" "the same as :g!" doc-cmd
    "sor sort" ":[range]sort[!] [n] [i] [u]" "the lines (all without a range) sorted: n by their first number, i case ignored, u the same ones once, ! the other way" doc-cmd
    "norm normal" ":[range]normal KEYS" "the keys (as maps write them: <Esc>, <CR>) run in normal mode, on each line of the range; with ! no map applies to them" doc-cmd
    ">" ":[range]>" "indent the lines by sw columns" doc-cmd
    "<" ":[range]<" "unindent them" doc-cmd
    "set" ":set OPTION..." "set options: see |options|" doc-cmd
    "noh" ":noh" "the search's matches no longer highlighted, until the next search" doc-cmd
    "MARKS AND REGISTERS" doc-cmd-head
    "ma mark" ":[line]ma {a-z}" "the mark at the line's start (the cursor's line without one)" doc-cmd
    "k" ":[line]k{a-z}" "the same as :mark (:ka, :'<k b)" doc-cmd
    "marks" ":marks [CHARS]" "the marks set (those of CHARS): their lines, columns and text" doc-cmd
    "delm delmarks" ":delm {marks}" "the marks taken away (a-z; a-d for a span of them); :delm! all of them" doc-cmd
    "reg registers" ":reg [CHARS]" "the registers that have text (those of CHARS): \" 0 a-z +, : the last command line, / the last search" doc-cmd
    "di display" ":di [CHARS]" "the same as :registers" doc-cmd
    "ju jumps" ":ju" "the jump list, oldest first, > where Ctrl-O and Ctrl-I are" doc-cmd
    "MAPS" doc-cmd-head
    "map nmap vmap xmap omap imap cmap" ":map {lhs} {rhs}" "the keys lhs type rhs's (in the notation :normal reads: <CR>, <Esc>, <C-x>, <Leader> is \\, <Space>, <Nop> none): :nmap in normal mode, :vmap and :xmap in visual mode, :omap after an operator, :map in those three, :imap in insert mode, :cmap on the command line, :map! in those two.  A map's keys may themselves be mapped.  The keys that start a map wait for the rest (a second, on a terminal).  {lhs} alone lists the maps that start with it, nothing all of them; <silent> and the like before {lhs} are taken as said" doc-cmd
    "noremap nnoremap vnoremap xnoremap onoremap inoremap cnoremap" ":noremap {lhs} {rhs}" "the same, rhs's keys with no map applying to them" doc-cmd
    "unmap nunmap vunmap xunmap ounmap iunmap cunmap" ":unmap {lhs}" "the map of lhs taken away (:unmap! insert mode's and the command line's)" doc-cmd
    "mapclear nmapclear vmapclear xmapclear omapclear imapclear cmapclear" ":mapclear" "the maps taken away (:mapclear! insert mode's and the command line's)" doc-cmd
    "L2 FILES" doc-cmd-head
    "check" ":check" "the compiler's check of the L2 file, now (with :set check it runs after each :w too)" doc-cmd
    "stack" ":stack" "the stack after the token at the cursor, as a message" doc-cmd
    "doc" ":doc [WORD]" "the word's effect, place, comment and source (the word at the cursor's without WORD), in a window" doc-cmd
    "expand" ":expand" "what the macros on the cursor's line expand to (the compiler's --macro-preview)" doc-cmd
    "fix" ":[range]fix" "the fix of the message on the cursor's line made (g. too), a list when there are several: the compiler's, or the language server's quick fixes" doc-cmd
    "fixall" ":fixall" "every certain fix in the file made, as one change for u; those to choose from are left" doc-cmd
    "rename" ":rename NEW" "the word at the cursor renamed: by its language server (in the buffers and the files on the disk), else in the L2 buffers open (its uses, &NAME, its definition, its effect), when the file defining it is one of them" doc-cmd
    lx-cmd-docs cm-cmd-docs rp-cmd-docs lw-cmd-docs le-cmd-docs hx-cmd-docs
    "asm" ":asm [-ON] [WORD]" "the machine code of the word at the cursor (or WORD) in a pane at the right, built with -ON (-O2 at first): its size, each line's source line; the cursors there and in the source kept together, built again at :w" doc-cmd
    "effect" ":effect [EFFECT]" "the effect of the word at the cursor written above it, as the compiler finds it (g[); with an EFFECT the words whose stack effect has EFFECT's shape ([*, ptr | int] -> [* | int]: as many inputs and outputs, names ignored) in a picker: those the analysis read, or the L2 server's" doc-cmd
    "fmt" ":fmt" "format the buffer: by its language server (:'<,'>fmt the lines, when it can), else as l2 fmt does (one change, for u)" doc-cmd
    "action" ":action" "the language server's code actions at the cursor (or for the lines) in a menu; the one chosen made" doc-cmd
    "symbols" ":symbols" "the buffer's symbols (its language server's) in a picker; to the one chosen" doc-cmd
    "wsymbols" ":wsymbols [QUERY]" "the project's symbols with QUERY in their names (the language server's) in a picker" doc-cmd
    "lsp" ":lsp [restart|stop|log]" "the language servers (those running, those configured); restart or stop the buffer's, its stderr; :lsp server NAME EXTS CMD..., :lsp root NAME MARKERS configure one" doc-cmd
    "PROGRAMS IN WINDOWS" doc-cmd-head
    "term" ":term [CMD]" "a shell, or sh -c CMD, in a window" doc-cmd
    "sh shell" ":sh" "a shell in a window (as :term)" doc-cmd
    "repl" ":repl [FILE]" "the compiler's REPL in a window (FILE loaded first; the stack shown after each line)" doc-cmd
    "run" ":run" "the L2 file (written first when it changed) built and run, in a window" doc-cmd
    "test" ":test [ARGS]" "run the project's tests (l2 test) in a window" doc-cmd
    "send" ":[range]send" "type the lines (without a range: the definition at the cursor) to the REPL's window, starting the REPL when none runs" doc-cmd
    "attach" ":attach [PID]" "the running program (built with l2s --live) :patch sends to; without PID the only one that runs, or which it is" doc-cmd
    "detach" ":detach" "no program is attached any more" doc-cmd
    "patch" ":[range]patch" "the definition at the cursor (or the lines) compiled and put into the attached program while it runs; its errors shown in place (]d [d)" doc-cmd
    "docs" ":docs [QUERY]" "the documentation explorer, l2docs, in a window; its E opens the entry's file here" doc-cmd
    "db" ":db [ARGS]" "the L2 file built with --debug and run in l2db, in a window that takes the keys; its stops shown in the file's window" doc-cmd
    dbg-cmd-docs
    ms-cmd-docs
    on-cmd-docs
    lv-cmd-docs
    "SCRIPTS" doc-cmd-head
    "source so" ":source FILE" "evaluate the file as a script (:so FILE too)" doc-cmd
    "l2" ":l2 CODE" "evaluate a line of L2; what it prints, and what it leaves on the stack, is shown" doc-cmd
    "unload" ":unload FILE" "take away what the script registered (the maps, commands and words it replaced back)" doc-cmd
    "HELP" doc-cmd-head
    "help h" ":help [TOPIC]" "this help (:h too): a topic, a key, :NAME, a script's word; other words are searched for in all of it" doc-cmd
end
