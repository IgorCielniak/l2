# tools/lev/commands - the : commands, those on lines (a part of tools/lev/main.sl).

# ---------------------------------------------------------------------------
#  : commands
# ---------------------------------------------------------------------------

# Makes :NAME run the quotation (the range, ! and argument in g_ra, g_rb,
# g_bang, g_arg and g_argn).
[*, addr:ptr, len:int | q:Quot] -> [*]
word cmd-define
    let a n q in
        g_owner @ if
            g_cmds@ a n smap_find not if drop 0 end
            let prev in OW_CMD 0 a n prev q own drop end
        end
        g_cmds@ a n q smap_set drop
    end
end

# The number at the text's place i @, which moves after it (0: no digit).
[*, a:ptr, n:int | i:ptr] -> [* | int]
word read-digits
    let a n i in
        0
        while i @ n < and-if a i @ + u8@ is? [48..57] end do
            10 * a i @ + u8@ 48 - + i i @ 1 + !
        end
    end
end

# A range's line before its offsets: N . $ 'x ('< '> the last
# selection's); -1 and i for none.
[*, addr:ptr, len:int | i:int] -> [*, line:any | i:int]
word addr-base
    let a n i in
        i n >= if -1 i ret end
        a i + u8@
        let c in
            c 46 == if cline i 1 + ret end
            c 36 == if nlines 1 - i 1 + ret end
            c 39 == i 1 + n < and if
                a i + 1 + u8@ mark-of
                dup 0 < if drop -2 i 2 + ret end
                line-of i 2 + ret
            end
            c is? [48..57] if
                a n &i read-digits
                dup 0 == g_addr0!
                1 - 0 max true-line i ret
            end
        end
        -1 i
    end
end

# The place i @ in the text after the spaces there.
[*, a:ptr, n:int | i:ptr] -> [*]
word skip-blanks
    let a n i in
        while i @ n < and-if a i @ + u8@ 32 == end do i i @ 1 + ! end
    end
end

# A line in a range at i: N . $ 'x, then +N -N + - (none: the cursor's
# line with them); -1 and i for none, -2 for a mark not set.
[*, addr:ptr, len:int | i:int] -> [*, line:any | i:int]
word parse-line-addr
    let a n i in
        a n &i skip-blanks
        a n i addr-base i!
        let l in
            l -2 == if -2 i ret end
            begin
                a n &i skip-blanks
                i n < and-if a i + u8@ is? [43 | 45] end not if break end
                a i + u8@ 45 == if -1 else 1 end
                1 i+!
                l 0 < if cline l! end
                a n &i read-digits
                dup 0 == if drop 1 end * l+!
            again
            l -1 < if 0 else l end
            dup nlines >= if 1 g_addrbad! end
            dup 0 >= if nlines 1 - min end
            i
        end
    end
end

# Whether the command takes | in its argument (:g, :normal, the maps).
[*, addr:ptr | len:int] -> [* | bool]
word bar-arg?
    let a n in
        a n is? [
            "g" | "global" | "v" | "vglobal" | "norm" | "normal" | "windo" | "bufdo" | "tabdo" |
            "command" | "hid" | "hide" |
            # (a stack effect's |)
            "effect"
        ]
        if 1 ret end
        a n "map" ends_with? a n "mapclear" ends_with? or
    end
end

# Whether the command is :s (its | after its pattern and text).
[*, addr:ptr | len:int] -> [* | bool]
word sub-name?
    let a n in
        a n is? ["s" | "su" | "substitute"]
    end
end

# Past :s's /re/text/ from i (when a delimiter is there).
[*, addr:ptr, len:int | i:int] -> [*, addr:ptr, len:int | i:int]
word sub-skip
    let a n i in
        a n
        i n < and-if a i + u8@ sub-delim? end not if i ret end
        a i + u8@ i 1 + 0
        let d j k in
            while j n < k 2 < and do
                a j + u8@
                dup 92 == if drop 2 j+! continue end
                d == if 1 k+! end
                1 j+!
            end
            j n min
        end
    end
end

# Where | ends the command from i (one after \ is itself; len for none;
# none in an argument that starts with !).
[*, addr:ptr, len:int | i:int] -> [* | at:int]
word bar-at
    let a n i in
        i n < and-if a i + u8@ 33 == end if n ret end
        i
        while dup n < do
            a over + u8@
            dup 92 == if drop 2 + continue end
            124 == if ret end
            1 +
        end
        drop n
    end
end

# Runs a : command line (commands between | one after another).
[*, addr:ptr | len:int] -> [*]
word ex-run
    0 let a n i in
        a n &i skip-blanks
        -1 g_ra! -1 g_rb! 0 g_addr0! 0 g_addrbad!
        i n < and-if a i + u8@ 37 == end if
            0 g_ra! g_rb nlines 1 - ! 1 i+!
        else
            a n i parse-line-addr i! g_ra!
            g_ra @ -2 == if "mark not set" say-err ret end
            g_ra @ 0 >= if
                g_ra @ g_rb!
                i n < and-if a i + u8@ is? [44 | 59] end if
                    # (; : the second line counted from the first)
                    a i + u8@ 59 == if g_ra @ first-nonblank cpos! end
                    a n i 1 + parse-line-addr i! g_rb!
                    g_rb @ -2 == if "mark not set" say-err ret end
                    g_rb @ 0 < if g_ra @ g_rb! end
                end
            end
        end
        a n &i skip-blanks
        i
        # (a name: letters, then letters, digits, - and _)
        while i n < and-if a i + u8@ over i < name-byte? end do 1 i+! end
        let ns in
            # (or > or <, the lines shifted; & and ~, :s again)
            i ns == i n < and if
                a i + u8@ is? [62 | 60 | 38 | 126 | 61] if 1 i+! end
            end
            # (a name with what follows it at once: :m0 :b2 :ka)
            i ns > if a ns + i ns - cmd-name-fit ns + i! end
            a ns + i ns -
            let na nn in
                # (! takes what follows it: :!cmd, :%!sort)
                nn 0 == i n < and and-if a i + u8@ 33 == end if
                    0 g_bang! g_arg a i + 1 + ! g_argn n i - 1 - !
                    g_ra @ 0 >= and-if "!" large-refused? end if ret end
                    ex-bang ret
                end
                # (s takes what follows it at once: :s/a/b/)
                nn 0 == g_ra @ 0 >= and g_big_stop @ not and if jump-push g_rb @ nlines 1 - min first-nonblank cpos! set-want ret end
                nn 0 == if
                    i n < if "not a command: " a i + n i - str_cat say-err-str end
                    ret
                end
                # (not the last line in its place, which :2,5d would take)
                g_addrbad @ g_cmds@ na nn smap_contains? and if "past the last line" say-err ret end
                0 g_bang!
                i n < and-if a i + u8@ 33 == end if 1 g_bang! 1 i+! end
                a n &i skip-blanks
                g_big_stop @ if ret end
                # (| ends the command, another after it: not for those that
                # take a command or keys, nor for an argument of !CMD)
                na nn bar-arg? not if
                    a n na nn sub-name? if i sub-skip else i end bar-at
                else n end
                let bar in
                    g_arg a i + ! g_argn bar i - !
                    na nn large-refused? if ret end
                    bar n < if
                        a bar + 1 + n bar - 1 - str_copy
                        let ra rn in
                            g_cmds@ na nn smap_find
                            if qcall else drop "not a command: " na nn str_cat say-err-str end
                            ra rn ex-run
                            ra rn str_free
                        end
                        ret
                    end
                end
                g_cmds@ na nn smap_find
                if qcall ret end
                drop
                "not a command: " na nn str_cat say-err-str
            end
        end
    end
end

# How much of what a command line's name is read as is the name: all of
# it, or when that is no command, the command it starts with before a
# digit or a - (:m0 :b2 :m-2), k before a mark's letter (:ka).
[*, addr:ptr | len:int] -> [* | len:int]
word cmd-name-fit
    let a n in
        g_cmds@ a n smap_contains? if n ret end
        n 2 == a u8@ 107 == and if a 1 + u8@ is? [97..122] if 1 ret end end
        1
        let i in
            while i n < do
                a i + u8@ is? [48..57 | 45] if
                    g_cmds@ a i smap_contains? if i ret end
                end
                1 i+!
            end
        end
        n
    end
end

# The command's argument, its spaces at the end left out.
[*] -> [*, addr:ptr | len:int]
word ex-arg
    g_arg @ g_argn @ rtrim
    let a n in
        # (~ and ~/...: in the home directory)
        n 0 == if a n ret end
        a u8@ 126 != if a n ret end
        n 1 > if a 1 + u8@ 47 != if a n ret end end
        "HOME" getenv drop
        let ha hn in
            hn 0 == if a n ret end
            g_argx @ strbuf_reset ha hn strbuf_append a 1 + n 1 - strbuf_append strbuf_str
        end
    end
end

# A : command's argument as a count: 1 without one.
[*] -> [* | n:int]
word count-arg ex-arg dup 0 == if 2drop 1 ret end parse_int not if drop 1 end end

# "cannot write PATH: the error's text", said as an error.
[*, path:ptr, path_len:int | err:Err] -> [*]
word write-err
    let a n e in
        64 strbuf_new "cannot write " strbuf_append a n strbuf_append ": " strbuf_append
        e strerror strbuf_append strbuf_detach say-err-str 1 g_failed!
    end
end

# A text that does not end its last line gets the newline that does.
[* | tb:ptr] -> [*]
word text-ended
    let tb in
        tb tb_len 0 > if tb dup tb_len 1 - tb_byte 10 != if tb dup tb_len "\n" tb_insert end end
    end
end

# Whether the buffer is something lev shows (the help, a terminal, a list, a
# directory, bytes, a diff, an expansion, ...) and never a file's.
[* | buf:Buf] -> [* | bool]
word view? let b:Buf in b.name@ if b.name@ b.namen@ "[stdin]" streq not else b term? end end end

# What file the path leads to; -1 -1 for none.
[*, path:ptr | path_len:int] -> [*, device:any | inode:any]
word file-id file_mode nip if -1 -1 else _fs_stat_buf @ _fs_stat_buf 8 + @ end end

# Whether a buffer, or the bytes :hex shows, are of that file, by any name.
[*, path:ptr | path_len:int] -> [* | bool]
word file-open?
    file-id let dev ino in
        ino -1 == if 0 ret end
        g_bufs@ da_len for i in
            g_bufs@ i da_get let b in
                b hex? if b hx-path else b.tb@ tb_path end
                file-id ino == swap dev == and if 1 ret end
            end
        end
        0
    end
end

# Whether :w may do what its argument says in a view: a copy of its text to
# another file, or its lines to a command.  Never to a file that is open here
# (with ! neither), and a binary file's bytes, of which the text is only what
# is shown, not at all; both said.
[*] -> [* | ok:bool]
word view-write?
    cbuf hex? if "a binary file is only shown: nothing is written (:!cp copies the file)" say-err 0 ret end
    ex-arg dup if over u8@ 33 == if 2drop 1 ret end end
    2dup ">>" starts_with? if 2 - swap 2 + swap ltrim end
    let a n in
        n 0 == if "not a file's buffer (:w FILE writes a copy of the text)" say-err 0 ret end
        a n file-open? if a n " is open here: this view is not written over it" str_cat say-err-str 0 ret end
    end
    1
end

