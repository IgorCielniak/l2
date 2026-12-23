# tui - full-screen terminal programs: raw keyboard and mouse input, a
# screen of styled cells drawn with as little output as it takes, and
# widgets (a list with a selection, a scrolling text view that wraps, a
# one-line text input, tabs, bars of key hints, boxes, popups, a
# completion menu)
#
#   import ../libs/tui.sl                     # (from tools/; libs/tui.sl)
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
# Ctrl-I apart from Tab, Esc from Alt).  libs/tui_ev.sl gives the keys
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
# with their _draw word.
#
# tui_init installs handlers for SIGWINCH (the next tui_read_key gives
# TUI_KEY_RESIZE) and for SIGTERM, SIGHUP, SIGINT and SIGQUIT, which
# restore the terminal and end the program (128 + the signal), and for the
# faults (SIGSEGV, SIGBUS, SIGFPE, SIGILL), which restore it (on an
# alternate signal stack, so also after a native stack overflow), run the
# tui_on_crash word, and then end the program with the signal as they
# would without a handler.  Raw mode
# turns off the keys' signals: Ctrl-C reads as 3 and Ctrl-Z as 26
# (tui_suspend stops the program as Ctrl-Z would).

import stdlib.sl
import str.sl
import strbuf.sl
import dyn_arr.sl
import gvars.sl
import process.sl
import termios.sl
import term.sl
import encoding.sl
import unicode.sl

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

#tui_ctrl [* | char] -> [* | key]
# The key Ctrl and the letter give (97 tui_ctrl, Ctrl-A, is 1); upper case
# letters give the same.
word tui_ctrl 31 band end

#tui_key_base [* | key] -> [* | key]
# The key without its modifiers (TUI_MOD_SHIFT, TUI_MOD_ALT, TUI_MOD_CTRL).
word tui_key_base 16777215 band end

#tui_mouse_row [*] -> [* | row]
# The row of the last TUI_KEY_CLICK (from 0).
word tui_mouse_row __tui_mrow @ end

#tui_mouse_col [*] -> [* | col]
# The column of the last TUI_KEY_CLICK (from 0).
word tui_mouse_col __tui_mcol @ end

#tui_mouse_button [*] -> [* | button]
# The button of the last mouse event: 0 left, 1 middle, 2 right.
word tui_mouse_button __tui_mbutton @ end

#__tui_mods [* | param] -> [* | mods]
# The modifier bits of a CSI parameter (2 Shift, 3 Alt, 5 Ctrl, sums of
# them less one).
word __tui_mods
    1 - dup 0 <= if drop 0 ret end
    0
    over 1 band if TUI_MOD_SHIFT bor end
    over 2 band if TUI_MOD_ALT bor end
    swap 4 band if TUI_MOD_CTRL bor end
end

#__tui_tilde_key [* | param] -> [* | key]
# The key of ESC [ param ~ (TUI_KEY_NONE for one this does not know).
word __tui_tilde_key
    with p in
        p @ 1 == p @ 7 == or if TUI_KEY_HOME ret end
        p @ 4 == p @ 8 == or if TUI_KEY_END ret end
        p @ 2 == if TUI_KEY_INSERT ret end
        p @ 3 == if TUI_KEY_DELETE ret end
        p @ 5 == if TUI_KEY_PGUP ret end
        p @ 6 == if TUI_KEY_PGDN ret end
        p @ 11 >= p @ 15 <= and if p @ 11 - TUI_KEY_F1 + ret end
        p @ 17 >= p @ 21 <= and if p @ 17 - TUI_KEY_F1 + 5 + ret end
        p @ 23 == if TUI_KEY_F1 10 + ret end
        p @ 24 == if TUI_KEY_F12 ret end
        p @ 200 == if TUI_KEY_PASTE_START ret end
        p @ 201 == if TUI_KEY_PASTE_END ret end
        TUI_KEY_NONE
    end
end

#__tui_letter_key [* | byte] -> [* | key]
# The key of a CSI or SS3 sequence ending in the letter (A up, B down, C
# right, D left, H home, F end, P-S F1-F4, Z Shift-Tab), or TUI_KEY_NONE.
word __tui_letter_key
    with b in
        b @ 65 == if TUI_KEY_UP ret end
        b @ 66 == if TUI_KEY_DOWN ret end
        b @ 67 == if TUI_KEY_RIGHT ret end
        b @ 68 == if TUI_KEY_LEFT ret end
        b @ 72 == if TUI_KEY_HOME ret end
        b @ 70 == if TUI_KEY_END ret end
        b @ 80 >= b @ 83 <= and if b @ 80 - TUI_KEY_F1 + ret end
        b @ 90 == if TUI_KEY_BACKTAB ret end
        b @ 73 == if TUI_KEY_FOCUS_IN ret end
        b @ 79 == if TUI_KEY_FOCUS_OUT ret end
        TUI_KEY_NONE
    end
end

#__tui_mouse_mods [* | button] -> [* | mods]
# The modifiers of an SGR mouse report's button (4 Shift, 8 Alt, 16 Ctrl).
word __tui_mouse_mods
    0
    over 4 band if TUI_MOD_SHIFT bor end
    over 8 band if TUI_MOD_ALT bor end
    swap 16 band if TUI_MOD_CTRL bor end
end

#__tui_mouse_key [*, button, x, y | final] -> [* | key]
# The key of an SGR mouse report (ESC [ < button ; x ; y M or m), with the
# modifiers held: a press (TUI_KEY_CLICK, TUI_KEY_MCLICK, TUI_KEY_RCLICK),
# a release (m), a move with a button down (TUI_KEY_DRAG), the wheel; its
# place and button kept for tui_mouse_row, tui_mouse_col and
# tui_mouse_button.  A move with no button down is TUI_KEY_NONE.
word __tui_mouse_key
    with b x y f in
        b @ 64 band if
            b @ 1 band if TUI_KEY_WHEEL_DOWN else TUI_KEY_WHEEL_UP end
            b @ __tui_mouse_mods bor ret
        end
        b @ 32 band b @ 3 band 3 == and if TUI_KEY_NONE ret end
        __tui_mrow y @ 1 - ! __tui_mcol x @ 1 - !
        b @ 3 band 3 != if __tui_mbutton b @ 3 band ! end
        b @ __tui_mouse_mods
        b @ 32 band if TUI_KEY_DRAG bor ret end
        f @ 109 == if TUI_KEY_RELEASE bor ret end
        __tui_mbutton @
        dup 0 == if drop TUI_KEY_CLICK bor ret end
        1 == if TUI_KEY_MCLICK else TUI_KEY_RCLICK end
        bor
    end
end

#__tui_kitty_key [*, code | mods] -> [* | key]
# The key of a kitty keyboard report (ESC [ code ; mods u): the code
# point, Enter, Tab, Esc or Backspace, with the modifiers; Ctrl and a
# letter give the control key, as without the protocol, but for Ctrl-H,
# Ctrl-I, Ctrl-J and Ctrl-M (the letter with TUI_MOD_CTRL).
word __tui_kitty_key
    __tui_mods
    with c m in
        c @ 13 == if TUI_KEY_ENTER m @ bor ret end
        c @ 9 == if TUI_KEY_TAB m @ bor ret end
        c @ 27 == if TUI_KEY_ESC m @ bor ret end
        c @ 127 == if TUI_KEY_BACKSPACE m @ bor ret end
        # (but h, i, j and m: Ctrl and those stay apart from Backspace,
        # Tab and Enter, as the protocol is for)
        m @ TUI_MOD_CTRL band c @ 32 bor 97 - 26 u< and if
            c @ 32 bor
            dup 104 == over 105 == or over 106 == or swap 109 == or not if
                c @ 31 band m @ TUI_MOD_CTRL bnot band bor ret
            end
        end
        c @ 57344 >= c @ 63743 <= and if TUI_KEY_NONE ret end
        c @ m @ bor
    end
end

#__tui_csi [*, addr | len] -> [*, key | used]
# Decodes the CSI sequence the bytes start with (ESC [ parameters final):
# the key and the bytes it takes; a sequence cut short takes every byte
# and gives TUI_KEY_NONE.
word __tui_csi
    2 0 0 0 0 0 0
    with s n i p1 p2 p3 np mouse private in
        n @ 2 > if
            s @ 2 + c@ 60 == if mouse 1 ! i 3 ! end
            # (ESC [ ? or ESC [ >: a terminal's answer, no key)
            s @ 2 + c@ 63 == s @ 2 + c@ 62 == or if private 1 ! i 3 ! end
        end
        while i @ n @ < do
            s @ i @ + c@
            with b in
                b @ 48 >= b @ 57 <= and if
                    np @ 0 == if p1 p1 @ 10 * b @ 48 - + ! end
                    np @ 1 == if p2 p2 @ 10 * b @ 48 - + ! end
                    np @ 2 == if p3 p3 @ 10 * b @ 48 - + ! end
                else b @ 59 == if
                    np np @ 1 + !
                else b @ 64 >= b @ 126 <= and if
                    mouse @ if p1 @ p2 @ p3 @ b @ __tui_mouse_key i @ 1 + ret end
                    private @ if TUI_KEY_NONE i @ 1 + ret end
                    b @ 117 == if p1 @ p2 @ __tui_kitty_key i @ 1 + ret end
                    b @ 126 == if p1 @ __tui_tilde_key else b @ __tui_letter_key end
                    dup TUI_KEY_NONE != if p2 @ __tui_mods bor end
                    i @ 1 + ret
                end
            end
            i i @ 1 + !
        end
        TUI_KEY_NONE n @
    end
end

#tui_key_decode [*, addr | len] -> [*, key | used]
# The key the bytes start with and how many bytes it takes (see the top of
# the file for the keys).  An ESC alone is TUI_KEY_ESC, an ESC before
# another key that key with TUI_MOD_ALT; a sequence this does not know (a
# bracketed paste's marks, a mouse release) is TUI_KEY_NONE.  No bytes give
# TUI_KEY_NONE and 0.
word tui_key_decode
    with s n in
        n @ 0 <= if TUI_KEY_NONE 0 ret end
        s @ c@
        with b in
            b @ 27 == if
                n @ 1 == if TUI_KEY_ESC 1 ret end
                s @ 1 + c@
                with b1 in
                    b1 @ 91 == if s @ n @ __tui_csi ret end
                    b1 @ 79 == n @ 2 > and if
                        s @ 2 + c@ __tui_letter_key 3 ret
                    end
                    b1 @ 27 == if TUI_KEY_ESC 1 ret end
                    s @ 1 + n @ 1 - tui_key_decode
                    swap dup TUI_KEY_NONE == if swap 1 + ret end
                    TUI_MOD_ALT bor swap 1 +
                end
                ret
            end
            b @ 127 == b @ 8 == or if TUI_KEY_BACKSPACE 1 ret end
            b @ 10 == b @ 13 == or if TUI_KEY_ENTER 1 ret end
            b @ 128 < if b @ 1 ret end
            s @ n @ utf8_decode
        end
    end
end

