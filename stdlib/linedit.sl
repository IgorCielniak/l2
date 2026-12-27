# linedit.sl: reading lines from a terminal, edited in place
#
# le_read prints a prompt and reads a line.  On a terminal the line is
# edited in place: the arrows, Home and End, Ctrl-A/E (start, end), Ctrl-B/F
# (a character back, forward), Alt-B/F (a word), Ctrl-K/U (delete to the
# end, to the start), Ctrl-W and Alt-Backspace (the word before the
# cursor), Ctrl-D (the character under the cursor; at an empty line the end
# of the input), Ctrl-L (clear the screen) and Ctrl-C (drop the line).
# Up/Down and Ctrl-P/N go through the history, which le_history_file reads
# from a file and le_history_save writes back (its last 1000 lines).  Tab
# completes the word before the cursor from what the completer gives (see
# le_set_completer): one candidate is put in, several put in what they
# start with, and are listed when that is all there is.
#
# Not on a terminal, le_read prints the prompt and reads up to a newline, a
# byte at a time: what comes after it stays unread (for a process the
# program starts, or one it becomes).
#
#     le_new
#     with le in
#         begin
#             le @ "> " 2 le_read
#             dup 0 < if 2drop break end
#             ... use the line (it stays until the next le_read) ...
#         again
#     end

import stdlib.sl
import termios.sl
import str.sl
import quot.sl

# An editor: (each buffer an address, a length and a capacity)
#   0   the line                24  the cursor (a byte offset)
#   32  the history's lines (each ended with a newline)
#   56  their offsets (8 bytes each), 80 how many
#   88  the history file's path (address, length)
#   104 the completer (0: none)
#   112 the candidates (each ended with a newline), 136 how many
#   144 the last line was ended by Ctrl-C, 152 stdin and stdout are a
#   terminal
#   160 the line being written while the history is browsed
#   184 the terminal's settings, 248 the raw ones
#   320 the output being drawn
const __LE_SIZE 352

#__le_reserve [*, buf:ptr | more:int] -> [*]
# Room in the buffer for more bytes (and a 0 after them).
word __le_reserve
    with b more in
        b @ 8 + @ more @ + 1 + b @ 16 + @ > if
            b @ 8 + @ more @ + 1 + 2 * 64 max
            with cap in
                b @ @ if
                    b @ @ b @ 16 + @ cap @ realloc
                else
                    cap @ alloc
                end
                b @ swap !
                b @ 16 + cap @ !
            end
        end
    end
end

#__le_put [*, buf:ptr, addr:ptr | n:int] -> [*]
# The bytes added at the buffer's end.
word __le_put
    with b a n in
        b @ n @ __le_reserve
        b @ @ b @ 8 + @ + a @ n @ memmove
        b @ 8 + dup @ n @ + !
        b @ @ b @ 8 + @ + 0 u8!
    end
end

#__le_putc [*, buf:ptr | byte:byte] -> [*]
word __le_putc
    with b c in
        b @ 1 __le_reserve
        b @ @ b @ 8 + @ + c @ u8!
        b @ 8 + dup @ 1 + !
        b @ @ b @ 8 + @ + 0 u8!
    end
end

#__le_put_dec [*, buf:ptr | n:int] -> [*]
# A number (not negative) in decimal.
word __le_put_dec
    with b n in
        n @ 10 >= if b @ n @ 10 / __le_put_dec end
        b @ n @ 10 % '0' + __le_putc
    end
end

#__le_insert [*, buf:ptr, pos:int, addr:ptr | n:int] -> [*]
# The bytes put in at pos.
word __le_insert
    with b p a n in
        b @ n @ __le_reserve
        b @ @ p @ + n @ + b @ @ p @ + b @ 8 + @ p @ - memmove
        b @ @ p @ + a @ n @ memmove
        b @ 8 + dup @ n @ + !
        b @ @ b @ 8 + @ + 0 u8!
    end
end

#__le_delete [*, buf:ptr, from:int | to:int] -> [*]
# The bytes from `from` up to `to` taken out.
word __le_delete
    with b f t in
        t @ f @ > if
            b @ @ f @ + b @ @ t @ + b @ 8 + @ t @ - memmove
            b @ 8 + dup @ t @ f @ - - !
            b @ @ b @ 8 + @ + 0 u8!
        end
    end
