# tools/lev/terminal - programs in windows (:term, :repl, :run, :test) (a part of
# tools/lev/main.sl).

[* | buf:Buf] -> [* | bool]
word term? Buf.term@ 0 != end

# Text at the end of the terminal's buffer (counted as saved), the cursors
# at the end going on with it.
[*, buf:Buf, addr:ptr | len:int] -> [*]
word term-append
    let b:Buf a n in
        n 0 == if ret end
        b.tb@
        let tb in
            tb tb_len
            let old in
                tb old a n tb_insert
                tb tb_mark_saved
                g_wins @ da_len for j in
                    j g_wins @ swap da_get
                    dup Win.buf@ b == if
                        dup Win.cur@ tb_mark_pos old >= if Win.cur@ tb tb_len tb_mark_set else drop end
                    else
                        drop
                    end
                end
            end
        end
    end
end

# The window shows the terminal's buffer, its cursor on the screen's text
# (not in the lines that went off it), so it goes on with the program's.
[*, win:Win | buf:Buf] -> [* | bool]
word term-at-cursor?
    let w:Win b:Buf in
        w.buf@ b != if 0 ret end
        w.cur@ tb_mark_pos b.term@ Term.hist@ >=
    end
end

# Where the program's cursor is in its buffer.
[* | buf:Buf] -> [* | pos:any]
word term-cursor
    Buf.term@ dup Term.hist@ swap Term.scur@ +
end

# The buffer brought up to the terminal's screen: the lines that went off
# it kept before it, the screen's text replaced (only where it changed),
# the windows on it following the program's cursor; on the alternate
# screen they show the screen from its top.
[* | buf:Buf] -> [*]
word term-redraw
    dup Buf.term@
    let b:Buf t:Term in
        b.tb@ t.vt@
        let tb v in
            # (the program's questions answered)
            v vt_take_reply
            let ra rn in
                rn 0 > t.fd@ 0 >= and if t.fd@ ra rn write_all ignore end
                ra rn str_free
            end
            # (the windows that follow, as they were: on the screen's text, or typing to it)
            4 da_new
            g_wins @ da_len for j in
                j g_wins @ swap da_get
                dup b term-at-cursor? over Win.buf@ b == g_mode @ M_INSERT == and or if da_push else drop end
            end
            v vt_take_scrolled v vt_text
            let follow sa sn na nn cur in
                sa sn na nn str_cat
                let ca cn in
                    # (the parts the old text and the new share, at their start and end)
                    t.scr@ t.scrn@
                    let oa on in
                        0 while dup on < over cn < and and-if oa over + u8@ ca 2 pick + u8@ == end do 1 + end
                        0 while dup on 3 pick - < over cn 4 pick - < and
                            and-if oa on + over - 1 - u8@ ca cn + 2 pick - 1 - u8@ == end do 1 + end
                        let pre suf in
                            on pre - suf - cn pre - suf - or if
                                tb t.hist@ pre + on pre - suf - ca pre + cn pre - suf - tb_replace
                            end
                        end
                        oa if oa on str_free end
                    end
                    ca cn str_free
                end
                sa sn str_free
                t t.hist@ sn + Term.hist!
                na t.scr! nn t.scrn! cur t.scur!
                tb tb_mark_saved
                follow da_len for j in
                    j follow swap da_get
                    dup Win.cur@ b term-cursor tb_mark_set
                    v vt_alt? if dup tb t.hist@ tb_line_of Win.top! end
                    drop
                end
                follow da_free
            end
        end
    end
end

# What the terminal's program asked of lev (vt.sl's OSC 51 requests): open
# FILE:LINE (l2docs' E), in the window that shows a file; show FILE:LINE
# (l2db's stops) there too, the terminal's window keeping the keys.
[* | buf:Buf] -> [*]
word term-requests
    Buf.term@ Term.vt@ vt_take_requests
    let ra rn in
        rn if
            ra rn lines
            let sl in
                sl strlist_len for j in
                    j sl swap strlist_get
                    2dup "open " starts_with? if 5 - swap 5 + swap open-place continue end
                    2dup "show " starts_with? if 5 - swap 5 + swap show-place continue end
                    2drop
                end
                sl strlist_free
            end
        end
        ra rn str_free
    end
end

# The file in a window that shows files, the cursor at the line and the column
# (from 1).
[*, path:ptr, path_len:int, line:int | col:int] -> [*]
word show-at
    let pa pn l c in
        # (a copy: the text it is a part of may go)
        pa pn str_copy
        let fa fn in
            file-window g_win!
            g_win @ fa fn buf-open win-show
            fa fn str_free
        end
        jump-push
        l 1 - 0 max true-line nlines 1 - min dup lstart c 1 max 1 - + swap lend min cpos! clamp-normal set-want
    end