#tui_key_name [* | key] -> [*, addr | len]
# A name for the key, as help text writes it: "Up", "PgDn", "F5", "Enter",
# "Ctrl-A", "Alt-x", "a" (a new string; free it with str_free).
word tui_key_name
    with k in
        k @ TUI_KEY_EOF == if "EOF" str_copy ret end
        64 strbuf_new
        k @ TUI_MOD_CTRL band if "Ctrl-" strbuf_append end
        k @ TUI_MOD_ALT band if "Alt-" strbuf_append end
        k @ TUI_MOD_SHIFT band if "Shift-" strbuf_append end
        k @ tui_key_base
        with b in
            b @ TUI_KEY_UP == if "Up" strbuf_append strbuf_detach ret end
            b @ TUI_KEY_DOWN == if "Down" strbuf_append strbuf_detach ret end
            b @ TUI_KEY_LEFT == if "Left" strbuf_append strbuf_detach ret end
            b @ TUI_KEY_RIGHT == if "Right" strbuf_append strbuf_detach ret end
            b @ TUI_KEY_HOME == if "Home" strbuf_append strbuf_detach ret end
            b @ TUI_KEY_END == if "End" strbuf_append strbuf_detach ret end
            b @ TUI_KEY_PGUP == if "PgUp" strbuf_append strbuf_detach ret end
            b @ TUI_KEY_PGDN == if "PgDn" strbuf_append strbuf_detach ret end
            b @ TUI_KEY_INSERT == if "Insert" strbuf_append strbuf_detach ret end
            b @ TUI_KEY_DELETE == if "Delete" strbuf_append strbuf_detach ret end
            b @ TUI_KEY_BACKTAB == if "Shift-Tab" strbuf_append strbuf_detach ret end
            b @ TUI_KEY_RESIZE == if "Resize" strbuf_append strbuf_detach ret end
            b @ TUI_KEY_CLICK == if "Click" strbuf_append strbuf_detach ret end
            b @ TUI_KEY_WHEEL_UP == if "WheelUp" strbuf_append strbuf_detach ret end
            b @ TUI_KEY_WHEEL_DOWN == if "WheelDown" strbuf_append strbuf_detach ret end
            b @ TUI_KEY_RCLICK == if "RightClick" strbuf_append strbuf_detach ret end
            b @ TUI_KEY_MCLICK == if "MiddleClick" strbuf_append strbuf_detach ret end
            b @ TUI_KEY_RELEASE == if "Release" strbuf_append strbuf_detach ret end
            b @ TUI_KEY_DRAG == if "Drag" strbuf_append strbuf_detach ret end
            b @ TUI_KEY_PASTE_START == if "PasteStart" strbuf_append strbuf_detach ret end
            b @ TUI_KEY_PASTE_END == if "PasteEnd" strbuf_append strbuf_detach ret end
            b @ TUI_KEY_FOCUS_IN == if "FocusIn" strbuf_append strbuf_detach ret end
            b @ TUI_KEY_FOCUS_OUT == if "FocusOut" strbuf_append strbuf_detach ret end
            b @ TUI_KEY_F1 >= b @ TUI_KEY_F12 <= and if
                70 strbuf_append_char b @ TUI_KEY_F1 - 1 + strbuf_append_int strbuf_detach ret
            end
            b @ TUI_KEY_NONE == if "None" strbuf_append strbuf_detach ret end
            b @ TUI_KEY_TAB == if "Tab" strbuf_append strbuf_detach ret end
            b @ TUI_KEY_ENTER == if "Enter" strbuf_append strbuf_detach ret end
            b @ TUI_KEY_ESC == if "Esc" strbuf_append strbuf_detach ret end
            b @ TUI_KEY_BACKSPACE == if "Backspace" strbuf_append strbuf_detach ret end
            b @ 32 == if "Space" strbuf_append strbuf_detach ret end
            b @ 32 < if "Ctrl-" strbuf_append b @ 64 + strbuf_append_char strbuf_detach ret end
            b @ strbuf_append_utf8 strbuf_detach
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

#__tui_write [*, addr | len] -> [*]
# Writes the bytes to stdout (all of them).
word __tui_write __tui_fd @ dup 0 == if drop 1 end -rot write_all drop end

#__tui_on_winch [* | sig] -> [*]
word __tui_on_winch drop __tui_winch 1 ! end
callback void __tui_on_winch(int sig)

#__tui_raw_mode [*] -> [* | ok]
# Saves stdin's terminal settings and switches it to raw input (as
# cfmakeraw: no echo, no line editing, no signals from keys, 8-bit
# bytes, output as written; a read waits for one byte).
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
    __tui_work 22 + 0 c!
    __tui_work 23 + 1 c!
    0 21506 __tui_work syscall.ioctl 0 ==
end

#__tui_enter [*] -> [* | ok]
# Raw mode, the alternate screen, the cursor hidden, no wrapping at the
# right margin.
word __tui_enter
    __tui_raw_mode not if 0 ret end
    __tui_raw 1 !
    "\e[?1049h\e[?25l\e[?7l\e[2J" __tui_write
    __tui_mouse @ if "\e[?1002h\e[?1006h" __tui_write end
    __tui_paste @ if "\e[?2004h" __tui_write end
    __tui_focus @ if "\e[?1004h" __tui_write end
    __tui_kitty @ if "\e[>1u" __tui_write end
    1
end

#__tui_leave [*] -> [*]
# Undoes __tui_enter.
word __tui_leave
    __tui_raw @ not if ret end
    __tui_kitty @ if "\e[<u" __tui_write end
    "\e[0m\e[0 q\e[?1002l\e[?1006l\e[?2004l\e[?1004l\e[?7h\e[?25h\e[?1049l" __tui_write
    0 21506 __tui_saved syscall.ioctl drop
    __tui_raw 0 !
end

#__tui_on_fatal [* | sig] -> [*]
# A signal that ends the program: the tui_on_crash word run (0 from it:
# the program goes on), the terminal restored.
word __tui_on_fatal
    __tui_crash_word @ if __tui_crash_word @ call dup 0 == if drop ret end end
    __tui_leave 128 + exit
end
callback void __tui_on_fatal(int sig)

global __tui_crash_word         # tui_on_crash's word (0: none)
global __tui_crashed            # 1 once a fault came (a second one in the word: not run again)

#__tui_on_crash [* | sig] -> [*]
# A fault (SIGSEGV, SIGBUS, SIGFPE, SIGILL): the terminal restored, the
# program's tui_on_crash word run first, the signal's default action back; the
# faulting instruction then runs again and ends the program with the
# signal (a core dump as without the handler).  It runs on the thread's
# alternate signal stack, so a native stack overflow also restores the
# terminal.
word __tui_on_crash
    __tui_crashed @ not __tui_crash_word @ 0 != and if
        __tui_crashed 1 ! __tui_crash_word @ call
        __tui_crashed 0 !
    end
    __tui_leave
    signal_default drop
end
callback void __tui_on_crash(int sig)

#__tui_crash_signals [* | on] -> [*]
# The fault signals' handler installed (on) or their default actions.
word __tui_crash_signals
    if
        signal_stack drop
        11 __tui_on_crash.cb signal_handle_onstack drop     # SIGSEGV
        7 __tui_on_crash.cb signal_handle_onstack drop      # SIGBUS
        8 __tui_on_crash.cb signal_handle_onstack drop      # SIGFPE
        4 __tui_on_crash.cb signal_handle_onstack drop      # SIGILL
    else
        11 signal_default drop 7 signal_default drop
        8 signal_default drop 4 signal_default drop
    end
end

#tui_on_crash [* | word] -> [*]
# A word [* | sig] -> [* | sig] (its address: &NAME) run when a fault or
# a signal (SIGTERM, SIGHUP, SIGINT, SIGQUIT) would end the program,
# before the terminal is restored: to save what can be saved (after
# tui_restore), or to throw (except.sl) out of code that faulted inside a
# try (after sig_unblock: the signal is blocked
# while its handler runs, and tui_on_crash called again: the word runs
# once per fault until then).  For a signal (not a fault) a 0 left in
# place of sig lets the program go on.  It runs inside a signal handler;
# a fault in it ends the program.
word tui_on_crash __tui_crash_word swap ! __tui_crashed 0 ! end

#tui_restore [*] -> [*]
# The terminal given back as tui_end does, nothing freed: for a
# tui_on_crash word (safe in a signal handler).
word tui_restore __tui_leave end

#__tui_signals [* | on] -> [*]
# Installs tui_init's signal handlers (on) or the default actions.
word __tui_signals
    if
        28 __tui_on_winch.cb signal_handle drop    # SIGWINCH
        SIGTERM __tui_on_fatal.cb signal_handle drop
        SIGHUP __tui_on_fatal.cb signal_handle drop
        SIGINT __tui_on_fatal.cb signal_handle drop
        SIGQUIT __tui_on_fatal.cb signal_handle drop
        1 __tui_crash_signals
    else
        0 __tui_crash_signals
        28 signal_default drop      # SIGWINCH
        SIGTERM signal_default drop
        SIGHUP signal_default drop
        SIGINT signal_default drop
        SIGQUIT signal_default drop
    end
end

#__tui_truecolor_env [*] -> [* | flag]
# 1 when COLORTERM says the terminal takes 24-bit colours.
word __tui_truecolor_env
    "COLORTERM" getenv if
        2dup "truecolor" streq -rot "24bit" streq or
    else
        2drop 0
    end
end

#tui_init [*] -> [* | ok]
# Takes over the terminal: stdin in raw mode, the alternate screen, the
# cursor hidden, the signal handlers (see the top of the file).  0 (and
# nothing done) when stdin or stdout is not a terminal.
word tui_init
    __tui_raw @ if 1 ret end
    0 isatty 1 isatty and not if 0 ret end
    __tui_nocolor 1 term_color? not !
    __tui_truecolor __tui_truecolor_env !
    # (the screen is written to a copy of fd 1: a program that points fd 1
    # elsewhere for a while, to capture output, still draws, and a crash
    # then still restores the terminal)
    __tui_fd @ 0 == if 1 1030 10 syscall.fcntl dup 0 < if drop 0 end __tui_fd swap ! end
    __tui_enter not if 0 ret end
    1 __tui_signals
    1
end

#tui_end [*] -> [*]
# Gives the terminal back as tui_init found it (the normal screen, the
# cursor, the settings, the default signal actions).  Nothing when
# tui_init did not take it.
word tui_end
    __tui_raw @ not if ret end
    __tui_leave
    0 __tui_signals
    # (the guard told the program gave the terminal back: it ends quietly)
    __tui_guard_fd @ if __tui_guard_fd @ "x" write_all drop __tui_guard_fd @ close drop __tui_guard_fd 0 ! end
end

global __tui_guard_fd           # the pipe's end to tui_guard's process (0: none)

#__tui_guard_wait [* | read_fd] -> [*]
# tui_guard's process: waits for the program; the terminal given back
# unless it said it had (tui_end), then ends.
word __tui_guard_wait
    # (the keys' signals are the program's; a hangup leaves no terminal)
    SIGINT signal_ignore drop SIGQUIT signal_ignore drop 20 signal_ignore drop
    SIGHUP signal_ignore drop SIGTERM signal_ignore drop 28 signal_ignore drop
    0 with r b in
        while r @ b 1 read dup -4 == do drop end
        1 != if
            "\e[<u\e[0m\e[0 q\e[?1000l\e[?1002l\e[?1006l\e[?2004l\e[?1004l\e[?7h\e[?25h\e[?1049l" __tui_write
            0 21506 __tui_saved syscall.ioctl drop
        end
    end
    0 exit
end

#tui_guard [*] -> [*]
# After tui_init: a small process that gives the terminal back when the
# program ends without tui_end, however it ends (exit from anywhere, an
# uncaught error, SIGKILL).  It waits on a pipe the program holds the
# other end of, so call it before opening descriptors a child should not
# keep (a pty's master).
word tui_guard
    __tui_raw @ not __tui_guard_fd @ 0 != or if ret end
    open_pipe
    with r w in
        r @ 0 < if ret end
        fork
        dup 0 == if
            drop
            # (only the terminal and the pipe kept)
            1024 upto
                with fd in fd @ 3 >= fd @ r @ != and fd @ __tui_fd @ != and if fd @ close drop end end
            end
            r @ __tui_guard_wait
        end
        r @ close drop
        0 < if w @ close drop ret end
        __tui_guard_fd w @ !
    end
