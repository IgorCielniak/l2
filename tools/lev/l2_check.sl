# tools/lev/l2_check - the compiler's messages, from one run in the background (a part of
# tools/lev/main.sl).

# The compiler the checks run: --compiler, else the tree's l2s (a
# checkout's selfhost/l2s, an install's l2s), then l2s on the PATH.
[*] -> [*]
word find-compiler
    g_compiler @ if ret end
    ll_root @ ll_root_n @ "selfhost/l2s" path_join 2dup is_file? if g_compiler_n! g_compiler! ret end
    str_free
    ll_root @ ll_root_n @ "l2s" path_join 2dup is_file? if g_compiler_n! g_compiler! ret end
    str_free
    "l2s" str_copy g_compiler_n! g_compiler!
end

[* | buf:Buf] -> [*]
word diags-clear
    Buf.diags@
    let ds in
        ds da_len for j in
            j ds swap da_get
            dup Diag.msg@ over Diag.msgn@ str_free
            dup Diag.rec@ if dup Diag.rec@ json_free end
            hfree
        end
        ds da_clear drop
    end
end

# 1 for "error", 2 for "warning", 3 for anything else.
[*, addr:ptr | len:int] -> [* | severity:int]
word sev-code
    2dup "error" streq if 2drop 1 ret end
    "warning" streq if 2 else 3 end
end

# How many diagnostics the current buffer has, as the message.
[*] -> [*]
word diags-say
    cbuf Buf.diags@ da_len
    dup 0 == if drop "no diagnostics" say ret end
    64 strbuf_new swap strbuf_append_int " diagnostic" strbuf_append
    cbuf Buf.diags@ da_len 1 > if 115 strbuf_append_char end
    strbuf_detach say-str
end

# The record's number (0 when it has none).
[*, node:ptr, key:ptr | key_len:int] -> [* | n:int]
word jint json_get dup if json_int end end

# The record's string ("" when it has none).
[*, node:ptr, key:ptr | key_len:int] -> [*, addr:ptr | len:int]
word jstr json_get dup if json_str else drop "" end end

# The compiler's JSON lines: the buffer's diagnostics (those in its file;
# the others at its first line).
[*, buf:Buf, out:ptr | out_len:int] -> [*]
word diags-parse
    let b:Buf oa on in
        b diags-clear
        oa on lines
        let sl in
            sl strlist_len for j in
                j sl swap strlist_get trim
                2dup "{" starts_with? if json_parse else 2drop 0 end
                let r in
                    r if
                        Diag.size halloc
                        let d:Diag in
                            d r "line" jint 1 - 0 max Diag.line!
                            d r "column" jint 1 - 0 max Diag.col!
                            d r "length" jint 1 max Diag.len!
                            r "severity" jstr
                            sev-code d swap Diag.sev!
                            r "message" jstr str_copy d swap Diag.msgn! d swap Diag.msg!
                            r "fixes" json_get json_len if r lsp-clone else 0 end d.rec!
                            # (a place in another file: at the first line)
                            r "path" jstr g_chk_path @ g_chk_pathn @ streq not if
                                0 d.line! 0 d.col! 1 d.len!
                                d.rec@ if d.rec@ json_free 0 d.rec! end
                            end
                            b.diags@ d da_push b swap Buf.diags!
                        end
                        r json_free
                    end
                end
            end
            sl strlist_free
        end
    end
end

