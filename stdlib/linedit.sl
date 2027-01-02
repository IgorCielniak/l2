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
#     le_new let le in
#         begin
#             le "> " 2 le_read let line n in
#                 n 0 < if break end           # the end of the input
#                 ... use the line (it stays until the next le_read) ...
#             end
#         again
#         le le_free
#     end

import stdlib.sl
import termios.sl
import str.sl
import fs.sl
import lang/quot.sl
import lang/short_circuit.sl
import lang/is.sl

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
#   352 a signal's action (32 bytes)
const __LE_SIZE 384

# Room in the buffer for more bytes (and a 0 after them).
[*, buf:ptr | more:int] -> [*]
word __le_reserve
    let b more in
        b 8 + @ more + 1 + b 16 + @ > if
            b 8 + @ more + 1 + 2 * 64 max
            let cap in
                b @ if
                    b @ b 16 + @ cap realloc
                else
                    cap alloc
                end
                b swap !
                b 16 + cap !
            end
        end
    end
end

# The bytes added at the buffer's end.
[*, buf:ptr, addr:ptr | n:int] -> [*]
word __le_put
    let b a n in
        b n __le_reserve
        b @ b 8 + @ + a n memmove
        b 8 + dup @ n + !
        b @ b 8 + @ + 0 u8!
    end
end

[*, buf:ptr | byte:int] -> [*]
word __le_putc
    let b c in
        b 1 __le_reserve
        b @ b 8 + @ + c u8!
        b 8 + dup @ 1 + !
        b @ b 8 + @ + 0 u8!
    end
end

# A number (not negative) in decimal.
[*, buf:ptr | n:int] -> [*]
word __le_put_dec
    let b n in
        n 10 >= if b n 10 / __le_put_dec end
        b n 10 % '0' + __le_putc
    end
end

# The bytes put in at pos.
[*, buf:ptr, pos:int, addr:ptr | n:int] -> [*]
word __le_insert
    let b p a n in
        b n __le_reserve
        b @ p + n + b @ p + b 8 + @ p - memmove
        b @ p + a n memmove
        b 8 + dup @ n + !
        b @ b 8 + @ + 0 u8!
    end
end

# The bytes from `from` up to `to` taken out.
[*, buf:ptr, from:int | to:int] -> [*]
word __le_delete
    let b f t in
        t f > if
            b @ f + b @ t + b 8 + @ t - memmove
            b 8 + dup @ t f - - !
            b @ b 8 + @ + 0 u8!
        end
    end
end

[* | buf:ptr] -> [*]
word __le_clear
    dup 8 + 0 !
    dup @ if @ 0 u8! else drop end
end

[* | buf:ptr] -> [*, addr:ptr | n:int]
word __le_text
    dup @ swap 8 + @
end

# To stdout, all of it.
[*, addr:ptr | n:int] -> [*]
word __le_write
    let a n in
        while n 0 > do
            1 a n syscall.write
            dup -4 == if drop else
                dup 0 <= if drop ret end
                let w in w a+! n w - n! end
            end
        end
    end
end

# A byte of stdin (-1: none left).
[*] -> [* | byte:int]
word __le_getc
    0
    let c in
        begin
            0 &c 1 syscall.read
            dup 1 == if drop c 255 band ret end
            -4 != if -1 ret end
        again
    end
end

# Whether stdin has more to read at once (pasted text, mostly).
[*] -> [* | bool]
word __le_more?
    0
    let n in
        # (FIONREAD)
        0 0x541b &n syscall.ioctl drop
        n 0 >
    end
end

# A line editor (no history file, no completer).
[*] -> [* | own le:ptr]
word le_new
    __LE_SIZE alloc
    let le in
        le 152 + 0 isatty 1 isatty and !
        le
    end
end
must-use

# The buffer's memory freed.
[* | buf:ptr] -> [*]
word __le_release
    dup @ if dup @ swap 16 + @ free else drop end
end

# The editor and what it holds freed.
[* | own le:ptr] -> [*]
word le_free
    let le in
        le __le_release le 32 + __le_release le 56 + __le_release
        le 112 + __le_release le 160 + __le_release le 320 + __le_release
        le 88 + @ if le 88 + @ le 96 + @ str_free end
        le __LE_SIZE free
    end
end

# Whether the last line le_read gave was dropped with Ctrl-C (it is then
# empty).
[* | le:ptr] -> [* | bool]
word le_interrupted? 144 + @ end

# Whether stdin and stdout are a terminal (the line is edited in place).
[* | le:ptr] -> [* | bool]
word le_tty? 152 + @ end