# The buffer to its file: 1 when written (an error said when not).
[* | buf:Buf] -> [* | ok:bool]
word buf-write
    dup view? if drop "not a file's buffer" say-err 0 ret end
    dup dup Buf.ro@ swap Buf.tb@
    let b ro tb in
        tb tb_path nip 0 == if "no file name" say-err 0 ret end
        g_bang @ not ro and if "opened read-only (-R): :w! writes it" say-err 0 ret end
        g_bang @ not b.unread@ and if
            tb tb_path "not written: what the file has could not be read: " 2swap str_cat " (:w! writes over it, :e! reads it)" str_cat say-err-str 0 ret
        end
        # (something else wrote the file since: not written over, but with !)
        g_bang @ not tb tb_changed_on_disk? and tb tb_path is_file? and if
            tb tb_path "the file changed on disk since it was read: " 2swap str_cat " (:w! writes over it, :e! reads it)" str_cat say-err-str 0 ret
        end
        tb text-ended
        tb tb_cut? if tb tb_path "not written: the file was cut shorter, a part of the text is gone: " 2swap str_cat say-err-str 0 ret end
        b text-save dup if tb tb_path rot write-err 0 ret end
        drop
        0 b.unread!
        # (git asked again: its index may have changed meanwhile)
        g_bufs@ da_len for j in j g_bufs@ swap da_get dup Buf.tb@ tb == if git-forget else drop end end
        1
    end
end

# "PATH" NL, NB written, of the current buffer.
[*] -> [*]
word write-said
    64 strbuf_new 34 strbuf_append_char ctb tb_path strbuf_append "\" " strbuf_append
    lines-written tlen strbuf_append_int "B written" strbuf_append
    strbuf_detach say-str
end

# "NL, " on the strbuf: the text's lines, when they are known.
[* | sb:ptr] -> [* | sb:ptr]
word lines-written
    clarge? if ctb lines-in else nlines end
    dup 0 < if drop else strbuf_append_int "L, " strbuf_append end
end

# The text to a file that is not the buffer's, which keeps its permissions (a
# new one: 0644).
[*, path:ptr, path_len:int, text:ptr | text_len:int] -> [* | err:Err]
word other-write
    let pa pn ta tn in
        pa pn file_mode let mode none in
            pa pn ta tn file_write_atomic ?ret
            pa pn none if 420 else mode 4095 band end chmod ignore
        end
        0
    end
end

# :w's work: the buffer to its file: 1 when written.  :w FILE writes it to
# that file (one there already only with !): the buffer's file from then on
# when it had none, else a copy (always one of a view's text).
[*] -> [* | ok:bool]
word ex-write
    cbuf view? if view-write? not if 0 ret end end
    # (:w !CMD, :w >> FILE, :[range]w FILE)
    ex-arg nip if ex-arg drop u8@ 33 == if ex-write-cmd 0 ret end end
    ex-arg ">>" starts_with? if ex-write-lines ret end
    g_ra @ 0 >= if g_ra @ g_rb @ min 0 > g_ra @ g_rb @ max nlines 1 - < or if ex-write-lines ret end end
    cbuf Buf.name@ ex-arg nip 0 == and if "no file name (:w FILE)" say-err 0 ret end
    ex-arg nip 0 > if
        ex-arg str_copy
        let pa pn in
            ctb tb_path pa pn streq not if
                g_bang @ not pa pn exists? and if
                    pa pn str_free "the file exists (add ! to write over it)" say-err 0 ret
                end
                ctb tb_path nip 0 > cbuf view? or if
                    # (a copy: the buffer keeps its file, and a view is not changed)
                    cbuf view? ctb tb_modified? not and ctb text-ended if ctb tb_mark_saved end
                    clarge? if ctb pa pn tb_save_copy else
                        ctb tb_text
                        let ta tn in pa pn ta tn other-write ta tn str_free end
                    end
                    dup if pa pn rot write-err pa pn str_free 0 ret end
                    drop
                    64 strbuf_new 34 strbuf_append_char pa pn strbuf_append "\" " strbuf_append
                    lines-written tlen strbuf_append_int "B written" strbuf_append
                    strbuf_detach say-str
                    pa pn str_free 1 ret
                end
                # (no file yet: this one, once it is written)
                ctb pa pn tb_set_path
                cbuf buf-write not if ctb "" tb_set_path pa pn str_free 0 ret end
                cbuf 0 Buf.name!
                pa pn str_free
                write-said "write" hooks-run check-written 1 ret
            end
            pa pn str_free
        end
    end
    cbuf buf-write not if 0 ret end
    write-said
    "write" hooks-run
    check-written
    1
end

# 1 when the current buffer is changed and no other window shows it.
[*] -> [* | bool]
word modified-elsewhere?
    ctb tb_modified? not if 0 ret end
    all-wins
    let ws in 0 ws da_len for j in j ws swap da_get Win.buf@ cbuf == if 1 + end end end
    2 <
end

# :q: the window closed (the editor ends with the last one); a buffer
# changed and not saved stops it, but with !.  In the help, the help
# closed.
[*] -> [*]
word ex-quit
    cbuf help? if help-close ret end
    g_bang @ not modified-elsewhere? and if "no write since last change in " cbuf buf-name str_cat " (add ! to override)" str_cat say-err-str ret end
    # (a terminal's program that runs: ended with !, else not left)
    cbuf term-running? if
        g_bang @ not if "the program still runs (:q! ends it)" say-err ret end
        cbuf Buf.term@ Term.pid@ SIGHUP kill ignore
    end
    g_wins@ da_len 1 > if g_win@ win-close ret end
    tabs? if g_tab @ tab-close ret end
    g_bang @ not if
        g_bufs@ da_len for j in
            j g_bufs@ swap da_get dup term? not over Buf.tb@ tb_modified? and if
                buf-name "no write since last change in " 2swap str_cat " (:wa, or :q!)" str_cat say-err-str ret
            end drop
        end
    end
    1 g_quit!
end command "q" command "quit"

# Whether the buffer is one of the buffers (not one :bd took away).
[* | buf:Buf] -> [* | bool]
word buf-listed? g_bufs@ swap da_find 0 >= end

# Ctrl-^ and :e #: the buffer the window showed before.
[*] -> [*]
word c-alternate
    g_win@ Win.alt@
    dup 0 == if drop "no alternate buffer" say-err ret end
    dup buf-listed? not if drop "the alternate buffer was deleted" say-err ret end
    jump-push g_win@ swap win-show
end

# What a window that showed the buffer shows when it goes: its window's
# alternate, else the buffer after it in the list (before it for the
# last), else a new empty one.
[* | buf:Buf] -> [* | other:any]
word buf-other
    let b in
        g_win@ Win.alt@ dup b != over buf-listed? and over 0 != and if ret end drop
        g_bufs@ b da_find
        let i in
            g_bufs@ da_len 1 > if
                g_bufs@ i 1 + g_bufs@ da_len < if i 1 + else i 1 - end da_get ret
            end
        end
        "" tb_from dup tb_mark_saved buf-new
    end
end

# :bd: the buffer taken off the list (its memory kept: what still names it
# stays valid), its places off the jump list, the windows that showed it
# showing another; a terminal's program sent SIGHUP.
[* | buf:Buf] -> [*]
word buf-delete
    let b:Buf in
        b lsp-detach
        b g_asm_src@ == if 0 g_asm_src! end
        b bps-drop-buf b ms-drop-buf b lv-drop-buf b hx-drop-buf
        b check-forget
        b g_live_buf@ == if 0 g_live_buf! end
        b buf-other
        let o in
            # (o is in the list before b leaves it)
            g_bufs@ dup b da_find da_remove 2drop
            all-wins
            let ws in
                ws da_len for j in
                    j ws swap da_get
                    let w:Win in
                        w.buf@ b == if w o win-show end
                        w.alt@ b == if 0 w.alt! end
                    end
                end
            end
        end
        # (its jumps, from the last: a removal moves only the ones seen)
        jump-count
        let nj in
            nj for j in
            j nj 1 - swap - 2 *
            let i in
                g_jumps @ i da_get b == if
                    b.tb@ g_jumps @ i 1 + da_get tb_mark_free
                    g_jumps @ i 1 + da_remove 2drop g_jumps @ i da_remove 2drop
                    g_jidx @ i 2 / > if -1 g_jidx+! end
                end
            end
            end
        end
        g_jidx @ jump-count min 0 max g_jidx!
        b g_mc_buf@ == if mc-clear end
        b g_qf_buf@ == if 0 g_qf_buf! end
        b g_help@ == if 0 g_help! end
        b term? if b.term@ dup Term.done@ not if Term.pid@ SIGHUP kill ignore else drop end end
    end
end

# Whether the buffer is a terminal's whose program still runs.
[* | buf:Buf] -> [* | bool]
word term-running? dup term? if Buf.term@ Term.done@ not else drop 0 end end

# A buffer with changes not written (not a terminal's), 0 for none.
[*] -> [* | buf:ptr]
word changed-buf
    g_bufs@ da_len for j in
        j g_bufs@ swap da_get
        dup term? not over Buf.tb@ tb_modified? and if ret end drop
    end
    0
end

# A terminal's buffer whose program runs, 0 for none.
[*] -> [* | buf:ptr]
word running-buf
    g_bufs@ da_len for j in j g_bufs@ swap da_get dup term-running? if ret end drop end
    0
end

# :qa: lev ends; refused while a buffer has changes not written or a
# terminal's program runs (named), but with !.
[*] -> [*]
word ex-qall
    g_bang @ not if
        changed-buf dup if buf-name "no write since last change in " 2swap str_cat " (:wa, or :qa!)" str_cat say-err-str ret end drop
        running-buf dup if buf-name "a program still runs in " 2swap str_cat " (:qa! ends it)" str_cat say-err-str ret end drop
    end
    1 g_quit!
end command "qa" command "qall"

# :bd[!] [N|NAME]: the buffer (the window's without one) deleted; one with
# changes only with !.
[*] -> [*]
word ex-bdelete
    ex-arg nip if
        ex-arg
        let a n in
            a n parse_int if
                dup 1 < over g_bufs@ da_len > or if drop "no buffer " a n str_cat say-err-str ret end
                1 - g_bufs@ swap da_get
            else
                drop a n buf-named
                dup -1 == if drop "no buffer matches " a n str_cat say-err-str ret end
                dup -2 == if drop "more than one buffer matches " a n str_cat say-err-str ret end
                g_bufs@ swap da_get
            end
        end
    else
        cbuf
    end
    let b:Buf in
        g_bang @ not b.tb@ tb_modified? and b term? not and if
            "no write since last change in " b buf-name str_cat " (add ! to override)" str_cat say-err-str ret
        end
        b buf-delete
    end
end command "bd" command "bdelete" command "bw" command "bwipeout"

# The change of the undo history its text is at (the same number: the same
# text), which ends the undo step an insertion is making (else buf-chgs).
[* | buf:Buf] -> [* | n:int]
word buf-seq Buf.tb@ tb_undo_seq end

# How many changes it had: the same number, the same text.  To be asked
# while text is typed, where buf-seq would end the insertion's undo step.
[* | buf:Buf] -> [* | n:int]
word buf-chgs Buf.chgs@ end

# Where its recovery copy goes: the state directory's recover/, the
# file's absolute path with % for / (a new string; "" for a buffer with no
# file, or none of lev's own).
[* | buf:Buf] -> [*, addr:ptr | len:int]
word rec-path
    let b:Buf in
        b term? b dir? or b qf? or b help? or b.name@ 0 != or b large? or if "" str_copy ret end
        b.tb@ tb_path nip 0 == if "" str_copy ret end
        b buf-abs
        let a n in
            n for j in j a + dup u8@ 47 == if 37 u8! else drop end end
            "recover" state-path
            let da dn in
                dn 0 == if da dn a n str_free ret end
                da dn a n ".lev" str_cat 2dup >r >r path_join r> r> str_free
                da dn str_free
            end
            a n str_free
        end
    end
