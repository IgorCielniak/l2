# tui/tui - full-screen terminal programs: raw keyboard and mouse input, a
# screen of styled cells drawn with as little output as it takes, and
# widgets (a list with a selection, a scrolling text view that wraps, a
# one-line text input, tabs, bars of key hints, boxes, popups, a
# completion menu)
#
#   import tui/tui.sl
#
#   tui_init not if "not a terminal" die end  # raw mode, alternate screen
#   tui_term_size tui_screen_new              # scr: a screen that size
#   begin
#       dup tui_clear
#       dup 0 0 "hello" TUI_BOLD tui_put drop
#       dup tui_render                        # what changed goes out
#       -1 tui_read_key                       # wait for a key
#       dup TUI_KEY_RESIZE == if drop dup tui_term_size tui_screen_resize continue end
#       113 == if break end                   # q
#   again
#   tui_screen_free tui_end                   # the terminal as it was
#
# Keys.  tui_read_key gives one key: a Unicode code point for a printable
# character (UTF-8 is decoded), a control key as its byte (TUI_KEY_TAB 9,
# TUI_KEY_ENTER 13, TUI_KEY_ESC 27, TUI_KEY_BACKSPACE 127, Ctrl-A 1 ..
# Ctrl-Z 26; `char tui_ctrl` gives them), or one of the TUI_KEY_ constants
# above U+10FFFF for the others (arrows, Home, End, PgUp, PgDn, Insert,
# Delete, Shift-Tab, F1-F12, the mouse, a resize).  Alt adds
# TUI_MOD_ALT, and Shift and Ctrl with a special key add TUI_MOD_SHIFT and
# TUI_MOD_CTRL (tui_key_base strips them).  tui_key_decode decodes a key
# from bytes, without a terminal (tui_feed and tui_next_key queue bytes and
# decode them, for programs run without one and for tests).
#
# More input, each asked for with its word: tui_mouse (presses of each
# button, releases, drags and the wheel, where tui_mouse_row,
# tui_mouse_col and tui_mouse_button tell), tui_paste (pasted text between
# TUI_KEY_PASTE_START and TUI_KEY_PASTE_END), tui_focus (TUI_KEY_FOCUS_IN,
# TUI_KEY_FOCUS_OUT) and tui_kitty_keys (the kitty keyboard protocol:
# Ctrl-I apart from Tab, Esc from Alt).  stdlib/tui/events.sl gives the keys
# from an evloop.sl loop instead of tui_read_key.
#
# The screen.  A screen is a grid of cells, each a code point and an
# attribute: TUI_BOLD, TUI_DIM, TUI_ITALIC, TUI_UNDERLINE, TUI_UNDERCURL,
# TUI_UNDERLINE2, TUI_STRIKE, TUI_REVERSE (or-ed together, bor) and a
# foreground and background colour (tui_fg, tui_bg: TUI_BLACK ..
# TUI_WHITE, TUI_BRIGHT added for the bright ones, 16-255 for the
# 256-colour palette, tui_rgb for 24-bit ones).  The words that draw
# (tui_put, tui_fill, tui_box, the widgets) change the cells; tui_render
# writes the cells that changed since the last render to the terminal,
# and the cursor (tui_cursor places and shows it, tui_cursor_shape makes
# it a block, a bar or an underline).  Widths are unicode.sl's: wide
# characters (CJK, emoji) take two cells.  A cell holds a whole extended
# grapheme cluster (unicode.sl's grapheme_*): a base character with its
# combining marks, a ZWJ emoji sequence, a flag, a variation selector;
# its width is the cluster's (grapheme_width), and the line editor and
# the wrapping move by cluster.
# Rows and columns count from 0.  Colour is left out when NO_COLOR is set
# or TERM is dumb.  tui_text gives a screen as plain text (tests, a
# program run without a terminal).  tui_split, tui_percent, tui_hline and
# tui_vline divide the screen; tui_title names the window, tui_clipboard
# copies text to the system's clipboard.
#
# Widgets keep their state in a block of their own (tui_list_new,
# tui_view_new, tui_input_new; free them with the _free word), take the
# keys they know with their _key word, and draw into a screen's rectangle
# with their _draw word.  stdlib/tui/table.sl has one more, a table with
# columns that sorts and filters.
#
# tui_init installs handlers for SIGWINCH (the next tui_read_key gives
# TUI_KEY_RESIZE) and for SIGTERM, SIGHUP, SIGINT and SIGQUIT, which
# restore the terminal and end the program (128 + the signal), and for the
# faults (SIGSEGV, SIGBUS, SIGFPE, SIGILL), which restore it (on an
# alternate signal stack, so also after a native stack overflow), run the
# tui_on_crash word, and then end the program with the signal as they
# would without a handler.  Raw mode
# turns off the keys' signals: Ctrl-C reads as 3 and Ctrl-Z as 26
# (tui_suspend stops the program as Ctrl-Z would).  A SIGTSTP from outside
# gives the terminal back while the program is stopped too; when it goes on,
# TUI_KEY_RESIZE comes.

import ../stdlib.sl
import ../str.sl
import ../strbuf.sl
import ../dyn_arr.sl
import ../lang/gvars.sl
import ../process.sl
import ../fault.sl
import ../termios.sl
import ../term.sl
import ../encoding.sl
import ../unicode.sl
import ../lang/short_circuit.sl
import ../lang/is.sl
import ./cells.sl

# ---------------------------------------------------------------------------
#  Keys
# ---------------------------------------------------------------------------

const TUI_KEY_EOF -1            # stdin ended
const TUI_KEY_NONE 0            # no key: a timeout, or input that is not a key
const TUI_KEY_TAB 9
const TUI_KEY_ENTER 13          # (Enter, Ctrl-M, and Ctrl-J)
const TUI_KEY_ESC 27
const TUI_KEY_BACKSPACE 127     # (Backspace, and Ctrl-H)
const TUI_KEY_UP 1114113        # 0x110001
const TUI_KEY_DOWN 1114114
const TUI_KEY_LEFT 1114115
const TUI_KEY_RIGHT 1114116
const TUI_KEY_HOME 1114117
const TUI_KEY_END 1114118
const TUI_KEY_PGUP 1114119
const TUI_KEY_PGDN 1114120
const TUI_KEY_INSERT 1114121
const TUI_KEY_DELETE 1114122
const TUI_KEY_BACKTAB 1114123   # Shift-Tab
const TUI_KEY_F1 1114129        # F1 .. F12 follow one another
const TUI_KEY_F2 1114130
const TUI_KEY_F3 1114131
const TUI_KEY_F4 1114132
const TUI_KEY_F5 1114133
const TUI_KEY_F6 1114134
const TUI_KEY_F7 1114135
const TUI_KEY_F8 1114136
const TUI_KEY_F9 1114137
const TUI_KEY_F10 1114138
const TUI_KEY_F11 1114139
const TUI_KEY_F12 1114140
const TUI_KEY_RESIZE 1114144    # the terminal changed size
const TUI_KEY_CLICK 1114145     # a left mouse click (tui_mouse_row, tui_mouse_col)
const TUI_KEY_WHEEL_UP 1114146
const TUI_KEY_WHEEL_DOWN 1114147
const TUI_KEY_RCLICK 1114148    # a right click, a middle click
const TUI_KEY_MCLICK 1114149
const TUI_KEY_RELEASE 1114150   # a mouse button let go (tui_mouse_button: which)
const TUI_KEY_DRAG 1114151      # the mouse moved with a button down
const TUI_KEY_PASTE_START 1114152   # bracketed paste (tui_paste): the keys between
const TUI_KEY_PASTE_END 1114153     # the two were pasted, not typed
const TUI_KEY_FOCUS_IN 1114154  # the terminal got or lost the focus (tui_focus)
const TUI_KEY_FOCUS_OUT 1114155

const TUI_MOD_SHIFT 16777216    # 0x1000000
const TUI_MOD_ALT 33554432      # 0x2000000
const TUI_MOD_CTRL 67108864     # 0x4000000

global __tui_mrow               # the last mouse event's row and column
global __tui_mcol
global __tui_mbutton            # and its button: 0 left, 1 middle, 2 right

# The key Ctrl and the letter give (97 tui_ctrl, Ctrl-A, is 1); upper case
# letters give the same.
[* | char:int] -> [* | key:int]
word tui_ctrl 31 band end

# The key without its modifiers (TUI_MOD_SHIFT, TUI_MOD_ALT, TUI_MOD_CTRL).
[* | key:int] -> [* | key:int]
word tui_key_base 16777215 band end

# The row of the last TUI_KEY_CLICK (from 0).
[*] -> [* | row:int]
word tui_mouse_row __tui_mrow @ end

# The column of the last TUI_KEY_CLICK (from 0).
[*] -> [* | col:int]
word tui_mouse_col __tui_mcol @ end

# The button of the last mouse event: 0 left, 1 middle, 2 right.
[*] -> [* | button:any]
word tui_mouse_button __tui_mbutton @ end

# The modifier bits of a CSI parameter (2 Shift, 3 Alt, 5 Ctrl, sums of
# them less one).
[* | param:int] -> [* | mods:int]
word __tui_mods
    1 - dup 0 <= if drop 0 ret end
    0
    over 1 band if TUI_MOD_SHIFT bor end
    over 2 band if TUI_MOD_ALT bor end
    swap 4 band if TUI_MOD_CTRL bor end
end

# The key of ESC [ param ~ (TUI_KEY_NONE for one this does not know).
[* | param:int] -> [* | key:int]
word __tui_tilde_key
    let p in
        p is? [1 | 7] if TUI_KEY_HOME ret end
        p is? [4 | 8] if TUI_KEY_END ret end
        p 2 == if TUI_KEY_INSERT ret end
        p 3 == if TUI_KEY_DELETE ret end
        p 5 == if TUI_KEY_PGUP ret end
        p 6 == if TUI_KEY_PGDN ret end
        p is? [11..15] if p 11 - TUI_KEY_F1 + ret end
        p is? [17..21] if p 17 - TUI_KEY_F1 + 5 + ret end
        p 23 == if TUI_KEY_F1 10 + ret end
        p 24 == if TUI_KEY_F12 ret end
        p 200 == if TUI_KEY_PASTE_START ret end
        p 201 == if TUI_KEY_PASTE_END ret end
        TUI_KEY_NONE
    end
end

# The key of a CSI or SS3 sequence ending in the letter (A up, B down, C
# right, D left, H home, F end, P-S F1-F4, Z Shift-Tab), or TUI_KEY_NONE.
[* | byte:int] -> [* | key:int]
word __tui_letter_key
    let b in
        b 65 == if TUI_KEY_UP ret end
        b 66 == if TUI_KEY_DOWN ret end
        b 67 == if TUI_KEY_RIGHT ret end
        b 68 == if TUI_KEY_LEFT ret end
        b 72 == if TUI_KEY_HOME ret end
        b 70 == if TUI_KEY_END ret end
        b is? [80..83] if b 80 - TUI_KEY_F1 + ret end
        b 90 == if TUI_KEY_BACKTAB ret end
        b 73 == if TUI_KEY_FOCUS_IN ret end
        b 79 == if TUI_KEY_FOCUS_OUT ret end
        TUI_KEY_NONE
    end
end

# The modifiers of an SGR mouse report's button (4 Shift, 8 Alt, 16 Ctrl).
[* | button:int] -> [* | mods:int]
word __tui_mouse_mods
    0
    over 4 band if TUI_MOD_SHIFT bor end
    over 8 band if TUI_MOD_ALT bor end
    swap 16 band if TUI_MOD_CTRL bor end
end

# The key of an SGR mouse report (ESC [ < button ; x ; y M or m), with the
# modifiers held: a press (TUI_KEY_CLICK, TUI_KEY_MCLICK, TUI_KEY_RCLICK),
# a release (m), a move with a button down (TUI_KEY_DRAG), the wheel; its
# place and button kept for tui_mouse_row, tui_mouse_col and
# tui_mouse_button.  A move with no button down is TUI_KEY_NONE.
[*, button:int, x:int, y:int | final:int] -> [* | key:int]
word __tui_mouse_key
    let b x y f in
        b 64 band if
            b 1 band if TUI_KEY_WHEEL_DOWN else TUI_KEY_WHEEL_UP end
            b __tui_mouse_mods bor ret
        end
        b 32 band b 3 band 3 == and if TUI_KEY_NONE ret end
        __tui_mrow y 1 - ! __tui_mcol x 1 - !
        b 3 band 3 != if __tui_mbutton b 3 band ! end
        b __tui_mouse_mods
        b 32 band if TUI_KEY_DRAG bor ret end
        f 109 == if TUI_KEY_RELEASE bor ret end
        __tui_mbutton @
        dup 0 == if drop TUI_KEY_CLICK bor ret end
        1 == if TUI_KEY_MCLICK else TUI_KEY_RCLICK end
        bor
    end
end