# The compiler ended (with the exit code): its output read to the end, the
# diagnostics kept, its copy removed.  A compiler that failed and said
# nothing as JSON: its output's first line as an error.
[* | code:int] -> [*]
word check-done
    g_chk_w @ if g_chk_w @ ev_cancel 0 g_chk_w! end
    g_chk_code!
    g_chk_fd@ chk-read-all
    g_chk_fd@ close ignore
    g_chk_path @ g_chk_pathn @ unlink ignore
    # (the paths in the records: the copy's, the file's in place)
    g_chk_buf@ g_chk_out @ strbuf_str diags-parse
    g_chk_buf@ g_chk_chg @ Buf.diag_chg!
    g_chk_code @ 0 != g_chk_buf@ Buf.diags@ da_len 0 == and if
        g_chk_out @ strbuf_str 2dup 10 index_of_byte dup 0 < if drop else nip end
        "check: " g_compiler @ g_compiler_n @ str_cat ": " str_cat 2swap str_cat
        g_chk_code @ 127 == if " (not found)" str_cat end
        say-err-str
    end
    g_chk_path @ g_chk_pathn @ str_free
    0 g_chk_pid! 0 g_chk_cw!
    fix-checked
    g_headless @ not if draw g_scr@ tui_render end
    check-next
end

# The buffer that waited for a check's end checked.
[*] -> [*]
word check-next
    g_chk_next@ 0 g_chk_next! dup if check-buf else drop end
end

# The buffer goes: no check of it runs or waits.
[* | buf:Buf] -> [*]
word check-forget
    dup g_chk_next@ == if 0 g_chk_next! end
    g_chk_buf@ == if g_chk_pid@ 0 != check-drop 0 g_chk_buf! if check-next end end
end

# The check that runs ended, what it found not wanted.
[*] -> [*]
word check-drop
    g_chk_pid@ 0 == if ret end
    g_chk_pid@ SIGTERM kill ignore
    g_chk_w @ if g_chk_w @ ev_cancel 0 g_chk_w! end
    g_chk_cw @ if g_chk_cw @ ev_cancel 0 g_chk_cw! end
    g_chk_pid@ wait_code ignore
    g_chk_fd@ close ignore
    g_chk_path @ g_chk_pathn @ 2dup unlink ignore str_free
    0 g_chk_pid!
end

# What the compiler wrote, read into g_chk_out (until it would block).
[* | fd:Fd] -> [*]
word chk-read-all
    4096 alloc 1
    let fd buf go_ in
        while go_ do
            fd buf 4096 read ignore
            dup 0 <= if drop 0 go_! else g_chk_out @ buf rot strbuf_append drop end
        end
        buf 4096 free
    end
end

# The current buffer checked.
[*] -> [*]
word check-start cbuf check-buf end

# The buffer (an L2 file) checked: its text in a copy beside its file (so
# its imports resolve as the file's), the compiler run on it in the
# background with --check, its JSON diagnostics read as it writes them.
# One runs at a time: that of an older text of the buffer is ended,
# another buffer's is waited for.
#
# The compiler is a program of its own, not l2build.sl's builds from the
# library in this process.  Compile-time code may crash or never end, so a
# build runs in a child either way, and measured (CPU time, a small file) a
# child made by exec costs 33.6 ms at any size of the editor, a forked one
# 33.9 ms in a host of 5 MB, 35.4 in one of 60 and 42.5 in one of 300: the
# exec saved is less than the pages shared and copied.  lev would also hold
# the command line's code (1 MB more), and check with the compiler it was
# built with, not the one of the project (find-compiler).
[* | buf:Buf] -> [*]
word check-buf
    let b:Buf in
        g_chk_pid@ if
            g_chk_buf@ b != if b g_chk_next! ret end
            g_chk_chg @ b buf-seq == if ret end
            check-drop
        end
        b l2-file? not if ret end
        find-compiler
        b buf-abs
        let pa pn in
            64 strbuf_new ".lev-" strbuf_append getpid as int strbuf_append_int 45 strbuf_append_char
            pa pn path_base_of strbuf_append strbuf_detach
            2dup pa pn path_dir 2swap path_join 2swap str_free
            let xa xn in
                b.tb@ tb_text
                let ta tn in xa xn ta tn file_write ta tn str_free end
                if xa xn unlink ignore xa xn str_free pa pn str_free ret end
                g_chk_path xa ! g_chk_pathn xn !
            end
            g_compiler @ g_compiler_n @ cmd_new g_chk_path @ g_chk_pathn @ cmd_arg "--check" cmd_arg
            "--diagnostics-format" cmd_arg "json" cmd_arg
            pa pn path_dir cmd_cwd
            open_pipe
            let cmd r w err in
                g_headless @ err or not if r dup F_GETFL 0 syscall.fcntl O_NONBLOCK bor F_SETFL swap syscall.fcntl drop end
                0 as Pid err err 0 == if 2drop cmd -1 w w cmd_spawn_fds w close ignore end
                cmd cmd_free
                let pid why in
                        why if err 0 == if r close ignore end g_chk_path @ g_chk_pathn @ unlink ignore g_chk_path @ g_chk_pathn @ str_free
                        pa pn str_free "cannot run " g_compiler @ g_compiler_n @ str_cat say-err-str ret end
                    g_chk_pid pid ! g_chk_fd r !
                    g_chk_out @ strbuf_reset drop
                    b g_chk_buf! b buf-seq g_chk_chg!
                    g_headless @ if
                        # (no loop: read to its end and waited for)
                        r chk-read-all pid wait_code
                        check-done
                    else
                        g_chk_w g_loop @ r EPOLLIN q( drop g_chk_fd@ chk-read-all ) ev_on_fd ignore !
                        g_chk_cw g_loop @ pid &check-done quot ev_child ignore !
                    end
                end
            end
            pa pn str_free
        end
    end