[* | le:ptr] -> [* | n:int]
word le_history_count 80 + @ end

# The history's line i (0 the oldest).
[*, le:ptr | i:int] -> [*, addr:ptr in le | n:int]
word le_history_get
    let le i in
        le 56 + @ i 8 * + @
        le 32 + @ over +
        swap
        i 1 + le 80 + @ < if
            le 56 + @ i 1 + 8 * + @
        else
            le 40 + @
        end
        swap - 1 -
    end
end

# The line added to the history (an empty one, or one the same as the
# last, is not).
[*, le:ptr, addr:ptr | n:int] -> [*]
word le_history_add
    let le a n in
        n 0 <= if ret end
        le 80 + @ if
            le le 80 + @ 1 - le_history_get a n streq if ret end
        end
        le 56 + 8 __le_reserve
        le 56 + @ le 80 + @ 8 * + le 40 + @ !
        le 64 + dup @ 8 + !
        le 80 + dup @ 1 + !
        le 32 + a n __le_put
        le 32 + '\n' __le_putc
    end
end

# The history kept in the file: what it holds read now, le_history_save
# writing it.
[*, le:ptr, path:ptr | path_len:int] -> [*]
word le_history_file
    let le p pn in
        p pn str_copy
        let ca cn in
            le 88 + ca ! le 96 + cn !
        end
        p pn str_copy drop
        let z in
            z 0 0 syscall.open
            let fd in
                fd 0 >= if
                    0 0 0
                    let b n cap in
                        begin
                            n 4096 + cap > if
                                n 4096 + 2 *
                                let nc in
                                    b if b cap nc realloc else nc alloc end b!
                                    nc cap!
                                end
                            end
                            fd b n + 4096 syscall.read
                            dup 0 <= if drop break end
                            n+!
                        again
                        fd syscall.close drop
                        0
                        let s in
                            0
                            let i in
                                while i n < do
                                    b i + u8@ '\n' == if
                                        le b s + i s - le_history_add
                                        i 1 + s!
                                    end
                                    1 i+!
                                end
                                n s > if le b s + n s - le_history_add end
                            end
                        end
                        b if b cap free end
                    end
                end
            end
            z pn str_free
        end
    end
end

# The history's last 1000 lines written to its file (le_history_file; the
# directories to it are made).
[* | le:ptr] -> [*]
word le_history_save
    let le in
        le 88 + @ 0 == if ret end
        le 88 + @ le 96 + @
        let p pn in
            # (the directories: each prefix up to a slash)
            1
            let i in
                while i pn < do
                    p i + u8@ '/' == if
                        p i str_copy
                        let da dn in
                            da 493 syscall.mkdir drop
                            da dn str_free
                        end
                    end
                    1 i+!
                end
            end
            # (whole or not at all: a full disk keeps the old one; where a link leads to it is written)
            le 80 + @ 1000 - 0 max p pn realpath let from real:str err in
                from le 80 + @ < if le 56 + @ from 8 * + @ else le 40 + @ end let off in
                    err if p pn else real end le 32 + @ off + le 40 + @ off - file_write_atomic ignore
                end
                err not if real str_free end
            end
        end
    end
end

# Tab's candidates: the quotation fn is called
# with the word before the cursor and gives each candidate that starts with it
# to le_add_candidate.
[*, le:ptr | fn:(le:ptr prefix:str -> )] -> [*]
word le_set_completer
    swap 104 + swap !
end

# A completion (a copy is kept; the text that replaces the prefix, a
# trailing space included if one is wanted).
[*, le:ptr, addr:ptr | n:int] -> [*]
word le_add_candidate
    let le a n in
        le 112 + a n __le_put
        le 112 + '\n' __le_putc
        le 136 + dup @ 1 + !
    end
end

# Characters (UTF-8 lead bytes) in the text.
[*, addr:ptr | n:int] -> [* | columns:int]
word __le_width
    0
    let a n w in
        n for
            a n + r@ - u8@ 0xc0 band 0x80 != if 1 w+! end
        end
        w
    end
end

# The start of the character before pos.
[*, le:ptr | pos:int] -> [* | pos:int]
word __le_prev
    let le p in
        p 0 > if -1 p+! end
        while p 0 > and-if le @ p + u8@ 0xc0 band 0x80 == end do -1 p+! end
        p
    end
end

# The start of the character after pos.
[*, le:ptr | pos:int] -> [* | pos:int]
word __le_next
    let le p in
        p le 8 + @ < if 1 p+! end
        while p le 8 + @ < and-if le @ p + u8@ 0xc0 band 0x80 == end do 1 p+! end
        p
    end