end

# FILE:LINE[:COL] opened, in the window that shows a file (the place in
# the jump list).
[*, addr:ptr | len:int] -> [*]
word open-place
    place-in
    let pa pn l c found in
        found not if ret end
        # (typing to a terminal stops: the keys go to the file's window)
        g_mode @ M_INSERT == if g_mode M_NORMAL ! end
        pa pn l c show-at
    end
end

# FILE:LINE[:COL] shown in the window that shows a file, the current window
# and the mode kept.
[*, addr:ptr | len:int] -> [*]
word show-place
    g_win @ g_mode @
    let w m in
        open-place
        g_win w ! g_mode m !
    end
end

# Output of the program: drawn on its screen (vt.sl), and the buffer
# brought up to it.
[*, buf:Buf, addr:ptr | len:int] -> [*]
word term-feed
    let b:Buf a n in
        b.term@ Term.vt@ a n vt_feed
        b term-redraw
        b term-requests
    end
end

# The program ended: its exit code at the end of the buffer.
[*, buf:Buf | code:int] -> [*]
word term-ended
    let b:Buf code in
        b.term@
        let t:Term in
            t.done@ if ret end
            1 t.done! code t.code!
            git-forget-all
            t.w@ if t.w@ ev_cancel 0 t.w! end
            # (what it wrote and was not read yet: read to the end, 4 MB at most)
            t.fd@ 0 >= if
                1024 for
                    t.fd@ POLLIN 0 wait_fd ignore 0 <= if break end
                    b term-read 0 <= if break end
                end
            end
            t.fd@ 0 >= if t.fd@ close ignore -1 t.fd! end
            64 strbuf_new
            b.tb@ dup tb_len 0 > if dup tb_len 1 - tb_byte 10 != if 10 strbuf_append_char end else drop end
            "[exited " strbuf_append code strbuf_append_int "]" strbuf_append
            dup strbuf_str b -rot term-append strbuf_free
            # (typing to it ends)
            cbuf b == g_mode @ M_INSERT == and if g_mode M_NORMAL ! end
        end
        b ms-ended
    end
end

# What the program wrote, read (once) and fed: the bytes read (0 or less:
# its output ended).
[* | buf:Buf] -> [* | n:int]
word term-read
    4096 alloc
    let b:Buf buf in
        b.term@ Term.fd@ buf 4096 read ignore
        dup 0 > if b buf 2 pick term-feed end
        buf 4096 free
    end
end

# Without a terminal: the program's output read until it pauses (the first
# wait as long as the term's wait, then 150 ms), ends (then waited for), or
# went on for ten seconds.
[* | buf:Buf] -> [*]
word term-pump
    dup Buf.term@ monotonic_ns 10000000000 +
    let b t:Term dl in
        t.done@ if ret end
        t.wait@
        let ms in
            while t.fd@ POLLIN ms wait_fd ignore 0 > do
                b term-read 0 <= if
                    b t.pid@ 2000 lsp-reap term-ended ret
                end
                monotonic_ns dl >= if break end
                150 ms!
            end
            0 t.wait!
        end
    end
end

# Without a terminal: every running program's output read.
[*] -> [*]
word pump-terms
    g_bufs @ da_len for j in j g_bufs @ swap da_get dup term? if term-pump else drop end end
end

# The command on a pseudo-terminal, its output a new buffer in a window
# above the current one.
[*, cmd:ptr, name:ptr | name_len:int] -> [*]
word term-start
    let cmd na nn in
        g_win @ Win.h@ 2 / 5 max g_win @ Win.w@ 20 max
        let rows cols in
            # (the program knows it is in lev's terminal, an xterm's)
            cmd "LEV_TERM" "1" cmd_env "TERM" "xterm-256color" cmd_env drop
            cmd rows cols pty_spawn
            let pid fd err in
                cmd cmd_free
                err if "cannot start the program: " err strerror str_cat say-err-str ret end
                tb_new buf-new
                Term.size halloc dup Term.size 0 memset
                let b t in
                    t pid Term.pid! t fd Term.fd! t rows Term.rows! t cols Term.cols!
                    t rows cols vt_new dup 1 vt_split_rows Term.vt!
                    t 0 Term.w! t 0 Term.cw! t g_term_wait @ Term.wait!
                    b t Buf.term!
                    na nn str_copy b swap Buf.namen! b swap Buf.name!
                    NK_ROWS b win-split
                    g_headless @ if
                        b term-pump
                    else
                        t g_loop @ fd EPOLLIN q( b | drop b term-read 0 <= if b Buf.term@ dup Term.w@ ev_cancel 0 Term.w! end draw g_scr @ tui_render ) ev_on_fd ignore Term.w!
                        t g_loop @ pid q( b | b swap term-ended draw g_scr @ tui_render ) ev_child ignore Term.cw!
                    end
                end
            end
        end
    end