end

#__le_clear [* | buf:ptr] -> [*]
word __le_clear
    dup 8 + 0 !
    dup @ if @ 0 u8! else drop end
end

#__le_text [* | buf:ptr] -> [*, addr:ptr | n:int]
word __le_text
    dup @ swap 8 + @
end

#__le_write [*, addr:ptr | n:int] -> [*]
# To stdout, all of it.
word __le_write
    with a n in
        while n @ 0 > do
            1 a @ n @ syscall.write
            dup -4 == if drop else
                dup 0 <= if drop ret end
                with w in a a @ w @ + ! n n @ w @ - ! end
            end
        end
    end
end

#__le_getc [*] -> [* | byte:byte]
# A byte of stdin (-1: none left).
word __le_getc
    0
    with c in
        begin
            0 c 1 syscall.read
            dup 1 == if drop c @ 255 band ret end
            -4 != if -1 ret end
        again
    end
end

#le_new [*] -> [* | own le:ptr]
# A line editor (no history file, no completer).
word le_new
    __LE_SIZE alloc
    with le in
        le @ 152 + 0 isatty 1 isatty and !
        le @
    end
end
must-use

#__le_release [* | buf:ptr] -> [*]
# The buffer's memory freed.
word __le_release
    dup @ if dup @ swap 16 + @ free else drop end
end

#le_free [* | le:ptr] -> [*]
# The editor and what it holds freed.
word le_free
    with le in
        le @ __le_release le @ 32 + __le_release le @ 56 + __le_release
        le @ 112 + __le_release le @ 160 + __le_release le @ 320 + __le_release
        le @ 88 + @ if le @ 88 + @ le @ 96 + @ str_free end
        le @ __LE_SIZE free
    end
end

#le_interrupted? [* | le:ptr] -> [* | flag:flag]
# Whether the last line le_read gave was dropped with Ctrl-C (it is then
# empty).
word le_interrupted? 144 + @ end

#le_tty? [* | le:ptr] -> [* | flag:flag]
# Whether stdin and stdout are a terminal (the line is edited in place).
word le_tty? 152 + @ end

#le_history_count [* | le:ptr] -> [* | n:int]
word le_history_count 80 + @ end

#le_history_get [*, le:ptr | i:int] -> [*, addr:ptr | n:int]
# The history's line i (0 the oldest).
word le_history_get
    with le i in
        le @ 56 + @ i @ 8 * + @
        le @ 32 + @ over +
        swap
        i @ 1 + le @ 80 + @ < if
            le @ 56 + @ i @ 1 + 8 * + @
        else
            le @ 40 + @
        end
        swap - 1 -
    end
end

#le_history_add [*, le:ptr, addr:ptr | n:int] -> [*]
# The line added to the history (an empty one, or one the same as the
# last, is not).
word le_history_add
    with le a n in
        n @ 0 <= if ret end
        le @ 80 + @ if
            le @ le @ 80 + @ 1 - le_history_get a @ n @ streq if ret end
        end
        le @ 56 + 8 __le_reserve
        le @ 56 + @ le @ 80 + @ 8 * + le @ 40 + @ !
        le @ 64 + dup @ 8 + !
        le @ 80 + dup @ 1 + !
        le @ 32 + a @ n @ __le_put
        le @ 32 + '\n' __le_putc
    end
end

#le_history_file [*, le:ptr, path:ptr | path_len:int] -> [*]
# The history kept in the file: what it holds read now, le_history_save
# writing it.
word le_history_file
    with le p pn in
        p @ pn @ str_copy
        with ca cn in
            le @ 88 + ca @ ! le @ 96 + cn @ !
        end
        p @ pn @ str_copy drop
        with z in
            z @ 0 0 syscall.open
            with fd in
                fd @ 0 >= if
                    0 0 0
                    with b n cap in
                        begin
                            n @ 4096 + cap @ > if
                                n @ 4096 + 2 *
                                with nc in
                                    b @ if b @ cap @ nc @ realloc else nc @ alloc end b swap !
                                    cap nc @ !
                                end
                            end
                            fd @ b @ n @ + 4096 syscall.read
                            dup 0 <= if drop break end
                            n swap n @ + !
                        again
                        fd @ syscall.close drop
                        0
                        with s in
                            0
                            with i in
                                while i @ n @ < do
                                    b @ i @ + u8@ '\n' == if
                                        le @ b @ s @ + i @ s @ - le_history_add
                                        s i @ 1 + !
                                    end
                                    i i @ 1 + !
                                end
                                n @ s @ > if le @ b @ s @ + n @ s @ - le_history_add end
                            end
                        end
                        b @ if b @ cap @ free end
                    end
                end
            end
            z @ pn @ str_free
        end
    end