end

# The line drawn again, the cursor at pos.
[*, le:ptr, prompt:ptr, prompt_len:int, width:int | pos:int] -> [*]
word __le_refresh
    let le pa pn pw pos in
        le 320 +
        let o in
            o __le_clear
            o '\r' __le_putc
            o pa pn __le_put
            o le @ le 8 + @ __le_put
            o "\e[K\r" __le_put
            pw le @ pos __le_width +
            let col in
                col 0 > if
                    o "\e[" __le_put o col __le_put_dec o 'C' __le_putc
                end
            end
            o __le_text __le_write
        end
    end
end

# The start of the word before pos (spaces before it skipped).
[*, le:ptr | pos:int] -> [* | pos:int]
word __le_word_start
    let le p in
        while p 0 > and-if le @ p + 1 - u8@ ' ' == end do -1 p+! end
        while p 0 > and-if le @ p + 1 - u8@ ' ' != end do -1 p+! end
        p
    end
end

# The line replaced by the text, the cursor at its end.
[*, le:ptr, addr:ptr | n:int] -> [*]
word __le_set
    let le a n in
        le __le_clear
        le a n __le_put
        le 24 + le 8 + @ !
    end
end

# Candidate i.
[*, le:ptr | i:int] -> [*, addr:ptr | n:int]
word __le_cand
    let le k in
        le 112 + @ 0
        let a off in
            k for
                while a off + u8@ '\n' != do 1 off+! end
                1 off+!
            end
            a off +
            0
            while over over + u8@ '\n' != do 1 + end
        end
    end
end

# Tab: the word before the cursor completed (see le_set_completer).
[* | le:ptr] -> [*]
word __le_complete
    let le in
        le 104 + @ 0 == if ret end
        le 24 + @
        while dup 0 > and-if le @ over + 1 - u8@ dup ' ' != swap '\t' != and end do 1 - end
        let start in
            le 112 + __le_clear le 136 + 0 !
            le @ start + le 24 + @ start - str_copy
            let pa pn in
                le pa pn le 104 + @ qcall
                le 136 + @ 0 == if
                    7
                    let bell in &bell 1 __le_write end
                else
                    # (what every candidate starts with)
                    le 0 __le_cand
                    let ca cn in
                        cn
                        let common in
                            le 136 + @ 1 - for
                                le le 136 + @ r@ - __le_cand
                                let oa on in
                                    0
                                    let k in
                                        while k common < and-if k on < and-if oa k + u8@ ca k + u8@ == end end do
                                            1 k+!
                                        end
                                        k common!
                                    end
                                end
                            end
                            common pn > if
                                le le 24 + @ ca pn + common pn - __le_insert
                                le 24 + dup @ common pn - + !
                            else
                                le __le_list
                            end
                        end
                    end
                end
                pa pn str_free
            end
        end
    end
end

# Without the spaces it ends with (a candidate as it is listed).
[*, addr:ptr | n:int] -> [*, addr:ptr | n:int]
word __le_unspace
    while dup 0 > and-if over over + 1 - u8@ ' ' == end do 1 - end
end

# The terminal's width (TIOCGWINSZ on stdout), 80 when it gives none.
[*] -> [* | cols:int]
word __le_cols
    80 8 alloc
    let width ws in
        1 0x5413 ws syscall.ioctl 0 == if
            ws 2 + u8@ ws 3 + u8@ 8 shl bor
            dup 0 > if width! else drop end
        end
        ws 8 free
        width
    end
end

# Starts the prompt on a line of its own when the output before it left
# the cursor after the start of a line (`1 puti` writes no newline): as
# many spaces as the terminal is wide end on the same line from its start
# (the cursor waits at its end) and wrap to the next line from anywhere
# after it; a carriage return then goes back to the start of the line they
# ended on.  Nothing is read from the terminal, so typed-ahead input is
# left alone.
[*] -> [*]
word __le_fresh_line
    __le_cols
    dup 1 + alloc
    let n buf in
        buf n 32 memset_bytes
        buf n + '\r' u8!
        buf n 1 + __le_write
        buf n 1 + free
    end
end