# The key of a kitty keyboard report (ESC [ code ; mods u): the code
# point, Enter, Tab, Esc or Backspace, with the modifiers; Ctrl and a
# letter give the control key, as without the protocol, but for Ctrl-H,
# Ctrl-I, Ctrl-J and Ctrl-M (the letter with TUI_MOD_CTRL).
[*, code:int | mods:int] -> [* | key:int]
word __tui_kitty_key
    __tui_mods
    let c m in
        c 13 == if TUI_KEY_ENTER m bor ret end
        c 9 == if TUI_KEY_TAB m bor ret end
        c 27 == if TUI_KEY_ESC m bor ret end
        c 127 == if TUI_KEY_BACKSPACE m bor ret end
        # (but h, i, j and m: Ctrl and those stay apart from Backspace,
        # Tab and Enter, as the protocol is for)
        m TUI_MOD_CTRL band c 32 bor 97 - 26 u< and if
            c 32 bor
            is? [104 | 105 | 106 | 109] not if
                c 31 band m TUI_MOD_CTRL bnot band bor ret
            end
        end
        c is? [57344..63743] if TUI_KEY_NONE ret end
        c m bor
    end
end

# Decodes the CSI sequence the bytes start with (ESC [ parameters final):
# the key and the bytes it takes; a sequence cut short takes every byte
# and gives TUI_KEY_NONE.
[*, addr:ptr | len:int] -> [*, key:int | used:int]
word __tui_csi
    2 0 0 0 0 0 0
    let s n i p1 p2 p3 np mouse private in
        n 2 > if
            s 2 + u8@ 60 == if 1 mouse! 3 i! end
            # (ESC [ ? or ESC [ >: a terminal's answer, no key)
            s 2 + u8@ 63 == s 2 + u8@ 62 == or if 1 private! 3 i! end
        end
        while i n < do
            s i + u8@
            let b in
                b is? [48..57] if
                    np 0 == if p1 10 * b 48 - + p1! end
                    np 1 == if p2 10 * b 48 - + p2! end
                    np 2 == if p3 10 * b 48 - + p3! end
                elif b 59 == if
                    1 np+!
                elif b is? [64..126] if
                    mouse if p1 p2 p3 b __tui_mouse_key i 1 + ret end
                    private if TUI_KEY_NONE i 1 + ret end
                    b 117 == if p1 p2 __tui_kitty_key i 1 + ret end
                    b 126 == if p1 __tui_tilde_key else b __tui_letter_key end
                    dup TUI_KEY_NONE != if p2 __tui_mods bor end
                    i 1 + ret
                end
            end
            1 i+!
        end
        TUI_KEY_NONE n
    end
end

# The key the bytes start with and how many bytes it takes (see the top of
# the file for the keys).  An ESC alone is TUI_KEY_ESC, an ESC before
# another key that key with TUI_MOD_ALT; a sequence this does not know (a
# bracketed paste's marks, a mouse release) is TUI_KEY_NONE.  No bytes give
# TUI_KEY_NONE and 0.
[*, addr:ptr | len:int] -> [*, key:any | used:any]
word tui_key_decode
    let s n in
        n 0 <= if TUI_KEY_NONE 0 ret end
        s u8@
        let b in
            b 27 == if
                n 1 == if TUI_KEY_ESC 1 ret end
                s 1 + u8@
                let b1 in
                    b1 91 == if s n __tui_csi ret end
                    b1 79 == n 2 > and if
                        s 2 + u8@ __tui_letter_key 3 ret
                    end
                    b1 27 == if TUI_KEY_ESC 1 ret end
                    s 1 + n 1 - tui_key_decode
                    swap dup TUI_KEY_NONE == if swap 1 + ret end
                    TUI_MOD_ALT bor swap 1 +
                end
                ret
            end
            b is? [127 | 8] if TUI_KEY_BACKSPACE 1 ret end
            b is? [10 | 13] if TUI_KEY_ENTER 1 ret end
            b 128 < if b 1 ret end
            s n utf8_decode
        end
    end
end

# A name for the key, as help text writes it: "Up", "PgDn", "F5", "Enter",
# "Ctrl-A", "Alt-x", "a" (a new string; free it with str_free).
[* | key:int] -> [*, own addr:ptr | len:int]
word tui_key_name
    let k in
        k TUI_KEY_EOF == if "EOF" str_copy ret end
        64 strbuf_new
        k TUI_MOD_CTRL band if "Ctrl-" strbuf_append end
        k TUI_MOD_ALT band if "Alt-" strbuf_append end
        k TUI_MOD_SHIFT band if "Shift-" strbuf_append end
        k tui_key_base
        let b in
            b TUI_KEY_UP == if "Up" strbuf_append strbuf_detach ret end
            b TUI_KEY_DOWN == if "Down" strbuf_append strbuf_detach ret end
            b TUI_KEY_LEFT == if "Left" strbuf_append strbuf_detach ret end
            b TUI_KEY_RIGHT == if "Right" strbuf_append strbuf_detach ret end
            b TUI_KEY_HOME == if "Home" strbuf_append strbuf_detach ret end
            b TUI_KEY_END == if "End" strbuf_append strbuf_detach ret end
            b TUI_KEY_PGUP == if "PgUp" strbuf_append strbuf_detach ret end
            b TUI_KEY_PGDN == if "PgDn" strbuf_append strbuf_detach ret end
            b TUI_KEY_INSERT == if "Insert" strbuf_append strbuf_detach ret end
            b TUI_KEY_DELETE == if "Delete" strbuf_append strbuf_detach ret end
            b TUI_KEY_BACKTAB == if "Shift-Tab" strbuf_append strbuf_detach ret end
            b TUI_KEY_RESIZE == if "Resize" strbuf_append strbuf_detach ret end
            b TUI_KEY_CLICK == if "Click" strbuf_append strbuf_detach ret end
            b TUI_KEY_WHEEL_UP == if "WheelUp" strbuf_append strbuf_detach ret end
            b TUI_KEY_WHEEL_DOWN == if "WheelDown" strbuf_append strbuf_detach ret end
            b TUI_KEY_RCLICK == if "RightClick" strbuf_append strbuf_detach ret end
            b TUI_KEY_MCLICK == if "MiddleClick" strbuf_append strbuf_detach ret end
            b TUI_KEY_RELEASE == if "Release" strbuf_append strbuf_detach ret end
            b TUI_KEY_DRAG == if "Drag" strbuf_append strbuf_detach ret end
            b TUI_KEY_PASTE_START == if "PasteStart" strbuf_append strbuf_detach ret end
            b TUI_KEY_PASTE_END == if "PasteEnd" strbuf_append strbuf_detach ret end
            b TUI_KEY_FOCUS_IN == if "FocusIn" strbuf_append strbuf_detach ret end
            b TUI_KEY_FOCUS_OUT == if "FocusOut" strbuf_append strbuf_detach ret end
            b TUI_KEY_F1 >= b TUI_KEY_F12 <= and if
                70 strbuf_append_char b TUI_KEY_F1 - 1 + strbuf_append_int strbuf_detach ret
            end
            b TUI_KEY_NONE == if "None" strbuf_append strbuf_detach ret end
            b TUI_KEY_TAB == if "Tab" strbuf_append strbuf_detach ret end
            b TUI_KEY_ENTER == if "Enter" strbuf_append strbuf_detach ret end
            b TUI_KEY_ESC == if "Esc" strbuf_append strbuf_detach ret end
            b TUI_KEY_BACKSPACE == if "Backspace" strbuf_append strbuf_detach ret end
            b 32 == if "Space" strbuf_append strbuf_detach ret end
            b 32 < if "Ctrl-" strbuf_append b 64 + strbuf_append_char strbuf_detach ret end
            b strbuf_append_utf8 strbuf_detach
        end
    end
end

# ---------------------------------------------------------------------------
#  The terminal
# ---------------------------------------------------------------------------

sized_global __tui_saved 64     # the termios settings tui_init found
sized_global __tui_work 64
global __tui_raw                # 1 between tui_init and tui_end
global __tui_fd                 # the terminal: a copy of fd 1 tui_init made (0: fd 1 itself)
global __tui_winch              # 1 when SIGWINCH came since the last key
global __tui_mouse              # 1 while mouse reports are on
global __tui_paste              # 1 while bracketed paste is on
global __tui_focus              # 1 while focus reports are on
global __tui_kitty              # 1 while the kitty keyboard protocol is asked for
global __tui_nocolor            # 1 when colours are left out
global __tui_truecolor          # 1 when the terminal takes 24-bit colours
sized_global __tui_q 1024       # bytes read and not yet decoded
global __tui_qn
sized_global __tui_pfd 8        # a pollfd

# Writes the bytes to stdout (all of them).
[*, addr:ptr | len:int] -> [*]
word __tui_write __tui_fd @ dup 0 == if drop 1 end -rot write_all ignore end

[* | sig:any] -> [*]
word __tui_on_winch drop 1 __tui_winch! end
callback void __tui_on_winch(int sig)

# Saves stdin's terminal settings and switches it to raw input (as
# cfmakeraw: no echo, no line editing, no signals from keys, 8-bit
# bytes, output as written; a read waits for one byte).
[*] -> [* | ok:bool]
word __tui_raw_mode
    0 21505 __tui_saved syscall.ioctl 0 != if 0 ret end
    __tui_work __tui_saved 64 memcpy 2drop
    # c_iflag: not IGNBRK BRKINT PARMRK ISTRIP INLCR IGNCR ICRNL IXON
    __tui_work dup u32@ 1515 bnot band u32!
    # c_oflag: not OPOST
    __tui_work 4 + dup u32@ 1 bnot band u32!
    # c_cflag: not CSIZE PARENB, CS8
    __tui_work 8 + dup u32@ 304 bnot band 48 bor u32!
    # c_lflag: not ECHO ECHONL ICANON ISIG IEXTEN
    __tui_work 12 + dup u32@ 32843 bnot band u32!
    # c_cc[VTIME] 0, c_cc[VMIN] 1
    __tui_work 22 + 0 u8!
    __tui_work 23 + 1 u8!
    0 21506 __tui_work syscall.ioctl 0 ==
end

# Raw mode, the alternate screen, the cursor hidden, no wrapping at the
# right margin.
[*] -> [* | ok:bool]
word __tui_enter
    __tui_raw_mode not if 0 ret end
    1 __tui_raw!
    "\e[?1049h\e[?25l\e[?7l\e[2J" __tui_write
    __tui_mouse @ if "\e[?1002h\e[?1006h" __tui_write end
    __tui_paste @ if "\e[?2004h" __tui_write end
    __tui_focus @ if "\e[?1004h" __tui_write end
    __tui_kitty @ if "\e[>1u" __tui_write end
    1
end

# Undoes __tui_enter.
[*] -> [*]
word __tui_leave
    __tui_raw @ not if ret end
    __tui_kitty @ if "\e[<u" __tui_write end
    "\e[0m\e[0 q\e[?1002l\e[?1006l\e[?2004l\e[?1004l\e[?7h\e[?25h\e[?1049l" __tui_write
    0 21506 __tui_saved syscall.ioctl drop
    0 __tui_raw!
end

# A signal that ends the program: the tui_on_crash word run (0 from it:
# the program goes on), the terminal restored.
[* | sig:any] -> [*]
word __tui_on_fatal
    __tui_crash_word@ if __tui_crash_word@ call dup 0 == if drop ret end end
    __tui_leave 128 + exit
end
callback void __tui_on_fatal(int sig)

# SIGTSTP from outside (kill -TSTP, a shell's suspend): the terminal given
# back while the program is stopped, and taken again with a SIGWINCH, so
# that the program draws everything anew.
[* | sig:any] -> [*]
word __tui_on_stop
    drop
    __tui_raw @ __tui_leave
    20 signal_default ignore
    # (blocked while its handler runs)
    1 19 shl let mask in 1 &mask 0 8 syscall.rt_sigprocmask drop end
    20 raise ignore
    if __tui_enter drop end
    20 __tui_on_stop.cb signal_handle ignore
    28 raise ignore
end
callback void __tui_on_stop(int sig)

global __tui_crash_word:ptr(sig:a -> sig:a)  # tui_on_crash's word (0: none)
global __tui_crashed  # 1 once a fault came (a second one in the word: not run again)

# A fault (SIGSEGV, SIGBUS, SIGFPE, SIGILL): the terminal restored, the
# program's tui_on_crash word run first, the signal's default action back; the
# signal, sent again and blocked until the handler returns, then ends the
# program where it faulted (a core dump as without the handler), also when
# it was no fault but a kill, whose instruction would not fault again.  It runs on the thread's
# alternate signal stack, so a native stack overflow also restores the
# terminal.
[* | sig:any] -> [*]
word __tui_on_crash
    __tui_crashed @ not __tui_crash_word@ 0 != and if
        1 __tui_crashed! __tui_crash_word@ call
        0 __tui_crashed!
    end
    __tui_leave
    dup signal_default ignore raise ignore
end
callback void __tui_on_crash(int sig)

# The fault signals' handler installed (on) or their default actions.
[* | on:any] -> [*]
word __tui_crash_signals
    if
        # (an overflow of a stack faults, and the handler has room)
        stack_guard ignore
        11 __tui_on_crash.cb signal_handle_fault ignore     # SIGSEGV
        7 __tui_on_crash.cb signal_handle_fault ignore      # SIGBUS
        8 __tui_on_crash.cb signal_handle_fault ignore      # SIGFPE
        4 __tui_on_crash.cb signal_handle_fault ignore      # SIGILL
    else
        11 signal_default ignore 7 signal_default ignore
        8 signal_default ignore 4 signal_default ignore
    end
end