end

#le_history_save [* | le:ptr] -> [*]
# The history's last 1000 lines written to its file (le_history_file; the
# directories to it are made).
word le_history_save
    with le in
        le @ 88 + @ 0 == if ret end
        le @ 88 + @ le @ 96 + @
        with p pn in
            # (the directories: each prefix up to a slash)
            1
            with i in
                while i @ pn @ < do
                    p @ i @ + u8@ '/' == if
                        p @ i @ str_copy
                        with da dn in
                            da @ 493 syscall.mkdir drop
                            da @ dn @ str_free
                        end
                    end
                    i i @ 1 + !
                end
            end
            p @ 577 420 syscall.open
            with fd in
                fd @ 0 < if ret end
                le @ 80 + @ 1000 - 0 max
                with from in
                    from @ le @ 80 + @ < if
                        le @ 56 + @ from @ 8 * + @
                        with off in
                            fd @ le @ 32 + @ off @ + le @ 40 + @ off @ - syscall.write drop
                        end
                    end
                end
                fd @ syscall.close drop
            end
        end
    end
end

#le_set_completer [*, le:ptr | fn:Quot] -> [*]
# Tab's candidates: the quotation fn [*, le:ptr, prefix:str] -> [*] is called
# with the word before the cursor and gives each candidate that starts with it
# to le_add_candidate.
word le_set_completer
    swap 104 + swap !
end

#le_add_candidate [*, le:ptr, addr:ptr | n:int] -> [*]
# A completion (a copy is kept; the text that replaces the prefix, a
# trailing space included if one is wanted).
word le_add_candidate
    with le a n in
        le @ 112 + a @ n @ __le_put
        le @ 112 + '\n' __le_putc
        le @ 136 + dup @ 1 + !
    end
end

#__le_width [*, addr:ptr | n:int] -> [* | columns:int]
# Characters (UTF-8 lead bytes) in the text.
word __le_width
    0
    with a n w in
        n @ for
            a @ n @ + r@ - u8@ 0xc0 band 0x80 != if w w @ 1 + ! end
        end
        w @
    end
end

#__le_prev [*, le:ptr | pos:int] -> [* | pos:int]
# The start of the character before pos.
word __le_prev
    with le p in
        p @ 0 > if p p @ 1 - ! end
        while p @ 0 > if le @ @ p @ + u8@ 0xc0 band 0x80 == else 0 end do p p @ 1 - ! end
        p @
    end
end

#__le_next [*, le:ptr | pos:int] -> [* | pos:int]
# The start of the character after pos.
word __le_next
    with le p in
        p @ le @ 8 + @ < if p p @ 1 + ! end
        while p @ le @ 8 + @ < if le @ @ p @ + u8@ 0xc0 band 0x80 == else 0 end do p p @ 1 + ! end
        p @
    end
end

#__le_refresh [*, le:ptr, prompt:ptr, prompt_len:int, width:int | pos:int] -> [*]
# The line drawn again, the cursor at pos.
word __le_refresh
    with le pa pn pw pos in
        le @ 320 +
        with o in
            o @ __le_clear
            o @ '\r' __le_putc
            o @ pa @ pn @ __le_put
            o @ le @ @ le @ 8 + @ __le_put
            o @ "\e[K\r" __le_put
            pw @ le @ @ pos @ __le_width +
            with col in
                col @ 0 > if
                    o @ "\e[" __le_put o @ col @ __le_put_dec o @ 'C' __le_putc
                end
            end
            o @ __le_text __le_write
        end
    end
end

#__le_word_start [*, le:ptr | pos:int] -> [* | pos:int]
# The start of the word before pos (spaces before it skipped).
word __le_word_start
    with le p in
        while p @ 0 > if le @ @ p @ + 1 - u8@ ' ' == else 0 end do p p @ 1 - ! end
        while p @ 0 > if le @ @ p @ + 1 - u8@ ' ' != else 0 end do p p @ 1 - ! end
        p @
    end