# The candidates listed in columns, below the line.
[* | le:ptr] -> [*]
word __le_list
    let le in
        __le_cols
        let width in
            0
            let w in
                le 136 + @ for
                    le r@ 1 - __le_cand __le_unspace __le_width w max w!
                end
                2 w+!
                width w / 1 max
                let cols in
                    le 320 +
                    let o in
                        o __le_clear
                        o "\r\n" __le_put
                        0
                        let i in
                            while i le 136 + @ < do
                                le i __le_cand __le_unspace
                                let ca cn in
                                    o ca cn __le_put
                                    i 1 + le 136 + @ == i 1 + cols % 0 == or if
                                        o "\r\n" __le_put
                                    else
                                        w ca cn __le_width - for o ' ' __le_putc end
                                    end
                                end
                                1 i+!
                            end
                        end
                        o __le_text __le_write
                    end
                end
            end
        end
    end
end

global __le_reading             # the editor that has the terminal in raw mode now (0: none)

# SIGHUP, SIGINT, SIGQUIT or SIGTERM ends the program while it reads: first the terminal gets its
# settings back.
[* | sig:int] -> [*]
word __le_ended
    let sig in
        0 0x5403 __le_reading @ 184 + syscall.ioctl drop
        sig 0 __le_action
        # (it is blocked here, and comes when it no longer is)
        syscall.getpid sig syscall.kill drop
        0 let none in 2 &none 0 8 syscall.rt_sigprocmask drop end
    end
end
callback void __le_ended(int sig)

# What the signal does from now on: the handler, or its default (0).
[*, sig:int | handler:any] -> [*]
word __le_action
    __le_reading @ 352 + let sig handler act in
        # (SA_RESTORER, which has to be there; the handler does not return.  All is blocked in it:
        # SIGTTOU would stop it)
        act handler ! act 8 + 0x4000000 ! act 16 + 0 ! act 24 + -1 !
        sig act 0 8 syscall.rt_sigaction drop
    end
end

# Those of the four signals whose handler is the first get the second: the program's own stay.
[*, was:any | now:any] -> [*]
word __le_actions
    let was now in
        15 3 2 1 4 for let sig in
            sig 0 __le_reading @ 352 + 8 syscall.rt_sigaction drop
            __le_reading @ 352 + @ was == if sig now __le_action end
        end end
    end
end

# The terminal in raw mode (its settings kept at 184).
[* | le:ptr] -> [*]
word __le_raw
    let le in
        0 0x5401 le 184 + syscall.ioctl drop
        le __le_reading!
        0 __le_ended.cb __le_actions
        le 248 + le 184 + 64 memmove
        le 248 +
        let t in
            t t u32@ 0x532 bnot band u32!
            t 12 + t 12 + u32@ 0x800b bnot band u32!
            t 22 + 0 u8!
            t 23 + 1 u8!
        end
        0 0x5403 le 248 + syscall.ioctl drop
    end
end

# The terminal's settings put back.
[* | le:ptr] -> [*]
word __le_cooked
    0 0x5403 rot 184 + syscall.ioctl drop
    __le_ended.cb 0 __le_actions
    0 __le_reading!
end

# A line read a byte at a time (n -1: none left).
[*, le:ptr, prompt:ptr | prompt_len:int] -> [*, addr:ptr | n:int]
word __le_read_plain
    let le pa pn in
        pa pn __le_write
        0
        let got_ in
            begin
                __le_getc
                dup 0 < if drop break end
                1 got_!
                dup '\n' == if drop break end
                le swap __le_putc
            again
            got_ not if le @ -1 ret end
        end
        while le 8 + @ 0 > and-if le @ le 8 + @ + 1 - u8@ '\r' == end do
            le 8 + dup @ 1 - !
        end
        le __le_text
    end
end

# The key an escape sequence names: 'A' 'B' 'C' 'D' (the arrows), 'H'
# 'F' (Home, End), 'X' (Delete), 'b' 'f' (Alt-B/F), 127 (Alt-Backspace);
# 0 another.
[* | le:ptr] -> [* | key:int]
word __le_escape
    drop
    __le_getc
    let c1 in
        c1 is? ['[' | 'O'] if
            __le_getc
            let c2 in
                c2 is? ['0'..'9'] if
                    c2 '0' -
                    let num in
                        __le_getc
                        let c3 in
                            while c3 is? ['0'..'9'] do
                                num 10 * c3 '0' - + num!
                                __le_getc c3!
                            end
                            while c3 is? [';' | '0'..'9'] do __le_getc c3! end
                            c3 '~' == if
                                num 3 == if 'X' ret end
                                num is? [1 | 7] if 'H' ret end
                                num is? [4 | 8] if 'F' ret end
                                0 ret
                            end
                            c3 ret
                        end
                    end
                end
                c2 ret
            end
        end
        c1 is? ['b' | 'f' | 127] if c1 ret end
        0
    end
end