# A word (its address: &NAME) run when a fault or
# a signal (SIGTERM, SIGHUP, SIGINT, SIGQUIT) would end the program,
# before the terminal is restored: to save what can be saved (after
# tui_restore), or to throw (except.sl) out of code that faulted inside a
# try (after sig_unblock: the signal is blocked
# while its handler runs, and tui_on_crash called again: the word runs
# once per fault until then).  For a signal (not a fault) a 0 left in
# place of sig lets the program go on.  It runs inside a signal handler;
# a fault in it ends the program.
[* | word:ptr(sig:a -> sig:a)] -> [*]
word tui_on_crash __tui_crash_word! 0 __tui_crashed! end

# The terminal given back as tui_end does, nothing freed: for a
# tui_on_crash word (safe in a signal handler).
[*] -> [*]
word tui_restore __tui_leave end

# Installs tui_init's signal handlers (on) or the default actions.
[* | on:int] -> [*]
word __tui_signals
    if
        28 __tui_on_winch.cb signal_handle ignore    # SIGWINCH
        SIGTERM __tui_on_fatal.cb signal_handle ignore
        SIGHUP __tui_on_fatal.cb signal_handle ignore
        SIGINT __tui_on_fatal.cb signal_handle ignore
        SIGQUIT __tui_on_fatal.cb signal_handle ignore
        20 __tui_on_stop.cb signal_handle ignore     # SIGTSTP
        1 __tui_crash_signals
    else
        0 __tui_crash_signals
        28 signal_default ignore      # SIGWINCH
        SIGTERM signal_default ignore
        SIGHUP signal_default ignore
        SIGINT signal_default ignore
        SIGQUIT signal_default ignore
        20 signal_default ignore
    end
end

# 1 when COLORTERM says the terminal takes 24-bit colours.
[*] -> [* | bool]
word __tui_truecolor_env
    "COLORTERM" getenv if
        2dup "truecolor" streq -rot "24bit" streq or
    else
        2drop 0
    end
end

# Takes over the terminal: stdin in raw mode, the alternate screen, the
# cursor hidden, the signal handlers (see the top of the file).  0 (and
# nothing done) when stdin or stdout is not a terminal.
[*] -> [* | ok:bool]
word tui_init
    __tui_raw @ if 1 ret end
    0 isatty 1 isatty and not if 0 ret end
    __tui_nocolor 1 term_color? not !
    __tui_truecolor __tui_truecolor_env !
    # (the screen is written to a copy of fd 1: a program that points fd 1
    # elsewhere for a while, to capture output, still draws, and a crash
    # then still restores the terminal)
    __tui_fd @ 0 == if 1 1030 10 syscall.fcntl dup 0 < if drop 0 end __tui_fd! end
    __tui_enter not if 0 ret end
    1 __tui_signals
    1
end

# Gives the terminal back as tui_init found it (the normal screen, the
# cursor, the settings, the default signal actions).  Nothing when
# tui_init did not take it.
[*] -> [*]
word tui_end
    __tui_raw @ not if ret end
    __tui_leave
    0 __tui_signals
    # (the guard told the program gave the terminal back: it ends quietly)
    __tui_guard_fd @ if __tui_guard_fd @ "x" write_all ignore __tui_guard_fd @ close ignore 0 __tui_guard_fd! end
end

global __tui_guard_fd           # the pipe's end to tui_guard's process (0: none)

# tui_guard's process: waits for the program; the terminal given back
# unless it said it had (tui_end), then ends.
[* | read_fd:Fd] -> [*]
word __tui_guard_wait
    # (the keys' signals are the program's; a hangup leaves no terminal)
    SIGINT signal_ignore ignore SIGQUIT signal_ignore ignore 20 signal_ignore ignore
    SIGHUP signal_ignore ignore SIGTERM signal_ignore ignore 28 signal_ignore ignore
    0 let r b in
        begin r &b 1 read -4 == if drop else break end again
        1 != if
            "\e[<u\e[0m\e[0 q\e[?1000l\e[?1002l\e[?1006l\e[?2004l\e[?1004l\e[?7h\e[?25h\e[?1049l" __tui_write
            0 21506 __tui_saved syscall.ioctl drop
        end
    end
    0 exit
end

# After tui_init: a small process that gives the terminal back when the
# program ends without tui_end, however it ends (exit from anywhere, an
# uncaught error, SIGKILL).  It waits on a pipe the program holds the
# other end of, so call it before opening descriptors a child should not
# keep (a pty's master).
[*] -> [*]
word tui_guard
    __tui_raw @ not __tui_guard_fd @ 0 != or if ret end
    open_pipe
    let r w err in
        err if ret end
        fork let pid err in
        pid 0 == err 0 == and if
            # (only the terminal and the pipe kept)
            1024 for i in i as Fd let fd in fd 3 >= fd r != and fd __tui_fd @ != and if fd close ignore end end end
            r __tui_guard_wait
        end
        r close ignore
        err if w close ignore ret end
        __tui_guard_fd w !
        end
    end
end

# Whether tui_init has the terminal (and tui_end has not given it back).
[*] -> [* | bool]
word tui_active? __tui_raw @ end

# Stops the program as Ctrl-Z does in a shell (the terminal given back
# meanwhile); when it is continued the terminal is taken again: redraw
# everything (tui_invalidate) before the next render.
[*] -> [*]
word tui_suspend
    __tui_raw @ not if ret end
    __tui_leave
    20 signal_default ignore      # SIGTSTP
    20 raise ignore
    __tui_enter drop
    20 __tui_on_stop.cb signal_handle ignore
end

# Turns mouse reports on or off: presses, releases, moves with a button
# down and the wheel become keys (TUI_KEY_CLICK, TUI_KEY_MCLICK,
# TUI_KEY_RCLICK, TUI_KEY_RELEASE, TUI_KEY_DRAG, TUI_KEY_WHEEL_UP,
# TUI_KEY_WHEEL_DOWN).  While they are on the terminal does not select
# text with the mouse (Shift and the mouse still do in most terminals).
[* | on:int] -> [*]
word tui_mouse
    dup __tui_mouse!
    __tui_raw @ if
        if "\e[?1002h\e[?1006h" else "\e[?1002l\e[?1006l" end __tui_write
    else
        drop
    end
end

# Sets the flag and, with the terminal taken, writes what turns it on or off.
[*, on:any, var:ptr, on_addr:ptr, on_len:int, off_addr:ptr | off_len:int] -> [*]
word __tui_mode
    let on var a an b bn in
        var on 0 != !
        __tui_raw @ if on if a an else b bn end __tui_write end
    end
end

# Turns bracketed paste on or off: text pasted comes between
# TUI_KEY_PASTE_START and TUI_KEY_PASTE_END (so a program can insert it as
# it is, not run it as commands).
[* | on:any] -> [*]
word tui_paste __tui_paste "\e[?2004h" "\e[?2004l" __tui_mode end

# Turns focus reports on or off: TUI_KEY_FOCUS_IN and TUI_KEY_FOCUS_OUT
# when the terminal's window gets or loses the focus.
[* | on:any] -> [*]
word tui_focus __tui_focus "\e[?1004h" "\e[?1004l" __tui_mode end

# Asks for the kitty keyboard protocol (its first level: keys that are
# ambiguous otherwise, as Ctrl-I and Tab or Esc and Alt, come apart) or
# gives it up.  Terminals that do not know it ignore the request.
[* | on:any] -> [*]
word tui_kitty_keys __tui_kitty "\e[>1u" "\e[<u" __tui_mode end

# Sets the terminal window's title (control bytes left out).
[*, addr:ptr | len:int] -> [*]
word tui_title
    let a n in
        n 16 + strbuf_new "\e]2;" strbuf_append
        n for j in j a swap + u8@ dup 32 < over 127 == or if drop else strbuf_append_char end end
        7 strbuf_append_char
        dup strbuf_str __tui_write strbuf_free
    end
end

# Puts the text on the system clipboard through the terminal (OSC 52;
# terminals may refuse it, or ask the user first).
[*, addr:ptr | len:int] -> [*]
word tui_clipboard
    base64_encode
    let a n in
        n 16 + strbuf_new "\e]52;c;" strbuf_append a n strbuf_append 7 strbuf_append_char
        dup strbuf_str __tui_write strbuf_free
        a n str_free
    end
end

# The size of the terminal (stdout's, else stdin's), or 24 80 when neither
# is one.
[*] -> [*, rows:int | cols:int]
word tui_term_size
    1 term_size
    dup 0 == if 2drop 0 term_size end
    dup 0 == if 2drop 24 80 end
end

# Queues the bytes as if they were typed: tui_next_key and tui_read_key
# decode them first.  What does not fit in the queue (1024 bytes) is
# dropped.
[*, addr:ptr | len:int] -> [*]
word tui_feed
    1024 __tui_qn @ - min 0 max
    let s n in
        __tui_q __tui_qn @ + s n memcpy 2drop
        __tui_qn __tui_qn @ n + !
    end
end

# The bytes queued and not yet decoded.
[*] -> [* | n:int]
word tui_pending __tui_qn @ end

# Decodes the next key from the queued bytes (tui_feed), without reading
# the terminal: TUI_KEY_NONE when the queue is empty.  Input that is not a
# key is skipped.
[*] -> [* | key:any]
word tui_next_key
    begin
        __tui_qn @ 0 <= if TUI_KEY_NONE ret end
        __tui_q __tui_qn @ tui_key_decode
        let k used in
            used 1 max __tui_qn @ min used!
            __tui_q dup used + __tui_qn @ used - memmove
            __tui_qn __tui_qn @ used - !
            k TUI_KEY_NONE != if k ret end
        end
    again
end

# Without waiting: what the terminal sent and nothing read yet queued (as
# for tui_read_key), and 1 when it held a Ctrl-C (byte 3), which is taken
# out (the other bytes stay keys).  For long work to look for a Ctrl-C now
# and then, or a timer's signal handler to (lev's while a script runs).
# Raw mode turns the key's signal off, so Ctrl-C reaches only this
# program, not the others in the terminal's foreground.
[*] -> [* | bool]
word tui_take_interrupt
    __tui_raw @ not if 0 ret end
    __tui_qn @ 0 0
    let old w found in
        0 __tui_poll 0 > if _tui_read_more ignore end
        old w!
        __tui_qn @ old - for j in
            j old + __tui_q + u8@
            dup 3 == if drop 1 found! else __tui_q w + swap u8! 1 w+! end
        end
        __tui_qn w !
        found
    end
end

# poll(2) on stdin: 1 when it can be read, 0 at the timeout (-1 waits for
# ever), or an error (-4 for a signal).
[* | timeout_ms:int] -> [* | res:int|Err]
word __tui_poll
    __tui_pfd 0 u32! __tui_pfd 4 + 1 u16!
    __tui_pfd 1 rot syscall.poll
end

# Reads what stdin has into the queue: the bytes read (0 at its end), or an
# error.
[*] -> [* | n:int|Err]
word _tui_read_more
    1024 __tui_qn @ - dup 0 <= if drop 0 ret end
    0 __tui_q __tui_qn @ + rot syscall.read
    dup 0 > if __tui_qn over __tui_qn @ + ! end
end

# Whether the queue holds the start of an escape sequence and nothing
# more: an ESC alone, or ESC [ with no final byte yet.
[*] -> [* | bool]
word _tui_incomplete?
    __tui_qn @ 0 == if 0 ret end
    __tui_q u8@ 27 != if 0 ret end
    __tui_qn @ 1 == if 1 ret end
    __tui_q 1 + u8@ dup 91 != swap 79 != and if 0 ret end
    __tui_qn @ 2 == if 1 ret end
    __tui_q 1 + u8@ 79 == if 0 ret end
    2 while dup __tui_qn @ < do
        __tui_q over + u8@ is? [64..126] if drop 0 ret end
        1 +
    end
    drop 1
end

# The next key (queued bytes first): it waits for one up to timeout_ms
# milliseconds (-1 for ever), then gives TUI_KEY_NONE; TUI_KEY_RESIZE when
# the terminal changed size, TUI_KEY_EOF when stdin ended.  An ESC is a key
# of its own when nothing follows it within 30 ms.
[* | timeout_ms:int] -> [* | key:any]
word tui_read_key
    dup 0 > if dup 1000000 * monotonic_ns + else 0 end let t until in
        begin
            _tui_incomplete? if
                # (a signal says nothing of whether the rest comes)
                30 __tui_poll dup 0 > if drop _tui_read_more dup 0 > swap -4 == or else -4 == end if continue end
            end
            __tui_qn @ 0 > if
                tui_next_key dup TUI_KEY_NONE != if ret end drop
                continue
            end
            __tui_winch @ if 0 __tui_winch! TUI_KEY_RESIZE ret end
            t __tui_poll
            let r in
                # (a signal: on for the rest of the time)
                r -4 == if until if until monotonic_ns - 999999 + 1000000 / 0 max t! end continue end
                r 0 == if TUI_KEY_NONE ret end
                r 0 < if TUI_KEY_EOF ret end
            end
            _tui_read_more
            let r in
                r -4 == if continue end
                r 0 <= if TUI_KEY_EOF ret end
            end
        again
    end
end

# ---------------------------------------------------------------------------
#  Attributes
# ---------------------------------------------------------------------------
#
# An attribute is a cell: the style bits (the low 8), the foreground
# colour plus one (bits 8-16; 0 for the terminal's own) and the background
# colour plus one (bits 17-25).  A colour is 0-255 (the 256-colour
# palette) or one tui_rgb made, 256 and up: 24-bit, written as such when
# the terminal takes them (COLORTERM is truecolor or 24bit, or
# tui_truecolor said so), else as the palette's nearest.