end

#__le_set [*, le:ptr, addr:ptr | n:int] -> [*]
# The line replaced by the text, the cursor at its end.
word __le_set
    with le a n in
        le @ __le_clear
        le @ a @ n @ __le_put
        le @ 24 + le @ 8 + @ !
    end
end

#__le_cand [*, le:ptr | i:int] -> [*, addr:ptr | n:int]
# Candidate i.
word __le_cand
    with le k in
        le @ 112 + @ 0
        with a off in
            k @ for
                while a @ off @ + u8@ '\n' != do off off @ 1 + ! end
                off off @ 1 + !
            end
            a @ off @ +
            0
            while over over + u8@ '\n' != do 1 + end
        end
    end
end

#__le_complete [* | le:ptr] -> [*]
# Tab: the word before the cursor completed (see le_set_completer).
word __le_complete
    with le in
        le @ 104 + @ 0 == if ret end
        le @ 24 + @
        while dup 0 > if le @ @ over + 1 - u8@ dup ' ' != swap '\t' != and else 0 end do 1 - end
        with start in
            le @ 112 + __le_clear le @ 136 + 0 !
            le @ @ start @ + le @ 24 + @ start @ - str_copy
            with pa pn in
                le @ pa @ pn @ le @ 104 + @ qcall
                le @ 136 + @ 0 == if
                    7
                    with bell in bell 1 __le_write end
                else
                    # (what every candidate starts with)
                    le @ 0 __le_cand
                    with ca cn in
                        cn @
                        with common in
                            le @ 136 + @ 1 - for
                                le @ le @ 136 + @ r@ - __le_cand
                                with oa on in
                                    0
                                    with k in
                                        while k @ common @ < if k @ on @ < if oa @ k @ + u8@ ca @ k @ + u8@ == else 0 end else 0 end do
                                            k k @ 1 + !
                                        end
                                        common k @ !
                                    end
                                end
                            end
                            common @ pn @ > if
                                le @ le @ 24 + @ ca @ pn @ + common @ pn @ - __le_insert
                                le @ 24 + dup @ common @ pn @ - + !
                            else
                                le @ __le_list
                            end
                        end
                    end
                end
                pa @ pn @ str_free
            end
        end
    end
end

#__le_unspace [*, addr:ptr | n:int] -> [*, addr:ptr | n:int]
# Without the spaces it ends with (a candidate as it is listed).
word __le_unspace
    while dup 0 > if over over + 1 - u8@ ' ' == else 0 end do 1 - end
end

#__le_cols [*] -> [* | cols:int]
# The terminal's width (TIOCGWINSZ on stdout), 80 when it gives none.
word __le_cols
    80 8 alloc
    with width ws in
        1 0x5413 ws @ syscall.ioctl 0 == if
            ws @ 2 + u8@ ws @ 3 + u8@ 8 shl bor
            dup 0 > if width swap ! else drop end
        end
        ws @ 8 free
        width @
    end
end

#__le_fresh_line [*] -> [*]
# Starts the prompt on a line of its own when the output before it left
# the cursor after the start of a line (`1 puti` writes no newline): as
# many spaces as the terminal is wide end on the same line from its start
# (the cursor waits at its end) and wrap to the next line from anywhere
# after it; a carriage return then goes back to the start of the line they
# ended on.  Nothing is read from the terminal, so typed-ahead input is
# left alone.
word __le_fresh_line
    __le_cols
    dup 1 + alloc
    with n buf in
        buf @ n @ 32 memset_bytes
        buf @ n @ + '\r' u8!
        buf @ n @ 1 + __le_write
        buf @ n @ 1 + free
    end
end

#__le_list [* | le:ptr] -> [*]
# The candidates listed in columns, below the line.
word __le_list
    with le in
        __le_cols
        with width in
            0
            with w in
                le @ 136 + @ for
                    le @ r@ 1 - __le_cand __le_unspace __le_width w @ max w swap !
                end
                w w @ 2 + !
                width @ w @ / 1 max
                with cols in
                    le @ 320 +
                    with o in
                        o @ __le_clear
                        o @ "\r\n" __le_put
                        0
                        with i in
                            while i @ le @ 136 + @ < do
                                le @ i @ __le_cand __le_unspace
                                with ca cn in
                                    o @ ca @ cn @ __le_put
                                    i @ 1 + le @ 136 + @ == i @ 1 + cols @ % 0 == or if
                                        o @ "\r\n" __le_put
                                    else
                                        w @ ca @ cn @ __le_width - for o @ ' ' __le_putc end
                                    end
                                end
                                i i @ 1 + !
                            end
                        end
                        o @ __le_text __le_write
                    end
                end
            end
        end
    end