end

# Bytes to the program, as typed.
[*, buf:Buf, addr:ptr | len:int] -> [*]
word term-send
    let b:Buf a n in
        b.term@
        let t:Term in
            t.done@ if ret end
            t.fd@ a n write_all ignore
            3000 t.wait!
        end
    end
end

# The letter ending what an xterm sends for an arrow, Home, End or F1-F4
# (0 for another key).
[* | key:int] -> [* | letter:int]
word key-csi-letter
    let k in
        k TUI_KEY_UP == if 65 ret end
        k TUI_KEY_DOWN == if 66 ret end
        k TUI_KEY_RIGHT == if 67 ret end
        k TUI_KEY_LEFT == if 68 ret end
        k TUI_KEY_HOME == if 72 ret end
        k TUI_KEY_END == if 70 ret end
        k TUI_KEY_F1 >= k TUI_KEY_F1 3 + <= and if k TUI_KEY_F1 - 80 + ret end
        0
    end
end

# The number in what an xterm sends for Insert, Delete, PgUp, PgDn and
# F5-F12 (\e[N~; 0 for another key).
[* | key:int] -> [* | n:int]
word key-tilde
    let k in
        k TUI_KEY_INSERT == if 2 ret end
        k TUI_KEY_DELETE == if 3 ret end
        k TUI_KEY_PGUP == if 5 ret end
        k TUI_KEY_PGDN == if 6 ret end
        k TUI_KEY_F1 4 + < k TUI_KEY_F12 > or if 0 ret end
        # (F5 15, F6-F10 17-21, F11 23, F12 24)
        k TUI_KEY_F1 - 4 -
        dup 0 == if drop 15 ret end
        dup 5 <= if 16 + ret end
        17 +
    end
end

# What a terminal (an xterm) sends for the key, Shift, Alt and Ctrl on the
# named ones too (lev's own buffer: valid until the next; "" for a key it
# has none for).
[* | key:int] -> [*, addr:ptr | len:int]
word key-bytes
    g_keyseq @ 0 == if 16 strbuf_new g_keyseq! end
    g_keyseq @ strbuf_reset drop
    let k in
        k 16777215 band
        1 k TUI_MOD_SHIFT band if 1 + end k TUI_MOD_ALT band if 2 + end k TUI_MOD_CTRL band if 4 + end
        g_keyseq @
        let b m sb in
            b TUI_KEY_ENTER == if m 1 - 2 band if sb 27 strbuf_append_char drop end sb 13 strbuf_append_char strbuf_str ret end
            b 1114112 < if
                m 1 - 2 band if sb 27 strbuf_append_char drop end
                8 alloc
                let buf in
                    sb buf buf b utf8_encode strbuf_append drop
                    buf 8 free
                end
                sb strbuf_str ret
            end
            b TUI_KEY_BACKTAB == if "\e[Z" ret end
            b key-csi-letter
            let l in
                l if
                    sb 27 strbuf_append_char
                    m 1 == if
                        b TUI_KEY_F1 >= if 79 else 91 end strbuf_append_char
                    else
                        "[1;" strbuf_append m strbuf_append_int
                    end
                    l strbuf_append_char strbuf_str ret
                end
            end
            b key-tilde
            let t in
                t if
                    sb "\e[" strbuf_append t strbuf_append_int
                    m 1 > if 59 strbuf_append_char m strbuf_append_int end
                    126 strbuf_append_char strbuf_str ret
                end
            end
            ""
        end
    end
end

# A key typed to the current buffer's program (insert mode in a terminal's
# buffer): Esc goes back to normal mode, Ctrl-\ sends an Esc.
[* | key:int] -> [*]
word term-key
    let k in
        k TUI_KEY_ESC == if g_mode M_NORMAL ! clamp-normal ret end
        cbuf Buf.term@ Term.vt@
        let v in
            k is? [TUI_KEY_PASTE_START | TUI_KEY_PASTE_END] if
                v vt_bracketed_paste? if cbuf k TUI_KEY_PASTE_START == if "\e[200~" else "\e[201~" end term-send end
                ret
            end
            k 28 == if cbuf "\e" term-send ret end
            v vt_app_cursor? if
                k TUI_KEY_UP == if cbuf "\eOA" term-send ret end
                k TUI_KEY_DOWN == if cbuf "\eOB" term-send ret end
                k TUI_KEY_RIGHT == if cbuf "\eOC" term-send ret end
                k TUI_KEY_LEFT == if cbuf "\eOD" term-send ret end
                k TUI_KEY_HOME == if cbuf "\eOH" term-send ret end
                k TUI_KEY_END == if cbuf "\eOF" term-send ret end
            end
        end
        cbuf k key-bytes term-send
        cbuf term-cursor cpos!
    end