const TUI_BOLD 1
const TUI_DIM 2
const TUI_ITALIC 4
const TUI_UNDERLINE 8
const TUI_REVERSE 16
const TUI_STRIKE 32             # crossed out
const TUI_UNDERCURL 64          # a wavy underline (terminals that do not have one: straight)
const TUI_UNDERLINE2 128        # a double underline

const TUI_BLACK 0
const TUI_RED 1
const TUI_GREEN 2
const TUI_YELLOW 3
const TUI_BLUE 4
const TUI_MAGENTA 5
const TUI_CYAN 6
const TUI_WHITE 7
const TUI_BRIGHT 8              # added to a colour: its bright version

# The attribute with that foreground colour (0-255; -1 for the terminal's
# own).
[*, attr:int | color:int] -> [* | attr:int]
word tui_fg 1 + 511 band 8 shl swap 130816 bnot band bor end

# The attribute with that background colour (0-255; -1 for the terminal's
# own).
[*, attr:int | color:int] -> [* | attr:int]
word tui_bg 1 + 511 band 17 shl swap 66977792 bnot band bor end

# An attribute of the foreground colour alone (0 swap tui_fg).
[* | color:int] -> [* | attr:int]
word tui_color 0 swap tui_fg end

sized_global __tui_rgbs 2040    # the colours tui_rgb made: 0xRRGGBB each
global __tui_nrgb
sized_global __tui_rgb_at 1024   # for a hash of a colour the number + 1 of the one asked for last

# The 256-colour palette's colour nearest to 0xRRGGBB: from its 6x6x6
# cube, or its grey ramp for a grey.
[* | rgb:int] -> [* | color:int]
word __tui_rgb_256
    dup 16 shr 255 band over 8 shr 255 band rot 255 band
    let r g b in
        r g - abs 10 < g b - abs 10 < and if
            r g + b + 3 /
            dup 8 < if drop 16 ret end
            dup 238 > if drop 231 ret end
            8 - 10 / 232 +
            ret
        end
        r 5 * 127 + 255 / 36 * g 5 * 127 + 255 / 6 * + b 5 * 127 + 255 / + 16 +
    end
end

# A 24-bit colour (each part 0-255) to give tui_fg and tui_bg: the same
# number for the same colour.  There are 255 of them at most: one past
# those is the palette's nearest.
[*, r:int, g:int | b:int] -> [* | color:any]
word tui_rgb
    let r g b in
        r 255 band 16 shl g 255 band 8 shl bor b 255 band bor
        let rgb in
            rgb 0x9e3779b1 * 22 shr 1023 band __tui_rgb_at + let at in
                at u8@ let i in i and-if i 1 - 8 * __tui_rgbs + @ rgb == end if i 255 + ret end end
                __tui_nrgb @ for j in
                    j 8 * __tui_rgbs + @ rgb == if at j 1 + u8! j 256 + ret end
                end
                __tui_nrgb @ 255 >= if rgb __tui_rgb_256 ret end
                __tui_nrgb @ 8 * __tui_rgbs + rgb !
                __tui_nrgb @ 256 +
                1 __tui_nrgb+!
                at __tui_nrgb @ u8!
            end
        end
    end
end

# Writes tui_rgb's colours as 24-bit ones (on) or as the palette's nearest
# (tui_init decides from COLORTERM).
[* | on:any] -> [*]
word tui_truecolor __tui_truecolor swap 0 != ! end

# Appends ;N for the colour (0-7 base+N, 8-15 base+60+N-8, else base+8;5;N).
[*, sb:ptr, color:int | base:int] -> [* | sb:ptr]
word __tui_sgr_color
    let sb c_ base in
        sb 59 strbuf_append_char
        c_ 256 >= if
            c_ 256 - 8 * __tui_rgbs + @
            __tui_truecolor @ not if __tui_rgb_256 c_! else
                let rgb in
                    base 8 + strbuf_append_int ";2;" strbuf_append
                    rgb 16 shr 255 band strbuf_append_int 59 strbuf_append_char
                    rgb 8 shr 255 band strbuf_append_int 59 strbuf_append_char
                    rgb 255 band strbuf_append_int
                end
                ret
            end
        end
        c_ 8 < if base c_ + strbuf_append_int ret end
        c_ 16 < if base 60 + c_ 8 - + strbuf_append_int ret end
        base 8 + strbuf_append_int ";5;" strbuf_append c_ strbuf_append_int
    end
end

# Appends the SGR sequence that sets the attribute (from no style).
[*, sb:ptr | attr:int] -> [* | sb:ptr]
word __tui_sgr
    let sb a in
        sb "\e[0" strbuf_append
        a TUI_BOLD band if ";1" strbuf_append end
        a TUI_DIM band if ";2" strbuf_append end
        a TUI_ITALIC band if ";3" strbuf_append end
        a TUI_UNDERLINE band if ";4" strbuf_append end
        a TUI_UNDERCURL band if ";4:3" strbuf_append end
        a TUI_UNDERLINE2 band if ";4:2" strbuf_append end
        a TUI_REVERSE band if ";7" strbuf_append end
        a TUI_STRIKE band if ";9" strbuf_append end
        __tui_nocolor @ not if
            a 8 sar 511 band dup if 1 - 30 __tui_sgr_color else drop end
            a 17 sar 511 band dup if 1 - 40 __tui_sgr_color else drop end
        end
        109 strbuf_append_char
    end
end

# ---------------------------------------------------------------------------
#  Character widths
# ---------------------------------------------------------------------------

# The columns a code point takes (unicode.sl's uc_width): 0 for combining
# marks and zero-width ones, 2 for East Asian wide and full-width
# characters and emoji, else 1.
[* | cp:int] -> [* | cols:int]
word tui_cp_width uc_width end

# The columns the UTF-8 text takes, the sum of its grapheme clusters'
# (a tab counts as one, as tui_put draws it from column 0 only when it
# lands on a multiple of 8: expand tabs first, tui_expand_tabs, to
# measure them).
[*, addr:ptr | len:int] -> [* | cols:any]
word tui_width
    # (a mark after printable ASCII makes it no wider, but for U+FE0F)
    2dup _cells_ascii_len over == if nip else str_width end
end

# How many of the characters the text starts with are printable ASCII ones and a
# cluster each: all such, but not one before what belongs to it.
[*, addr:ptr | len:int] -> [* | n:int]
word __tui_plain
    let s n in
        s n _cells_ascii_len let k in
            k 0 > k n < and and-if s k + u8@ 127 > end if
                s k + n k - utf8_decode drop uc_props 127 band if -1 k+! end
            end
            k
        end
    end
end

# The longest start of the text that takes at most cols columns, cut
# between grapheme clusters (a part of it, not a copy).
[*, addr:ptr, len:int | cols:int] -> [*, addr:ptr | len:int]
word tui_fit
    0 0 let s n max w at in
        while at n < do
            s at + n at - __tui_plain let k in
                k if
                    w k + max > if s at max w - let rest in rest 0 > if rest + end end ret end
                    k w+! k at+! continue
                end
            end
            s at + n at - grapheme_len
            let g in
                w s at + g grapheme_width + max > if s at ret end
                s at + g grapheme_width w+!
                g at+!
            end
        end
        s n
    end
end

# The text with each tab replaced by the spaces up to the next column that
# is a multiple of 8 (counted in characters from the start of its line), as
# a new string.
[*, addr:ptr | len:int] -> [*, own addr:ptr | len:int]
word tui_expand_tabs
    2dup 9 index_of_byte 0 < if str_copy ret end
    0 0 let s n col i in
        n 16 + strbuf_new
        while i n < do
            s i + u8@
            let b in
                b 9 == if
                    8 col 8 % - for 32 strbuf_append_char end
                    col 8 / 1 + 8 * col!
                else
                    b strbuf_append_char
                    b 10 == if 0 col! end
                    b 192 band 128 != b 10 != and if 1 col+! end
                end
            end
            1 i+!
        end
        strbuf_detach
    end
end

# ---------------------------------------------------------------------------
#  The screen
# ---------------------------------------------------------------------------
#
# A cell is its code point (the low 32 bits; 0 in the second cell of a
# wide character) and its attribute (the high 32).  A screen holds the
# cells being drawn (back) and those the terminal shows (front).

# A cell that holds more than one code point has bit 31 set in its low
# half and the number of its cluster in the rest: the clusters are kept
# (their UTF-8 text) in a table of the program, which only grows.

const TUI_CLUSTER 0x80000000

global __tui_cl_s:List(ptr)  # the clusters' texts (addresses), or 0
global __tui_cl_n:List(int)  # and their lengths
global __tui_cl_at:List(int) # their numbers by the texts' hashes, 0 for a free place (at least half are)

# Where the number of the cluster with that text is, or goes, in __tui_cl_at.
[*, addr:ptr | len:int] -> [* | i:int]
word __tui_cluster_place
    let s n in
        s n _bytes_hash __tui_cl_at@ da_len 1 - let i last in
            begin
                last i band i!
                __tui_cl_at@ i da_get let id in
                    id 0 == if i ret end
                    __tui_cl_s@ id 1 - da_get __tui_cl_n@ id 1 - da_get s n streq if i ret end
                end
                1 i+!
            again
        end
    end
end

# The number of the cluster with that text (a new one when it is not in
# the table); 1 and up.
[*, addr:ptr | len:int] -> [* | id:any]
word __tui_cluster_id
    __tui_cl_s@ 0 == if
        64 da_new __tui_cl_s! 64 da_new __tui_cl_n!
        128 da_new 128 for 0 da_push end __tui_cl_at!
    end
    let s n in
        s n __tui_cluster_place let at in
            __tui_cl_at@ at da_get dup if ret end drop
            __tui_cl_s@ s n str_copy drop da_push __tui_cl_s!
            __tui_cl_n@ n da_push __tui_cl_n!
            __tui_cl_at@ at __tui_cl_s@ da_len da_set_at
        end
        __tui_cl_s@ da_len 2 * __tui_cl_at@ da_len > if
            __tui_cl_at@ dup da_len 2 * let size in da_clear size for 0 da_push end __tui_cl_at! end
            __tui_cl_s@ da_len for i in
                __tui_cl_at@ __tui_cl_s@ i da_get __tui_cl_n@ i da_get __tui_cluster_place i 1 + da_set_at
            end
        end
        __tui_cl_s@ da_len
    end
end

# The text of a cell's low half that has TUI_CLUSTER set.
[* | low:int] -> [*, addr:ptr | len:int]
word __tui_cluster_text
    TUI_CLUSTER 1 - band 1 -
    __tui_cl_s@ over da_get swap __tui_cl_n@ swap da_get
end

# Appends what a cell's low half draws: its code point or its cluster.
[*, sb:ptr | low:int] -> [* | sb:ptr]
word __tui_append_low
    dup TUI_CLUSTER band if __tui_cluster_text strbuf_append else strbuf_append_utf8 end
end

# Appends what n cells draw.
[*, sb:ptr, cells_:ptr | n:int] -> [* | sb:ptr]
word __tui_append_cells
    let sb p n in
        while n 0 > do
            sb n 4 * strbuf_reserve sb!
            sb strbuf_data sb strbuf_len + let to in
                to p n _cells_utf8 to - sb 8 + swap +! let k in
                    k n < if sb p k cells + @ 4294967295 band __tui_append_low sb! 1 k+! end
                    k cells p+! k n-!
                end
            end
        end
        sb
    end
end

struct TuiScreen
    field rows
    field cols
    field back
    field front
    field crow                  # the cursor, and whether it is shown
    field ccol
    field cshow
    field full                  # 1: the next render clears and draws everything
    field out                   # a strbuf for the output
    field shown                 # the cursor the last render left (__tui_cursor_key), or -1
    field cshape                # the cursor's shape (TUI_CURSOR_...), and the one shown
    field shape_shown
end

const TUI_CURSOR_DEFAULT 0      # the terminal's own
const TUI_CURSOR_BLOCK 2
const TUI_CURSOR_UNDERLINE 4
const TUI_CURSOR_BAR 6
const TUI_CURSOR_BLINK -1       # added to a shape: blinking

# The bytes of a screen's cell grid.
[* | scr:TuiScreen] -> [* | bytes:int]
word __tui_cells dup TuiScreen.rows@ swap TuiScreen.cols@ * 8 * 8 max end

# Gives the screen new grids of its size: back blank, front unknown.
[* | scr:ptr] -> [*]
word __tui_alloc_cells
    let scr in
        scr dup __tui_cells alloc TuiScreen.back!
        scr dup __tui_cells alloc TuiScreen.front!
        scr TuiScreen.front@ scr __tui_cells -1 memset_bytes
        scr tui_clear
        scr 1 TuiScreen.full!
        scr -1 TuiScreen.shown!
    end
end

# A blank screen of that size (free it with tui_screen_free).
[*, rows:int | cols:int] -> [* | own scr:ptr]
word tui_screen_new
    let r c in
        TuiScreen.size alloc
        dup r 1 max TuiScreen.rows!
        dup c 1 max TuiScreen.cols!
        dup 4096 strbuf_new TuiScreen.out!
        dup __tui_alloc_cells
    end
end

# Frees the screen.
[* | own scr:ptr] -> [*]
word tui_screen_free
    let scr in
        scr TuiScreen.back@ scr __tui_cells free
        scr TuiScreen.front@ scr __tui_cells free
        scr TuiScreen.out@ strbuf_free
        scr TuiScreen.size free
    end