end

# A recovery copy: the pid of the lev that wrote it and its text (a new
# string).
[*, addr:ptr | len:int] -> [*, pid:Pid, text:ptr|0, text_len:int | ok:bool]
word rec-read
    file_read if 2drop 0 0 0 0 ret end
    let fa fn in
        fa fn "lev-recover " starts_with? not if fa fn str_free 0 0 0 0 ret end
        fa fn 10 index_of_byte
        let e1 in
            fa 12 + e1 12 - parse_int not if drop 0 end as Pid
            # (its file's path on the second line, then the text)
            fa e1 + 1 + fn e1 - 1 - 10 index_of_byte e1 + 1 +
            let e2 in
                fa e2 + 1 + fn e2 - 1 - 0 max str_copy
            end
        end
        fa fn str_free
        1
    end
end

global g_rec_pid:Pid            # in the process a crash writes a copy with: lev's pid (0: this one is lev)

# The pid of the lev whose recovery copies these are.
[*] -> [* | pid:any]
word rec-pid g_rec_pid@ dup 0 == if drop getpid end end

# Whether the pid is another lev's that still runs.
[* | pid:Pid] -> [* | bool]
word rec-other? dup rec-pid != over 0 > and if 0 kill 0 == else drop 0 end end

# Whether the recovery copy at the path is another lev's that still runs.
[*, addr:ptr | len:int] -> [* | bool]
word rec-taken? rec-read if str_free rec-other? else drop 2drop 0 end end

# The buffer's text written as a recovery copy at the path.
[*, buf:Buf, addr:ptr | len:int] -> [* | err:Err]
word rec-put
    let b:Buf pa pn in
        pa pn path_dir mkdir_p ignore
        b.tb@ tb_text
        let ta tn in
            tn 256 + strbuf_new "lev-recover " strbuf_append rec-pid strbuf_append_int 10 strbuf_append_char
            b buf-abs 2dup >r >r strbuf_append r> r> str_free 10 strbuf_append_char
            ta tn strbuf_append strbuf_detach
            let ca cn in pa pn ca cn file_write_atomic ca cn str_free end
            ta tn str_free
        end
    end
end

# The buffer's recovery copy written when its text changed since (and it
# has changes not saved), removed when it has none.
[* | buf:Buf] -> [*]
word rec-write
    let b:Buf in
        b.tb@ tb_modified? not if
            b.rec_on@ if b rec-path 2dup unlink ignore str_free 0 b.rec_on! -1 b.rec_seq! end
            ret
        end
        b buf-seq b.rec_seq@ == if ret end
        b rec-path
        let pa pn in
            pn if
                # (another lev's copy of the file left as it is)
                pa pn rec-taken? not if
                    b pa pn rec-put ignore
                    1 b.rec_on! b b buf-seq Buf.rec_seq!
                end
            end
            pa pn str_free
        end
    end
end

# rec-write on every buffer.
[*] -> [*]
word rec-all
    g_bufs@ da_len for j in j g_bufs@ swap da_get rec-write end
end

# The recovery copies this lev wrote removed (lev ends as asked).
[*] -> [*]
word rec-drop-all
    g_bufs@ da_len for j in
        j g_bufs@ swap da_get
        dup Buf.rec_on@ if rec-path 2dup unlink ignore str_free else drop end
    end
end

sized_global g_itimer 32         # setitimer's struct itimerval

# While a script runs, a SIGALRM every 100 ms (lev-tick): a Ctrl-C typed
# meanwhile stops it, and so does a SIGHUP or a SIGTERM (blocked, as the
# loop reads them once the script is done).  (Not the terminal's own
# SIGINT: that would go to every process in its foreground, a shell that
# started lev too.)
[* | on:any] -> [*]
word script-timer
    g_headless @ if drop ret end
    if 100000 else 0 end
    let us in
        0 g_itimer! g_itimer 8 + us ! g_itimer 16 + 0 ! g_itimer 24 + us !
        0 g_itimer 0 syscall.setitimer drop
    end
end

sized_global g_sigs 8            # rt_sigpending's set

# Whether a SIGHUP or a SIGTERM waits (blocked) for the loop.
[*] -> [* | bool]
word sig-ends?
    0 g_sigs! g_sigs 8 syscall.rt_sigpending drop
    g_sigs @ 1 SIGHUP 1 - shl 1 SIGTERM 1 - shl bor band 0 !=
end

# From lev-tick: the running script stopped with the message as its error.
[*, addr:ptr | len:int] -> [*]
word script-stop
    SIGALRM sig_unblock ignore
    -1 g_script_depth+!
    g_script_depth @ 0 == if 0 script-timer end
    throw_msg
end

# script-timer's signal: a Ctrl-C typed while a script runs stops it (a
# throw to the try it runs in), and so does a signal that ends lev.
[* | sig:any] -> [*]
word lev-tick
    drop
    # (in the middle of an allocation: at the next tick)
    g_script_depth @ 0 > hlocked? not and if
        sig-ends? if "stopped (lev ends)" script-stop end
        tui_take_interrupt if "stopped (Ctrl-C)" script-stop end
    end
end
callback void lev-tick(int sig)

# This process ended by SIGALRM ms milliseconds from now, whatever it is
# doing then.
[* | ms:int] -> [*]
word crash-limit
    SIGALRM signal_default ignore SIGALRM sig_unblock ignore
    let ms in
        0 g_itimer! g_itimer 8 + 0 ! g_itimer 16 + ms 1000 / ! g_itimer 24 + ms 1000 % 1000 * !
        0 g_itimer 0 syscall.setitimer drop
    end
end

const CRASH_NONE 0              # what became of a buffer's changes in a crash: it had none,
const CRASH_SAVED 1             # ... written and said where,
const CRASH_LOST 2              # ... not written and said why
const CRASH_BUF_MS 2000         # the time a buffer's copy may take, and all of them
const CRASH_MS 8000

global g_crash_mute             # 1: stderr takes nothing now (a terminal stopped, a full pipe)

# A part of what lev says as it crashes.
[*, addr:ptr | len:int] -> [*]
word crash-say g_crash_mute @ if 2drop else ewrite_buf end end

# Where the changes of buffer number i go in a crash: its recovery copy (own
# 1), or a name made from lev's pid and i when it has no file or another lev's
# copy is there (a new string; "" with no state directory).
[*, buf:Buf | i:int] -> [*, addr:ptr, len:int | own:int]
word crash-path
    let b i in
        b rec-path
        let pa pn in
            pn and-if pa pn rec-taken? not end if pa pn 1 ret end
        end
        "recover" state-path
        let da dn in
            dn 0 == if da dn 0 ret end
            32 strbuf_new "crash-" strbuf_append rec-pid strbuf_append_int 45 strbuf_append_char
            i strbuf_append_int ".lev" strbuf_append strbuf_detach
            let na nn in da dn na nn path_join end
            0
        end
    end
end

# The changes of buffer number i written, and where they are said
# (CRASH_NONE, CRASH_SAVED or CRASH_LOST).
[*, buf:Buf | i:int] -> [* | code:int]
word crash-write
    let b:Buf i in
        b term? b dir? or b qf? or b help? or if CRASH_NONE ret end
        b.tb@ tb_modified? not if CRASH_NONE ret end
        b i crash-path
        let pa pn own in
            # (a large file's text is not copied)
            b large? if "\n  " crash-say b buf-name crash-say ": its changes are lost (a large file has no recovery copy)" crash-say CRASH_LOST ret end
            # (first written, then said)
            pn if b pa pn rec-put else 0 as Err end
            "\n  " crash-say b buf-name crash-say
            let err in
                pn 0 == if ": its changes are lost (no state directory: HOME is not set)" crash-say CRASH_LOST ret end
                err if
                    ": its changes are lost, cannot write " crash-say pa pn crash-say
                    ": " crash-say err strerror crash-say CRASH_LOST ret
                end
            end
            b.name@ 0 == b.tb@ tb_path nip 0 == and if " (it has no file)" crash-say end
            ": its changes are in " crash-say pa pn crash-say
            own if " (:recover takes them back)" crash-say end
            CRASH_SAVED
        end
    end
end

# crash-write in a process of its own, with a heap of its own: one that
# faults (the buffer damaged) or takes too long costs no other buffer its
# changes.
[*, buf:Buf | i:int] -> [* | code:int]
word crash-save
    getpid
    let b i pid in
        # (not process.sl's fork, which waits for the heap's lock: this thread may hold it)
        syscall.fork checked
        let child err in
            err 0 == child 0 > and if
                child wait_code
                dup CRASH_LOST > over 0 < or if
                    drop "\n  a buffer could not be written" crash-say CRASH_LOST
                end
                ret
            end
            # (no process to be had: here)
            pid g_rec_pid! heap_abandon
            err if b i crash-write ret end
            CRASH_BUF_MS crash-limit
            b i crash-write exit
        end
    end
end

# What the signal is: its name, or the stack whose overflow it is.
[* | sig:int] -> [*, addr:ptr | len:int]
word fault-name
    fault_stack
    let s f fn in
        s 11 == fn 0 != and not if s signal_name ret end
        f fn "data stack" streq if "data stack overflow" ret end
        f fn "return stack" streq if "return stack overflow" ret end
        "native stack overflow"
    end
end

# lev ends: the terminal given back, each buffer's changes written, and
# where they are said.  Nothing here takes memory from the heap, which the
# fault may have left damaged or locked, and a second fault or CRASH_MS
# milliseconds end lev at once.  With an output that takes nothing the
# changes are written, nothing is said and lev ends here (the terminal is
# then left to tui_guard's process).
[* | sig:int] -> [*]
word crash-end
    let sig in
        # (SIGSEGV SIGBUS SIGFPE SIGILL)
        11 signal_default ignore 7 signal_default ignore 8 signal_default ignore 4 signal_default ignore
        CRASH_MS crash-limit
        # (a closed stderr does not end lev before the changes are written)
        SIGPIPE signal_ignore ignore
        capture-abandon
        tui_active? and-if 1 POLLOUT 0 wait_fd ignore 0 == end 2 POLLOUT 0 wait_fd ignore 0 == or g_crash_mute!
        g_crash_mute @ not if tui_restore end
        "lev: crashed (" crash-say sig fault-name crash-say ")" crash-say
        0
        let any in
            g_bufs@ if
                g_bufs@ da_len for j in
                    j g_bufs@ over da_get swap crash-save CRASH_NONE != if 1 any! end
                end
            end
            any not if "; there were no unsaved changes" crash-say end
        end
        "\n" crash-say
        g_crash_mute @ if sig signal_default ignore sig sig_unblock ignore sig raise ignore end
    end
end

# A fault: in a script's code, the script stopped with an error; else
# lev ends (crash-end).
[* | sig:int] -> [* | sig:int]
word rec-crash
    g_script_depth @ 0 > if
        dup sig_unblock ignore
        # (a fault in the heap's own code left it locked)
        hlock_reset
        # (the hook set again: one that throws does not return to tui)
        &rec-crash tui_on_crash
        -1 g_script_depth+!
        g_script_depth @ 0 == if 0 script-timer end
        dup SIGINT == if drop "stopped (Ctrl-C)" throw_msg end
        "it faulted: " rot fault-name str_cat throw_msg
    end
    # (Ctrl-C while a command runs: it ended, lev goes on)
    dup SIGINT == if drop 0 ret end
    dup crash-end