end

# i a A I o in a terminal's buffer: typing to its program, the cursor at
# the end.
[*] -> [*]
word term-insert
    cbuf Buf.term@ Term.done@ if "the program has ended" say-err ret end
    g_mode M_INSERT ! cbuf term-cursor cpos!
end

# The program told the window's size when it changed.
[* | win:Win] -> [*]
word term-resize
    dup Win.buf@ Buf.term@
    let w:Win t:Term in
        t.done@ if ret end
        t.rows@ w.h@ != t.cols@ w.w@ != or if
            t w.h@ Term.rows! t w.w@ Term.cols!
            t.vt@ w.h@ 1 max w.w@ 1 max vt_resize
            t.fd@ w.h@ 1 max w.w@ 1 max pty_resize ignore
            w.buf@ term-redraw
        end
    end
end

# sh -c TEXT.
[*, addr:ptr | len:int] -> [* | cmd:ptr]
word sh-cmd
    let a n in "sh" cmd_new "-c" cmd_arg a n cmd_arg end
end

# :term [CMD]: a shell, or the command, in a window.
[*] -> [*]
word ex-term
    ex-arg dup 0 == if
        2drop "SHELL" getenv drop dup 0 == if 2drop "sh" end
        2dup cmd_new -rot "[term] " 2swap str_cat
    else
        2dup sh-cmd -rot "[term] " 2swap str_cat
    end
    term-start-named
end command "term"

# term-start with a name it frees.
[*, cmd:ptr, name:ptr | name_len:int] -> [*]
word term-start-named
    let c na nn in c na nn term-start na nn str_free end
end

# :docs [QUERY]: l2docs (beside lev, or on the PATH) in a window, typed to;
# its E opens the entry's file here.
[*] -> [*]
word ex-docs ex-arg docs-open end command "docs"

# l2docs' path (a new string): the one beside lev, else the name for the PATH.
[*] -> [*, addr:ptr | len:int]
word docs-program
    "/proc/self/exe" realpath ignore
    let ea en in
        ea en path_dir "l2docs" path_join
        ea en str_free
    end
    2dup is_file? not if str_free "l2docs" str_copy end
end

# The documentation explorer in a window, on the query.
[*, query:ptr | query_len:int] -> [*]
word docs-open
    docs-program let qa qn da dn in
        da dn cmd_new
        qn if "--query" cmd_arg qa qn cmd_arg end
        "[docs]" term-start
        da dn str_free
    end
    cbuf term? if g_mode M_INSERT ! cbuf term-cursor cpos! end
end

# :repl [FILE]: the compiler's REPL (FILE loaded first, the stack shown
# after each line), in a window.
[*] -> [*]
word ex-repl
    find-compiler
    g_compiler @ g_compiler_n @ cmd_new "--repl" cmd_arg
    ex-arg dup if cmd_arg else 2drop end
    # (the stack after each line)
    "L2_REPL_STACK" "1" cmd_env
    "[repl]" term-start
end command "repl"

# The window's buffer whose name starts with NAME last started and still
# running, or 0.
[*, name:ptr | name_len:int] -> [* | buf:Buf]
word running-term
    let na nn in
        0
        g_bufs @ da_len for j in
            j g_bufs @ swap da_get
            let b:Buf in
                b term? if
                    b.term@ Term.done@ not b buf-name na nn starts_with? and if drop b end
                end
            end
        end
    end
end

# The REPL window's buffer last started and still running, or 0.
[*] -> [* | buf:Buf]
word repl-buf "[repl]" running-term end

# :db [ARGS]: the buffer (an L2 file) written when it changed, then built
# with --debug and run in l2db (`l2 db`), in a window that takes the keys;
# its stops are shown in the file's window.
[*] -> [*]
word ex-db
    cbuf l2-file? not if "db: not an L2 file" say-err ret end
    ctb tb_modified? if ex-write not if ret end end
    "l2" root-file
    let la ln in
        la ln cmd_new "db" cmd_arg ctb tb_path cmd_arg
        ex-arg dup if split_ws let ws in ws strlist_len for j in j ws swap strlist_get cmd_arg end ws strlist_free end else 2drop end
        "[db] " ctb tb_path str_cat term-start-named
        la ln str_free
    end
    cbuf term? if g_mode M_INSERT ! cbuf term-cursor cpos! end
end command "db"

# Whether the line is blank or starts with a space or a tab.
[* | line:int] -> [* | bool]
word indented?
    ltext
    let a n in
        n 0 == if 1 ret end
        a u8@ 32 == a u8@ 9 == or
    end
end