end

# Makes the screen that size, blank; the next render draws it all.
[*, scr:ptr, rows:int | cols:int] -> [*]
word tui_screen_resize
    let scr r c in
        scr TuiScreen.back@ scr __tui_cells free
        scr TuiScreen.front@ scr __tui_cells free
        scr r 1 max TuiScreen.rows!
        scr c 1 max TuiScreen.cols!
        scr __tui_alloc_cells
    end
end

# The screen's rows.
[* | scr:ptr] -> [* | rows:int]
word tui_rows TuiScreen.rows@ end

# The screen's columns.
[* | scr:ptr] -> [* | cols:int]
word tui_cols TuiScreen.cols@ end

# The next render clears the terminal and draws every cell (after
# something else wrote to the terminal).
[* | scr:ptr] -> [*]
word tui_invalidate
    let scr in
        scr TuiScreen.front@ scr __tui_cells -1 memset_bytes
        scr 1 TuiScreen.full!
        scr -1 TuiScreen.shown!
    end
end

# The address of the cell (the caller checks the bounds).
[*, scr:TuiScreen, row:int | col:int] -> [* | addr:ptr]
word __tui_cell_addr
    let scr r c in
        scr TuiScreen.back@ r scr TuiScreen.cols@ * c + 8 * +
    end
end

# Sets one cell (nothing outside the screen); it should take one column.
[*, scr:TuiScreen, row:int, col:int, cp:int | attr:int] -> [*]
word tui_set
    let scr r c cp a in
        r 0 < c 0 < or if ret end
        r scr TuiScreen.rows@ >= c scr TuiScreen.cols@ >= or if ret end
        scr r c __tui_cell_addr a 32 shl cp 4294967295 band bor !
    end
end

# Sets one cell to a grapheme cluster, the UTF-8 text of one or more
# code points (nothing outside the screen); it should take one column, or
# two with the cell after it set to 0.
[*, scr:TuiScreen, row:int, col:int, addr:ptr, len:int | attr:int] -> [*]
word tui_set_text
    let scr r c s n a in
        r 0 < c 0 < or if ret end
        r scr TuiScreen.rows@ >= c scr TuiScreen.cols@ >= or if ret end
        s n utf8_decode
        let first size in
            size n == if
                scr r c first a tui_set
            else
                scr r c __tui_cell_addr a 32 shl s n __tui_cluster_id TUI_CLUSTER bor bor !
            end
        end
    end
end

# The cell as stored (the caller checks the bounds).
[*, scr:ptr, row:int | col:int] -> [* | cell:any]
word __tui_cell_raw __tui_cell_addr @ end

# A cell's code point (0 for the second half of a wide character; the
# first code point of a cluster) and attribute; -1 0 outside the screen.
[*, scr:TuiScreen, row:int | col:int] -> [*, cp:int | attr:int]
word tui_cell
    let scr r c in
        r 0 < c 0 < or if -1 0 ret end
        r scr TuiScreen.rows@ >= c scr TuiScreen.cols@ >= or if -1 0 ret end
        scr r c __tui_cell_addr @
        dup 4294967295 band
        dup TUI_CLUSTER band if __tui_cluster_text utf8_decode drop end
        swap 32 shr
    end
end

# The text of a cell's grapheme cluster (UTF-8; "" for a blank cell, the
# second half of a wide one, or outside the screen), a new string.
[*, scr:TuiScreen, row:int | col:int] -> [*, own addr:ptr | len:int]
word tui_cell_text
    let scr r c in
        r 0 < c 0 < or if "" str_copy ret end
        r scr TuiScreen.rows@ >= c scr TuiScreen.cols@ >= or if "" str_copy ret end
        32 strbuf_new
        let sb in
            scr r c __tui_cell_addr @ 4294967295 band
            dup 0 != if sb swap __tui_append_low drop else drop end
            sb
        end
        strbuf_detach
    end
end

# Fills the rectangle with the code point (a one-column one) in the
# attribute; what is outside the screen is left out.
[*, scr:ptr, row:int, col:int, height:int, width:int, cp:int | attr:int] -> [*]
word tui_fill
    let scr:TuiScreen r c h w cp a in
        r 0 max c 0 max r h + scr.rows@ min c w + scr.cols@ min let top left bottom right in
            right left <= if ret end
            top bottom range y in scr y left __tui_cell_addr right left - a 32 shl cp 4294967295 band bor _cells! end
        end
    end
end

# Makes every cell a space in no style, and hides the cursor.
[* | scr:ptr] -> [*]
word tui_clear
    let scr in
        scr TuiScreen.back@ scr TuiScreen.rows@ scr TuiScreen.cols@ * 32 _cells!
        scr 0 TuiScreen.cshow!
    end
end

# Shows the terminal's cursor at the cell after the next render (an input
# widget places it so).
[*, scr:TuiScreen, row:int | col:int] -> [*]
word tui_cursor
    let scr r c in
        scr r TuiScreen.crow!
        scr c TuiScreen.ccol!
        scr 1 TuiScreen.cshow!
    end
end

# Hides the cursor after the next render (tui_clear does too).
[* | scr:ptr] -> [*]
word tui_cursor_hide 0 TuiScreen.cshow! end

# The cursor's shape from the next render on: TUI_CURSOR_BLOCK,
# TUI_CURSOR_UNDERLINE or TUI_CURSOR_BAR (TUI_CURSOR_BLINK added for a
# blinking one), TUI_CURSOR_DEFAULT for the terminal's own.
[*, scr:TuiScreen | shape:int] -> [*]
word tui_cursor_shape 0 max 6 min TuiScreen.cshape! end

# The characters of more than one byte at s, in one or two columns, that are a cluster
# each and fit before column mx: drawn from the cell on.  The bytes they took and the
# columns.
[*, scr:ptr, row:int, col:int, addr:ptr, len:int, attr:int | mx:int] -> [*, k:int | cols:int]
word __tui_put_simple
    let scr r c s n a mx in
        scr r c __tui_cell_addr a 32 shl 0 0 let p attr k w in
            s n utf8_decode over uc_props let cp size props in
                begin
                    props 127 band if break end
                    k size + let next in
                        props 7 shr 3 band let cols in
                            cols 0 == c w + cols + mx > or if break end
                            # (what follows: nothing, ASCII, or another one without a class)
                            next n < and-if s next + u8@ 127 > end let more in
                                0 0 0 let cp2 size2 props2 in
                                    more if
                                        s next + n next - utf8_decode size2! cp2!
                                        cp2 uc_props props2!
                                        props2 127 band if break end
                                    end
                                    p cp attr bor ! 8 p+!
                                    cols 2 == if p attr ! 8 p+! end
                                    cols w+! next k!
                                    more not if break end
                                    cp2 cp! size2 size! props2 props!
                                end
                            end
                        end
                    end
                again
            end
            k w
        end
    end
end

# Draws the UTF-8 text from the cell on, in the attribute, up to column
# maxcol (not included) and the screen's edge: the column after the last
# cell drawn.  Each grapheme cluster (a character with its combining
# marks, an emoji sequence, a flag) takes one cell, or two cells when it
# is wide.  A wide cluster that does not fit is left out (and so is what
# follows it), a cluster of no width (marks alone) is dropped, a tab
# takes the cells up to the next column that is a multiple of 8, and
# other control characters show as ?.
[*, scr:ptr, row:int, col:int, addr:ptr, len:int, attr:int | maxcol:int] -> [* | col:int]
word tui_put_clip
    let scr r c_ s n a mx_ in
        mx_ scr TuiScreen.cols@ min mx_!
        r 0 < r scr TuiScreen.rows@ >= or if c_ ret end
        while n 0 > do
            # (ASCII, and what follows nothing and is followed by nothing that joins it)
            c_ 0 >= c_ mx_ < and if
                s n __tui_plain mx_ c_ - min let k in
                    k if
                        scr r c_ __tui_cell_addr s k a 32 shl _cells_ascii
                        k c_+! k s+! n k - n!
                        continue
                    end
                end
                s u8@ 127 > if scr r c_ s n a mx_ __tui_put_simple let k w in k if k s+! n k - n! w c_+! continue end end end
            end
            s n grapheme_len
            let g in
                s n utf8_decode drop
                let cp in
                    s g grapheme_width s
                    let w gs in
                        g s+! n g - n!
                        cp 9 == g 1 == and if
                            c_ 8 / 1 + 8 * mx_ min
                            while dup c_ > do scr r c_ 32 a tui_set 1 c_+! end
                            drop
                            continue
                        end
                        g 1 == if
                            cp 32 < cp 127 == or if 63 cp! end
                            cp tui_cp_width w!
                        end
                        w 0 > if
                            c_ w + mx_ > if c_ ret end
                            c_ 0 >= if
                                g 1 == if
                                    scr r c_ cp a tui_set
                                else
                                    scr r c_ gs g a tui_set_text
                                end
                                w 2 == if scr r c_ 1 + 0 a tui_set end
                            end
                            w c_+!
                        end
                    end
                end
            end
        end
        c_
    end
end

# Draws the text from the cell on, up to the screen's right edge (see
# tui_put_clip): the column after it.
[*, scr:ptr, row:int, col:int, addr:ptr, len:int | attr:int] -> [* | col:int]
word tui_put 1000000000 tui_put_clip end

# Draws the text in width cells: cut to fit (its last cell a …), or
# followed by spaces in the attribute.
[*, scr:ptr, row:int, col:int, addr:ptr, len:int, attr:int | width:int] -> [*]
word tui_put_pad
    let scr r c s n a w in
        w 0 <= if ret end
        s n tui_width w > if
            scr r c s n w 1 - tui_fit a c w + 1 - tui_put_clip
            let e in scr r e "…" a c w + tui_put_clip end
        else
            scr r c s n a c w + tui_put_clip
        end
        let e in
            scr r e 1 c w + e - 32 a tui_fill
        end
    end
end

# Gives the cells of the row from col on (width of them) the attribute,
# keeping their characters: for highlighting.
[*, scr:ptr, row:int, col:int, width:int | attr:int] -> [*]
word tui_attr_range
    let scr r c w a in
        r 0 < r scr TuiScreen.rows@ >= or if ret end
        c 0 max c w + scr TuiScreen.cols@ min range x in
            scr r x __tui_cell_addr 4 + a u32!
        end
    end
end

# The screen as text, a line for each row with its spaces at the end left
# out (a new string; the cursor and the attributes are not in it).
[* | scr:ptr] -> [*, own addr:ptr | len:int]
word tui_text
    let scr in
        scr TuiScreen.rows@ scr TuiScreen.cols@ * 2 * 16 + strbuf_new
        let sb in
            scr TuiScreen.rows@ for r in
                sb strbuf_len
                let start in
                    sb scr r 0 __tui_cell_addr scr TuiScreen.cols@ __tui_append_cells sb!
                    # (the spaces at the end of the row)
                    while sb strbuf_len start > and-if sb strbuf_data sb strbuf_len + 1 - u8@ 32 == end do
                        sb sb strbuf_len 1 - strbuf_truncate drop
                    end
                end
                sb 10 strbuf_append_char sb!
            end
            sb strbuf_detach
        end
    end
end

# Appends the sequence that moves the cursor to the cell.
[*, sb:ptr, row:int | col:int] -> [* | sb:ptr]
word __tui_goto
    let sb r c in
        sb "\e[" strbuf_append r 1 + strbuf_append_int 59 strbuf_append_char
        c 1 + strbuf_append_int 72 strbuf_append_char
    end
end

# So many cells that are the same between two changes are not written again.
const __TUI_GAP 8

# Appends what draws the cells of the row that changed, and marks them shown.  cur: the
# attribute set so far (-1: not known).
[*, scr:TuiScreen, sb:ptr, row:int | cur:int] -> [*, sb:ptr | cur:int]
word __tui_render_row
    let scr sb r cur in
        scr TuiScreen.cols@
        let cols in
            scr TuiScreen.back@ r cols * 8 * +
            scr TuiScreen.front@ r cols * 8 * +
            0 0 cols
            let bk fr i runs gap in
                begin
                    bk i cells + fr i cells + cols i - _cells_same i+!
                    i cols >= if break end
                    # (a terminal may give a cluster another width: what is right of one then is
                    # written again)
                    runs 0 == if
                        bk i cells + cols i - _cells_or fr i cells + cols i - _cells_or bor TUI_CLUSTER band not if __TUI_GAP gap! end
                    end
                    # the run ends where the cells are the same for a while, or to the row's end
                    i 1 + let to in
                        begin
                            bk to cells + fr to cells + cols to - _cells_same let same in
                                same gap >= to same + cols >= or if break end
                                same 1 + to+!
                            end
                        again
                        # (from the start of a wide character; to the end of one)
                        while i 0 > bk i cells + @ 4294967295 band 0 == and do -1 i+! end
                        to cols < if
                            bk to cells + @ 4294967295 band 0 == if 1 to+! end
                        end
                        runs if sb "\e[" strbuf_append i 1 + strbuf_append_int 71 strbuf_append_char
                        else sb r i __tui_goto end sb!
                        1 runs!
                        while i to < do
                            bk i cells + @
                            let cell in
                                cell 4294967295 band if
                                    cell 32 shr cur != if
                                        sb cell 32 shr __tui_sgr sb!
                                        cell 32 shr cur!
                                    end
                                    bk i cells + dup to i - cur _cells_same_attr let p k in
                                        sb p k __tui_append_cells sb!
                                        fr i cells + p k cells memcpy 2drop
                                        k i+!
                                    end
                                else
                                    fr i cells + cell ! 1 i+!
                                end
                            end
                        end
                    end
                again
                sb cur
            end
        end
    end