end

global g_rec_last                # when the last key came (monotonic_ns)

# The recovery copies written once no key has come for two seconds, looked at
# again in ms milliseconds.
[* | ms:int] -> [*]
word rec-wait
    g_loop @ swap 0 q(
        drop 0 g_rec_timer!
        g_rec_last @ monotonic_ns - 1000000 / 2000 + let left in
            left 0 > if left rec-wait else rec-all end
        end
    ) ev_timer ignore g_rec_timer!
end

# A key came: the recovery copies written after the next pause of two seconds.
# (The timer there is goes on: a key costs no new one.)
[*] -> [*]
word arm-recover
    g_headless @ if ret end
    monotonic_ns g_rec_last!
    g_rec_timer @ not if 2000 rec-wait end
end

# A file opened that has a recovery copy: said (another lev's that runs,
# or one to take with :recover); one with the file's text removed.
[* | buf:Buf] -> [*]
word rec-notice
    let b:Buf in
        b rec-path
        let pa pn in
            pn if
                pa pn rec-read if
                    let pid ta tn in
                        pid rec-other? if
                            b buf-name "another lev (pid " pid as int int>str str_cat ") has " str_cat 2swap str_cat " open too" str_cat say-err-str
                        else
                            b.tb@ tb_text 2dup ta tn streq -rot str_free
                            if pa pn unlink ignore
                            else b buf-name " has a recovery copy (:recover takes it, :recover! drops it)" str_cat say-err-str end
                        end
                        ta tn str_free
                    end
                else drop 2drop end
            end
            pa pn str_free
        end
    end
end

# :recover: the buffer's text made its recovery copy's (a change, undone
# with u); :recover! the copy removed.
[*] -> [*]
word ex-recover
    cbuf rec-path
    let pa pn in
        pn 0 == if pa pn str_free "recover: not a file's buffer" say-err ret end
        g_bang @ if
            pa pn unlink if "no recovery copy" say-err else "the recovery copy dropped" say end
            pa pn str_free ret
        end
        pa pn rec-read not if drop 2drop pa pn str_free "no recovery copy" say-err ret end
        let pid ta tn in
            ctb 0 tlen ta tn tb_replace
            0 cpos! set-want
            ta tn str_free
            "recovered (:w writes it, u takes it back)" say
        end
        pa pn str_free
    end
end command "recover"

# The buffer's file read again (its changes dropped), the current
# window's cursor kept on its line.  A file that cannot be read: said, b.unread set.
[* | buf:Buf] -> [*]
word buf-reload
    let b:Buf in
        b.tb@ tb_path str_copy b cbuf == if cline cpos else 0 0 end
        let a n l pos in
            # (in a large file whose lines before it were not counted the cursor
            # stays at its byte)
            b large? if b.tb@ pos tb_true_line l! end
            a n text-open let tb err in
                # (the text stays when the file is there and cannot be read)
                err 0 < err -2 != and b.unread!
                b.unread@ if
                    tb tb_free
                    "cannot read " a n str_cat ": " str_cat err strerror str_cat say-err-str
                    a n str_free ret
                end
                b tb buf-retext
            end
            0 b.big_said!
            a n str_free
            b cbuf == if
                l 0 < if pos tlen min line-of else l true-line end
                nlines 1 - min 0 max first-nonblank cpos! set-want
            end
        end
        0 g_group_tb!
    end
end

# A file's buffer whose file something else wrote: read again when it has
# no changes of its own, else a warning.
[* | buf:Buf] -> [*]
word disk-check
    let b:Buf in
        b 0 == if ret end
        b term? b dir? or if ret end
        b.tb@ tb_changed_on_disk? not b.unread@ or if ret end
        b.tb@ tb_path is_file? not if ret end
        b.tb@ tb_modified? if
            b buf-name "the file changed on disk: " 2swap str_cat " (:e! reads it, :w! writes over it)" str_cat say-err-str ret
        end
        b buf-reload
        b.unread@ if ret end
        b buf-name "read again (it changed on disk): " 2swap str_cat say-str
    end
end

# disk-check on the buffers the windows show.
[*] -> [*]
word disk-check-all
    all-wins
    let ws in ws da_len for j in j ws swap da_get Win.buf@ disk-check end end
end

# :e FILE: the file in the window (:e! reads the file again).
[*] -> [*]
word ex-edit
    ex-arg nip 0 == if
        cbuf dir? if cbuf dup Buf.dir@ over Buf.dirn@ str_copy 2dup >r >r dir-load drop r> r> str_free ret end
        ctb tb_path nip 0 == if "no file name" say-err ret end
        g_bang @ not ctb tb_modified? and if "no write since last change (:e! drops the changes)" say-err ret end
        cbuf buf-reload
        ret
    end
    ex-arg "#" streq if c-alternate ret end
    g_bang @ not modified-elsewhere? and if "no write since last change (add ! to override)" say-err ret end
    ex-arg buf-open
    g_win@ swap win-show
    0 g_group_tb!
end command "e" command "edit"

# :sp and :vs: the window split, the file (or this buffer) in the new one.
[* | kind:int] -> [*]
word ex-split
    g_vert @ if drop NK_COLS end
    dup win-room? not if drop "not enough room" say-err ret end
    ex-arg nip 0 > if ex-arg buf-open else cbuf end
    win-split
end

# :res [N]: the window's height made N lines, +N and -N grown and shrunk by
# N, without N as high as it goes; the width, after :vert.
[*] -> [*]
word ex-resize
    g_vert @ if NK_COLS else NK_ROWS end
    let ax in
        ex-arg
        let a n in
            n 0 == if ax 100000 win-resize ret end
            a n parse_int not if drop "resize: a number" say-err ret end
            a u8@ 43 == a u8@ 45 == or if ax swap win-grow ret end
            ax swap 0 max win-resize
        end
    end
end command "res" command "resize"

# :vert CMD: the command, side by side: :vert sp splits as :vs does, :vert
# res sizes the width.
[*] -> [*]
word ex-vert
    ex-arg dup 0 == if 2drop "vert: a command" say-err ret end
    str_copy
    let a n in
        1 g_vert! a n ex-run 0 g_vert!
        a n str_free
    end
end command "vert" command "vertical"

# The buffer whose name has the text in it (the one whose name it is, when
# more do): its index; -1 for none, -2 when more than one have it.
[*, addr:ptr | len:int] -> [* | index:int]
word buf-named
    -1
    let a n found in
        g_bufs@ da_len for i in
            g_bufs@ i da_get buf-name
            2dup a n streq if 2drop i ret end
            a n contains? if
                found -1 == if i found! else -2 found! end
            end
        end
        found
    end
end

# :bn (1), :bp (-1), :b N or :b NAME (0: the buffer with the number, or
# the one whose name has the text in it).
[* | how:int] -> [*]
word ex-buffer
    let h in
        h 0 == if
            ex-arg
            let a n in
                n 0 == if "a buffer's number or name" say-err ret end
                a n "#" streq if c-alternate ret end
                a n parse_int if
                    dup 1 < over g_bufs@ da_len > or if drop "no buffer " a n str_cat say-err-str ret end
                    1 -
                else
                    drop a n buf-named
                    dup -1 == if drop "no buffer matches " a n str_cat say-err-str ret end
                    dup -2 == if drop "more than one buffer matches " a n str_cat say-err-str ret end
                end
                g_win@ g_bufs@ rot da_get win-show
            end
            ret
        end
        g_bufs@ cbuf da_find
        h +
        g_bufs@ da_len + g_bufs@ da_len %
        g_win@ g_bufs@ rot da_get win-show
    end
end

# :ls's mark of the buffer: % the window's, # its alternate.
[* | buf:Buf] -> [*, addr:ptr | len:int]
word ls-mark
    dup cbuf == if drop "%" ret end
    g_win@ Win.alt@ == if "#" ret end
    " "
end

# :ls: the buffers, the current one marked.
[*] -> [*]
word ex-ls
    64 strbuf_new
    g_bufs@ da_len for i in
        i 0 > if "  " strbuf_append end
        i 1 + strbuf_append_int
        g_bufs@ i da_get
        let b:Buf in
            b ls-mark strbuf_append
            b.tb@ tb_modified? if "+" else " " end strbuf_append
            b buf-name strbuf_append
        end
    end
    strbuf_detach say-str
end command "ls"

# The option the name (or its short name) is: 1 to OPT_COUNT, 0 for none.
[*, addr:ptr | len:int] -> [* | id:int]
word opt-id
    let a n in
        a n is? ["expandtab" | "et"] if 1 ret end
        a n is? ["number" | "nu"] if 2 ret end
        a n is? ["autoindent" | "ai"] if 3 ret end
        a n is? ["hlsearch" | "hls"] if 4 ret end
        a n is? ["incsearch" | "is"] if 5 ret end
        a n is? ["ignorecase" | "ic"] if 6 ret end
        a n is? ["smartcase" | "scs"] if 7 ret end
        a n "check" streq if 8 ret end
        a n "stack" streq if 9 ret end
        a n "git" streq if 10 ret end
        a n "mouse" streq if 11 ret end
        a n is? ["tabstop" | "ts"] if 12 ret end
        a n is? ["shiftwidth" | "sw"] if 13 ret end
        a n is? ["clipboard" | "cb"] if 14 ret end
        a n "lsp" streq if 15 ret end
        a n "l2lsp" streq if 16 ret end
        a n "hints" streq if 17 ret end
        a n "semantic" streq if 18 ret end
        a n "stackhints" streq if 19 ret end
        a n "stackline" streq if 20 ret end
        a n "wordkinds" streq if 21 ret end
        a n is? ["commentstring" | "cms"] if 22 ret end
        a n "list" streq if 23 ret end
        a n is? ["listchars" | "lcs"] if 24 ret end
        a n is? ["largefile" | "lf"] if 25 ret end
        a n is? ["countlines" | "cl"] if 26 ret end
        0
    end
end

[* | id:int] -> [*, addr:ptr | len:int]
word opt-name
    dup 1 == if drop "expandtab" ret end
    dup 2 == if drop "number" ret end
    dup 3 == if drop "autoindent" ret end
    dup 4 == if drop "hlsearch" ret end
    dup 5 == if drop "incsearch" ret end
    dup 6 == if drop "ignorecase" ret end
    dup 7 == if drop "smartcase" ret end
    dup 8 == if drop "check" ret end
    dup 9 == if drop "stack" ret end
    dup 10 == if drop "git" ret end
    dup 11 == if drop "mouse" ret end
    dup 12 == if drop "tabstop" ret end
    dup 13 == if drop "shiftwidth" ret end
    dup 14 == if drop "clipboard" ret end
    dup 15 == if drop "lsp" ret end
    dup 16 == if drop "l2lsp" ret end
    dup 17 == if drop "hints" ret end
    dup 18 == if drop "semantic" ret end
    dup 19 == if drop "stackhints" ret end
    dup 20 == if drop "stackline" ret end
    dup 21 == if drop "wordkinds" ret end
    dup 22 == if drop "commentstring" ret end
    dup 23 == if drop "list" ret end
    dup 24 == if drop "listchars" ret end
    dup 25 == if drop "largefile" ret end
    dup 26 == if drop "countlines" ret end
    drop ""
end