# Up (step -1) or down (1) the history from line hi (the count: the line
# being written).
[*, le:ptr, hi:int | step:int] -> [* | hi:int]
word __le_history_move
    let le hi step in
        step 0 < hi 0 > and if
            hi le 80 + @ == if
                le 160 + __le_clear
                le 160 + le __le_text __le_put
            end
            -1 hi+!
            le le hi le_history_get __le_set
        end
        step 0 > hi le 80 + @ < and if
            1 hi+!
            hi le 80 + @ == if
                le le 160 + __le_text __le_set
            else
                le le hi le_history_get __le_set
            end
        end
        hi
    end
end

# A line, without its newline (n -1: the input ended).  width is how many
# columns the prompt takes (without its colour codes).  The text is the
# editor's until the next le_read.  A line read on a terminal is added to
# the history.
[*, le:ptr, prompt:ptr, prompt_len:int | width:int] -> [*, tmp addr:ptr | n:int]
word le_read
    let le pa pn pw in
        le 144 + 0 !
        le __le_clear
        le 24 + 0 !
        le 152 + @ not if le pa pn __le_read_plain ret end
        le __le_raw
        # (stale: letters put in that are not drawn yet, as more came with them)
        le 80 + @ 0 0
        let hi eof stale in
            __le_fresh_line
            le pa pn pw 0 __le_refresh
            begin
                __le_getc
                le 24 + @
                let c pos in
                    stale c 32 < c 127 == or and if
                        le pa pn pw pos __le_refresh
                        0 stale!
                    end
                    c 0 < if le 8 + @ 0 == eof! break end
                    c is? ['\r' | '\n'] if break end
                    0
                    let step in
                        c 3 == if
                            "^C" __le_write
                            le __le_clear 0 pos!
                            le 144 + 1 !
                            le 24 + 0 !
                            break
                        end
                        c 4 == if
                            le 8 + @ 0 == if 1 eof! break end
                            pos le 8 + @ < if le pos le pos __le_next __le_delete end
                        elif c is? [127 | 8] if
                            pos 0 > if
                                le pos __le_prev
                                let p in le p pos __le_delete p pos! end
                            end
                        elif c 1 == if 0 pos!
                        elif c 5 == if le 8 + @ pos!
                        elif c 2 == if le pos __le_prev pos!
                        elif c 6 == if le pos __le_next pos!
                        elif c 11 == if le 8 + pos ! le @ pos + 0 u8!
                        elif c 21 == if le 0 pos __le_delete 0 pos!
                        elif c 23 == if
                            le pos __le_word_start
                            let p in le p pos __le_delete p pos! end
                        elif c 12 == if "\e[H\e[2J" __le_write
                        elif c 16 == if -1 step!
                        elif c 14 == if 1 step!
                        elif c 9 == if
                            le 24 + pos !
                            le __le_complete
                            le 24 + @ pos!
                        elif c 27 == if
                            le __le_escape
                            let k in
                                k 'A' == if -1 step! end
                                k 'B' == if 1 step! end
                                k 'C' == if le pos __le_next pos! end
                                k 'D' == if le pos __le_prev pos! end
                                k 'H' == if 0 pos! end
                                k 'F' == if le 8 + @ pos! end
                                k 'X' == pos le 8 + @ < and if le pos le pos __le_next __le_delete end
                                k 127 == if
                                    le pos __le_word_start
                                    let p in le p pos __le_delete p pos! end
                                end
                                k 'b' == if
                                    while pos 0 > and-if le @ pos + 1 - u8@ ' ' == end do -1 pos+! end
                                    while pos 0 > and-if le @ pos + 1 - u8@ ' ' != end do -1 pos+! end
                                end
                                k 'f' == if
                                    while pos le 8 + @ < and-if le @ pos + u8@ ' ' == end do 1 pos+! end
                                    while pos le 8 + @ < and-if le @ pos + u8@ ' ' != end do 1 pos+! end
                                end
                            end
                        elif c 32 >= if
                            le pos &c 1 __le_insert
                            1 pos+!
                            __le_more? if
                                le 24 + pos !
                                1 stale!
                                continue
                            end
                            0 stale!
                        end
                        le 24 + pos !
                        step if
                            le hi step __le_history_move hi!
                        end
                        le pa pn pw le 24 + @ __le_refresh
                    end
                end
            again
            eof not if
                le 144 + @ not if le pa pn pw le 8 + @ __le_refresh end
                "\n" __le_write
            end
            le __le_cooked
            eof if le @ -1 ret end
            le le __le_text le_history_add
            le __le_text
        end
    end
end