end

# The screen's cursor as one number: its place, or -2 when it is hidden.
[* | scr:TuiScreen] -> [* | key:int]
word __tui_cursor_key
    dup TuiScreen.cshow@ if dup TuiScreen.crow@ 65536 * swap TuiScreen.ccol@ + else drop -2 end
end

# Writes to the terminal what changed on the screen since the last render
# (everything after tui_screen_new, tui_screen_resize and tui_invalidate),
# then places the cursor.
[* | scr:ptr] -> [*]
word tui_render
    let scr in
        scr TuiScreen.out@ strbuf_reset
        "\e[?25l" strbuf_append
        scr TuiScreen.full@ if "\e[0m\e[2J" strbuf_append scr 0 TuiScreen.full! end
        -1 scr TuiScreen.rows@ for j in let sb cur in scr sb j cur __tui_render_row end end drop
        scr TuiScreen.cshape@ scr TuiScreen.shape_shown@ != if
            "\e[" strbuf_append scr TuiScreen.cshape@ strbuf_append_int " q" strbuf_append
            scr dup TuiScreen.cshape@ TuiScreen.shape_shown!
        end
        # (nothing changed and the cursor where it was: nothing to write)
        dup strbuf_len 6 == scr __tui_cursor_key scr TuiScreen.shown@ == and if drop ret end
        scr dup __tui_cursor_key TuiScreen.shown!
        "\e[0m" strbuf_append
        scr TuiScreen.cshow@ if
            scr TuiScreen.crow@ scr TuiScreen.ccol@ __tui_goto "\e[?25h" strbuf_append
        end
        strbuf_str __tui_write
    end
end

# ---------------------------------------------------------------------------
#  Searching and wrapping text
# ---------------------------------------------------------------------------

# The first of the n bytes that is a or b; n when none is.
[*, addr:ptr:rsi, n:int:rcx, a:int:rax | b:int:rdx] -> [* | i:int:rdi]
:asm __tui_either {
    xor edi, edi
    movd xmm3, eax
    movd xmm4, edx
    punpcklbw xmm3, xmm3
    punpcklbw xmm4, xmm4
    pshuflw xmm3, xmm3, 0
    pshuflw xmm4, xmm4, 0
    punpcklqdq xmm3, xmm3
    punpcklqdq xmm4, xmm4
.more:
    lea r8, [rdi + 16]
    cmp r8, rcx
    jg .one
    movdqu xmm0, [rsi + rdi]
    movdqa xmm1, xmm0
    pcmpeqb xmm0, xmm3
    pcmpeqb xmm1, xmm4
    por xmm0, xmm1
    pmovmskb r9d, xmm0
    test r9d, r9d
    jnz .found
    mov rdi, r8
    jmp .more
.one:
    cmp rdi, rcx
    jge .done
    movzx r8d, byte [rsi + rdi]
    cmp r8b, al
    je .done
    cmp r8b, dl
    je .done
    inc rdi
    jmp .one
.found:
    bsf r9d, r9d
    add rdi, r9
.done:
}
;

# Where sub first occurs in the text at or after byte from, ignoring the
# case of ASCII letters: its byte index, or -1.  An empty sub is found at
# from.
[*, addr:ptr, len:int, sub:ptr, sub_len:int | from:int] -> [* | index:int]
word tui_find_ci
    let s n t tn from in
        from 0 max let i in
            tn 0 <= if i n tn - <= if i else -1 end ret end
            n tn - 1 + t u8@ dup dup 32 bor 97 - 26 u< if 32 bxor end let ends a b in
                while i ends < do
                    s i + ends i - a b __tui_either i+!
                    i ends >= if break end
                    s i + tn t tn strcasecmp 0 == if i ret end
                    1 i+!
                end
            end
        end
        -1
    end
end

# Whether the text holds sub, ignoring the case of ASCII letters.
[*, addr:ptr, len:int, sub:ptr | sub_len:int] -> [* | bool]
word tui_has_ci? 0 tui_find_ci 0 >= end

# The spaces a line starts with, and the indentation its wrapped rows
# get: those spaces, and two more after a "- " or "* " list mark.
[*, addr:ptr, start:int | end:int] -> [*, lead:any | indent:any]
word __tui_indent
    let s ls le in
        0 while ls over + le < and-if s ls + over + u8@ 32 == end do 1 + end
        dup
        ls over + 1 + le < if
            s ls + over + u8@ is? [45 | 42]
            s ls + 2 pick + 1 + u8@ 32 == and if 2 + end
        end
    end
end

# The end of a row with the spaces at its end left out.
[*, addr:ptr, start:int | end:int] -> [* | end:int]
word __tui_row_end
    let s at e in
        e while dup at > and-if s over + 1 - u8@ 32 == end do 1 - end
    end
end

# Adds the rows of the line between start and end (byte offsets in the
# text at addr), wrapped to width columns, to the rows (start, length,
# indentation: three cells each).
[*, rows:ptr, addr:ptr, start:int, end:int | width:int] -> [* | rows:ptr]
word __tui_wrap_line
    let rows s ls le w in
        s ls + le ls - tui_width w <= if
            rows ls da_push le ls - da_push 0 da_push ret
        end
        s ls le __tui_indent
        dup w 2 / > if drop 0 end
        ls 0
        let lead ind at cont in
            while at le < do
                cont if
                    while at le < and-if s at + u8@ 32 == end do 1 at+! end
                    at le >= if break end
                end
                w cont if ind - end 1 max
                at -1 0
                let avail p sp col in
                    while p le < do
                        s p + le p - __tui_plain avail col - min let k in
                            k if
                                # (the last space among them, as below)
                                p k + 1 - let q in
                                    while q p >= and-if s q + u8@ 32 != end do -1 q+! end
                                    q p >= q at > and q ls lead + > and if q sp! end
                                end
                                k p+! k col+!
                                continue
                            end
                        end
                        s p + le p - utf8_decode drop
                        s p + le p - grapheme_len
                        let c size in
                            s p + size grapheme_width
                            let cw in
                                c 32 == p at > and p ls lead + > and if p sp! end
                                col cw + avail > if break end
                                cw col+!
                                size p+!
                            end
                        end
                    end
                    p le >= if
                        le p!
                    elif sp 0 >= if
                        sp p!
                    elif p at == if
                        s p + le p - grapheme_len p+!
                    end
                    rows at da_push s at p __tui_row_end at - da_push
                    cont if ind else 0 end da_push rows!
                    p at!
                end
                1 cont!
            end
        end
        rows
    end
end

# Appends n spaces.
[*, sb:ptr | n:int] -> [* | sb:ptr]
word _tui_spaces 0 max for 32 strbuf_append_char end end

# The rows the text takes wrapped to width columns: each line (the text
# split at newlines) as it is when it fits, else broken at spaces (a word
# longer than a row is broken where the row ends), its rows after the first
# indented as it is (and past a "- " or "* " list mark).  The rows are a
# dyn_arr of three cells each: a row's start (a byte offset in the text),
# its length, and the spaces before it; free it with da_free.  A newline
# at the end does not start another line; an empty text is one empty row.
[*, addr:ptr, len:int | width:int] -> [* | own rows:ptr]
word tui_wrap
    0 let s n w at in
        n 0 > if s n + 1 - u8@ 10 == if -1 n+! end end
        64 da_new
        begin
            s at + n at - 10 index_of_byte
            dup 0 < if drop n else at + end
            let e in
                s at e w 1 max __tui_wrap_line
                e 1 + at!
            end
            at n > if break end
        again
    end
end

# The text wrapped to width columns (see tui_wrap), its rows joined by
# newlines, as a new string.
[*, addr:ptr, len:int | width:int] -> [*, own addr:ptr | len:int]
word tui_wrap_text
    let s n w in
        s n w tui_wrap
        let rows in
            n 64 + strbuf_new
            rows da_len 3 / for j in
                j 3 *
                let i in
                    i 0 > if 10 strbuf_append_char end
                    rows i 2 + da_get _tui_spaces
                    s rows i da_get + rows i 1 + da_get strbuf_append
                end
            end
            rows da_free
            strbuf_detach
        end
    end
end

# ---------------------------------------------------------------------------
#  Bars, tabs, hints, boxes
# ---------------------------------------------------------------------------

# Fills the row with the attribute and draws the text at its start (a
# title bar, a status line).
[*, scr:ptr, row:int, addr:ptr, len:int | attr:int] -> [*]
word tui_bar
    let scr r s n a in
        scr r 0 1 scr tui_cols 32 a tui_fill
        scr r 0 s n a tui_put drop
    end
end

# Draws key hints: items two spaces apart ("q quit  / search  Enter
# open"), each item's first word (its key) in key_attr and the rest in
# attr, up to column maxcol.  The column after the text.
[*, scr:ptr, row:int, col:int, addr:ptr, len:int, key_attr:int, attr:int | maxcol:int] -> [* | col:int]
word tui_hints
    0 let scr r c_ s n ka a mx at in
        while at n < do
            s n "  " at index_of_from
            dup 0 < if drop n end
            let e in
                at 0 > if scr r c_ "  " a mx tui_put_clip c_! end
                s at + e at - 32 str_cut
                let ha hn ta tn found in
                    scr r c_ ha hn ka mx tui_put_clip c_!
                    found if
                        scr r c_ " " a mx tui_put_clip
                        scr r rot ta tn a mx tui_put_clip c_!
                    end
                end
                e 2 + at!
            end
        end
        c_
    end
end

# Draws a tab bar: each name of the string list as " NAME ", one space
# apart, the active one (an index) in active_attr and the others in attr.
# The column after the last.
[*, scr:TuiScreen, row:int, col:int, names:ptr, active:int, attr:int | active_attr:int] -> [* | col:int]
word tui_tabs
    let scr r c_ names act a aa in
        names strlist_len for i in
            i 0 > if 1 c_+! end
            i act == if aa else a end
            let ta in
                scr r c_ " " ta tui_put
                scr r rot names i strlist_get ta tui_put
                scr r rot " " ta tui_put c_!
            end
        end
        c_
    end
end

# The tab of a bar tui_tabs drew from column col that column x is in, or
# -1.
[*, names:ptr, col:int | x:int] -> [* | index:int]
word tui_tab_at
    let names c_ x in
        names strlist_len for i in
            names i strlist_get tui_width 2 +
            let w in
                x c_ >= x c_ w + < and if i ret end
                w 1 + c_+!
            end
        end
        -1
    end
end

# Draws a frame in the attribute with the title in its top edge (none for
# an empty one), and clears what is inside it.
[*, scr:ptr, row:int, col:int, height:int, width:int, addr:ptr, len:int | attr:int] -> [*]
word tui_box
    let scr r c h w s n a in
        h 2 < w 2 < or if ret end
        scr r c h w 32 a tui_fill
        scr r c 9484 a tui_set
        scr r c w + 1 - 9488 a tui_set
        scr r h + 1 - c 9492 a tui_set
        scr r h + 1 - c w + 1 - 9496 a tui_set
        scr r c 1 + 1 w 2 - 9472 a tui_fill
        scr r h + 1 - c 1 + 1 w 2 - 9472 a tui_fill
        scr r 1 + c h 2 - 1 9474 a tui_fill
        scr r 1 + c w + 1 - h 2 - 1 9474 a tui_fill
        n 0 > if
            scr r c 2 + " " a c w + 2 - tui_put_clip
            scr r rot s n a TUI_BOLD bor c w + 3 - tui_put_clip
            scr r rot " " a c w + 2 - tui_put_clip drop
        end
    end
end

# A box over what is drawn there (tui_box: the frame, the title, the
# inside cleared), with a shadow of dimmed cells below and to its right.
[*, scr:ptr, row:int, col:int, height:int, width:int, addr:ptr, len:int | attr:int] -> [*]
word tui_popup
    let scr r c h w ta tn a in
        scr r c h w ta tn a tui_box
        scr r h + c 1 + w TUI_DIM tui_attr_range
        h 1 - for j in
            j scr swap r + 1 + c w + 1 TUI_DIM tui_attr_range
        end
    end
end

# Splits a span of rows or columns in two, gap between them: the first
# at long (a negative at: the second -at long), each part at least 0.
[*, start:int, size:int, at:int | gap:int] -> [*, start1:int, size1:int, start2:int | size2:int]
word tui_split
    let st n at gap in
        at 0 < if n at + gap - else at end
        0 max n min
        let a in
            st a
            st a + gap + n st + min
            n a - gap - 0 max
        end
    end
end

# That percent of the size, rounded down.
[*, size:int | percent:int] -> [* | n:int]
word tui_percent * 100 / end

# A horizontal line (─) of the width.
[*, scr:ptr, row:int, col:int, width:int | attr:int] -> [*]
word tui_hline let scr r c w a in scr r c 1 w 9472 a tui_fill end end

# A vertical line (│) of the height.
[*, scr:ptr, row:int, col:int, height:int | attr:int] -> [*]
word tui_vline let scr r c h a in scr r c h 1 9474 a tui_fill end end