# Whether the line is a definition's `end` (at its start).
[* | line:int] -> [* | bool]
word end-line? ltext rtrim "end" streq end

# The lines of the definition at the cursor: from the line above that
# starts it (not indented) down to its `end` line (the line itself when it
# ends with end, or when no `end` follows).
[*] -> [*, first:any | last:any]
word def-lines
    cline dup end-line? if 1 - 0 max end
    while dup 0 > and-if dup indented? end do 1 - end
    dup ltext rtrim
    let s a n in
        a n " end" ends_with? if s s ret end
        s 1 +
        while dup nlines < and-if dup end-line? not end do 1 + end
        dup nlines >= if drop s s cline max ret end
        s swap
    end
end

# :[range]send: the lines (the definition at the cursor for no range) typed
# to the REPL's window, started first (:repl) when there is none.
[*] -> [*]
word ex-send
    g_ra @ 0 < if def-lines else ex-range end
    let l1 l2 in
        256 strbuf_new
        l1
        while dup l2 <= do
            dup ltext let text:str in over text strbuf_append 10 strbuf_append_char drop text str_free end
            1 +
        end
        drop
        let sb in
            # (a REPL started for none, the cursor kept in this window)
            repl-buf
            dup 0 == if drop g_win @ ex-repl g_win! repl-buf end
            dup 0 == if drop sb strbuf_free "send: no REPL" say-err ret end
            sb strbuf_str term-send
            sb strbuf_free
        end
    end
    "sent to the REPL" say
end command "send"

# How many sockets of programs built with --live there are, and the last
# one's PID.
[*] -> [*, how-many:any | pid:int]
word live-pids
    "XDG_RUNTIME_DIR" getenv not if 2drop 0 0 ret end
    0 0
    let d dn k pid in
        d dn listdir ignore
        let dl in
            dl dl_len for j in
                j dl swap dl_name
                2dup "l2-live-" starts_with? if 8 - swap 8 + swap parse_int else 2drop 0 0 end
                if
                    # (not one whose program was killed)
                    dup as Pid 0 kill if drop else pid! 1 k+! end
                else drop end
            end
            dl dl_free
        end
        k pid
    end
end

# :attach [PID]: the program :patch sends to.
[*] -> [*]
word ex-attach
    ex-arg dup if
        parse_int not if drop "attach: a PID" say-err ret end
    else
        2drop
        g_live_pid @ dup 0 == if
            drop live-pids
            swap 1 != if drop "attach: which one? (l2 live lists the programs built with --live)" say-err ret end
        end
    end
    g_live_pid!
    "attached to process " g_live_pid @ int>str str_cat say-str
end command "attach"

[*] -> [*]
word ex-detach 0 g_live_pid! "detached" say end command "detach"

# The place in a line `  --> PATH:LINE:COLUMN` (from 1).
[*, line:ptr | len:int] -> [*, path:ptr|0, path_len:int, line:int, column:int | bool]
word live-place
    trim
    let a n in
        a n "--> " starts_with? not if 0 0 0 0 0 ret end
        4 a+! -4 n+!
        a n 58 last_index_of_byte
        let i in
            i 0 <= if 0 0 0 0 0 ret end
            a i 58 last_index_of_byte
            let j in
                j 0 <= if 0 0 0 0 0 ret end
                a j
                a j 1 + + i j 1 + - parse_int drop
                a i 1 + + n i 1 + - parse_int drop
                1
            end
        end
    end
end

# A diagnostic of the buffer's (line and column from 0).
[*, message:ptr, len:int, line:int | column:int] -> [*]
word live-diag
    Diag.size halloc
    let m mn line col d in
        d line Diag.line! d col Diag.col! d 1 Diag.len!
        d m mn "warning" index_of 0 >= if 2 else 1 end Diag.sev!
        d m mn str_copy d swap Diag.msgn! Diag.msg!
        d 0 Diag.rec!
        g_live_buf @ Buf.diags@ d da_push g_live_buf @ swap Buf.diags!
    end
end

# What the program answered, on the buffer: each message with the place
# that follows it (one in another file, or with none, at the definition).
[*, reply:ptr | len:int] -> [*]
word live-diags
    g_live_buf @ diags-clear
    g_live_buf @ g_live_chg @ Buf.diag_chg!
    g_live_buf @ buf-abs
    let pa pn in
        lines
        0 0
        let sl m mn in
            sl strlist_len for j in
                j sl swap strlist_get
                let a n in
                    # (the messages start their lines; what is indented says
                    # more about one)
                    n 0 > and-if a u8@ 32 != end if
                        mn 0 > if m mn g_live_line @ 0 live-diag end
                        a n "live: replaced" starts_with? a n "live: new word" starts_with? or
                        a n "emitted" ends_with? or if 0 mn! else a m! n mn! end
                    elif mn 0 > if
                        a n live-place
                        let p k line col ok in
                            ok if
                                m mn
                                p k pa pn streq if line 1 - 0 max col 1 - 0 max else g_live_line @ 0 end
                                live-diag
                                0 mn!
                            end
                        end
                    end
                end
            end
            mn 0 > if m mn g_live_line @ 0 live-diag end
            sl strlist_free
        end
        pa pn str_free
    end