end

# The file's name in the path (a part of it).
[*, addr:ptr | len:int] -> [*, addr:ptr | len:int]
word path_base_of
    let a n in
        a n 47 last_index_of_byte
        dup 0 < if drop a n else 1 + a over + n rot - end
    end
end

# After :w: the buffer checked (an L2 file, with :set check) when its text
# is not the one checked last.
[*] -> [*]
word check-written
    cbuf lsp-saved
    g_asm_buf@ if cbuf g_asm_src@ == if asm-build end end
    cbuf l2-file? if lv-stale end
    # (a file with a server: its diagnostics the server's)
    cbuf lsp-of if ret end
    g_autocheck @ not if ret end
    cbuf l2-file? not if ret end
    cbuf Buf.diag_chg@ cbuf buf-seq != if check-start end
end

# The worst diagnostic on the line, 0 for none.
[* | line:int] -> [* | diag:any]
word diag-at-line
    0
    let l best in
        cbuf Buf.diags@ dup da_len for j in
            j over swap da_get
            dup Diag.line@ l == if
                best 0 == if &best over ! end
                dup Diag.sev@ best Diag.sev@ < if &best over ! end
            end
            drop
        end
        drop
        best
    end
end

# The attribute with the diagnostics' marks at the line's byte: curly
# underlined, red for an error, yellow for a warning, blue for a note.
[*, line:int, at:int | attr:int] -> [* | attr:int]
word diag-attr
    let l at a in
        cbuf Buf.diags@ dup da_len for j in
            j over swap da_get
            dup Diag.line@ l == if
                dup Diag.col@ at <= over Diag.col@ 2 pick Diag.len@ + at > and if
                    dup Diag.sev@ diag-color a TUI_UNDERCURL bor swap tui_fg a!
                end
            end
            drop
        end
        drop
        a
    end
end

[* | severity:int] -> [* | color:int]
word diag-color dup 1 == if drop TUI_RED ret end 2 == if TUI_YELLOW else TUI_BLUE end end

# ]d (1) and [d (-1): the next or previous line with a diagnostic.
[* | dir:int] -> [*]
word c-next-diag
    cbuf Buf.diags@ cline -1
    let d ds l best in
        ds da_len for j in
            j ds swap da_get Diag.line@
            let dl in
                d 0 > dl l > and if best 0 < dl best < or if dl best! end end
                d 0 < dl l < and if best 0 < dl best > or if dl best! end end
            end
        end
        best 0 < if "no more diagnostics" say ret end
        best dup lstart swap diag-at-line Diag.col@ + best lend min cpos! clamp-normal set-want
    end
end