# Where a popup of that size goes for the cell (row, col), as completion
# menus go: on the row below it, or above it when it does not fit there,
# moved left to fit the screen.
[*, scr:ptr, row:int, col:int, height:int | width:int] -> [*, row:int | col:int]
word tui_menu_place
    let scr r c h w in
        r 1 + h + scr tui_rows <= if r 1 + else r h - 0 max end
        c scr tui_cols w - min 0 max
    end
end

# Draws a scroll bar down the column: the track, and the thumb where the
# rows shown (from row top of total) are.
[*, scr:ptr, row:int, col:int, height:int, top:int, total:int | shown:int] -> [*]
word tui_scrollbar
    let scr r c h top total shown in
        total shown <= h 1 < or if ret end
        h shown * total / 1 max h min
        let size in
            h size - top * total shown - 1 max / 0 max h size - min
            let pos in
                h for i in
                    i pos >= i pos size + < and if
                        scr r i + c 9475 0 tui_set
                    else
                        scr r i + c 9474 TUI_DIM tui_set
                    end
                end
            end
        end
    end
end

# ---------------------------------------------------------------------------
#  A list
# ---------------------------------------------------------------------------
#
# A list widget is a selection in count items and the first one shown;
# the program draws the items (tui_list_draw calls a word for each row):
#
#   [*, scr:any, row:int, col:int, width:int, index:int | selected:any] -> [*]
#   word draw-item
#       if TUI_REVERSE else 0 end
#       let scr r c w i a in scr r c i item-name a w tui_put_pad end
#   end
#
#   tui_list_new dup 100 tui_list_set_count
#   ... dup scr 1 0 20 80 &draw-item tui_list_draw
#   ... dup key tui_list_key ...

struct TuiList
    field count
    field sel
    field top
    field row                   # where it was drawn last
    field col
    field height
    field width
end

# A list of no items (free it with tui_list_free).
[*] -> [* | own lst:ptr]
word tui_list_new TuiList.size alloc dup 1 TuiList.height! end

# Frees the list.
[* | own lst:ptr] -> [*]
word tui_list_free TuiList.size free end

# The number of items.
[* | lst:TuiList] -> [* | n:int]
word tui_list_count TuiList.count@ end

# The selected item (0 when there are none).
[* | lst:ptr] -> [* | index:int]
word tui_list_sel TuiList.sel@ end

# The first item shown.
[* | lst:TuiList] -> [* | index:int]
word tui_list_top TuiList.top@ end

# The rows the list took when it was drawn last.
[* | lst:TuiList] -> [* | rows:int]
word tui_list_height TuiList.height@ end

# Keeps the selection among the items.
[* | lst:TuiList] -> [*]
word __tui_list_clamp
    dup dup TuiList.sel@ over TuiList.count@ 1 - min 0 max TuiList.sel! drop
end

# Sets the number of items (the selection stays where it was, or on the
# last item).
[*, lst:ptr | n:int] -> [*]
word tui_list_set_count
    over swap 0 max TuiList.count! __tui_list_clamp
end

# Selects an item (kept among the items).
[*, lst:ptr | index:int] -> [*]
word tui_list_select over swap TuiList.sel! __tui_list_clamp end

# Makes an item the first one shown (the next draw keeps the selection in
# view).
[*, lst:TuiList | index:int] -> [*]
word tui_list_set_top 0 max TuiList.top! end

# Moves the selection for Up, Down, PgUp, PgDn, Home, End and the wheel,
# and selects the item clicked: 1 then, 2 for a click on the item already
# selected (open it), 0 for another key.
[*, lst:ptr | key:int] -> [* | result:int]
word tui_list_key
    let l k in
        l TuiList.sel@ l TuiList.height@ 1 max
        let s h in
            k TUI_KEY_UP == if l s 1 - tui_list_select 1 ret end
            k TUI_KEY_DOWN == if l s 1 + tui_list_select 1 ret end
            k TUI_KEY_PGUP == if l s h - tui_list_select 1 ret end
            k TUI_KEY_PGDN == if l s h + tui_list_select 1 ret end
            k TUI_KEY_HOME == if l 0 tui_list_select 1 ret end
            k TUI_KEY_END == if l l TuiList.count@ tui_list_select 1 ret end
            k TUI_KEY_WHEEL_UP == if l s 3 - tui_list_select 1 ret end
            k TUI_KEY_WHEEL_DOWN == if l s 3 + tui_list_select 1 ret end
            k TUI_KEY_CLICK == if
                tui_mouse_row l TuiList.row@ - tui_mouse_col l TuiList.col@ -
                let y x in
                    y 0 < y h >= or x 0 < or x l TuiList.width@ >= or if 0 ret end
                    l TuiList.top@ y +
                    let i in
                        i l TuiList.count@ >= if 0 ret end
                        i s == if 2 ret end
                        l i tui_list_select 1
                    end
                end
                ret
            end
            0
        end
    end
end

# Draws the list in the rectangle: the items shown (the selection kept in
# view) by the word at drawer, [*, scr:any, row:int, col:int, width:int, index:int | selected:any] -> [*] (which should fill the width), empty rows cleared, and a scroll
# bar in the last column when not every item fits (the items get one
# column less then).
[*, lst:ptr, scr:ptr, row:int, col:int, height:int, width:int | drawer:ptr] -> [*]
word tui_list_draw
    let l scr r c h w f in
        l r TuiList.row! l c TuiList.col! l h 1 max TuiList.height! l w TuiList.width!
        l __tui_list_clamp
        l TuiList.sel@ l TuiList.top@ l TuiList.count@ h 1 max
        let s top n hh in
            s top < if s top! end
            s top hh + >= if s hh - 1 + top! end
            top n hh - min 0 max top!
            l top TuiList.top!
            n hh > if w 1 - else w end
            let iw in
                h for i in
                    top i +
                    let idx in
                        idx n < if
                            scr r i + c iw idx idx s == f call
                        else
                            scr r i + c 1 iw 32 0 tui_fill
                        end
                    end
                end
                n hh > if scr r c w + 1 - h top n hh tui_scrollbar end
            end
        end
    end
end

# A completion menu for the cell (row, col): the strings of the strlist
# (str.sl) in a popup placed by tui_menu_place, ten rows at most, the
# list's selection in sel_attr; tui_list_key moves it.
global __tui_menu_items
global __tui_menu_attr
global __tui_menu_sel_attr

[*, scr:ptr, row:int, col:int, width:int, index:int | selected:any] -> [*]
word __tui_menu_item
    let scr r c w i sel in
        sel if __tui_menu_sel_attr @ else __tui_menu_attr @ end
        let a in
            scr r c " " a 1 tui_put_pad
            scr r c 1 + __tui_menu_items @ i strlist_get a w 1 - tui_put_pad
        end
    end
end

[*, lst:ptr, scr:ptr, row:int, col:int, items:ptr, attr:int | sel_attr:any] -> [*]
word tui_menu_draw
    let l scr r c items a sa in
        items strlist_len
        let n in
            n 0 == if ret end
            l n tui_list_set_count
            0 n for j in j items swap strlist_get tui_width max end 2 +
            let iw in
                n 10 min 2 + iw 2 + scr tui_cols min
                let h w in
                    scr r c h w tui_menu_place
                    let mr mc in
                        scr mr mc h w "" a tui_box
                        __tui_menu_items items ! __tui_menu_attr a ! __tui_menu_sel_attr sa !
                        l scr mr 1 + mc 1 + h 2 - w 2 - &__tui_menu_item tui_list_draw
                    end
                end
            end
        end
    end
end

# ---------------------------------------------------------------------------
#  A text view
# ---------------------------------------------------------------------------
#
# A view holds lines of text, each in an attribute, and shows them
# wrapped to its width from a row on (tui_view_top), with a scroll bar
# and, when tui_view_highlight gave it a text, that text highlighted:
#
#   tui_view_new
#   dup "Title" TUI_BOLD tui_view_add
#   dup long-text 0 tui_view_add            # (newlines start lines)
#   ... dup scr 2 0 20 80 tui_view_draw
#   ... dup key tui_view_key ...

struct TuiView
    field text                  # a strbuf of every line's bytes
    field lines                 # a dyn_arr: offset, length, attribute of each line
    field rows                  # a dyn_arr: line, offset, length, indentation of each row
    field wrapw                 # the width the rows are wrapped to (-1: none yet)
    field top
    field height
    field goto                  # a line to scroll to at the next draw, or -1
    field needle                # a strbuf: the text highlighted
    field hlattr
    field found                 # the row the last tui_view_find found, or -1
    field spans                 # a dyn_arr: line, offset, length, attribute of each span (tui_view_span)
    field spans_mixed bool      # some are not in the order of their lines
end

# An empty view (free it with tui_view_free).
[*] -> [* | own view:ptr]
word tui_view_new
    TuiView.size alloc
    dup 1024 strbuf_new TuiView.text!
    dup 96 da_new TuiView.lines!
    dup 128 da_new TuiView.rows!
    dup -1 TuiView.wrapw!
    dup -1 TuiView.goto!
    dup 1 TuiView.height!
    dup 32 strbuf_new TuiView.needle!
    dup TUI_REVERSE TuiView.hlattr!
    dup -1 TuiView.found!
    dup 16 da_new TuiView.spans!
end

# Frees the view.
[* | own view:ptr] -> [*]
word tui_view_free
    dup TuiView.text@ strbuf_free
    dup TuiView.lines@ da_free
    dup TuiView.rows@ da_free
    dup TuiView.needle@ strbuf_free
    dup TuiView.spans@ da_free
    TuiView.size free
end

# Removes every line and scrolls to the top (the highlight stays).
[* | view:ptr] -> [*]
word tui_view_clear
    dup TuiView.text@ strbuf_reset drop
    dup TuiView.lines@ da_clear drop
    dup TuiView.rows@ da_clear drop
    dup 0 TuiView.spans_mixed!
    dup TuiView.spans@ da_clear drop
    dup -1 TuiView.wrapw!
    dup 0 TuiView.top!
    dup -1 TuiView.goto!
    -1 TuiView.found!
end

# Adds the text in the attribute: a line, or one for each part of it
# between newlines (tabs become spaces, tui_expand_tabs).
[*, view:ptr, addr:ptr, len:int | attr:any] -> [*]
word tui_view_add
    let v s n a in
        s n tui_expand_tabs
        let ea en in
            ea en lines
            let parts in
                parts strlist_len 0 == if parts ea 0 strlist_push parts! end
                parts strlist_len for j in
                    j parts swap strlist_get
                    let pa pn in
                        v TuiView.lines@ v TuiView.text@ strbuf_len da_push pn da_push a da_push
                        v swap TuiView.lines!
                        v TuiView.text@ pa pn strbuf_append v swap TuiView.text!
                    end
                end
                parts strlist_free
            end
            ea en str_free
        end
        v -1 TuiView.wrapw!
    end
end

# Draws len bytes of a line from the byte offset (after tabs became
# spaces) in the attribute: a span of syntax colour, a link (the highlight
# goes over it).
[*, view:ptr, line:int, offset:int, len:int | attr:int] -> [*]
word tui_view_span
    let v l o n a in
        v TuiView.spans@ da_len let had in
            had and-if v TuiView.spans@ had 4 - da_get l > end if v 1 TuiView.spans_mixed! end
        end
        v TuiView.spans@ l da_push o da_push n da_push a da_push v swap TuiView.spans!
    end
end

# Removes the spans (the lines stay).
[* | view:TuiView] -> [*]
word tui_view_span_clear
    dup 0 TuiView.spans_mixed!
    TuiView.spans@ da_clear drop
end

# How many of the n records of 4 cells come before the first whose first cell is line, or
# more (they are in its order).
[*, recs:ptr, n:int | line:int] -> [* | i:int]
word __tui_first_of
    0 let recs n line lo in
        while lo n < do
            lo n + 2 / let mid in
                recs mid 32 * + @ line < if mid 1 + lo! else mid n! end
            end
        end
        lo
    end
end

# The spans of the line over a row drawn from col: the row's bytes, from
# byte from of the line.
[*, view:TuiView, scr:ptr, row:int, col:int, line:int, from:int, addr:ptr | len:int] -> [*]
word __tui_view_spans_row
    let v scr r c l f s n in
        v TuiView.spans@
        v TuiView.spans_mixed@ let mixed in
            dup mixed if drop 0 else dup da_data swap da_len 4 / l __tui_first_of end mixed
        end
        let sp first mixed in
            first sp da_len 4 / range k in
                k 4 *
                let j in
                    sp j da_get l > mixed not and if break end
                    sp j da_get l == if
                        sp j 1 + da_get f - 0 max
                        sp j 1 + da_get sp j 2 + da_get + f - n min
                        let a b in
                            a b < if
                                scr r c s a tui_width + s a + b a - tui_width
                                sp j 3 + da_get tui_attr_range
                            end
                        end
                    end
                end
            end
        end
    end
end

# The lines added.
[* | view:ptr] -> [* | n:int]
word tui_view_line_count TuiView.lines@ da_len 3 / end

# The rows the lines took when the view was drawn last.
[* | view:TuiView] -> [* | n:int]
word tui_view_rows TuiView.rows@ da_len 4 / end

# The first row shown.
[* | view:ptr] -> [* | row:int]
word tui_view_top TuiView.top@ end

# The rows the view took when it was drawn last.
[* | view:TuiView] -> [* | rows:int]
word tui_view_height TuiView.height@ end

# Scrolls so that the row is the first one shown, kept in the rows of the
# last draw (and in range again at the next draw).
[*, view:ptr | row:int] -> [*]
word tui_view_set_top
    let v t in
        v t v tui_view_rows v TuiView.height@ - min 0 max TuiView.top!
    end