end

# The answer is read: shown, its errors in place.
[*] -> [*]
word live-done
    g_live_w @ if g_live_w @ ev_cancel 0 g_live_w! end
    g_live_fd @ 1 - close ignore 0 g_live_fd!
    g_live_out @ strbuf_str live_answer
    let r rn status in
        g_live_buf @ if r rn live-diags end
        # (its first line; the program that ended says nothing)
        r rn 2dup 10 index_of_byte dup 0 < if drop else nip end
        dup 0 == if 2drop "live: nothing changed" end
        status if say-err else say end
    end
    g_headless @ not if draw g_scr @ tui_render end
end

# What has come of the answer, read (until it would block).
[*] -> [* | ended:bool]
word live-read
    4096 alloc
    let buf in
        begin
            g_live_fd @ 1 - buf 4096 read
            if drop buf 4096 free 0 ret end
            dup 0 == if drop buf 4096 free 1 ret end
            g_live_out @ buf rot strbuf_append drop
        again
    end
end

# :[range]patch: the definition at the cursor (or the lines) compiled by the
# attached program and put into it while it runs.
[*] -> [*]
word ex-patch
    cbuf l2-file? not if "patch: not an L2 file" say-err ret end
    g_live_fd @ if "patch: the one before is not answered yet" say-err ret end
    g_live_pid @ 0 == if ex-attach g_live_pid @ 0 == if ret end end
    g_ra @ 0 < if def-lines else ex-range end
    let l1 l2 in
        256 strbuf_new
        l1
        while dup l2 <= do
            dup ltext let text:str in over text strbuf_append 10 strbuf_append_char drop text str_free end
            1 +
        end
        drop
        cbuf buf-abs
        let sb pa pn in
            g_live_pid @ pa pn l1 1 + sb strbuf_str live_connect
            sb strbuf_free pa pn str_free
        end
        let fd err in
            err if
                "patch: no program built with --live is process " g_live_pid @ int>str str_cat say-err-str
                0 g_live_pid! ret
            end
            g_live_out @ 0 == if 256 strbuf_new g_live_out! end
            g_live_out @ strbuf_reset drop
            g_live_fd fd 1 + ! g_live_buf cbuf ! g_live_line l1 ! g_live_chg cbuf buf-seq !
            g_headless @ if
                # (no loop: waited for)
                live-read drop live-done
            else
                "sent to the program" say
                fd dup F_GETFL 0 syscall.fcntl O_NONBLOCK bor F_SETFL swap syscall.fcntl drop
                g_live_w g_loop @ fd EPOLLIN q( drop live-read if live-done end ) ev_on_fd ignore !
            end
        end
    end
end command "patch"

# :run: the buffer (an L2 file) written when it changed, then built and run
# by the compiler (--run), in a window.
[*] -> [*]
word ex-build-run
    cbuf l2-file? not if "run: not an L2 file" say-err ret end
    ctb tb_modified? if ex-write not if ret end end
    find-compiler
    # (the program built where temporary files go, not beside the file)
    g_compiler @ g_compiler_n @ cmd_new ctb tb_path cmd_arg "--run" cmd_arg
    "-o" cmd_arg run-output cmd_arg
    "[run] " ctb tb_path str_cat term-start-named
end command "run"

# Where :run builds the program: $TMPDIR (else /tmp)/lev-run-PID (a string
# kept for the next :run).
[*] -> [*, addr:ptr | len:int]
word run-output
    g_run_out @ if g_run_out @ g_run_out_n @ ret end
    64 strbuf_new
    "TMPDIR" getenv drop dup 0 == if 2drop "/tmp" end strbuf_append
    "/lev-run-" strbuf_append getpid as int strbuf_append_int
    strbuf_detach g_run_out_n! g_run_out!
    g_run_out @ g_run_out_n @
end

# :test [ARGS]: `l2 test` (the project's tests) in a window.
[*] -> [*]
word ex-test
    "l2" root-file
    let la ln in
        la ln cmd_new "test" cmd_arg
        ex-arg dup if split_ws let ws in ws strlist_len for j in j ws swap strlist_get cmd_arg end ws strlist_free end else 2drop end
        "[test]" term-start
        la ln str_free
    end
end command "test"