end

#__le_raw [* | le:ptr] -> [*]
# The terminal in raw mode (its settings kept at 184).
word __le_raw
    with le in
        0 0x5401 le @ 184 + syscall.ioctl drop
        le @ 248 + le @ 184 + 64 memmove
        le @ 248 +
        with t in
            t @ t @ u32@ 0x532 bnot band u32!
            t @ 12 + t @ 12 + u32@ 0x800b bnot band u32!
            t @ 22 + 0 u8!
            t @ 23 + 1 u8!
        end
        0 0x5403 le @ 248 + syscall.ioctl drop
    end
end

#__le_cooked [* | le:ptr] -> [*]
# The terminal's settings put back.
word __le_cooked
    0 0x5403 rot 184 + syscall.ioctl drop
end

#__le_read_plain [*, le:ptr, prompt:ptr | prompt_len:int] -> [*, addr:ptr | n:int]
# A line read a byte at a time (n -1: none left).
word __le_read_plain
    with le pa pn in
        pa @ pn @ __le_write
        0
        with got in
            begin
                __le_getc
                dup 0 < if drop break end
                got 1 !
                dup '\n' == if drop break end
                le @ swap __le_putc
            again
            got @ not if le @ @ -1 ret end
        end
        while le @ 8 + @ 0 > if le @ @ le @ 8 + @ + 1 - u8@ '\r' == else 0 end do
            le @ 8 + dup @ 1 - !
        end
        le @ __le_text
    end
end

#__le_escape [* | le:ptr] -> [* | key:int]
# The key an escape sequence names: 'A' 'B' 'C' 'D' (the arrows), 'H'
# 'F' (Home, End), 'X' (Delete), 'b' 'f' (Alt-B/F), 127 (Alt-Backspace);
# 0 another.
word __le_escape
    drop
    __le_getc
    with c1 in
        c1 @ '[' == c1 @ 'O' == or if
            __le_getc
            with c2 in
                c2 @ '0' >= c2 @ '9' <= and if
                    c2 @ '0' -
                    with num in
                        __le_getc
                        with c3 in
                            while c3 @ '0' >= c3 @ '9' <= and do
                                num num @ 10 * c3 @ '0' - + !
                                c3 __le_getc !
                            end
                            while c3 @ ';' == c3 @ '0' >= c3 @ '9' <= and or do c3 __le_getc ! end
                            c3 @ '~' == if
                                num @ 3 == if 'X' ret end
                                num @ 1 == num @ 7 == or if 'H' ret end
                                num @ 4 == num @ 8 == or if 'F' ret end
                                0 ret
                            end
                            c3 @ ret
                        end
                    end
                end
                c2 @ ret
            end
        end
        c1 @ 'b' == c1 @ 'f' == or c1 @ 127 == or if c1 @ ret end
        0
    end
end

#__le_history_move [*, le:ptr, hi:int | step:int] -> [* | hi:int]
# Up (step -1) or down (1) the history from line hi (the count: the line
# being written).
word __le_history_move
    with le hi step in
        step @ 0 < hi @ 0 > and if
            hi @ le @ 80 + @ == if
                le @ 160 + __le_clear
                le @ 160 + le @ __le_text __le_put
            end
            hi hi @ 1 - !
            le @ le @ hi @ le_history_get __le_set
        end
        step @ 0 > hi @ le @ 80 + @ < and if
            hi hi @ 1 + !
            hi @ le @ 80 + @ == if
                le @ le @ 160 + __le_text __le_set
            else
                le @ le @ hi @ le_history_get __le_set
            end
        end
        hi @
    end
end