# The variable that holds the option.
[* | id:int] -> [* | var:ptr]
word opt-var
    dup 1 == if drop g_expand ret end
    dup 2 == if drop g_number ret end
    dup 3 == if drop g_autoindent ret end
    dup 4 == if drop g_hls ret end
    dup 5 == if drop g_incsearch ret end
    dup 6 == if drop g_ic ret end
    dup 7 == if drop g_scs ret end
    dup 8 == if drop g_autocheck ret end
    dup 9 == if drop g_showstack ret end
    dup 10 == if drop g_git ret end
    dup 11 == if drop g_mouse ret end
    dup 12 == if drop g_tabstop ret end
    dup 13 == if drop g_sw ret end
    dup 14 == if drop g_clip_unnamed ret end
    dup 15 == if drop g_lsp_on ret end
    dup 16 == if drop g_lsp_l2 ret end
    dup 17 == if drop g_lsp_hints ret end
    dup 18 == if drop g_lsp_sem ret end
    dup 19 == if drop g_stackhints ret end
    dup 20 == if drop g_stackline ret end
    dup 21 == if drop g_wordkinds ret end
    dup 25 == if drop g_large_mb ret end
    dup 26 == if drop g_count_on ret end
    # (23, list, the only one left)
    drop g_list
end

# The option listed i-th in the help: tabstop and shiftwidth first, then
# the others as numbered.
[* | i:int] -> [* | id:int]
word opt-at
    dup 2 < if 12 + ret end
    dup 13 < if 1 - ret end
    dup 13 == if drop 14 ret end
    1 +
end

# The option's short name (its name when it has none).
[* | id:int] -> [*, addr:ptr | len:int]
word opt-short
    dup 1 == if drop "et" ret end
    dup 2 == if drop "nu" ret end
    dup 3 == if drop "ai" ret end
    dup 4 == if drop "hls" ret end
    dup 5 == if drop "is" ret end
    dup 6 == if drop "ic" ret end
    dup 7 == if drop "scs" ret end
    dup 12 == if drop "ts" ret end
    dup 13 == if drop "sw" ret end
    dup 14 == if drop "cb" ret end
    dup 22 == if drop "cms" ret end
    dup 24 == if drop "lcs" ret end
    dup 25 == if drop "lf" ret end
    dup 26 == if drop "cl" ret end
    opt-name
end

# opt-show with the short name.
[*, sb:ptr | id:int] -> [* | sb:ptr]
word opt-show-short
    let sb i in
        i opt-kind
        let k in
            k 0 == if
                sb i opt-var @ not if "no" strbuf_append end i opt-short strbuf_append ret
            end
            sb i opt-short strbuf_append 61 strbuf_append_char
            k 1 == if i opt-var @ strbuf_append_int ret end
            k 3 == if i opt-text-show ret end
            i opt-var @ if "unnamed" strbuf_append end
        end
    end
end

# 0 on or off, 1 a number, 2 a word (unnamed or nothing), 3 a text of its
# own (opt-text-show, opt-text-set).
[* | id:int] -> [* | kind:int]
word opt-kind
    dup 12 == if drop 1 ret end
    dup 13 == if drop 1 ret end
    dup 14 == if drop 2 ret end
    dup 22 == if drop 3 ret end
    dup 24 == if drop 3 ret end
    dup 25 == if drop 1 ret end
    drop 0
end

# The value of an option that is a text.
[*, sb:ptr | id:int] -> [* | sb:ptr]
word opt-text-show 22 == if cm-shown else ws-shown end end

# It set to the text.
[*, addr:ptr, len:int | id:int] -> [*]
word opt-text-set 22 == if cm-set else ws-set end end

# What an option changed sets off.
[* | id:int] -> [*]
word opt-changed
    let i in
        i 4 == g_hls @ and if 1 g_hls_on! end
        i 10 == if git-forget-all end
        i 11 == if g_mouse @ tui_mouse end
        i is? [15 | 16] if lsp-reconsider end
        i 25 == if large-reconsider end
        i 26 == if large-arm end
        i is? [17 | 18] if g_lsp_servers@ da_len for j in j g_lsp_servers@ swap da_get lsp-docs-dirty end lsp-arm end
    end
end

# "name=value", or "name" / "noname" for one on or off.
[*, sb:ptr | id:int] -> [* | sb:ptr]
word opt-show
    let sb i in
        i opt-kind
        let k in
            k 0 == if
                sb i opt-var @ not if "no" strbuf_append end i opt-name strbuf_append ret
            end
            sb i opt-name strbuf_append 61 strbuf_append_char
            k 1 == if i opt-var @ strbuf_append_int ret end
            k 3 == if i opt-text-show ret end
            i opt-var @ if "unnamed" strbuf_append end
        end
    end
end

# One of :set's words: NAME (on, or shown for a number), noNAME, invNAME
# or NAME! (the other way), NAME? (shown), NAME=VALUE; an error said for
# one that is not an option.
[*, addr:ptr | len:int] -> [* | ok:bool]
word opt-set1
    let a n in
        # (name=value)
        a n 61 index_of_byte
        let eq in
            eq 0 > if
                a eq opt-id
                let i in
                    i 0 == i opt-kind 0 == or if "unknown option: " a eq str_cat say-err-str 0 ret end
                    a eq + 1 + n eq - 1 -
                    let va vn in
                        i opt-kind 1 == if
                            va vn parse_int not if drop "a number: " a n str_cat say-err-str 0 ret end
                            i 25 == if 0 max 1000000000 min else 1 max 32 min end i opt-var swap !
                        elif i opt-kind 3 == if
                            va vn i opt-text-set
                        else
                            va vn is? ["unnamed" | "unnamedplus"] i opt-var swap !
                        end
                    end
                    i opt-changed 1 ret
                end
            end
        end
        # (name? and name!)
        n 1 > if a n + 1 - u8@ else 0 end
        let last in
            last 63 == if
                a n 1 - opt-id
                let i in
                    i 0 == if "unknown option: " a n 1 - str_cat say-err-str 0 ret end
                    32 strbuf_new i opt-show strbuf_detach say-str 1 ret
                end
            end
            last 33 == if a n 1 - opt-id else 0 end
            a n "inv" starts_with? if drop a 3 + n 3 - opt-id end
            let t in
                t if
                    t opt-kind 0 != if "not on or off: " a n str_cat say-err-str 0 ret end
                    t opt-var dup @ not ! t opt-changed 1 ret
                end
            end
        end
        a n opt-id
        let i in
            i if
                i opt-kind 0 == if i opt-var 1 ! i opt-changed 1 ret end
                32 strbuf_new i opt-show strbuf_detach say-str 1 ret
            end
        end
        a n "no" starts_with? if a 2 + n 2 - opt-id else 0 end
        let i in
            i and-if i opt-kind 0 == end if i opt-var 0 ! i opt-changed 1 ret end
        end
        "unknown option: " a n str_cat say-err-str 0
    end
end

# :set: the options as they are (:set alone); NAME, noNAME, NAME!,
# invNAME, NAME?, NAME=VALUE (see |options|).
[*] -> [*]
word ex-set
    ex-arg nip 0 == if
        64 strbuf_new
        OPT_COUNT for j in j 1 + opt-show 10 strbuf_append_char end
        strbuf_detach 2dup popup str_free ret
    end
    0 ex-arg split_ws let i parts in
        while i parts strlist_len < do
            parts i strlist_get str_copy 1 i+! let a n in
                # (`\ ` is a space of the value's)
                while a n "\\" ends_with? do
                    a n 1 - " " str_cat i parts strlist_len < if 2dup parts i strlist_get str_cat 2swap str_free 1 i+! end
                    a n str_free n! a!
                end
                n if a n opt-set1 drop end
                a n str_free
            end
        end
        parts strlist_free
    end
end command "set"

# Whether the byte goes on a command's name (a lowercase letter; after the
# first, also an uppercase one, a digit, - or _).
[*, byte:int | later:bool] -> [* | bool]
word name-byte?
    let c later in
        c is? [97..122] if 1 ret end
        later not if 0 ret end
        c is? [65..90 | 48..57 | 45 | 95]
    end
end

# The command's lines: its range, the cursor's line for none.
[*] -> [*, first:any | last:any]
word ex-range
    g_ra @ 0 < if cline cline ret end
    g_ra @ g_rb @ min 0 max nlines 1 - min
    g_ra @ g_rb @ max 0 max nlines 1 - min
end

# A part of :s/re/text/ from i to the delimiter (not one after a
# backslash) into sb: \ before the delimiter dropped, other backslashes
# kept; where the part after the delimiter starts (len at the end).
[*, addr:ptr, len:int, i:int, delim:int | sb:ptr] -> [* | i:int]
word s-part
    let a n i d sb in
        begin
            i n >= if n ret end
            a i + u8@
            let c in
                c d == if i 1 + ret end
                c 92 == i 1 + n < and if
                    a i + 1 + u8@ d != if sb 92 strbuf_append_char drop end
                    sb a i + 1 + u8@ strbuf_append_char drop
                    2 i+!
                else
                    sb c strbuf_append_char drop
                    1 i+!
                end
            end
        again
    end
end

# The command's lines: its range, all of them for none.
[*] -> [*, first:any | last:any]
word range-or-all
    g_ra @ 0 < if 0 nlines 1 - ret end
    ex-range
end

# The lines with their newlines (a new string).
[*, first:int | last:int] -> [*, addr:ptr | len:int]
word lines-text
    let l1 l2 in
        ctb l1 lstart l2 1 + nlines < if l2 1 + lstart else tlen end l1 lstart - tb_slice
    end
end

# The lines (with their newlines) replaced by the text (lines too: a
# newline after the last added when the old ones had one).
[*, first:int, last:int, addr:ptr | len:int] -> [*]
word lines-replace
    let l1 l2 a n in
        l1 lstart l2 1 + nlines < if l2 1 + lstart else tlen end
        let s e in
            e s > and-if ctb e 1 - tb_byte 10 == end
            n 0 > and-if a n + 1 - u8@ 10 != end and
            if
                ctb s e s - a n "\n" str_cat 2dup >r >r tb_replace r> r> str_free
            else
                ctb s e s - a n tb_replace
            end
        end
    end
end

# The text put as lines below the line (-1: above the first), the cursor
# on the first of them.
[*, line:int, addr:ptr | len:int] -> [*]
word put-lines-after
    let l a n in
        n 0 == if ret end
        n 1 + strbuf_new a n strbuf_append
        a n + 1 - u8@ 10 != if 10 strbuf_append_char end
        strbuf_detach
        let ta tn in
            l 1 +
            let tl in
                tl nlines >= if
                    tlen
                    let e in
                        e 0 > and-if ctb e 1 - tb_byte 10 != end if
                            e "\n" ins e 1 + ta tn 1 - ins
                        else
                            e ta tn ins
                        end
                    end
                else
                    tl lstart ta tn ins
                end
                tl nlines 1 - min first-nonblank cpos! set-want
            end
            ta tn str_free
        end
    end
end

# :r FILE: the file's lines below the cursor's (the range's last); :r !CMD
# (or :r!CMD) the command's output.
[*] -> [*]
word ex-read
    ex-arg
    let a n in
        n 0 == if "r FILE or r !CMD" say-err ret end
        g_ra @ 0 < if cline else ex-range nip end
        let l in
            g_bang @ a u8@ 33 == or if
                a u8@ 33 == if a 1 + n 1 - else a n end sh-cmd
                "" cmd_stdin 30000 cmd_timeout
                dup cmd_output
                let c oa on code in
                    c cmd_free
                    code 0 < on 0 == and if oa on str_free "the command failed: " code as Err strerror str_cat say-err-str ret end
                    l oa on put-lines-after
                    oa on str_free
                end
                ret
            end
            a n file_size ignore read-max > if "too large to be read into a text: " a n str_cat say-err-str ret end
            a n file_read dup if nip nip
                strerror "cannot read " a n str_cat ": " str_cat 2swap str_cat say-err-str ret
            end drop
            let fa fn in
                l fa fn put-lines-after
                fa fn str_free
            end
        end
    end