# A place named in the text: the first FILE:LINE or FILE:LINE:COL in it
# whose file exists (the path a part of the text; line and column from 1,
# the column 1 when not given).
[*, addr:ptr | len:int] -> [*, path:ptr|0, path_len:int, line:int, col:int | found:int]
word place-in
    0
    let a n i in
        while i n < do
            a i + u8@ 58 == i 0 > and if
                a n i place-at
                let pa pn l c found in found if pa pn l c 1 ret end end
            end
            1 i+!
        end
        0 0 0 0 0
    end
end

# The place whose path ends at the colon (see place-in).
[*, addr:ptr, len:int | colon:int] -> [*, path:ptr|0, path_len:int, line:int, col:int | found:int]
word place-at
    let a n i in
        # (the path: back to a space, a quote, a bracket or the start)
        i
        while dup 0 > and-if a over 1 - + u8@ path-byte? end do 1 - end
        let st in
            i st - 0 == if 0 0 0 0 0 ret end
            a i + 1 + n i - 1 - leading-number
            let l lk in
                lk 0 == if 0 0 0 0 0 ret end
                a st + i st - is_file? not if 0 0 0 0 0 ret end
                # (a column after the line: :COL)
                i 1 + lk +
                let j in
                    j 1 + n < and-if a j + u8@ 58 == end if
                        a j + 1 + n j - 1 - leading-number drop
                    else
                        1
                    end
                end
                let c in a st + i st - l c 1 max 1 end
            end
        end
    end
end

# Whether the byte goes on a path in a message (not a space, a quote or a
# bracket).
[* | byte:int] -> [* | bool]
word path-byte?
    let c in
        c 32 <= if 0 ret end
        c is? [34 | 39 | 40 | 41 | 96] not
    end
end

# The number the text starts with, and how many digits it has (0: none).
[*, addr:ptr | len:int] -> [*, n:int | digits:any]
word leading-number
    0 0
    let a n v k in
        while k n < and-if a k + u8@ is? [48..57] end do
            v 10 * a k + u8@ 48 - + v! 1 k+!
        end
        v k
    end
end

# The line of a terminal's buffer with the rows a long line wrapped across
# (those before it and after it that fill the program's columns, as a
# terminal wraps them) joined to it (a new string).
[* | line:int] -> [*, addr:ptr | len:int]
word term-logical-line
    cbuf Buf.term@ Term.cols@
    let l cols in
        l
        while dup 0 > and-if dup 1 - ltext let a n in a n str_width a n str_free end cols >= end do 1 - end
        256 strbuf_new
        let first sb in
            first
            begin
                dup nlines >= if break end
                dup ltext
                let a n in
                    sb a n strbuf_append sb!
                    a n str_width a n str_free
                end
                cols < over l >= and if break end
                1 +
            again
            drop
            sb strbuf_detach
        end
    end
end

# Enter in a terminal's buffer: to the place (FILE:LINE:COL) on the
# cursor's line, in the window below or above that shows a file.
[*] -> [*]
word c-goto-place
    cline term-logical-line
    let a n in
        a n place-in
        let pa pn l c found in
            found not if "no FILE:LINE on this line" say-err a n str_free ret end
            pa pn l c show-at
        end
        a n str_free
    end
end

# A window that shows a file's buffer (not a terminal's), the current one
# when there is none.
[*] -> [* | win:any]
word file-window
    g_wins @ da_len for j in j g_wins @ swap da_get dup Win.buf@ term? not if ret end drop end
    g_win @
end

# The definition's source in its file: from its line to its end (the line
# that starts with `end`, or its own line when it ends there; a new
# string).
[* | def:int] -> [*, addr:ptr | len:int]
word def-source
    dup 3 ll_def ll_texts @ swap strlist_get rot 5 ll_def
    let a n at in
        at
        while dup 0 > and-if a over 1 - + u8@ 10 != end do 1 - end
        let st in
            a n st line-end-of
            let e in
                a st + e st - rtrim " end" ends_with? if a st + e st - str_copy ret end
                while e n < and-if a e + 1 + n e - 1 - "end" starts_with? not end do
                    a n e 1 + line-end-of e!
                end
                # (the end line too)
                e n < if a n e 1 + line-end-of e! end
                a st + e st - str_copy
            end
        end
    end
end

# Where the line at pos ends (its newline, or the text's end).
[*, addr:ptr, len:int | pos:int] -> [* | pos:int]
word line-end-of
    let a n p in
        a p + n p - 10 index_of_byte
        dup 0 < if drop n else p + end
    end
end

# The string before its last colon and the number after it (-1: none).
[*, addr:ptr | len:int] -> [*, addr:ptr, len:int | n:int]
word colon-num
    let a n in
        a n 58 last_index_of_byte
        let k in
            k 0 < if a n -1 ret end
            a k
            a k + 1 + n k - 1 - parse_int not if drop -1 end
        end
    end