end

#tui_active? [*] -> [* | flag]
# Whether tui_init has the terminal (and tui_end has not given it back).
word tui_active? __tui_raw @ end

#tui_suspend [*] -> [*]
# Stops the program as Ctrl-Z does in a shell (the terminal given back
# meanwhile); when it is continued the terminal is taken again: redraw
# everything (tui_invalidate) before the next render.
word tui_suspend
    __tui_raw @ not if ret end
    __tui_leave
    20 signal_default drop      # SIGTSTP
    20 raise drop
    __tui_enter drop
end

#tui_mouse [* | on] -> [*]
# Turns mouse reports on or off: presses, releases, moves with a button
# down and the wheel become keys (TUI_KEY_CLICK, TUI_KEY_MCLICK,
# TUI_KEY_RCLICK, TUI_KEY_RELEASE, TUI_KEY_DRAG, TUI_KEY_WHEEL_UP,
# TUI_KEY_WHEEL_DOWN).  While they are on the terminal does not select
# text with the mouse (Shift and the mouse still do in most terminals).
word tui_mouse
    dup __tui_mouse swap !
    __tui_raw @ if
        if "\e[?1002h\e[?1006h" else "\e[?1002l\e[?1006l" end __tui_write
    else
        drop
    end
end

#__tui_mode [*, on, var, on_addr, on_len, off_addr | off_len] -> [*]
# Sets the flag and, with the terminal taken, writes what turns it on or off.
word __tui_mode
    with on var a an b bn in
        var @ on @ 0 != !
        __tui_raw @ if on @ if a @ an @ else b @ bn @ end __tui_write end
    end
end

#tui_paste [* | on] -> [*]
# Turns bracketed paste on or off: text pasted comes between
# TUI_KEY_PASTE_START and TUI_KEY_PASTE_END (so a program can insert it as
# it is, not run it as commands).
word tui_paste __tui_paste "\e[?2004h" "\e[?2004l" __tui_mode end

#tui_focus [* | on] -> [*]
# Turns focus reports on or off: TUI_KEY_FOCUS_IN and TUI_KEY_FOCUS_OUT
# when the terminal's window gets or loses the focus.
word tui_focus __tui_focus "\e[?1004h" "\e[?1004l" __tui_mode end

#tui_kitty_keys [* | on] -> [*]
# Asks for the kitty keyboard protocol (its first level: keys that are
# ambiguous otherwise, as Ctrl-I and Tab or Esc and Alt, come apart) or
# gives it up.  Terminals that do not know it ignore the request.
word tui_kitty_keys __tui_kitty "\e[>1u" "\e[<u" __tui_mode end

#tui_title [*, addr | len] -> [*]
# Sets the terminal window's title (control bytes left out).
word tui_title
    with a n in
        n @ 16 + strbuf_new "\e]2;" strbuf_append
        n @ upto a @ swap + c@ dup 32 < over 127 == or if drop else strbuf_append_char end end
        7 strbuf_append_char
        dup strbuf_str __tui_write strbuf_free
    end
end

#tui_clipboard [*, addr | len] -> [*]
# Puts the text on the system clipboard through the terminal (OSC 52;
# terminals may refuse it, or ask the user first).
word tui_clipboard
    base64_encode
    with a n in
        n @ 16 + strbuf_new "\e]52;c;" strbuf_append a @ n @ strbuf_append 7 strbuf_append_char
        dup strbuf_str __tui_write strbuf_free
        a @ n @ str_free
    end
end

#tui_term_size [*] -> [*, rows | cols]
# The size of the terminal (stdout's, else stdin's), or 24 80 when neither
# is one.
word tui_term_size
    1 term_size
    dup 0 == if 2drop 0 term_size end
    dup 0 == if 2drop 24 80 end
end

#tui_feed [*, addr | len] -> [*]
# Queues the bytes as if they were typed: tui_next_key and tui_read_key
# decode them first.  What does not fit in the queue (1024 bytes) is
# dropped.
word tui_feed
    1024 __tui_qn @ - min 0 max
    with s n in
        __tui_q __tui_qn @ + s @ n @ memcpy 2drop
        __tui_qn __tui_qn @ n @ + !
    end
end

#tui_pending [*] -> [* | n]
# The bytes queued and not yet decoded.
word tui_pending __tui_qn @ end

#tui_next_key [*] -> [* | key]
# Decodes the next key from the queued bytes (tui_feed), without reading
# the terminal: TUI_KEY_NONE when the queue is empty.  Input that is not a
# key is skipped.
word tui_next_key
    begin
        __tui_qn @ 0 <= if TUI_KEY_NONE ret end
        __tui_q __tui_qn @ tui_key_decode
        with k used in
            used @ 1 max __tui_qn @ min used swap !
            __tui_q dup used @ + __tui_qn @ used @ - memmove
            __tui_qn __tui_qn @ used @ - !
            k @ TUI_KEY_NONE != if k @ ret end
        end
    again
end

#tui_take_interrupt [*] -> [* | flag]
# Without waiting: what the terminal sent and nothing read yet queued (as
# for tui_read_key), and 1 when it held a Ctrl-C (byte 3), which is taken
# out (the other bytes stay keys).  For long work to look for a Ctrl-C now
# and then, or a timer's signal handler to (lev's while a script runs).
# Raw mode turns the key's signal off, so Ctrl-C reaches only this
# program, not the others in the terminal's foreground.
word tui_take_interrupt
    __tui_raw @ not if 0 ret end
    __tui_qn @ 0 0
    with old w found in
        0 __tui_poll 0 > if _tui_read_more drop end
        old @ w swap !
        __tui_qn @ old @ - upto
            old @ + __tui_q + c@
            dup 3 == if drop found 1 ! else __tui_q w @ + swap c! w w @ 1 + ! end
        end
        __tui_qn w @ !
        found @
    end
end

#__tui_poll [* | timeout_ms] -> [* | res]
# poll(2) on stdin: 1 when it can be read, 0 at the timeout (-1 waits for
# ever), a negative errno (-4 for a signal).
word __tui_poll
    __tui_pfd 0 u32! __tui_pfd 4 + 1 u16!
    __tui_pfd 1 rot syscall.poll
end

#_tui_read_more [*] -> [* | n]
# Reads what stdin has into the queue: the bytes read (0 at its end, a
# negative errno).
word _tui_read_more
    1024 __tui_qn @ - dup 0 <= if drop 0 ret end
    0 __tui_q __tui_qn @ + rot syscall.read
    dup 0 > if __tui_qn over __tui_qn @ + ! end
end

#_tui_incomplete? [*] -> [* | flag]
# Whether the queue holds the start of an escape sequence and nothing
# more: an ESC alone, or ESC [ with no final byte yet.
word _tui_incomplete?
    __tui_qn @ 0 == if 0 ret end
    __tui_q c@ 27 != if 0 ret end
    __tui_qn @ 1 == if 1 ret end
    __tui_q 1 + c@ dup 91 != swap 79 != and if 0 ret end
    __tui_qn @ 2 == if 1 ret end
    __tui_q 1 + c@ 79 == if 0 ret end
    2 while dup __tui_qn @ < do
        __tui_q over + c@ dup 64 >= swap 126 <= and if drop 0 ret end
        1 +
    end
    drop 1
end

#tui_read_key [* | timeout_ms] -> [* | key]
# The next key (queued bytes first): it waits for one up to timeout_ms
# milliseconds (-1 for ever), then gives TUI_KEY_NONE; TUI_KEY_RESIZE when
# the terminal changed size, TUI_KEY_EOF when stdin ended.  An ESC is a key
# of its own when nothing follows it within 30 ms.
word tui_read_key
    with t in
        begin
            _tui_incomplete? if
                30 __tui_poll 0 > if _tui_read_more 0 > if continue end end
            end
            __tui_qn @ 0 > if
                tui_next_key dup TUI_KEY_NONE != if ret end drop
                continue
            end
            __tui_winch @ if __tui_winch 0 ! TUI_KEY_RESIZE ret end
            t @ __tui_poll
            with r in
                r @ -4 == if continue end
                r @ 0 == if TUI_KEY_NONE ret end
                r @ 0 < if TUI_KEY_EOF ret end
            end
            _tui_read_more
            with r in
                r @ -4 == if continue end
                r @ 0 <= if TUI_KEY_EOF ret end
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

#tui_fg [*, attr | color] -> [* | attr]
# The attribute with that foreground colour (0-255; -1 for the terminal's
# own).
word tui_fg 1 + 511 band 8 shl swap 130816 bnot band bor end

#tui_bg [*, attr | color] -> [* | attr]
# The attribute with that background colour (0-255; -1 for the terminal's
# own).
word tui_bg 1 + 511 band 17 shl swap 66977792 bnot band bor end

#tui_color [* | color] -> [* | attr]
# An attribute of the foreground colour alone (0 swap tui_fg).
word tui_color 0 swap tui_fg end

sized_global __tui_rgbs 2040    # the colours tui_rgb made: 0xRRGGBB each
global __tui_nrgb

#__tui_rgb_256 [* | rgb] -> [* | color]
# The 256-colour palette's colour nearest to 0xRRGGBB: from its 6x6x6
# cube, or its grey ramp for a grey.
word __tui_rgb_256
    dup 16 shr 255 band over 8 shr 255 band rot 255 band
    with r g b in
        r @ g @ - abs 10 < g @ b @ - abs 10 < and if
            r @ g @ + b @ + 3 /
            dup 8 < if drop 16 ret end
            dup 238 > if drop 231 ret end
            8 - 10 / 232 +
            ret
        end
        r @ 5 * 127 + 255 / 36 * g @ 5 * 127 + 255 / 6 * + b @ 5 * 127 + 255 / + 16 +
    end
end

#tui_rgb [*, r, g | b] -> [* | color]
# A 24-bit colour (each part 0-255) to give tui_fg and tui_bg: the same
# number for the same colour.  There are 255 of them at most: one past
# those is the palette's nearest.
word tui_rgb
    with r g b in
        r @ 255 band 16 shl g @ 255 band 8 shl bor b @ 255 band bor
        with rgb in
            __tui_nrgb @ upto
                dup 8 * __tui_rgbs + @ rgb @ == if 256 + ret end
                drop
            end
            __tui_nrgb @ 255 >= if rgb @ __tui_rgb_256 ret end
            __tui_nrgb @ 8 * __tui_rgbs + rgb @ !
            __tui_nrgb @ 256 +
            __tui_nrgb __tui_nrgb @ 1 + !
        end
    end
end

#tui_truecolor [* | on] -> [*]
# Writes tui_rgb's colours as 24-bit ones (on) or as the palette's nearest
# (tui_init decides from COLORTERM).
word tui_truecolor __tui_truecolor swap 0 != ! end

#__tui_sgr_color [*, sb, color | base] -> [* | sb]
# Appends ;N for the colour (0-7 base+N, 8-15 base+60+N-8, else base+8;5;N).
word __tui_sgr_color
    with sb c base in
        sb @ 59 strbuf_append_char
        c @ 256 >= if
            c @ 256 - 8 * __tui_rgbs + @
            __tui_truecolor @ not if __tui_rgb_256 c swap ! else
                with rgb in
                    base @ 8 + strbuf_append_int ";2;" strbuf_append
                    rgb @ 16 shr 255 band strbuf_append_int 59 strbuf_append_char
                    rgb @ 8 shr 255 band strbuf_append_int 59 strbuf_append_char
                    rgb @ 255 band strbuf_append_int
                end
                ret
            end
        end
        c @ 8 < if base @ c @ + strbuf_append_int ret end
        c @ 16 < if base @ 60 + c @ 8 - + strbuf_append_int ret end
        base @ 8 + strbuf_append_int ";5;" strbuf_append c @ strbuf_append_int
    end