end command "r" command "read"

# :!CMD: the command in a terminal's window; :{range}!CMD: the lines given
# to the command and replaced by its output (:%!sort).
[*] -> [*]
word ex-bang
    g_arg @ g_argn @
    let a n in
        n 0 == if "!CMD" say-err ret end
        g_ra @ 0 < if
            a n sh-cmd "[!] " a n str_cat term-start-named ret
        end
        ex-range
        let l1 l2 in
            l1 l2 lines-text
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
                # (a command that failed and wrote nothing: the lines kept)
                code 0 != on 0 == and not if l1 l2 oa on lines-replace end
                oa on str_free
                l1 nlines 1 - min first-nonblank cpos! set-want
                en if ea en 10 split_char dup 0 strlist_get str_copy rot strlist_free say-err-str end
                ea en str_free
                en 0 == code 0 != and if "the command's exit code: " code int>str str_cat say-err-str end
            end
        end
    end
end

# :g/re/CMD (:v/re/CMD and :g!, invert 1: the lines it does not match):
# CMD run on each line of the range (all of them without one) the regex
# matches, the cursor on it; without CMD the lines shown.
[* | invert:int] -> [*]
word ex-global
    g_bang @ if not end
    g_arg @ g_argn @
    let inv a n in
        n 2 < if "g/re/CMD" say-err ret end
        a u8@
        let d in
            32 strbuf_new
            let pb in
                a n 1 d pb s-part
                let i in
                    pb strbuf_len 0 == if
                        g_search @ strbuf_len 0 == if pb strbuf_free "no previous pattern" say-err ret end
                        pb g_search @ strbuf_str strbuf_append drop
                    end
                    pb strbuf_str 2dup search-flags REGEX_MULTILINE - vre-compile
                    pb strbuf_free
                    dup 0 == if drop pat-error say-err ret end
                    a i + n i - str_copy
                    range-or-all 16 da_new
                    let re ca cn l1 l2 marks in
                        l2 1 + l1 - for j in
                            j l1 +
                            let l in
                                l ltext 2dup re -rot regex_search -rot str_free
                                inv if not end
                                if &marks ctb l lstart 0 tb_mark_new push end
                            end
                        end
                        re regex_free
                        marks da_len 0 == if "pattern not found" say-err
                        else
                            cn 0 == if
                                # (no command: the lines shown)
                                256 strbuf_new
                                let sb in
                                    marks da_len for j in
                                        j marks swap da_get tb_mark_pos line-of
                                        let l in
                                            sb l label-of strbuf_append 32 strbuf_append_char drop
                                            l ltext 2dup sb -rot strbuf_append drop str_free
                                            sb 10 strbuf_append_char drop
                                        end
                                    end
                                    sb strbuf_detach 2dup popup str_free
                                end
                            else
                                -1
                                let last_ in
                                    marks da_len for j in
                                        j marks swap da_get tb_mark_pos
                                        let p in
                                            p last_ != if
                                                p last_!
                                                p line-of lstart cpos!
                                                -1 g_ra! -1 g_rb!
                                                ca cn ex-run
                                            end
                                        end
                                    end
                                end
                            end
                        end
                        marks da_len for j in j marks swap da_get ctb swap tb_mark_free end
                        marks da_free
                        ca cn str_free
                        clamp-normal set-want
                    end
                end
            end
        end
    end
end

# The number the text starts with (a - first: negative).
[*, addr:ptr | len:int] -> [* | n:int]
word sort-num
    let a n in
        0 0
        let i neg in
            n 0 > if a u8@ 45 == if 1 neg! 1 i! end end
            0
            while i n < and-if a i + u8@ is? [48..57] end do
                10 * a i + u8@ 48 - + 1 i+!
            end
            neg if 0 swap - end
        end
    end
end

# The first number in the line (the least there is for none: such lines
# first).
[*, addr:ptr | len:int] -> [* | n:int]
word sort-key-num
    let a n in
        0
        let i in
            while i n < do
                a i + u8@ is? [48..57] if
                    i 0 > and-if a i + 1 - u8@ 45 == end if -1 i+! end
                    a i + n i - sort-num ret
                end
                1 i+!
            end
        end
        0 1 62 shl -
    end
end

# :sort's order of two lines (string list entries): by their first
# numbers (n), case ignored (i), else by bytes.
[*, p:ptr | q:ptr] -> [* | order:int]
word sort-cmp
    let p q in
        g_sort_how @ 1 band if
            p @ p 8 + @ sort-key-num q @ q 8 + @ sort-key-num
            2dup < if 2drop -1 ret end > if 1 ret end
            0 ret
        end
        g_sort_how @ 2 band if
            p @ p 8 + @ str_copy to_lower! q @ q 8 + @ str_copy to_lower!
            let a1 n1 a2 n2 in
                a1 n1 a2 n2 strcmp
                a1 n1 str_free a2 n2 str_free
            end
            ret
        end
        p @ p 8 + @ q @ q 8 + @ strcmp
    end
end

# :[range]sort[!] [n] [i] [u]: the lines (all without a range) sorted: by
# their first number (n), case ignored (i), the same ones once (u), the
# other way (!).
[*] -> [*]
word ex-sort
    0 g_sort_how!
    ex-arg
    let a n in
        n for j in j a + u8@
            dup 110 == if g_sort_how @ 1 bor g_sort_how! end
            dup 105 == if g_sort_how @ 2 bor g_sort_how! end
            117 == if g_sort_how @ 4 bor g_sort_how! end
        end
    end
    range-or-all
    let l1 l2 in
        l2 l1 <= if ret end
        strlist_new
        l2 l1 - 1 + for j in j l1 + ltext strlist_push end
        let sl in
            sl da_data sl strlist_len 16 q( sort-cmp ) sort_records
            sl strlist_len 64 * strbuf_new
            sl strlist_len
            let sb k in
                k for j in
                    j g_bang @ if k 1 - swap - end
                    let i in
                        # (u: one of each, the ones after it the same in the order)
                        g_sort_how @ 4 band i 0 > and g_bang @ not and and-if
                            i 1 -
                            sl da_data swap 16 * + sl da_data i 16 * + sort-cmp 0 ==
                        end
                        g_bang @ g_sort_how @ 4 band and i k 1 - < and if
                            drop sl da_data i 1 + 16 * + sl da_data i 16 * + sort-cmp 0 ==
                        end
                        not if sb sl i strlist_get strbuf_append 10 strbuf_append_char drop end
                    end
                end
                l1 l2 sb strbuf_str lines-replace
                sb strbuf_free
            end
            sl strlist_len for j in j sl swap strlist_get str_free end
            sl strlist_free
        end
        l1 first-nonblank cpos! set-want
    end
end command "sor" command "sort"

# The keys run as typed (as a macro is: an error stops them), then what
# they left half done ended, as Esc ends it.
[* | keys:ptr] -> [*]
word run-keys
    g_play_depth @ 100 >= if drop "macros nested too deep" say-err ret end
    let keys in
        1 g_play_depth+! 0 g_failed!
        keys da_len for j in j g_failed @ if drop else keys swap da_get handle end end
        -1 g_play_depth+!
        g_mode @ M_NORMAL != if TUI_KEY_ESC handle end
        g_mode @ M_NORMAL != if TUI_KEY_ESC handle end
        reset-op
    end
end

# :[range]normal KEYS: the keys (written as maps write them: <Esc>, <CR>)
# run in normal mode, once on each line of the range (at its start).
[*] -> [*]
word ex-normal
    ex-arg dup 0 == if 2drop "normal KEYS" say-err ret end
    parse-keys
    # (:normal! with no map applying to the keys)
    g_bang @ dup g_noremap+! swap
    let nb keys in
        g_ra @ 0 < if
            keys run-keys
        else
            ex-range 16 da_new
            let l1 l2 marks in
                l2 l1 - 1 + for j in j l1 + lstart &marks ctb rot 0 tb_mark_new push end
                marks da_len for j in
                    j marks swap da_get tb_mark_pos line-of lstart cpos!
                    keys run-keys
                end
                marks da_len for j in j marks swap da_get ctb swap tb_mark_free end
                marks da_free
            end
        end
        keys da_free
        g_noremap g_noremap @ nb - !
    end
end command "norm" command "normal"

# @: : the last command line again (count times).
[*] -> [*]
word ex-repeat
    g_hist@ strlist_len 0 == if "no command line yet" say-err ret end
    g_hist@ dup strlist_len 1 - strlist_get str_copy
    count1 0 g_count!
    let a n k in
        k for a n ex-run end
        a n str_free
    end
end

# A byte of the replacement, its case as \u \l \U \L said.
[*, sb:ptr | c:int] -> [* | sb:ptr]
word s-put
    let sb c_ in
        g_sx_one @ if
            g_sx_one @ 1 == if c_ char_upper else c_ char_lower end c_!
            0 g_sx_one!
        else
            g_sx_all @ 1 == if c_ char_upper c_! end
            g_sx_all @ 2 == if c_ char_lower c_! end
        end
        sb c_ strbuf_append_char
    end
end

# The match's group i into sb (none when it took no part).
[*, re:ptr, text:ptr, sb:ptr | i:int] -> [*]
word s-group
    let re t sb i in
        re i regex_group
        let s e in
            s 0 < if ret end
            e s - for j in j s + t + u8@ sb swap s-put drop end
        end
    end
end

# The replacement for the match (in text) into sb: & and \0 the match, \1
# ... \9 its groups, \r \n a new line, \t a tab, \u \l the next byte's
# case, \U \L the case until \E (or \e).
[*, re:ptr, text:ptr | sb:ptr] -> [*]
word s-expand
    let re t sb in
        0 g_sx_one! 0 g_sx_all!
        g_sub_rep @ strbuf_str
        let a n in
            0
            let i in
                while i n < do
                    a i + u8@
                    let c in
                        1 i+!
                        c 38 == if re t sb 0 s-group continue end
                        c 92 == i n < and if
                            a i + u8@ 1 i+!
                            let e in
                                e is? [48..57] if re t sb e 48 - s-group continue end
                                e 117 == if 1 g_sx_one! continue end
                                e 108 == if 2 g_sx_one! continue end
                                e 85 == if 1 g_sx_all! continue end
                                e 76 == if 2 g_sx_all! continue end
                                e is? [69 | 101] if 0 g_sx_all! 0 g_sx_one! continue end
                                e is? [114 | 110] if sb 10 strbuf_append_char drop continue end
                                e 116 == if sb 9 strbuf_append_char drop continue end
                                sb e s-put drop
                            end
                            continue
                        end
                        sb c s-put drop
                    end
                end
            end
        end
    end
end

# Whether :s takes c as its delimiter (not a letter, digit, space, \ " | &).
[* | c:int] -> [* | bool]
word sub-delim?
    dup 32 <= over 92 == or over 34 == or over 124 == or over 38 == or if drop 0 ret end
    dup is? [48..57] if drop 0 ret end
    dup is? [65..90] if drop 0 ret end
    is? [97..122] not
end

# A flag's bit: g 1, i 2, I 4, c 8, n 16, e 32 (r 0: taken, does nothing);
# -1 for another byte.
[* | c:int] -> [* | bit:int]
word sub-flag
    dup 103 == if drop 1 ret end
    dup 105 == if drop 2 ret end
    dup 73 == if drop 4 ret end
    dup 99 == if drop 8 ret end
    dup 110 == if drop 16 ret end
    dup 101 == if drop 32 ret end
    dup is? [114 | 32] if drop 0 ret end
    drop -1