end

# The --macro-preview lines of the expansions at the line (from 1) of the
# file: "NAME (COL): EXPANSION" each (a new string, "" for none).
[*, out:ptr, out_len:int, path:ptr, path_len:int | line:int] -> [*, addr:ptr | len:int]
word expansions
    let oa on pa pn l in
        256 strbuf_new oa on lines
        let sb sl in
            sl strlist_len for i in
                sl i strlist_get
                let la ln in
                    la ln "[macro-preview] " starts_with?
                    i 1 + sl strlist_len < and if
                        la 16 + ln 16 -
                        let ra rn in
                            # (NAME at PATH:LINE:COL)
                            ra rn " at " index_of
                            dup 0 >= if
                                ra over ra over + 4 + rn 2 pick - 4 -
                                colon-num let c in colon-num c end
                                let na nn fa fn li ci in
                                    fa fn pa pn streq li l == and if
                                        sb strbuf_len 0 > if sb 10 strbuf_append_char drop end
                                        sb na nn strbuf_append " (" strbuf_append ci strbuf_append_int
                                        "): " strbuf_append
                                        sl i 1 + strlist_get trim
                                        2dup "expand: " starts_with? if 8 - swap 8 + swap end
                                        strbuf_append drop
                                    end
                                end
                            end
                            drop
                        end
                    end
                end
            end
            sl strlist_free
            sb strbuf_detach
        end
    end
end

# :expand: what the macros on the cursor's line expand to (the compiler's
# --macro-preview of the text as it is), on the message line or, for
# more than one line, in a window above.
[*] -> [*]
word ex-expand
    cbuf l2-file? not if "expand: not an L2 file" say-err ret end
    find-compiler
    cbuf buf-abs
    let pa pn in
        64 strbuf_new ".lev-" strbuf_append getpid as int strbuf_append_int "-x-" strbuf_append
        pa pn path_base_of strbuf_append strbuf_detach
        2dup pa pn path_dir 2swap path_join 2swap str_free
        let xa xn in
            ctb tb_text
            let ta tn in xa xn ta tn file_write ta tn str_free end
            if xa xn str_free pa pn str_free "expand: cannot write a copy" say-err ret end
            g_compiler @ g_compiler_n @ cmd_new xa xn cmd_arg "--check" cmd_arg "--macro-preview" cmd_arg
            pa pn path_dir cmd_cwd
            # (Ctrl-C ends a compiler that hangs)
            20000 cmd_timeout dup cmd_capture
            let cmd oa on ea en code in
                cmd cmd_free
                xa xn unlink ignore
                code 0 < if "cannot run " g_compiler @ g_compiler_n @ str_cat say-err-str else
                    ea en xa xn cline 1 + expansions
                    let sa sn in
                        sn 0 == if "expand: no macro on this line" say else
                            sa sn 10 index_of_byte 0 < if sa sn str_copy say-str else
                                sa sn tb_from buf-new
                                let b:Buf in
                                    b.tb@ tb_mark_saved
                                    "[expand]" str_copy b swap Buf.namen! b swap Buf.name!
                                    NK_ROWS b win-split
                                end
                            end
                        end
                        sa sn str_free
                    end
                end
                oa on str_free ea en str_free
            end
            xa xn str_free
        end
        pa pn str_free
    end
end command "expand"

# :doc [WORD]: the word's effect, place, comment and source (the word at
# the cursor without one) in a window.
[*] -> [*]
word ex-doc
    analyse not if "doc: not an L2 file" say-err ret end
    ex-arg dup if str_copy else 2drop name-at-cursor end
    let a n in
        a n ll_named
        let d in
            d 0 < if "not defined in the analysis: " a n str_cat say-err-str a n str_free ret end
            512 strbuf_new a n strbuf_append
            d ll_hover_effect let ea en in en if "  " strbuf_append ea en strbuf_append end ea en str_free end
            10 strbuf_append_char
            ll_paths @ d 3 ll_def strlist_get short-path strbuf_append 58 strbuf_append_char
            d ll_def_line strbuf_append_int
            "\n\n" strbuf_append
            d ll_doc let da dn in dn if da dn strbuf_append "\n\n" strbuf_append end da dn str_free end
            d def-source let sa sn in sa sn strbuf_append 10 strbuf_append_char sa sn str_free end
            strbuf_detach
            let ta tn in
                ta tn tb_from buf-new
                let b:Buf in
                    b.tb@ tb_mark_saved
                    "[doc] " a n str_cat b swap Buf.namen! b swap Buf.name!
                    NK_ROWS b win-split
                end
                ta tn str_free
            end
        end
        a n str_free
    end
end command "doc"