end

# Scrolls so that the line (from 0) is the first one shown, at the next
# draw.
[*, view:TuiView | line:int] -> [*]
word tui_view_goto TuiView.goto! end

# Highlights each place the text occurs (ignoring the case of ASCII
# letters) in the attribute; an empty text, none.
[*, view:TuiView, addr:ptr, len:int | attr:int] -> [*]
word tui_view_highlight
    let v s n a in
        v TuiView.needle@ strbuf_reset s n strbuf_append drop
        v a TuiView.hlattr!
        v -1 TuiView.found!
    end
end

# Wraps the lines to the width (the rows), unless they are already.
[*, view:TuiView | width:int] -> [*]
word __tui_view_wrap
    let v w in
        v TuiView.wrapw@ w == if ret end
        v w TuiView.wrapw!
        v TuiView.rows@ da_clear
        v TuiView.text@ strbuf_data
        let rows base in
            64 da_new
            let wr in
                v tui_view_line_count for i in
                    v TuiView.lines@ i 3 * da_get v TuiView.lines@ i 3 * 1 + da_get
                    let off len in
                        wr da_clear base off + 0 len w __tui_wrap_line wr!
                        wr da_len 3 / for k in
                            k 3 *
                            let j in
                                rows i da_push wr j da_get off + da_push
                                wr j 1 + da_get da_push wr j 2 + da_get da_push rows!
                            end
                        end
                    end
                end
                wr da_free
            end
            v rows TuiView.rows!
        end
    end
end

# Scrolls to the next row (dir 1) or the one before (-1) that holds the
# highlighted text, from the one found last or the rows shown, round to
# the other end: 1 when there is one (it is shown third from the top).
# The rows are those of the last draw.
[*, view:TuiView | dir:int] -> [* | found:int]
word tui_view_find
    let v d in
        v TuiView.needle@ strbuf_str
        v tui_view_rows
        let na nn n in
            nn 0 == n 0 == or if 0 ret end
            v TuiView.found@ dup 0 < if
                drop v TuiView.top@ d 0 > if 1 - else v TuiView.height@ + end
            end
            let at in
                n for
                    at d + n + n % at!
                    v TuiView.rows@ at 4 * 1 + da_get v TuiView.text@ strbuf_data +
                    v TuiView.rows@ at 4 * 2 + da_get
                    na nn tui_has_ci? if
                        v at TuiView.found!
                        v at 2 - tui_view_set_top
                        1 ret
                    end
                end
                0
            end
        end
    end
end

# Scrolls for Up, Down, PgUp, PgDn, Home, End and the wheel: 1 then, else
# 0.
[*, view:ptr | key:int] -> [* | handled:int]
word tui_view_key
    let v k in
        v TuiView.top@ v TuiView.height@ 1 max
        let t h in
            k TUI_KEY_UP == if v t 1 - tui_view_set_top 1 ret end
            k TUI_KEY_DOWN == if v t 1 + tui_view_set_top 1 ret end
            k TUI_KEY_PGUP == if v t h 1 - 1 max - tui_view_set_top 1 ret end
            k TUI_KEY_PGDN == if v t h 1 - 1 max + tui_view_set_top 1 ret end
            k TUI_KEY_HOME == if v 0 tui_view_set_top 1 ret end
            k TUI_KEY_END == if v 1000000000 tui_view_set_top 1 ret end
            k TUI_KEY_WHEEL_UP == if v t 3 - tui_view_set_top 1 ret end
            k TUI_KEY_WHEEL_DOWN == if v t 3 + tui_view_set_top 1 ret end
            0
        end
    end
end

# Highlights the needle's places in a row drawn from col.
[*, view:TuiView, scr:ptr, row:int, col:int, addr:ptr | len:int] -> [*]
word __tui_view_hl_row
    0 let v scr r c s n at in
        v TuiView.needle@ strbuf_str
        let na nn in
            nn 0 == if ret end
            begin
                s n na nn at tui_find_ci
                dup 0 < if drop ret end
                let m in
                    scr r c s m tui_width + s m + nn tui_width v TuiView.hlattr@ tui_attr_range
                    m nn + at!
                end
            again
        end
    end
end

# Draws the view in the rectangle: its rows from tui_view_top on (kept in
# range), wrapped to width - 1, the last column a scroll bar when not every
# row fits.
[*, view:ptr, scr:ptr, row:int, col:int, height:int | width:int] -> [*]
word tui_view_draw
    let v scr r c h w in
        v w 1 - 1 max __tui_view_wrap
        v h 1 max TuiView.height!
        v tui_view_rows
        let n in
            v TuiView.goto@ dup 0 >= if
                v TuiView.rows@ da_data n rot __tui_first_of v swap TuiView.top!
                v -1 TuiView.goto!
            else
                drop
            end
            v v TuiView.top@ n h 1 max - min 0 max TuiView.top!
            v TuiView.top@
            let top in
                scr r c h w 32 0 tui_fill
                h for i in
                    top i + dup n < if
                        4 * v TuiView.rows@ swap
                        let rows at in
                            rows at 1 + da_get v TuiView.text@ strbuf_data +
                            rows at 2 + da_get
                            rows at 3 + da_get c +
                            v TuiView.lines@ rows at da_get 3 * 2 + da_get
                            let s len x a in
                                scr r i + x s len a c w + 1 - tui_put_clip drop
                                v TuiView.spans@ da_len if
                                    rows at da_get
                                    let l in
                                        v scr r i + x l
                                        rows at 1 + da_get v TuiView.lines@ l 3 * da_get -
                                        s len __tui_view_spans_row
                                    end
                                end
                                v scr r i + x s len __tui_view_hl_row
                            end
                        end
                    else
                        drop
                    end
                end
                scr r c w + 1 - h top n h tui_scrollbar
            end
        end
    end
end

# ---------------------------------------------------------------------------
#  A text input
# ---------------------------------------------------------------------------
#
# A one-line text input: its text, the cursor (a byte offset in it), and
# the first column shown when the text is wider than the input.  It edits
# as a shell's line editor does: Left, Right, Home, End (and Ctrl-B,
# Ctrl-F, Ctrl-A, Ctrl-E), Backspace, Delete (Ctrl-D), Ctrl-U (to the
# start), Ctrl-K (to the end), Ctrl-W (the word before the cursor).

const TUI_INPUT_IGNORED 0       # a key the input does not use
const TUI_INPUT_CHANGED 1       # the text changed
const TUI_INPUT_MOVED 2         # the cursor moved
const TUI_INPUT_SUBMIT 3        # Enter
const TUI_INPUT_CANCEL 4        # Esc

struct TuiInput
    field sb
    field cur
    field scroll
end

# An empty input (free it with tui_input_free).
[*] -> [* | own inp:ptr]
word tui_input_new
    TuiInput.size alloc dup 64 strbuf_new TuiInput.sb!
end

# Frees the input.
[* | own inp:ptr] -> [*]
word tui_input_free dup TuiInput.sb@ strbuf_free TuiInput.size free end

# The text (valid until it changes).
[* | inp:ptr] -> [*, addr:ptr in inp | len:int]
word tui_input_text TuiInput.sb@ strbuf_str end

# The cursor's byte offset in the text.
[* | inp:ptr] -> [* | offset:int]
word tui_input_cursor TuiInput.cur@ end

# Sets the text (a copy), the cursor at its end.
[*, inp:ptr, addr:ptr | len:int] -> [*]
word tui_input_set
    let inp s n in
        inp TuiInput.sb@ strbuf_reset s n strbuf_append drop
        inp n TuiInput.cur!
        inp 0 TuiInput.scroll!
    end
end

# Removes n bytes from the buffer at at.
[*, sb:ptr, at:int | n:int] -> [*]
word __tui_sb_delete
    let sb at n in
        n 0 <= if ret end
        sb strbuf_data at + dup n + sb strbuf_len at - n - memmove
        sb sb strbuf_len n - strbuf_truncate drop
    end
end

# The start of the grapheme cluster before byte at (0 at the start).
[*, addr:ptr | at:int] -> [* | at:int]
word __tui_prev_cp
    let s at in
        at 0 <= if 0 ret end
        0
        let p in
            while p s + at p - grapheme_len p + at < do
                s p + at p - grapheme_len p+!
            end
            p
        end
    end
end

# The start of the grapheme cluster after the one at byte at (len at the
# end).
[*, addr:ptr, len:int | at:int] -> [* | at:int]
word __tui_next_cp
    let s n at in
        at n >= if n ret end
        s at + n at - grapheme_len at +
    end
end

# The start of the word before the place in the text.
[*, cur:int | s:ptr] -> [* | cur2:int]
word __tui_word_left
    let cur s in
        cur
        while dup 0 > and-if s over + 1 - u8@ 32 == end do 1 - end
        while dup 0 > and-if s over + 1 - u8@ 32 != end do 1 - end
    end
end

# Edits the text for the key: TUI_INPUT_CHANGED, TUI_INPUT_MOVED,
# TUI_INPUT_SUBMIT (Enter), TUI_INPUT_CANCEL (Esc) or TUI_INPUT_IGNORED.
# A printable character (without Ctrl or Alt) is inserted at the cursor.
[*, inp:ptr | key:int] -> [* | result:int]
word tui_input_key
    let inp k in
        inp TuiInput.sb@ inp TuiInput.cur@
        let sb cur in
            sb strbuf_str
            let s n in
                k TUI_KEY_ENTER == if TUI_INPUT_SUBMIT ret end
                k TUI_KEY_ESC == if TUI_INPUT_CANCEL ret end
                k is? [TUI_KEY_LEFT | 2] if inp s cur __tui_prev_cp TuiInput.cur! TUI_INPUT_MOVED ret end
                k is? [TUI_KEY_RIGHT | 6] if inp s n cur __tui_next_cp TuiInput.cur! TUI_INPUT_MOVED ret end
                k is? [TUI_KEY_HOME | 1] if inp 0 TuiInput.cur! TUI_INPUT_MOVED ret end
                k is? [TUI_KEY_END | 5] if inp n TuiInput.cur! TUI_INPUT_MOVED ret end
                # (Shift or Ctrl with Left, Right: a word back, forward)
                k TUI_KEY_LEFT TUI_MOD_SHIFT bor == k TUI_KEY_LEFT TUI_MOD_CTRL bor == or if
                    cur s __tui_word_left
                    inp swap TuiInput.cur! TUI_INPUT_MOVED ret
                end
                k TUI_KEY_RIGHT TUI_MOD_SHIFT bor == k TUI_KEY_RIGHT TUI_MOD_CTRL bor == or if
                    cur
                    while dup n < and-if s over + u8@ 32 != end do 1 + end
                    while dup n < and-if s over + u8@ 32 == end do 1 + end
                    inp swap TuiInput.cur! TUI_INPUT_MOVED ret
                end
                k TUI_KEY_BACKSPACE == if
                    cur 0 == if TUI_INPUT_IGNORED ret end
                    s cur __tui_prev_cp
                    let p in
                        sb p cur p - __tui_sb_delete inp p TuiInput.cur!
                    end
                    TUI_INPUT_CHANGED ret
                end
                k is? [TUI_KEY_DELETE | 4] if
                    cur n >= if TUI_INPUT_IGNORED ret end
                    sb cur s n cur __tui_next_cp cur - __tui_sb_delete
                    TUI_INPUT_CHANGED ret
                end
                k 21 == if
                    sb 0 cur __tui_sb_delete inp 0 TuiInput.cur! TUI_INPUT_CHANGED ret
                end
                k 11 == if
                    sb cur n cur - __tui_sb_delete TUI_INPUT_CHANGED ret
                end
                k 23 == if
                    cur s __tui_word_left
                    let p in
                        sb p cur p - __tui_sb_delete inp p TuiInput.cur!
                    end
                    TUI_INPUT_CHANGED ret
                end
                k is? [32..1114111] k 127 != and if
                    8 blk_alloc
                    let buf in
                        buf k utf8_encode
                        let bn in
                            sb cur buf bn strbuf_insert drop
                            inp cur bn + TuiInput.cur!
                        end
                        buf 8 blk_free
                    end
                    TUI_INPUT_CHANGED ret
                end
                TUI_INPUT_IGNORED
            end
        end
    end
end

# Draws the input in width cells of the row (the text scrolled so that the
# cursor is in view) and places the screen's cursor on it.
[*, inp:ptr, scr:ptr, row:int, col:int, width:int | attr:int] -> [*]
word tui_input_draw
    let inp scr r c w a in
        inp tui_input_text
        let s n in
            s inp TuiInput.cur@ tui_width
            let cw in
                cw inp TuiInput.scroll@ - w 1 - > if inp cw w 1 - - TuiInput.scroll! end
                cw inp TuiInput.scroll@ < if inp cw TuiInput.scroll! end
                scr r c 1 w 32 a tui_fill
                # (the text from the first column shown: what is before it skipped)
                0 0
                let at x in
                    while at n < x inp TuiInput.scroll@ < and do
                        s at + n at - grapheme_len
                        let size in
                            s at + size grapheme_width x+! size at+!
                        end
                    end
                    scr r c x inp TuiInput.scroll@ - + s at + n at - a c w + tui_put_clip drop
                end
                scr r c cw + inp TuiInput.scroll@ - tui_cursor
            end
        end
    end
end