#le_read [*, le:ptr, prompt:ptr, prompt_len:int | width:int] -> [*, tmp addr:ptr | n:int]
# A line, without its newline (n -1: the input ended).  width is how many
# columns the prompt takes (without its colour codes).  The text is the
# editor's until the next le_read.  A line read on a terminal is added to
# the history.
word le_read
    with le pa pn pw in
        le @ 144 + 0 !
        le @ __le_clear
        le @ 24 + 0 !
        le @ 152 + @ not if le @ pa @ pn @ __le_read_plain ret end
        le @ __le_raw
        le @ 80 + @ 0
        with hi eof in
            __le_fresh_line
            le @ pa @ pn @ pw @ 0 __le_refresh
            begin
                __le_getc
                le @ 24 + @
                with c pos in
                    c @ 0 < if eof le @ 8 + @ 0 == ! break end
                    c @ '\r' == c @ '\n' == or if break end
                    0
                    with step in
                        c @ 3 == if
                            "^C" __le_write
                            le @ __le_clear pos 0 !
                            le @ 144 + 1 !
                            le @ 24 + 0 !
                            break
                        end
                        c @ 4 == if
                            le @ 8 + @ 0 == if eof 1 ! break end
                            pos @ le @ 8 + @ < if le @ pos @ le @ pos @ __le_next __le_delete end
                        elif c @ 127 == c @ 8 == or if
                            pos @ 0 > if
                                le @ pos @ __le_prev
                                with p in le @ p @ pos @ __le_delete pos p @ ! end
                            end
                        elif c @ 1 == if pos 0 !
                        elif c @ 5 == if pos le @ 8 + @ !
                        elif c @ 2 == if pos le @ pos @ __le_prev !
                        elif c @ 6 == if pos le @ pos @ __le_next !
                        elif c @ 11 == if le @ 8 + pos @ ! le @ @ pos @ + 0 u8!
                        elif c @ 21 == if le @ 0 pos @ __le_delete pos 0 !
                        elif c @ 23 == if
                            le @ pos @ __le_word_start
                            with p in le @ p @ pos @ __le_delete pos p @ ! end
                        elif c @ 12 == if "\e[H\e[2J" __le_write
                        elif c @ 16 == if step -1 !
                        elif c @ 14 == if step 1 !
                        elif c @ 9 == if
                            le @ 24 + pos @ !
                            le @ __le_complete
                            pos le @ 24 + @ !
                        elif c @ 27 == if
                            le @ __le_escape
                            with k in
                                k @ 'A' == if step -1 ! end
                                k @ 'B' == if step 1 ! end
                                k @ 'C' == if pos le @ pos @ __le_next ! end
                                k @ 'D' == if pos le @ pos @ __le_prev ! end
                                k @ 'H' == if pos 0 ! end
                                k @ 'F' == if pos le @ 8 + @ ! end
                                k @ 'X' == pos @ le @ 8 + @ < and if le @ pos @ le @ pos @ __le_next __le_delete end
                                k @ 127 == if
                                    le @ pos @ __le_word_start
                                    with p in le @ p @ pos @ __le_delete pos p @ ! end
                                end
                                k @ 'b' == if
                                    while pos @ 0 > if le @ @ pos @ + 1 - u8@ ' ' == else 0 end do pos pos @ 1 - ! end
                                    while pos @ 0 > if le @ @ pos @ + 1 - u8@ ' ' != else 0 end do pos pos @ 1 - ! end
                                end
                                k @ 'f' == if
                                    while pos @ le @ 8 + @ < if le @ @ pos @ + u8@ ' ' == else 0 end do pos pos @ 1 + ! end
                                    while pos @ le @ 8 + @ < if le @ @ pos @ + u8@ ' ' != else 0 end do pos pos @ 1 + ! end
                                end
                            end
                        elif c @ 32 >= if
                            le @ pos @ c 1 __le_insert
                            pos pos @ 1 + !
                        end
                        le @ 24 + pos @ !
                        step @ if
                            hi le @ hi @ step @ __le_history_move !
                        end
                        le @ pa @ pn @ pw @ le @ 24 + @ __le_refresh
                    end
                end
            again
            eof @ not if
                le @ 144 + @ not if le @ pa @ pn @ pw @ le @ 8 + @ __le_refresh end
                "\n" __le_write
            end
            le @ __le_cooked
            eof @ if le @ @ -1 ret end
            le @ le @ __le_text le_history_add
            le @ __le_text
        end
    end
end