end

#__tui_sgr [*, sb | attr] -> [* | sb]
# Appends the SGR sequence that sets the attribute (from no style).
word __tui_sgr
    with sb a in
        sb @ "\e[0" strbuf_append
        a @ TUI_BOLD band if ";1" strbuf_append end
        a @ TUI_DIM band if ";2" strbuf_append end
        a @ TUI_ITALIC band if ";3" strbuf_append end
        a @ TUI_UNDERLINE band if ";4" strbuf_append end
        a @ TUI_UNDERCURL band if ";4:3" strbuf_append end
        a @ TUI_UNDERLINE2 band if ";4:2" strbuf_append end
        a @ TUI_REVERSE band if ";7" strbuf_append end
        a @ TUI_STRIKE band if ";9" strbuf_append end
        __tui_nocolor @ not if
            a @ 8 sar 511 band dup if 1 - 30 __tui_sgr_color else drop end
            a @ 17 sar 511 band dup if 1 - 40 __tui_sgr_color else drop end
        end
        109 strbuf_append_char
    end
end

# ---------------------------------------------------------------------------
#  Character widths
# ---------------------------------------------------------------------------

#tui_cp_width [* | cp] -> [* | cols]
# The columns a code point takes (unicode.sl's uc_width): 0 for combining
# marks and zero-width ones, 2 for East Asian wide and full-width
# characters and emoji, else 1.
word tui_cp_width uc_width end

#tui_width [*, addr | len] -> [* | cols]
# The columns the UTF-8 text takes, the sum of its grapheme clusters'
# (a tab counts as one, as tui_put draws it from column 0 only when it
# lands on a multiple of 8: expand tabs first, tui_expand_tabs, to
# measure them).
word tui_width
    0 with s n w in
        while n @ 0 > do
            s @ n @ grapheme_len
            with g in
                w w @ s @ g @ grapheme_width + !
                s s @ g @ + ! n n @ g @ - !
            end
        end
        w @
    end
end

#tui_fit [*, addr, len | cols] -> [*, addr | len]
# The longest start of the text that takes at most cols columns, cut
# between grapheme clusters (a part of it, not a copy).
word tui_fit
    0 0 with s n max w at in
        while at @ n @ < do
            s @ at @ + n @ at @ - grapheme_len
            with g in
                w @ s @ at @ + g @ grapheme_width + max @ > if s @ at @ ret end
                w w @ s @ at @ + g @ grapheme_width + !
                at at @ g @ + !
            end
        end
        s @ n @
    end
end

#tui_expand_tabs [*, addr | len] -> [*, addr | len]
# The text with each tab replaced by the spaces up to the next column that
# is a multiple of 8 (counted in characters from the start of its line), as
# a new string.
word tui_expand_tabs
    0 0 with s n col i in
        n @ 16 + strbuf_new
        while i @ n @ < do
            s @ i @ + c@
            with b in
                b @ 9 == if
                    8 col @ 8 % - for 32 strbuf_append_char end
                    col col @ 8 / 1 + 8 * !
                else
                    b @ strbuf_append_char
                    b @ 10 == if col 0 ! end
                    b @ 192 band 128 != b @ 10 != and if col col @ 1 + ! end
                end
            end
            i i @ 1 + !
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

global __tui_cl_s           # the clusters' texts (dyn_arr of addresses), or 0
global __tui_cl_n           # and their lengths

#__tui_cluster_id [*, addr | len] -> [* | id]
# The number of the cluster with that text (a new one when it is not in
# the table); 1 and up.
word __tui_cluster_id
    __tui_cl_s @ 0 == if 64 da_new __tui_cl_s swap ! 64 da_new __tui_cl_n swap ! end
    with s n in
        0
        while dup __tui_cl_s @ da_len < do
            __tui_cl_n @ over da_get n @ == if
                __tui_cl_s @ over da_get s @ n @ memeq if 1 + ret end
            end
            1 +
        end
        drop
        __tui_cl_s @ s @ n @ str_copy drop da_push drop
        __tui_cl_n @ n @ da_push drop
        __tui_cl_s @ da_len
    end
end

#__tui_cluster_text [* | low] -> [*, addr | len]
# The text of a cell's low half that has TUI_CLUSTER set.
word __tui_cluster_text
    TUI_CLUSTER 1 - band 1 -
    __tui_cl_s @ over da_get swap __tui_cl_n @ swap da_get
end

#__tui_append_low [*, sb | low] -> [* | sb]
# Appends what a cell's low half draws: its code point or its cluster.
word __tui_append_low
    dup TUI_CLUSTER band if __tui_cluster_text strbuf_append else strbuf_append_utf8 end
end

struct TuiScreen
    field rows 8
    field cols 8
    field back 8
    field front 8
    field crow 8                # the cursor, and whether it is shown
    field ccol 8
    field cshow 8
    field full 8                # 1: the next render clears and draws everything
    field out 8                 # a strbuf for the output
    field shown 8               # the cursor the last render left (__tui_cursor_key), or -1
    field cshape 8              # the cursor's shape (TUI_CURSOR_...), and the one shown
    field shape_shown 8
end

const TUI_CURSOR_DEFAULT 0      # the terminal's own
const TUI_CURSOR_BLOCK 2
const TUI_CURSOR_UNDERLINE 4
const TUI_CURSOR_BAR 6
const TUI_CURSOR_BLINK -1       # added to a shape: blinking

#__tui_cells [* | scr] -> [* | bytes]
# The bytes of a screen's cell grid.
word __tui_cells dup TuiScreen.rows@ swap TuiScreen.cols@ * 8 * 8 max end

#__tui_alloc_cells [* | scr] -> [*]
# Gives the screen new grids of its size: back blank, front unknown.
word __tui_alloc_cells
    with scr in
        scr @ dup __tui_cells alloc TuiScreen.back!
        scr @ dup __tui_cells alloc TuiScreen.front!
        scr @ TuiScreen.front@ scr @ __tui_cells -1 memset_bytes
        scr @ tui_clear
        scr @ 1 TuiScreen.full!
        scr @ -1 TuiScreen.shown!
    end
end

#tui_screen_new [*, rows | cols] -> [* | scr]
# A blank screen of that size (free it with tui_screen_free).
word tui_screen_new
    with r c in
        TuiScreen.size alloc
        dup r @ 1 max TuiScreen.rows!
        dup c @ 1 max TuiScreen.cols!
        dup 4096 strbuf_new TuiScreen.out!
        dup __tui_alloc_cells
    end
end

#tui_screen_free [* | scr] -> [*]
# Frees the screen.
word tui_screen_free
    with scr in
        scr @ TuiScreen.back@ scr @ __tui_cells free
        scr @ TuiScreen.front@ scr @ __tui_cells free
        scr @ TuiScreen.out@ strbuf_free
        scr @ TuiScreen.size free
    end
end

#tui_screen_resize [*, scr, rows | cols] -> [*]
# Makes the screen that size, blank; the next render draws it all.
word tui_screen_resize
    with scr r c in
        scr @ TuiScreen.back@ scr @ __tui_cells free
        scr @ TuiScreen.front@ scr @ __tui_cells free
        scr @ r @ 1 max TuiScreen.rows!
        scr @ c @ 1 max TuiScreen.cols!
        scr @ __tui_alloc_cells
    end
end

#tui_rows [* | scr] -> [* | rows]
# The screen's rows.
word tui_rows TuiScreen.rows@ end

#tui_cols [* | scr] -> [* | cols]
# The screen's columns.
word tui_cols TuiScreen.cols@ end

#tui_invalidate [* | scr] -> [*]
# The next render clears the terminal and draws every cell (after
# something else wrote to the terminal).
word tui_invalidate
    with scr in
        scr @ TuiScreen.front@ scr @ __tui_cells -1 memset_bytes
        scr @ 1 TuiScreen.full!
        scr @ -1 TuiScreen.shown!
    end
end

#__tui_cell_addr [*, scr, row | col] -> [* | addr]
# The address of the cell (the caller checks the bounds).
word __tui_cell_addr
    with scr r c in
        scr @ TuiScreen.back@ r @ scr @ TuiScreen.cols@ * c @ + 8 * +
    end
end

#tui_set [*, scr, row, col, cp | attr] -> [*]
# Sets one cell (nothing outside the screen); it should take one column.
word tui_set
    with scr r c cp a in
        r @ 0 < c @ 0 < or if ret end
        r @ scr @ TuiScreen.rows@ >= c @ scr @ TuiScreen.cols@ >= or if ret end
        scr @ r @ c @ __tui_cell_addr a @ 32 shl cp @ 4294967295 band bor !
    end
end

#tui_set_text [*, scr, row, col, addr, len | attr] -> [*]
# Sets one cell to a grapheme cluster, the UTF-8 text of one or more
# code points (nothing outside the screen); it should take one column, or
# two with the cell after it set to 0.
word tui_set_text
    with scr r c s n a in
        r @ 0 < c @ 0 < or if ret end
        r @ scr @ TuiScreen.rows@ >= c @ scr @ TuiScreen.cols@ >= or if ret end
        s @ n @ utf8_decode
        with first size in
            size @ n @ == if
                scr @ r @ c @ first @ a @ tui_set
            else
                scr @ r @ c @ __tui_cell_addr a @ 32 shl s @ n @ __tui_cluster_id TUI_CLUSTER bor bor !
            end
        end
    end
end

#__tui_cell_raw [*, scr, row | col] -> [* | cell]
# The cell as stored (the caller checks the bounds).
word __tui_cell_raw __tui_cell_addr @ end

#tui_cell [*, scr, row | col] -> [*, cp | attr]
# A cell's code point (0 for the second half of a wide character; the
# first code point of a cluster) and attribute; -1 0 outside the screen.
word tui_cell
    with scr r c in
        r @ 0 < c @ 0 < or if -1 0 ret end
        r @ scr @ TuiScreen.rows@ >= c @ scr @ TuiScreen.cols@ >= or if -1 0 ret end
        scr @ r @ c @ __tui_cell_addr @
        dup 4294967295 band
        dup TUI_CLUSTER band if __tui_cluster_text utf8_decode drop end
        swap 32 shr
    end
end

#tui_cell_text [*, scr, row | col] -> [*, addr | len]
# The text of a cell's grapheme cluster (UTF-8; "" for a blank cell, the
# second half of a wide one, or outside the screen), a new string.
word tui_cell_text
    with scr r c in
        r @ 0 < c @ 0 < or if "" str_copy ret end
        r @ scr @ TuiScreen.rows@ >= c @ scr @ TuiScreen.cols@ >= or if "" str_copy ret end
        32 strbuf_new
        with sb in
            scr @ r @ c @ __tui_cell_addr @ 4294967295 band
            dup 0 != if sb @ swap __tui_append_low drop else drop end
            sb @
        end
        strbuf_detach
    end
end

#tui_fill [*, scr, row, col, height, width, cp | attr] -> [*]
# Fills the rectangle with the code point (a one-column one) in the
# attribute; what is outside the screen is left out.
word tui_fill
    with scr r c h w cp a in
        h @ upto
            r @ + w @ upto
                over swap c @ + scr @ -rot cp @ a @ tui_set
            end
            drop
        end
    end
end

#tui_clear [* | scr] -> [*]
# Makes every cell a space in no style, and hides the cursor.
word tui_clear
    with scr in
        scr @ TuiScreen.rows@ scr @ TuiScreen.cols@ *
        scr @ TuiScreen.back@
        swap for dup 32 ! 8 + end drop
        scr @ 0 TuiScreen.cshow!
    end
end