end

# :s's flags after its parts (& first: the last ones kept, more added),
# then a count: the lines from the range's last (g_sub_count, 0 for none).
[*, addr:ptr | len:int] -> [* | ok:bool]
word sub-flags
    let a n in
        0 g_sub_count!
        0
        let i in
            n 0 > and-if a u8@ 38 == end if 1 i! else 0 g_sub_flags! end
            while i n < do
                a i + u8@
                let c in
                    c is? [48..57] if
                        a i + n i - parse_int not if drop "a count after the flags" say-err 0 ret end
                        g_sub_count! 1 ret
                    end
                    c sub-flag
                    dup 0 < if drop "unknown flag: " a i + n i - str_cat say-err-str 0 ret end
                    g_sub_flags g_sub_flags @ rot bor !
                end
                1 i+!
            end
            1
        end
    end
end

# /re/text/ (the delimiter its first byte) into g_sub_re and g_sub_rep (~
# in text the last one's text; an empty re the last search's); what
# follows, the flags.
[*, addr:ptr | len:int] -> [*, addr:ptr|0 | len:int]
word sub-parse
    let a n in
        a u8@
        let d in
            32 strbuf_new 32 strbuf_new
            let pb rb in
                a n 1 d pb s-part
                a n rot d rb s-part
                let i in
                    # (~: the last replacement; \~ itself)
                    g_sub_prev @ strbuf_reset drop
                    rb strbuf_str
                    let ra rn in
                        0
                        let j in
                            while j rn < do
                                ra j + u8@
                                dup 92 == j 1 + rn < and if
                                    drop g_sub_prev @ ra j + 2 strbuf_append drop 2 j+! continue
                                end
                                dup 126 == if drop g_sub_prev @ g_sub_rep @ strbuf_str strbuf_append drop 1 j+! continue end
                                g_sub_prev @ swap strbuf_append_char drop
                                1 j+!
                            end
                        end
                    end
                    g_sub_rep @ strbuf_reset g_sub_prev @ strbuf_str strbuf_append drop
                    rb strbuf_free
                    pb strbuf_len if
                        g_sub_re @ strbuf_reset pb strbuf_str strbuf_append drop
                        g_search @ strbuf_reset pb strbuf_str strbuf_append drop 1 g_sdir!
                    else
                        g_search @ strbuf_len 0 == if pb strbuf_free "no previous pattern" say-err 0 0 ret end
                        g_sub_re @ strbuf_reset g_search @ strbuf_str strbuf_append drop
                    end
                    pb strbuf_free
                    1 g_sub_set!
                    a i + n i -
                end
            end
        end
    end
end

# The pattern compiled for :s (^ $ at each line; i, I the case; 0 said).
[*, addr:ptr | len:int] -> [* | re:ptr]
word sub-compile
    2dup search-flags
    g_sub_flags @ 2 band if REGEX_ICASE bor end
    g_sub_flags @ 4 band if REGEX_ICASE bnot band end
    vre-compile
    dup 0 == if pat-error say-err end
end

# :s's lines: the range (the cursor's line without one), or with a count
# that many from its last.
[*] -> [*, first:any | last:any]
word sub-range
    ex-range
    g_sub_count @ 0 > if nip dup g_sub_count @ + 1 - nlines 1 - min end
end

# How many: always for n, else past two.
[*, count:int, lines:int | matched:int] -> [*]
word sub-say
    let c l m in
        m not c 2 <= and if ret end
        64 strbuf_new c strbuf_append_int
        m if " match" else " substitution" end strbuf_append
        c 1 != if m if "es" else "s" end strbuf_append end
        " on " strbuf_append l strbuf_append_int " line" strbuf_append l 1 != if "s" strbuf_append end
        strbuf_detach say-str
    end
end

# The text of lines to last without the buffer's last newline when last
# is its last line (a pattern's \n does not take it).
[*, addr:ptr, len:int | last:int] -> [*, addr:ptr | len:int]
word last-nl-cut
    let a n l in
        a n
        l nlines 1 - >= n 0 > and if a n + 1 - u8@ 10 == if 1 - end end
    end
end

# The line counted on over the new lines from from to to.
[*, addr:ptr, from:int, to:int | line:a] -> [* | line:a]
word text-lines
    let a f t l in
        t f - 0 max for j in j f + a + u8@ 10 == if 1 l+! end end
        l
    end
end

# Every match of the lines (each line's first without g) replaced, or only
# counted with n: one change from the last match back to the first, so the
# marks between keep their places.
[*, re:ptr, first:int | last:int] -> [*]
word sub-all
    let re l1 l2 in
        l1 lstart
        l1 l2 lines-text l2 last-nl-cut
        let base ta tn in
            16 da_new 0 0 0 -1 0 0
            let edits pos cnt nl lastl lp li in
                begin
                    pos tn > if break end
                    re ta tn pos regex_search_from not if break end
                    re 0 regex_group
                    let s e in
                        # (past the range's last newline: the next line's)
                        s tn == tn 0 > and if ta tn + 1 - u8@ 10 == if break end end
                        ta lp s li text-lines li! s lp!
                        g_sub_flags @ 1 band not li lastl == and if
                            # (this line done: on at the next)
                            s while dup tn < and-if ta over + u8@ 10 != end do 1 + end 1 +
                            pos! continue
                        end
                        1 cnt+!
                        li lastl != if 1 nl+! li lastl! end
                        g_sub_flags @ 16 band not if
                            64 strbuf_new
                            let sb in
                                re ta sb s-expand
                                &edits s push &edits e push &edits sb push
                            end
                        end
                        e s == if s 1 + else e end pos!
                    end
                again
                ta tn str_free
                cnt 0 == if
                    edits da_free
                    g_sub_flags @ 32 band not if "pattern not found: " g_sub_re @ strbuf_str str_cat say-err-str end
                    ret
                end
                0 -1
                let delta cur in
                    # (first to last, each at its place moved by the ones
                    # before)
                    edits da_len 3 / for j in j 3 *
                        let k in
                            edits k da_get base + delta +
                            edits k 1 + da_get base + delta +
                            edits k 2 + da_get
                            let s e sb in
                                ctb s e s - sb strbuf_str tb_replace
                                delta sb strbuf_len + e s - - delta!
                                s cur!
                                sb strbuf_free
                            end
                        end
                    end
                    cur 0 >= if cur line-of first-nonblank cpos! end
                end
                edits da_free
                cnt nl g_sub_flags @ 16 band sub-say
            end
        end
    end
end

# :s's confirming ends: its changes one undo step, the count said.
[*] -> [*]
word sc-done
    g_sc_re @ regex_free 0 g_sc_re!
    g_sc_grp @ if ctb tb_group_end 0 g_sc_grp! end
    g_msg @ strbuf_reset drop
    g_sc_cnt @ 0 > if g_sc_cnt @ g_sc_nl @ 0 sub-say end
    clamp-normal set-want
end

# The match g_sc_s..g_sc_e replaced by g_sc_rep; on after it.
[*] -> [*]
word sc-apply
    g_sc_grp @ not if ctb tb_group_begin 1 g_sc_grp! end
    g_sc_s @ g_sc_e @ g_sc_rep @ strbuf_str
    let s e ra rn in
        ctb s e text-nl-count
        ctb s e s - ra rn tb_replace
        ra rn 10 count_byte swap - g_sc_l2 swap g_sc_l2 @ + !
        1 g_sc_cnt+!
        s line-of g_sc_lastl @ != if 1 g_sc_nl+! end
        s rn + dup line-of g_sc_lastl!
        rn 0 == e s == and if 1 + end
        g_sc_pos!
    end
end

# The new lines in the text from from to to.
[*, tb:ptr, from:int | to:int] -> [* | n:int]
word text-nl-count
    let tb f t in
        0 t f - for j in j f + tb swap tb_byte 10 == if 1 + end end
    end
end

# :s's next match asked about (each replaced at once after a); the end
# when there is none.
[*] -> [*]
word sc-next
    begin
        g_sc_pos @ tlen > if sc-done ret end
        g_sc_pos @ line-of g_sc_l2 @ > if sc-done ret end
        g_sc_pos @ line-of
        let l0 in
            l0 lstart
            l0 g_sc_l2 @ nlines 1 - min lines-text g_sc_l2 @ last-nl-cut
        end
        let base ta tn in
            g_sc_re @ ta tn g_sc_pos @ base - 0 max regex_search_from not if
                ta tn str_free sc-done ret
            end
            g_sc_re @ 0 regex_group base + swap base + swap
            let s e in
                s line-of
                let l in
                    l g_sc_l2 @ > s tlen == or if ta tn str_free sc-done ret end
                    g_sub_flags @ 1 band not l g_sc_lastl @ == and if
                        ta tn str_free
                        l 1 + nlines >= if sc-done ret end
                        g_sc_pos l 1 + lstart !
                        continue
                    end
                    g_sc_rep @ strbuf_reset drop
                    g_sc_re @ ta g_sc_rep @ s-expand
                    ta tn str_free
                    g_sc_s s ! g_sc_e e !
                    g_sc_all @ if sc-apply continue end
                    s cpos! set-want
                    64 strbuf_new "replace with " strbuf_append g_sc_rep @ strbuf_str strbuf_append
                    " (y/n/a/q/l)?" strbuf_append strbuf_detach say-str
                    ret
                end
            end
        end
    again
end

# A key while :s confirms: y replaces, n leaves it, a replaces it and the
# rest, l replaces it and stops, q and Esc stop.
[* | key:int] -> [*]
word sc-key
    let k in
        k 121 == if sc-apply sc-next ret end
        k 110 == if
            g_sc_s @ line-of g_sc_lastl!
            g_sc_e @ g_sc_s @ == if g_sc_e @ 1 + else g_sc_e @ end g_sc_pos!
            sc-next ret
        end
        k 97 == if 1 g_sc_all! sc-apply sc-next ret end
        k 108 == if sc-apply sc-done ret end
        k is? [113 | TUI_KEY_ESC | 3] if sc-done ret end
    end
end

# The compiled pattern over :s's lines, as its flags say (c: each match
# asked about).
[* | re:ptr] -> [*]
word sub-run
    let re in
        sub-range
        let l1 l2 in
            g_sub_flags @ 8 band g_sub_flags @ 16 band not and if
                # (a first match to ask about, or not found)
                l1 l2 lines-text l2 last-nl-cut
                let ta tn in
                    re ta tn regex_search
                    ta tn str_free
                end
                not if
                    re regex_free
                    g_sub_flags @ 32 band not if "pattern not found: " g_sub_re @ strbuf_str str_cat say-err-str end
                    ret
                end
                g_sc_re re ! g_sc_pos l1 lstart ! g_sc_l2 l2 !
                -1 g_sc_lastl! 0 g_sc_cnt! 0 g_sc_nl! 0 g_sc_all! 0 g_sc_grp!
                sc-next
                ret
            end
            re l1 l2 sub-all
            re regex_free
        end
        clamp-normal set-want
    end
end

# :s's state made the first time.
[*] -> [*]
word sub-init
    g_sub_re @ if ret end
    32 strbuf_new g_sub_re! 32 strbuf_new g_sub_rep!
    32 strbuf_new g_sub_prev! 32 strbuf_new g_sc_rep!
end