#tui_cursor [*, scr, row | col] -> [*]
# Shows the terminal's cursor at the cell after the next render (an input
# widget places it so).
word tui_cursor
    with scr r c in
        scr @ r @ TuiScreen.crow!
        scr @ c @ TuiScreen.ccol!
        scr @ 1 TuiScreen.cshow!
    end
end

#tui_cursor_hide [* | scr] -> [*]
# Hides the cursor after the next render (tui_clear does too).
word tui_cursor_hide 0 TuiScreen.cshow! end

#tui_cursor_shape [*, scr | shape] -> [*]
# The cursor's shape from the next render on: TUI_CURSOR_BLOCK,
# TUI_CURSOR_UNDERLINE or TUI_CURSOR_BAR (TUI_CURSOR_BLINK added for a
# blinking one), TUI_CURSOR_DEFAULT for the terminal's own.
word tui_cursor_shape 0 max 6 min TuiScreen.cshape! end

#tui_put_clip [*, scr, row, col, addr, len, attr | maxcol] -> [* | col]
# Draws the UTF-8 text from the cell on, in the attribute, up to column
# maxcol (not included) and the screen's edge: the column after the last
# cell drawn.  Each grapheme cluster (a character with its combining
# marks, an emoji sequence, a flag) takes one cell, or two cells when it
# is wide.  A wide cluster that does not fit is left out (and so is what
# follows it), a cluster of no width (marks alone) is dropped, a tab
# takes the cells up to the next column that is a multiple of 8, and
# other control characters show as ?.
word tui_put_clip
    with scr r c s n a mx in
        mx mx @ scr @ TuiScreen.cols@ min !
        r @ 0 < r @ scr @ TuiScreen.rows@ >= or if c @ ret end
        while n @ 0 > do
            s @ n @ grapheme_len
            with g in
                s @ n @ utf8_decode drop
                with cp in
                    s @ g @ grapheme_width s @
                    with w gs in
                        s s @ g @ + ! n n @ g @ - !
                        cp @ 9 == g @ 1 == and if
                            c @ 8 / 1 + 8 * mx @ min
                            while dup c @ > do scr @ r @ c @ 32 a @ tui_set c c @ 1 + ! end
                            drop
                            continue
                        end
                        g @ 1 == if
                            cp @ 32 < cp @ 127 == or if cp 63 ! end
                            w cp @ tui_cp_width !
                        end
                        w @ 0 > if
                            c @ w @ + mx @ > if c @ ret end
                            c @ 0 >= if
                                g @ 1 == if
                                    scr @ r @ c @ cp @ a @ tui_set
                                else
                                    scr @ r @ c @ gs @ g @ a @ tui_set_text
                                end
                                w @ 2 == if scr @ r @ c @ 1 + 0 a @ tui_set end
                            end
                            c c @ w @ + !
                        end
                    end
                end
            end
        end
        c @
    end
end

#tui_put [*, scr, row, col, addr, len | attr] -> [* | col]
# Draws the text from the cell on, up to the screen's right edge (see
# tui_put_clip): the column after it.
word tui_put 1000000000 tui_put_clip end

#tui_put_pad [*, scr, row, col, addr, len, attr | width] -> [*]
# Draws the text in width cells: cut to fit (its last cell a …), or
# followed by spaces in the attribute.
word tui_put_pad
    with scr r c s n a w in
        w @ 0 <= if ret end
        s @ n @ tui_width w @ > if
            scr @ r @ c @ s @ n @ w @ 1 - tui_fit a @ c @ w @ + 1 - tui_put_clip
            with e in scr @ r @ e @ "…" a @ c @ w @ + tui_put_clip end
        else
            scr @ r @ c @ s @ n @ a @ c @ w @ + tui_put_clip
        end
        with e in
            scr @ r @ e @ 1 c @ w @ + e @ - 32 a @ tui_fill
        end
    end
end

#tui_attr_range [*, scr, row, col, width | attr] -> [*]
# Gives the cells of the row from col on (width of them) the attribute,
# keeping their characters: for highlighting.
word tui_attr_range
    with scr r c w a in
        w @ upto
            c @ +
            with x in
                scr @ r @ x @ tui_cell
                with cp old in
                    cp @ 0 >= if
                        scr @ r @ x @ __tui_cell_raw 4294967295 band
                        with low in
                            scr @ r @ x @ __tui_cell_addr a @ 32 shl low @ bor !
                        end
                    end
                end
            end
        end
    end
end

#tui_text [* | scr] -> [*, addr | len]
# The screen as text, a line for each row with its spaces at the end left
# out (a new string; the cursor and the attributes are not in it).
word tui_text
    with scr in
        scr @ TuiScreen.rows@ scr @ TuiScreen.cols@ * 2 * 16 + strbuf_new
        with sb in
            scr @ TuiScreen.rows@ upto
                with r in
                    sb @ strbuf_len
                    with start in
                        scr @ TuiScreen.cols@ upto
                            scr @ r @ rot __tui_cell_raw 4294967295 band
                            dup 0 > if sb @ swap __tui_append_low sb swap ! else drop end
                        end
                        # (the spaces at the end of the row)
                        while sb @ strbuf_len start @ > sb @ strbuf_data sb @ strbuf_len + 1 - c@ 32 == and do
                            sb @ sb @ strbuf_len 1 - strbuf_truncate drop
                        end
                    end
                    sb @ 10 strbuf_append_char sb swap !
                end
            end
            sb @ strbuf_detach
        end
    end
end

#__tui_goto [*, sb, row | col] -> [* | sb]
# Appends the sequence that moves the cursor to the cell.
word __tui_goto
    with sb r c in
        sb @ "\e[" strbuf_append r @ 1 + strbuf_append_int 59 strbuf_append_char
        c @ 1 + strbuf_append_int 72 strbuf_append_char
    end
end

#__tui_render_row [*, scr, sb | row] -> [* | sb]
# Appends what draws the cells of the row that changed (one run, from the
# first to the last), and marks them shown.
word __tui_render_row
    -1 -1 -1
    with scr sb r first last cur in
        scr @ TuiScreen.cols@
        with cols in
            scr @ TuiScreen.back@ r @ cols @ * 8 * +
            scr @ TuiScreen.front@ r @ cols @ * 8 * +
            with bk fr in
                cols @ upto
                    with i in
                        bk @ i @ cells + @ fr @ i @ cells + @ != if
                            first @ 0 < if first i @ ! end
                            last i @ !
                        end
                    end
                end
                first @ 0 < if sb @ ret end
                # (from the start of a wide character; to the end of one)
                while first @ 0 > bk @ first @ cells + @ 4294967295 band 0 == and do first first @ 1 - ! end
                last @ 1 + cols @ < if
                    bk @ last @ 1 + cells + @ 4294967295 band 0 == if last last @ 1 + ! end
                end
                sb @ r @ first @ __tui_goto sb swap !
                first @ last @ 1 + range
                    with i in
                        bk @ i @ cells + @
                        with cell in
                            cell @ 4294967295 band 0 != if
                                cell @ 32 shr cur @ != if
                                    sb @ cell @ 32 shr __tui_sgr sb swap !
                                    cur cell @ 32 shr !
                                end
                                sb @ cell @ 4294967295 band __tui_append_low sb swap !
                            end
                            fr @ i @ cells + cell @ !
                        end
                    end
                end
                sb @
            end
        end
    end
end

#__tui_cursor_key [* | scr] -> [* | key]
# The screen's cursor as one number: its place, or -2 when it is hidden.
word __tui_cursor_key
    dup TuiScreen.cshow@ if dup TuiScreen.crow@ 65536 * swap TuiScreen.ccol@ + else drop -2 end
end

#tui_render [* | scr] -> [*]
# Writes to the terminal what changed on the screen since the last render
# (everything after tui_screen_new, tui_screen_resize and tui_invalidate),
# then places the cursor.
word tui_render
    with scr in
        scr @ TuiScreen.out@ strbuf_reset
        "\e[?25l" strbuf_append
        scr @ TuiScreen.full@ if "\e[0m\e[2J" strbuf_append scr @ 0 TuiScreen.full! end
        scr @ TuiScreen.rows@ upto scr @ -rot __tui_render_row end
        scr @ TuiScreen.cshape@ scr @ TuiScreen.shape_shown@ != if
            "\e[" strbuf_append scr @ TuiScreen.cshape@ strbuf_append_int " q" strbuf_append
            scr @ dup TuiScreen.cshape@ TuiScreen.shape_shown!
        end
        # (nothing changed and the cursor where it was: nothing to write)
        dup strbuf_len 6 == scr @ __tui_cursor_key scr @ TuiScreen.shown@ == and if drop ret end
        scr @ dup __tui_cursor_key TuiScreen.shown!
        "\e[0m" strbuf_append
        scr @ TuiScreen.cshow@ if
            scr @ TuiScreen.crow@ scr @ TuiScreen.ccol@ __tui_goto "\e[?25h" strbuf_append
        end
        strbuf_str __tui_write
    end
end

# ---------------------------------------------------------------------------
#  Searching and wrapping text
# ---------------------------------------------------------------------------

#tui_find_ci [*, addr, len, sub, sub_len | from] -> [* | index]
# Where sub first occurs in the text at or after byte from, ignoring the
# case of ASCII letters: its byte index, or -1.  An empty sub is found at
# from.
word tui_find_ci
    with s n t tn from in
        from @ 0 max
        while dup tn @ + n @ <= do
            dup s @ + tn @ t @ tn @ strcasecmp 0 == if ret end
            1 +
        end
        drop -1
    end
end

#tui_has_ci? [*, addr, len, sub | sub_len] -> [* | flag]
# Whether the text holds sub, ignoring the case of ASCII letters.
word tui_has_ci? 0 tui_find_ci 0 >= end

#__tui_indent [*, addr, start | end] -> [*, lead | indent]
# The spaces a line starts with, and the indentation its wrapped rows
# get: those spaces, and two more after a "- " or "* " list mark.
word __tui_indent
    with s ls le in
        0 while ls @ over + le @ < s @ ls @ + 2 pick + c@ 32 == and do 1 + end
        dup
        ls @ over + 1 + le @ < if
            s @ ls @ + over + c@ dup 45 == swap 42 == or
            s @ ls @ + 2 pick + 1 + c@ 32 == and if 2 + end
        end
    end
end

#__tui_row_end [*, addr, start | end] -> [* | end]
# The end of a row with the spaces at its end left out.
word __tui_row_end
    with s at e in
        e @ while dup at @ > s @ 2 pick + 1 - c@ 32 == and do 1 - end
    end
end

#__tui_wrap_line [*, rows, addr, start, end | width] -> [* | rows]
# Adds the rows of the line between start and end (byte offsets in the
# text at addr), wrapped to width columns, to the rows (start, length,
# indentation: three cells each).
word __tui_wrap_line
    with rows s ls le w in
        s @ ls @ + le @ ls @ - tui_width w @ <= if
            rows @ ls @ da_push le @ ls @ - da_push 0 da_push ret
        end
        s @ ls @ le @ __tui_indent
        dup w @ 2 / > if drop 0 end
        ls @ 0
        with lead ind at cont in
            while at @ le @ < do
                cont @ if
                    while at @ le @ < s @ at @ + c@ 32 == and do at at @ 1 + ! end
                    at @ le @ >= if break end
                end
                w @ cont @ if ind @ - end 1 max
                at @ -1 0
                with avail p sp col in
                    while p @ le @ < do
                        s @ p @ + le @ p @ - utf8_decode drop
                        s @ p @ + le @ p @ - grapheme_len
                        with c size in
                            s @ p @ + size @ grapheme_width
                            with cw in
                                c @ 32 == p @ at @ > and p @ ls @ lead @ + > and if sp p @ ! end
                                col @ cw @ + avail @ > if break end
                                col col @ cw @ + !
                                p p @ size @ + !
                            end
                        end
                    end
                    p @ le @ >= if
                        p sp @ 0 < if le @ else p @ end !
                        p le @ !
                    else sp @ 0 >= if
                        p sp @ !
                    else p @ at @ == if
                        s @ p @ + le @ p @ - grapheme_len p p @ rot + !
                    end
                    rows @ at @ da_push s @ at @ p @ __tui_row_end at @ - da_push
                    cont @ if ind @ else 0 end da_push rows swap !
                    at p @ !
                end
                cont 1 !
            end
        end
        rows @
    end
end

#_tui_spaces [*, sb | n] -> [* | sb]
# Appends n spaces.
word _tui_spaces 0 max for 32 strbuf_append_char end end

#tui_wrap [*, addr, len | width] -> [* | rows]
# The rows the text takes wrapped to width columns: each line (the text
# split at newlines) as it is when it fits, else broken at spaces (a word
# longer than a row is broken where the row ends), its rows after the first
# indented as it is (and past a "- " or "* " list mark).  The rows are a
# dyn_arr of three cells each: a row's start (a byte offset in the text),
# its length, and the spaces before it; free it with da_free.  A newline
# at the end does not start another line; an empty text is one empty row.
word tui_wrap
    0 with s n w at in
        n @ 0 > if s @ n @ + 1 - c@ 10 == if n n @ 1 - ! end end
        64 da_new
        begin
            s @ at @ + n @ at @ - 10 index_of_byte
            dup 0 < if drop n @ else at @ + end
            with e in
                s @ at @ e @ w @ 1 max __tui_wrap_line
                at e @ 1 + !
            end
            at @ n @ > if break end
        again
    end
end

#tui_wrap_text [*, addr, len | width] -> [*, addr | len]
# The text wrapped to width columns (see tui_wrap), its rows joined by
# newlines, as a new string.
word tui_wrap_text
    with s n w in
        s @ n @ w @ tui_wrap
        with rows in
            n @ 64 + strbuf_new
            rows @ da_len 3 / upto
                3 *
                with i in
                    i @ 0 > if 10 strbuf_append_char end
                    rows @ i @ 2 + da_get _tui_spaces
                    s @ rows @ i @ da_get + rows @ i @ 1 + da_get strbuf_append
                end
            end
            rows @ da_free
            strbuf_detach
        end
    end
end

# ---------------------------------------------------------------------------
#  Bars, tabs, hints, boxes
# ---------------------------------------------------------------------------

#tui_bar [*, scr, row, addr, len | attr] -> [*]
# Fills the row with the attribute and draws the text at its start (a
# title bar, a status line).
word tui_bar
    with scr r s n a in
        scr @ r @ 0 1 scr @ tui_cols 32 a @ tui_fill
        scr @ r @ 0 s @ n @ a @ tui_put drop
    end
end

#tui_hints [*, scr, row, col, addr, len, key_attr, attr | maxcol] -> [* | col]
# Draws key hints: items two spaces apart ("q quit  / search  Enter
# open"), each item's first word (its key) in key_attr and the rest in
# attr, up to column maxcol.  The column after the text.
word tui_hints
    0 with scr r c s n ka a mx at in
        while at @ n @ < do
            s @ n @ "  " at @ index_of_from
            dup 0 < if drop n @ end
            with e in
                at @ 0 > if scr @ r @ c @ "  " a @ mx @ tui_put_clip c swap ! end
                s @ at @ + e @ at @ - 32 str_cut
                with ha hn ta tn found in
                    scr @ r @ c @ ha @ hn @ ka @ mx @ tui_put_clip c swap !
                    found @ if
                        scr @ r @ c @ " " a @ mx @ tui_put_clip
                        scr @ r @ rot ta @ tn @ a @ mx @ tui_put_clip c swap !
                    end
                end
                at e @ 2 + !
            end
        end
        c @
    end
end

#tui_tabs [*, scr, row, col, names, active, attr | active_attr] -> [* | col]
# Draws a tab bar: each name of the string list as " NAME ", one space
# apart, the active one (an index) in active_attr and the others in attr.
# The column after the last.
word tui_tabs
    with scr r c names act a aa in
        names @ strlist_len upto
            with i in
                i @ 0 > if c c @ 1 + ! end
                i @ act @ == if aa @ else a @ end
                with ta in
                    scr @ r @ c @ " " ta @ tui_put
                    scr @ r @ rot names @ i @ strlist_get ta @ tui_put
                    scr @ r @ rot " " ta @ tui_put c swap !
                end
            end
        end
        c @
    end
end

#tui_tab_at [*, names, col | x] -> [* | index]
# The tab of a bar tui_tabs drew from column col that column x is in, or
# -1.
word tui_tab_at
    with names c x in
        names @ strlist_len upto
            with i in
                names @ i @ strlist_get tui_width 2 +
                with w in
                    x @ c @ >= x @ c @ w @ + < and if i @ ret end
                    c c @ w @ + 1 + !
                end
            end
        end
        -1
    end
end

#tui_box [*, scr, row, col, height, width, addr, len | attr] -> [*]
# Draws a frame in the attribute with the title in its top edge (none for
# an empty one), and clears what is inside it.
word tui_box
    with scr r c h w s n a in
        h @ 2 < w @ 2 < or if ret end
        scr @ r @ c @ h @ w @ 32 a @ tui_fill
        scr @ r @ c @ 9484 a @ tui_set
        scr @ r @ c @ w @ + 1 - 9488 a @ tui_set
        scr @ r @ h @ + 1 - c @ 9492 a @ tui_set
        scr @ r @ h @ + 1 - c @ w @ + 1 - 9496 a @ tui_set
        scr @ r @ c @ 1 + 1 w @ 2 - 9472 a @ tui_fill
        scr @ r @ h @ + 1 - c @ 1 + 1 w @ 2 - 9472 a @ tui_fill
        scr @ r @ 1 + c @ h @ 2 - 1 9474 a @ tui_fill
        scr @ r @ 1 + c @ w @ + 1 - h @ 2 - 1 9474 a @ tui_fill
        n @ 0 > if
            scr @ r @ c @ 2 + " " a @ c @ w @ + 2 - tui_put_clip
            scr @ r @ rot s @ n @ a @ TUI_BOLD bor c @ w @ + 3 - tui_put_clip
            scr @ r @ rot " " a @ c @ w @ + 2 - tui_put_clip drop
        end
    end
end

#tui_popup [*, scr, row, col, height, width, addr, len | attr] -> [*]
# A box over what is drawn there (tui_box: the frame, the title, the
# inside cleared), with a shadow of dimmed cells below and to its right.
word tui_popup
    with scr r c h w ta tn a in
        scr @ r @ c @ h @ w @ ta @ tn @ a @ tui_box
        scr @ r @ h @ + c @ 1 + w @ TUI_DIM tui_attr_range
        h @ 1 - upto
            scr @ swap r @ + 1 + c @ w @ + 1 TUI_DIM tui_attr_range
        end
    end
end

#tui_split [*, start, size, at | gap] -> [*, start1, size1, start2 | size2]
# Splits a span of rows or columns in two, gap between them: the first
# at long (a negative at: the second -at long), each part at least 0.
word tui_split
    with st n at gap in
        at @ 0 < if n @ at @ + gap @ - else at @ end
        0 max n @ min
        with a in
            st @ a @
            st @ a @ + gap @ + n @ st @ + min
            n @ a @ - gap @ - 0 max
        end
    end
end

#tui_percent [*, size | percent] -> [* | n]
# That percent of the size, rounded down.
word tui_percent * 100 / end

#tui_hline [*, scr, row, col, width | attr] -> [*]
# A horizontal line (─) of the width.
word tui_hline with scr r c w a in scr @ r @ c @ 1 w @ 9472 a @ tui_fill end end

#tui_vline [*, scr, row, col, height | attr] -> [*]
# A vertical line (│) of the height.
word tui_vline with scr r c h a in scr @ r @ c @ h @ 1 9474 a @ tui_fill end end

#tui_menu_place [*, scr, row, col, height | width] -> [*, row | col]
# Where a popup of that size goes for the cell (row, col), as completion
# menus go: on the row below it, or above it when it does not fit there,
# moved left to fit the screen.
word tui_menu_place
    with scr r c h w in
        r @ 1 + h @ + scr @ tui_rows <= if r @ 1 + else r @ h @ - 0 max end
        c @ scr @ tui_cols w @ - min 0 max
    end
end

#__tui_scrollbar [*, scr, row, col, height, top, total | shown] -> [*]
# Draws a scroll bar down the column: the track, and the thumb where the
# rows shown (from row top of total) are.
word __tui_scrollbar
    with scr r c h top total shown in
        total @ shown @ <= h @ 1 < or if ret end
        h @ shown @ * total @ / 1 max h @ min
        with size in
            h @ size @ - top @ * total @ shown @ - 1 max / 0 max h @ size @ - min
            with pos in
                h @ upto
                    with i in
                        i @ pos @ >= i @ pos @ size @ + < and if
                            scr @ r @ i @ + c @ 9475 0 tui_set
                        else
                            scr @ r @ i @ + c @ 9474 TUI_DIM tui_set
                        end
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
#   #draw-item [*, scr, row, col, width, index | selected] -> [*]
#   word draw-item
#       if TUI_REVERSE else 0 end
#       with scr r c w i a in scr @ r @ c @ i @ item-name a @ w @ tui_put_pad end
#   end
#
#   tui_list_new dup 100 tui_list_set_count
#   ... dup scr 1 0 20 80 &draw-item tui_list_draw
#   ... dup key tui_list_key ...

struct TuiList
    field count 8
    field sel 8
    field top 8
    field row 8                 # where it was drawn last
    field col 8
    field height 8
    field width 8
end

#tui_list_new [*] -> [* | lst]
# A list of no items (free it with tui_list_free).
word tui_list_new TuiList.size alloc dup 1 TuiList.height! end

#tui_list_free [* | lst] -> [*]
# Frees the list.
word tui_list_free TuiList.size free end

#tui_list_count [* | lst] -> [* | n]
# The number of items.
word tui_list_count TuiList.count@ end

#tui_list_sel [* | lst] -> [* | index]
# The selected item (0 when there are none).
word tui_list_sel TuiList.sel@ end

#tui_list_top [* | lst] -> [* | index]
# The first item shown.
word tui_list_top TuiList.top@ end

#tui_list_height [* | lst] -> [* | rows]
# The rows the list took when it was drawn last.
word tui_list_height TuiList.height@ end

#__tui_list_clamp [* | lst] -> [*]
# Keeps the selection among the items.
word __tui_list_clamp
    dup dup TuiList.sel@ over TuiList.count@ 1 - min 0 max TuiList.sel! drop
end

#tui_list_set_count [*, lst | n] -> [*]
# Sets the number of items (the selection stays where it was, or on the
# last item).
word tui_list_set_count
    over swap 0 max TuiList.count! __tui_list_clamp
end

#tui_list_select [*, lst | index] -> [*]
# Selects an item (kept among the items).
word tui_list_select over swap TuiList.sel! __tui_list_clamp end

#tui_list_set_top [*, lst | index] -> [*]
# Makes an item the first one shown (the next draw keeps the selection in
# view).
word tui_list_set_top 0 max TuiList.top! end