# The last :s again, with the flags (& first: its flags and these), the
# last search's pattern for search.
[*, addr:ptr, len:int | search:int] -> [*]
word sub-again
    let a n srch in
        g_sub_set @ not if "no previous substitute" say-err ret end
        srch if
            g_search @ strbuf_len 0 == if "no previous pattern" say-err ret end
            g_sub_re @ strbuf_reset g_search @ strbuf_str strbuf_append drop
        end
        a n trim sub-flags not if ret end
        g_sub_re @ strbuf_str sub-compile dup 0 == if drop ret end
        sub-run
    end
end

# :[range]s/re/text/[flags] [count]: the matches of the vim pattern re
# replaced; :s [flags] the last again.
[*] -> [*]
word ex-subst
    sub-init
    ex-arg
    let a n in
        n 0 == if a n 0 sub-again ret end
        a u8@ sub-delim? not if a n 0 sub-again ret end
        a n sub-parse
        over 0 == if 2drop ret end
        sub-flags not if ret end
        g_sub_re @ strbuf_str sub-compile dup 0 == if drop ret end
        sub-run
    end
end command "s" command "su" command "substitute"

# :[range]&[&][flags] [count]: the last :s again (&&: with its flags).
[*] -> [*]
word ex-amp sub-init ex-arg 0 sub-again end command "&"

# :[range]~[&][flags] [count]: the last :s again with the last search's
# pattern.
[*] -> [*]
word ex-tilde sub-init ex-arg 1 sub-again end command "~"

# :wa: every changed buffer of a file written: 1 when they all were (an
# error said for one that was not, or that has no file).
[*] -> [* | ok:bool]
word ex-wall
    1 0
    let ok n in
        g_bufs@ da_len for j in
            j g_bufs@ swap da_get
            let b:Buf in
                b.name@ 0 == b.tb@ tb_modified? and if
                    b.tb@ tb_path nip 0 == if
                        "a changed buffer has no file (:w FILE in it)" say-err 0 ok!
                    else
                        b buf-write if 1 n+! else 0 ok! end
                    end
                end
            end
        end
        ok if n int>str " written" str_cat say-str end
        ok
    end
end

# ---------------------------------------------------------------------------
#  : commands on lines: :y :pu :m :t :j :le :ri :ce :retab
# ---------------------------------------------------------------------------

# A command's [x] [count] (:d :y): register x the one the command uses
# (A-Z: appended to); the count, 0 without one, -1 for an error (said).
[*] -> [* | count:int]
word ex-reg-count
    -1 g_regsel! 0 g_regapp!
    ex-arg
    let a n in
        n 0 > and-if a u8@ dup 48 < swap 57 > or end if
            a u8@ dup is? [65..90] g_regapp! reg-index
            dup 0 < if drop "not a register: " a 1 str_cat say-err-str -1 ret end
            g_regsel!
            1 a+! -1 n+!
        end
        a n trim dup 0 == if 2drop 0 ret end
        parse_int not over 1 < or if drop "a count, 1 or more" say-err -1 ret end
    end
end

# The command's lines; with a count, count lines from its range's last.
[* | count:int] -> [*, first:any | last:any]
word ex-count-range
    dup 0 > if ex-range nip tuck + 1 - nlines 1 - min ret end
    drop ex-range
end

# :[range]y[ank] [x] [count]: the lines yanked (into register x); the
# cursor stays.
[*] -> [*]
word ex-yank
    ex-reg-count dup 0 < if drop ret end
    ex-count-range cpos
    let l1 l2 p in
        121 g_op! l1 lstart l2 lstart MK_LINE apply-op
        p cpos! clamp-normal
    end
end command "y" command "yank"

# :[range]d [x] [count]: the lines deleted (into register x).
[*] -> [*]
word ex-delete
    ex-reg-count dup 0 < if drop ret end
    ex-count-range
    let l1 l2 in l1 lstart l2 lstart MK_LINE 100 g_op! apply-op end
end command "d"

# Whether the command's line is 0 (:0put, :0r): above the first.
[*] -> [* | bool]
word zero-line? g_ra @ 0 >= g_addr0 @ and g_rb @ 0 == and end

# put-lines-after, the cursor on the last line put.
[*, line:int, addr:ptr | len:int] -> [*]
word lines-put
    let l a n in
        n 0 == if ret end
        l a n put-lines-after
        a n 10 count_byte a n + 1 - u8@ 10 != if 1 + end
        l + nlines 1 - min first-nonblank cpos! set-want
    end
end

# :[line]pu[t] [x]: the register's text as lines below the line (the
# cursor's; above it with !, :0put above the first), the cursor on the
# last of them.
[*] -> [*]
word ex-put
    -1 g_regsel!
    ex-arg trim
    let a n in
        n if
            a u8@ reg-index dup 0 < if drop "not a register: " a n str_cat say-err-str ret end
            g_regsel!
        end
    end
    g_ra @ 0 < if cline else ex-range nip end
    g_bang @ zero-line? or if 1 - end
    zero-line? g_bang @ and if drop -1 end
    reg-get drop
    -1 g_regsel!
    let l a n in
        n 0 == if "the register is empty" say-err ret end
        # (a copy: the register's text may change as it goes in)
        a n str_copy
        let ca cn in l ca cn lines-put ca cn str_free end
    end
end command "pu" command "put"

# :m's and :t's address, the line the lines go below (-1: above the first,
# as 0 says); -2 for none, or one that is not an address (said).
[*] -> [* | line:int]
word ex-dest
    ex-arg
    let a n in
        n 0 == if "an address: the line to put them below (0: above the first)" say-err -2 ret end
        0 g_addr0!
        a n 0 parse-line-addr
        let l e in
            l -2 == if "mark not set" say-err -2 ret end
            e n < e 0 == or if "not an address: " a n str_cat say-err-str -2 ret end
            g_addr0 @ if l 1 - else l end -1 max
        end
    end
end

# :[range]m[ove] {address}: the lines moved below the address's line, the
# cursor on the last of them.
[*] -> [*]
word ex-move
    ex-dest dup -2 == if drop ret end
    ex-range
    let d l1 l2 in
        d l1 >= d l2 < and if "the lines cannot go inside themselves" say-err ret end
        d l2 == d l1 1 - == or if l2 first-nonblank cpos! set-want ret end
        l1 l2 lines-text
        let ta tn in
            l1 lstart l2 1 + nlines < if l2 1 + lstart else tlen end over - del
            d l2 > if d l2 l1 - 1 + - else d end
            ta tn lines-put
            ta tn str_free
        end
    end
end command "m" command "move"

# :[range]t {address} and :co[py]: the lines copied below the address's
# line, the cursor on the last copy.
[*] -> [*]
word ex-copy
    ex-dest dup -2 == if drop ret end
    ex-range lines-text
    let d ta tn in d ta tn lines-put ta tn str_free end
end command "t" command "co" command "copy"

# :[range]j[oin][!] [count]: the lines joined as J joins them (the line
# and the next without a range of more than one); with ! nothing put
# between them, nothing taken away.
[*] -> [*]
word ex-join
    ex-arg trim
    let a n in
        0 n if drop a n parse_int not over 1 < or if drop "a count, 1 or more" say-err ret end end
    end
    let k in
        g_ra @ 0 < if cline cline else ex-range end
        let l1 l2 in
            k if l2 l1! l1 k + 1 - l2! end
            l2 l1 == if l1 1 + l2! end
            l2 nlines 1 - min l2!
            l2 l1 <= if ret end
            l1 lstart cpos!
            g_bang @ if
                l2 l1 - for l1 lend dup cpos! dup brk-len del end
                clamp-normal
            else
                l2 l1 - 1 + g_count! c-join 0 g_count!
            end
        end
    end
end command "j" command "join"

# The line's indentation made width columns (tabs and spaces, as > makes
# it).
[*, line:int | width:int] -> [*]
word line-indent!
    indent-text
    let l ia in_ in
        l lstart l first-nonblank l lstart - 0 max
        let s k in
            ia in_ s k slice 2dup >r >r streq r> r> str_free
            not if ctb s k ia in_ tb_replace end
        end
        ia in_ str_free
    end
end

# The columns of the line's text after its indentation, without the spaces
# at its end.
[* | line:int] -> [* | width:int]
word line-text-width
    dup ltext
    let l a n in
        n
        while dup 0 > and-if a over + 1 - u8@ is? [32 | 9] end do 1 - end
        a n rot off-col l indent-width -
        a n str_free
    end
end

# :[range]le[ft] [indent] (how 0), :ri[ght] [width] (1), :ce[nter]
# [width] (2): the lines' indentation made indent, or their text put at
# the width's end, or in its middle (80 columns without a width).
[* | how:int] -> [*]
word ex-align
    ex-arg trim
    let h a n in
        h if 80 else 0 end
        n if drop a n parse_int not over 0 < or if drop "a number of columns" say-err ret end end
        ex-range
        let w l1 l2 in
            l2 1 + l1 - for j in
                j l1 +
                let l in
                    h 0 == if l w line-indent! else
                        l line-text-width
                        let tw in
                            tw 0 > if
                                l w tw - h 2 == if 2 / end 0 max line-indent!
                            end
                        end
                    end
                end
            end
            l1 first-nonblank cpos! set-want
        end
    end
end

# White space from column from to column to, with tabstop's tabs (none
# with expandtab) and spaces.
[*, sb:ptr, from:int | to:int] -> [* | sb:ptr]
word retab-run
    let sb c_ e in
        g_expand @ not if
            while c_ g_tabstop @ + c_ g_tabstop @ % - e <= do
                sb 9 strbuf_append_char drop
                c_ g_tabstop @ + c_ g_tabstop @ % - c_!
            end
        end
        sb e c_ - sb-spaces
    end
end

# The line's runs of white space that have a tab (with all, of two spaces
# or more too) made again for the tabstop new, so that its text shows
# where it did with tabstop.
[*, line:int, new:any | all:any] -> [*]
word retab-line
    let l nt all in
        l ltext
        let a n in
            n 16 + strbuf_new 0 0 0 0 0 0
            let sb i col start si tab sp in
                while i n <= do
                    i n < and-if a i + u8@ is? [32 | 9] end if
                        tab sp or not if col start! i si! end
                        a i + u8@ 9 == if 1 tab! else 1 sp+! end
                        a n i col g-width col+!
                        1 i+!
                    else
                        tab sp or if
                            tab all sp 1 > and or if
                                g_tabstop @ g_tabstop nt ! sb start col retab-run drop g_tabstop!
                            else
                                sb a si + i si - strbuf_append drop
                            end
                            0 tab! 0 sp!
                        end
                        i n < if
                            a n i g-next
                            let e in
                                a n i col g-width col+!
                                sb a i + e i - strbuf_append drop
                                e i!
                            end
                        else
                            1 i+!
                        end
                    end
                end
                sb strbuf_str a n streq not if
                    ctb l lstart n sb strbuf_str tb_replace
                end
                sb strbuf_free
            end
            a n str_free
        end
    end
end

# :[range]ret[ab][!] [N]: the white space with tabs in the lines (all
# without a range) made again for tabstop N, the text where it showed
# (spaces alone too with !; only spaces with expandtab); tabstop is N
# then.
[*] -> [*]
word ex-retab
    ex-arg trim
    let a n in
        g_tabstop @
        n if drop a n parse_int not over 1 < or over 32 > or if drop "tabstop: 1 to 32" say-err ret end end
    end
    range-or-all
    let nt l1 l2 in
        l2 1 + l1 - for j in j l1 + nt g_bang @ retab-line end
        g_tabstop nt !
        clamp-normal
    end
end command "ret" command "retab"