#tui_list_key [*, lst | key] -> [* | result]
# Moves the selection for Up, Down, PgUp, PgDn, Home, End and the wheel,
# and selects the item clicked: 1 then, 2 for a click on the item already
# selected (open it), 0 for another key.
word tui_list_key
    with l k in
        l @ TuiList.sel@ l @ TuiList.height@ 1 max
        with s h in
            k @ TUI_KEY_UP == if l @ s @ 1 - tui_list_select 1 ret end
            k @ TUI_KEY_DOWN == if l @ s @ 1 + tui_list_select 1 ret end
            k @ TUI_KEY_PGUP == if l @ s @ h @ - tui_list_select 1 ret end
            k @ TUI_KEY_PGDN == if l @ s @ h @ + tui_list_select 1 ret end
            k @ TUI_KEY_HOME == if l @ 0 tui_list_select 1 ret end
            k @ TUI_KEY_END == if l @ l @ TuiList.count@ tui_list_select 1 ret end
            k @ TUI_KEY_WHEEL_UP == if l @ s @ 3 - tui_list_select 1 ret end
            k @ TUI_KEY_WHEEL_DOWN == if l @ s @ 3 + tui_list_select 1 ret end
            k @ TUI_KEY_CLICK == if
                tui_mouse_row l @ TuiList.row@ - tui_mouse_col l @ TuiList.col@ -
                with y x in
                    y @ 0 < y @ h @ >= or x @ 0 < or x @ l @ TuiList.width@ >= or if 0 ret end
                    l @ TuiList.top@ y @ +
                    with i in
                        i @ l @ TuiList.count@ >= if 0 ret end
                        i @ s @ == if 2 ret end
                        l @ i @ tui_list_select 1
                    end
                end
                ret
            end
            0
        end
    end
end

#tui_list_draw [*, lst, scr, row, col, height, width | drawer] -> [*]
# Draws the list in the rectangle: the items shown (the selection kept in
# view) by the word at drawer, [*, scr, row, col, width, index | selected]
# -> [*] (which should fill the width), empty rows cleared, and a scroll
# bar in the last column when not every item fits (the items get one
# column less then).
word tui_list_draw
    with l scr r c h w f in
        l @ r @ TuiList.row! l @ c @ TuiList.col! l @ h @ 1 max TuiList.height! l @ w @ TuiList.width!
        l @ __tui_list_clamp
        l @ TuiList.sel@ l @ TuiList.top@ l @ TuiList.count@ h @ 1 max
        with s top n hh in
            s @ top @ < if top s @ ! end
            s @ top @ hh @ + >= if top s @ hh @ - 1 + ! end
            top top @ n @ hh @ - min 0 max !
            l @ top @ TuiList.top!
            n @ hh @ > if w @ 1 - else w @ end
            with iw in
                h @ upto
                    with i in
                        top @ i @ +
                        with idx in
                            idx @ n @ < if
                                scr @ r @ i @ + c @ iw @ idx @ idx @ s @ == f @ call
                            else
                                scr @ r @ i @ + c @ 1 iw @ 32 0 tui_fill
                            end
                        end
                    end
                end
                n @ hh @ > if scr @ r @ c @ w @ + 1 - h @ top @ n @ hh @ __tui_scrollbar end
            end
        end
    end
end

#tui_menu_draw [*, lst, scr, row, col, items, attr | sel_attr] -> [*]
# A completion menu for the cell (row, col): the strings of the strlist
# (str.sl) in a popup placed by tui_menu_place, ten rows at most, the
# list's selection in sel_attr; tui_list_key moves it.
global __tui_menu_items
global __tui_menu_attr
global __tui_menu_sel_attr

#__tui_menu_item [*, scr, row, col, width, index | selected] -> [*]
word __tui_menu_item
    with scr r c w i sel in
        sel @ if __tui_menu_sel_attr @ else __tui_menu_attr @ end
        with a in
            scr @ r @ c @ " " a @ 1 tui_put_pad
            scr @ r @ c @ 1 + __tui_menu_items @ i @ strlist_get a @ w @ 1 - tui_put_pad
        end
    end
end

word tui_menu_draw
    with l scr r c items a sa in
        items @ strlist_len
        with n in
            n @ 0 == if ret end
            l @ n @ tui_list_set_count
            0 n @ upto items @ swap strlist_get tui_width max end 2 +
            with iw in
                n @ 10 min 2 + iw @ 2 + scr @ tui_cols min
                with h w in
                    scr @ r @ c @ h @ w @ tui_menu_place
                    with mr mc in
                        scr @ mr @ mc @ h @ w @ "" a @ tui_box
                        __tui_menu_items items @ ! __tui_menu_attr a @ ! __tui_menu_sel_attr sa @ !
                        l @ scr @ mr @ 1 + mc @ 1 + h @ 2 - w @ 2 - &__tui_menu_item tui_list_draw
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
    field text 8                # a strbuf of every line's bytes
    field lines 8               # a dyn_arr: offset, length, attribute of each line
    field rows 8                # a dyn_arr: line, offset, length, indentation of each row
    field wrapw 8               # the width the rows are wrapped to (-1: none yet)
    field top 8
    field height 8
    field goto 8                # a line to scroll to at the next draw, or -1
    field needle 8              # a strbuf: the text highlighted
    field hlattr 8
    field found 8               # the row the last tui_view_find found, or -1
    field spans 8               # a dyn_arr: line, offset, length, attribute of each span (tui_view_span)
end

#tui_view_new [*] -> [* | view]
# An empty view (free it with tui_view_free).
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

#tui_view_free [* | view] -> [*]
# Frees the view.
word tui_view_free
    dup TuiView.text@ strbuf_free
    dup TuiView.lines@ da_free
    dup TuiView.rows@ da_free
    dup TuiView.needle@ strbuf_free
    dup TuiView.spans@ da_free
    TuiView.size free
end

#tui_view_clear [* | view] -> [*]
# Removes every line and scrolls to the top (the highlight stays).
word tui_view_clear
    dup TuiView.text@ strbuf_reset drop
    dup TuiView.lines@ da_clear drop
    dup TuiView.rows@ da_clear drop
    dup TuiView.spans@ da_clear drop
    dup -1 TuiView.wrapw!
    dup 0 TuiView.top!
    dup -1 TuiView.goto!
    -1 TuiView.found!
end

#tui_view_add [*, view, addr, len | attr] -> [*]
# Adds the text in the attribute: a line, or one for each part of it
# between newlines (tabs become spaces, tui_expand_tabs).
word tui_view_add
    with v s n a in
        s @ n @ tui_expand_tabs
        with ea en in
            ea @ en @ lines
            with parts in
                parts @ strlist_len 0 == if parts @ ea @ 0 strlist_push parts swap ! end
                parts @ strlist_len upto
                    parts @ swap strlist_get
                    with pa pn in
                        v @ TuiView.lines@ v @ TuiView.text@ strbuf_len da_push pn @ da_push a @ da_push
                        v @ swap TuiView.lines!
                        v @ TuiView.text@ pa @ pn @ strbuf_append v @ swap TuiView.text!
                    end
                end
                parts @ strlist_free
            end
            ea @ en @ str_free
        end
        v @ -1 TuiView.wrapw!
    end
end

#tui_view_span [*, view, line, offset, len | attr] -> [*]
# Draws len bytes of a line from the byte offset (after tabs became
# spaces) in the attribute: a span of syntax colour, a link (the highlight
# goes over it).
word tui_view_span
    with v l o n a in
        v @ TuiView.spans@ l @ da_push o @ da_push n @ da_push a @ da_push v @ swap TuiView.spans!
    end
end

#tui_view_span_clear [* | view] -> [*]
# Removes the spans (the lines stay).
word tui_view_span_clear
    TuiView.spans@ da_clear drop
end

#__tui_view_spans_row [*, view, scr, row, col, line, from, addr | len] -> [*]
# The spans of the line over a row drawn from col: the row's bytes, from
# byte from of the line.
word __tui_view_spans_row
    with v scr r c l f s n in
        v @ TuiView.spans@
        with sp in
            sp @ da_len 4 / upto
                4 *
                with j in
                    sp @ j @ da_get l @ == if
                        sp @ j @ 1 + da_get f @ - 0 max
                        sp @ j @ 1 + da_get sp @ j @ 2 + da_get + f @ - n @ min
                        with a b in
                            a @ b @ < if
                                scr @ r @ c @ s @ a @ tui_width + s @ a @ + b @ a @ - tui_width
                                sp @ j @ 3 + da_get tui_attr_range
                            end
                        end
                    end
                end
            end
        end
    end
end

#tui_view_line_count [* | view] -> [* | n]
# The lines added.
word tui_view_line_count TuiView.lines@ da_len 3 / end

#tui_view_rows [* | view] -> [* | n]
# The rows the lines took when the view was drawn last.
word tui_view_rows TuiView.rows@ da_len 4 / end

#tui_view_top [* | view] -> [* | row]
# The first row shown.
word tui_view_top TuiView.top@ end

#tui_view_height [* | view] -> [* | rows]
# The rows the view took when it was drawn last.
word tui_view_height TuiView.height@ end

#tui_view_set_top [*, view | row] -> [*]
# Scrolls so that the row is the first one shown, kept in the rows of the
# last draw (and in range again at the next draw).
word tui_view_set_top
    with v t in
        v @ t @ v @ tui_view_rows v @ TuiView.height@ - min 0 max TuiView.top!
    end
end

#tui_view_goto [*, view | line] -> [*]
# Scrolls so that the line (from 0) is the first one shown, at the next
# draw.
word tui_view_goto TuiView.goto! end

#tui_view_highlight [*, view, addr, len | attr] -> [*]
# Highlights each place the text occurs (ignoring the case of ASCII
# letters) in the attribute; an empty text, none.
word tui_view_highlight
    with v s n a in
        v @ TuiView.needle@ strbuf_reset s @ n @ strbuf_append drop
        v @ a @ TuiView.hlattr!
        v @ -1 TuiView.found!
    end
end

#__tui_view_wrap [*, view | width] -> [*]
# Wraps the lines to the width (the rows), unless they are already.
word __tui_view_wrap
    with v w in
        v @ TuiView.wrapw@ w @ == if ret end
        v @ w @ TuiView.wrapw!
        v @ TuiView.rows@ da_clear
        v @ TuiView.text@ strbuf_data
        with rows base in
            64 da_new
            with wr in
                v @ tui_view_line_count upto
                    with i in
                        v @ TuiView.lines@ i @ 3 * da_get v @ TuiView.lines@ i @ 3 * 1 + da_get
                        with off len in
                            wr @ da_clear base @ off @ + 0 len @ w @ __tui_wrap_line wr swap !
                            wr @ da_len 3 / upto
                                3 *
                                with j in
                                    rows @ i @ da_push wr @ j @ da_get off @ + da_push
                                    wr @ j @ 1 + da_get da_push wr @ j @ 2 + da_get da_push rows swap !
                                end
                            end
                        end
                    end
                end
                wr @ da_free
            end
            v @ rows @ TuiView.rows!
        end
    end
end

#tui_view_find [*, view | dir] -> [* | found]
# Scrolls to the next row (dir 1) or the one before (-1) that holds the
# highlighted text, from the one found last or the rows shown, round to
# the other end: 1 when there is one (it is shown third from the top).
# The rows are those of the last draw.
word tui_view_find
    with v d in
        v @ TuiView.needle@ strbuf_str
        v @ tui_view_rows
        with na nn n in
            nn @ 0 == n @ 0 == or if 0 ret end
            v @ TuiView.found@ dup 0 < if
                drop v @ TuiView.top@ d @ 0 > if 1 - else v @ TuiView.height@ + end
            end
            with at in
                n @ upto
                    drop
                    at at @ d @ + n @ + n @ % !
                    v @ TuiView.rows@ at @ 4 * 1 + da_get v @ TuiView.text@ strbuf_data +
                    v @ TuiView.rows@ at @ 4 * 2 + da_get
                    na @ nn @ tui_has_ci? if
                        v @ at @ TuiView.found!
                        v @ at @ 2 - tui_view_set_top
                        1 ret
                    end
                end
                0
            end
        end
    end
end

#tui_view_key [*, view | key] -> [* | handled]
# Scrolls for Up, Down, PgUp, PgDn, Home, End and the wheel: 1 then, else
# 0.
word tui_view_key
    with v k in
        v @ TuiView.top@ v @ TuiView.height@ 1 max
        with t h in
            k @ TUI_KEY_UP == if v @ t @ 1 - tui_view_set_top 1 ret end
            k @ TUI_KEY_DOWN == if v @ t @ 1 + tui_view_set_top 1 ret end
            k @ TUI_KEY_PGUP == if v @ t @ h @ 1 - 1 max - tui_view_set_top 1 ret end
            k @ TUI_KEY_PGDN == if v @ t @ h @ 1 - 1 max + tui_view_set_top 1 ret end
            k @ TUI_KEY_HOME == if v @ 0 tui_view_set_top 1 ret end
            k @ TUI_KEY_END == if v @ 1000000000 tui_view_set_top 1 ret end
            k @ TUI_KEY_WHEEL_UP == if v @ t @ 3 - tui_view_set_top 1 ret end
            k @ TUI_KEY_WHEEL_DOWN == if v @ t @ 3 + tui_view_set_top 1 ret end
            0
        end
    end
end

#__tui_view_hl_row [*, view, scr, row, col, addr | len] -> [*]
# Highlights the needle's places in a row drawn from col.
word __tui_view_hl_row
    0 with v scr r c s n at in
        v @ TuiView.needle@ strbuf_str
        with na nn in
            nn @ 0 == if ret end
            begin
                s @ n @ na @ nn @ at @ tui_find_ci
                dup 0 < if drop ret end
                with m in
                    scr @ r @ c @ s @ m @ tui_width + s @ m @ + nn @ tui_width v @ TuiView.hlattr@ tui_attr_range
                    at m @ nn @ + !
                end
            again
        end
    end
end

#tui_view_draw [*, view, scr, row, col, height | width] -> [*]
# Draws the view in the rectangle: its rows from tui_view_top on (kept in
# range), wrapped to width - 1, the last column a scroll bar when not every
# row fits.
word tui_view_draw
    with v scr r c h w in
        v @ w @ 1 - 1 max __tui_view_wrap
        v @ h @ 1 max TuiView.height!
        v @ tui_view_rows
        with n in
            v @ TuiView.goto@ dup 0 >= if
                0 n @ upto
                    4 * v @ TuiView.rows@ swap da_get 2 pick < if 1 + end
                end
                nip v @ swap TuiView.top!
                v @ -1 TuiView.goto!
            else
                drop
            end
            v @ v @ TuiView.top@ n @ h @ 1 max - min 0 max TuiView.top!
            v @ TuiView.top@
            with top in
                scr @ r @ c @ h @ w @ 32 0 tui_fill
                h @ upto
                    with i in
                        top @ i @ + dup n @ < if
                            4 * v @ TuiView.rows@ swap
                            with rows at in
                                rows @ at @ 1 + da_get v @ TuiView.text@ strbuf_data +
                                rows @ at @ 2 + da_get
                                rows @ at @ 3 + da_get c @ +
                                v @ TuiView.lines@ rows @ at @ da_get 3 * 2 + da_get
                                with s len x a in
                                    scr @ r @ i @ + x @ s @ len @ a @ c @ w @ + 1 - tui_put_clip drop
                                    v @ TuiView.spans@ da_len if
                                        rows @ at @ da_get
                                        with l in
                                            v @ scr @ r @ i @ + x @ l @
                                            rows @ at @ 1 + da_get v @ TuiView.lines@ l @ 3 * da_get -
                                            s @ len @ __tui_view_spans_row
                                        end
                                    end
                                    v @ scr @ r @ i @ + x @ s @ len @ __tui_view_hl_row
                                end
                            end
                        else
                            drop
                        end
                    end
                end
                scr @ r @ c @ w @ + 1 - h @ top @ n @ h @ __tui_scrollbar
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
    field sb 8
    field cur 8
    field scroll 8
end

#tui_input_new [*] -> [* | inp]
# An empty input (free it with tui_input_free).
word tui_input_new
    TuiInput.size alloc dup 64 strbuf_new TuiInput.sb!
end

#tui_input_free [* | inp] -> [*]
# Frees the input.
word tui_input_free dup TuiInput.sb@ strbuf_free TuiInput.size free end

#tui_input_text [* | inp] -> [*, addr | len]
# The text (valid until it changes).
word tui_input_text TuiInput.sb@ strbuf_str end

#tui_input_cursor [* | inp] -> [* | offset]
# The cursor's byte offset in the text.
word tui_input_cursor TuiInput.cur@ end

#tui_input_set [*, inp, addr | len] -> [*]
# Sets the text (a copy), the cursor at its end.
word tui_input_set
    with inp s n in
        inp @ TuiInput.sb@ strbuf_reset s @ n @ strbuf_append drop
        inp @ n @ TuiInput.cur!
        inp @ 0 TuiInput.scroll!
    end
end

#__tui_sb_delete [*, sb, at | n] -> [*]
# Removes n bytes from the buffer at at.
word __tui_sb_delete
    with sb at n in
        n @ 0 <= if ret end
        sb @ strbuf_data at @ + dup n @ + sb @ strbuf_len at @ - n @ - memmove
        sb @ sb @ strbuf_len n @ - strbuf_truncate drop
    end
end

#__tui_prev_cp [*, addr | at] -> [* | at]
# The start of the grapheme cluster before byte at (0 at the start).
word __tui_prev_cp
    with s at in
        at @ 0 <= if 0 ret end
        0
        with p in
            while p @ s @ + at @ p @ - grapheme_len p @ + at @ < do
                p p @ s @ p @ + at @ p @ - grapheme_len + !
            end
            p @
        end
    end
end

#__tui_next_cp [*, addr, len | at] -> [* | at]
# The start of the grapheme cluster after the one at byte at (len at the
# end).
word __tui_next_cp
    with s n at in
        at @ n @ >= if n @ ret end
        s @ at @ + n @ at @ - grapheme_len at @ +
    end
end

#tui_input_key [*, inp | key] -> [* | result]
# Edits the text for the key: TUI_INPUT_CHANGED, TUI_INPUT_MOVED,
# TUI_INPUT_SUBMIT (Enter), TUI_INPUT_CANCEL (Esc) or TUI_INPUT_IGNORED.
# A printable character (without Ctrl or Alt) is inserted at the cursor.
word tui_input_key
    with inp k in
        inp @ TuiInput.sb@ inp @ TuiInput.cur@
        with sb cur in
            sb @ strbuf_str
            with s n in
                k @ TUI_KEY_ENTER == if TUI_INPUT_SUBMIT ret end
                k @ TUI_KEY_ESC == if TUI_INPUT_CANCEL ret end
                k @ TUI_KEY_LEFT == k @ 2 == or if inp @ s @ cur @ __tui_prev_cp TuiInput.cur! TUI_INPUT_MOVED ret end
                k @ TUI_KEY_RIGHT == k @ 6 == or if inp @ s @ n @ cur @ __tui_next_cp TuiInput.cur! TUI_INPUT_MOVED ret end
                k @ TUI_KEY_HOME == k @ 1 == or if inp @ 0 TuiInput.cur! TUI_INPUT_MOVED ret end
                k @ TUI_KEY_END == k @ 5 == or if inp @ n @ TuiInput.cur! TUI_INPUT_MOVED ret end
                # (Shift or Ctrl with Left, Right: a word back, forward)
                k @ TUI_KEY_LEFT TUI_MOD_SHIFT bor == k @ TUI_KEY_LEFT TUI_MOD_CTRL bor == or if
                    cur @
                    while dup 0 > s @ 2 pick + 1 - c@ 32 == and do 1 - end
                    while dup 0 > s @ 2 pick + 1 - c@ 32 != and do 1 - end
                    inp @ swap TuiInput.cur! TUI_INPUT_MOVED ret
                end
                k @ TUI_KEY_RIGHT TUI_MOD_SHIFT bor == k @ TUI_KEY_RIGHT TUI_MOD_CTRL bor == or if
                    cur @
                    while dup n @ < s @ 2 pick + c@ 32 != and do 1 + end
                    while dup n @ < s @ 2 pick + c@ 32 == and do 1 + end
                    inp @ swap TuiInput.cur! TUI_INPUT_MOVED ret
                end
                k @ TUI_KEY_BACKSPACE == if
                    cur @ 0 == if TUI_INPUT_IGNORED ret end
                    s @ cur @ __tui_prev_cp
                    with p in
                        sb @ p @ cur @ p @ - __tui_sb_delete inp @ p @ TuiInput.cur!
                    end
                    TUI_INPUT_CHANGED ret
                end
                k @ TUI_KEY_DELETE == k @ 4 == or if
                    cur @ n @ >= if TUI_INPUT_IGNORED ret end
                    sb @ cur @ s @ n @ cur @ __tui_next_cp cur @ - __tui_sb_delete
                    TUI_INPUT_CHANGED ret
                end
                k @ 21 == if
                    sb @ 0 cur @ __tui_sb_delete inp @ 0 TuiInput.cur! TUI_INPUT_CHANGED ret
                end
                k @ 11 == if
                    sb @ cur @ n @ cur @ - __tui_sb_delete TUI_INPUT_CHANGED ret
                end
                k @ 23 == if
                    cur @
                    while dup 0 > s @ 2 pick + 1 - c@ 32 == and do 1 - end
                    while dup 0 > s @ 2 pick + 1 - c@ 32 != and do 1 - end
                    with p in
                        sb @ p @ cur @ p @ - __tui_sb_delete inp @ p @ TuiInput.cur!
                    end
                    TUI_INPUT_CHANGED ret
                end
                k @ 32 >= k @ 1114111 <= and k @ 127 != and if
                    8 alloc
                    with buf in
                        buf @ k @ utf8_encode
                        with bn in
                            sb @ cur @ buf @ bn @ strbuf_insert drop
                            inp @ cur @ bn @ + TuiInput.cur!
                        end
                        buf @ 8 free
                    end
                    TUI_INPUT_CHANGED ret
                end
                TUI_INPUT_IGNORED
            end
        end
    end
end

#tui_input_draw [*, inp, scr, row, col, width | attr] -> [*]
# Draws the input in width cells of the row (the text scrolled so that the
# cursor is in view) and places the screen's cursor on it.
word tui_input_draw
    with inp scr r c w a in
        inp @ tui_input_text
        with s n in
            s @ inp @ TuiInput.cur@ tui_width
            with cw in
                cw @ inp @ TuiInput.scroll@ - w @ 1 - > if inp @ cw @ w @ 1 - - TuiInput.scroll! end
                cw @ inp @ TuiInput.scroll@ < if inp @ cw @ TuiInput.scroll! end
                scr @ r @ c @ 1 w @ 32 a @ tui_fill
                # (the text from the first column shown: what is before it skipped)
                0 0
                with at x in
                    while at @ n @ < x @ inp @ TuiInput.scroll@ < and do
                        s @ at @ + n @ at @ - grapheme_len
                        with size in
                            x x @ s @ at @ + size @ grapheme_width + ! at at @ size @ + !
                        end
                    end
                    scr @ r @ c @ x @ inp @ TuiInput.scroll@ - + s @ at @ + n @ at @ - a @ c @ w @ + tui_put_clip drop
                end
                scr @ r @ c @ cw @ + inp @ TuiInput.scroll@ - tui_cursor
            end
        end
    end
end
